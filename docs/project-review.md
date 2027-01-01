# SUS Bridge / APEX project review and AMBA proposal

> Historical V2 review. The [current architecture proposal](architecture.md) supersedes the split pin map, two instruction streams and APB milestone. AXI4-Lite is the maximum planned AMBA interface.

1 January 2027 · Repository baseline `0b2c4be` · Proposal for review before RTL

## 1. What we are building

APEX is a small programmable chip for generating and sampling digital signals at predictable times. A host loads short programs and data over SPI. The chip then runs those programs locally. Changing a program could switch the same hardware from UART transmission to a custom sensor handshake.

The main design question is whether four synchronized data lanes can do useful work in parallel while a small scalar engine handles irregular timing and decisions. The best demonstration would show the host starting a job once, the engines handing work to each other, and a decoder checking the output pins without host intervention.

## 2. How it would work

| Step | Example job | What to check |
|---|---|---|
| Configure | Stop both engines, upload programs, set pin directions and preload four bytes in DATA0 | Read back the program and data before enabling outputs |
| Trigger | An external edge sets a pending event. A sequencer starts the scalar engine | A stale event cannot start the job twice |
| Decide | The scalar program waits for a ready input, asserts a control pin and signals completion | A stalled wait leaves the pins unchanged |
| Transmit | The sequencer starts the vector program. Each lane shifts one byte under a common strobe | Eight rising edges carry four distinct bytes, MSB first |
| Finish | The sequencer raises a masked interrupt. The host reads and acknowledges it | Check final pin levels, event clearing and a second run |

The host SPI link configures APEX. The programmed pins implement the user's external protocol. AMBA would provide a third interface for a processor integrating APEX into a larger chip. These paths serve different purposes.

## 3. Current progress

The tracked tree has 23 files, all Markdown except `.gitignore`. The repository defines the problem, block boundaries and verification goals. The attached implementation plan provides more detail than the checked-in draft.

| Repository area | Present | Missing evidence |
|---|---|---|
| [Architecture](architecture.md), [ISA](isa.md), [roadmap](roadmap.md) | Proposed blocks, options and milestones | Agreed execution model, encodings, register and timing contracts |
| [RTL](../src/README.md) | Eight block directories with README files | Synthesizable modules, wrapper and source manifest |
| [Programs](../programs/README.md), [tools](../tools/README.md) | Candidate workloads | Assembler, reference model, SPI client and binaries |
| [Verification](verification.md), [tests](../test/README.md), CI | Test objectives | Self-checking benches, executable workflow and regression results |
| [Physical design](../physical/README.md), [reports](../reports/README.md) | Evidence requirements | Template integration, synthesis, timing, layout and precheck |

Local inspection used `git status -sb`, `git log -4 --oneline` and `git ls-files`. Both `iverilog -V` and `vvp -V` reported 0.9.7. PowerShell did not resolve Yosys on PATH. No APEX simulation, synthesis or physical checks were run. The plan's dates and the other project's FPGA results provide no evidence of APEX performance.

## 4. Where to focus first

1. **Establish the build.** Pin the matching template revision and verify its license, wrapper, reset and flow. Run a minimal self-checking simulation and an early physical build. The [Jane Street announcement](https://blog.janestreet.com/protocol-emulator-asic-competition/) specifies IHP CMOS5L, up to 8×4 tiles, 8 inputs, 8 outputs and 8 bidirectional pins, with a deadline of 18 January 2027 at 11:59 pm AoE.
2. **Resolve control ownership.** The repository considers scalar dispatch. V2 gives each engine a program counter and allows a hardware sequencer to start either one. Prefer independent programs, host start first, then add event sequencing. Use one command arbiter. A host command rejected during an autonomous job must have no side effects. Force-safe takes priority.
3. **Prove a complete register transaction.** Read CHIP_ID, write DATA0 and read it back through actual SPI pins. Reject short and overlong frames, invalid addresses and denied writes. Reset mid-frame must leave no pending write.
4. **Prove timing on pins.** Start with scalar UART TX and the four-lane shift. Compare decoded data, edge times, stalls and output enables against a software model. Then demonstrate an autonomous handoff. Defer additional protocols until these pass.
5. **Measure each addition.** Compare scalar alone, scalar plus vector, then events and sequencer using the same constraints. Record mapped area, timing slack, cycles per job, useful bits per second and host transactions. Keep the AMBA wrappers in separate builds until there is a reason and budget to include one in the competition design.

## 5. What to take from APEX_V2_IMPLEMENTATION_PLAN(1).md

These are proposed choices from sections 3–11. The [repository draft](architecture.md) still leaves them open.

| Component | V2 proposal | Consequence |
|---|---|---|
| Host | SPI Mode 0, 64 bits, MSB first, command + 16-bit byte address + 32-bit data + tag | Commit only when chip select rises after exactly 64 edges. Fetch the previous response with NOP |
| Timing | One system clock, synchronized external inputs, clock enables every divider + 1 cycles | 20 MHz system and 1 MHz host SPI are targets. Check minimum high, low and chip-select times |
| Scalar C | 16 × 16-bit program, 16-bit accumulator, branches, wait, shift and loop | Handles decisions and custom pin sequences |
| Vector V | 8 × 16-bit program, one decoder and PC, four masked 8-bit accumulators | Four data streams share timing and control flow |
| Shared data | Four 32-bit words, low byte maps to lane 0 | Host writes only with both engines halted. Scalar wins same-word stores. Vector retries without retiring |
| Events | 16 sticky flags, masked level IRQ, eight 16-bit sequencer descriptors | New events win over simultaneous clears. Repeated events can merge |
| Storage | 32 B scalar + 16 B vector + 16 B sequencer + 16 B shared | 80 B excludes execution state, synchronizers, staging and debug |
| Pins | Inputs 0–2 for SCK, MOSI, CS_N. Outputs 0–3 for MISO, IRQ, V_SIDE, C_SIDE. Bidirectional 0–3 vector and 4–7 scalar | Dedicated MISO drives low when inactive. Open-drain operation requires release through output enable and external pull-ups |

Use synchronous active-low reset internally subject to wrapper review. On reset, stop execution, fill program slots with HALT, clear data and events, drive safe outputs and release all bidirectional pins. Disable must force safe pins. HALT retains pin state, so specify the idle level in each program. ABORT releases pins. Host START resumes at the current PC, including a HALT instruction. A sequencer restart must explicitly reset the PC.

**Two useful acceptance tests**

- Load DATA0 = `0x281E140A` and DATA1 = `0x04030201`. A four-lane add followed by a store should give DATA2 = `0x2C21160B`. Repeat with selective masks and check untouched bytes.
- The proposed eight-word transmitter uses 36 ticks for 32 useful bits. At the target 20 MHz and divider zero, that is 1.8 µs per job. A 1 MHz SPI write plus fetch takes at least 128 µs before chip-select gaps. Report burst and sustained rates separately. An internal bus upgrade alone cannot remove the serial refill limit.

## 6. What to extract from ProTENS_V4_0_Master_Project_Report.docx

ProTENS is a programmable FPGA tensor accelerator. Its most useful contribution here is how software controls autonomous hardware. The report describes an ARM processor accessing a 32-bit AXI4-Lite peripheral through an AXI converter, with an interrupt for completion. The following adaptations are based on the report, without independent access to its RTL or logs.

| Report section | ProTENS design or lesson | APEX adaptation |
|---|---|---|
| 8.1–8.2 | Separate bus wrapper, command pulses, live busy, latched completion, cycle count, version and capabilities | Keep one register bank behind all transports. Expose supported features and a job cycle counter if area allows. Use existing sticky events for completion |
| 8.2, 11 | Earlier software documentation swapped two offsets | Generate RTL constants, Python definitions, C headers and tests from one reviewed register description |
| 8.3, 13.8 | Stage three 32-bit writes and commit a 128-bit row on the fourth | APEX mailboxes already fit one word. For future multiword jobs, track valid words and job identity, then commit atomically. Discard partial state on abort |
| 13.8 | Physical program depth exceeds the host-visible window | Advertise accessible depth. Test first, last and first invalid addresses without aliasing |
| 13.3 | Switching banks too early endangered trailing writes | If double buffering is added, transfer ownership only after the last accepted store. Assert DONE after data is visible |
| 10–11 | Trace comparisons, randomized checks, complete programs and host dry runs | Replay identical operations through SPI and AMBA. Compare register state, events and pin traces relative to accepted START |

Leave the 128 KiB aperture, FPGA memory replication, neural opcodes, DSP arrays and board-specific clock targets with ProTENS. APEX needs a small register peripheral. The report demonstrates AXI4-Lite. APB is an additional recommendation for APEX.

## 7. Proposed AMBA upgrade

The V2 plan deliberately starts with a local single-request interface. Preserve it as the internal boundary and select one host adapter per build.

```text
Tiny Tapeout    SPI frame parser  ─┐
Small SoC       APB4 peripheral   ─┼─ choose one at build time
FPGA / SoC      AXI4-Lite target  ─┘          │
                                      register router
                                    /        |        \
                              C and V     DATA0–3    events / IRQ
                                  |
                            timed GPIO
```

**Shared contract.** Use aligned 16-bit byte addresses and 32-bit data. Accept one request at a time, snapshot pre-edge read data, and return one completion per accepted request outside reset. Capture the V2 one-cycle response in each adapter until its host accepts it. Never repeat a write during a stall. Keep local engine stores independent of host traffic. Use a common clock for each build. A different bus clock would require a verified CDC bridge.

| V2 byte offsets | Function |
|---|---|
| `0x0000–0x0010` | Identification, version, global control/status and SPI diagnostics |
| `0x0020–0x0028` | Pending, set and clear events |
| `0x0040–0x004C` | DATA0–3 |
| `0x0100`, `0x0140–0x017C` | Scalar control and 16 program slots |
| `0x0200`, `0x0240–0x025C` | Vector control and 8 program slots |
| `0x0300`, `0x0340–0x035C` | Sequencer control and 8 descriptors |

This is a selected map. Include both tick dividers at `0x0124` and `0x0224` from V2 §7.3 in the register source. Reserve new telemetry offsets only after review. Keep SPI diagnostics reserved in builds without SPI.

### First AMBA milestone — APB4

Use the [Arm APB specification](https://developer.arm.com/documentation/ihi0024/latest/). Capture setup, issue once in access, hold off completion with PREADY until the result is available, and return PRDATA or PSLVERR on completion. Check back-to-back transfers, wait states, reset, alignment and write strobes. APB suits occasional register accesses and gives a small first integration target.

### Second milestone — AXI4-Lite

Follow [Arm IHI 0022H, part B1](https://developer.arm.com/documentation/ihi0022/h/). Buffer write address and write data independently in either order. Issue a single write after both arrive. Hold BVALID and BRESP through response stalls. Capture read addresses once and hold RVALID, RDATA and RRESP stable until accepted. Serialize competing reads and writes with explicit arbitration. Test address-first, data-first, simultaneous arrivals, prolonged backpressure and reset between channels.

Proposed write policy for both wrappers is full strobes for writes, zero strobes as a no-op, and rejection of other partial writes without changing state. Return PSLVERR or AXI SLVERR for invalid local accesses. Preserve detailed failure reasons in a diagnostic register if needed. Verify that host drivers issue aligned full-word writes, including zero-extended 16-bit instructions.

### Release criteria

Run the same program through all three builds and check identical results, interrupt behavior and output timing from the start of execution. Randomize bus delays and verify each accepted command acts exactly once. Record tool versions, commands, commit, pass/fail, synthesis deltas and timing per build. Defer AHB-Lite until a target SoC needs it. Consider streaming or DMA only after sustained-transfer measurements justify the extra buffering and verification.
