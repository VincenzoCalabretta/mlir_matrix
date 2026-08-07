#!/usr/bin/env bash
set -euo pipefail

if [[ -z "${VIVADO:-}" || ! -x "$VIVADO" ]]; then
  echo "VIVADO must name the Vivado 2023.2 executable" >&2
  exit 2
fi
if [[ -z "${XSCT:-}" || ! -x "$XSCT" ]]; then
  echo "XSCT must name the Vitis 2023.2 xsct executable" >&2
  exit 2
fi
if ! "$VIVADO" -version | head -1 | grep -q 'v2023.2'; then
  echo "This design is qualified only with Vivado 2023.2" >&2
  exit 2
fi
workspace="${BUILD_WORKSPACE_DIRECTORY:?run this target with bazel run}"
if [[ -n "${RUNFILES_DIR:-}" ]]; then
  runfiles="$RUNFILES_DIR/_main"
elif [[ -d "$0.runfiles/_main" ]]; then
  runfiles="$0.runfiles/_main"
else
  echo "cannot locate Bazel runfiles for $0" >&2
  exit 2
fi
board_psinit="$(find -L "${RUNFILES_DIR:-$0.runfiles}" \
  -path '*/sdk/boards/zub_1cg/psu_init.tcl' -type f | head -1)"
if [[ -z "$board_psinit" ]]; then
  echo "cannot locate the zub_1cg board psu_init.tcl in Bazel runfiles" >&2
  exit 2
fi
"$VIVADO" -mode batch -source "$runfiles/fpga/build.tcl" \
  -tclargs "$workspace" "$workspace/fpga/build" "$board_psinit"
