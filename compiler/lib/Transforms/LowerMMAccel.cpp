#include "mmaccel/Transforms/Passes.h"

#include "mmaccel/IR/MMAccelDialect.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/MemRef/IR/MemRef.h"
#include "mlir/Dialect/SCF/IR/SCF.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/Transforms/DialectConversion.h"

using namespace mlir;

namespace {

struct LowerMatmul final : OpRewritePattern<mmaccel::MatmulOp> {
  LowerMatmul(MLIRContext *context, mmaccel::Backend backend)
      : OpRewritePattern(context), backend(backend) {}

  LogicalResult matchAndRewrite(mmaccel::MatmulOp op,
                                PatternRewriter &rewriter) const override {
    if (backend == mmaccel::Backend::Accelerator) {
      ModuleOp module = op->getParentOfType<ModuleOp>();
      auto functionType = rewriter.getFunctionType(
          {op.getLhs().getType(), op.getRhs().getType(), op.getOutput().getType()},
          rewriter.getI32Type());
      auto runtime = module.lookupSymbol<func::FuncOp>("mmaccel_runtime_submit");
      if (!runtime) {
        OpBuilder::InsertionGuard guard(rewriter);
        rewriter.setInsertionPointToStart(module.getBody());
        runtime = rewriter.create<func::FuncOp>(op.getLoc(),
                                                "mmaccel_runtime_submit",
                                                functionType);
        runtime.setPrivate();
      }
      auto call = rewriter.create<func::CallOp>(
          op.getLoc(), runtime, ValueRange{op.getLhs(), op.getRhs(), op.getOutput()});
      rewriter.replaceOp(op, call.getResults());
      return success();
    }

    Location loc = op.getLoc();
    Value zeroIndex = rewriter.create<arith::ConstantIndexOp>(loc, 0);
    Value limit = rewriter.create<arith::ConstantIndexOp>(loc, 64);
    Value step = rewriter.create<arith::ConstantIndexOp>(loc, 1);
    Value zeroI32 = rewriter.create<arith::ConstantIntOp>(loc, 0, 32);

    rewriter.create<scf::ForOp>(loc, zeroIndex, limit, step, ValueRange{},
        [&](OpBuilder &outerBuilder, Location outerLoc, Value i, ValueRange) {
      outerBuilder.create<scf::ForOp>(outerLoc, zeroIndex, limit, step, ValueRange{},
          [&](OpBuilder &middleBuilder, Location middleLoc, Value j, ValueRange) {
        auto sumLoop = middleBuilder.create<scf::ForOp>(
            middleLoc, zeroIndex, limit, step, ValueRange{zeroI32});
        {
          OpBuilder::InsertionGuard guard(middleBuilder);
          middleBuilder.setInsertionPointToStart(sumLoop.getBody());
          Value k = sumLoop.getInductionVar();
          Value sum = sumLoop.getRegionIterArg(0);
          Value a = middleBuilder.create<memref::LoadOp>(
              middleLoc, op.getLhs(), ValueRange{i, k});
          Value b = middleBuilder.create<memref::LoadOp>(
              middleLoc, op.getRhs(), ValueRange{k, j});
          Value a32 = middleBuilder.create<arith::ExtSIOp>(
              middleLoc, middleBuilder.getI32Type(), a);
          Value b32 = middleBuilder.create<arith::ExtSIOp>(
              middleLoc, middleBuilder.getI32Type(), b);
          Value product = middleBuilder.create<arith::MulIOp>(middleLoc, a32, b32);
          Value next = middleBuilder.create<arith::AddIOp>(middleLoc, sum, product);
          middleBuilder.create<scf::YieldOp>(middleLoc, next);
        }
        middleBuilder.create<memref::StoreOp>(middleLoc, sumLoop.getResult(0),
                                               op.getOutput(), ValueRange{i, j});
        middleBuilder.create<scf::YieldOp>(middleLoc);
      });
      outerBuilder.create<scf::YieldOp>(outerLoc);
    });
    rewriter.replaceOp(op, zeroI32);
    return success();
  }

  mmaccel::Backend backend;
};

struct LowerMMAccelPass final
    : PassWrapper<LowerMMAccelPass, OperationPass<ModuleOp>> {
  explicit LowerMMAccelPass(mmaccel::Backend backend) : backend(backend) {}
  MLIR_DEFINE_EXPLICIT_INTERNAL_INLINE_TYPE_ID(LowerMMAccelPass)

  void runOnOperation() override {
    RewritePatternSet patterns(&getContext());
    patterns.add<LowerMatmul>(&getContext(), backend);
    ConversionTarget target(getContext());
    target.addIllegalDialect<mmaccel::MMAccelDialect>();
    target.markUnknownOpDynamicallyLegal([](Operation *) { return true; });
    if (failed(applyPartialConversion(getOperation(), target, std::move(patterns))))
      signalPassFailure();
  }
  mmaccel::Backend backend;
};

}  // namespace

std::unique_ptr<Pass> mmaccel::createLowerMMAccelPass(Backend backend) {
  return std::make_unique<LowerMMAccelPass>(backend);
}
