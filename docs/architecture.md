# Architecture and hardware ABI

> New to MLIR? See [mlir_primer.md](mlir_primer.md) for a concept-to-file
> map of the compiler below, and [`../../learn_mlir`](../../learn_mlir) for
> a hands-on tutorial that rebuilds a miniature version of this same
> pipeline step by step.

The project compiles one `mmaccel.matmul` operation into two AArch64 entry
points. The CPU backend expands the operation into signed loop arithmetic. The
accelerator backend calls the bare-metal runtime, which stages operands, manages
cache ownership, programs AXI DMA, and polls the programmable-logic core.

```text
kernel.mlir ── mmaccel-opt ──┬── CPU loops ───────────────┐
                             └── runtime call ──┐          │
                                                ▼          ▼
DDR buffers ⇄ AXI DMA ⇄ 64-bit AXI streams ⇄ 8x8 MAC   A53 benchmark
```

## Numeric and stream contract

- Matrices are exactly 64×64, dense, and row-major.
- A and B contain signed two's-complement INT8 values.
- C contains signed INT32 sums. The maximum possible magnitude for K=64 does
  not overflow INT32.
- MM2S sends all 4,096 bytes of A followed by all 4,096 bytes of B. Every beat
  has `TKEEP=0xff`; `TLAST` appears on the 1,024th beat.
- S2MM receives 4,096 little-endian INT32 results in row-major order. `TLAST`
  appears on the 2,048th beat.

## Register map

The accelerator occupies `0xA0000000..0xA000ffff`; AXI DMA occupies
`0xA0010000..0xA001ffff`.

| Offset | Name | Meaning |
|---:|---|---|
| `0x00` | CONTROL | Write bit 0 for start; bit 1 for soft reset |
| `0x04` | STATUS | Bit 0 idle, bit 1 busy, bit 2 done, bit 3 protocol error |
| `0x08` | CORE_CYCLES_LO | Low half of the latched 100 MHz cycle count |
| `0x0c` | CORE_CYCLES_HI | High half of the cycle count |
| `0x10` | VERSION | Hardware ABI version, currently `0x00010000` |
| `0x14` | DEBUG | Core state and input/output beat counters |
| `0x18` | LED_CONTROL | Bits 2:0 are R/G/B; bit 8 enables software override |

## Status RGB LED

The PL drives ZUBoard user RGB LED D4. In automatic mode it is off during
reset, blue while the accelerator is idle, yellow while a matrix operation is
running, green after completion, and red after a stream protocol error. Error
has priority over the other states. The A53 can write `LED_CONTROL` to override
the automatic color; clearing bit 8 restores automatic mode.

The runtime exposes `mmaccel_status_led_auto()` and
`mmaccel_status_led_set()`. The benchmark uses blue for its CPU-only phase,
returns to automatic mode for accelerator samples, and latches green on a full
pass or red on any failure.

The runtime arms S2MM before MM2S, applies 64-byte cache maintenance, enforces
a one-second architectural-timer deadline, and resets both engines on timeout.
