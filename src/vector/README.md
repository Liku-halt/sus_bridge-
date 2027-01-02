# vector

Per-context local timing machines (`apex_wave.v`). Five instances (`engines[0..4].timing`) run inside `apex_core` — four for lanes `0..3` and one for scalar context `4`.

## `apex_wave` Contract ([apex_wave.v](apex_wave.v))

- **Clock / Reset:** Single `clk`; synchronous active-high `reset` (`!rst_n || !ena || restart || abort`).
- **Owned Registers:** `state[2:0]` (`IDLE`, `DELAY`, `WAIT_PIN`, `UART`, `SPI`, `PULSE`, `RX_START`, `RX_BITS`), `ticks[15:0]`, `shift[15:0]`, `remaining[4:0]`, `role[1:0]`, `level`, `cpha`, `cpol`, `tx_only`, `manchester`, `drive[1:0]`, `oe[1:0]`, `error`, `received`, `result[7:0]`.
- **Supported Operations:**
  - **Direct Pin Control (single-cycle):** `PIN` `LOW`/`HIGH`/`FLOAT`/`DRAIN` on `DATA`/`SIDE`, and `SYS` `ODBIT` (`acc[7]==0` -> `drive=0, oe=1`; `acc[7]==1` -> `oe=0`), updating `drive[1:0]` and `oe[1:0]` dynamically.
  - **Timed Delays & Waits:** `DELAY` (`1..4095` system clocks), `WAIT0`/`WAIT1` on `DATA`/`SIDE`/`SENSE`/`GO` with optional 16-bit `timeout` (`0` waits indefinitely; expiry sets `error=1`).
  - **Serial & Pulse Waveforms:** `UART` (8N1 TX), `RX` (8N1 UART RX with start/stop framing check and `received`/`result` writeback), `SPI0..3` (CPOL/CPHA modes 0..3 full-duplex MSB-first with `received`/`result`), `PWM8`/`PWM16`/`PAIR` (variable-duty pulse trains using `high0`/`high1`/`period`), `MANCHESTER` (half-bit phase transitions), and `SYNC` (synchronized lane rendezvous routed via `apex_shared_regs` barrier + `tx_only` mode).
- **No Generated Clocks:** All edges advance synchronously on `clk`.

## Unit Verification
- `test/unit/tb_apex_wave.v` — tests direct `PIN`/`ODBIT` dynamic `oe`, `DELAY` cycle count, `WAIT0` timeout & immediate match, `UART` TX `8N1`, `SPI0` full-duplex, `UART` RX valid/framing error, `PWM8`, and `MANCHESTER`.
