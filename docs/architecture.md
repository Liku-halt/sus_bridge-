# APEX programmable protocol bridge

> The [V3.0 decision log](../version%203.0/DECISIONS.md) supersedes this draft. Four-wire SPI including live uploads and 20 device pins are confirmed. Each lane branches independently with its own PC in shared instruction memory. The single-PC discussion and SVG below are historical.

**Architecture decision draft · before RTL**

This proposal replaces the V2 split GPIO and separate scalar/vector program model. It records options and suggested values for review. The repository has no implemented ISA, working protocol engines or physical measurements. No packet encoding here is frozen.

![APEX architecture with one shared GPIO bank](apex-architecture.svg)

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

## 5. Scalar, lanes and registers

The scalar has one fetch/decode path. It checks the job profile, branches on feedback, sets up a direct operation or launches a transfer. It can work on another ready job while a lane shifts. A blocking WAIT would stop that one instruction stream. The lane timers continue regardless. Use nonblocking dispatch or poll/branch when more work is pending.

Each lane is a small timed shifter with local phase state and a configurable period. It can finish an already launched sequence without fetching another instruction. Provide programmable first/last levels, shift order, sample edge, bit count and optional prefix/suffix for framing. The initial engine should demonstrate one lane before replication. A group start with a common strobe requires matched periods and phase. Separately clocked lanes can run different bounded transfers. They cannot each execute arbitrary branch-heavy programs concurrently. See the [ISA and RP2350 comparison](isa.md).

**An 8-bit lane stores a byte.** With one serial output per lane a shift step sends one bit from each selected byte. Four lanes send four bits per strobe and need eight strobes to send 32 bits. An eight-wire parallel byte per strobe would require a separate eight-pin operation. One scalar step or shift step can consume multiple 66 MHz clocks.

Two distribution modes are useful. In broadcast mode each selected lane reads the same bytes. In striped mode distribute bytes across enabled lanes in ascending lane order. A 16-byte packet on mask 0011 gives bytes 0,2,…,14 to lane 0 and 1,3,…,15 to lane 1. The first version can require equal lengths for a shared strobe. Reject incompatible tails or use individually timed outputs. A masked-off idle lane gets no timer start, shift, pin update or completion requirement. A disjoint job already using another lane must continue undisturbed.

| Storage group | Suggested contents | Update policy |
|---|---|---|
| Shared | Four 32-bit scratch registers, capabilities, event masks, queue status | Router owns writes. Engines exchange bulk data through slots. Host writes scratch only when unclaimed |
| Private scalar | PC, 16-bit accumulator, count, wait condition and deadline | Scalar retires once per accepted operation, host debug writes only while stopped |
| Private per lane | 8-bit TX and RX shifters, 16-bit timing counter/reload, phase, bit and byte counts, selected slot, error, busy and progress | Snapshot profile at launch. Keep live state local. Reject changes while in use |
| Common pin bank | Role-to-pin selection, output latch, direction, idle, open drain, readback and owner | Shared physical resources, no separate scalar and vector pin registers driving the same pad |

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

## 7. Example transactions

### Host sends one 128-bit packet to two channels

1. Load a program into the inactive bank. Configure independent UART TX on G8 and G9. Set lane 0 to 115200 baud and lane 1 to 9600. Select striped distribution.
2. Submit tag 0x31 to **0x2E00**, length 16, mask **0011**, bytes 00 through 0F. The parser reserves slot 0. After 12 bytes there is still no launch.
3. At byte 16 and valid CS release, mark slot 0 ready. The scalar requests both lanes in one grant. Lane 0 emits 00,02,…,0E and lane 1 emits 01,03,…,0F. Lanes 2 and 3 stay idle.
4. Eight 8N1 bytes take about 0.695 ms on lane 0 and 8.33 ms on lane 1. After the first completion the done mask is 0001. Once it reaches 0011 the host can fetch the result and release the slot. The slot is held by the slower lane.
5. While those lanes run, a unicast transfer to 0x2200 with mask 0100 may use lane 2 if the scalar, storage and pin resources are available. A busy lane 1 cannot delay lane 2's already scheduled pin edges.

### Autonomous peripheral-to-peripheral bridge

Program a sensor-ready input on G15, SDA on G0, SCL on G1 and UART TX on G8. On a synchronized ready edge the scalar requests a free RX slot, drives the I²C address and register index, checks ACK and uses a repeated START for a two-byte read. It acknowledges the first byte, NACKs the last and issues STOP. Only then publish length 2. Launch lane 0 UART TX from that same slot. On sensor NACK or timeout, record the cause and suppress UART output. No SPI transfer or host-side byte copy is needed between the two device transactions. This is a target test, contingent on fitting and verifying the microprogram.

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
