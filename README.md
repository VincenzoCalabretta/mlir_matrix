# mlir_matrix

Proof-of-concept INT8 matrix accelerator for the Avnet ZUBoard 1CG. It combines
a custom LLVM MLIR dialect, an 8×8 SystemVerilog MAC engine, AXI DMA, and a
bare-metal C++ benchmark running on Cortex-A53 core 0.

ZUBoard RGB LED D4 reports execution state: blue is idle/CPU work, yellow is an
active FPGA matrix multiplication, green is completion/pass, and red is an
error. The hardware supplies automatic accelerator-state colors and the A53
runtime can override them for application-level status.

The same `mmaccel.matmul` kernel is compiled twice: once to optimized AArch64
loops and once to a call into the FPGA offload runtime. The benchmark checks
exact INT32 equality and reports 100 CPU and accelerator samples over UART as
CSV. See [docs/architecture.md](docs/architecture.md) for the hardware ABI.

## Reproducible environment

The flake pins NixOS 25.05 for LLVM/MLIR 19.1.7 and pins the board SDK at
`zub_1cg` commit `ed1751f8575f592dcaf9978f86d4a08c7b54a8a9`. Bazel 8.7,
cross compilers, board support, JTAG tooling, LLVM/MLIR, and Verilator enter the
shell through Nix. Vivado and XSCT 2023.2 are proprietary external tools whose
FHS runtime and legacy libraries are owned by `/home/v/opt/vitis-flake`.

The SDK commit must be reachable from its configured Git origin. Before it is
pushed, use the local checkout explicitly:

```sh
nix develop --override-input zub_1cg path:../zub_1cg
bazel --override_module=zub_1cg=../zub_1cg test //compiler:lowering_test //rtl:core_test //rtl:status_rgb_test
bazel --override_module=zub_1cg=../zub_1cg build //firmware:benchmark
```

After the dependency is available remotely, the normal workflow is:

```sh
nix develop
bazel test //compiler:lowering_test //rtl:core_test //rtl:status_rgb_test //tests:benchmark_elf_test
bazel build //compiler:kernel_cpu //compiler:kernel_accelerator //firmware:benchmark
```

## FPGA and board workflow

The project shell imports the wrapped `vivado` and `xsct` packages from the
tool flake and sets `VIVADO` and `XSCT`; Vivado-only dependencies remain in that
flake. The installation must include Zynq UltraScale+ device support. The FPGA
build is manual and writes only under the ignored `fpga/build` directory:

```sh
bazel run //fpga:build_fpga
bazel run //fpga:publish_artifacts
```

Connect the board in JTAG mode and run the hardware benchmark with the matching
bitstream and PS initialization script:

```sh
export MMACCEL_BITSTREAM="$PWD/fpga/artifacts/mmaccel.bit"
export MMACCEL_PSINIT="$PWD/fpga/artifacts/psu_init.tcl"
bazel test --config=host --config=onboard //tests:onboard_benchmark
bazel run //benchmarks:report
```

The hardware test requires exact CPU/FPGA equality, valid benchmark summaries,
and `[TEST PASS] mmaccel_benchmark`. It records performance without imposing a
speedup threshold. The report target parses the most recent onboard test log
and writes `benchmark-results/performance-report.md` plus a machine-readable
JSON report. To analyze another captured log, pass input and output paths:

```sh
bazel run //benchmarks:report -- input.log report.md report.json
```
