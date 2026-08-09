# MLIR primer for this repository

This project's compiler (`compiler/`) is built on MLIR. If you haven't used
MLIR before, **[`../../learn_mlir`](../../learn_mlir)** is a hands-on
tutorial, built specifically to explain this repository, that walks through
every concept below by having you run the actual commands and read the
actual output — start there if anything here is unfamiliar. What follows
is a short map from MLIR concepts to the files in this repo that use them.

## What MLIR is doing here

`compiler/include/mmaccel/IR/*.td` defines a small custom dialect,
`mmaccel`, with one operation, `mmaccel.matmul`. `compiler/tools/mmaccel-opt.cpp`
reads `compiler/kernel.mlir` (which uses that op), and depending on
`--backend`, rewrites `mmaccel.matmul` into either:

- **`cpu`**: three nested loops doing sign-extended INT8×INT8→INT32
  multiply-accumulate (`compiler/lib/Transforms/LowerMMAccel.cpp`), or
- **`accelerator`**: a call to an external symbol, `mmaccel_runtime_submit`,
  implemented in hand-written C++ (`runtime/mmaccel_runtime.cpp`) that talks
  to the FPGA over AXI DMA.

Either way, the result is lowered further (`scf`→`cf`→`llvm`,
`arith`→`llvm`, `memref`→`llvm`, `func`→`llvm`) until it's expressible as
real LLVM IR, handed to `mlir-translate --mlir-to-llvmir`, then to `llc
-mtriple=aarch64-none-elf -mcpu=cortex-a53` to produce a native object file
(`compiler/kernel_rule.bzl`'s `mmaccel_kernel` rule runs exactly this
sequence). That object file is what `firmware/benchmark.cpp` links against
and runs on the board.

## Concept → file map

| MLIR concept | Where it's used here | Tutorial lesson |
|---|---|---|
| Dialect / op definition (ODS, TableGen) | `compiler/include/mmaccel/IR/MMAccelDialect.td`, `MMAccelOps.td` | `learn_mlir/03_toy_dialect` |
| Dialect registration, hand-written op verifier | `compiler/lib/IR/MMAccelDialect.cpp` | `learn_mlir/04_verifiers_and_asm` |
| Rewrite pattern + dialect conversion (lowering) | `compiler/lib/Transforms/LowerMMAccel.cpp` | `learn_mlir/05_lowering_patterns` |
| `scf`/`arith`/`memref` → `llvm` pipeline, `mlir-translate`, `llc` | `compiler/tools/mmaccel-opt.cpp`, `compiler/kernel_rule.bzl` | `learn_mlir/06_llvm_codegen` |
| ODS → generated `.inc` files as a build step | `compiler/BUILD.bazel` (`dialect_decls`/`dialect_defs`/`op_decls`/`op_defs` genrules) | `learn_mlir/03_toy_dialect` |

`learn_mlir/07_mapping_to_mmaccel/README.md` has the full, detailed
cross-reference, including what's deliberately *outside* MLIR's scope in
this project (the SystemVerilog in `rtl/`, the Vivado build in `fpga/`, and
the hand-written runtime in `runtime/`).

## Numeric/shape details specific to `mmaccel.matmul`

See [`architecture.md`](architecture.md) for the full hardware ABI. In
MLIR terms, the one thing worth calling out here: `mmaccel.matmul`'s
verifier (`MMAccelDialect.cpp:20-47`) requires exactly `memref<64x64xi8>`
operands and a `memref<64x64xi32>` output with identity layout — MLIR's
type system alone (`AnyMemRef` in the `.td` file) doesn't express "rank 2,
shape 64x64, element type i8, identity layout" as a declarative constraint
here, so it's checked by hand in C++, the same way `learn_mlir`'s `toy.dot`
checks its own (smaller) shape constraint.
