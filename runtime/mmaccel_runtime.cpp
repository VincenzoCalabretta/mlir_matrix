#include "runtime/mmaccel_runtime.h"

#include "xil_cache.h"
#if !defined(__aarch64__)
#include <chrono>
#endif
#include <stddef.h>
#include <stdint.h>

namespace {

constexpr uintptr_t kAcceleratorBase = 0xA0000000U;
constexpr uintptr_t kDmaBase = 0xA0010000U;
constexpr size_t kElements = 64U * 64U;
constexpr size_t kInputBytes = kElements * 2U;
constexpr size_t kOutputBytes = kElements * sizeof(int32_t);
constexpr uint32_t kHardwareVersion = 0x00010000U;

constexpr uintptr_t kControl = 0x00;
constexpr uintptr_t kStatus = 0x04;
constexpr uintptr_t kCyclesLo = 0x08;
constexpr uintptr_t kCyclesHi = 0x0c;
constexpr uintptr_t kVersion = 0x10;
constexpr uintptr_t kDebug = 0x14;
constexpr uintptr_t kLedControl = 0x18;
constexpr uint32_t kLedOverrideEnable = 1U << 8;

constexpr uintptr_t kMm2sControl = 0x00;
constexpr uintptr_t kMm2sStatus = 0x04;
constexpr uintptr_t kMm2sAddress = 0x18;
constexpr uintptr_t kMm2sAddressMsb = 0x1c;
constexpr uintptr_t kMm2sLength = 0x28;
constexpr uintptr_t kS2mmControl = 0x30;
constexpr uintptr_t kS2mmStatus = 0x34;
constexpr uintptr_t kS2mmAddress = 0x48;
constexpr uintptr_t kS2mmAddressMsb = 0x4c;
constexpr uintptr_t kS2mmLength = 0x58;

constexpr uint32_t kDmaRun = 1U << 0;
constexpr uint32_t kDmaReset = 1U << 2;
constexpr uint32_t kDmaHalted = 1U << 0;
constexpr uint32_t kDmaIdle = 1U << 1;
constexpr uint32_t kDmaErrors = 0x00000770U;
constexpr uint32_t kAccelDone = 1U << 2;
constexpr uint32_t kAccelProtocolError = 1U << 3;

alignas(64) int8_t input_packet[kInputBytes];
mmaccel_metrics_t last_metrics{};

inline volatile uint32_t &reg(uintptr_t address) {
  return *reinterpret_cast<volatile uint32_t *>(address);
}

bool wait_reset_clear(uintptr_t control) {
  const uint64_t deadline = mmaccel_read_cycles() + mmaccel_counter_frequency();
  while ((reg(kDmaBase + control) & kDmaReset) != 0U) {
    if (mmaccel_read_cycles() >= deadline)
      return false;
  }
  return true;
}

bool wait_running(uintptr_t status) {
  const uint64_t deadline = mmaccel_read_cycles() + mmaccel_counter_frequency();
  while ((reg(kDmaBase + status) & kDmaHalted) != 0U) {
    if (mmaccel_read_cycles() >= deadline)
      return false;
  }
  return true;
}

void program_address(uintptr_t low_register, uintptr_t high_register,
                     uintptr_t address) {
  reg(kDmaBase + low_register) = static_cast<uint32_t>(address);
  reg(kDmaBase + high_register) = static_cast<uint32_t>(address >> 32U);
}

int32_t return_error(int32_t error) {
  reg(kAcceleratorBase + kLedControl) =
      kLedOverrideEnable | static_cast<uint32_t>(MMACCEL_LED_RED);
  return error;
}

}  // namespace

extern "C" uint64_t mmaccel_read_cycles(void) {
#if defined(__aarch64__)
  uint64_t value;
  __asm__ volatile("isb; mrs %0, cntvct_el0" : "=r"(value));
  return value;
#else
  return static_cast<uint64_t>(
      std::chrono::duration_cast<std::chrono::nanoseconds>(
          std::chrono::steady_clock::now().time_since_epoch())
          .count());
#endif
}

extern "C" uint64_t mmaccel_counter_frequency(void) {
#if defined(__aarch64__)
  uint64_t value;
  __asm__ volatile("mrs %0, cntfrq_el0" : "=r"(value));
  return value;
#else
  return 1000000000ULL;
#endif
}

extern "C" int32_t mmaccel_runtime_init(void) {
  reg(kAcceleratorBase + kControl) = 2U;
  mmaccel_status_led_auto();
  if (reg(kAcceleratorBase + kVersion) != kHardwareVersion)
    return return_error(MMACCEL_ERR_VERSION);
  return MMACCEL_OK;
}

extern "C" int32_t mmaccel_runtime_submit(const int8_t *lhs,
                                            const int8_t *rhs,
                                            int32_t *output) {
  mmaccel_status_led_auto();
  if ((reinterpret_cast<uintptr_t>(lhs) & 63U) != 0U ||
      (reinterpret_cast<uintptr_t>(rhs) & 63U) != 0U ||
      (reinterpret_cast<uintptr_t>(output) & 63U) != 0U)
    return return_error(MMACCEL_ERR_ALIGNMENT);

  for (size_t i = 0; i < kElements; ++i) {
    input_packet[i] = lhs[i];
    input_packet[kElements + i] = rhs[i];
  }
  Xil_DCacheFlushRange(reinterpret_cast<INTPTR>(input_packet), kInputBytes);
  Xil_DCacheFlushRange(reinterpret_cast<INTPTR>(output), kOutputBytes);

  reg(kDmaBase + kMm2sControl) = kDmaReset;
  reg(kDmaBase + kS2mmControl) = kDmaReset;
  if (!wait_reset_clear(kMm2sControl) || !wait_reset_clear(kS2mmControl))
    return return_error(MMACCEL_ERR_DMA_RESET);

  reg(kAcceleratorBase + kControl) = 2U;
  reg(kDmaBase + kS2mmControl) = kDmaRun;
  if (!wait_running(kS2mmStatus))
    return return_error(MMACCEL_ERR_DMA_RESET);
  program_address(kS2mmAddress, kS2mmAddressMsb,
                  reinterpret_cast<uintptr_t>(output));
  reg(kDmaBase + kS2mmLength) = static_cast<uint32_t>(kOutputBytes);

  reg(kAcceleratorBase + kControl) = 1U;
  reg(kDmaBase + kMm2sControl) = kDmaRun;
  if (!wait_running(kMm2sStatus))
    return return_error(MMACCEL_ERR_DMA_RESET);
  program_address(kMm2sAddress, kMm2sAddressMsb,
                  reinterpret_cast<uintptr_t>(input_packet));
  reg(kDmaBase + kMm2sLength) = static_cast<uint32_t>(kInputBytes);

  const uint64_t deadline = mmaccel_read_cycles() + mmaccel_counter_frequency();
  uint32_t accelerator_status;
  uint32_t mm2s_status;
  uint32_t s2mm_status;
  do {
    accelerator_status = reg(kAcceleratorBase + kStatus);
    mm2s_status = reg(kDmaBase + kMm2sStatus);
    s2mm_status = reg(kDmaBase + kS2mmStatus);
    if (((mm2s_status | s2mm_status) & kDmaErrors) != 0U)
      break;
    if (mmaccel_read_cycles() >= deadline) {
      last_metrics.accelerator_status = accelerator_status;
      last_metrics.mm2s_status = mm2s_status;
      last_metrics.s2mm_status = s2mm_status;
      last_metrics.accelerator_debug = reg(kAcceleratorBase + kDebug);
      const uint32_t cycles_hi = reg(kAcceleratorBase + kCyclesHi);
      const uint32_t cycles_lo = reg(kAcceleratorBase + kCyclesLo);
      last_metrics.pl_cycles =
          (static_cast<uint64_t>(cycles_hi) << 32U) | cycles_lo;
      reg(kAcceleratorBase + kControl) = 2U;
      reg(kDmaBase + kMm2sControl) = kDmaReset;
      reg(kDmaBase + kS2mmControl) = kDmaReset;
      return return_error(MMACCEL_ERR_TIMEOUT);
    }
  } while ((accelerator_status & kAccelDone) == 0U ||
           (mm2s_status & kDmaIdle) == 0U ||
           (s2mm_status & kDmaIdle) == 0U);

  last_metrics.accelerator_status = accelerator_status;
  last_metrics.mm2s_status = mm2s_status;
  last_metrics.s2mm_status = s2mm_status;
  last_metrics.accelerator_debug = reg(kAcceleratorBase + kDebug);
  const uint32_t cycles_hi = reg(kAcceleratorBase + kCyclesHi);
  const uint32_t cycles_lo = reg(kAcceleratorBase + kCyclesLo);
  last_metrics.pl_cycles = (static_cast<uint64_t>(cycles_hi) << 32U) | cycles_lo;

  if (((mm2s_status | s2mm_status) & kDmaErrors) != 0U)
    return return_error(MMACCEL_ERR_DMA);
  if ((accelerator_status & kAccelProtocolError) != 0U)
    return return_error(MMACCEL_ERR_PROTOCOL);

  Xil_DCacheInvalidateRange(reinterpret_cast<INTPTR>(output), kOutputBytes);
  return MMACCEL_OK;
}

extern "C" void mmaccel_status_led_auto(void) {
  reg(kAcceleratorBase + kLedControl) = 0U;
}

extern "C" void mmaccel_status_led_set(mmaccel_led_color_t color) {
  reg(kAcceleratorBase + kLedControl) =
      kLedOverrideEnable | (static_cast<uint32_t>(color) & 7U);
}

extern "C" uint32_t mmaccel_status_led_control(void) {
  return reg(kAcceleratorBase + kLedControl);
}

extern "C" mmaccel_metrics_t mmaccel_runtime_last_metrics(void) {
  return last_metrics;
}
