# Instruction set and execution choices

Historical V2 comparison. Use the [V3.0 ISA](../version%203.0/ISA.md), [assembler](../tools/apex_asm.py) and [Icarus record](../reports/verification.md) for the implemented instruction set. The [bridge proposal](architecture.md) describes the earlier design.

## RP2350 PIO versus APEX

| Capability | Raspberry Pi RP2350 PIO | APEX V2 attachment | Proposed bridge revision |
|---|---|---|---|
| Execution | 3 blocks × 4 independent state machines, 12 PCs total | Scalar and vector PCs, four lanes share vector control | One scalar PC, four autonomous timed shifters for bounded operations |
| Instruction store | 32 × 16-bit words shared by four machines per block | 16 scalar + 8 vector words | 32 active words, second bank for runtime updates |
| Instructions | JMP, WAIT, IN, OUT, PUSH, PULL, MOV, IRQ, SET. Delay and side-set share instruction space | 16 major opcodes, including explicit arithmetic and loop count. Side output requires an instruction | Keep timing primitives, add packet and launch operations. Consider concurrent edge and shift if measurements justify it |
| Working state | Per machine, two 32-bit scratch and two 32-bit shift registers | One 16-bit scalar ACC and four 8-bit lane ACCs | Scalar ACC plus separate per-lane 8-bit TX/RX shifters, timing and progress |
| Buffering | Normally four 32-bit TX entries and four RX entries per machine, joinable, DMA pacing | Four shared 32-bit words, no initial FIFO | Four proposed 16-byte shared job slots plus metadata, backpressure and forwarding |
| Timing | Per-machine integer/fractional divider, 16.8 format, instruction delay, simultaneous side-set | Integer engine enables and delay instructions | Integer lane periods, phase counters and timeout. Measure drift before adding fractional division |
| GPIO | Flexible pin mapping including side-set, subject to PIO and device pin range | Fixed groups and side outputs | One 20-position pool, capability checks and exclusive drive grants |
| Synchronization | Eight IRQ flags per block, two processor IRQ lines per block, FIFO conditions and WAIT | 16 sticky events with a host mask | Per-job and per-lane completion, fault records, polling or one optional IRQ |
| Host integration | Memory-mapped on-chip CPU and DMA | Tagged fixed SPI frames | Single SPI loader and packet port, optional AXI4-Lite target build |

RP2350 offers substantially more independent programmable control. APEX's proposed distinction is hardware support for addressing, publishing and forwarding whole packets between timed endpoints, with masked launches from one program. A PIO-based system can implement related behavior with CPU/DMA support. Compare end-to-end results before claiming an advantage.

See the [Raspberry Pi hardware API](https://www.raspberrypi.com/documentation/pico-sdk/hardware.html#hardware_pio), [RP2350 device constants](https://github.com/raspberrypi/pico-sdk/blob/master/src/rp2350/hardware_regs/include/hardware/platform_defs.h), [RP2350 PIO registers](https://github.com/raspberrypi/pico-sdk/blob/master/src/rp2350/hardware_regs/include/hardware/regs/pio.h) and [PIO instruction definitions](https://github.com/raspberrypi/pico-sdk/blob/master/src/rp2_common/hardware_pio/include/hardware/pio_instructions.h). These are reference descriptions only. No upstream code has been imported.

## ISA review by function

V2 used a 4-bit opcode, 4-bit mask/condition and 8-bit argument. Its 16 major codes are occupied. The 4-bit jump target reaches only 16 instructions. Increasing the store to 32 requires 5-bit branch targets. Addressing 20 pins directly needs 5 bits too. A new assembler must reject incompatible images.

| V2 group | What to keep or alter |
|---|---|
| NOP, HALT | Keep explicit terminal state and safe abort. Consider NOP as an alias |
| LDI, ALUI, ALUR | Retain minimal scalar add, subtract, logic and tests for control. Defer four replicated ALUs |
| LDR, STR | Use register selectors for shared state. Protect packet bytes through slot ownership |
| SHIFT, IO, DIR | Operate on logical role indices resolved by a pin profile. Support input sampling and open-drain release |
| WAIT, JMP | Test pin, event, slot and timeout conditions. A blocked WAIT stalls only the scalar. Encode 5-bit targets |
| COUNT, LOOP, DELAY | Preserve predictable instruction costs. Provide long lane timers independently of immediate width |
| SIGNAL | Extend event suboperations to explicit signalling and acknowledgement with clear ownership |

**New semantic operations to evaluate** are TAKE (claim ready job), LAUNCH (submit slot and mask), TEST (inspect completion and faults without blocking), PUBLISH (make valid RX bytes available) and RELEASE (retire a slot). Implement with class-specific instruction layouts, indexed control registers or suboperations. Do not allocate five extra 4-bit major opcodes. Define reserved-field faults, reset state, stalls and cycle costs before assigning binary values.

Use protocol names such as UART_TX, SPI_XFER and I2C_READ as host profile names and assembler macros. They expand into programmable edge, sample, shift, wait and launch primitives. A hardwired opcode for each complete protocol would make it difficult to add an unforeseen format after fabrication.

## Example scheduling sketch

This is pseudocode, not a binary-compatible V2 program. The hardware parser has already validated the frame. The scheduler should present only jobs whose resources can be granted.

```text
next:    TAKE      ready_job             # wait for a committed descriptor
         JMP       direct, bit_program   # route by configured profile
         LAUNCH    slot, mask, profile   # snapshot configuration, start lanes
         JMP       always, next          # lane hardware posts completion

bit_program:
         DRIVE     select, active
         WAIT      ready, deadline
         JMP       timeout, recover
         ... timed shifts and samples ...
         DRIVE     select, idle
         PUBLISH   slot, rx_length
         JMP       always, next

recover: DRIVE     select, idle
         SIGNAL    job_error
         JMP       always, next
```

If the scalar is inside a long direct routine, a new job waits for a service point. The system can capture events meanwhile. If a requirement demands prompt service of two arbitrary control flows, test interleaved PC contexts or a second scalar before adding a full vector instruction stream.

## Freeze criteria

1. Fit a real 8N1 receiver, SPI exchange, I²C repeated-start read and one custom protocol in separate images. Check the combined image needed for the demonstration, including scheduler and recovery.
2. Count cycles from instruction fetch through I/O update for a successful path, longest stall, branch, timeout and register conflict. Define exact divider and edge behavior.
3. Specify bitfields, binary examples, invalid encodings, image versioning and a software reference model. Compare against pin decoders and fault tests before claiming protocol support.
