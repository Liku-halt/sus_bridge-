# APEX V3.0 Modular RTL

All synthesizable RTL sources live under `src/` using Verilog-2005 (`-g2005 -Wall`) with centralized constants generated from `apex_isa.json` into `src/include/*.vh`. Use `test/rtl.f` (`+incdir+src/include` + 17 RTL files) with top module `tt_um_apex` ([top/tt_um_apex.v](top/tt_um_apex.v)).

> **Verification Scope:** All blocks and integrated top-level configurations are verified in simulation under Icarus Verilog `0.9.7` (`-g2005 -Wall`). Physical synthesis targets (`66 MHz` clock and `0.80 mm²` CMOS5L area budget) remain unverified until FPGA/ASIC synthesis and timing closure are performed separately.

## Directory & Module Hierarchy

| Subdirectory / File | Module(s) | Responsibility | Unit Testbench |
|---|---|---|---|
| [include/](include/) | `apex_*.vh` | Generated Verilog-2005 ISA, config, register, memory-map, and host-command headers | Checked via `tools/gen_isa.py --check` |
| [top/](top/README.md) | `tt_um_apex` | Tiny Tapeout pad wrapper, 2-FF input sync (`sync_a`/`sync_b`), SPI/store/core routing | Integrated benches (`tb_apex_system`, `tb_parallel`, `tb_protocols`, `tb_directed_v3`, `tb_examples`) |
| [loader/](loader/README.md) | `apex_spi_frame`, `apex_program_store`, `apex_loader` | Mode-0 SPI framing + CRC-16/CCITT-FALSE, dual-bank 2×256B IMEM staging/activation | [tb_apex_spi_frame](../test/unit/tb_apex_spi_frame.v), [tb_apex_program_store](../test/unit/tb_apex_program_store.v), [tb_apex_loader](../test/tb_apex_loader.v) |
| [bus/](bus/README.md) | `apex_addr_decode`, `apex_host_bus` | Combinational SPI command/address/legality decoder; reply latch, response mux, admitted write pulses | [tb_apex_addr_decode](../test/unit/tb_apex_addr_decode.v), [tb_apex_host_bus](../test/unit/tb_apex_host_bus.v) |
| [scalar/](scalar/README.md) | `apex_fetch_arbiter`, `apex_alu`, `apex_decoder`, `apex_core` | 5-context round-robin fetch/issue arbiter, 32-bit ALU, ISA decoder + trap logic, structural core integration | [tb_apex_fetch_arbiter](../test/unit/tb_apex_fetch_arbiter.v), [tb_apex_alu](../test/unit/tb_apex_alu.v), [tb_apex_decoder](../test/unit/tb_apex_decoder.v) |
| [memory/](memory/README.md) | `apex_packet_store`, `apex_shared_regs` | 4×128-bit atomic packet slots + tags/masks; profiles, scratch, PCs, ACCs, links, cursors, barrier/CS state | [tb_apex_packet_store](../test/unit/tb_apex_packet_store.v), [tb_apex_shared_regs](../test/unit/tb_apex_shared_regs.v) |
| [event_controller/](event_controller/README.md) | `apex_event_ctrl`, `apex_monitor` | 16-bit sticky events + masked combinational IRQ; countdown pin-lease monitor | [tb_apex_event_ctrl](../test/unit/tb_apex_event_ctrl.v), [tb_apex_monitor](../test/unit/tb_apex_monitor.v) |
| [gpio/](gpio/README.md) | `apex_gpio_alloc`, `apex_gpio_port_driver`, `apex_gpio_router` | Pin occupancy & conflict detection, modular read/write port drivers, registered `gpio`/`gpio_oe`/`idle_value` | [tb_apex_gpio](../test/unit/tb_apex_gpio.v) |
| [vector/](vector/README.md) | `apex_wave` (×5) | Per-context local timing FSM (DELAY, WAIT, UART TX/RX, SPI 0–3, PWM8/16, MANCHESTER, PAIR) | [tb_apex_wave](../test/unit/tb_apex_wave.v) |

## Design & Synthesis Invariants

1. **Single Clock & Synchronous Reset:** One supplied `clk`; synchronous active-low reset (`!rst_n || !ena`); zero generated clocks, zero latches, zero combinational loops.
2. **Zero Added Pipeline Latency:** Exact 1-cycle synchronous IMEM fetch + 1-cycle execution (`issue = pending && !request && !restart && !reset`).
3. **Strict Single-Writer Register Ownership:** Every sequential `reg` is owned and written in exactly one module.
4. **Packed Verilog-2005 Interfaces:** Multi-context and multi-slot arrays cross module boundaries as packed flattened vectors (`[COUNT*WIDTH-1:0]`).
5. **Standalone Loader:** `apex_loader` is a standalone wrapper instantiating `apex_spi_frame` and `apex_program_store` for `test/loader.f`; `tt_um_apex` instantiates those two modules directly alongside `apex_core`.

See [ARCHITECTURE_MODULAR.md](../version%203.0/ARCHITECTURE_MODULAR.md), [SCHEMATIC.svg](../version%203.0/SCHEMATIC.svg), and [verification.md](../reports/verification.md).
