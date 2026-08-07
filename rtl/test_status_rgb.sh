#!/usr/bin/env bash
set -euo pipefail

runfiles="${RUNFILES_DIR:-${TEST_SRCDIR}}/_main"
test_tmp="${TEST_TMPDIR:?TEST_TMPDIR is required}"
verilator --binary --timing --top-module mmaccel_status_rgb_tb -Wno-fatal \
  --Mdir "$test_tmp/obj" \
  "$runfiles/rtl/mmaccel_status_rgb.sv" \
  "$runfiles/rtl/tb/mmaccel_status_rgb_tb.sv"
"$test_tmp/obj/Vmmaccel_status_rgb_tb"
