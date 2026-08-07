#include "runtime/mmaccel_runtime.h"

#include "xil_printf.h"
#include <stddef.h>
#include <stdint.h>

extern "C" int32_t mmaccel_matmul_cpu(const int8_t *, const int8_t *, int32_t *);
extern "C" int32_t mmaccel_matmul_accel(const int8_t *, const int8_t *, int32_t *);
extern "C" void outbyte(char c);

namespace {
constexpr size_t kN = 64;
constexpr size_t kElements = kN * kN;
constexpr size_t kWarmups = 5;
constexpr size_t kSamples = 100;

alignas(64) int8_t lhs[kElements];
alignas(64) int8_t rhs[kElements];
alignas(64) int32_t cpu_output[kElements];
alignas(64) int32_t accelerator_output[kElements];
uint64_t cpu_samples[kSamples];
uint64_t accelerator_samples[kSamples];

void print_u64(uint64_t value) {
  char digits[21];
  size_t count = 0;
  do {
    digits[count++] = static_cast<char>('0' + value % 10U);
    value /= 10U;
  } while (value != 0U);
  while (count != 0U)
    outbyte(digits[--count]);
}

void print_csv(const char *backend, size_t iteration, uint64_t cycles,
               uint64_t pl_cycles, int32_t status, uint32_t checksum,
               uint64_t frequency) {
  xil_printf("%s,%u,", backend, static_cast<unsigned>(iteration));
  print_u64(cycles);
  outbyte(',');
  print_u64((cycles * 1000000000ULL) / frequency);
  outbyte(',');
  print_u64(pl_cycles);
  xil_printf(",%ld,0x%08x\r\n", static_cast<long>(status), checksum);
}

uint32_t checksum(const int32_t *values) {
  uint32_t hash = 2166136261U;
  for (size_t i = 0; i < kElements; ++i) {
    hash ^= static_cast<uint32_t>(values[i]);
    hash *= 16777619U;
  }
  return hash;
}

bool equal_outputs(void) {
  for (size_t i = 0; i < kElements; ++i) {
    if (cpu_output[i] != accelerator_output[i]) {
      xil_printf("mismatch index=%u cpu=%ld accelerator=%ld\r\n",
                 static_cast<unsigned>(i), static_cast<long>(cpu_output[i]),
                 static_cast<long>(accelerator_output[i]));
      return false;
    }
  }
  return true;
}

void sort_samples(uint64_t *samples) {
  for (size_t i = 1; i < kSamples; ++i) {
    uint64_t value = samples[i];
    size_t j = i;
    while (j != 0 && samples[j - 1] > value) {
      samples[j] = samples[j - 1];
      --j;
    }
    samples[j] = value;
  }
}

void print_summary(const char *backend, uint64_t *samples, uint64_t frequency) {
  sort_samples(samples);
  uint64_t sum = 0;
  for (size_t i = 0; i < kSamples; ++i)
    sum += samples[i];
  const uint64_t median = (samples[49] + samples[50]) / 2U;
  xil_printf("summary,%s,min_cycles,", backend);
  print_u64(samples[0]);
  xil_printf(",median_cycles,");
  print_u64(median);
  xil_printf(",mean_cycles,");
  print_u64(sum / kSamples);
  xil_printf(",p95_cycles,");
  print_u64(samples[94]);
  xil_printf(",median_ns,");
  print_u64((median * 1000000000ULL) / frequency);
  xil_printf("\r\n");
}
}  // namespace

extern "C" int main(void) {
  uint32_t rng = 0x4d4c4952U;
  for (size_t i = 0; i < kElements; ++i) {
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    lhs[i] = static_cast<int8_t>((rng % 255U) - 127);
    rng = rng * 1664525U + 1013904223U;
    rhs[i] = static_cast<int8_t>((rng % 255U) - 127);
  }

  const uint64_t frequency = mmaccel_counter_frequency();
  xil_printf("mmaccel benchmark: 64x64 i8xi8->i32\r\n");
  if (mmaccel_runtime_init() != MMACCEL_OK) {
    xil_printf("[TEST FAIL] accelerator version\r\n");
    return 1;
  }
  mmaccel_status_led_set(MMACCEL_LED_CYAN);
  const int32_t cpu_status = mmaccel_matmul_cpu(lhs, rhs, cpu_output);
  const int32_t accelerator_status =
      mmaccel_matmul_accel(lhs, rhs, accelerator_output);
  if (cpu_status != 0 || accelerator_status != 0 || !equal_outputs()) {
    const mmaccel_metrics_t metrics = mmaccel_runtime_last_metrics();
    xil_printf("correctness status: cpu=%ld accelerator=%ld "
               "accel=0x%08x mm2s=0x%08x s2mm=0x%08x debug=0x%08x "
               "pl_cycles=",
               static_cast<long>(cpu_status),
               static_cast<long>(accelerator_status),
               metrics.accelerator_status, metrics.mm2s_status,
               metrics.s2mm_status, metrics.accelerator_debug);
    print_u64(metrics.pl_cycles);
    xil_printf("\r\n");
    xil_printf("[TEST FAIL] correctness\r\n");
    mmaccel_status_led_set(MMACCEL_LED_RED);
    return 1;
  }

  for (size_t i = 0; i < kWarmups; ++i) {
    mmaccel_matmul_cpu(lhs, rhs, cpu_output);
    if (mmaccel_matmul_accel(lhs, rhs, accelerator_output) != 0) {
      xil_printf("[TEST FAIL] accelerator warmup\r\n");
      mmaccel_status_led_set(MMACCEL_LED_RED);
      return 1;
    }
  }

  xil_printf("backend,iteration,a53_cycles,nanoseconds,pl_cycles,status,checksum\r\n");
  const uint32_t expected_checksum = checksum(cpu_output);
  mmaccel_status_led_set(MMACCEL_LED_BLUE);
  for (size_t i = 0; i < kSamples; ++i) {
    const uint64_t begin = mmaccel_read_cycles();
    const int32_t status = mmaccel_matmul_cpu(lhs, rhs, cpu_output);
    const uint64_t elapsed = mmaccel_read_cycles() - begin;
    cpu_samples[i] = elapsed;
    print_csv("cpu", i, elapsed, 0, status, checksum(cpu_output), frequency);
  }
  mmaccel_status_led_auto();
  for (size_t i = 0; i < kSamples; ++i) {
    const uint64_t begin = mmaccel_read_cycles();
    const int32_t status = mmaccel_matmul_accel(lhs, rhs, accelerator_output);
    const uint64_t elapsed = mmaccel_read_cycles() - begin;
    const mmaccel_metrics_t metrics = mmaccel_runtime_last_metrics();
    accelerator_samples[i] = elapsed;
    const uint32_t actual_checksum = checksum(accelerator_output);
    print_csv("accelerator", i, elapsed, metrics.pl_cycles, status,
              actual_checksum, frequency);
    if (status != 0 || actual_checksum != expected_checksum) {
      xil_printf("[TEST FAIL] measured iteration\r\n");
      mmaccel_status_led_set(MMACCEL_LED_RED);
      return 1;
    }
  }
  print_summary("cpu", cpu_samples, frequency);
  print_summary("accelerator", accelerator_samples, frequency);
  mmaccel_status_led_set(MMACCEL_LED_GREEN);
  const uint32_t led_control = mmaccel_status_led_control();
  xil_printf("status_led,0x%08x\r\n", led_control);
  if (led_control != 0x00000102U) {
    mmaccel_status_led_set(MMACCEL_LED_RED);
    xil_printf("[TEST FAIL] status LED readback\r\n");
    return 1;
  }
  xil_printf("[TEST PASS] mmaccel_benchmark\r\n");
  return 0;
}
