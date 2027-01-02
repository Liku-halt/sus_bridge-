# APEX V3.0 Verification Testbenches

Run the complete verification suite (ISA check, assembler tests, 7 example builds, 13 RTL unit testbenches, 4 baseline integrated benches with 58-instruction coverage, `tb_directed_v3`, and `tb_examples`) under Icarus Verilog `0.9.7` (`C:\iverilog\bin`) using:

```powershell
$env:IVERILOG_BIN = 'C:\iverilog\bin'
python tools/regress.py
```

The runner ([tools/regress.py](../tools/regress.py)) isolates Windows `PATH` and `TEMP`/`TMP` only for child processes, writes logs to `build/`, and aborts on any non-zero exit, compile error, `FAIL`, or missing `PASS:`.

## 1. Unit Testbenches (`test/unit/tb_*.v`)

All 13 unit benches compile with `iverilog -g2005 -Wall -Isrc/include`:

| Bench | Target Module(s) | Key Verification Scope |
|---|---|---|
| [tb_apex_spi_frame](unit/tb_apex_spi_frame.v) | `src/loader/apex_spi_frame.v` | Valid SPI command capture, CRC/short/overlong `bad_frame`, `FETCH` reply shift + `consume`, `ready==0` gating |
| [tb_apex_program_store](unit/tb_apex_program_store.v) | `src/loader/apex_program_store.v` | Active-bank write rejection, contiguous staging, `READ` back, `ACTIVATE` checks, isolated fetch during live upload |
| [tb_apex_wave](unit/tb_apex_wave.v) | `src/vector/apex_wave.v` | Direct `PIN`/`ODBIT` dynamic `oe`, `DELAY`, `WAIT0` timeout/match, `UART` TX/RX, `SPI0`, `PWM8`, `MANCHESTER` |
| [tb_apex_alu](unit/tb_apex_alu.v) | `src/scalar/apex_alu.v` | All 8 ALU ops (`ADD`..`EQ`), 32-bit wrap, `0..31` shifts, `bad` on shifts `>= 32` and `sub > 7` |
| [tb_apex_decoder](unit/tb_apex_decoder.v) | `src/scalar/apex_decoder.v` | All ISA opcodes, scalar-only traps, read-only slot `PUT` traps, pin direction traps, `WAVE` timing bounds, `MONITOR`/`FORWARD` |
| [tb_apex_fetch_arbiter](unit/tb_apex_fetch_arbiter.v) | `src/scalar/apex_fetch_arbiter.v` | Reset/quiescent, round-robin context selection, host `request` stall/refetch, `timed`/`barrier` skipping, `restart` |
| [tb_apex_addr_decode](unit/tb_apex_addr_decode.v) | `src/bus/apex_addr_decode.v` | Striped `SUBMIT` divisibility, `0x3x00`/`0x3x0C`/`0x0F04` pin legality & `cs`/`tx` cross-checks, `0x0F0C` magic, `err_*` |
| [tb_apex_host_bus](unit/tb_apex_host_bus.v) | `src/bus/apex_host_bus.v` | `reply_valid` latch/consume, `do_*` pulse gating, admission conflicts, `SNAPSHOT`/slot/context/scratch read muxing |
| [tb_apex_packet_store](unit/tb_apex_packet_store.v) | `src/memory/apex_packet_store.v` | Submit payload trim, duplicate tag, `pair_data`/`PUT`, `FORWARD` rebind, `HALT` + `0xFD` trap status, `RELEASE` |
| [tb_apex_shared_regs](unit/tb_apex_shared_regs.v) | `src/memory/apex_shared_regs.v` | `booted`, `cfg_write`, scratch endianness, striped launch, `CALL`/`RET`, lane 8-bit `ACC` vs scalar 32-bit, `got`/`together` |
| [tb_apex_event_ctrl](unit/tb_apex_event_ctrl.v) | `src/event_controller/apex_event_ctrl.v` | `do_irq_cfg`, `HALT` event bit, `SIGNAL`/`ACK` IRQ toggling, `do_abort` fault bits, `do_evt_clr`, `restart` preservation |
| [tb_apex_monitor](unit/tb_apex_monitor.v) | `src/event_controller/apex_monitor.v` | `MONITOR` arming, live `monitor_out` muxing, exact cycle countdown, `monitor_pin_report`, `do_abort` cancellation |
| [tb_apex_gpio](unit/tb_apex_gpio.v) | `src/gpio/apex_gpio_{alloc,port_driver,router}.v` | Direct self-checks on all 3 GPIO modules: occupancy, conflicts, read/write port mapping, dynamic `gpio_oe`, `HALT` idle retention, `ABORT` clear |

## 2. Baseline Integrated Benches (`+coverage`)

| Top | Source Manifest | What It Checks |
|---|---|---|
| [tb_apex_loader](tb_apex_loader.v) | [loader.f](loader.f) | Standalone `apex_loader`: SPI framing, bad frames, readback, fetch protection during live staging, bank switching, reset/disable |
| [tb_apex_system](tb_apex_system.v) | [rtl.f](rtl.f) | Integrated `tt_um_apex` with `programs/bridge.asm`: slot policies, scratch, events, UART RX/TX, SPI, live upload, `MONITOR`, `FORWARD`, `ABORT`, restart |
| [tb_parallel](tb_parallel.v) | [rtl.f](rtl.f) | 4 overlapping lanes + scalar (`programs/parallel.asm`), clock stretch, NACK, and overlap counters |
| [tb_protocols](tb_protocols.v) | [rtl.f](rtl.f) | DShot150/300/600/1200, PWM8, 4-lane `WAVE SYNC`, SPI modes 0–3, READY/ACK, ALU, traps, and `SYNC` isolation across slot reuse |

Shared test helpers: [spi_host.vh](spi_host.vh), [system_host.vh](system_host.vh), [coverage.vh](coverage.vh).

## 3. Directed V3.0 & Example System Benches

| Top | Source Manifest | What It Checks |
|---|---|---|
| [tb_directed_v3](tb_directed_v3.v) | [rtl.f](rtl.f) | Section 1: 32-bit scalar vs 8-bit lane ALU, shifts (`0..31` ok, `>=32` trap), `PACK`, `COUNT 0/1/5`, `LD/ST`; Section 2: 1B/16B boundaries, OOB `GET`/`PUT`/`PACK`/`WAVE PAIR`, broadcast `PUT` trap, stripe divisibility, duplicate live tags; Section 3: `DELAY 1 vs 20`, `PWM8`/`PWM16` cycle widths, invalid period traps, `WAIT0`/`WAIT1`/`GO` timeout recovery; Section 4: dynamic `G0..G7` `uio_oe` switching (`DRAIN`/`FLOAT`/`HIGH`/`LOW`/`ODBIT`/`CSLOW`/`CSHIGH`/`WAVE`), `G8..G14` `idle_value` retention, `G15..G19` readback, `ABORT` OE clear, config (`BAD_RANGE`) and decode (`0xFD`) illegal direction rejections |
| [tb_examples](tb_examples.v) | [rtl.f](rtl.f) | Loads all 7 assembled `build/examples/*.hex` images via variable-length SPI upload & `ACTIVATE` (`words_count` 5..128) on `tt_um_apex` and verifies protocol waveforms, I²C stretch/NACK, DShot150/600, Manchester, 5-context parallel overlap, and UART RX->`+1`->`FORWARD`->TX |

To generate a VCD waveform from `tb_parallel`:

```powershell
& 'C:\iverilog\bin\vvp.exe' build/tb_parallel.vvp +vcd
```

Open `build/parallel.vcd` or inspect [reports/parallel.svg](../reports/parallel.svg). See [reports/verification.md](../reports/verification.md) for exact observed outputs.
