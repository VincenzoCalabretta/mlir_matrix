#include "mmaccel/IR/MMAccelDialect.h"

#include "mlir/IR/BuiltinTypes.h"
#include "llvm/ADT/ArrayRef.h"

using namespace mlir;

#include "mmaccel/IR/MMAccelDialect.cpp.inc"

#define GET_OP_CLASSES
#include "mmaccel/IR/MMAccelOps.cpp.inc"

void mmaccel::MMAccelDialect::initialize() {
  addOperations<
#define GET_OP_LIST
#include "mmaccel/IR/MMAccelOps.cpp.inc"
      >();
}

LogicalResult mmaccel::MatmulOp::verify() {
  auto check = [this](Value value, Type elementType, StringRef name) -> LogicalResult {
    auto type = dyn_cast<MemRefType>(value.getType());
    if (!type) {
      emitOpError() << name << " must be a memref";
      return failure();
    }
    if (type.getRank() != 2 || type.getShape() != ArrayRef<int64_t>({64, 64})) {
      emitOpError() << name << " must have shape 64x64";
      return failure();
    }
    if (type.getElementType() != elementType) {
      emitOpError() << name << " has the wrong element type";
      return failure();
    }
    if (!type.getLayout().isIdentity()) {
      emitOpError() << name << " must use the identity layout";
      return failure();
    }
    return success();
  };
  auto *ctx = getContext();
  if (failed(check(getLhs(), IntegerType::get(ctx, 8), "lhs")) ||
      failed(check(getRhs(), IntegerType::get(ctx, 8), "rhs")) ||
      failed(check(getOutput(), IntegerType::get(ctx, 32), "output")))
    return failure();
  return success();
}
