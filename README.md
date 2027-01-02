# SUS Bridge / APEX V3.0

APEX is a programmable protocol bridge. Four fixed SPI pins carry programs, data, results and status. Four 8-bit lanes and one 32-bit scalar share one instruction memory, one fetch/decode unit and 20 assignable peripheral pins. Each context has its own PC and timing machine.

[Architecture schematic](version%203.0/SCHEMATIC.svg) · [ISA](version%203.0/ISA.md) · [Pin assignments and packets](version%203.0/PROTOCOLS.md) · [Measured waveforms](reports/parallel.svg) · [Verification record](reports/verification.md)

Run `python tools/regress.py` from the repository root with Python and Icarus Verilog installed. The regression assembles three images and runs four self-checking benches, including two UART links, SPI, I²C and an independent 16-byte scalar transfer together.

The [current handoff and remaining tasks](APEX_AGENT_HANDOFF.md) summarize the passing Icarus checkpoint and the next verification phase. The [V3.0 project guide](version%203.0/README.md) indexes the current files. The [top level](src/top/tt_um_apex.v) and [source list](test/rtl.f) define the integrated RTL. Vivado verification, physical timing and area checks are pending. The files in `docs/` are historical design material.
