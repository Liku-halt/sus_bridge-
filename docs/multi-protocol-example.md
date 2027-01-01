# One sample, two outputs and one host interrupt

> Historical V2 example. Its separate pin groups, dual programs, timings and descriptor values are superseded for new work. Use the [current proposal](architecture.md) instead.

Worked example for the proposed APEX V2 design, based on sections 3, 6–9 and 11 of the implementation plan. The [repository architecture](architecture.md) is still a draft. This example defines a test case for future RTL. The short programs use illustrative assembly syntax.

## Scenario

A sensor raises DRDY when it has a fresh byte. It presents the first bit when selected and shifts out an MSB-first byte on a read-only SPI link. Assume a device that requires no command, holds MISO stable throughout SCK high, and accepts the timing below. APEX sends the sample to a UART logger and a four-lane test receiver. The host gets one completion notification after both outputs finish.

| Wire | Owner and role |
|---|---|
| `ui_in[0..2]`, `uo_out[0]` | Host SPI SCK, MOSI, CS_N and MISO for configuration and readback |
| `ui_in[3]` | Sensor DRDY, selected by EVENT_PIN_SEL = 0 |
| `uio[4]` / C0 | Scalar UART TX, idle high |
| `uio[5]` / C1 | Sensor MISO, input only |
| `uio[6]` / C2 | Scalar sensor SCK, idle low |
| `uio[7]` / C3 | Scalar sensor CS_N, idle high |
| `uio[3:0]`, `uo_out[2]` | Vector data lanes 3–0 and shared V_SIDE strobe, initially low |
| `uo_out[1]` | Level interrupt to the host processor |

Use an external pull-up on sensor CS_N so the device stays deselected while reset releases the bidirectional pins. The sensor clock and strobe are GPIO waveforms. All internal logic uses the system clock and clock enables.

## 1. Configure over host SPI

1. Reset, keep both engines stopped and disable the FSM. Reset releases output enables, clears events and stops execution. Set C outputs to 0x9 and direction mask to 0xD so C1 remains an input. Keep vector enables clear and V_SIDE low.
2. Set DATA0 to `0x34120000` and DATA1 to `0x00000200`. The high two bytes of DATA0 are example channel metadata. DATA1 supplies the UART stop bit.
3. Load the programs below into C_IMEM and V_IMEM. At a proposed 20 MHz set C_TICK_DIV = 86 and V_TICK_DIV = 19. Read back the configuration.
4. Load F_CFG while disabled, reset the FSM state to S0, select DRDY and establish its low baseline. Clear stale pending events before enabling the source. Set IRQ_MASK to `0x40C0` for completion and the two engine faults, or `0xC0C0` to include FSM/SPI diagnostics. Enable the FSM. Keep DRDY inactive until armed.

## 2. Scalar service routine

The synchronized DRDY rising edge sets event 8. The FSM acknowledges it and starts the stopped scalar engine at PC 0. This is event-driven dispatch. There is no specified interrupt vector, saved PC, nesting or return-from-interrupt instruction.

```text
 0  LDI   1, 0                 # clear previous sample
 1  IO    OUT, 0x8, 0x0        # assert CS_N
 2  COUNT 8
 3  IO    OUT, 0x4, 0x4        # SCK high
 4  SHIFT 1, IN_LEFT, pin1     # sample synchronized MISO
 5  IO    OUT, 0x4, 0x0        # SCK low
 6  LOOP  3
 7  IO    OUT, 0x8, 0x8        # release CS_N
 8  STR   1, DATA0, low16      # publish sample before signaling
 9  SIGNAL 12                  # wake the vector path
10  SHIFT 1, SHL               # bit 0 becomes the UART start bit
11  ALUR  1, OR, DATA1.low16    # bit 9 becomes the stop bit
12  COUNT 10
13  SHIFT 1, OUT_LSB, pin0     # UART TX
14  LOOP  13
15  HALT                       # C_DONE, keep TX high
```

For sample `0x53`, the sensor sends `01010011`. DATA0 becomes `0x34120053`. The UART frame in the accumulator is `0x02A6`. On the wire the logger sees start `0`, data `11001010` in time order and stop `1`. The receiver reconstructs `0x53`.

All 16 slots are used. A command phase, checksum or timeout would require a different program or more storage. The scalar uses one accumulator, so the SPI receive and UART transmit portions are sequential.

## 3. Vector program

```text
0  LDR   0xF, DATA0
1  DIR   0xF, 0xF
2  COUNT 8
3  SHIFT 0xF, OUT_MSB
4  IO    SIDE, 0, 1
5  IO    SIDE, 0, 0
6  LOOP  3
7  HALT
```

The test receiver samples one bit per lane on each rising strobe. After eight strobes it should decode lanes 0–3 as `53 00 12 34` in hex. This synchronous link has one shared strobe. It does not provide four independent SPI controllers. HALT leaves the last lane values driven and V_SIDE low.

## 4. FSM descriptors

Each 16-bit entry stores event number [15:12], condition [11:10], true destination [9:7], false destination [6:4] and action [3:0]. The FSM checks one entry per system clock. False conditions below hold state without executing an action.

| State | Condition | Action on true | Next | Draft word |
|---|---|---|---|---|
| S0 | DRDY rising pending, bit 8 | Clear 8 and start C | S1 | `8489` |
| S1 | Sample available, bit 12 | Clear 12 and start V | S2 | `C51A` |
| S2 | V_DONE, bit 4 | Clear 4 | S3 | `45A7` |
| S3 | C_DONE, bit 5 | Clear 5 | S4 | `5637` |
| S4 | Always true | Set notification 14 | S5 | `0EC8` |
| S5 | Notification 14 cleared | None | S0 | `E850` |
| S6, S7 | Always false | None | Hold | `0360`, `03F0` |

This variant adds an acknowledgement state to the plan's example so the host can read the sample before another job overwrites it. C_DONE remains pending if the scalar finishes first. If the vector finishes first, S3 waits for the UART. The host must leave bits 4, 5, 8 and 12 to the FSM.

## 5. Host interrupt and recovery

The event controller computes `IRQ = (EVENT_PENDING & IRQ_MASK) != 0`. The mask affects only the host line. A new event wins over a same-cycle clear. Reading pending flags or executing WAIT leaves them set.

1. On IRQ, read EVENT_PENDING at `0x0020` and the relevant status registers over SPI. Fetch each delayed response with NOP. Handle faults before completion.
2. On success, read DATA0 at `0x0040` **before** writing `0x4000` to EVENT_CLEAR at `0x0028`. The line drops when no masked event remains. S5 can now return to S0.
3. For an engine fault, the normal completion event may never arrive. Disable the FSM, record status, force safe outputs, correct the cause and reset/rearm. For bit 15 inspect both FSM status and SPI diagnostics. Use a host deadline to detect a stalled job.
4. One new DRDY edge during a job can remain pending until S0. Multiple edges can merge, and the event flag stores no sample bytes. Require the sensor to hold data until read or add buffering for lossless acquisition.

## 6. Expected timing and checks

With a 50 ns system clock, a scalar tick takes 4.35 µs. The sensor loop takes four ticks per bit, about 57.47 kHz. UART uses two ticks per bit, about 114,943 baud. The vector tick is 1 µs. Its 36 ticks overlap the scalar UART work. No host SPI commands are required between DRDY and completion.

| Scalar tick, first instruction = 1 | Expected observation |
|---|---|
| 37 | Sample stored |
| 38 | Event 12 posted |
| 42 | UART start bit |
| 60 | UART stop bit begins |
| 62 | HALT after a full stop bit |

The 62 scalar ticks represent 269.7 µs of nominal execution. Trigger synchronization, start phase and FSM notification add latency. A software walkthrough checked byte packing for all 256 samples and both completion orders. These are predicted results. RTL tests must independently decode both interfaces, check the strobe count, inject faults, exercise reset and verify that no new job starts before acknowledgement.
