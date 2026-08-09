# MLIR-driven INT8 matrix accelerator

`mlir_matrix` is an end-to-end compiler/hardware co-design prototype for the
Avnet ZUBoard 1CG. A custom MLIR operation represents a fixed
`64x64x64` signed INT8 matrix multiplication with INT32 accumulation. The same
operation lowers either to Cortex-A53 loops or to a call into a bare-metal
runtime that drives an eight-lane SystemVerilog accelerator through AXI DMA.

The repository includes the custom dialect and pass, AArch64 object-generation
rule, DMA/cache-maintenance runtime, synthesizable RTL, scripted Vivado design,
bare-metal benchmark, Verilator tests, on-board JTAG/UART test, and a report
generator. It is a focused proof of concept rather than a general-purpose
tensor compiler or parameterized GEMM library.

## Measured result

The committed hardware design was built for `xczu1cg-sbva484-1-e` with Vivado
2023.2 and clocked at 100 MHz. A physical-board benchmark captured on
2026-08-07 produced the following result:

| Metric | Cortex-A53 CPU | FPGA accelerator |
|---|---:|---:|
| Samples | 100 | 100 |
| Median end-to-end latency | 1,164,420 ns | 761,930 ns |
| P95 latency | 1,164,490 ns | 762,070 ns |
| Effective throughput | 0.450 GOPS | 0.688 GOPS |
| Median speedup | — | **1.528x** |

All 200 measured outputs matched checksum `0x7AE7BC0C`. The accelerator's
median PL execution was 72,192 cycles (721,920 ns); the remaining 40,010 ns
was software, cache-maintenance, control, and DMA overhead. The benchmark
enforces bit-exact CPU/FPGA equality but deliberately does not impose a
minimum speedup, keeping correctness separate from performance.

The routed design met its 10 ns clock constraint with 4.571 ns worst setup
slack and 0.011 ns worst hold slack. Reported whole-design utilization was
6,952 LUTs (18.57%), 8,992 registers (12.01%), nine block-RAM tiles (8.33%),
and zero DSP blocks—the current eight multipliers are implemented in fabric.
The very small hold margin should be rechecked on every regenerated bitstream.

## What is technically interesting

### One operation, two lowering contracts

The source kernel is intentionally small:

```mlir
module {
  func.func @matmul(
      %lhs: memref<64x64xi8>,
      %rhs: memref<64x64xi8>,
      %output: memref<64x64xi32>) -> i32 {
    %status = mmaccel.matmul %lhs, %rhs, %output :
        memref<64x64xi8>, memref<64x64xi8> -> memref<64x64xi32>
    return %status : i32
  }
}
```

The `mmaccel` dialect constrains every operand to the hardware ABI's fixed
shape and element type. `mmaccel-opt --backend=cpu` rewrites the operation to
three `scf.for` loops, sign-extends both INT8 operands, multiplies into INT32,
and stores a `64x64xi32` result. `--backend=accelerator` replaces the operation
with a declaration and call to `mmaccel_runtime_submit` using the same memref
ABI.

After dialect conversion, `mlir-translate --mlir-to-llvmir` produces LLVM IR
and `llc -O3 -mtriple=aarch64-none-elf -mcpu=cortex-a53` emits two AArch64
objects. Both objects are linked into one firmware image, so the benchmark
compares code generated from the same source-level operation rather than two
independently maintained implementations.

### Explicit hardware/software ABI

The A53 runtime and PL agree on two versioned contracts:

1. An AXI4-Lite control block at `0xA0000000` exposes start/reset, status,
   64-bit core cycles, ABI version `0x00010000`, debug counters, and RGB status
   control.
2. A 64-bit AXI4-Stream payload sends 4,096 bytes of matrix A followed by
   4,096 bytes of matrix B, with `TKEEP=0xff` and `TLAST` on input beat 1,024.
   The result is 4,096 little-endian INT32 values over 2,048 output beats.

The RTL validates beat count, `TKEEP`, and `TLAST` and latches a protocol-error
bit on a malformed transfer. The runtime checks the version register before
the first submission, which turns a firmware/bitstream mismatch into an
explicit error instead of silent numerical corruption.

The complete register map, stream layout, status encodings, and memory map are
specified in [`docs/architecture.md`](docs/architecture.md).

### DMA ordering and non-coherent cache maintenance

The AXI DMA is connected to ZynqMP's non-coherent HP0 path. A submission
therefore follows a strict sequence:

1. require 64-byte-aligned input and output buffers;
2. pack A and B into one contiguous input packet;
3. flush input and output cache lines;
4. reset both DMA directions and wait for them to leave reset;
5. arm S2MM before the accelerator can produce output;
6. start the core, then program and launch MM2S;
7. poll core and DMA completion with a one-second architectural-timer deadline;
8. snapshot core/DMA/debug state on any error or timeout; and
9. invalidate the output range before the CPU checks it.

Arming S2MM before MM2S prevents backpressure from wedging the core as its
first result arrives. Explicit flush/invalidate operations are mandatory
because HP0 does not snoop the A53 cache.

### Eight-lane matrix engine

`mmaccel_core` loads both matrices into on-chip memories and computes eight
output columns in parallel. For each row and eight-column tile, it clears eight
32-bit accumulators, performs 64 signed multiply-accumulate steps, stores eight
INT32 results, and streams the completed output matrix back through AXI DMA.

The FSM exposes idle/busy/done/protocol-error state and counts PL cycles. A
separate RGB status block drives the ZUBoard LED blue when idle, yellow while
busy, red on error, and green on a software-confirmed pass; firmware can
override the automatic color through the control register.

### Artifact and benchmark provenance

The batch Vivado build creates the PS/PL block design from the pinned public
Avnet board preset, synthesizes and routes the accelerator, fails on negative
setup or hold slack, and emits a bitstream, XSA, reports, and a local
`psu_init.tcl`. `publish_artifacts.sh` publishes and hashes only the bitstream
and reports. Source-form PS initialization remains ignored and local to the
licensed user's build.

The on-board benchmark runs one correctness pass, five warmups, 100 CPU
samples, and 100 accelerator samples. UART output is CSV with A53 cycles,
nanoseconds, PL cycles, status, and checksum. `benchmarks/analyze.py` validates
the log and emits Markdown plus schema-1 JSON with latency percentiles,
effective GOPS, speedup, and the PL/system-overhead split.

## Repository layout

```text
.
├── compiler/
│   ├── include/mmaccel/       # TableGen dialect/operation definitions and pass API
│   ├── lib/                    # dialect registration and CPU/accelerator lowering
│   ├── tools/mmaccel-opt.cpp   # standalone MLIR driver
│   ├── kernel.mlir             # source operation compiled for both backends
│   └── kernel_rule.bzl         # MLIR -> LLVM IR -> AArch64 object action
├── runtime/                    # AXI-Lite, DMA, cache, timeout and LED runtime
├── rtl/                        # core, AXI wrapper, RGB status and Verilator tests
├── fpga/                       # Vivado block design, constraints and artifact publisher
│   └── artifacts/              # bitstream, reports and SHA-256 manifest
├── firmware/                   # bare-metal comparison/benchmark application
├── tests/                      # ELF invariant and physical-board acceptance test
├── benchmarks/                 # UART parser, report generator and parser test data
├── docs/                       # architecture, MLIR primer and pipeline walkthrough
└── pipeline.sh                 # complete host -> FPGA -> board -> report workflow
```

For a source-oriented tour, read
[`docs/pipeline_walkthrough.md`](docs/pipeline_walkthrough.md). If MLIR is new
to you, start with [`docs/mlir_primer.md`](docs/mlir_primer.md); the sibling
[`learn_mlir`](../learn_mlir) repository is the longer hands-on tutorial.

## Prerequisites

### Host-only compiler and RTL work

- x86_64 Linux;
- Nix with flakes enabled;
- the `zub_1cg` SDK revision pinned by this repository, or a local checkout;
  and
- enough disk for LLVM/MLIR, the cross compilers, and Bazel caches.

The flake pins NixOS 25.05, LLVM/MLIR 19.1.7, Bazel 8.7, Verilator, the
Cortex-A53 cross compiler, and board support.

### FPGA generation and on-board runs

- Avnet AES-ZUB-1CG board in JTAG boot mode;
- Vivado and Vitis/XSCT 2023.2 with Zynq UltraScale+ device support;
- UART/JTAG access to the board's FT2232H USB interface; and
- `XILINX_ROOT` pointing at an installed, licensed Vivado/Vitis 2023.2 tree.

The public Nix code contains only FHS wrappers. It never fetches, copies, or
places proprietary AMD software in the Nix store; the wrappers resolve the
licensed installation at execution time.

## Environment setup

With all pinned inputs reachable:

```sh
git clone https://github.com/VincenzoCalabretta/mlir_matrix.git
cd mlir_matrix
nix develop
```

For sibling development checkouts, override Nix's SDK input when entering the
shell and override Bazel's module dependency after the Bazel subcommand:

```sh
nix develop --override-input zub_1cg path:../zub_1cg

bazel test --override_module=zub_1cg=../zub_1cg \
  //compiler:lowering_test //rtl:core_test //rtl:status_rgb_test
```

For FPGA work, set the licensed installation root before entering the shell:

```sh
export XILINX_ROOT=/opt/Xilinx
nix develop --override-input zub_1cg path:../zub_1cg
```

`--override_module` is a Bazel command option and must appear after `build` or
`test`; placing it before the subcommand is parsed as an invalid startup option.

## Build and test on the host

Run from `nix develop`:

```sh
# MLIR lowering, RTL simulations, ELF ABI/symbol checks, and report parser.
bazel test \
  //compiler:lowering_test \
  //rtl:core_test \
  //rtl:status_rgb_test \
  //tests:benchmark_elf_test \
  //benchmarks:report_test

# Produce both generated kernels and the complete A53 benchmark ELF.
bazel build \
  //compiler:mmaccel-opt \
  //compiler:kernel_cpu \
  //compiler:kernel_accelerator \
  //firmware:benchmark
```

The lowering test verifies both backends and rejects an invalid matrix shape.
The RTL tests run Verilator testbenches for identity-matrix arithmetic,
stream beat counts, protocol state, and RGB state/override behavior. The ELF
test checks AArch64 machine type, allowed load range, entry point, and the
three required compiler/runtime symbols.

The currently verified local-SDK form is:

```sh
bazel test --override_module=zub_1cg=../zub_1cg \
  //compiler:lowering_test \
  //rtl:core_test \
  //rtl:status_rgb_test \
  //tests:benchmark_elf_test \
  //benchmarks:report_test
```

## Inspecting the compiler pipeline

Build the compiler and run each backend directly:

```sh
bazel build //compiler:mmaccel-opt

bazel-bin/compiler/mmaccel-opt compiler/kernel.mlir \
  --backend=cpu --entry-symbol=mmaccel_matmul_cpu

bazel-bin/compiler/mmaccel-opt compiler/kernel.mlir \
  --backend=accelerator --entry-symbol=mmaccel_matmul_accel
```

The Bazel `mmaccel_kernel` rule is the reproducible path to object code because
it also selects the pinned `mlir-translate`, `llc`, shared libraries, target
triple, Cortex-A53 CPU, and optimization level.

## Building the FPGA artifact

The build is manual-tagged because it invokes proprietary tools and can take
several minutes:

```sh
bazel run //fpga:build_fpga
bazel run //fpga:publish_artifacts
```

Intermediate files, including licensed-tool-generated `psu_init.tcl`, stay
under ignored `fpga/build/`. Publishing copies only the reviewable release
outputs into `fpga/artifacts/` and refreshes their manifest. Review them
together:

```sh
git diff -- fpga/artifacts
sha256sum fpga/artifacts/mmaccel.bit fpga/build/psu_init.tcl
jq . fpga/artifacts/manifest.json
```

Do not combine a newly routed bitstream with an unrelated PS-init script. The
runtime's fixed addresses and the block design's address assignment must also
remain synchronized with `docs/architecture.md`.

## Running on the board

Connect the board in JTAG mode and point the test at the published artifacts:

```sh
export MMACCEL_BITSTREAM="$PWD/fpga/artifacts/mmaccel.bit"
export MMACCEL_PSINIT="$PWD/fpga/build/psu_init.tcl"

bazel test --config=host --config=onboard //tests:onboard_benchmark
```

The test programs the PL, runs PS initialization, downloads the A53 ELF,
captures UART at 115200 baud, and requires all of the following:

- the CSV header and both backend summaries;
- exact equality between all CPU and accelerator output elements;
- successful status/metrics for every timed sample;
- green LED control readback `0x00000102`;
- `[TEST PASS] mmaccel_benchmark`; and
- no `[TEST FAIL]` marker.

Override the UART device if necessary:

```sh
bazel test --config=host --config=onboard \
  --test_env=ZUB_TTY=/dev/ttyUSB1 \
  //tests:onboard_benchmark
```

## Generating a benchmark report

After the on-board test:

```sh
bazel run //benchmarks:report
```

By default the report tool reads
`bazel-testlogs/tests/onboard_benchmark/test.log` and writes:

```text
benchmark-results/performance-report.md
benchmark-results/performance-report.json
```

Analyze a captured log explicitly with:

```sh
bazel run //benchmarks:report -- \
  path/to/onboard.log \
  benchmark-results/performance-report.md \
  benchmark-results/performance-report.json
```

The analyzer rejects missing backends, inconsistent checksums, failed status
codes, and malformed samples before computing performance statistics.

## Complete pipeline

With the board and proprietary tools available, the manual Bazel target runs
host verification, FPGA generation, artifact publication, the board test, and
report generation in order:

```sh
bazel run //:pipeline
```

This target intentionally mutates `fpga/artifacts/` and
`benchmark-results/`; review the generated diffs and reports before committing
or publishing them.

## Troubleshooting

### `nix develop` cannot fetch `zub_1cg`

The checked-in pins currently use a private SSH origin. Use both overrides for
a local sibling checkout:

```sh
nix develop --override-input zub_1cg path:../zub_1cg
bazel test --override_module=zub_1cg=../zub_1cg //compiler:lowering_test
```

### `mmaccel-opt` cannot load `libMLIR.so`

Run through Bazel or from the Nix shell. The Bazel actions construct
`LD_LIBRARY_PATH` from the pinned MLIR/LLVM shared-library targets; a copied
standalone binary does not carry that runfiles context.

### DMA timeout or corrupted output

Check the version register, `accelerator_status`, MM2S/S2MM status words, and
the core debug register emitted by the benchmark. Common causes are an old
bitstream, incorrect address map, missing cache maintenance, starting MM2S
before S2MM, or a mismatched PS initialization.

### Vivado meets setup but barely meets hold

The committed report has only 0.011 ns hold slack. Treat any regenerated
placement as a new timing result and inspect the complete report; do not infer
closure from the old artifact manifest.

## Current limitations

- Only fixed `64x64` matrices are accepted; there is no tiling, dynamic-shape
  support, batching, or general bufferization pipeline.
- The accelerator uses eight LUT-based lanes and no DSP blocks. Resource and
  timing choices are proof-of-concept, not Pareto-optimized.
- Transfers use programmed simple-mode AXI DMA and polling rather than an
  interrupt-driven or queued runtime.
- The HP0 path is non-coherent, so the runtime owns explicit cache maintenance.
- The CPU backend is a straightforward loop lowering, not a tuned NEON GEMM;
  the measured speedup is a comparison with this generated baseline.
- Vivado/Vitis are proprietary and the checked-in flake paths are not yet
  portable to an arbitrary public clone.
- The project has no top-level license file yet; add one before public release.
