#!/usr/bin/env bash
set -euo pipefail

workspace="${BUILD_WORKSPACE_DIRECTORY:?run with bazel run}"
build_dir="$workspace/fpga/build"
artifact_dir="$workspace/fpga/artifacts"
for required in mmaccel.bit psu_init.tcl timing_summary.rpt utilization.rpt; do
  if [[ ! -f "$build_dir/$required" ]]; then
    echo "missing $build_dir/$required; run //fpga:build_fpga first" >&2
    exit 2
  fi
done
mkdir -p "$artifact_dir"
cp "$build_dir/mmaccel.bit" "$artifact_dir/mmaccel.bit"
cp "$build_dir/psu_init.tcl" "$artifact_dir/psu_init.tcl"
cp "$build_dir/timing_summary.rpt" "$artifact_dir/timing_summary.rpt"
cp "$build_dir/utilization.rpt" "$artifact_dir/utilization.rpt"
bit_sha="$(sha256sum "$artifact_dir/mmaccel.bit" | cut -d' ' -f1)"
psu_sha="$(sha256sum "$artifact_dir/psu_init.tcl" | cut -d' ' -f1)"
source_rev="$(git -C "$workspace" rev-parse HEAD 2>/dev/null || printf uncommitted)"
manifest="$artifact_dir/manifest.json"
printf '{\n  "schema": 1,\n  "part": "xczu1cg-sbva484-1-e",\n  "vivado": "2023.2",\n  "source_revision": "%s",\n  "artifacts": {\n    "mmaccel.bit": "%s",\n    "psu_init.tcl": "%s"\n  }\n}\n' \
  "$source_rev" "$bit_sha" "$psu_sha" > "$manifest"
echo "published FPGA artifacts to $artifact_dir"
