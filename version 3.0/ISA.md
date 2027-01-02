# APEX V3.0 ISA and system interface, revision 2

Implementation contract recorded before system RTL. The 16-bit ISA uses one shared 128-word image and five independent contexts. Contexts 0–3 have eight-bit accumulators and context 4 is the 32-bit scalar. Upper bits of a lane accumulator are always zero. Instructions are stored low byte first, addressed by word. Numeric instruction fields below are hexadecimal. Reserved fields must be zero. A trap terminates that context and marks its job faulty. The host can stop all jobs with ABORT. Dedicated outputs retain the previous idle value until driven on the next job. Initialize each protocol's idle levels before asserting its external enable.

## Dispatch

A SUBMIT atomically claims a free slot, the requested contexts and all of their configured outputs or returns BUSY. No waiting queue. Per-context entry defaults to ACTIVATE's entry. Each launch resets the local accumulator, condition, cursor, loop and return state. A fair circular selector skips stopped and sleeping contexts. One synchronous IMEM read followed by one execute cycle gives at most 33 million instructions/s total at 66 MHz, 6.6 million per context under equal five-way load before stalls. Control register traffic may retry a fetch. Timed edges run every system clock. Program writes never modify active code. ACTIVATE requires idle execution. Restart selects a new default entry, SUBMIT starts execution.

A context runs until HALT, trap, ABORT or scalar forwarding. Falling through the end traps (including PC 127). One return address per context. Cooperative loops can run indefinitely. A job retains its slot until RELEASE. A fault ends the affected context, siblings finish independently. ABORT cancels all jobs in progress. Poll results to distinguish a partial transfer from success. No interrupt preemption.

## Encoding

| Word | Assembly | Effect |
|---|---|---|
| 0000 / 0001 / 0002 | HALT / NOP / RET | Retire and stop / advance / return and clear link. Empty return traps |
| 0003 / 0004 | GET / PUT | Load current slot byte / replace it from ACC low byte. PUT traps in broadcast groups with multiple readers |
| 0005 / 0006 | NEXT / REWIND | Advance by stride (saturate at end) / reset to first assigned byte |
| 0007 / 0008 | ID / LEN | Context index / whole packet length into ACC |
| 0009 | PACK | Scalar only, append current packet byte to ACC by shifting ACC left eight and ORing in the byte. Cursor unchanged |
| 1iii | LDI i | Unsigned 12-bit immediate, truncated on lanes |
| 2fii | ADD, SUB, AND, OR, XOR, SHL, SHR, EQ | f=0..7 in that order. Immediate byte. Shifts use 0..31. EQ returns 0 or 1. Modular arithmetic |
| 30rr / 31rr | LD r / ST r | Shared scratch r=0..3. LD also allows 4 busy bits, 5 event bits, 6 most recent wait/RX error, 7 cursor, 8 synchronized sense pin, 9 tag. ST zero-extends lane data |
| 4caa | JMP, JZ, JNZ, MORE, END, JERR, CALL | c=0..6 respectively. Word target 0..127. MORE means cursor in bounds. JERR tests last timed error. Nested CALL traps |
| 5fr0 | LOW, HIGH, FLOAT, DRAIN, SAMPLE, WAIT0, WAIT1 | f=0..6 respectively. r=0 data, 1 side, 2 sense. LOW/HIGH push-pull outputs. FLOAT releases a bidirectional pin. DRAIN pulls it low. SAMPLE replaces ACC. WAIT suspends this context until level or timeout. Use DRAIN/FLOAT for I²C |
| 6iii | DELAY ticks | Sleep 1..4095 system ticks, excluding subsequent dispatch |
| 7m00 | WAVE m | 0 UART TX 8N1, 1 SPI mode 0 exchange MSB first, 2 timed eight-bit pulse train, 3 UART RX 8N1, 4 timed 16-bit pulse train from scalar. Uses ACC. SPI/RX replace ACC. Check JERR or LD 6 after RX |
| 80bb / 81bb | SIGNAL b / ACK b | Set / clear event b=0..15. Bits 0..4 completion, 5..9 faults, 10..15 software. Set wins simultaneous clear |
| 9pss | MONITOR pin, source | Lease output p=0..14 for ACC low 16 clocks, nonzero. Source 0..4 running, 5..9 timed busy, 10 IRQ, 11..26 event 0..15. Conflict traps. No takeover |
| A00m | FORWARD mask | Scalar only. End scalar and hand the modified packet to selected free lanes in broadcast mode with the same tag. Conflict or zero mask traps |
| B0ii / C0aa | COUNT i / LOOP target | Load 8-bit count. LOOP decrements nonzero count, branches if original count > 1 |
| D0bb | FAIL code | Nonzero 8-bit application fault. Use after protocol-specific recovery |

WAIT and wave clear the local error on issue. WAIT expiry and UART framing or timeout set it. Use explicit FAIL if the error should fail the job. Raw I/O instruction spacing includes scheduler delays. A pulse train uses programmable high durations for zeros and ones inside a fixed total period. It inserts no instruction gaps within one WAVE. No dedicated DShot opcode. Branches and software delays are not a guarantee of constant edge intervals.

## Host extension to SPI.md

Wire framing, CRC and reply retention stay unchanged. Loader ops retain their existing replies. Other commands use status codes 01 OK, 02 malformed, 03 unsupported, 04 range/permission, 05 busy, 06 incomplete and 07 job fault. Reply tag echoes request. The next six fields are slot (FF outside a job), free credits, payload length, done bits, fault bits and detail. Masks use bit 4 for scalar in replies. Status is observed at request acceptance. Admission returns post-allocation credits. An invalid command cannot consume a slot. All unused header fields are zero.

* WRITE 02 or READ 01 at 0x3000 + context × 0x100 uses exactly 12 bytes. In order these are data pin, side pin, sense pin (31 means absent), entry (FF default), period low/high, zero high time low/high, one high time low/high, wait timeout low/high. Pins 0–7 bidirectional, 8–14 output, 15–19 input. Data and side reserve outputs for the whole live context. Sense can share an input. Profiles cannot be edited while running. Unconfigured contexts default to absent pins and default entry. Period units are clocks per bit. Timeout zero waits indefinitely. Input synchronization and output registration add latency. Require period ≥ 8 and even for SPI, and 0 < high < period for pulses.
* SUBMIT 03, unique live tag, length 1..16, payload in byte order. Addresses 2000..2300 step 100 unicast with matching one-hot mask, 2E00 group with nonzero 4-bit mask, 2F00 scalar with mask zero. Profile byte 0 uses the configured per-context profile. Flags=0 broadcast or unicast. Flags=1 striped group with equal byte counts per participant. No implicit lockstep after admission. For receiving, send placeholder bytes then PUT. Results overwrite slot bytes in place. The idle scalar can be used concurrently.
* READ 01 at 5000..5300 step 100, length 16, returns the whole valid prefix with its actual result length after completion. Before completion reports BUSY and progress only. RELEASE 04 length 0 requires the original tag and finished slot. GET outside packet bounds traps. Firmware must not reuse a tag until release.
* SNAPSHOT 06 at 0F00 requests length 16, no payload. Reply bytes are running mask, timed busy mask, events low/high, allocated slots, IRQ pin, monitor pin, monitor source, PCs 0..4, valid program flag, IRQ mask low/high. PC byte MSB flags invalid fall-through. Per-context READ at 3x04 length 8 returns PC, cursor, slot, flags and ACC little-endian (flags bits 0 running, 1 timed busy, 2 error). READ 5000 uses detail byte for the last job error.
* WRITE 0F04 length 3 sets IRQ pin (31 disables), mask low/high. WRITE 0F08 length 2 clears events by mask. WRITE 0F0C length 1 value A5 aborts running contexts, cancels monitor and releases device outputs. READ/WRITE 0F10,14,18,1C use four little-endian bytes per scratch register.
* SPI MISO is uo_out[0]. ui_in bits 0/1/2 are SCK/MOSI/CS_N. Device pin 0 maps to uio[0], 8 to uo_out[1], 15 to ui_in[3]. Unused outputs drive low. Dedicated data output holds UART idle high after a successful TX until reassigned. Bidirectional pins release on completion. Use external pull-ups for released idle-high wires. Disable/reset invalidates the image and clears all grants. No PLL logic is synthesized. Use only the system clock and synchronous enables.

## Revision 2 — protocol primitives and simultaneous operation

These additions use previously reserved fields. The four hardware slots remain 16 bytes each. For a longer stream submit consecutive fragments, check each completion tag and retain application-level length in the host. A stream is atomic only within each fragment.

| Encoding | Instruction | Definition |
|---|---|---|
| 000A | CSLOW | Pull an allocated bidirectional CS pin low. External pull-up required |
| 000B | CSHIGH | Release CS. HALT, fault, abort and reset release it too |
| 000C | ODBIT | Open-drain transmit ACC bit 7 on DATA, then shift ACC left. Requires a bidirectional output |
| 000D | INBIT | Append sampled DATA to ACC by shifting left one. Requires a bidirectional DATA pin |
| 5530 / 5630 | WAIT0 GO / WAIT1 GO | Wait on the optional synchronized trigger pin. Existing deadline applies |
| 7500 | WAVE MANCHESTER | MSB first. First half equals data, second half inverted. Even period. Return low |
| 7600 | WAVE PAIR | 16 pulse bits from current and next assigned packet bytes, high byte first, no cursor change. Any context |
| 7700 / 7800 / 7900 | WAVE SPI1 / SPI2 / SPI3 | SPI CPOL/CPHA 01, 10, 11. SPI or SPI0 uses 00. Set the idle clock level before CS. Distinct chip select and clock pins |
| 7A00 | WAVE SYNC | Lane group rendezvous. Start one MSB-first mode-0 byte per participating lane on the same edge. Use equal periods, one SIDE clock owner and absent SIDE on the others. No RX writeback. Use identical rendezvous counts or ABORT a stalled job |

READ/WRITE at 0x3x0C (context x=0..4, exactly 2 bytes) configures CS index 0..7 or 31 for none, followed by GO index 0..7, 15..19 or 31. Both default to 31. The main 12-byte profile and this extension must reserve distinct driven pins. Edits are rejected during a live job. GO is input-only and may be shared. A GO wait aligns eligibility, not the subsequent instruction issue. SYNC provides simultaneous edges. Firmware must configure common periods for synchronized jobs. Pin examples and electrical requirements are in [PROTOCOLS.md](PROTOCOLS.md).

**Fault detail.** FC indicates execution beyond the active image. FD indicates an illegal operation, role or conflicting grant. FE indicates host abort. FAIL records a nonzero application byte. Reserve these diagnostic codes in applications. The final failing context determines the detail byte. The fault mask identifies all affected participants.

**SYNC isolation.** Only live participants in the same slot may release a waiting group. If a peer leaves early, a new job on the same lane cannot substitute for it. The remaining waiters stay parked until ABORT. Use matching rendezvous counts and a host watchdog when using SYNC. ABORT affects all running jobs.
