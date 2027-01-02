# APEX version 3.0 — living architecture questions and decisions

**2 January 2027 · V3.0 architecture baseline · RTL bring-up · [First interface contract](SPI.md)**

This is the running record for future sessions. Append dated answers to the log, update the decision table and mark superseded choices. The earlier `APEX_AGENT_HANDOFF.md` is a 1 January snapshot. This record takes precedence for later owner decisions. A recommended default remains open until accepted.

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

The ten answers resolve the V3.0 direction. Interpret the numbered options against the ten-question list. A single hardware fetch/decode engine shares the instruction stream issue bandwidth among the independent program counters previously requested. There is no separate lane fetch unit. The exact ISA encodings remain to be validated with program listings.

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
  3  32-bit scalar proposal    four 8-bit lanes + local FSMs ┘
                        ↕
       common GPIO, timed MONITOR and optional IRQ
          8 bidirectional + 7 output + 5 input
```

**One instruction at a time, overlapping operations.** The host loads a common assembly image. The single fetch/decode engine selects one runnable context in round-robin order, reads its PC and tags the result with the context. A branch changes only the selected PC. An I²C wait parks its lane until feedback or timeout. Other contexts keep issuing and local timers continue without a fetch for every edge. Preserve loop and wait state per context. Squash stale fetches after redirects or activation. At one accepted fetch per cycle, five ready contexts at 66 MHz have an ideal share of 13.2 million fetches/s each before stalls. Verify actual latency. The scalar handles wider values, control flow and complex routines. Start with 32-bit scalar operations matching the control bus and evaluate a narrower implementation against area. Use shared ISA primitives and restrict unsupported lane operations explicitly.

**Packet ownership.** Atomic submission never exposes a partial packet. Modes use one destination, identical bytes for each selected consumer, or successive bytes assigned cyclically to selected lanes in increasing order. Uneven synchronous stripes are rejected initially. Independent jobs have separate lengths, tags, profiles, clocks implemented as enables, and status. Preserve active unrelated lanes. Time multiplexing applies to frames, not fixed time slots on every wire.

### Host allocation and live operation

**Accepted.** The [competition pad budget](https://blog.janestreet.com/protocol-emulator-asic-competition/) is 24 digital pads, excluding system clock and reset. One four-wire SPI target carries program writes, commands, data, status snapshots and replies. No permanent host IRQ or programming UART is reserved. A temporary monitor or configured IRQ consumes available device positions while enabled. The host can always poll over SPI. Internal interrupts remain available to the contexts. UART remains a programmable device protocol.

| Function | Proposed physical assignment | Count |
|---|---|---:|
| Host SPI inputs | ui_in[0] SCK, ui_in[1] MOSI, ui_in[2] CS_N | 3 |
| Host SPI output | uo_out[0] MISO | 1 |
| G0–G7 | uio[7:0] bidirectional | 8 |
| G8–G14 | uo_out[7:1] output only | 7 |
| G15–G19 | ui_in[7:3] input only | 5 |

All 20 peripheral positions share a pin router. Instructions bind validated roles. Reject direction mismatches and conflicting drivers before launch. Open drain requires a bidirectional pin and external pull-up. Release enables on reset and deselection. Dedicated MISO cannot be tri-stated. Use a point-to-point host connection or external isolation.

### Safe runtime programming

**Accepted requirement.** The host can upload while active jobs run. Program chunks, data submissions and status reads share SPI in time. The parser operates independently of all five PCs. No reset or host pin reassignment is required to upload.

**Proposed update sequence, pending activation policy.**

1. Use the program region to stage a new image without changing code visible to any running or suspended PC. Consider two banks behind one logical instruction space. Only one image supplies instructions at a time. Alternatively evaluate dedicated staging and a controlled copy. No private lane program memory is required.
2. Interleave complete program packets and data packets, with individual tags and replies. Validate the staged image size, valid words, entry points, bounds and checksum or readback. A truncated upload leaves the active image intact.
3. On ACTIVATE, stop new job admission and request safe points from all contexts. Drain pending RX stores, reach safe pin boundaries and account for sleeping contexts and outstanding instruction reads. A continuous loop needs a cooperative safe point or bounded abort policy. If activation times out, report BUSY and keep the old image valid. Maintain SPI access throughout.
4. Switch only at a coherent boundary. Invalidate stale fetches and old return state, reinitialize all PCs to valid entries or idle, preserve completed result slots and reopen admission. A per-lane hot swap while other contexts stay on an old image needs an explicit version and resource-lifetime design.

## Accepted resource map

A[15:12] is region, A[11:8] destination, A[7:0] byte offset. Resource windows reserve addresses, not physical storage. Reject holes and out-of-range offsets. Peripheral addresses such as I²C 0x48 belong in a profile or job argument.

| Address | Function |
|---|---|
| 0x0F00–0x0FFF | Global control, version, capabilities, shared scratch, credits and events |
| 0x1000 and 0x1100 | Shared IMEM at 0x1000. Reserve 0x1100 for possible update staging. Depth undecided |
| 0x2000, 0x2100, 0x2200, 0x2300 | Submit to lane 0, 1, 2, 3 respectively |
| 0x2E00 and 0x2F00 | Masked group and direct scalar job |
| 0x3000–0x33FF | Per-lane configuration and live status, 256-byte stride |
| 0x4F00–0x4FFF | Pin roles and ownership |
| 0x5000–0x53FF | Four candidate result slots, metadata, data and release |
| 0x6F00–0x6FFF | Global FSM state, event rules and optional scheduling |

## Transport and data slots

The [SPI contract](SPI.md) fixes the first RTL wire format. The packet scheduler and channel opcodes outside the initial loader remain planned. Use little-endian instruction bytes and MSB-first bits on each SPI byte.

### Slot vocabulary

| Field | Meaning | Example |
|---|---|---|
| Slot ID | Physical buffer currently holding data | Slot 0 can be reused after release |
| Tag | Logical transaction identity chosen by host | 0x31 tells software which request completed |
| Mask | Requested participating lanes | 0011 selects lanes 0 and 1. 0101 selects 0 and 2 |
| Status | Lifecycle and outcome | FILLING, READY, OWNED, COMPLETE or ERROR |
| Done mask | Selected lanes that have finished successfully | 0001 means lane 0 finished |
| Fault mask | Selected lanes reporting an error | 0010 means lane 1 failed |
| Length and valid bytes | Declared count versus bytes actually assembled | 12 received out of 16 prevents publication |

For a unicast request the mask must match the destination. For a group require a nonempty mask. For scalar or management commands use a documented zero-mask convention. The mask selects participants. The profile decides whether to broadcast all bytes or stripe successive bytes across participants. Unselected idle lanes get no launch or edges. Never stop an unrelated active transfer merely because its bit is absent.

Four 16-byte slots are provisional. For full duplex reserve a separate RX slot before launching, limiting four slots to two such jobs. A short three-byte packet commits after all three bytes and a valid frame boundary. A fixed 128-bit profile requires 16. Transmission cannot be undone by rolling back the slot. Record partial progress on a fault.

### Worked time-multiplexed example

```text
Host SPI time → SUBMIT A | FETCH A | SUBMIT B | FETCH B | status reads …
A   SUBMIT 31 2E 00 10 03 P0 00   payload 00 01 02 … 0F  CRC16
B   SUBMIT 32 22 00 04 04 P1 00   payload AA BB CC DD  CRC16
```

Numbers are hex. SUBMIT, P0 and P1 are symbolic. A reserves slot 0 and starts lanes 0 and 1 after all 16 bytes commit. P0 stripes even byte indices to UART 0 at 115200 and odd indices to UART 1 at 9600. B reserves slot 1 and targets lane 2 for a four-byte SPI shift if its pins are free. Serial packets arrive one after another. The external jobs can overlap. Lane 3 stays idle.

A needs about 0.695 ms on lane 0 and 8.33 ms on lane 1 for eight 8N1 bytes each. When lane 0 finishes, A.done is 0001. It becomes 0011 only when lane 1 finishes. B can finish earlier. The host identifies it by tag 0x32. Success requires a nonzero active mask, all selected done bits and no selected fault. Keep these masks per job so reused lanes cannot complete older jobs.

## MONITOR and configurable interrupt

Proposed assembly form `MONITOR source, profile, duration` selects an internal signal or bit field (busy, done, fault, FSM phase, sampled feedback or pending IRQ) and a prevalidated group of output-capable GPIOs. Duration is a positive system-cycle count. Start at successful grant, drive a registered sample each cycle for that count, then end the lease and restore the saved idle configuration. A zero duration or unsupported selection is illegal. A busy pin causes a conflict without changing any owner. No takeover of a live protocol, host SPI, or an enabled IRQ output. Only a quiescent pin can be borrowed. Reset, abort or deselection cancels monitoring and restores safe outputs. No instruction encoding is assigned yet.

IRQ is an optional registered level from enabled pending events. Allocate a free output exclusively while configured. No output grant is needed for internal interrupts or SPI polling. With one IRQ pin and two diagnostic outputs active, 17 of 20 positions remain for other functions. Test simultaneous events, exact duration, conflict, expiry, reset and IRQ reconfiguration.

## Reading FSM state without interrupting every bit

Each local FSM owns its state. Expose read-only views through the shared register decoder. Avoid a software copy loop or multiple writers to one register. Proposed views are GLOBAL_STATUS, BUSY_MASK, EVENT_PENDING, IRQ_MASK, SLOT_STATE, LANE_STATE, BIT_COUNT, BYTE_COUNT, LAST_ERROR, CURRENT_TAG and GPIO_OWNER. Keep four general-purpose scratch words separate from hardware-owned status. Support scalar register reads through an indexed LDR or equivalent read-status suboperation. Names below are pseudocode.

```text
SNAPSHOT                   # freeze a coherent view, keep hardware running
LDR   ACC, EVENT_PENDING
TEST  ACC, FAULT_MASK
JMP   nonzero, recover
LDR   ACC, SLOT_STATE[0]
ACK   handled_events       # write one to clear only consumed events
```

A single read returns a snapshot at acceptance. A multiword read should capture the requested group on one system clock with a sequence number, or retry if a version counter changed. Keep the snapshot stable through the host read. Decide storage cost, timeout and sharing of the snapshot between clients. Clear only consumed flags. A simultaneous new event wins. Use a completion record for events that must be counted. Interrupt on completion, fault or a configurable threshold. Repetitive bit transitions stay local. Reading shared status over SPI is the recommended live diagnostic path. It cannot capture every 66 MHz state transition. Cycle-accurate trace requires a separate buffered trace design.

## Timing and transmission estimates

At 66 MHz, one system cycle is about 15.15 ns. The [competition FAQ](https://blog.janestreet.com/protocol-emulator-asic-competition/) confirms a 60 MHz board clock and separately cites an estimated 66 MHz output limit. Neither proves 66 MHz timing closure. Keep rate parameters programmable.

**Can SPI run faster than the core?** A device using external SCK to capture a serial stream can have SCK above its internal processing clock if its physical interface, CDC and buffering are designed for it. The current single-clock oversampling proposal cannot. For a minimum of eight system cycles per SCK half-period at 50% duty, the arithmetic ceiling is 66/16 = 4.125 MHz, or 3.75 MHz at 60 MHz. Real duty cycle, CS margins, synchronizer latency, MISO launch and board delay must also pass. Begin at 1 MHz and qualify 3 MHz. An APEX-generated SPI controller clock using one system cycle per half-period has a separate ideal upper bound of 33 MHz before any I/O or execution margins.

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

## Implementation sequence

1. SPI transport and live program upload with atomic activation. See [contract](SPI.md).
2. Shared fetch/decode and per-context control, including blocked-lane and branch hazards. Validate assembly listings and cycle counts before assigning binary fields.
3. Packet slot ownership, GPIO allocation, timed monitor, events and optional IRQ. Verify concurrent protocols with pin decoders.
4. Measure each addition against the 0.80 mm² budget and 66 MHz target. A maximum-depth 128 × 16-bit active image plus staging, four slots and four shared words costs 592 raw bytes before metadata, timers, contexts and control. Depth is an engineering starting point, subject to synthesis.

### Answer log

* 2 January 2027 — Latest ten answers incorporated above. The earlier one-PC and multi-decoder alternatives are superseded. SPI always live, one shared fetch/decode, context-local PCs, time-limited MONITOR and configurable IRQ. The SPI slice starts RTL first.


* 2 January 2027 — Confirmed four-wire SPI for live program upload, packets and status. The remaining 20 pads are for devices. Each lane branches independently from shared IMEM while the scalar continues. This supersedes the separate loader and single-PC options.

* 2 January 2027 — Owner requested the project subfolder `version 3.0/`, a full 24-pad accounting and one shared instruction memory with programmable sequences for scalar and lane work. The previous separate execution and upload assumptions remain subject to review.

* 2 January 2027 — Owner accepted shared flexible pins, concurrent scalar and accelerator operation, local FSMs, shared status reads and the region-based memory structure. Added DShot and the V3.1 software protocol target. Packet bytes and remaining alternatives are under review.
