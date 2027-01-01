# Execution roadmap

1. Verify competition requirements and obtain the official matching template. Freeze only the external interface when verified.
2. SPI slave + register bridge: read/write, malformed frames, reset and CDC tests.
3. Program/data memory and bus routing: define address map, arbitration and access rules.
4. Scalar custom engine: minimal ISA draft, branch/wait/shift tests.
5. Four-lane vector engine: shared decode, lane masks, independent operands; measure area incrementally.
6. Event controller and mailbox: command acceptance, busy/done/error, event acknowledgement and backpressure.
7. GPIO routing and top-level integration; test ownership and safe reset.
8. Demonstrate parallel SPI/WS2812/DShot candidates and scalar-vector handoffs; confirm actual supported protocols.
9. Run synthesis, floorplan, place/route, STA, DRC/LVS and document reproducible evidence.

Each phase ends with review, self-checking simulation and appropriate synthesis measurements. Keep scope flexible until area and timing evidence is available.
