#!/usr/bin/env python3
"""Analyze mmaccel UART CSV output and produce Markdown and JSON reports."""

import argparse
import csv
import datetime as dt
import json
import math
import pathlib
import re
import statistics
import sys


SERIAL_PREFIX = "[SERIAL] "
BACKENDS = ("cpu", "accelerator")
ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
MATRIX_SIZE = 64
OPERATIONS = 2 * MATRIX_SIZE**3


def percentile(values, fraction):
    ordered = sorted(values)
    return ordered[max(0, math.ceil(fraction * len(ordered)) - 1)]


def parse_samples(text):
    samples = {backend: [] for backend in BACKENDS}
    for raw_line in text.splitlines():
        line = ANSI_ESCAPE.sub("", raw_line).strip()
        if SERIAL_PREFIX in line:
            line = line.split(SERIAL_PREFIX, 1)[1]
        row = next(csv.reader([line]))
        if not row or row[0] not in BACKENDS:
            continue
        if len(row) != 7:
            raise ValueError(f"malformed benchmark row: {line}")
        backend, iteration, cycles, nanoseconds, pl_cycles, status, checksum = row
        samples[backend].append(
            {
                "iteration": int(iteration),
                "a53_cycles": int(cycles),
                "nanoseconds": int(nanoseconds),
                "pl_cycles": int(pl_cycles),
                "status": int(status),
                "checksum": int(checksum, 0),
            }
        )

    for backend in BACKENDS:
        if not samples[backend]:
            raise ValueError(f"no {backend} samples found")
        iterations = [sample["iteration"] for sample in samples[backend]]
        if len(iterations) != len(set(iterations)):
            raise ValueError(f"duplicate {backend} iteration numbers")
        failures = [sample for sample in samples[backend] if sample["status"] != 0]
        if failures:
            raise ValueError(f"{backend} contains {len(failures)} failed samples")

    checksums = {
        sample["checksum"]
        for backend in BACKENDS
        for sample in samples[backend]
    }
    if len(checksums) != 1:
        rendered = ", ".join(f"0x{value:08X}" for value in sorted(checksums))
        raise ValueError(f"output checksum mismatch: {rendered}")
    return samples, checksums.pop()


def summarize(samples):
    nanoseconds = [sample["nanoseconds"] for sample in samples]
    cycles = [sample["a53_cycles"] for sample in samples]
    return {
        "samples": len(samples),
        "latency_ns": {
            "min": min(nanoseconds),
            "median": statistics.median(nanoseconds),
            "mean": statistics.fmean(nanoseconds),
            "p95": percentile(nanoseconds, 0.95),
            "max": max(nanoseconds),
            "population_stddev": statistics.pstdev(nanoseconds),
        },
        "a53_cycles": {
            "min": min(cycles),
            "median": statistics.median(cycles),
            "mean": statistics.fmean(cycles),
            "p95": percentile(cycles, 0.95),
            "max": max(cycles),
        },
        "checksum": samples[0]["checksum"],
    }


def build_analysis(samples, checksum, pl_frequency_hz):
    cpu = summarize(samples["cpu"])
    accelerator = summarize(samples["accelerator"])
    pl_cycles = [sample["pl_cycles"] for sample in samples["accelerator"]]
    pl_median_cycles = statistics.median(pl_cycles)
    pl_median_ns = pl_median_cycles * 1_000_000_000 / pl_frequency_hz
    cpu_median_ns = cpu["latency_ns"]["median"]
    accelerator_median_ns = accelerator["latency_ns"]["median"]
    speedup = cpu_median_ns / accelerator_median_ns
    return {
        "schema": 1,
        "workload": {
            "operation": "int8 matrix multiplication with int32 accumulation",
            "shape": [MATRIX_SIZE, MATRIX_SIZE, MATRIX_SIZE],
            "operations": OPERATIONS,
        },
        "correctness": {
            "passed": True,
            "checksum": f"0x{checksum:08X}",
            "successful_samples": sum(len(value) for value in samples.values()),
        },
        "backends": {"cpu": cpu, "accelerator": accelerator},
        "comparison": {
            "median_speedup": speedup,
            "median_latency_reduction_percent": (1 - 1 / speedup) * 100,
            "cpu_throughput_gops": OPERATIONS / cpu_median_ns,
            "accelerator_throughput_gops": OPERATIONS / accelerator_median_ns,
            "accelerator_median_pl_cycles": pl_median_cycles,
            "accelerator_median_pl_nanoseconds": pl_median_ns,
            "accelerator_median_system_overhead_ns":
                accelerator_median_ns - pl_median_ns,
            "pl_frequency_hz": pl_frequency_hz,
        },
    }


def number(value, digits=0):
    return f"{value:,.{digits}f}"


def render_markdown(analysis, source):
    cpu = analysis["backends"]["cpu"]
    accelerator = analysis["backends"]["accelerator"]
    comparison = analysis["comparison"]
    correctness = analysis["correctness"]
    generated = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
    rows = []
    metrics = (
        ("Samples", "samples", None),
        ("Minimum latency (ns)", "min", "latency_ns"),
        ("Median latency (ns)", "median", "latency_ns"),
        ("Mean latency (ns)", "mean", "latency_ns"),
        ("P95 latency (ns)", "p95", "latency_ns"),
        ("Maximum latency (ns)", "max", "latency_ns"),
        ("Latency standard deviation (ns)", "population_stddev", "latency_ns"),
        ("Median A53 cycles", "median", "a53_cycles"),
    )
    for label, key, group in metrics:
        left = cpu[key] if group is None else cpu[group][key]
        right = accelerator[key] if group is None else accelerator[group][key]
        rows.append(f"| {label} | {number(left, 1)} | {number(right, 1)} |")

    return "\n".join(
        [
            "# Matrix multiplication performance report",
            "",
            f"Generated: `{generated}`  ",
            f"Source: `{source}`  ",
            "Workload: `64x64x64 INT8 x INT8 -> INT32`",
            "",
            "## Result",
            "",
            f"- Median end-to-end speedup: **{comparison['median_speedup']:.3f}x**",
            "- Median latency reduction: "
            f"**{comparison['median_latency_reduction_percent']:.2f}%**",
            "- Median CPU latency: "
            f"**{number(cpu['latency_ns']['median'])} ns**",
            "- Median accelerator latency: "
            f"**{number(accelerator['latency_ns']['median'])} ns**",
            "- Effective throughput: "
            f"**{comparison['cpu_throughput_gops']:.3f} GOPS CPU**, "
            f"**{comparison['accelerator_throughput_gops']:.3f} GOPS accelerator**",
            "",
            "## Measurements",
            "",
            "| Metric | CPU | Accelerator |",
            "|---|---:|---:|",
            *rows,
            "",
            "## Accelerator breakdown",
            "",
            "- Median programmable-logic execution: "
            f"**{number(comparison['accelerator_median_pl_cycles'])} cycles** "
            f"(**{number(comparison['accelerator_median_pl_nanoseconds'])} ns** at "
            f"{comparison['pl_frequency_hz'] / 1_000_000:.0f} MHz).",
            "- Median software, cache-maintenance, control, and DMA overhead: "
            f"**{number(comparison['accelerator_median_system_overhead_ns'])} ns**.",
            "",
            "## Correctness",
            "",
            f"**PASS** — {correctness['successful_samples']} successful samples; "
            f"all outputs matched checksum `{correctness['checksum']}`.",
            "",
        ]
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, help="UART CSV or Bazel test log")
    parser.add_argument("--output", help="Markdown output; stdout when omitted")
    parser.add_argument("--json", help="optional machine-readable JSON output")
    parser.add_argument("--pl-frequency-hz", type=int, default=100_000_000)
    args = parser.parse_args()

    if args.pl_frequency_hz <= 0:
        parser.error("--pl-frequency-hz must be positive")
    source = args.input
    text = sys.stdin.read() if args.input == "-" else pathlib.Path(args.input).read_text()
    try:
        samples, checksum = parse_samples(text)
        analysis = build_analysis(samples, checksum, args.pl_frequency_hz)
    except ValueError as error:
        parser.error(str(error))
    markdown = render_markdown(analysis, source)

    if args.output:
        output = pathlib.Path(args.output)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(markdown)
    else:
        sys.stdout.write(markdown)
    if args.json:
        output = pathlib.Path(args.json)
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(analysis, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
