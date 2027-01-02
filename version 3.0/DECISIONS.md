# APEX version 3.0 — living architecture questions and decisions

**V3.0 modular RTL & macro toolchain · ISA revision 2 · [RTL schematic](SCHEMATIC.svg) · [Modular architecture](ARCHITECTURE_MODULAR.md) · [Programming manual](PROGRAMMING_MANUAL.md) · [Test evidence](../reports/verification.md)**

This is the running record for future sessions. Append dated answers to the log, update the decision table and mark superseded choices. The [current handoff](../APEX_AGENT_HANDOFF.md) summarizes the 2 January Icarus checkpoint and keeps the 1 January exploration in a historical appendix. A recommended default remains open until accepted.

## How we got here

| When | Question | Answer and lesson |
|---|---|---|
| Initial scaffold | What are we building? | A programmable protocol bridge for Jane Street × Tiny Tapeout on IHP CMOS5L. It controls pins with predictable timing and translates transactions between peripherals. The initial tree contains documentation and placeholders. |
| V2 handbook | Do we need separate processors and pins? | The old version used independent programs and fixed groups. It illustrated events and shifts but tied up pins and duplicated control. Retire that allocation and its numerical opcodes and register offsets. |
| ProTENS comparison | How do narrow host writes populate wide records? | Stage bytes in a private slot and publish only a complete transaction. Track identity and length so retries cannot combine different records. Keep the processor-facing adapter separate. AXI4-Lite is the maximum future AMBA scope. |
| PIO comparison | Why execute instructions in a bridge? | Pin timing, ACK, branches and timeouts require decisions. RP2350 PIO has independently branching machines. Our smaller proposal offloads bounded timed operations to local machines. Independent rates alone do not require separate instruction streams. |
| 1 January | Which targets matter? | 66 MHz design target, 0.80 mm² project budget, one shared pin pool, address-selected packets, runtime programs, masked groups and feedback. All performance figures are estimates. |
| 2 January | Can the scalar and accelerator run together? | Yes. Let the scalar execute a direct routine while selected lanes transfer on disjoint outputs. Use local FSMs for repetitive phases, and report completion or errors instead of requesting software service for every bit. |
| 2 January | Which version owns protocols? | V3.0 establishes the programmable architecture. V3.1 targets the protocol program suite including DShot. Use representative programs to validate V3.0 primitives before freezing hardware. |

## Architecture baseline for RTL

The ten answers resolve the V3.0 direction. Interpret the numbered options against the ten-question list. A single hardware fetch/decode engine shares the instruction stream issue bandwidth among the independent program counters previously requested. There is no separate lane fetch unit. See the [implemented ISA and register map](ISA.md), [illustrated protocol run](PROTOCOLS.md) and [assembler](../tools/apex_asm.py) for the current contract. The older design proposals below describe how the choices arose.

| Answer | V3.0 decision |
|---|---|
| 1 | One always-live four-wire SPI target for instructions, packet data, addressing, results and status. No dedicated programming UART. |
| 2 | MONITOR temporarily assigns eligible traffic GPIOs to live diagnostics. SPI snapshot reads remain available. |
| 3 | Local FSMs execute timed operations independently. One fetch/decode unit serves the scalar and four lane contexts. |
| 4 | Unicast, broadcast and striped data. Time-multiplexed host frames can produce simultaneous protocols on different pins. |
| 5 | One logical IMEM. Halt at a safe boundary for actual replacement. Keep upload live through staging. Single issue, dispatch decision, then lane or wide scalar execution. |
| 6 | Four shared 128-bit packet slots with metadata. |
| 7 | Engineering choice delegated. Use CRC-16/CCITT-FALSE on every SPI request and reply, including FETCH. |
| 8 | Internal events, polling and optional IRQ on a configurable output. No permanently assigned interrupt pad. |
| 9 | Programmable assembly routines for DShot and the other V3.1 targets. Validate timing before committing to individual variants. |
| 10 | PLL selected as the intended clock multiplication option for physical evaluation. Single clock input and enables in synthesizable RTL. A qualified clock source is an integration dependency. |

### Three-part architecture

```text
  Four-wire SPI → validated frame → address router → packet slots / register views
                        │                                   ↕
                  live staging                       status and events
                        ↓ safe activation                   ↑
  1  Shared IMEM → one fetch and decode engine              │
                   ↑ scalar PC + lane PCs 0–3              │
                        ↓ context ID + decoded operation    │
  2  Decision logic → branch, wait, mask, check hazards and reserve pins
                        ↓                                   │
  3  32-bit scalar context    four 8-bit lanes + local FSMs ┘
                        ↕
       common GPIO, timed MONITOR and optional IRQ
          8 bidirectional + 7 output + 5 input
```

**One instruction at a time, overlapping operations.** The host loads a common assembly image. The single fetch/decode engine selects one runnable context in round-robin order, reads its PC and tags the result with the context. A branch changes only the selected PC. An I²C wait parks its lane until feedback or timeout. Other contexts keep issuing and local timers continue without a fetch for every edge. Each context retains loop, link and wait state. Issue uses one synchronous fetch cycle and one execute cycle. At 66 MHz that gives at most 33 million instructions/s shared, or 6.6 million each under equal five-way load before stalls. The scalar handles 32-bit operations through the shared datapath. The lanes retain the low 8 bits on writeback.

**Packet ownership.** Atomic submission never exposes a partial packet. Modes use one destination, identical bytes for each selected consumer, or successive bytes assigned cyclically to selected lanes in increasing order. Uneven synchronous stripes are rejected initially. Independent jobs have separate lengths, tags, profiles, clocks implemented as enables, and status. Preserve active unrelated lanes. Time multiplexing applies to frames, not fixed time slots on every wire.

### Host allocation and live operation

**Accepted.** The [competition pad budget](https://blog.janestreet.com/protocol-emulator-asic-competition/) is 24 digital pads, excluding system clock and reset. One four-wire SPI target carries program writes, commands, data, status snapshots and replies. No permanent host IRQ or programming UART is reserved. A temporary monitor or configured IRQ consumes available device positions while enabled. The host can always poll over SPI. Internal interrupts remain available to the contexts. UART remains a programmable device protocol.

| Function | RTL assignment | Count |
|---|---|---:|
| Host SPI inputs | ui_in[0] SCK, ui_in[1] MOSI, ui_in[2] CS_N | 3 |
| Host SPI output | uo_out[0] MISO | 1 |
| G0–G7 | uio[7:0] bidirectional | 8 |
| G8–G14 | uo_out[7:1] output only | 7 |
| G15–G19 | ui_in[7:3] input only | 5 |

All 20 peripheral positions share a pin router. Instructions bind validated roles. Reject direction mismatches and conflicting drivers before launch. Open drain requires a bidirectional pin and external pull-up. Release enables on reset and disable. Deasserting SPI CS_N ends a frame while jobs continue. Dedicated MISO cannot be tri-stated. Use a point-to-point host connection or external isolation.

### Safe runtime programming

**Accepted requirement.** The host can upload while active jobs run. Program chunks, data submissions and status reads share SPI in time. The parser operates independently of all five PCs. No reset or host pin reassignment is required to upload.

**Implemented update sequence**

1. Upload to the 256-byte staging bank starting at 0x1100. Both banks map to one logical execution space. Writes append at the next exact byte offset. A new offset-zero write starts over.
2. Check each CRC-protected reply, optionally read back staging and interleave unrelated complete frames. The currently executing bank remains unchanged.
3. ACTIVATE requires the exact image length, a valid entry, no running contexts, no outstanding fetch and no active MONITOR lease. A BUSY reply keeps the staged bytes. Stop submitting new work and retry after drain. ABORT explicitly cancels all running work, including indefinite waits.
4. A successful swap invalidates old fetches, clears events and output idle values, selects the default entry, and leaves completed slots available. Review per-context entry overrides and pin profiles before the next SUBMIT. There is no per-lane live patch.

## Accepted resource map

A[15:12] is region, A[11:8] destination, A[7:0] byte offset. Only the offsets in [ISA.md](ISA.md) and [SPI.md](SPI.md) are implemented. The I²C example encodes device address 0x48 in assembly.

| Address | Function |
|---|---|
| 0x0F00–0x0FFF | SNAPSHOT at 00, IRQ at 04, clear events at 08, ABORT at 0C, scratch at 10/14/18/1C |
| 0x1000 and 0x1100 | Active and staging banks, 128 × 16 bits each |
| 0x2000, 0x2100, 0x2200, 0x2300 | Submit to lane 0, 1, 2, 3 respectively |
| 0x2E00 and 0x2F00 | Masked group and direct scalar job |
| 0x3000–0x34FF | Lanes 0–3 and scalar 4, profile at 00, state at 04 and CS/GO at 0C |
| 0x4F00–0x4FFF | Reserved. Profiles and the allocator implement ownership |
| 0x5000–0x53FF | Four result slots, metadata, data and release |
| 0x6F00–0x6FFF | Reserved. Use SNAPSHOT and per-context state |

## Transport and data slots

The [SPI contract](SPI.md) fixes the first RTL wire format. The top-level router dispatches program requests to the store and packet, control and snapshot operations to the core. Use little-endian instruction bytes and MSB-first bits on each SPI byte.

### Slot vocabulary

| Field | Meaning | Example |
|---|---|---|
| Slot ID | Physical buffer currently holding data | Slot 0 can be reused after release |
| Tag | Logical transaction identity chosen by host | 0x31 tells software which request completed |
| Mask | Requested participating lanes | 0011 selects lanes 0 and 1. 0101 selects 0 and 2 |
| Status | Lifecycle and outcome | Slot READ returns BUSY, OK or job fault |
| Done mask | Selected lanes that have finished successfully | 0001 means lane 0 finished |
| Fault mask | Selected lanes reporting an error | 0010 means lane 1 failed |
| Length and valid bytes | Declared count versus bytes actually assembled | 12 received out of 16 prevents publication |

For a unicast request the mask must match the destination. For a group require a nonempty mask. For scalar or management commands use a documented zero-mask convention. The mask selects participants. Group flags byte 00 selects broadcast and 01 stripes successive bytes across participants. Profile byte must be zero. Unselected idle lanes get no launch or edges. Never stop an unrelated active transfer merely because its bit is absent.

Four 16-byte slots store results in place. The host sends placeholders for receive-only jobs. A three-byte packet commits after all three bytes and a valid frame boundary. Faults can leave partial modifications, so inspect both masks before using the result.

### Worked time-multiplexed example

[Four real SUBMIT headers and the resulting signals](PROTOCOLS.md) reproduce the five-context test. Tag 31 stripes four bytes across lanes 0 and 1. Tag 32 exchanges four SPI bytes on lane 2. Tag 33 reads two sensor bytes on lane 3. Tag 34 sends an independent 16-byte scalar message. The hex tags stay associated with their slots even if one lane finishes and starts another job. All participants in a WAVE SYNC must reach the same number of barriers. A later job cannot release an earlier barrier.

## MONITOR and configurable interrupt

One `MONITOR pin, source` leases an output-capable pin for ACC[15:0] clocks. The source selects a running bit, timed-busy bit, IRQ level or event. The GPIO router registers the sample and then returns to idle. An invalid duration or busy pin traps. Reset, disable or ABORT cancels the lease. Example entry 40 in [bridge.asm](../programs/bridge.asm) drives the scalar running bit on G12 for 24 cycles.

The optional IRQ level is the OR of the pending events selected by the IRQ mask. Write a free output and mask to 0x0F04. Pin 31 disables it. With one lease and one IRQ pin, 18 shared positions remain. Polling consumes no extra pads. Events latch completions, faults and software signals. They do not preempt the scalar. A scalar routine can use LD EVENTS, test bits, branch and ACK. Multiple occurrences can coalesce, so use the tag and slot masks for individual completions.

## Reading FSM state without interrupting every bit

SNAPSHOT at 0x0F00 captures one coherent 16-byte reply while jobs continue. READ 0x3x04 returns one context's PC, cursor, slot, flags and accumulator. Separate reads can reflect different cycles. LD BUSY, LD EVENTS, LD ERROR, LD CURSOR, LD SENSE and LD TAG access hardware status. Lane reads truncate to eight bits. Four shared 32-bit words at 0x0F10 through 0x0F1C hold software data. The host clears selected events at 0x0F08. Local FSMs handle individual transitions without interrupts. Raw phase counters and buffered pin traces are outside the host interface.

## Timing and transmission estimates

At 66 MHz, one system cycle is about 15.15 ns. The [competition FAQ](https://blog.janestreet.com/protocol-emulator-asic-competition/) confirms a 60 MHz board clock and separately cites an estimated 66 MHz output limit. Neither proves 66 MHz timing closure. Keep rate parameters programmable.

**Can SPI run faster than the core?** A device using external SCK to capture a serial stream can have SCK above its internal processing clock if its physical interface, CDC and buffering are designed for it. The current single-clock oversampling implementation cannot. For a minimum of eight system cycles per SCK half-period at 50% duty, the arithmetic ceiling is 66/16 = 4.125 MHz, or 3.75 MHz at 60 MHz. Real duty cycle, CS margins, synchronizer latency, MISO launch and board delay must also pass. Begin at 1 MHz and qualify 3 MHz. Device SPI uses an even period of at least eight system clocks. At 66 MHz this gives an encoding limit of 8.25 MHz. Feedback, synchronization and pad delays constrain the usable rate.

**Clock multiplication check.** XOR of ideal 50% duty-cycle clocks separated by 90 degrees produces a 2× waveform. At 66 MHz that requires a controlled 3.788 ns phase shift. A register shifted by one whole input period gives no such phase. Unequal gate delays, voltage, temperature, process and routing variation can distort pulse widths. RTL delay operators are simulation constructs. See [UCSB frequency multipliers](https://web.ece.ucsb.edu/Faculty/rodwell/Classes/ece218c/notes/frequency_multipliers.pdf) and [LibreLane timing closure](https://librelane.readthedocs.io/en/latest/usage/timing_closure/index.html).

The owner selected the PLL path. No qualified CMOS5L clock macro or lock model has been identified here. Per AGENTS.md do not generate an internal clock in RTL. Use a single supplied system clock and enables. Physical evaluation must resolve reference, ratio, lock/reset behavior, bypass, jitter, clock constraints, macro license, area, power and precheck before relying on a multiplied clock. Retain 66 MHz as the target with 60 MHz fallback. No 132 MHz assumption.

| Host SPI | Raw B/s | 16 payload bytes per 26-byte SUBMIT + 26-byte FETCH |
|---|---:|---:|
| 1 MHz | 125,000 | 38,462 B/s |
| 3 MHz | 375,000 | 115,385 B/s |

416 clocks per pair before gaps, polling or release. Four distinct 115200 UART streams require 46,080 payload B/s. One MHz SPI falls short. A 64-byte upload in four chunks needs 1,664 clocks with replies, excluding activation. A 256-byte image needs 6,656 clocks.

## V3.1 program targets

| Program | Rate target | Nominal 66 MHz timing budget |
|---|---|---|
| UART 8N1 TX/RX | 9600, 115200 and 1 Mbaud | 6875, 573 and 66 clocks per bit |
| SPI controller | Mode 0 at 1 and 3 MHz, then modes 1–3 | 33 and 11 clocks per half-period |
| I²C single controller | 100 and 400 kHz targets | 330/330 and 92/73 low/high cycles before line delays |
| Masked synchronous serial | 1 MHz | 33 clocks per half-period |
| Custom handshake and Manchester | Programmable timeout and 500 kbit/s Manchester | 66 clocks per Manchester half-bit |
| DShot TX | 150, 300, 600 kbit/s | 440, 220 and 110 clocks per bit |
| DShot1200 candidate | 1.2 Mbit/s | 55 clocks per bit, requires waveform margin checks |

[DShot reference](https://ardupilot.org/copter/docs/common-dshot-escs.html). Distinguish bit rate from frame repetition. Validate the selected ESC's pulse widths, checksum, gap, startup and idle requirements independently. Decide whether telemetry or bidirectional operation belongs in V3.1. Use a digital receiver model for initial verification. Reserve no dedicated DShot opcode until the programmable approach has been tried.

**Test programmability before RTL freeze.** A plain fixed-duty shifter cannot express every waveform. Check a generic data-dependent high-time primitive with a fixed total period for DShot, transitions at the half-bit for Manchester, and sample/wait/timeout plus open-drain release for I²C. Verify scalar instruction overhead, timer quantization and actual pin edges. For new protocols within those primitives, upload custom assembly and profiles. A new physical layer or unsupported timing may still require external hardware or an architectural change.

## V3.0 Modularization, Centralized ISA & Macro Toolchain Decisions

Following the initial monolithic `apex_core.v` V3.0 baseline, four structural decisions were recorded in [ARCHITECTURE_MODULAR.md](ARCHITECTURE_MODULAR.md) and implemented across RTL, tooling, and verification:

| Decision Area | V3.0 Choice | Rationale & Contract |
|---|---|---|
| **Centralized ISA** | Single machine-readable [`apex_isa.json`](../apex_isa.json) + [`tools/gen_isa.py`](../tools/gen_isa.py) | Generates Verilog-2005 `` `define `` headers (`src/include/*.vh`) and `tools/apex_isa_defs.py` deterministically. Eliminates duplicate hardcoded encodings across RTL and Python; verified byte-for-byte via `--check`. All 58 16-bit binary forms preserved. |
| **RTL Modularization** | Decompose `apex_core.v` into `bus/`, `scalar/`, `memory/`, `event_controller/`, and `gpio/` alongside `loader/` and `vector/` | Strict single-writer register ownership, packed flattened vectors (`[COUNT*WIDTH-1:0]`) for Verilog-2005 compatibility, zero added pipeline latency (1 fetch + 1 execute cycle), and 13 standalone unit testbenches under `test/unit/`. |
| **Dynamic GPIO Port Drivers** | Modular `apex_gpio_alloc`, `apex_gpio_port_driver`, and registered `apex_gpio_router` | `G0..G7` (`uio_oe[7:0]`) switch dynamically per clock from `apex_decoder` (`LOW`/`HIGH`/`FLOAT`/`DRAIN`/`ODBIT`/`CSLOW`/`CSHIGH`) and `apex_wave` FSMs (`UART`, `SPI0..3`, `PWM8/16`, `MANCHESTER`, `PAIR`, `SYNC`), plus `MONITOR`/`IRQ`. `G8..G14` remain fixed outputs retaining `idle_value` on clean `HALT`; `G15..G19` remain fixed inputs. Illegal direction assignments are rejected at assembly (`.port`), host config (`BAD_RANGE`), and decode (`0xFD`). |
| **Macro Assembler & Libraries** | Extend [`tools/apex_asm.py`](../tools/apex_asm.py) with `.macro`/`.endm`, `.include`, `.equ`, `.port`, `@@local`, AST expressions, `--list`, and static return-link checking | Compiles high-level protocol macro libraries (`programs/lib/*.inc`) and 7 example programs (`programs/examples/*.asm`) strictly down to the 58 hardware encodings within the 128-word IMEM limit, rejecting reachable nested `CALL`s and invalid `.port` directions. |

## Current status and next checks

1. [SPI framing and live program upload](SPI.md), [ISA, assembler and routing](ISA.md), [modular RTL](ARCHITECTURE_MODULAR.md), [macro programming manual](PROGRAMMING_MANUAL.md), and the 11-library / 7-example protocol suite are implemented and verified in Icarus Verilog `0.9.7` via `tools/regress.py` (without Yosys or Vivado).
2. Next, synthesize and run static timing analysis in Vivado / OpenLane / LibreLane for the target FPGA or IHP CMOS5L flow. Measure clock and I/O margins, memory mapping, and cell area. The `66 MHz` clock target and `0.80 mm²` area budget remain **unverified** physical targets.
3. Qualify protocol rates, gaps, fault recovery, and electrical behavior against real peripherals. Defer an AMBA adapter until the standalone SPI bridge has been evaluated physically.

### Answer log

* V3.0 Modular Closure — Centralized all 58 ISA definitions in `apex_isa.json`, decomposed `apex_core.v` into 10 single-writer submodules with packed Verilog-2005 ports, added dynamic decoder/FSM GPIO port drivers, extended `apex_asm.py` with macros/ports/listings, added 11 protocol libraries, 7 example programs, 13 unit testbenches, `tb_directed_v3`, and `tb_examples`, and verified the full suite in Icarus Verilog `0.9.7`. Yosys and Vivado remain unrun.

* 2 January 2027 — Implemented revision 2 of the shared ISA and checked all 58 operation forms at issue in Icarus. Four lanes and a scalar run concurrently with independent PCs and local timing machines. A slot reuse regression protects SYNC isolation. Vivado and physical checks remain separate.

* 2 January 2027 — Latest ten answers incorporated above. The earlier one-PC and multi-decoder alternatives are superseded. SPI always live, one shared fetch/decode, context-local PCs, time-limited MONITOR and configurable IRQ. The SPI slice starts RTL first.


* 2 January 2027 — Confirmed four-wire SPI for live program upload, packets and status. The remaining 20 pads are for devices. Each lane branches independently from shared IMEM while the scalar continues. This supersedes the separate loader and single-PC options.

* 2 January 2027 — Owner requested the project subfolder `version 3.0/`, a full 24-pad accounting and one shared instruction memory with programmable sequences for scalar and lane work. The previous separate execution and upload assumptions remain subject to review.

* 2 January 2027 — Owner accepted shared flexible pins, concurrent scalar and accelerator operation, local FSMs, shared status reads and the region-based memory structure. Added DShot and the V3.1 software protocol target. Packet bytes and remaining alternatives are under review.
