# APEX / SUS Bridge — V3.0 project handoff

**2 January 2027 · ISA revision 2 · Icarus regression passed · Vivado pending**

APEX connects a host to programmable peripheral interfaces. The host loads assembly, assigns pins and submits tagged packets through one always-live SPI connection. Four lanes can branch on peripheral feedback independently while the scalar handles a wider packet. The implementation is in the repository. **Resume from the passing RTL and tests.** The January 1 design exploration is preserved in the historical appendix.

[Architecture schematic](version%203.0/SCHEMATIC.svg) · [ISA](version%203.0/ISA.md) · [SPI](version%203.0/SPI.md) · [Protocol wiring and packet bytes](version%203.0/PROTOCOLS.md) · [Waveforms](reports/parallel.svg) · [Verification record](reports/verification.md) · [Decisions](version%203.0/DECISIONS.md)

## Progress from this chat

The working branch at handoff was `docs/version-3-architecture`. Commit `e8d1305` contains the tested RTL, the SYNC fix and the diagrams. The verification record refers to the same source as `d2386fc` plus the changes subsequently included in `e8d1305`. The handoff update follows that commit.

- [x] Finalize V3.0 pin sharing, program upload, single fetch/decode, independent branching, local timing, packet ownership, monitoring and optional IRQ.
- [x] Implement the revision 2 ISA in RTL and the Python assembler. All 58 operation forms appeared at issue in Icarus. The assembler checks include 16 known encodings and 15 rejected inputs.
- [x] Integrate the five design files listed in [test/rtl.f](test/rtl.f) under [tt_um_apex](src/top/tt_um_apex.v). The standalone loader wrapper is only for its separate bench.
- [x] Run all four self-checking Icarus benches. Check live upload, allocation, timing, return data, errors, reset and lane reuse.
- [x] Demonstrate simultaneous traffic on four lanes and an independent 16-byte scalar job. Record the schematic, exact signal assignments, packet headers and VCD-derived timing diagram.
- [x] Record current evidence, remaining risks and the continuation plan here.

**Remaining from the requested chat milestone:** no known unfinished item in the defined revision 2 implementation, Icarus regression or five-context example. The tests cover selected workloads. Instruction issue coverage alone does not prove every result or timing corner. The next verification phase is separate.

## Current design in one page

```text
Host SPI (4 pads) → frame synchronizers, CRC and command routing ↔ held reply
                          ├─ 2 × 256-byte program banks → 1 active 128 × 16 image
                          └─ 4 × 16-byte slots, profiles, status and scratch
                                                ↕
         five PCs → one round-robin fetch/decode → shared execution and dispatch
                          ├─ lanes 0–3, 8-bit ACC each, 4 local timing FSMs
                          └─ scalar 4, 32-bit ACC, 1 local timing FSM
                                                ↕
              synchronized inputs + registered pin ownership + MONITOR / IRQ
                          ↕ 8 bidirectional, 7 output, 5 input
```

- **Execution.** One fetch cycle and one execute cycle share the decoder and arithmetic path. Each context has its own PC, loop counter, return link, cursor and local timing state. A waiting lane stops requesting instructions while other contexts continue. The five FSMs advance on the supplied system clock. One lane means an 8-bit execution context. A serial GPIO carries one logic level at a time.
- **Host and pads.** SPI mode 0 uses ui_in[0/1/2] for SCK/MOSI/CS_N and uo_out[0] for MISO. Use point-to-point wiring because MISO drives low when deselected. G0–G7 are uio[0–7], G8–G14 are uo_out[1–7], G15–G19 are ui_in[3–7]. There is one shared pool. I²C SDA/SCL and open-drain CS need external pull-ups. Reset or disable releases bidirectional drivers, forces dedicated outputs low and invalidates code.
- **Programming.** Each request uses eight header bytes, zero to sixteen payload bytes and CRC-16. Retrieve the held response with FETCH. Write consecutive bytes to 0x1100 while jobs run. ACTIVATE at 0x1000 checks image length and entry. It returns BUSY until all running contexts, the pending fetch and the monitor lease are idle. A failed activation preserves staging. No separate programming UART or generated clock.
- **Routing.** One valid SUBMIT allocates a complete 1–16 byte slot and reserves all selected outputs. Addresses 0x2000 through 0x2300 in steps of 0x100 select individual lanes. 0x2E00 selects a masked broadcast or stripe. 0x2F00 selects the scalar with request mask zero. Configure context x at 0x3x00 and CS/GO at 0x3x0C. Read the result at 0x5000 plus slot × 0x100 with the original tag, check done/fault masks, then RELEASE. Results replace bytes in the same slot. The 128-bit limit is per packet. Larger messages require software fragmentation.
- **Feedback.** SNAPSHOT at 0x0F00 captures running, timing, events, slots and PCs. Four shared 32-bit scratch words start at 0x0F10. The scalar can read events, branch and acknowledge them. Local FSMs handle bit timing without per-bit interrupts. MONITOR leases one free output for a specified number of clocks. Optional masked IRQ uses another configured output. The example uses G12 for monitoring and G14 for IRQ in a separate run.
- **Synchronization.** GO makes waiting contexts eligible to issue. WAVE SYNC aligns clocked edges for members of the same job. A regression first reproduced a retired lane releasing its old peers when reused by a new slot. The fix requires the original group to remain intact. Use equal rendezvous counts. An incomplete group may need global ABORT, which also stops unrelated jobs.

## Parallel run and evidence

[programs/parallel.asm](programs/parallel.asm) and [test/tb_parallel.v](test/tb_parallel.v) hold G19 low while four frames arrive serially. A snapshot reports running 1F, timed 1F and occupied slots 0F. Raising G19 releases five independent contexts. Tags and payload bytes below are hexadecimal. Entry addresses are decimal words.

| Context | Slot / tag | Entry and pins | Observed data |
|---|---|---|---|
| L0 UART TX | 0 / 31 | 0, G8, 573 clocks/bit | 41 43 from even positions |
| L1 UART TX | 0 / 31 | 0, G9, 6875 clocks/bit | 42 44 from odd positions |
| L2 SPI mode 0 | 1 / 32 | 8, G10 MOSI, G11 SCK, G16 MISO, G2 CS_N | TX 96 43 E5 0A, RX CB D1 5A 73 |
| L3 I²C | 2 / 33 | 36, G0 SDA, G1 SCL | Read CA FE from address 48, register 0F, with repeated START and clock stretching |
| Scalar Manchester TX | 3 / 34 | 20, G12, 132 clocks/bit | Packed 12345678 into scratch 0 and transmitted 1234567890ABCDEF01020304FEDCBA98 |

The bench observed **2,221 cycles with all five running** and **2,067 with all five timing machines busy**, including waits. It also checked the subsequent I²C NACK path. The independent scalar used the full 16-byte slot while each lane transferred two or four bytes. Other fixtures test UART RX, SPI modes 0–3, DShot TX pulse counts at four settings, PWM, shared-strobe serial, READY/ACK, events and scalar-to-lane forwarding.

| Icarus bench | Passing result |
|---|---|
| tb_apex_loader | 41 reply checks, 204,689 protected fetch cycles and 2 bank switches |
| tb_apex_system | 112 SPI transactions |
| tb_parallel | 41 SPI transactions |
| tb_protocols | 88 SPI transactions including the slot reuse regression |

### Reproduce the checkpoint

Python 3.12.4 and Icarus Verilog / VVP 0.9.7 were used on Windows. From the repository root run the following. The runner isolates the child-process search path and temporary directory, which allowed the installed compiler to run after its earlier 0xC0000005 failures.

```powershell
$env:IVERILOG_BIN = 'C:\iverilog\bin'
python tools/regress.py
& 'C:\iverilog\bin\vvp.exe' build/tb_parallel.vvp +vcd
```

The runner creates the three images and checks PASS/FAIL text as well as return codes. The final command optionally regenerates `build/parallel.vcd`. See [test instructions](test/README.md) and [full run record](reports/verification.md). An earlier exploratory Yosys run used older RTL. It has no bearing on final area or frequency. The current regression needs only Python and Icarus.

## Remaining work after this chat

1. **Vivado verification on the intended system.** Select the FPGA part and board clock, import the five files from test/rtl.f, add the benches as simulation sources, make the assembled images and include paths available, and compare replies and pin traces with the Icarus results. Record the exact tool version, constraints and any differences. No Vivado run has been performed.
2. **Extend verification before hardware use.** Prioritize a finite I²C stretch timeout with recovery, UART framing errors and back-to-back bytes, randomized overlapping submissions, invalid encodings and interrupted updates. The parallel demo uses timeout zero and a bench watchdog. Review any use of global ABORT. A full autonomous sensor-to-UART route under backpressure is still an extension.
3. **Check physical feasibility.** Constrain the system clock and I/O, examine synchronizers, resource utilization, memory mapping, timing and reset behavior. The benches use a 10 ns simulation clock. The 66 MHz design target and 0.80 mm² ASIC budget remain unverified. FPGA utilization cannot establish ASIC area. No PLL is instantiated.
4. **Qualify the protocols on real devices.** Measure line rise times, setup/hold, returned data, continuous traffic and gaps between bytes. The I²C demo is single-controller. DShot covers TX waveform timing with a host-supplied frame. ESC interoperability and telemetry remain open. Treat V3.1 expansion and an optional AXI4-Lite adapter as later work.

<a id="resume-prompt"></a>

### Copyable prompt for the next agent

> Continue APEX V3.0 from the revision 2 Icarus checkpoint at e8d1305. Check the working tree and AGENTS.md first. Preserve the shared SPI host, one pin pool, one fetch/decode path, five independent PCs and local timing FSMs. Read the ISA, protocol wiring and verification record. The next planned phase is Vivado verification on the designated system. Keep the passing Icarus run as the comparison baseline. Record proposed interface changes before implementation and distinguish simulated results from physical measurements. Do not restart architecture selection based on the historical appendix.

## Historical appendix

<details>
<summary>1 January 2027 exploration, alternatives, source comparisons and earlier plans</summary>

The following material predates V3.0 RTL. Its instructions, pending decisions, branch names, tool status and example encodings describe that earlier point only. The checkpoint above and the current V3.0 documents take precedence.

### Navigation

| Read for | Section |
|---|---|
| Current status, user priorities and superseded assumptions | [Project record](#project-record) |
| Main architecture and design alternatives | [Diagram](#architecture-overview) and [choices](#design-choices) |
| Pin feasibility and host transactions | [GPIO](#gpio), [packet format and buses](#transport) |
| Data ownership and independent timing | [Packet storage](#storage), [execution](#execution), [events](#events) |
| Concrete workloads, throughput and area | [Examples](#examples), [timing](#timing), [decisions](#decisions) |
| ISA and RP2350 comparison | [Instruction set](#instruction-set) |
| Lessons from APEX V2 and ProTENS | [Previous work](#previous-work) |
| Engineering plan, tests and signoff | [Continuation](#continuation), [verification](#verification) |
| References and a reusable next-session brief | [Sources](#sources), [resume prompt](#resume-prompt) |

<a id="project-record"></a>

## Project record

### What exists today

**The current deliverable is an architectural proposal.** There is no functional APEX RTL, verified ISA, production packet protocol, assembled demo program, executable RTL testbench, measured throughput, mapped cell area, timing signoff or tapeout-ready design in the inspected workspace. There is meaningful work on requirements, example transactions, resource sizing and a staged design plan.

| Item | Snapshot at handoff creation |
|---|---|
| Repository | SUS Bridge, project name APEX. No expansion of the acronym has been approved |
| Original local checkout | `C:\Users\bikas\Downloads\sus_bridge\sus_bridge-` |
| Working branch | `docs/apex-amba-review` |
| HEAD | `0b2c4bed336cd9f1ff395c82518e9357bd018daf` — Scaffold provisional ASIC architecture and verification workspace |
| Parent milestone | `e0d996b` — Initialize SUS Bridge ASIC project |
| Committed baseline | 23 tracked files, comprising Markdown and `.gitignore` |
| Local modifications at start of handoff | `README.md`, `docs/architecture.md`, `docs/isa.md`, `docs/roadmap.md` |
| Local untracked design files at start | `docs/apex-architecture.svg`, `docs/project-review.md`, `docs/multi-protocol-example.md` |
| This artifact | `APEX_AGENT_HANDOFF.md`, added as a standalone working-tree file. No new commit is assumed |
| External execution | Owner expects engineering tools and physical flow to run on another system. Do not spend the design session installing local tools |

**Portability warning.** A checkout of that HEAD alone omits the revised design. The working tree contained uncommitted files when this handoff was written. Do not infer a missing decision from the older commit alone. Preserve local changes. A later remote checkout may have moved forward.

### Source priority when material conflicts

1. Current owner instructions and later accepted decisions. The owner explicitly set aside the earlier misleading scenario.
2. Applicable repository instructions, especially `AGENTS.md`. Confirm the actual wrapper and physical limitations against the selected official competition release.
3. The working-tree draft summarized here, principally `docs/architecture.md`, `docs/isa.md` and `docs/roadmap.md`. These capture proposals under review.
4. Older documents, including the supplied V2 handbook and historical example, for background. ProTENS is a separate reference project. Neither document proves anything about implemented APEX hardware.

### Owner direction versus recommended defaults

| Topic | Owner direction to preserve | Working recommendation or unresolved choice |
|---|---|---|
| Product | Programmable multi-device communication bridge | Prove both host-to-device and autonomous device-to-device routes |
| I/O | One shared pool of 20 available GPIO positions for now | SPI occupies four other digital pads. Direction limits are physical. Poll to retain all 20 |
| Host | One broadly usable interface carrying code and payloads | SPI Mode 0. Host format, retry rules, IRQ and speed require agreement |
| Execution | First implement a single core, later dispatch to parallel hardware or a scheduler | One program counter and decoder plus four timed shifters. Number of independent branch contexts unresolved |
| Programming | Host can load and change programs at runtime | Inactive-bank upload, safe switch. Halt/rewrite/restart is the area fallback |
| Registers | Shared general registers plus private core/lane and pin state | Counts and widths in this file are proposals |
| Data transfer | Time-multiplexed packets, destination selected by address bits, explicit synchronization | Address fields, ready/valid, credits and optional fairness policy below |
| Atomicity | Wait for the complete declared packet before forwarding. 128 bits is the reference example | Four slots of 16 bytes, length-aware short transfers. Decide continuation and partial-bit semantics |
| Masking | Unused channels stay idle. Independent active channels need correct timing | Masked start and per-lane clocks implemented with enables. No gated or generated clocks |
| Feedback | Consider acknowledgements, busy, peripheral feedback, hazards and interrupts | Sticky events plus job-specific outcomes, bounded timeouts and safe recovery |
| Clock and area | **66 MHz** and **0.80 mm²** | Verify whether the area figure is total usable footprint or a logic budget. Do not silently substitute the nominal competition slot area |
| AMBA | **AXI4-Lite maximum** | Optional future SoC target adapter. SPI-only competition build. No APB prerequisite |
| Process | Break down the architecture and agree on it before final RTL | Do not silently freeze the memory map, packet format, instruction encoding or lane depth |

### Design history that matters

* The repository originally described a draft programmable chip with scalar control, four-lane SIMD, events, SPI and mailboxes. It left the dispatch model unresolved.
* The December V2 handbook chose separate programs and fixed pin groups. An earlier review proposed APB followed by AXI4-Lite. A worked V2 sensor example explored two engines and a six-state FSM. **Those implementation choices were superseded.**
* The owner then specified one shared pin pool, a scalar-first design, runtime loading, atomic packet forwarding, masking, feedback, 66 MHz, 0.80 mm² and AXI4-Lite as the upper limit. The latest draft favors a timed transfer accelerator instead of a second full instruction stream.
* The owner now needs continuity on another agent/system. There has been no subsequent signoff on the proposed 32-word banks, four slots, eight-byte header, masks, memory map or job scheduler.

### Repository map and working rules

| Location | Role at this snapshot |
|---|---|
| `AGENTS.md` | Working rules summarized below |
| `README.md`, `docs/architecture.md`, `docs/isa.md`, `docs/roadmap.md` | Current local design narrative, ISA comparison and sequence |
| `docs/apex-architecture.svg` | Local illustration. Equivalent topology included below |
| `docs/verification.md`, `docs/references.md` | Short initial plans. Some language still uses old mailbox terminology |
| `docs/project-review.md`, `docs/multi-protocol-example.md` | Historical V2 review and worked example, marked superseded |
| `src/{top,loader,bus,memory,scalar,vector,event_controller,gpio}/` | README placeholders. The name `vector` does not require an independently programmed vector CPU |
| `programs/`, `tools/`, `test/` | Placeholders for assembler examples, host/model tooling and self-checking tests |
| `physical/`, `reports/`, `.github/workflows/` | Placeholders for flow configuration, measured evidence and CI. No executable workflow in the snapshot |

* Work on a feature branch and avoid concurrent edits by Codex and Antigravity. Keep commits focused. Check branch status before editing. Preserve uncommitted work and do not publish without authorization.
* Treat the architecture as a draft. Document proposed interface and encoding changes before implementing them.
* Use synthesizable Verilog/SystemVerilog compatible with the selected Tiny Tapeout flow. Explicit reset, output safety and clock-domain crossing (CDC) behavior are required. No generated clocks or unsafe CDC.
* Every RTL block needs a self-checking testbench. Record actual commands, versions, pass/fail, commit and synthesis reports. Keep planned tests distinct from executed tests.
* Pin exact upstream revisions and verify file-level licenses before importing code. Preserve notices. Exclude credentials, private correspondence, PDKs and bulky generated artifacts.

### Competition and scheduling context

The project targets the Jane Street × Tiny Tapeout protocol emulator competition and IHP 130 nm CMOS5L. The previously reviewed [organizer announcement and FAQ](https://blog.janestreet.com/protocol-emulator-asic-competition/) described up to 8×4 tiles and a submission deadline of **18 January 2027, 11:59 pm AoE**. These are dated planning inputs. Recheck the live rules, deadline, current template, exact wrapper, flow and required deliverables at continuation. The old handbook's compressed 31 December plan is not a record of work completed. No submission or registration status is established here.

Plan for open sources, a reproducible build, instruction documentation, working example programs, tests and physical evidence. Confirm the submission form, any disclosure requirements, precheck, GDS and other required products directly with the current organizers. Preserve the owner's tighter 0.80 mm² budget even if the advertised nominal slot is approximately 1 mm².

<a id="architecture-overview"></a>

## Architecture overview

```text
                  Host microcontroller or processor
                       │ commands, code, data
                       │ replies, credits, result records
                       ▼
            ┌─────────────────────────────────────────┐
            │ SPI Mode 0 target, four physical wires  │
            │ or AXI4-Lite adapter in a later build   │
            └────────────────────┬────────────────────┘
                                 ▼
                  Frame parser and response storage
                     address decode / read mux
          ┌─────────────┬────────┴─────────┬─────────────────┐
          ▼             ▼                  ▼                 ▼
      IMEM A/B     Global registers   Packet slots     Profiles and pin map
          │             │             + descriptors          │
          ▼             ▼                  │                 │
       Fetch → decode → scalar PC          │                 │
         and control program               │                 │
          │            │                   ▼                 ▼
          │            └───► reservation, dispatch and byte routing
          │                       │         │         │         │
          │                     lane 0    lane 1    lane 2    lane 3
          │                      TX/RX     TX/RX     TX/RX     TX/RX
          │                      timer     timer     timer     timer
          ▼                       ▼         ▼         ▼         ▼
       ┌──────────────────────────────────────────────────────────┐
       │ Shared GPIO router, direction checks and exclusive owners │
       └──────────────────────────────────────────────────────────┘
                  ↕ G0–7             ↓ G8–14         ↑ G15–19
              bidirectional         output only      input only
                         External peripherals

       Pin feedback + lane done/error + software events
           → event capture → scalar and optional job FSM
           → status/IRQ mask → host polling or one reserved output
       RX bytes return through the router to an owned packet slot.
       A completed RX slot can feed a new TX job without a host copy.
```

**Three different operations must remain distinct.** The packet decoder selects a resource and validates the frame. The scalar instruction decoder runs the program defining a protocol. A lane's local phase machine advances an already issued timed operation. Only the scalar fetches arbitrary instructions in the recommended baseline. Payloads bypass the instruction fetch path. The optional global FSM schedules work and never drives GPIO directly.

**Terms.** A *pin* is a physical signal. A *lane* is a timed transfer resource. A *profile* binds roles, timing and a routine to a job. A *slot* holds payload bytes and ownership state. A *job* is the work requested against one or more slots. A *tag* associates a host request with its outcome. A *descriptor* records those choices. A host transaction, a committed packet and a completed external transfer are three different milestones.

<a id="design-choices"></a>

## 1. Design goals and choices

| Given direction | Recommended starting point, subject to review |
|---|---|
| One host connection, programs and packets writable at runtime | Four-wire SPI Mode 0, host polls status, optional IRQ consumes one output |
| 20 shared pin positions | One numbered bank with physical direction checks, no permanent scalar/vector split |
| Scalar first, optional parallel execution and FSM | One scalar PC and decoder, four locally timed lanes, optional job scheduler |
| Time-multiplexed packets, routing by address | One frame per CS assertion, address selects region and destination, length delimits payload |
| Atomic data up to 128 bits | Four shared 16-byte packet slots with separate metadata and explicit ownership |
| Shared and private registers | Four shared 32-bit scratch words, private scalar and lane state, common pin configuration |
| 66 MHz and 0.80 mm² | 15.15 ns nominal clock period, area treated as a hard project budget until defined more precisely |
| AMBA ceiling | Optional 32-bit AXI4-Lite target for SoC integration, no requirement for APB, DMA or full AXI |

**The job of the chip is to translate a transaction.** A wire switch can connect compatible signals. For an I²C sensor feeding a UART, someone must issue the address, observe ACK, wait if SCL is held low, collect the byte and emit start, data and stop bits on an unrelated clock. APEX executes those timing and decision steps. The payload travels through a buffer and shifters. The scalar need not copy every byte.

### Why one instruction stream?

| Option | Advantage | Cost or failure mode |
|---|---|---|
| Fixed protocol controllers | Predictable for known formats | A new wire protocol can require new silicon |
| Scalar only | Simplest baseline and smallest control state | A long WAIT or a UART loop can delay another channel's edge |
| V2 scalar plus independent SIMD program | Concurrent scalar and uniform four-lane work | Two programs to load and synchronize. SIMD lanes still share control flow |
| **One scalar plus four timed lanes** | One program can launch parallel transfers, service feedback and reuse packet buffers | Autonomous lanes support bounded operations. Arbitrary independent branches need more contexts |
| Four PIO-like programmable machines | Strongest independent protocol scheduling | Replicated PCs, instruction access, timing and data state. Compare area before adopting |

The [competition](https://blog.janestreet.com/protocol-emulator-asic-competition/) emphasizes programmable protocols, novelty and verification. Our suggested demonstration is to bridge a sensor to two outputs at different rates, inject a stall on another channel, and then change one protocol by uploading a new program. Compare CPU interventions, dropped bytes, edge jitter, code size and mapped area against scalar-only execution. A winning result cannot be inferred from a block diagram.

<a id="gpio"></a>

## 2. One physical pin pool

The [official pin budget](https://blog.janestreet.com/protocol-emulator-asic-competition/) is 8 inputs, 8 outputs and 8 bidirectional pads, plus clock and reset. Reserve ui_in[0], ui_in[1] and ui_in[2] for SCK, MOSI and CS_N and uo_out[0] for MISO. This leaves 20 logical GPIOs.

| Logical ID | Physical connection | Permitted roles |
|---|---|---|
| G0–G7 | uio[7:0], G0 maps to bit 0 | Input, output, released line, open drain |
| G8–G14 | uo_out[7:1], G8 maps to bit 1 | Output only, including optional host IRQ |
| G15–G19 | ui_in[7:3], G15 maps to bit 3 | Input only, including peripheral feedback |

One namespace does not make all pads bidirectional. With a permanent IRQ on G14, 19 positions remain for devices. The default uses SPI polling. No additional address, data, instruction or synchronization pins are required. The dedicated MISO output cannot be released, so use a point-to-point link or external isolation on a shared MISO bus.

* Configure a logical role such as TX, RX, CLK, SELECT or READY with a 5-bit pin index. Reject IDs 20–31 and illegal directions. Limit the number of simultaneous roles per lane before building a large crossbar.
* A common pin bank stores drive value, output enable where supported, idle level and open-drain policy. An ownership check grants the entire requested output set or none. Multiple readers can observe a valid input. One driver owns each output. Shared clock groups have one clock owner.
* Reassign only after the old job reaches idle. Release bidirectional outputs before handover. Dedicated outputs hold their defined idle level. I²C uses only G0–G7 with external pull-ups. Drive zero or release and sample the actual line.
* Reset or deselection stops dispatch, cancels partial packets, invalidates program-valid bits, clears events and ownership, releases bidirectional pads and drives defined safe values on dedicated outputs. Use external pulls for devices requiring inactive CS during reset. Require rearming after reset. Do not reset every payload bit if validity gates all reads.
* One system clock drives all state. Use clock enables for timers, synchronized reset release and input synchronizers for asynchronous pins. Never use generated protocol edges as internal clocks. Check synchronization latency against sampling windows. Narrow asynchronous pulses need source stretching or a handshake.

<a id="transport"></a>

## 3. Host writes programs and data over the same wires

[Analog Devices' SPI overview](https://www.analog.com/en/resources/analog-dialogue/articles/introduction-to-spi-interface.html) explains the four signals. A real bridge, the [NXP SC18IS604](https://www.nxp.com/docs/en/data-sheet/SC18IS604.pdf), accepts SPI commands, buffers data, runs an I²C transaction and reports status. The [RP2350 PIO](https://www.raspberrypi.com/documentation/pico-sdk/hardware.html#hardware_pio) separates instruction storage, configuration and FIFO access. APEX combines these ideas with a programmable packet route.

The host writes **programs occasionally** and **jobs repeatedly**. A hardware frame parser handles the electrical host link even when the scalar is halted. Valid program writes go to the loader. Data frames go directly into uncommitted storage. Only a ready job wakes the scalar. This avoids fetching every timing-critical instruction over SPI.

### Transport proposal

Time multiplexing decides **when** a frame travels. Address decoding decides **where** it goes. The host can send channel 2, then 0, then 2 again. There is no fixed time slot calendar, shared wall clock or idle wait for a disabled channel. CS_N delimits a frame and SCK clocks its bits. Use ready/valid handshakes inside APEX.

Suggested request header, 8 bytes on the wire, byte 0 first. Each byte is MSB first. This would replace the fixed 8-byte V2 protocol.

| Byte | Meaning |
|---|---|
| 0 | Operation, e.g. WRITE, READ, SUBMIT, FETCH, RELEASE, ACTIVATE |
| 1 | Host transaction tag, echoed through completion |
| 2 | Region [7:4], destination [3:0] |
| 3 | Byte offset |
| 4 | Payload length in bytes, 0–16, interpreted by operation |
| 5 | Active lane mask [3:0], high bits reserved |
| 6 | Transfer format or profile index |
| 7 | Flags, reserved bits zero |

For a write or submit, follow the header with exactly the declared bytes. A read requests a length and sends no payload. Define a separate FETCH frame with an 8-byte header and 16 dummy bytes. The previous status and up to 16 bytes are shifted out on MISO. Snapshot before the first bit and retain the response until a complete FETCH. A busy or malformed request cannot overwrite a pending reply. Start with one host request outstanding. A job acceptance reply gives a slot ID, tag and credits. A later completion record holds the job result. Fetching an acceptance reply does not release the packet.

The host should check credits before SUBMIT. SPI cannot pause SCK in the middle of a write. If no slot is free, consume the frame, return BUSY and make no changes. Require setup/hold and a CS-high gap for synchronized framing. A provisional minimum is eight system cycles for each CS margin and SCK half-period. Reset, a short or overlong frame or a timeout cancels the partial transaction. Length checks detect truncation, not bit flips. A CRC and duplicate-tag retry policy remain review items before freezing the wire format.

### Address demultiplexing and readback

Use a 16-bit **byte address**. A[15:12] selects the resource class, A[11:8] the target inside that class and A[7:0] the byte offset. A peripheral address such as I²C 0x48 belongs in a route profile or job argument. It is separate from this local address.

| Suggested address | Resource |
|---|---|
| 0x0F00–0x0FFF | Global controls, capabilities, scratch, credits and event masks |
| 0x1000, 0x1100 | Program banks 0 and 1, 64 bytes each, writes only to inactive bank |
| 0x2000, 0x2100, 0x2200, 0x2300 | SUBMIT to lane 0, 1, 2 or 3, respectively |
| 0x2E00 | Group SUBMIT, nonzero mask selects lanes |
| 0x2F00 | Scalar-only job entry via a validated profile |
| 0x3000–0x33FF | Lane configuration and status, one 256-byte window per lane |
| 0x4F00–0x4FFF | GPIO mapping, direction capability and ownership |
| 0x5000–0x53FF | Slot 0–3 result data, metadata, error and release |
| 0x6F00–0x6FFF | Optional scheduler and event rules |

These ranges reserve addresses, not storage. Reject holes, out-of-range offsets, inconsistent mask/destination pairs and active configuration writes. For a unicast job the mask must equal 1 shifted by the lane ID. For a group, reserve all requested lanes or none.

A write decoder asserts a one-hot enable only on an accepted transfer. A read mux uses the latched selection to return data, tag and status. A second selection on the transfer side routes bytes by **slot ID + lane + byte index**. The scheduler rotates among eligible jobs and skips busy destinations. Individual transfers are not interleaved on a wire unless the programmed protocol allows it.

### Internal interfaces to review

| Path | Proposed contract | Rationale |
|---|---|---|
| Host adapter ↔ register router | 16-bit address, 32-bit data, 4 byte enables, write flag, req_valid/ready, rsp_valid/ready, status | One outstanding control access. Aligned 32-bit register words, full writes for side effects. Hold replies until consumed |
| Program loader → IMEM | 32-bit writes, two 16-bit instructions per word | Bank protection isolates the active fetch path |
| Active IMEM → scalar | 5-bit PC, 16-bit instruction, valid | Dedicated fetch so host traffic cannot steal a timing slot |
| Scalar → lane group | Launch valid/ready, 2-bit slot ID, 4-bit mask, profile, count | One atomic grant, no duplicated launch while stalled |
| Slot store ↔ lanes | Logical byte transfers, slot, offset, lane, last, valid/ready | A 128-bit record need not be a chip-wide 128-bit bus |
| Lane → events | Per-lane busy, done, error, timeout and RX status | Concurrent events are captured before scheduling |

Use one owner for each writable register. A request fires once on valid AND ready. Freeze the response under backpressure. Use one shared byte service arbiter with a bounded grant latency and preloaded shift registers. A schedule missing the next-byte deadline must be rejected or slowed before starting an unpausable link. Prove worst-case refill and RX drain across all active lanes, including simultaneous full-duplex traffic.

**Worked arbitration budget.** Suppose a byte store can accept one operation per system clock. Rotate through at most nine requesters, one TX read and one RX write per lane plus a host byte path. Skip empty requesters. With no additional stalls, a continuously asserted request gets a grant within nine cycles. At 3 MHz SPI a byte takes 176 system clocks at 66 MHz. A one-byte prefetch latch and one-byte RX holding latch per active lane would allow service during the current byte. Include these latches in the area comparison. This bound depends on actual memory latency, host word serialization, simultaneous accesses and the absence of non-preemptible bursts. Four full-duplex jobs also require eight independent TX/RX slots under the separate-slot policy. With four slots admit at most two such jobs together.

### Runtime programming without tearing

1. Write the **inactive** instruction bank through SPI. Pack the earlier instruction into bits [15:0], the next into [31:16]. Define register data as little-endian bytes on the wire, independent of the MSB-first bit order within a byte. Payload byte zero is transmitted first.
2. Track which words are present, declare image size and entry PC, and verify completeness, bounds and readback. Reset invalidates an incomplete image.
3. ACTIVATE closes admission for new jobs, drains already accepted work to a safe boundary and checks that no pin transaction is open. Bound the wait and report BUSY if a job remains stalled. Never switch in the middle of a frame.
4. Atomically select the new bank, install the validated entry point, invalidate stale fetch state, then reopen admission. Result slots already completed remain readable. Prevent old work from using new profiles by locking profiles while referenced.

This is live **upload** with a controlled **activation** point. If the second bank costs too much, keep runtime programming with explicit halt, rewrite and restart. The new image is volatile and must be reloaded after power loss.

<a id="storage"></a>

## 4. Packet storage and atomic forwarding

Keep descriptor metadata separate from payload bytes. A descriptor holds tag, source, destination or mask, profile, length, slot ID, valid-byte count or bitmap, state and completion/error masks. Software supplies a profile index, never a raw physical pointer. Four 16-byte slots are a starting capacity, not a guarantee of sustainable bandwidth.

```text
FREE → FILLING → READY → OWNED → COMPLETE → FREE
          │                 │          ↑
          └─ invalid → FREE └─ fault ──┘   (error recorded)
```

* **FILLING.** Reserve a free slot. A 16-byte record contains four 32-bit words at offsets 0, 4, 8 and 12. At the end of the first three writes 96 bits are present. No lane can read them.
* **READY.** For SPI, require the final byte, exact length, valid header and CS deassertion. A 3-byte job commits at 3 bytes. It never waits indefinitely for 13 more. For a 128-bit-only profile require exactly 16 bytes. For longer messages split into tagged chunks and use an explicitly supported continuation policy. Reject unsupported lengths and do not silently break CS or repeated START semantics.
* **OWNED.** Lock descriptor and bytes until the last selected consumer finishes. RX-only jobs reserve capacity before clocking any data. For simultaneous TX/RX reserve a separate result slot before launch. Never overwrite unread TX bytes. Peripheral RX can publish a completed slot to another lane via a preconfigured route without a host round trip.
* **COMPLETE.** Publish after the final output edge, required hold time and last RX store. Return the tag, received length, per-lane outcomes and any response bytes. Release only after acknowledgement, or automatically for an explicitly configured internal forwarding job after its final consumer. Preserve partial-transfer counts on error. A committed input record does not guarantee that an external device received it.

This adapts the staged writes in the supplied ProTENS report §§8.3 and 13.8. For the optional AXI4-Lite build, issue four separate aligned 32-bit writes, track valid bytes by slot and require a final COMMIT with length and tag. A write to word 3 alone cannot publish stale data. [Arm IHI 0022H, part B1](https://developer.arm.com/documentation/ihi0022/h/) defines single-beat AXI4-Lite transactions. Capture write address and data independently, respect WSTRB and hold B/R responses until accepted. This adapter replaces the SPI front end in a separate SoC build and reuses the same router. No extra AMBA pins are required on the competition chip.

<a id="execution"></a>

## 5. Scalar, lanes and registers

The scalar has one fetch/decode path. It checks the job profile, branches on feedback, sets up a direct operation or launches a transfer. It can work on another ready job while a lane shifts. A blocking WAIT would stop that one instruction stream. The lane timers continue regardless. Use nonblocking dispatch or poll/branch when more work is pending.

Each lane is a small timed shifter with local phase state and a configurable period. It can finish an already launched sequence without fetching another instruction. Provide programmable first/last levels, shift order, sample edge, bit count and optional prefix/suffix for framing. The initial engine should demonstrate one lane before replication. A group start with a common strobe requires matched periods and phase. Separately clocked lanes can run different bounded transfers. They cannot each execute arbitrary branch-heavy programs concurrently. See section 10 for the ISA and RP2350 comparison.

**An 8-bit lane stores a byte.** With one serial output per lane a shift step sends one bit from each selected byte. Four lanes send four bits per strobe and need eight strobes to send 32 bits. An eight-wire parallel byte per strobe would require a separate eight-pin operation. One scalar step or shift step can consume multiple 66 MHz clocks.

Two distribution modes are useful. In broadcast mode each selected lane reads the same bytes. In striped mode distribute bytes across enabled lanes in ascending lane order. A 16-byte packet on mask 0011 gives bytes 0,2,…,14 to lane 0 and 1,3,…,15 to lane 1. The first version can require equal lengths for a shared strobe. Reject incompatible tails or use individually timed outputs. A masked-off idle lane gets no timer start, shift, pin update or completion requirement. A disjoint job already using another lane must continue undisturbed.

| Storage group | Suggested contents | Update policy |
|---|---|---|
| Shared | Four 32-bit scratch registers, capabilities, event masks, queue status | Router owns writes. Engines exchange bulk data through slots. Host writes scratch only when unclaimed |
| Private scalar | PC, 16-bit accumulator, count, wait condition and deadline | Scalar retires once per accepted operation, host debug writes only while stopped |
| Private per lane | 8-bit TX and RX shifters, 16-bit timing counter/reload, phase, bit and byte counts, selected slot, error, busy and progress | Snapshot profile at launch. Keep live state local. Reject changes while in use |
| Common pin bank | Role-to-pin selection, output latch, direction, idle, open drain, readback and owner | Shared physical resources, no separate scalar and vector pin registers driving the same pad |

<a id="events"></a>

## 6. One supervisor, concurrent lane events

The optional global FSM coordinates **jobs**. Local phase machines and independent counters generate **edges**. One state decoder cannot service every bit of four unrelated real-time protocols serially without scheduling analysis. Leave the bit timing in the lanes.

| Supervisor state | What advances it |
|---|---|
| WAIT_JOB | Eligible committed descriptor or enabled external event |
| RESERVE | All requested slots, roles and pins free. On failure defer or reject without driving pins |
| DISPATCH | Scalar chooses direct execution or issues a masked launch |
| TRACK | Per-slot done/fault masks update concurrently. Return to selection to dispatch more work |
| REPORT | Publish result, raise enabled interrupt and release pins at protocol idle |
| RECOVER | Stop affected job safely, record partial progress and cause, release resources |

These are conceptual steps. Store progress in the descriptor per active job. Do not park the global FSM in TRACK until a slow job completes. The scalar can implement the scheduling policy at first. A later hardware FSM may automate common chains, after arbitration and fairness are verified.

* Each lane sets independent sticky **done** and **fault** bits. For a nonzero job mask M, success requires `(done & M) == M` and `(fault & M) == 0`. An error can terminate early under a configured abort policy. Use per-job masks or a completion queue so a new job on lane 0 cannot satisfy an old job's wait.
* Acknowledge only the flags consumed. New events win over a simultaneous clear. Interrupt level is the OR of enabled pending conditions. Separate per-lane status, queued result records and global overflow/diagnostics. Repeated edges can merge in a sticky flag. Count or queue them if every occurrence matters.
* External READY, a rising trigger or RX activity can make a job eligible. The scalar checks events at explicit service points or uses WAIT with a timeout. No automatic preemption, nested ISR or PC stack is assumed. The host polls the same status over SPI or services the optional IRQ. Read results and fault details before releasing the matching slot.
* Define timeouts in system clocks even if a lane timer is stalled. Handle I²C NACK or stuck SCL, UART bad stop bit or overrun, SPI CS/setup errors, slot exhaustion, pin conflict and missed refill separately. UART and ordinary SPI provide no general delivery ACK. Claim local transmission complete unless an explicit device response confirms acceptance.
* Reject a conflicting pin map before any output changes. A stalled operation holds its PC and state, a store or START cannot execute twice, and a consumer cannot see data until its producer publishes. Reset or force-safe has highest priority. Recovery must leave unrelated jobs alone except during global reset.

<a id="examples"></a>

## 7. Example transactions

### Host sends one 128-bit packet to two channels

1. Load a program into the inactive bank. Configure independent UART TX on G8 and G9. Set lane 0 to 115200 baud and lane 1 to 9600. Select striped distribution.
2. Submit tag 0x31 to **0x2E00**, length 16, mask **0011**, bytes 00 through 0F. The parser reserves slot 0. After 12 bytes there is still no launch.
3. At byte 16 and valid CS release, mark slot 0 ready. The scalar requests both lanes in one grant. Lane 0 emits 00,02,…,0E and lane 1 emits 01,03,…,0F. Lanes 2 and 3 stay idle.
4. Eight 8N1 bytes take about 0.695 ms on lane 0 and 8.33 ms on lane 1. After the first completion the done mask is 0001. Once it reaches 0011 the host can fetch the result and release the slot. The slot is held by the slower lane.
5. While those lanes run, a unicast transfer to 0x2200 with mask 0100 may use lane 2 if the scalar, storage and pin resources are available. A busy lane 1 cannot delay lane 2's already scheduled pin edges.

### Autonomous peripheral-to-peripheral bridge

Program a sensor-ready input on G15, SDA on G0, SCL on G1 and UART TX on G8. On a synchronized ready edge the scalar requests a free RX slot, drives the I²C address and register index, checks ACK and uses a repeated START for a two-byte read. It acknowledges the first byte, NACKs the last and issues STOP. Only then publish length 2. Launch lane 0 UART TX from that same slot. On sensor NACK or timeout, record the cause and suppress UART output. No SPI transfer or host-side byte copy is needed between the two device transactions. This is a target test, contingent on fitting and verifying the microprogram.

<a id="timing"></a>

## 8. Protocol scope and clock budget

At 66 MHz one clock is 15.1515 ns. Counts below are total edge budgets including instruction, loop and synchronization costs. A reload register defined as N−1 needs one less than the number shown. The [competition FAQ](https://blog.janestreet.com/protocol-emulator-asic-competition/) confirms 60 MHz operation for the board clock. Its separate estimated pad limit is not a system timing result. Keep a 60 MHz timing table in the host software and verify the 66 MHz source independently.

| Priority | Target operation | Initial rate | Nominal 66 MHz budget | Acceptance check |
|---|---|---|---|---|
| Host | SPI target Mode 0 | 1 MHz, qualify 3 MHz | 33 or 11 clocks per half-bit | Framing, setup/hold, readback, BUSY and reset mid-frame |
| Core | UART TX and RX, 8N1 | 9600 / 115200 / 1 Mbaud | 6875 / 573 / 66 clocks per bit | Start validation, center sampling, stop, drift and overrun |
| Core | SPI controller, Mode 0 | 1 MHz then 3 MHz | 33 then 11 clocks per half-bit | CS setup/hold, separate TX/RX, synchronized MISO. Qualify modes 1–3 later |
| Core | I²C single controller, 7-bit | Up to 100 kHz | 330 low + 330 high | Open drain, ACK/NACK, repeated START, STOP, stretch and timeout |
| Extension | I²C Fast-mode | Up to 400 kHz | 92 low + 73 high | Measure line rise and observe SCL high before high dwell. Do not use equal halves |
| Core | Masked synchronous serial group | 1 MHz strobe | 33 low + 33 high | 1, 2 and 4 active lanes, inactive-pin assertions |
| Novelty demo | Custom Manchester frame | 500 kbit/s | 66 clocks per half-bit | Change protocol through a program upload, independent decoder |

**Board fallback at 60 MHz.** Recalculate the periods at load time. The 1 and 3 MHz SPI half-periods become 30 and 10 clocks. UART bit periods become 6250, 521 and 60 clocks for 9600, 115200 and 1 Mbaud respectively. I²C starting low/high budgets become 300/300 and 84/66. The 1 MHz strobe uses 30 clocks per half-period and Manchester uses 60. Reusing the 66 MHz settings would make the wire rates about 9.1% slower.

I²C timing must include bus-free time, setup, hold and pull-up rise time. The [NXP UM10204 timing tables](https://www.nxp.com/docs/en/user-guide/UM10204.pdf) specify minimum Fast-mode low time of 1.3 µs. High dwell starts after the actual input rises, so stretching and synchronization reduce the effective rate. SPI timing must come from the selected peripheral. UART and SPI examples are initial targets, not conformance claims. Defer CAN, USB, Ethernet, SWD, JTAG, WS2812 and DShot until a separate timing and electrical review.

A 16-byte submission plus 8-byte header costs 192 SPI clocks. With a 24-byte acceptance FETCH it costs 384 clocks before gaps, result reads and release. At 1 MHz that is at best 41.7 kB/s of payload. Four continuously busy 115200-baud 8N1 outputs require 46.08 kB/s for distinct bytes. Buffers absorb bursts but cannot fix this sustained deficit. Test faster host rates, batched acknowledgements, on-chip replay or device-to-device routes before advertising continuous operation.

<a id="decisions"></a>

## 9. Decisions before RTL

| Review item | Proposed default | Evidence needed to freeze |
|---|---|---|
| 1. Pads and clock | 20 positions, poll by default, 66 MHz target | Board clock and timing margins, direction matrix, 0.80 mm² definition including routing and macros |
| 2. Concurrency | One scalar plus four bounded lanes | Can two different timing profiles and a sensor control path meet deadlines? If two unrelated branching programs must run together, compare a second PC/context |
| 3. Packet contract | 8-byte header, max 16-byte payload, credits, four slots | Decide CRC, retry/deduplication, timeout, partial-byte support, longer frames and worst-case host throughput |
| 4. ISA and memory | Two 32-word banks, 16-bit instructions | Assemble actual programs, check branch range and worst-case paths. Decide whether pause-free upload justifies bank two |
| 5. Routing | Byte service with preloaded per-lane TX/RX | Bound latency for all four lanes and pin conflicts. Increase staging only if deadlines require it |
| 6. Events | Per-lane capture, scalar service first, optional hardware sequencer | Verify simultaneous completions, new event during clear, fairness, stalls and independent recovery |
| 7. Physical budget | Measure scalar first, then one and four lanes | Compare mapped and routed area, worst slack, reset fanout and congestion, including packet storage and pin muxes |

Raw storage for the proposed two program banks, four payloads and four scratch words is 128 + 64 + 16 = **208 bytes** before metadata, shifters, timing, synchronization and control. This is a storage count, not an area estimate. If fit is tight, simplify pin selection, reduce slot depth or use halted single-bank updates before sacrificing correctness. Keep the optional supervisor and AXI4-Lite out of the first ASIC baseline.

<a id="instruction-set"></a>

## 10. Instruction set and RP2350 PIO comparison

### RP2350 PIO versus APEX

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

### ISA review by function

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

### Example scheduling sketch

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

### Freeze criteria

1. Fit a real 8N1 receiver, SPI exchange, I²C repeated-start read and one custom protocol in separate images. Check the combined image needed for the demonstration, including scheduler and recovery.
2. Count cycles from instruction fetch through I/O update for a successful path, longest stall, branch, timeout and register conflict. Define exact divider and edge behavior.
3. Specify bitfields, binary examples, invalid encodings, image versioning and a software reference model. Compare against pin decoders and fault tests before claiming protocol support.

<a id="previous-work"></a>

## 11. Previous work and how to use it

The original files were supplied outside the Git tree. Use their filenames to identify them if the owner transfers them. The decisions needed to continue are captured here.

### APEX V2 implementation handbook

**Source** — `APEX_V2_IMPLEMENTATION_PLAN(1).md`, revision 0.1, 31 December 2026. The header described a proposed contract with no implementation or synthesis. It is valuable for edge cases and test ideas.

| V2 design | Treatment in the revised proposal |
|---|---|
| Two program counters, 16 × 16-bit scalar IMEM and 8 × 16-bit vector IMEM | Start with one scalar program. Consider a second context only after identifying a concrete need |
| Eight 16-bit FSM descriptors plus four 32-bit DATA words. 80 bytes total nominal storage including both IMEMs | New sizing is 208 raw bytes before overhead. V2's 80-byte area reasoning cannot carry over |
| Four lane ACCs share a vector instruction and timing | Four TX/RX shifters with independent local timing are suggested. No separate vector fetch is assumed |
| Dedicated groups uio[3:0] and uio[7:4] plus V_SIDE and C_SIDE | Obsolete. Use the one shared pin pool and reserve roles only for the duration required |
| 20 MHz system, 1 MHz SPI, 8-bit tick divider | 66 MHz design target with recalculated timing. Example 16-bit timers can represent the listed slow rates |
| Fixed 64-bit SPI transaction consisting of CMD, 16-bit address, 32-bit data and tag. Prior response on a later NOP frame | Replaced by a candidate header-plus-payload scheme. Do not mix either wire protocol, offsets, host tools or golden bytes |
| CHIP_ID at 0x0000, DATA0 at 0x0040, scalar at 0x0100, vector at 0x0200, FSM at 0x0300 | Historical addresses only. Current region-based map appears in section 3 |
| Direct local DATA ports, host changes only while halted, scalar wins a simultaneous same-word store | Replace with explicit ownership, atomic commit, bounded arbitration and protection of running profiles |
| Scalar and vector HALT hold latches, ABORT releases pins. Host START resumes and FSM START restarts PC 0 | Useful issues to resolve. Define distinct start, resume, stop, abort and fail-safe semantics in the new ISA before coding |
| Independent vector program released by a scalar signal | New baseline launches a transfer descriptor. Demonstrate overlap without assuming a vector PC |

For recognizing older files, the V2 major opcode order from 0x0 to 0xF was `NOP LDI ALUI ALUR LDR STR SHIFT IO DIR WAIT JMP COUNT LOOP DELAY SIGNAL HALT`. Its old event bits were 0–3 lane-zero, 4 V_DONE, 5 C_DONE, 6 V_FAULT, 7 C_FAULT, 8/9 external rise/fall, 10/11 delay completion, 12/13 engine signal, 14 notification, 15 diagnostic. The V2 FSM encoded event [15:12], condition [11:10], true state [9:7], false state [6:4], action [3:0]. **Do not program those words into the revised bridge.** New per-job masks and event numbering remain undecided.

The retired example read an MSB-first SPI sensor byte, published it, generated UART 8N1 output and ran a separate synchronous four-lane transmitter. A small exploratory software check exercised byte packing for all 256 input values and two completion orders. There is no checked-in reproducible RTL regression for it. The owner rejected that example as the architectural basis. A reusable arithmetic check is that data 0x53 gives the 10-bit LSB-first UART frame `(0x53 << 1) | 0x200 = 0x2A6`, including start and stop. This checks byte packing only.

### ProTENS-V report

**Source** — `ProTENS_V4_0_Master_Project_Report.docx`, originally under the owner's Downloads/temp directory. This is a separate programmable FPGA tensor accelerator report. It describes SIMT and systolic cores, microcode, an AXI wrapper, FPGA block RAM and host control. No ProTENS RTL or signoff files were supplied as APEX implementation evidence.

| Report section | Reference mechanism | Lesson for APEX |
|---|---|---|
| 8.1–8.2 | ARM host, AXI conversion, 32-bit AXI4-Lite target, separate control, live status, sticky done, version, capabilities, counters and interrupt | Keep the host adapter separate. Make capabilities discoverable. Add diagnostic counters only if area permits |
| 8.2 and 11 | Different documentation revisions had swapped register offsets | Generate RTL constants, Python definitions, C definitions, documentation and readback tests from a single reviewed map |
| 8.3 | Words 0–2 fill 96 staging bits. Word 3 assembles and writes the complete 128-bit row | Track length, valid words or bytes, destination and transaction identity. Require complete data before commit. Avoid mixing writes from retries |
| 13.8 | Host-visible program window was smaller than the physical instruction memory | Advertise accessible size and test first, last and first invalid address |
| 13.3 | A pipelined producer needed to drain pending writes before switching banks | Transfer ownership only when the final write actually lands. Apply to packet publication, DMA-free forwarding and program activation. Do not copy a fixed two-cycle delay |
| 10–11 | Trace equivalence, randomized comparison, end-to-end images and host-side dry runs | Compare a software model and RTL with identical packet sequences. Reuse the transaction suite for an eventual AXI4-Lite adapter |

Do not transfer its 128 KiB address aperture, fixed base address, memory replication, vendor primitives, AI instructions, board frequencies or FPGA utilization figures. The use of 128-bit data is independent of its 128 KiB mapped address range.

### Important unresolved engineering details

These are issues to close during review. None changes the owner's goals.

1. **SPI response scheduling.** The parser learns the opcode only after the first incoming bits. Define whether a snapshot of the previous result always shifts out from bit zero, or introduce a turnaround phase. A FETCH-only output cannot depend on a command byte that has not arrived. Define the first reply after reset, what a malformed FETCH does, and how an overrun is reported without corrupting a pending reply.
2. **Address versus peripheral identity.** The two most significant nibbles select the APEX resource and channel. Define how the I²C device address, SPI CS selection, byte order and protocol repetition appear in the job or profile. Never treat a peripheral address as an IMEM or GPIO write.
3. **Admission and idempotence.** Reserve storage early enough to receive the frame, but do not send any output until commit. Specify tag lifetime, wraparound, duplicates, a lost acceptance reply, cancellation and reset recovery. A blind retry must not silently repeat an external write.
4. **Ordering and fairness.** Decide which job types may bypass a waiting job. Preserve per-destination ordering where required. Queue admission and byte-service arbitration are different decisions. Define fairness for both.
5. **No unbounded pause.** A synchronously clocked peripheral may tolerate byte gaps. UART reception cannot wait for an empty slot. Decide which profiles require preallocation, explicit throttling or overrun reporting. Verify automatic chains cannot deadlock with all four slots held.
6. **Atomicity boundary.** A packet can be published atomically in memory, but transmitted bits cannot be recalled. An error after byte 7 must report the transferred count and a protocol-safe recovery action.
7. **Timing resolution.** Define when a WAIT examines synchronized pins, whether an instruction retires on acceptance or completion, whether a delay includes its own issuing cycle, and how each strobe, shift and sample maps to system-clock edges. Specify operation when the divider changes.
8. **Program memory implementation.** Verify actual fetch latency, wait states, reset validity and branch timing using the chosen flop or memory implementation. The old combinational-fetch assumption need not hold.
9. **Independent channels.** A software WAIT in an I²C handler may prevent the scalar from issuing an unrelated new request. Existing timed shifters can keep going. Decide whether nonblocking issue, resumable contexts, an autonomous WAIT unit or another PC is justified.
10. **Fault scope.** Separate per-lane errors, job abort, global force-safe and reset. Assign ownership of flags, slot release and pin release once. No job should spuriously consume another job's interrupt.
11. **Capacity and fit.** Four slots and two banks are estimates. Include TX/RX staging, pin-selection cost, data selectors, validity tags, reset fanout, timers and physical overhead in the first measured comparison.
12. **End-to-end protocol scope.** Confirm whether the initial SPI sensor requires a command, continuous CS, dummy cycles or full duplex. Specify UART RX tolerance and I²C stretching and recovery. A one-byte primitive is not a complete peripheral transaction.

<a id="continuation"></a>

## 12. Continuation plan

### Stage 1 — single-core bridge

* Pin the matching competition template, license and physical constraints. Measure a minimal baseline.
* Verify SPI program loading, readback, address selection and atomic packet commit.
* Build one scalar control path and common GPIO bank. Demonstrate a timed UART byte and an external feedback branch. Establish the scalar-only performance baseline.

### Stage 2 — parallel timed transfers

* Add one local TX/RX shifter and timer, then replicate up to four lanes with masks, shared storage, arbitration and per-lane events.
* Verify simultaneous unequal-rate UART streams, SPI transfers, I²C ACK and stretching, and a sensor-to-UART route. Upload a custom protocol without changing RTL.
* Evaluate a small hardware job FSM against scalar scheduling. Add it only if it improves response time or removes measurable host intervention.
* For a separate SoC integration, consider AXI4-Lite as the maximum interface. Keep the competition wrapper SPI-only.

Each RTL block requires a self-checking bench. Record actual source revision, tool versions, commands, failures, passes and synthesis deltas on the implementation system. Check timing and area incrementally. Finish with routed timing, gate-level checks, DRC/LVS and Tiny Tapeout precheck.

### Deliverables in dependency order

| Step | What to produce | Evidence to move on |
|---|---|---|
| A. Architecture review | Workload table, overlap matrix, pin allocation, timing and area assumptions, owner decision log | Resolve the one-PC question and identify any unproven workload |
| B. Interface review | Versioned host format, register schema, reset/ownership table, slot and reply state machines | Walk through one successful transaction, one malformed transaction, one retry and one reset |
| C. Execution review | Instruction classes, addressing, exact timing, program size, assembler grammar and model | Hand-encode representative operations and fit actual control paths before assigning the full ISA |
| D. Platform baseline | Pinned template, selected wrapper, explicit source list, constraints and reproducible smoke test on the intended system | Successful baseline simulation and real synthesis report. Check license/provenance |
| E. First vertical slice | SPI loader → register access → inactive program bank → scalar → one shared pin | Host readback, an independently decoded UART byte, blocked invalid writes and safe abort |
| F. Feedback and receive | RX sampling and conditional branch, error/timeout status and packet ownership | End-to-end response to external feedback, with no stale RX exposure |
| G. Parallel transfers | One timed lane, then four, arbitration, masks and completion handling | Unequal-rate and contention tests with measured incremental area and timing |
| H. Autonomous bridge | Validated two-device route and a custom program replacing a standard one | Host-free forwarding between devices, no output on input failure, trace and decoded result |
| I. Optimization and optional hardware | Job FSM if beneficial, smaller alternatives if needed. Separate AXI4-Lite integration only if useful | Compare against scalar scheduling under identical traffic. Preserve functional equivalence |
| J. Submission | Reproducible release, documentation, example programs, constraints, checks, physical outputs and evidence | Confirm current official requirements and actual results. No readiness claim until supported |

Run the physical flow early enough to inform capacity decisions. Do not leave all synthesis and placement until the end. If time is tight, prioritize one complete, useful, reprogrammable route with evidence over a larger list of unverified protocol names.

### Software that will make the hardware usable

* **Machine-readable specification.** One source for register offsets, side effects, permissions, reset values, image version, enum values and bit fields. Generate or systematically cross-check RTL, documentation and host constants.
* **Assembler.** Symbolic labels, bounds and mask validation, profile declarations, cycle listings, explicit error diagnostics and instruction image packing. Add disassembly or a readable listing for debugging.
* **Reference model.** Model scalar retirement, synchronized pin inputs, timer reload, lane phases, packet lifetime and event transitions. Keep independent wire decoders so the same implementation bug does not define both stimulus and expected result.
* **Host library and CLI.** Read chip identity and capabilities, upload and check an image, select a profile, submit a job, query credits, fetch results, diagnose timeout and release a slot. Keep transport-specific code separate from job semantics.
* **Examples.** Minimal UART, SPI loopback or modeled peripheral, I²C register read, masked unequal-rate transmission, autonomous sensor forwarding and a programmable custom waveform. Each needs an expected output and failure case.

<a id="verification"></a>

## 13. Verification and evidence

### What has actually been checked

The workspace and supplied planning materials were inspected. Previous work checked architecture arithmetic, recorded illustrative byte-packing and event-order examples and checked the local documentation links and SVG structure. None constitutes APEX RTL simulation, gate-level verification, timing closure or area measurement. An earlier local probe saw Icarus Verilog and VVP 0.9.7 and did not find Yosys on that shell's PATH. Those observations are incidental and say nothing about the owner's implementation machine. Do not require that tool version or treat the missing local tool as a blocker.

### Minimum self-checking tests

| ID | Stimulus | Required observation |
|---|---|---|
| R01 | Reset or deselect mid-header, mid-upload, mid-TX and mid-RX | Defined idle outputs, bidirectional release, no partial commit, no spurious IRQ, explicit rearm |
| H01 | Vary CS/SCK phase, gaps, bit counts and MOSI transitions within contract | One response per accepted request, no side effects on malformed traffic |
| H02 | Unknown opcode, illegal address or alignment, read-only writes, wrong mask, byte overrun | Deterministic error and unchanged protected state |
| H03 | FETCH immediately after reset, slow reply, truncated FETCH, pending reply and second request | Stable previous response until consumption and defined retry behavior |
| P01 | 1, 3, 4, 15 and 16 bytes. Interrupt after the third 32-bit word of a 16-byte packet | No output before exact commit. No stale high bytes. Zero and 17-byte cases obey explicit operation rules |
| P02 | Fill all slots, retry while full, release wrong slot or use duplicate tag | No overwrite, no duplicate external side effect, credit balance restored after proper release |
| P03 | RX completion and handoff while last storage write is delayed | Consumer sees all valid bytes exactly once and no partial data |
| M01 | Last legal instruction address, first illegal address, holes, inactive-bank writes while executing | No alias, active image unchanged, invalid image rejected |
| M02 | ACTIVATE with queued work, stalled I²C transfer and outstanding results | No mid-frame switch, specified timeout, existing results remain readable |
| C01 | Every instruction, reserved fields, loop count edges, stalls, branches, timeout and abort | Match the retirement model. No repeated store, launch or pin transition during a stall |
| G01 | Invalid pin ID, input-only output request, two simultaneous writers, valid shared input | Reject illegal grants before changing outputs. Reassignment starts from safe idle |
| G02 | Open-drain traffic with external low, pull-up and delayed release | Never actively drive high. Observe actual SCL/SDA before proceeding |
| L01 | Masks 0000, 0001, 0011, 0101 and 1111, plus all remaining combinations | Reject empty group, correct routing, inactive outputs unchanged, no unintended completion dependencies |
| L02 | Two different rates and unrelated active job on another lane | Independent edge timing. Slow completion cannot corrupt a fast result or block previously scheduled edges |
| L03 | Shared TX buffer with two consumers, RX pressure, full-duplex resource request | Retain storage until last reader, avoid overwrite, reject insufficient capacity before start |
| E01 | Simultaneous lane completions, fault and completion together, clear/set race | Sticky events, fault precedence, no lost new event, completion bound to the correct tag |
| E02 | Host polling and optional IRQ, repeated trigger while busy, queue overflow | No spurious duplicate launch, defined coalescing or reporting policy and proper acknowledgement |
| U01 | UART 8N1 at target rates, clock mismatch, bad start/stop and back-to-back frames | Independent serial decoder matches expected data and flags errors |
| S01 | SPI controller target model with delayed MISO, CS and setup/hold checks | Correct bit order, TX/RX alignment and timing at supported modes |
| I01 | I²C address ACK/NACK, repeated START, stretch and stuck bus | Correct line ownership, bounded recovery, no forwarding of rejected data |
| A01 | A successful sensor event followed by a failed read | Exactly one forwarded UART frame for each valid payload, none for failed input |
| X01 | Optional AXI4-Lite AW-first, W-first, simultaneous channels, R/B backpressure and reset | Exactly one effect per accepted transaction, valid data held stable, SPI/AXI equivalent outcomes |

Use randomized relative phases, busy intervals and fault injection in addition to directed tests. Apply timeouts. Preserve failing seeds. Capture edge-level timing with protocol decoders and assert expected absence of output too. A waveform screenshot or successful compile alone does not demonstrate correctness.

### Invariants worth expressing as assertions

* Every output-capable pin has zero or one active owner. A released open-drain pin has output enable low. For each driven open-drain pin the drive value is zero.
* No lane receives a launch unless all resources required by the job were granted. No incomplete slot is readable by a consumer.
* A stalled request preserves address and payload. After acceptance it cannot cause a second operation while a response is stalled.
* A running instruction bank is immutable. Execution cannot start from an invalid image. Activation cannot mix old and new instructions.
* Every slot is in exactly one lifecycle state. Pending result storage is not free. An unselected lane never contributes to the selected job's completion test.
* Completion follows the final external hold interval and the last accepted RX write. A new event is not erased by a simultaneous acknowledgement.
* Under bounded handshakes, deadlines and fair arbitration, an admitted job reaches either success or a reported error. A device allowed to hold a line indefinitely requires an explicit timeout assumption.

### Evidence format for the implementation system

Record an entry per stage. Leave unknown values marked **unmeasured**. The following is a blank template, not a run log.

```text
Date and machine / OS
Repository commit and local modifications
Template, PDK and library revisions
Tool names and versions
Parameters, clock constraints and corners
Exact commands and working directory
Test names, seed, expected result, actual pass/fail
Mapped area, cell count, memory implementation and stage
Setup/hold slack and failing paths at stated conditions
I/O timing, sustained payload rate, dropped bytes, queue high-water mark
Physical checks, artifact locations and unresolved issues
Decision taken and evidence for the decision
```

Compare configurations under the same flow and timing conditions. Report both burst and sustained payload rates including headers, replies, release, inter-frame gaps, backpressure and error recovery. Separate theoretical 66 MHz cycle counts from achieved post-route frequency. Confirm mapped area versus usable floorplan, placement utilization, routing congestion and the actual meaning of the 0.80 mm² budget. Do not equate generic gate counts with silicon area. Run appropriate placement, clock-tree, route, extraction, static timing, DRC, LVS, precheck and gate-level checks for the selected flow.

<a id="sources"></a>

## 14. References, licensing and next-session instructions

The links identify the materials used in earlier architectural discussions. For implementation, verify the current release, pin the exact revision and record the scope of any source reuse. A web link is not a pinned dependency.

| Reference | Why it matters |
|---|---|
| [Jane Street competition announcement and FAQ](https://blog.janestreet.com/protocol-emulator-asic-competition/) | Official scope, process, pin count, board timing, deadline, judging and submission context |
| [Tiny Tapeout IHP Verilog template](https://github.com/TinyTapeout/ttihp-verilog-template) | Candidate official project foundation. Confirm the actual CMOS5L workflow, tile settings, wrapper, constraints, source manifest, tests and current license before adapting |
| [LibreLane](https://github.com/librelane/librelane) | Physical design flow reference. Use versions compatible with the chosen template |
| [RP2350 datasheet](https://datasheets.raspberrypi.com/rp2350/rp2350-datasheet.pdf) and [Pico SDK](https://www.raspberrypi.com/documentation/pico-sdk/hardware.html#hardware_pio) | PIO architecture, state machines, instruction semantics and comparison methodology |
| [NXP SC18IS604 bridge](https://www.nxp.com/docs/en/data-sheet/SC18IS604.pdf) and [Analog Devices SPI introduction](https://www.analog.com/en/resources/analog-dialogue/articles/introduction-to-spi-interface.html) | Real bridge buffering and host framing background. Use actual peripheral datasheets for final SPI timing |
| [NXP UM10204](https://www.nxp.com/docs/en/user-guide/UM10204.pdf) | I²C timing, open drain, ACK, repeated START and clock stretching |
| [Arm AXI specification IHI 0022H](https://developer.arm.com/documentation/ihi0022/h/) | AXI4-Lite protocol in part B1. Optional adapter only |

The V2 handbook additionally identified a possible previous local SPI exercise, [jakubcabal/spi-fpga](https://github.com/jakubcabal/spi-fpga), [nandland/spi-slave](https://github.com/nandland/spi-slave), [lawrie/fpga_pio](https://github.com/lawrie/fpga_pio), [tcmichals/pio2](https://github.com/tcmichals/pio2), [jgpeiro/axi_pio_cocotb](https://github.com/jgpeiro/axi_pio_cocotb) and [Pico examples](https://github.com/raspberrypi/pico-examples). Treat them as research leads. No local SPI RTL was found in this checkout. No reuse permission, pinned SHA, completed license audit or integration is implied. Avoid wholesale import of a CPU, an entire PIO clone or vendor-specific memory. No project license should be silently chosen on the owner's behalf.

### How to communicate with the owner

Start with a brief explanation of what the chip does, the design approach, actual progress and the few choices that need focus. Follow with a diagram, a concrete transaction and cycle or storage arithmetic. Explain trade-offs using the same workloads. Distinguish proposed, agreed, calculated, simulated and physically measured values. Avoid presenting an aspirational feature list as implemented capability. The owner prefers architecture decisions in parts and will run hardware tools on a separate system.

</details>
