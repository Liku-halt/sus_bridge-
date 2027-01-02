# APEX version 3.0

A four-wire SPI host loads the active program through a staging bank. The same connection submits complete data packets and reads results. Every context has an independent PC. One two-cycle fetch/execute path shares instruction bandwidth while five local timing machines work concurrently.

![Integrated modular RTL schematic](SCHEMATIC.svg)

| Start here | Contents |
|---|---|
| [Modular Architecture](ARCHITECTURE_MODULAR.md) | Decomposed RTL module boundaries, packed Verilog-2005 ports, single-writer matrix, and dynamic GPIO direction contract |
| [Programming Manual](PROGRAMMING_MANUAL.md) | Extended macro assembler syntax, predefined port drivers, all 11 protocol libraries (`programs/lib/*.inc`), and all 7 example programs with source, expanded assembly, and machine code |
| [Protocol run and wiring](PROTOCOLS.md) | All 24 pads, per-protocol pin numbers, 5-context parallel run, and macro example excerpts |
| [ISA revision 2](ISA.md) | Centralized `apex_isa.json` specification, 58 binary encodings, dynamic GPIO port drivers, profiles, faults, events, monitor, and slots |
| [SPI](SPI.md) | Request bytes, CRC-16/CCITT-FALSE, clock margins, program upload, and activation |
| [Decisions](DECISIONS.md) | Architecture history, accepted choices, V3.0 modularization, and remaining physical work |
| [RTL](../src/README.md) | Top level, `test/rtl.f` manifest, modular block ownership, and unit testbenches |
| [Programs](../programs/README.md) | Baseline images, 11 reusable `.inc` macro libraries, and 7 example programs |
| [Icarus instructions](../test/README.md) | Unit, baseline, directed V3, and example testbenches under `tools/regress.py` |
| [Tools](../tools/README.md) | `gen_isa.py`, `apex_asm.py`, `test_asm.py`, and `regress.py` |
| [Verification record](../reports/verification.md) | Exact commands, tool versions, observed PASS/FAIL counts, and unverified physical targets |

The [parallel waveform](../reports/parallel.svg) comes from an Icarus simulation of the integrated RTL. The `66 MHz` clock target and `0.80 mm²` CMOS5L area budget are unverified physical targets; no generated clocks or PLL are included, and Yosys/Vivado synthesis runs remain separate.
