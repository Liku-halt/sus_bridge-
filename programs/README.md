# APEX V3.0 Programs, Macro Libraries & Examples

Every program compiles to at most `128 × 16-bit` instruction words (`APEX_IMEM_WORDS = 128`) using [`tools/apex_asm.py`](../tools/apex_asm.py). See [PROGRAMMING_MANUAL.md](../version%203.0/PROGRAMMING_MANUAL.md) for macro syntax, parameter contracts, expanded listings, and machine code, and [ISA.md](../version%203.0/ISA.md) for binary encodings.

## Baseline Fixtures (Untouched Reference Images)

| Image | Selected Entries (decimal word PC) | Self-Checking Bench |
|---|---|---|
| [bridge.asm](bridge.asm) | Invert `0`, scalar arithmetic `8`, UART `16`, exchange `24`, feedback `32`, monitor `40`, pulse `48`, forward `56`, open drain `64`, UART RX `80` | [tb_apex_system](../test/tb_apex_system.v) |
| [parallel.asm](parallel.asm) | UART `0`, SPI `8`, wide scalar `20`, I²C `36` | [tb_parallel](../test/tb_parallel.v) |
| [protocols.asm](protocols.asm) | DShot `0`, shared strobe `4`, SPI modes `8/16/24/32`, handshake `40`, PWM8 `88` | [tb_protocols](../test/tb_protocols.v) |

## Reusable Protocol Macro Libraries (`programs/lib/*.inc`)

Every macro documents its **Parameters**, **Required Pin Profile**, **Register/Slot Effects**, **Timing Limitations**, and **Error Handling**.

| Library File | Exported Macros | Purpose |
|---|---|---|
| [apex_core_macros.inc](lib/apex_core_macros.inc) | `CLEAR_ACC`, `LOAD_U16_BE`, `LOAD_U16_IMM`, `PACK_U32_SCRATCH`, `FOREACH_PACKET_BYTE`, `CALL_SAFE` | Accumulator clear, 16/32-bit packing, packet byte iteration, static single-level `CALL` |
| [apex_gpio_macros.inc](lib/apex_gpio_macros.inc) | `PIN_SET_HIGH`, `PIN_SET_LOW`, `PIN_OD_DRAIN`, `PIN_OD_FLOAT`, `PIN_SAMPLE`, `PIN_SAMPLE_WAIT0`, `PIN_SAMPLE_WAIT1`, `PIN_CS_LOW`, `PIN_CS_HIGH` | Push-pull, open-drain dynamic OE, synchronized sampling/waits, open-drain CS |
| [apex_uart.inc](lib/apex_uart.inc) | `UART_TX_INIT`, `UART_TX_BYTE`, `UART_TX_PACKET`, `UART_RX_BYTE`, `UART_RX_PACKET` | 8N1 UART TX and RX with timeout/framing check |
| [apex_spi.inc](lib/apex_spi.inc) | `SPI_IDLE_CPOL0`, `SPI_IDLE_CPOL1`, `SPI_XFER_BYTE_MODE`, `SPI_XFER_PACKET` | Full-duplex SPI modes `0..3` with open-drain CS and in-place RX writeback |
| [apex_i2c.inc](lib/apex_i2c.inc) | `I2C_WAIT_BUS_FREE`, `I2C_START`, `I2C_REP_START`, `I2C_STOP`, `I2C_SUBROUTINES`, `I2C_READ_REG` | Single-controller open-drain I²C with clock-stretch wait, repeated START, NACK/timeout handling, and `CALL`/`RET` subroutines |
| [apex_dshot.inc](lib/apex_dshot.inc) | `DSHOT_TX_FRAME`, `DSHOT_TX_PACKET`, `DSHOT_TX_SCALAR_FRAME` | 16-bit variable-duty DShot frame transmission (`WAVE PAIR` / `WAVE PWM16`) |
| [apex_manchester.inc](lib/apex_manchester.inc) | `MANCH_TX_BYTE`, `MANCH_TX_PACKET` | MSB-first phase-encoded Manchester transmission |
| [apex_pwm.inc](lib/apex_pwm.inc) | `PWM8_TX_BYTE`, `PWM8_TX_PACKET`, `PWM16_TX_WORD`, `PWM16_TX_IMM` | 8-bit and scalar 16-bit variable-duty pulse trains |
| [apex_sync.inc](lib/apex_sync.inc) | `SYNC_TX_BYTE`, `SYNC_TX_PACKET` | Synchronized multilane mode-0 rendezvous (`WAVE SYNC`) |
| [apex_handshake.inc](lib/apex_handshake.inc) | `HS_REQ_ACK`, `HS_WAIT_GO`, `HS_WAIT_GO_LOW` | 4-phase READY/ACK handshake and shared `GO` trigger waits |
| [apex_packet_events.inc](lib/apex_packet_events.inc) | `PKT_FORWARD`, `EVT_WAIT_TRIGGER`, `EVT_SIGNAL_DONE`, `EVT_CLEAR`, `MON_LEASE` | Scalar-to-lane `FORWARD`, event signaling/clearing, and temporary `MONITOR` pin leases |

## Macro-Based Example Programs (`programs/examples/*.asm`)

Assembled into `build/examples/<name>.{hex,bin,lst}` by `tools/regress.py` and verified functionally in [tb_examples](../test/tb_examples.v):

| Example | Words | Remaining | Summary & Pins |
|---|---:|---:|---|
| [01_uart_packet_tx.asm](examples/01_uart_packet_tx.asm) | 8 | 120 | UART 8N1 packet TX on `G8` (`UART_TX_INIT`, `UART_TX_PACKET`, `EVT_SIGNAL_DONE 10`) |
| [02_spi_full_duplex.asm](examples/02_spi_full_duplex.asm) | 11 | 117 | SPI Mode 0 full-duplex transfer on `G10`/`G11`/`G16` with open-drain CS `G2` |
| [03_i2c_sensor_read.asm](examples/03_i2c_sensor_read.asm) | 86 | 42 | I²C sensor read (`0x48` reg `0x0F`) on `G0`/`G1` with repeated START, stretch, NACK `0x21`, timeout `0x22` |
| [04_dshot_tx.asm](examples/04_dshot_tx.asm) | 6 | 122 | DShot 16-bit pulse frames on `G8` (tested at DShot150 and DShot600) |
| [05_manchester_tx.asm](examples/05_manchester_tx.asm) | 5 | 123 | 16-byte MSB-first Manchester TX on `G12` |
| [06_parallel_four_lanes_scalar.asm](examples/06_parallel_four_lanes_scalar.asm) | 128 | 0 | 4 parallel lanes (L0 `G8`, L1 `G9` UART; L2 `G10`/`G11`/`G16`/`G2` SPI; L3 `G0`/`G1` I²C) + scalar Manchester `G12` + `SCRATCH0` pack, armed on `G19` |
| [07_peripheral_forwarding.asm](examples/07_peripheral_forwarding.asm) | 24 | 104 | Scalar UART RX on `G15` -> `+1` byte transform -> `FORWARD 1` -> Lane 0 UART TX on `G8` + event `10` (RX error `0x31`) |
