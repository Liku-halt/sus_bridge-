# Decision and implementation sequence

The [shared GPIO architecture](architecture.md) and [ISA comparison](isa.md) are proposals. Resolve the timing, capacity and ownership questions before creating RTL interfaces.

## Review first

1. Agree on physical pin capabilities, 66 MHz design target, board clock assumptions, 0.80 mm² budget and acceptance workloads.
2. Define which protocols must overlap and whether two simultaneous branching programs are required. Agree on pin roles and a maximum number of active links.
3. Freeze the host header, response lifecycle, flow control, address map, packet ownership and error policy. Calculate sustained host and lane rates.
4. Fit the example programs, assign ISA fields and define bus widths, arbitration bounds and feedback timing. Decide how many packet slots and instruction banks are affordable.
5. Establish externally observable test vectors for reset, partial packet, disabled lanes, pin conflicts, retries, timeouts, runtime updates and concurrent completion.

## Stage 1 — single-core bridge

* Pin the matching competition template, license and physical constraints. Measure a minimal baseline.
* Verify SPI program loading, readback, address selection and atomic packet commit.
* Build one scalar control path and common GPIO bank. Demonstrate a timed UART byte and an external feedback branch. Establish the scalar-only performance baseline.

## Stage 2 — parallel timed transfers

* Add one local TX/RX shifter and timer, then replicate up to four lanes with masks, shared storage, arbitration and per-lane events.
* Verify simultaneous unequal-rate UART streams, SPI transfers, I²C ACK and stretching, and a sensor-to-UART route. Upload a custom protocol without changing RTL.
* Evaluate a small hardware job FSM against scalar scheduling. Add it only if it improves response time or removes measurable host intervention.
* For a separate SoC integration, consider AXI4-Lite as the maximum interface. Keep the competition wrapper SPI-only.

Each RTL block requires a self-checking bench. Record actual source revision, tool versions, commands, failures, passes and synthesis deltas on the implementation system. Check timing and area incrementally. Finish with routed timing, gate-level checks, DRC/LVS and Tiny Tapeout precheck.
