# APEX V3.0 ISA and system interface, revision 2

> **Centralized Definition:** All 58 instruction encodings, architectural parameters, registers, host commands, status codes, and memory map constants are defined in [`apex_isa.json`](../apex_isa.json) and generated deterministically by [`tools/gen_isa.py`](../tools/gen_isa.py) into `src/include/apex_config.vh`, `src/include/apex_isa.vh`, `src/include/apex_registers.vh`, `src/include/apex_memory_map.vh`, `src/include/apex_host_commands.vh`, and `tools/apex_isa_defs.py`. Run `python tools/gen_isa.py --check` to verify byte-for-byte consistency.

The 16-bit ISA uses one shared 128-word image (`APEX_IMEM_WORDS = 128`, 2×256-byte physical banks) and five independent contexts: lanes `0..3` have 8-bit accumulators and context `4` is the 32-bit scalar. Upper bits of a lane accumulator are always zero. Instructions are stored low byte first, addressed by word. Numeric instruction fields below are hexadecimal. Reserved fields must be zero. A trap terminates that context and marks its job faulty. The host can stop all jobs with `ABORT`. Dedicated outputs (`G8..G14`) retain the previous `idle_value` until driven on the next job, reset, or aborted. Initialize each protocol's idle levels before asserting its external enable.

---

## Dispatch

A `SUBMIT` atomically claims a free slot, the requested contexts and all of their configured outputs or returns `BUSY` (`0x05`). No waiting queue. Per-context entry defaults to `ACTIVATE`'s entry when configured as `0xFF`. Each launch resets the local accumulator, condition, cursor, loop and return state. A fair circular selector (`apex_fetch_arbiter`) skips stopped, timed-busy, and barrier-waiting contexts. One synchronous IMEM read followed by one execute cycle gives at most 33 million instructions/s total at the unverified 66 MHz target, or 6.6 million per context under equal five-way load before stalls. Control register traffic (`request`) pauses issue and retries fetch cleanly. Timed edges run every system clock in `apex_wave`. Program writes never modify active code. `ACTIVATE` requires idle execution (`quiescent == 1`). Restart selects a new default entry; `SUBMIT` starts execution.

A context runs until `HALT`, trap, `ABORT` or scalar `FORWARD`. Falling through the end of active IMEM (`!instruction_valid` or `ip[7] == 1`) traps with `0xFC` (`APEX_FAULT_OOB`). One return address per context (`CALL`/`RET`; nested `CALL` traps `0xFD`, and `tools/apex_asm.py` statically rejects reachable nested `CALL` and `CALL` at PC 127). Cooperative loops can run indefinitely. A job retains its slot until `RELEASE`. A fault ends the affected context; siblings finish independently. `ABORT` (`0x0F0C = 0xA5`) cancels all jobs in progress. Poll results to distinguish a partial transfer from success. No interrupt preemption.

---

## Encoding (58 Distinct Instruction Forms)

All 58 binary instruction forms are preserved across both RTL (`src/include/apex_isa.vh`) and the Python assembler (`tools/apex_isa_defs.py`). Note that `WAVE SPI` and `WAVE SPI0` are mnemonic aliases for mode `1` (`0x7100`).

| Word (Hex) | Assembly | Sub-forms / Fields | Effect |
|---|---|---|---|
| `0000`–`000D` | `HALT`, `NOP`, `RET`, `GET`, `PUT`, `NEXT`, `REWIND`, `ID`, `LEN`, `PACK`, `CSLOW`, `CSHIGH`, `ODBIT`, `INBIT` | `SYS` (`op=0x0`, `func12=0..13`, 14 forms) | `HALT` (0) retire & stop; `NOP` (1) advance; `RET` (2) return & clear link (empty link traps); `GET` (3) load slot byte; `PUT` (4) store `ACC[7:0]` (traps in multi-reader broadcast); `NEXT` (5) advance by stride (saturates at end); `REWIND` (6) reset cursor to base; `ID` (7) context index; `LEN` (8) whole packet length; `PACK` (9) scalar-only `(ACC<<8)\|byte`; `CSLOW` (10) pull bidir CS low; `CSHIGH` (11) release CS; `ODBIT` (12) open-drain TX `ACC[7]` on `DATA` & shift left (`G0..G7`); `INBIT` (13) sample `DATA` into `ACC[0]` & shift left (`G0..G7`) |
| `1iii` | `LDI i` | `op=0x1`, `imm=0..4095` (1 form) | Unsigned 12-bit immediate into `ACC` (truncated to 8 bits on lanes `0..3`) |
| `2fii` | `ADD`, `SUB`, `AND`, `OR`, `XOR`, `SHL`, `SHR`, `EQ` | `op=0x2`, `f=0..7` (8 forms), `imm=0..255` (`0..31` for `SHL`/`SHR`) | Modular arithmetic/logic/shift/compare (`EQ` yields `0` or `1`); `SHL`/`SHR` with `imm > 31` trap `0xFD` |
| `30rr` / `31rr` | `LD r` / `ST r` | `op=0x3`, `sub=0..1` (2 forms) | Shared scratch `r=0..3`. `LD` also reads `4=BUSY`, `5=EVENTS`, `6=ERROR`, `7=CURSOR`, `8=SENSE`, `9=TAG`. `ST` zero-extends lane data (`r=0..3` only) |
| `4caa` | `JMP`, `JZ`, `JNZ`, `MORE`, `END`, `JERR`, `CALL` | `op=0x4`, `c=0..6` (7 forms), `target=0..127` | Unconditional, `ACC==0`, `ACC!=0`, cursor in bounds, cursor at end, last timed error, single-level subroutine call |
| `5fr0` | `LOW`, `HIGH`, `FLOAT`, `DRAIN`, `SAMPLE`, `WAIT0`, `WAIT1` | `op=0x5`, `f=0..6` (7 forms), `r[5:4]=0..3` (`DATA=0`, `SIDE=1`, `SENSE=2`, `GO=3`) | `LOW`/`HIGH` push-pull (`r=0..1`); `FLOAT`/`DRAIN` open-drain OE control (`r=0..1`, `G0..G7` only); `SAMPLE` (`r=0..2`); `WAIT0`/`WAIT1` suspend until level or timeout (`r=0..3`) |
| `6iii` | `DELAY ticks` | `op=0x6`, `ticks=1..4095` (1 form) | Sleep `1..4095` system ticks in local `apex_wave` FSM (excluding subsequent dispatch) |
| `7m00` | `WAVE m` | `op=0x7`, `m=0..10` (11 forms) | `0=UART` TX 8N1, `1=SPI`/`SPI0` mode 0, `2=PWM8`, `3=RX` UART 8N1, `4=PWM16` (scalar), `5=MANCHESTER`, `6=PAIR` (16b pulse from 2 slot bytes), `7=SPI1`, `8=SPI2`, `9=SPI3`, `10=SYNC` (group rendezvous) |
| `80bb` / `81bb` | `SIGNAL b` / `ACK b` | `op=0x8`, `sub=0..1` (2 forms), `b=0..15` | Set / clear event bit `b` (`0..4` done, `5..9` fault, `10..15` software). Simultaneous `SIGNAL` wins over `ACK` |
| `9pss` | `MONITOR pin, source` | `op=0x9`, `p=0..14`, `src=0..26` (1 form) | Lease output `p=0..14` for `ACC[15:0]` clocks (`!= 0`). `src`: `0..4` running, `5..9` timed busy, `10` IRQ, `11..26` events `0..15`. Conflict or active monitor traps `0xFD` |
| `A00m` | `FORWARD mask` | `op=0xA`, `mask=1..15` (1 form) | Scalar only. End scalar and hand modified slot to free lanes in broadcast mode with same tag |
| `B0ii` / `C0aa` | `COUNT i` / `LOOP target` | `op=0xB` / `op=0xC`, `i=0..255`, `target=0..127` (2 forms) | Load 8-bit loop count; `LOOP` decrements nonzero count and branches if original count `> 1` |
| `D0bb` | `FAIL code` | `op=0xD`, `code=1..255` (1 form) | Nonzero 8-bit application fault detail |

`WAIT` and `WAVE` clear the context's local `ERROR` on issue. `WAIT` expiry and UART `RX` framing/timeout errors set `ERROR = 1`. Use explicit `JERR` + `FAIL` when a protocol error should fail the job.

---

## Dynamic GPIO Port Drivers & Direction Enforcement

In RTL (`src/gpio/`), `apex_gpio_alloc`, `apex_gpio_port_driver`, and `apex_gpio_router` implement modular read/write port drivers over the shared 20-GPIO pool:

| Pad Group | Logical IDs | Physical Pads | Direction Mode | Dynamic Switching & Retention | Illegal Assignment Rejection |
|---|---|---|---|---|---|
| Bidirectional | `G0..G7` | `uio_in[7:0]`, `uio_out[7:0]`, `uio_oe[7:0]` | `BIDIR` / `OUT` / `IN` | `uio_oe[i]` switches `0 <-> 1` per `clk` edge from `apex_decoder` (`LOW`, `HIGH`, `FLOAT`, `DRAIN`, `ODBIT`, `CSLOW`, `CSHIGH`), `apex_wave` FSMs (`UART`, `SPI0..3`, `PWM8/16`, `MANCHESTER`, `PAIR`, `SYNC`), `MONITOR`, and `IRQ`. Releases `oe=0` on `FLOAT`, `CSHIGH`, `ODBIT` (`acc[7]==1`), `HALT`, trap, `ABORT`, or `!rst_n \|\| !ena`. | Simultaneous driver overlap rejected (`BUSY` on `SUBMIT`/`IRQ_CFG`, `0xFD` trap on `MONITOR`/`FORWARD`); same-context `DATA`/`SIDE`/`CS` overlap rejected at config (`BAD_RANGE`). |
| Dedicated Output | `G8..G14` | `uo_out[7:1]` | `OUT` only (no `oe` pad) | Always physically enabled when `rst_n && ena`. Normal `HALT` captures last driven level into `idle_value` (`G8..G14` only) until reassigned, reset, or aborted. | Config (`0x3x00`/`0x3x0C`) rejects `G8..G14` for `SENSE`, `CS`, `GO` (`BAD_RANGE`). Decoder traps `0xFD` on `FLOAT`, `DRAIN`, `ODBIT`, `INBIT`, `SAMPLE`, `WAIT0`, `WAIT1`, `WAVE RX`, or `LD SENSE` bound to `G8..G14`. Assembler `.port ..., IN/BIDIR` rejects `G8..G14`. |
| Dedicated Input | `G15..G19` | `ui_in[7:3]` | `IN` only (never driven) | Sampled through 2-FF `sync_a`/`sync_b` in `tt_um_apex`; mapped to `samples_flat` by `apex_gpio_port_driver`. | Config rejects `G15..G19` for `DATA`, `SIDE`, `CS`, `IRQ` (`BAD_RANGE`). Decoder traps `0xFD` on `MONITOR` pin `>= 15` or output ops on unconfigured (`31`) pins. Assembler `.port ..., OUT/BIDIR` rejects `G15..G19`. |

- **`ABORT` (`0x0F0C = 0xA5`) vs `HALT`:** `ABORT` synchronously clears `gpio <= 0`, `gpio_oe <= 0`, and `idle_value <= 0` on that clock edge. Clean `HALT` updates `idle_value` for the retiring context's `outputs[id]` so `G8..G14` retain idle polarity while `G0..G7` release `uio_oe`.

---

## Host Extension to SPI.md

Wire framing, CRC-16/CCITT-FALSE (`0xFFFF`, `0x1021`), and reply retention remain unchanged (`version 3.0/SPI.md`). Command and status codes are defined in `src/include/apex_host_commands.vh` and `src/include/apex_memory_map.vh`:

- **Commands:** `0x00 FETCH`, `0x01 READ`, `0x02 WRITE`, `0x03 SUBMIT`, `0x04 RELEASE`, `0x05 ACTIVATE`, `0x06 SNAPSHOT`.
- **Status Codes:** `0x00 NOT_READY`, `0x01 OK`, `0x02 BAD_FRAME`, `0x03 BAD_COMMAND`, `0x04 BAD_RANGE`, `0x05 BUSY`, `0x06 INCOMPLETE`, `0x07 JOB_FAULT`.
- **Reply Header (bytes 0..7):** `[status, echoed_tag, slot (0xFF if none), free_credits, payload_len, done_mask[4:0], fault_mask[4:0], detail]`, followed by 16 payload bytes and CRC-16.
- **Per-context Profile (`0x3x00`, `len=12`):** `[data_pin, side_pin, sense_pin, entry, period_lo, period_hi, high0_lo, high0_hi, high1_lo, high1_hi, timeout_lo, timeout_hi]`. Requires `period >= 8` (and even for SPI/Manchester), `0 < high0, high1 < period` for PWM/PAIR.
- **Per-context Extension (`0x3x0C`, `len=2`):** `[cs_pin (0..7 or 31, != DATA/SIDE), go_pin (0..7, 15..19, or 31)]`.
- **SUBMIT (`0x2000..0x2300` unicast, `0x2E00` group, `0x2F00` scalar):** `len=1..16`, `flags=0` broadcast/unicast, `flags=1` striped across selected lanes (must divide `len` equally).
- **Slots (`0x5000..0x5300`):** `READ len=16` returns progress/status while busy or full result + masks after completion; `RELEASE len=0` frees a completed slot by matching `tag`.
- **Global (`0x0F00..0x0F1C`):** `0x0F00 SNAPSHOT` (`len=16`), `0x0F04 IRQ_CFG` (`len=3`: `[irq_pin, mask_lo, mask_hi]`), `0x0F08 EVT_CLR` (`len=2`), `0x0F0C ABORT` (`len=1`, `0xA5`), `0x0F10..0x0F1C SCRATCH0..3` (`len=4` little-endian).
- **Fault Detail Codes:** `0xFC` (`OOB`), `0xFD` (`ILLEGAL`), `0xFE` (`ABORT`), `0x01..0xFB` (`FAIL` byte).
