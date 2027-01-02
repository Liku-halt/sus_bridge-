# SUS Bridge (APEX) — Version 3.0

Start with the [V3.0 architecture diagram and decisions](version%203.0/DECISIONS.md#functional-structure). Four SPI pads carry live program uploads, commands, payloads and status. The remaining 20 positions form one shared peripheral pin pool.

Draft programmable protocol bridge ASIC for Jane Street × Tiny Tapeout. The [Version 3.0 project](version%203.0/README.md) uses one shared instruction memory with independent program counters for the scalar and each lane.

The [SPI loader RTL](src/loader/README.md) and [testbench](test/README.md) are written but [unverified](reports/loader.md). The [earlier diagram](docs/apex-architecture.svg), [architecture draft](docs/architecture.md), [ISA comparison](docs/isa.md) and [roadmap](docs/roadmap.md) predate the independent lane PCs. See [AGENTS.md](AGENTS.md) for repository instructions.
