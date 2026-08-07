#!/usr/bin/env bash
set -euo pipefail

runfiles="${RUNFILES_DIR:-${TEST_SRCDIR}}/_main"
mlir_so="$(find -L "${RUNFILES_DIR:-${TEST_SRCDIR}}" -name 'libMLIR.so.19.1' | head -1)"
llvm_so="$(find -L "${RUNFILES_DIR:-${TEST_SRCDIR}}" -name 'libLLVM.so.19.1' | head -1)"
export LD_LIBRARY_PATH="$(dirname "$mlir_so"):$(dirname "$llvm_so")"
tool="$runfiles/compiler/mmaccel-opt"
kernel="$runfiles/compiler/kernel.mlir"
invalid="$runfiles/compiler/tests/invalid_shape.mlir"
cpu_output="$TEST_TMPDIR/cpu.mlir"
accelerator_output="$TEST_TMPDIR/accelerator.mlir"

"$tool" "$kernel" --backend=cpu --entry-symbol=cpu_kernel > "$cpu_output"
"$tool" "$kernel" --backend=accelerator --entry-symbol=accelerator_kernel > "$accelerator_output"
grep -q 'llvm.mul' "$cpu_output"
grep -q '@mmaccel_runtime_submit' "$accelerator_output"
! grep -q 'mmaccel.matmul' "$cpu_output"
! "$tool" "$invalid" --backend=cpu --entry-symbol=invalid_kernel >/dev/null 2>&1
