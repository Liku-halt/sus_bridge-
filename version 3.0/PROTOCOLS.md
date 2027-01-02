# V3.0 protocol wiring and parallel run

The example uses **one SPI host, two UART transmitters, one full-duplex device SPI controller, one I²C controller and a scalar Manchester transmitter**. Four SPI packets arm five independent contexts. Each program runs from the same active image. Pin numbers below refer to the logical Tiny Tapeout interface in [tt_um_apex](../src/top/tt_um_apex.v). Physical connector numbers depend on the carrier.

[RTL schematic](SCHEMATIC.svg) · [Modular RTL](ARCHITECTURE_MODULAR.md) · [Programming Manual](PROGRAMMING_MANUAL.md) · [Waveforms from Icarus](../reports/parallel.svg) · [ISA and configuration bytes](ISA.md) · [SPI framing](SPI.md) · [Recorded checks](../reports/verification.md)

## All 24 pads

| Role | Logical number | Top-level signal | Direction at APEX |
|---|---|---|---|
| Host clock | Fixed | `ui_in[0]` | SCK input |
| Host request | Fixed | `ui_in[1]` | MOSI input |
| Host selection | Fixed | `ui_in[2]` | CS_N input, active low |
| Host response | Fixed | `uo_out[0]` | MISO output, drives low when deselected |
| Shared devices | G0–G7 | `uio_in[i]`, `uio_out[i]`, `uio_oe[i]` where i = G | Bidirectional, OE high drives |
| Shared devices | G8–G14 | `uo_out[G-7]` | Output only |
| Shared devices | G15–G19 | `ui_in[G-12]` | Input only |

System `clk`, `rst_n` and `ena` are separate. Use a point-to-point host connection. No UART programming pins. Driving a zero on a bidirectional pad with OE asserted pulls the line low. Releasing OE allows an external pull-up to raise it. Fit pull-ups on SDA, SCL and the example device CS_N. Do not drive those wires high from another push-pull output. Device inputs pass through two sampling registers.

A lane is an 8-bit execution context. Each serial pin carries one logic level at a time. The scalar has a 32-bit accumulator. Both can reserve pins from the same pool. Writes to an active profile return BUSY. Overlapping output reservations reject the whole launch. The design permits a shared input, including a common trigger. Reset or disable clears all output enables, drives dedicated outputs low and invalidates code. After normal completion a dedicated output keeps its last driven idle value. Initialize the appropriate idle level before enabling a real receiver.

## Reproduce the five-context experiment

From the repository root run `python tools/regress.py`. The [parallel bench](../test/tb_parallel.v) loads [parallel.asm](../programs/parallel.asm) over the host SPI pins. It checks the device signals, result bytes, completion masks and the overlapping execution intervals. For a trace after compilation, run `C:\iverilog\bin\vvp.exe build/tb_parallel.vvp +vcd` and open `build/parallel.vcd` in a waveform viewer. The second run also checks a NACK after the successful parallel exchange.

### 1. Program and configure

Write the 256-byte image to staging in sixteen consecutive 16-byte chunks starting at 0x1100. Each instruction is little-endian. ACTIVATE at 0x1000 with payload `80 00` selects 128 words and default entry 0. Check the returned status via FETCH after each command. A new image can be staged during another run. Activation waits for the host to retry after all jobs, the pending fetch and the monitor lease are idle.

Write 12 bytes at each profile address, then two bytes at the address plus 0x0C for CS and GO. The table uses **decimal** word addresses, pad indices and system clocks. A dash means decimal 31, encoded as 0x1F. The CS and GO columns are extension fields.

| Context | Profile | Entry | DATA | SIDE | SENSE | CS | GO | Period | Function and target at 66 MHz |
|---|---|---:|---|---|---|---|---|---:|---|
| L0 | 0x3000 | 0 | G8 | — | — | — | G19 | 573 | UART TX 8N1, about 115,183 baud |
| L1 | 0x3100 | 0 | G9 | — | — | — | G19 | 6875 | UART TX 8N1, 9,600 baud |
| L2 | 0x3200 | 8 | G10 | G11 | G16 | G2 | G19 | 66 | SPI mode 0, 1 MHz within a byte |
| L3 | 0x3300 | 36 | G0 | G1 | — | — | G19 | 660 | I²C SDA and SCL. Software delays set the rate |
| Scalar | 0x3400 | 20 | G12 | — | — | — | G19 | 132 | Manchester TX, 500 kbit/s within a byte |

The primary bytes are DATA, SIDE, SENSE, entry, then four little-endian 16-bit fields for period, zero high time, one high time and timeout. The fixture uses 6, 12 and 0 for the last three fields. For example L2 uses `0A 0B 10 08 42 00 06 00 0C 00 00 00` at 0x3200 and `02 13` at 0x320C. The host SPI and L2 SPI are separate links.

### 2. Send four packets over the same host pins

Hold G19 low. Each row is one SUBMIT in wire order, followed by a separate FETCH. All bytes below are hex. Add CRC-16 to each frame as defined in [SPI.md](SPI.md). The returned slot numbers assume an empty device. In software always use the returned ID.

| Slot | Header (op tag addrHi addrLo len mask profile flags) | Payload | Destination and result |
|---:|---|---|---|
| 0 | `03 31 2E 00 04 03 00 01` | `41 42 43 44` | Striped. L0 sends 41 43 on G8 and L1 sends 42 44 on G9 |
| 1 | `03 32 22 00 04 04 00 00` | `96 43 E5 0A` | L2 sends these bytes on G10 and replaces them with CB D1 5A 73 sampled on G16 |
| 2 | `03 33 23 00 02 08 00 00` | `00 00` | L3 replaces both placeholders with CA FE from the sensor |
| 3 | `03 34 2F 00 10 00 00 00` | `12 34 56 78 90 AB CD EF 01 02 03 04 FE DC BA 98` | Scalar reads a whole 128-bit packet independently and sends all 16 bytes on G12 |

Each slot commits after exactly the declared payload length and a valid frame. The short sensor job never waits to fill 16 bytes. The long job fills one slot. Larger messages require tagged fragments with software reassembly. There is no guarantee of a gap-free waveform between instructions or fragments.

### 3. Release the common trigger and observe the result

1. SNAPSHOT (06 at 0x0F00, requested length 16) reports `running=1F`, `timed=1F`, `used=0F`. The five local machines are waiting. Raise G19, which is `ui_in[7]`. GO is an example trigger on a traffic pin. Ordinary programs can omit it.
2. The shared fetch/decode unit resumes eligible contexts in turn. Timers keep generating edges while another PC is selected. GO releases waits. Use WAVE SYNC when exact shared clock edges are needed.
3. L2 asserts G2 low for all four bytes, clocks G11 and samples its return data. The sensor on L3 sees START, 90, ACK, 0F, ACK, repeated START, 91, ACK, CA, ACK, FE, NACK, STOP. The 7-bit address is 0x48. The target holds SCL low for 600 clocks during the first ACK. The assembly waits for sampled high. Each half normally includes 330 delay clocks plus dispatch and feedback time, so the rate is below 100 kHz. This is a single-controller register-read demonstration.
4. The scalar uses GET, NEXT and three PACK operations to form 0x12345678. ST 0 writes scratch 0, read back as `78 56 34 12` at 0x0F10. REWIND starts the complete packet again. Each Manchester bit sends the bit value followed by its inverse after half a period, MSB first.
5. Poll READ at 0x5000, 0x5100, 0x5200 and 0x5300 with the matching tag and length 16. Expected success done masks are 03, 04, 08 and 10, with fault masks zero. A BUSY response carries progress. Consume the result before RELEASE with its tag and length zero. The bench frees slot 2 and repeats the sensor request with tag 35 and a target NACK. It checks STOP, status 07, fault mask 08 and detail 21.

The example uses timeout zero to wait indefinitely for GO and device feedback. Use a host watchdog or select a finite timeout with enough budget for the serial arming sequence. The I²C routine maps bus wait expiry to 0x22. For a finite GO deadline also add JERR after WAIT1 GO. There is no multi-controller arbitration or stuck-bus recovery routine in this example.

## Other tested programs and pin assignments

These are alternative configurations. Reprogram only idle contexts. G8, for example, is reused for several demonstrations.

| Image and entry (decimal) | Pins | Operation checked |
|---|---|---|
| [protocols.asm](../programs/protocols.asm) 0 | G8 TX | WAVE PAIR sends DShot frame 0x0606 from two bytes. Host supplies checksum |
| protocols 4 | G8 through G11 data, G12 strobe from L0 | WAVE SYNC with four lanes, equal period 66, mask 0x0F and stripe flag. Samples reconstruct 96 4B A5 1E |
| protocols 8 / 16 / 24 / 32 | G8 MOSI, G9 SCK, G16 MISO, G2 CS_N | SPI modes 0 / 1 / 2 / 3, period 32, synchronized loopback of 53 |
| protocols 40 | G15 READY in, G8 ACK out | Wait high, acknowledge, wait low, deassert, timeout 1000 clocks |
| protocols 88 | G8 TX | 8-bit variable pulse width, period 16, zero high 6, one high 12 |
| [bridge.asm](../programs/bridge.asm) 16 / 80 | G8 or G9 TX, G15 RX | UART 8N1 TX and RX, separate routines. RX captures AD at a scaled 40 clocks/bit |
| bridge 32 | G15 feedback, G14 IRQ | SIGNAL 10 drives configured event mask 0x0400. Clear through 0x0F08. Timeout detail 42 |
| bridge 40 | G12 monitor | Scalar running bit on a leased output for 24 clocks |
| bridge 48 | G8 TX | Scalar 16-bit pulse train from PACK and WAVE PWM16 |
| bridge 56 then 16 | G8 UART TX | Scalar edits 52 to 53 and FORWARD 1 transfers the same slot to L0 |
| bridge 64 | G0 open drain | Pull low, release, wait, sample and PUT the observed bit |

| DShot TX nominal rate at 66 MHz | Period clocks | Zero high | One high |
|---|---:|---:|---:|
| 150 kbit/s | 440 | 165 | 330 |
| 300 kbit/s | 220 | 83 | 165 |
| 600 kbit/s | 110 | 41 | 83 |
| 1200 kbit/s | 55 | 21 | 41 |

The benches measure cycles with a 10 ns simulated clock. Rates above are arithmetic for the **unverified 66 MHz target**. Validate board loading, clock constraints, rise times, setup/hold margins, byte gaps and device-specific framing on hardware. DShot telemetry, bidirectional DShot, ESC startup and physical interoperability are outside these checks.

---

## Seven Macro-Based Example Programs (`programs/examples/*.asm`)

In addition to the baseline 128-word fixtures (`parallel.asm`, `protocols.asm`, `bridge.asm`), seven macro-library-based examples in [`programs/examples/`](../programs/examples/) demonstrate readable `.port`/`.equ`/`.macro` programming compiled via [`tools/apex_asm.py`](../tools/apex_asm.py) and verified on `tt_um_apex` in [`test/tb_examples.v`](../test/tb_examples.v) using variable-length SPI image uploads (`staged_bytes = 2 * words_count`). Full line-by-line listings live in [PROGRAMMING_MANUAL.md §5](PROGRAMMING_MANUAL.md#5-seven-example-programs--source-expanded-assembly--machine-code) and `build/examples/*.lst`.

| Example | Words | Pins & Protocol Profile | User Source Highlights | Expanded Assembly & Hex Machine Code Excerpt | Simulated Result (`tb_examples`) |
|---|---:|---|---|---|---|
| `01_uart_packet_tx.asm` | `8 / 128` | `G8` (`OUT`), `period=573` | `UART_TX_INIT DATA; DELAY 40; UART_TX_PACKET; EVT_SIGNAL_DONE 10; HALT` | `HIGH DATA` (`5100`), `DELAY 40` (`6028`), `GET` (`0003`), `WAVE UART` (`7000`), `NEXT` (`0005`), `MORE 2` (`4302`), `SIGNAL 10` (`800A`), `HALT` (`0000`) | UART `55 A3 7E` on `G8`, event bit `10` asserted |
| `02_spi_full_duplex.asm` | `11 / 128` | `G10` MOSI, `G11` SCK, `G16` MISO, `G2` CS (`BIDIR`), `period=32` | `SPI_IDLE_CPOL0; SPI_XFER_PACKET 0, 16; HALT` | `LOW SIDE` (`5010`), `CSLOW` (`000A`), `DELAY 16` (`6010`), `GET` (`0003`), `WAVE SPI0` (`7100`), `PUT` (`0004`), `NEXT` (`0005`), `MORE 3` (`4303`), `DELAY 16` (`6010`), `CSHIGH` (`000B`), `HALT` (`0000`) | TX `9643E50A`, RX `CBD15A73`, dynamic `uio_oe[2]` CS assert/release |
| `03_i2c_sensor_read.asm` | `86 / 128` | `G0` SDA (`BIDIR`), `G1` SCL (`BIDIR`), `half_ticks=330` | `I2C_READ_REG 0x48, 0x0F, 330, i2c_timeout; HALT; I2C_SUBROUTINES ...` | Main `000..034`: `I2C_WAIT_BUS_FREE` (`5610 4555 5600 4555`), `I2C_START` (`614A 5300 614A 5310`), `LDI 144; CALL 45` (`1090 462D`), ..., `CALL 35` (`4623`); Subroutines `035..085`: `i2c_stop` (`5300..0002`), `i2c_write_byte` (`B008 000C..0002`), `i2c_read_byte` (`1000 B008..0002`), `i2c_clock` (`614A..0002`), `FAIL 0x21`/`0x22` (`D021`/`D022`) | Sensor `0x48` reg `0x0F` -> `CA FE` with 600-clk SCL stretch; NACK -> `FAIL 0x21` |
| `04_dshot_tx.asm` | `6 / 128` | `G8` (`OUT`), `WAVE PAIR` | `DSHOT_TX_PACKET; HALT` | `LOW DATA` (`5000`), `WAVE PAIR` (`7600`), `NEXT` (`0005`), `NEXT` (`0005`), `MORE 1` (`4301`), `HALT` (`0000`) | Verified DShot150 (`440/165/330`, `0x0606`) & DShot600 (`110/41/83`, `0xA53C`) |
| `05_manchester_tx.asm` | `5 / 128` | `G12` (`OUT`), `period=132` | `MANCH_TX_PACKET; HALT` | `GET` (`0003`), `WAVE MANCHESTER` (`7500`), `NEXT` (`0005`), `MORE 0` (`4300`), `HALT` (`0000`) | 16-byte payload `1234...BA98` decoded on `G12` |
| `06_parallel_four_lanes_scalar.asm` | `128 / 128` | L0 `G8`, L1 `G9`, L2 `G10/11/16/2`, L3 `G0/1`, Scalar `G12`, `GO` `G19` | `UART_TX_INIT`/`PACKET`, `SPI_XFER_PACKET`, `PACK_U32_SCRATCH`, `MANCH_TX_PACKET`, `I2C_READ_REG` + `I2C_SUBROUTINES` | `000..007` UART (`5100 5630 4503 0003 7000 0005 4303 0000`), `008..020` SPI (`5010 5630..000B 0000`), `024..039` Scalar (`5630 451A 0003 0005 0009..3100 0006..0000`), `040..127` I²C + subroutines | `overlap=2231/2067` all running / all timed busy, `SCRATCH0=78563412`, all 4 slots `OK` |
| `07_peripheral_forwarding.asm` | `24 / 128` | Scalar `G15` (`IN`, `period=40`), L0 `G8` (`OUT`, `period=40`) | `UART_RX_BYTE rx_fail; ADD 1; PUT; NEXT; MORE; PKT_FORWARD 1` -> L0 `UART_TX_PACKET; EVT_SIGNAL_DONE 10` | `000..007`: `WAVE RX` (`7300`), `JERR 7` (`4507`), `ADD 1` (`2001`), `PUT` (`0004`), `NEXT` (`0005`), `MORE 0` (`4300`), `FORWARD 1` (`A001`), `FAIL 49` (`D031`); `016..023`: `5100 6028 0003 7000 0005 4312 800A 0000` | RX `52 A0` on `G15` -> `+1` -> TX `53 A1` on `G8`, event `10` set; RX timeout -> `FAIL 0x31` |
