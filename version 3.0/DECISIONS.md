# APEX version 3.0 — living architecture questions and decisions

**2 January 2027 · Review open · No RTL or frozen binary interface**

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

## Decision table

| Topic | Status | Decision or question |
|---|---|---|
| Instruction storage | Accepted | One shared instruction memory holds scalar and lane routines. An instruction can redirect execution to a sequence of ISA instructions. The scalar and every lane have independent PCs and can branch on local feedback. |
| Parallelism | Accepted direction | Scalar and timed transfer accelerator may run concurrently. The scalar can continue fetching after an accepted launch. |
| Pins | Accepted | One shared GPIO namespace. Instructions select validated pin profiles. No fixed scalar/vector halves. |
| Lane assignment | Working interpretation of A and B | Support one 8-bit shifter on one serial pin and a masked group of shifters on several pins. Also support independent rate profiles and a common start. Confirm exact modes. |
| Memory map | Accepted structure | Retain region, destination and byte offset with future changes through versioned registers. Exact offsets below the regions are provisional. |
| Runtime access | Required | The loader remains reachable while code runs. Protect live instructions. Use four-wire SPI for programming, data and status. No dedicated UART loader. |
| Feedback | Required | Write per-job results and current FSM status into software-visible shared registers. Permit scalar reads and host snapshots. |
| Future protocols | Required goal | Add protocols in assembly within the available timing, electrical, memory, pin and instruction limits. Check those limits for every proposed program. |
| Evidence | Pending | No synthesized area, implemented clock, test pass, qualified interface frequency or DShot waveform is claimed. |

## Functional structure

```text
    Four-wire SPI target, always reachable while enabled
       SCK + MOSI + CS_N in                 MISO out
                          ↕
          frame parser / address decoder / replies
            │                 │                ↕
       image loader      packet slots     shared registers
            ↓                 ↕             and events
      staged image      byte routing           ↑
            ↓ safe activation                  │
     one active shared instruction memory      │
            ↕                                  │
     fair fetch arbiter and tagged delivery    │
        ↕          ↕       ↕       ↕       ↕   │
     scalar PC    PC0     PC1     PC2     PC3  │
     local FSM    FSM0    FSM1    FSM2    FSM3 ┘
        ↕          ↕       ↕       ↕       ↕
     pin selection, ownership and input feedback
       G0–7 bidirectional | G8–14 out | G15–19 in
```

### One instruction memory, independent branches

**Accepted.** Each lane remembers its own next instruction address in the same program image as the scalar. With four proposed lanes that means five execution contexts. A lane may jump to another assembly sequence based on feedback while other lanes and the scalar continue. A mask can start several lanes at the same routine. Their PCs may then diverge. A group completion condition must refer to the original job and participants.

Example sequence, using symbolic labels rather than binary encodings:

| Context | First action | While lane 0 waits | After feedback |
|---|---|---|---|
| Scalar | Launch two routines on disjoint pins | Accept another job and read live status | Handle the completion or fault record |
| Lane 0 | Run I²C address phase and sample ACK | Suspend its own fetch until the sample is valid or a deadline expires | Branch to read, NACK recovery or timeout |
| Lane 1 | Start a UART receive operation | Check stop bit independently and branch to publish or framing error | Continue its own loop |
| Lanes 2 and 3 | Unselected and idle | No fetch requests or pin transitions | Remain idle |

**Candidate implementation.** Give each context a PC, condition and loop state, wait source, deadline, execution state and job identity. Per-lane TX/RX shifters, counters and small phase FSMs handle repetitive wire edges. Route every returned instruction to the requesting context. On abort, redirect or image change, discard stale fetches. Define the return-address storage and call depth before adding nested calls. The architecture requires independent progress, not five copies of program memory.

A proposed single read port can issue one fetch per cycle if pipelined. Round-robin over five continuously ready contexts at 66 MHz gives 13.2 million fetches/s each, or a grant every five cycles (75.76 ns) under ideal conditions. This is an issue budget, not measured instruction throughput. Skip idle and blocked contexts. A waiting lane releases its fetch turn and cannot hold a global bus grant. Prove the worst-case branch-to-output response including memory latency. Timed edges and timeout counters progress locally even on cycles without a fetch. Use extra ports or prefetch only if the timing tests justify them.

### Host allocation and live operation

**Accepted.** The [competition pad budget](https://blog.janestreet.com/protocol-emulator-asic-competition/) is 24 digital pads, excluding system clock and reset. One four-wire SPI target carries program writes, commands, data, status snapshots and replies. No dedicated host IRQ or programming UART is reserved. The host polls over SPI. Internal interrupts remain available to the contexts. UART remains a programmable device protocol.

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

## Candidate packet contract for owner review

A single semantic request format can work on both links. Numeric operation values and error codes remain unassigned. Do not encode them into RTL yet.

| Byte | Field | Rule |
|---:|---|---|
| 0 | Operation | READ, WRITE, SUBMIT, FETCH, RELEASE, ACTIVATE or SNAPSHOT |
| 1 | Tag | Host request identifier echoed on acceptance and completion |
| 2 | Region and destination | Address high byte |
| 3 | Offset | Address low byte |
| 4 | Length | Number of meaningful payload or requested read bytes, up to 16 |
| 5 | Lane mask | Bits 3–0 select lanes, upper bits reserved zero |
| 6 | Profile index | Validated routine, timing, roles and distribution |
| 7 | Flags | Reserve unused bits as zero. Version the packing before release |

* SPI Mode 0, MSB first within each byte. Address high byte first, register words little-endian, payload bytes in listed order. WRITE and SUBMIT carry exactly LEN bytes. READ requests LEN with no incoming payload. Zero-length semantics depend on operation. Reject overlength frames. Define RX-only transfer counts separately from incoming data length.
* SPI can return a prior reply from bit zero by preloading a snapshot before CS. Proposed FETCH uses 8 header bytes and 16 dummy bytes. Consume the snapshot only after an exact valid FETCH. Reset returns NOT_READY. A short fetch cannot retire a reply. Start with one unconsumed acceptance reply per link. A job may still be running after that reply is fetched.
* Candidate 8-byte reply header in order is status, echoed tag, slot ID or 0xFF, free credits, valid result length, done mask, error mask and detail code. Return up to 16 bytes. Distinguish ACCEPTED from COMPLETE. Reject BUSY without overwriting an older response. A slot is freed only by matching RELEASE or an explicit automatic internal route.
* SPI frame length alone cannot detect bit errors. Decide whether SPI adds the same CRC. The throughput examples below exclude SPI CRC. Duplicate tags cannot start new work while live. Decide how long to retain a completed tag for retries and how to recover after reset.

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
A   SUBMIT 31 2E 00 10 03 P0 00   payload 00 01 02 … 0F
B   SUBMIT 32 22 00 04 04 P1 00   payload AA BB CC DD
```

Numbers are hex. SUBMIT, P0 and P1 are symbolic. A reserves slot 0 and starts lanes 0 and 1 after all 16 bytes commit. P0 stripes even byte indices to UART 0 at 115200 and odd indices to UART 1 at 9600. B reserves slot 1 and targets lane 2 for a four-byte SPI shift if its pins are free. Serial packets arrive one after another. The external jobs can overlap. Lane 3 stays idle.

A needs about 0.695 ms on lane 0 and 8.33 ms on lane 1 for eight 8N1 bytes each. When lane 0 finishes, A.done is 0001. It becomes 0011 only when lane 1 finishes. B can finish earlier. The host identifies it by tag 0x32. Success requires a nonzero active mask, all selected done bits and no selected fault. Keep these masks per job so reused lanes cannot complete older jobs.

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

A PLL can multiply a reference using a qualified mixed-signal implementation, subject to integration, lock, power, clock tree and signoff. A fabricated oscillator needs characterization and calibration. Ordinary synchronous RTL cannot multiply the clock using a counter. Keep one external system clock and internal enables for V3.0. A dedicated high-speed interface would require a new approved clocking and CDC plan. Faster FIFO filling alone cannot increase sustained output capacity.

| Host link | Raw byte rate | 16-byte payload with 24-byte submit and 24-byte FETCH |
|---|---:|---:|
| SPI 1 MHz | 125,000 B/s | 41,667 B/s |
| SPI 3 MHz | 375,000 B/s | 125,000 B/s |

SPI rates exclude gaps, result polling, optional CRC and release. Four different continuous 115200 UART streams require 46,080 payload B/s. One MHz SPI under this framing falls short. For a 64-byte example image, four 16-byte writes with four full FETCH frames total 1,536 SPI clocks. That is 1.536 ms at 1 MHz or 0.512 ms at 3 MHz, before gaps, interleaved data, verification and activation.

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

## Questions before architecture signoff

| ID | Decision needed | Suggested answer, pending owner confirmation |
|---|---|---|
| Q1 | Resolved | Four SPI pads for all host traffic, 20 shared device positions |
| Q2 | Resolved | Poll live status over SPI. No additional reserved pin |
| Q3 | Resolved | Independent PCs and branches sharing one instruction image |
| Q4 | Are both broadcast and striped groups needed? What if the payload cannot divide evenly? | Both. Reject unequal synchronous tails initially |
| Q5 | Live upload confirmed. When does new code become executable? | Recommend explicit ACTIVATE at a global safe point. Decide whether per-lane replacement is needed |
| Q6 | Accept the header, 16-byte limit, four slots and one pending host reply per port? | Yes for review. Longer transfers require explicit continuation and CS policies |
| Q7 | How should corrupted or repeated packets be handled? | Consider SPI CRC, reject duplicate live tags and retain results through explicit release |
| Q8 | What needs to happen if one lane faults? | Stop affected job at safe idle, preserve progress, signal error and keep unrelated jobs running |
| Q9 | Which DShot variant and feedback mode must ship? | Start with one-way DShot150/300/600. Qualify 1200 and telemetry separately |
| Q10 | What are the signoff boundaries? | Confirm 66 MHz clock source, 60 MHz fallback, 0.80 mm² definition, required overlap and maximum acceptable response delay |

## Next engineering steps

1. Record owner answers by question ID here. Align architecture, register map, pin numbers, diagram and handoff after approval. Keep an explicit change log.
2. Establish a timing and memory budget with actual assembly listings. V2's 4-bit opcode field was already full, and a 32-word program needs 5-bit branch targets. Do not silently reuse V2 encodings.
3. Specify permissions, state transition timing, status snapshots, packet retries, fault priority, reset, board constraints and every interface before RTL. With 32 × 16-bit shared IMEM, four 16-byte slots and four 32-bit scratch words, the example subtotal is 144 bytes before live-update storage, or 208 bytes with another 64-byte image. Include context state, staging, timers, profiles and routing separately.
4. After architectural review, implement the scalar bridge first. Add one timed lane then four, masked launches, feedback and optional scheduling. Build a self-checking bench per RTL block and record commands, tool versions and evidence on the implementation machine.
5. Verify partial packets, program changes during transfers, simultaneous status reads, lost replies, pin collisions, unequal rates, reset and timeout recovery. Compare measured traces to independent decoders. No claim of running hardware precedes those checks.

### Answer log

* 2 January 2027 — Confirmed four-wire SPI for live program upload, packets and status. The remaining 20 pads are for devices. Each lane branches independently from shared IMEM while the scalar continues. This supersedes the separate loader and single-PC options.

* 2 January 2027 — Owner requested the project subfolder `version 3.0/`, a full 24-pad accounting and one shared instruction memory with programmable sequences for scalar and lane work. The previous separate execution and upload assumptions remain subject to review.

* 2 January 2027 — Owner accepted shared flexible pins, concurrent scalar and accelerator operation, local FSMs, shared status reads and the region-based memory structure. Added DShot and the V3.1 software protocol target. Packet bytes and remaining alternatives are under review.
