#!/usr/bin/env bash
set -euo pipefail

test_tmp="$(mktemp -d)"
trap 'rm -rf "$test_tmp"' EXIT
runfiles="${RUNFILES_DIR:-${TEST_SRCDIR}}/_main"
verilator --binary --timing --top-module mmaccel_core_tb -Wno-fatal -Wno-WIDTH -Wno-TIMESCALEMOD \
  --Mdir "$test_tmp/obj" \
  "$runfiles/rtl/mmaccel_core.sv" "$runfiles/rtl/tb/mmaccel_core_tb.sv"
"$test_tmp/obj/Vmmaccel_core_tb"
