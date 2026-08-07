#!/usr/bin/env bash
set -euo pipefail

run_root="${RUNFILES_DIR:-${TEST_SRCDIR}}/_main"
markdown="$TEST_TMPDIR/report.md"
json="$TEST_TMPDIR/report.json"
"$run_root/benchmarks/analyze" \
  --input "$run_root/benchmarks/testdata/sample.txt" \
  --output "$markdown" --json "$json"

grep -q 'Median end-to-end speedup: \*\*2.000x\*\*' "$markdown"
grep -q 'all outputs matched checksum `0x1234ABCD`' "$markdown"
grep -q '"median_speedup": 2.0' "$json"
grep -q '"successful_samples": 6' "$json"
