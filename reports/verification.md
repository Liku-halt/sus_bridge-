# APEX V3.0 Verification Record

**Branch:** `docs/version-3-architecture` (`971265f` + V3.0 modular RTL, ISA, macro toolchain, and documentation updates)  
**Environment:** Windows · Python `3.12.4` · Icarus Verilog `0.9.7` (`v0_9_7`) and VVP `0.9.7` (`v0_9_7`) at `C:\iverilog\bin`  
**Synthesis Status:** **Yosys and Vivado were NOT run in this milestone.** Physical design targets (`66 MHz` clock frequency and `0.80 mm²` CMOS5L ASIC area budget) remain **unverified targets**.

> **Windows Launcher Note:** [`tools/regress.py`](../tools/regress.py) preserves the Windows subprocess workaround restricting child `PATH` to the Icarus binary directory plus `%SystemRoot%\System32` and setting `TEMP` / `TMP` to `build/`.

---

## 1. Canonical Verification Command & Executed Pipeline

```powershell
$env:IVERILOG_BIN = 'C:\iverilog\bin'
python --version
python tools/regress.py
```

`tools/regress.py` executed the following checks in sequence (saving compile logs `build/*.compile.log` and simulation logs `build/*.log`, with all 19 `.compile.log` files reporting **0 bytes — zero `-Wall` warnings or errors**):

```text
iverilog -V
vvp -V
python tools/gen_isa.py --check
python tools/test_asm.py
python tools/apex_asm.py programs\examples\<name>.asm -o build\examples\<name>.hex --hex --list build\examples\<name>.lst
python tools/apex_asm.py programs\examples\<name>.asm -o build\examples\<name>.bin
iverilog -g2005 -Wall -Isrc/include -s <unit_tb> -o build/<unit_tb>.vvp <module(s)> test/unit/<unit_tb>.v
vvp build/<unit_tb>.vvp
iverilog -g2005 -Wall -s tb_apex_loader -o build/tb_apex_loader.vvp -f test/loader.f
vvp build/tb_apex_loader.vvp +coverage
iverilog -g2005 -Wall -s tb_apex_system -o build/tb_apex_system.vvp -f test/rtl.f test/tb_apex_system.v
vvp build/tb_apex_system.vvp +coverage
iverilog -g2005 -Wall -s tb_parallel -o build/tb_parallel.vvp -f test/rtl.f test/tb_parallel.v
vvp build/tb_parallel.vvp +coverage
iverilog -g2005 -Wall -s tb_protocols -o build/tb_protocols.vvp -f test/rtl.f test/tb_protocols.v
vvp build/tb_protocols.vvp +coverage
iverilog -g2005 -Wall -s tb_directed_v3 -o build/tb_directed_v3.vvp -f test/rtl.f test/tb_directed_v3.v
vvp build/tb_directed_v3.vvp
iverilog -g2005 -Wall -s tb_examples -o build/tb_examples.vvp -f test/rtl.f test/tb_examples.v
vvp build/tb_examples.vvp
```

---

## 2. Actual Observed Results

### 2.1 ISA Consistency, Assembler & Example Builds
| Check | Command / Target | Observed Result |
|---|---|---|
| Centralized ISA consistency | `python tools/gen_isa.py --check` | `OK: 6 generated ISA files match apex_isa.json` (`src/include/*.vh` + `tools/apex_isa_defs.py`) |
| Baseline assembler check | `regress.py::check_assembler()` | `PASS: assembler 16 known words, 15 rejections` |
| Macro assembler suite | `python tools/test_asm.py` | `Ran 25 tests in 0.499s` — `PASS: assembler unit/regression suite (25 tests)` |
| Example 01 build | `01_uart_packet_tx.asm` | `PASS: assembled programs\examples\01_uart_packet_tx.asm (8 words)` (`120` remaining) |
| Example 02 build | `02_spi_full_duplex.asm` | `PASS: assembled programs\examples\02_spi_full_duplex.asm (11 words)` (`117` remaining) |
| Example 03 build | `03_i2c_sensor_read.asm` | `PASS: assembled programs\examples\03_i2c_sensor_read.asm (86 words)` (`42` remaining) |
| Example 04 build | `04_dshot_tx.asm` | `PASS: assembled programs\examples\04_dshot_tx.asm (6 words)` (`122` remaining) |
| Example 05 build | `05_manchester_tx.asm` | `PASS: assembled programs\examples\05_manchester_tx.asm (5 words)` (`123` remaining) |
| Example 06 build | `06_parallel_four_lanes_scalar.asm` | `PASS: assembled programs\examples\06_parallel_four_lanes_scalar.asm (128 words)` (`0` remaining) |
| Example 07 build | `07_peripheral_forwarding.asm` | `PASS: assembled programs\examples\07_peripheral_forwarding.asm (24 words)` (`104` remaining) |

### 2.2 Thirteen RTL Unit Testbenches (`test/unit/tb_*.v`)
All 13 unit benches compiled cleanly under `iverilog -g2005 -Wall -Isrc/include` (0 warnings) and passed:

| Unit Testbench | Module(s) Verified | Observed Result |
|---|---|---|
| `tb_apex_spi_frame` | `src/loader/apex_spi_frame.v` | `PASS: tb_apex_spi_frame (5 checks)` |
| `tb_apex_program_store` | `src/loader/apex_program_store.v` | `PASS: tb_apex_program_store (12 checks)` |
| `tb_apex_wave` | `src/vector/apex_wave.v` | `PASS: tb_apex_wave (6 checks)` |
| `tb_apex_alu` | `src/scalar/apex_alu.v` | `PASS: tb_apex_alu (16 checks)` |
| `tb_apex_decoder` | `src/scalar/apex_decoder.v` | `PASS: tb_apex_decoder (33 checks)` |
| `tb_apex_fetch_arbiter` | `src/scalar/apex_fetch_arbiter.v` | `PASS: tb_apex_fetch_arbiter (6 checks)` |
| `tb_apex_addr_decode` | `src/bus/apex_addr_decode.v` | `PASS: tb_apex_addr_decode (10 checks)` |
| `tb_apex_host_bus` | `src/bus/apex_host_bus.v` | `PASS: tb_apex_host_bus (6 checks)` |
| `tb_apex_packet_store` | `src/memory/apex_packet_store.v` | `PASS: tb_apex_packet_store (6 checks)` |
| `tb_apex_shared_regs` | `src/memory/apex_shared_regs.v` | `PASS: tb_apex_shared_regs (5 checks)` |
| `tb_apex_event_ctrl` | `src/event_controller/apex_event_ctrl.v` | `PASS: tb_apex_event_ctrl (5 checks)` |
| `tb_apex_monitor` | `src/event_controller/apex_monitor.v` | `PASS: tb_apex_monitor (3 checks)` |
| `tb_apex_gpio` | `src/gpio/apex_gpio_{alloc,port_driver,router}.v` | `PASS: tb_apex_gpio (3 checks across alloc, driver, router)` |

### 2.3 Baseline Integrated Benches (`+coverage`)
| Bench | Observed Result |
|---|---|
| `tb_apex_loader` | `PASS: 41 reply checks, 204689 protected fetch cycles, 2 bank switches` |
| `tb_apex_system` | `PASS: system 112 SPI transactions including RX, faults, WAIT, restart and abort` |
| `tb_parallel` | `PASS: parallel 41 SPI transactions, independent payloads, stretch and NACK` (`overlap: 2221 all running, 2067 all local engines busy`) |
| `tb_protocols` | `PASS: protocols 88 SPI transactions including handshake, ALU and traps` |
| ISA coverage | `PASS: observed all 58 distinct instruction forms at issue` |

### 2.4 Directed V3.0 & Seven Example System Benches
| Bench | Observed Result |
|---|---|
| `tb_directed_v3` | `PASS: tb_directed_v3 completed (4 sections, 321 host SPI checks)` — Section 1 (instruction correctness), Section 2 (packet boundaries), Section 3 (timing & WAIT timeouts), Section 4 (pin ownership, dynamic `uio_oe` switching, `G8..G14` `idle_value` retention, `G15..G19` readback, `ABORT` OE clear, illegal direction rejections) |
| `tb_examples` | `PASS: tb_examples all 7 examples verified (105 SPI transactions)` |

Observed `tb_examples` per-example output:
```text
PASS: 01_uart_packet_tx (8 words, UART 55 A3 7E on G8, evt 10)
PASS: 02_spi_full_duplex (11 words, TX 9643e50a RX cbd15a73, CS G2)
PASS: 03_i2c_sensor_read (86 words, 0x48 reg 0x0F -> CA FE + stretch + NACK 0x21)
PASS: 04_dshot_tx (6 words, DShot150 440/165/330 & DShot600 110/41/83)
PASS: 05_manchester_tx (5 words, G12 Manchester 16 bytes)
PASS: 06_parallel_four_lanes_scalar (128 words, overlap=2231/2067, SCRATCH0=78563412)
PASS: 07_peripheral_forwarding (24 words, RX 52/A0 -> +1 -> TX 53/A1 on G8 + RX timeout 0x31)
PASS: tb_examples all 7 examples verified (105 SPI transactions)
PASS: full APEX V3.0 regression suite complete
```

---

## 3. Separation of Implemented, Simulated, Proposed, and Unverified Targets

| Category | Scope & Evidence |
|---|---|
| **Implemented & Verified in RTL/Tooling** | Single-source `apex_isa.json` + `tools/gen_isa.py` generating `src/include/*.vh` and `tools/apex_isa_defs.py`; modular RTL (`src/{bus,event_controller,gpio,loader,memory,scalar,top,vector}`) with single-writer ownership and dynamic `G0..G7` GPIO port drivers; extended `tools/apex_asm.py` (`.macro`/`.endm`, `.include`, `.equ`, `.port`, `@@local`, AST expressions, `--list`, 128-word & single-level `CALL`/`RET` checks); 11 `programs/lib/*.inc` libraries; 7 `programs/examples/*.asm` programs. |
| **Simulated Behavior (Icarus `0.9.7`)** | All simulations use an ideal `10 ns` (`100 MHz` idealized) behavioral testbench clock with behavioral pull-up/stretch/peripheral models in `tb_*`. Zero `-Wall` warnings and zero failures across 13 unit benches, 4 baseline benches (58/58 ISA coverage), `tb_directed_v3`, and `tb_examples`. Issue coverage includes intentionally trapped operations and does not replace gate-level timing or physical silicon checks. |
| **Proposed / Future Work** | FPGA implementation & timing validation in Vivado; ASIC synthesis/P&R in OpenLane / LibreLane for IHP 130 nm CMOS5L; optional AMBA AXI4-Lite SoC adapter; bidirectional DShot telemetry & real-device electrical qualification; randomized stress testing. |
| **Unverified Physical Targets** | **`66 MHz` clock frequency** and **`0.80 mm²` CMOS5L ASIC area** remain **unverified design targets**. **Yosys and Vivado were NOT run in this milestone.** An older exploratory `yowasp-yosys` run on pre-modular RTL predates ISA revision 2 and provides no area or timing closure evidence for the current modular RTL. |
