#include "mmaccel/IR/MMAccelDialect.h"
#include "mmaccel/Transforms/Passes.h"

#include "mlir/Conversion/Passes.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlow.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/Dialect/LLVMIR/LLVMDialect.h"
#include "mlir/Dialect/MemRef/IR/MemRef.h"
#include "mlir/Dialect/SCF/IR/SCF.h"
#include "mlir/IR/AsmState.h"
#include "mlir/IR/BuiltinOps.h"
#include "mlir/IR/DialectRegistry.h"
#include "mlir/Parser/Parser.h"
#include "mlir/Pass/PassManager.h"
#include "mlir/Transforms/Passes.h"
#include "llvm/Support/CommandLine.h"
#include "llvm/Support/InitLLVM.h"
#include "llvm/Support/MemoryBuffer.h"
#include "llvm/Support/SourceMgr.h"
#include "llvm/Support/raw_ostream.h"

using namespace mlir;

static llvm::cl::opt<std::string> inputFilename(
    llvm::cl::Positional, llvm::cl::desc("input MLIR file"), llvm::cl::Required);
static llvm::cl::opt<std::string> backend(
    "backend", llvm::cl::desc("cpu or accelerator"), llvm::cl::Required);
static llvm::cl::opt<std::string> entrySymbol(
    "entry-symbol", llvm::cl::desc("exported kernel symbol"), llvm::cl::Required);

int main(int argc, char **argv) {
  llvm::InitLLVM init(argc, argv);
  llvm::cl::ParseCommandLineOptions(argc, argv, "mmaccel lowering driver\n");
  if (backend != "cpu" && backend != "accelerator") {
    llvm::errs() << "--backend must be cpu or accelerator\n";
    return 2;
  }

  DialectRegistry registry;
  registry.insert<mmaccel::MMAccelDialect, arith::ArithDialect,
                  cf::ControlFlowDialect, func::FuncDialect,
                  LLVM::LLVMDialect, memref::MemRefDialect, scf::SCFDialect>();
  MLIRContext context(registry);
  context.loadAllAvailableDialects();

  auto file = llvm::MemoryBuffer::getFileOrSTDIN(inputFilename);
  if (!file) {
    llvm::errs() << "cannot read " << inputFilename << "\n";
    return 1;
  }
  llvm::SourceMgr sourceMgr;
  sourceMgr.AddNewSourceBuffer(std::move(*file), llvm::SMLoc());
  OwningOpRef<ModuleOp> module = parseSourceFile<ModuleOp>(sourceMgr, &context);
  if (!module)
    return 1;

  auto kernel = module->lookupSymbol<func::FuncOp>("matmul");
  if (!kernel) {
    llvm::errs() << "input must define func.func @matmul\n";
    return 1;
  }
  kernel.setSymName(entrySymbol);

  PassManager pm(&context);
  pm.addPass(mmaccel::createLowerMMAccelPass(
      backend == "cpu" ? mmaccel::Backend::CPU : mmaccel::Backend::Accelerator));
  pm.addPass(createConvertSCFToCFPass());
  pm.addPass(createArithToLLVMConversionPass());
  pm.addPass(createFinalizeMemRefToLLVMConversionPass());
  pm.addPass(createConvertControlFlowToLLVMPass());
  ConvertFuncToLLVMPassOptions funcOptions;
  funcOptions.useBarePtrCallConv = true;
  pm.addPass(createConvertFuncToLLVMPass(funcOptions));
  pm.addPass(createReconcileUnrealizedCastsPass());
  if (failed(pm.run(*module)))
    return 1;
  module->print(llvm::outs());
  llvm::outs() << '\n';
  return 0;
}
