# APEX version 3.0

A four-wire SPI host loads the active program through a staging bank. The same connection submits complete data packets and reads results. Every context has an independent PC. One two-cycle fetch/execute path shares instruction bandwidth while five local timing machines work concurrently.

![Integrated logical RTL schematic](SCHEMATIC.svg)

| Start here | Contents |
|---|---|
| [Protocol run and wiring](PROTOCOLS.md) | All pads, per-protocol pin numbers, four exact packet headers and expected replies |
| [ISA revision 2](ISA.md) | Binary fields, assembly instructions, profiles, faults, events, monitor and slot operations |
| [SPI](SPI.md) | Request bytes, CRC, clock margins, program upload and activation |
| [Decisions](DECISIONS.md) | Architecture history, accepted choices, bandwidth estimates and remaining work |
| [RTL](../src/README.md) | Top level, source manifest and block ownership |
| [Programs](../programs/README.md) | Assembly images with multiple entry points |
| [Icarus instructions](../test/README.md) | Compile and repeat the tests, inspect waveforms |
| [Verification record](../reports/verification.md) | Versions, actual results, limitations and pending checks |

The [parallel waveform](../reports/parallel.svg) comes from a simulation of the integrated RTL. The protocol routines demonstrate the V3.0 primitives ahead of the V3.1 hardware interoperability work. The input clock target is 66 MHz. No generated clocks or PLL are included. Vivado and the 0.80 mm² physical budget are separate checks.
