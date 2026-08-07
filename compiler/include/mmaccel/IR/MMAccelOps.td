include "mmaccel/IR/MMAccelDialect.td"
include "mlir/Interfaces/SideEffectInterfaces.td"

class MMAccel_Op<string mnemonic, list<Trait> traits = []> :
    Op<MMAccel_Dialect, mnemonic, traits>;

def MMAccel_MatmulOp : MMAccel_Op<"matmul"> {
  let summary = "multiply fixed 64x64 signed i8 matrices into signed i32";
  let arguments = (ins
    AnyMemRef:$lhs,
    AnyMemRef:$rhs,
    AnyMemRef:$output
  );
  let results = (outs I32:$status);
  let assemblyFormat = "$lhs `,` $rhs `,` $output attr-dict `:` type($lhs) `,` type($rhs) `->` type($output)";
  let hasVerifier = 1;
}
