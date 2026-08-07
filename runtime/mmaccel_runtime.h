#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
  MMACCEL_OK = 0,
  MMACCEL_ERR_VERSION = 1,
  MMACCEL_ERR_ALIGNMENT = 2,
  MMACCEL_ERR_DMA_RESET = 3,
  MMACCEL_ERR_TIMEOUT = 4,
  MMACCEL_ERR_DMA = 5,
  MMACCEL_ERR_PROTOCOL = 6,
};

typedef enum {
  MMACCEL_LED_OFF = 0,
  MMACCEL_LED_RED = 1,
  MMACCEL_LED_GREEN = 2,
  MMACCEL_LED_YELLOW = 3,
  MMACCEL_LED_BLUE = 4,
  MMACCEL_LED_MAGENTA = 5,
  MMACCEL_LED_CYAN = 6,
  MMACCEL_LED_WHITE = 7,
} mmaccel_led_color_t;

typedef struct {
  uint64_t pl_cycles;
  uint32_t accelerator_status;
  uint32_t mm2s_status;
  uint32_t s2mm_status;
  uint32_t accelerator_debug;
} mmaccel_metrics_t;

int32_t mmaccel_runtime_init(void);
int32_t mmaccel_runtime_submit(const int8_t *lhs, const int8_t *rhs,
                               int32_t *output);
void mmaccel_status_led_auto(void);
void mmaccel_status_led_set(mmaccel_led_color_t color);
uint32_t mmaccel_status_led_control(void);
mmaccel_metrics_t mmaccel_runtime_last_metrics(void);
uint64_t mmaccel_read_cycles(void);
uint64_t mmaccel_counter_frequency(void);

#ifdef __cplusplus
}
#endif
