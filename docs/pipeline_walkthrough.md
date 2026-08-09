# End-to-end pipeline walkthrough

How every piece of this repo connects, and the order it runs in. Four
pipelines, each with a different lifetime:

- **A. Software compile** (host, Bazel, hermetic): MLIR source to an A53 ELF.
- **B. Hardware build** (host, Vivado, manual): RTL to a bitstream.
- **C. Run** (on the board): the ELF and the bitstream meet and execute.
- **D. Report** (host): parse the UART log into numbers.

A and B are independent and produce two artifacts. C is where they join. D
consumes what C prints.

```
  kernel.mlir ─A─► mmaccel_matmul_cpu.o ┐
                   mmaccel_matmul_accel.o├─► zub_firmware (ELF) ┐
  runtime + benchmark.cpp ───────────────┘                     │
                                                               ├─C─► UART log ─D─► report.md/.json
  rtl/*.sv ─B─► create_bd ─► synth/impl ─► mmaccel.bit ────────┘
```

---

## Pipeline A: software compile

Everything here is driven by Bazel and runs on the host. The output is
`zub_firmware`, a bare-metal AArch64 ELF.

### A1. Generate the dialect from TableGen

`compiler/BUILD.bazel:5-55` has four `genrule`s that run `mlir-tblgen` over
`compiler/include/mmaccel/IR/*.td`:

- `MMAccelDialect.td` + `MMAccelOps.td` (`MMAccelOps.td:7-17` defines the one
  op, `mmaccel.matmul`, with `AnyMemRef` operands and an `I32` status result)
  become four `.inc` files: dialect decls/defs and op decls/defs.

These `.inc` files are `#include`d by the hand-written C++ in
`compiler/lib/IR/MMAccelDialect.cpp:8-18` (registration) and provide the
generated `MatmulOp` class.

### A2. Build the compiler driver

`compiler/BUILD.bazel:57-82`:

- `cc_library mmaccel_compiler` compiles the generated `.inc` plus the two
  hand-written sources: the dialect/verifier (`MMAccelDialect.cpp`) and the
  lowering pass (`LowerMMAccel.cpp`).
- `cc_binary mmaccel-opt` links that library with MLIR into the driver.

The verifier (`MMAccelDialect.cpp:20-47`) is what enforces the shape the type
system cannot: each operand must be a rank-2 `memref`, shape exactly 64x64,
identity layout, with element types i8/i8/i32. This runs whenever the op is
parsed, so a malformed `kernel.mlir` fails here before any lowering.

### A3. Lower and codegen, once per backend

`compiler/kernel_rule.bzl` defines `mmaccel_kernel`, invoked twice in
`compiler/BUILD.bazel:84-96`:

- `kernel_cpu`, backend `cpu`, exported symbol `mmaccel_matmul_cpu`
- `kernel_accelerator`, backend `accelerator`, symbol `mmaccel_matmul_accel`

Both read the **same** `compiler/kernel.mlir`. This is where "compiled two
ways" actually happens. It is not visible in `kernel.mlir`; it is a build-time
flag. Each invocation runs this three-stage shell (`kernel_rule.bzl:9-17`):

1. `mmaccel-opt <src> --backend=<b> --entry-symbol=<sym>` produces LLVM-dialect
   MLIR on stdout.
2. `mlir-translate --mlir-to-llvmir` converts that to textual LLVM IR.
3. `llc -O3 -mtriple=aarch64-none-elf -mcpu=cortex-a53 -filetype=obj` produces
   a `.o`.

Inside `mmaccel-opt` (`compiler/tools/mmaccel-opt.cpp:58-77`) the order is:

1. Parse the module, find `func.func @matmul`, rename it to the requested
   entry symbol (`:58-63`). This is why the CPU and accelerator objects export
   different names and can be linked into the same ELF without a clash.
2. Pass pipeline (`:65-75`):
   - `createLowerMMAccelPass(backend)`, the branch.
   - `SCFToCF`, `ArithToLLVM`, `FinalizeMemRefToLLVM`, `ControlFlowToLLVM`,
     `FuncToLLVM` (with `useBarePtrCallConv = true`, so `memref` arguments
     lower to plain pointers rather than the struct calling convention, which
     is what lets C++ call these symbols with `const int8_t*`), then
     `ReconcileUnrealizedCasts`.

The backend branch is in `compiler/lib/Transforms/LowerMMAccel.cpp:19-78`:

- **accelerator** (`:21-39`): replace `mmaccel.matmul` with a `func.call` to
  an external `mmaccel_runtime_submit(lhs, rhs, output)`, declaring the symbol
  if absent. The result is the call's i32 status.
- **cpu** (`:41-77`): emit three nested `scf.for` loops. The inner loop carries
  an i32 accumulator seeded at `:45`, sign-extends both i8 loads to i32
  (`arith.extsi`), multiplies, adds, and stores into `output[i][j]`. This is
  the INT32 accumulation on the software side.

So after A3 you have two object files: one is a self-contained triple loop,
the other is a call stub into the runtime.

### A4. Link the firmware

`firmware/BUILD.bazel:5-18` uses the `a53_firmware` rule (from the `zub_1cg`
dependency) to link:

- `firmware/benchmark.cpp` (the `main`)
- `//compiler:kernel_cpu` and `//compiler:kernel_accelerator` (the two objects)
- `//runtime` (`runtime/mmaccel_runtime.cpp`, which provides
  `mmaccel_runtime_submit` and the cycle/LED helpers)

`benchmark.cpp:7-8` declares both kernel symbols `extern "C"` and calls both
(`:118-120`, `:151`, `:159`). The accelerator object's call to
`mmaccel_runtime_submit` resolves against the runtime at link time. Output:
`zub_firmware`.

---

## Pipeline B: hardware build

Manual, requires real Vivado/XSCT 2023.2, runs via `bazel run //fpga:build_fpga`.
Output is `fpga/build/mmaccel.bit` plus reports.

### B1. The RTL hierarchy

Bottom to top:

- `rtl/mmaccel_core.sv`, the compute FSM and the only interesting logic.
  States `IDLE, LOAD, CLEAR, FETCH, COMPUTE, STORE, DRAIN_FETCH, DRAIN_SEND,
  COMPLETE` (`mmaccel_core.sv:33-37`). Matrices live in BRAM-backed 64-bit
  word arrays (`:41-43`). Eight signed 32-bit accumulators, one per lane
  (`:46`). `core_cycles` counts every cycle spent outside IDLE/LOAD/COMPLETE
  (`:81-82`), which is the number the report later attributes to the PL.
- `rtl/mmaccel_axi.sv`, an AXI4-Lite register file wrapping the core
  (`mmaccel_axi.sv:81-135`) and instantiating both the core (`:137-144`) and
  the status LED (`:146-150`). This is the register map the runtime talks to.
- `rtl/mmaccel_status_rgb.sv`, pure combinational priority encoder mapping
  core state to the RGB LED (`mmaccel_status_rgb.sv:18-33`): error over busy
  over done over idle, with a software override path.
- `rtl/mmaccel_axi_wrapper.v`, a thin Verilog top over the SystemVerilog
  `mmaccel_axi`, existing only because Vivado IP Integrator wants a
  Verilog/VHDL module reference with the `X_INTERFACE_INFO` attributes that
  make the AXI ports show up as buses.

### B2. Assemble the block design and implement

`fpga/build_fpga.sh` validates Vivado, locates the pinned Avnet ZUBoard BDF and
the reusable preset helper in `zub_1cg` runfiles, and calls `fpga/build.tcl`.

`fpga/build.tcl` order:

1. Create project for part `xczu1cg-sbva484-1-e`, read the four RTL files and
   the LED XDC (`build.tcl:7-14`).
2. `source create_bd.tcl` (`:15`). `fpga/create_bd.tcl` builds the system:
   the Zynq PS (`create_bd.tcl:3-9`, PL clock 100 MHz, HP0 slave enabled), an
   AXI DMA with 64-bit MM2S and S2MM channels (`:11-20`), the accelerator
   module (`:22`), two SmartConnects, and a reset block. It wires
   `M_AXI_HPM0` through `control_ic` to the accelerator's AXI-Lite and the
   DMA's control port (`:31-33`), the DMA's MM2S stream into the accelerator
   and the accelerator's stream back into S2MM (`:34-35`), and both DMA memory
   masters through `data_ic` into `S_AXI_HP0` (`:36-38`). It assigns the
   address map: accelerator at `0xA0000000`, DMA at `0xA0010000`
   (`:50-54`).
3. Validate, generate, make the HDL wrapper (`:16-21`).
4. `synth_1` then `impl_1` to `write_bitstream` (`:23-28`).
5. Reports, then **gate on timing**: error out if worst setup or hold slack is
   negative (`:30-34`). This is why a build that meets `kernel.mlir`'s
   contract but fails timing never produces an artifact.
6. Copy the bitstream to `mmaccel.bit`, write the `.xsa` hardware handoff, then
   invoke XSCT/HSI to generate local `psu_init.tcl`. The PS cell first applies
   the pinned ZUBoard preset, so the same XSA carries DDR, MIO, and PL-facing
   configuration.

### B3. Publish

`fpga/publish_artifacts.sh` copies `mmaccel.bit` and the two reports into
`fpga/artifacts/` and writes their provenance to `manifest.json`. Generated
PS-init source remains under ignored `fpga/build/` and is never published.

---

## The two contracts that bind A to B

Pipelines A and B are built separately but must agree on two interfaces, or
the board produces garbage. Both are documented in `docs/architecture.md`.

**Register map** (AXI-Lite, base `0xA0000000`). The runtime constants in
`runtime/mmaccel_runtime.cpp:19-26` must match the decode in
`rtl/mmaccel_axi.sv:104-131`:

- `0x00` CONTROL: bit 0 start, bit 1 soft reset.
- `0x04` STATUS: idle/busy/done/protocol_error.
- `0x08`/`0x0c` CORE_CYCLES lo/hi.
- `0x10` VERSION: `0x00010000`. `mmaccel_runtime_init` reads this and refuses
  to run on a mismatch (`mmaccel_runtime.cpp:112-114`), which catches a
  bitstream/firmware version skew immediately.
- `0x14` DEBUG: core state and beat counters, captured into the metrics struct
  on timeout for postmortem.
- `0x18` LED_CONTROL: RGB plus override-enable bit 8. The benchmark's final
  readback expects exactly `0x00000102` (`benchmark.cpp:177`), which is
  override-enable set with green.

**Stream contract** (64-bit AXI-Stream). The runtime packs and the core
unpacks: MM2S sends all 4096 bytes of A then all 4096 bytes of B, `TKEEP` is
always `0xff`, `TLAST` on the 1024th input beat; S2MM receives 4096
little-endian i32 results, `TLAST` on the 2048th beat. The core validates
this as it loads and raises a protocol error on any violation
(`mmaccel_core.sv:96-103`).

---

## Pipeline C: run on the board

`bazel test //tests:onboard_benchmark`, with `MMACCEL_BITSTREAM` and
`MMACCEL_PSINIT` pointing at the artifacts.

### C1. Deploy

`tests/onboard_benchmark.sh` finds `zub_ctl` and the `zub_firmware` ELF in
runfiles, then runs `zub_ctl watch-a53` (`:23-31`), which drives XSCT to:
power/connect over JTAG, run `psu_init.tcl` (brings up DDR and MIO), program
the PL with `mmaccel.bit`, download the ELF to A53 core 0, release the core,
and stream UART at 115200. The test passes only if the UART output contains
the CSV header, both summary lines, the LED readback `0x00000102`, and
`[TEST PASS] mmaccel_benchmark`, and never contains `[TEST FAIL]`.

### C2. The benchmark program

`firmware/benchmark.cpp` `main` (`:100-184`), in order:

1. Seed `lhs`/`rhs` with an xorshift+LCG so inputs include negatives
   (`:101-109`). All four buffers are `alignas(64)` (`:17-20`).
2. `mmaccel_runtime_init`, soft-reset the accelerator, set the LED to
   automatic, check VERSION (`:113-116`).
3. One correctness pass: run the CPU kernel and the accelerator kernel, then
   require bit-exact equality of all 4096 outputs (`:118-135`). A mismatch
   dumps the metrics and fails.
4. Five warmups (`:137-144`).
5. 100 timed CPU samples, then 100 timed accelerator samples, each printing a
   CSV row `backend,iteration,a53_cycles,nanoseconds,pl_cycles,status,checksum`
   (`:149-171`). Timing uses `cntvct_el0` (`mmaccel_runtime.cpp:86-97`).
6. Print min/median/mean/p95 summaries for both backends (`:172-173`).
7. Set the LED green, read LED_CONTROL back and check it, print the pass line
   (`:174-183`).

### C3. One accelerator submit, the hardware handshake

`mmaccel_runtime_submit` (`runtime/mmaccel_runtime.cpp:117-197`) is the
sequence that took the most debugging. Order matters at every step:

1. Reject operands not 64-byte aligned (`:121-124`).
2. Pack A followed by B into `input_packet` (`:126-129`).
3. **Cache flush** the input packet and the output buffer so the DMA reads
   what the CPU wrote and does not later collide on a dirty line
   (`:130-131`). The HP port is not coherent, so this is mandatory.
4. Reset both DMA engines, wait for the reset bit to clear (`:133-136`).
5. Soft-reset the accelerator (`control = 2`, `:138`).
6. **Arm S2MM first**: run it, wait until it leaves halted, then program the
   destination address and length (`:139-144`). If the return path is not
   waiting when the core produces output, the stream stalls and the core never
   finishes.
7. Start the core (`control = 1`) and run MM2S, wait until running, program
   source address and length (`:146-152`).
8. Poll until the accelerator reports done and both DMA channels are idle, or
   a DMA error bit is set, or a one-second architectural-timer deadline
   expires (`:154-180`). On timeout, snapshot all status/debug/cycle registers
   into the metrics struct and reset everything (`:164-177`).
9. On success, **invalidate** the output range so the CPU reads DDR rather
   than stale cache, and return OK (`:195-196`).

### C4. What the fabric does during step 8

Inside the PL, `mmaccel_core` runs its FSM (`mmaccel_core.sv:84-188`):

- `LOAD`: accept 2048 input beats, first 1024 into `a_words`, next 1024 into
  `b_words`, validating TKEEP/TLAST (`:94-112`).
- For each of 512 output tiles (64 rows by eight 8-wide column groups):
  `CLEAR` the eight accumulators, then 64 iterations of `FETCH` (read one A
  word and one B word from BRAM) and `COMPUTE` (multiply-accumulate all eight
  lanes, `:129-133`, with `$signed` slices for two's-complement correctness),
  then `STORE` four 64-bit words packing eight i32 results (`:143-165`).
- `DRAIN_FETCH`/`DRAIN_SEND`: stream 2048 result words out to S2MM (`:167-181`).
- `COMPLETE` sets done; `core_cycles` has been counting throughout.

The AXI-Lite register writes from the A53 in C3 travel `M_AXI_HPM0` to
`control_ic` to either the accelerator or the DMA. The matrix data travels the
DMA masters through `data_ic` to `S_AXI_HP0` and DDR. The LED tracks state the
whole time: yellow while busy, red on protocol error, green at the end.

---

## Pipeline D: report

`bazel run //benchmarks:report`. `benchmarks/report.sh` locates the analyzer
and by default reads `bazel-testlogs/tests/onboard_benchmark/test.log`.
`benchmarks/analyze.py` parses the CSV rows and summary lines, computes median
and percentile latencies, the CPU-vs-accelerator speedup, effective GOPS, and
the PL-cycles-versus-system-overhead split, then writes
`benchmark-results/performance-report.md` and a schema-1 `.json`. That split
is what turns "the accelerator is 1.53x faster" into "72,192 PL cycles of
compute plus 40,010 ns of overhead," which is the number the blog post's
performance autopsy is built on.

---

## Order of operations, condensed

1. `mlir-tblgen` generates the dialect (A1).
2. Compile `mmaccel-opt` (A2).
3. Run it twice, once per backend, then `mlir-translate` and `llc`, to get two
   `.o` files (A3).
4. Link with the runtime and benchmark into `zub_firmware` (A4).
5. Separately: synthesize and implement the RTL into `mmaccel.bit`, gated on
   timing (B1 to B3).
6. Deploy: psu_init, program the bitstream, download the ELF (C1).
7. Execute: seed, init, correctness check, timed loops, summaries (C2), each
   accelerator call running the flush/arm-S2MM/start/poll/invalidate handshake
   (C3) against the fabric FSM (C4).
8. Parse the UART log into a report (D).

Steps 1 to 4 and step 5 are independent. They first meet at step 6.
