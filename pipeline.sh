#!/usr/bin/env bash
set -euo pipefail

workspace="${BUILD_WORKSPACE_DIRECTORY:?run this target with bazel run}"
cd "$workspace"

echo "==> [1/4] host build and test"
bazel test //compiler:lowering_test //rtl:core_test //rtl:status_rgb_test //tests:benchmark_elf_test
bazel build //compiler:kernel_cpu //compiler:kernel_accelerator //firmware:benchmark

echo "==> [2/4] FPGA bitstream build"
bazel run //fpga:build_fpga
bazel run //fpga:publish_artifacts

echo "==> [3/4] on-target run"
export MMACCEL_BITSTREAM="$workspace/fpga/artifacts/mmaccel.bit"
export MMACCEL_PSINIT="$workspace/fpga/build/psu_init.tcl"
bazel test --config=host --config=onboard //tests:onboard_benchmark

echo "==> [4/4] report"
bazel run //benchmarks:report

echo "pipeline complete"
