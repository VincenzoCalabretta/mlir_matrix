#!/usr/bin/env bash
set -euo pipefail

workspace="${BUILD_WORKSPACE_DIRECTORY:?run this target with bazel run}"
run_root="${RUNFILES_DIR:-${TEST_SRCDIR:-$0.runfiles}}"
analyzer="$(find -L "$run_root" -path '*/benchmarks/analyze' -type f | head -1)"
if [[ -z "$analyzer" ]]; then
  echo "cannot locate benchmark analyzer in Bazel runfiles" >&2
  exit 2
fi

input="${1:-$workspace/bazel-testlogs/tests/onboard_benchmark/test.log}"
markdown="${2:-$workspace/benchmark-results/performance-report.md}"
json="${3:-$workspace/benchmark-results/performance-report.json}"

if [[ ! -f "$input" ]]; then
  echo "missing benchmark log: $input" >&2
  echo "run //tests:onboard_benchmark first, or pass an input log as argument 1" >&2
  exit 2
fi

"$analyzer" --input "$input" --output "$markdown" --json "$json"
echo "wrote performance report to $markdown"
echo "wrote machine-readable results to $json"
