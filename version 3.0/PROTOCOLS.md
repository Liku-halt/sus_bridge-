# V3.0 protocol wiring and parallel run

The example uses **one SPI host, two UART transmitters, one full-duplex device SPI controller, one I²C controller and a scalar Manchester transmitter**. Four SPI packets arm five independent contexts. Each program runs from the same active image. Pin numbers below refer to the logical Tiny Tapeout interface in [tt_um_apex](../src/top/tt_um_apex.v). Physical connector numbers depend on the carrier.

[RTL schematic](SCHEMATIC.svg) · [Waveforms from Icarus](../reports/parallel.svg) · [ISA and configuration bytes](ISA.md) · [SPI framing](SPI.md) · [Recorded checks](../reports/verification.md)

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

The benches measure cycles with a 10 ns simulated clock. Rates above are arithmetic for the 66 MHz target. Validate board loading, clock constraints, rise times, setup/hold margins, byte gaps and device-specific framing on hardware. DShot telemetry, bidirectional DShot, ESC startup and physical interoperability are outside these checks.
