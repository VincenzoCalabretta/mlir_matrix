#!/usr/bin/env bash
set -euo pipefail

: "${MMACCEL_BITSTREAM:?set MMACCEL_BITSTREAM to fpga/build/mmaccel.bit}"
: "${MMACCEL_PSINIT:?set MMACCEL_PSINIT to fpga/build/psu_init.tcl}"
tty="${ZUB_TTY:-/dev/ttyUSB1}"
xsct="${XSCT:-/tools/Xilinx/Vitis/2023.2/bin/xsct}"
run_root="${RUNFILES_DIR:-${TEST_SRCDIR}}"
zub_ctl="$(find -L "$run_root" -path '*/tooling/zub_ctl/zub_ctl' -type f | head -1)"
if [[ -z "$zub_ctl" ]]; then
  echo "cannot locate zub_ctl in Bazel runfiles under $run_root" >&2
  exit 2
fi
firmware="$run_root/_main/zub_firmware"
if [[ ! -f "$firmware" ]]; then
  firmware="$run_root/zub_firmware"
fi
if [[ ! -f "$firmware" ]]; then
  echo "cannot locate zub_firmware in Bazel runfiles under $run_root" >&2
  exit 2
fi

exec "$zub_ctl" watch-a53 \
  --xsct "$xsct" --elf "$firmware" \
  --bitstream "$MMACCEL_BITSTREAM" --psinit "$MMACCEL_PSINIT" \
  --tty "$tty" --baud 115200 --timeout 180 \
  --expect 'backend,iteration,a53_cycles,nanoseconds,pl_cycles,status,checksum' \
  --expect 'summary,cpu' --expect 'summary,accelerator' \
  --expect 'status_led,0x00000102' \
  --expect '\[TEST PASS\] mmaccel_benchmark' \
  --fail-on '\[TEST FAIL\]'
