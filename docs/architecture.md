# Draft architecture

Host SPI loader → register bridge → program/data storage and bus routing → scalar engine + four-lane vector engine → GPIO routing. A hardware event controller and mailbox connect the engines.

Scalar: PIO-inspired independent instruction execution, branches, waits, dispatch and status handling. Vector: shared opcode/decode with independent lane data, masks and proposed shift/timing resources. Scalar dispatches commands; vector reports completion/error/conditions; scalar branches. Autonomous lanes and independent vector execution are candidates, not settled.

Proposed four-wire SPI configuration/readback uses three dedicated inputs and one output. Remaining GPIO ownership and clock-domain strategy need review. Target IHP CMOS5L, 8×4 tiles; confirm exact competition wrapper, dimensions, pin budget and constraints from official rules before implementation. No area estimate is verified.

Open decisions: instruction width/depth, lane width, operand format, bus protocol, mailbox capacity, arbitration, event semantics, GPIO routing, reset, clock targets and CDC. Compare scalar-dispatched vector execution against independent vector sequencing using representative workloads.
