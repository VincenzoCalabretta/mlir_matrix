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
runfiles_tree="${RUNFILES_DIR:-$0.runfiles}"
board_xml="$(find -L "$runfiles_tree" -path '*/zub1cg/1.2/board.xml' -type f | head -1)"
preset_helper="$(find -L "$runfiles_tree" \
  -path '*/sdk/boards/zub_1cg/board_preset.tcl' -type f | head -1)"
export_script="$runfiles/fpga/export_psu_init.tcl"
[[ -f "$board_xml" ]] || { echo "cannot locate the pinned Avnet ZUBoard BDF" >&2; exit 2; }
[[ -f "$preset_helper" ]] || { echo "cannot locate the ZUBoard preset helper" >&2; exit 2; }
bdf_root="$(dirname "$(dirname "$(dirname "$board_xml")")")"
"$VIVADO" -mode batch -source "$runfiles/fpga/build.tcl" \
  -tclargs "$workspace" "$workspace/fpga/build" "$bdf_root" "$preset_helper"
"$XSCT" "$export_script" "$workspace/fpga/build/mmaccel.xsa" "$workspace/fpga/build"

psinit="$workspace/fpga/build/psu_init.tcl"
grep -q '^proc psu_init' "$psinit" || { echo "generated file has no psu_init procedure" >&2; exit 1; }
grep -q '^proc psu_post_config' "$psinit" || { echo "generated file has no psu_post_config procedure" >&2; exit 1; }
psinit_sha="$(sha256sum "$psinit" | cut -d' ' -f1)"
printf '%s  psu_init.tcl\n' "$psinit_sha" > "$workspace/fpga/build/psu_init.sha256"
if [[ -n "${MMACCEL_EXPECTED_PSINIT_SHA256:-}" && "$psinit_sha" != "$MMACCEL_EXPECTED_PSINIT_SHA256" ]]; then
  echo "generated psu_init.tcl SHA-256 mismatch: $psinit_sha" >&2
  exit 1
fi
echo "generated local-only fpga/build/psu_init.tcl ($psinit_sha)"
