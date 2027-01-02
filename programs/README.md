# V3.0 example images

Each image is a separate 128-word assembly program. Change the profile entry to select a routine. All entry numbers below are decimal word addresses.

| Image | Selected entries | Self-checking bench |
|---|---|---|
| [parallel.asm](parallel.asm) | UART 0, SPI 8, wide scalar 20, I²C 36 | [tb_parallel](../test/tb_parallel.v) |
| [protocols.asm](protocols.asm) | DShot 0, shared strobe 4, SPI modes 8/16/24/32, handshake 40, PWM8 88 | [tb_protocols](../test/tb_protocols.v) |
| [bridge.asm](bridge.asm) | Invert 0, scalar arithmetic 8, UART 16, exchange 24, feedback 32, monitor 40, pulse 48, forward 56, open drain 64, UART RX 80 | [tb_apex_system](../test/tb_apex_system.v) |

[Assembler](../tools/README.md) · [Wiring and example packets](../version%203.0/PROTOCOLS.md) · [ISA](../version%203.0/ISA.md)
