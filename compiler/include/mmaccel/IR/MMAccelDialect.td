include "mlir/IR/OpBase.td"

def MMAccel_Dialect : Dialect {
  let name = "mmaccel";
  let cppNamespace = "::mmaccel";
  let summary = "Fixed-shape matrix acceleration operations";
  let description = [{
    Operations shared by the software and FPGA matrix-multiplication backends.
  }];
}
