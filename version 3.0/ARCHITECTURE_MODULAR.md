# APEX V3.0 — Modular RTL Architecture & GPIO Direction Specification

**Status:** Proposed architectural specification (doc-first per `AGENTS.md`, preceding RTL refactoring)  
**Target Standard:** Synthesizable Verilog-2005 (`iverilog -g2005 -Wall`, Tiny Tapeout / IHP CMOS5L compatible)  
**ISA Baseline:** V3.0 Revision 2 (58 instruction forms, centralized in `apex_isa.json` and `src/include/*.vh`)

> **Verification & Physical Targets Notice:** All functional guarantees in this document correspond to RTL behavior verified or to be verified under Icarus Verilog `0.9.7` (`-g2005 -Wall`). Physical design targets (`66 MHz` system clock and `0.80 mm²` ASIC area budget) remain **unverified** until FPGA/ASIC synthesis and static timing closure are performed separately.

---

## 1. Objectives & Invariants

This document defines the modular decomposition of the monolithic `src/scalar/apex_core.v` and updated constant usage across `src/loader/*.v`, `src/vector/apex_wave.v`, and `src/top/tt_um_apex.v` into clean, single-responsibility RTL blocks under:

- `src/include/` — Auto-generated Verilog-2005 headers (`apex_config.vh`, `apex_isa.vh`, `apex_registers.vh`, `apex_memory_map.vh`, `apex_host_commands.vh`)
- `src/bus/` — Host request decoding and reply multiplexing (`apex_addr_decode.v`, `apex_host_bus.v`)
- `src/scalar/` — Fetch arbitration, ALU, instruction decoder, and core integration (`apex_fetch_arbiter.v`, `apex_alu.v`, `apex_decoder.v`, `apex_core.v`)
- `src/vector/` — Per-context local timing FSM (`apex_wave.v`)
- `src/memory/` — Atomic packet slot store and shared register file (`apex_packet_store.v`, `apex_shared_regs.v`)
- `src/event_controller/` — Sticky event/IRQ controller and pin lease monitor (`apex_event_ctrl.v`, `apex_monitor.v`)
- `src/gpio/` — Pin allocator, modular read/write port driver, and registered GPIO router (`apex_gpio_alloc.v`, `apex_gpio_port_driver.v`, `apex_gpio_router.v`)
- `src/loader/` — Oversampled SPI Mode 0 frame engine, dual-bank program store, and standalone loader wrapper (`apex_spi_frame.v`, `apex_program_store.v`, `apex_loader.v`)
- `src/top/` — Tiny Tapeout pad integration (`tt_um_apex.v`)

### Non-Negotiable Invariants
1. **Zero Added Pipeline Latency:** Preserves exact 1-cycle synchronous IMEM fetch + 1-cycle execution (`issue = pending && !request && !restart && !reset`). Host `request` retains priority over `issue`, refetching unretired instructions without losing state.
2. **Clocking & Reset:** Single supplied clock `clk`. Synchronous active-low reset (`!rst_n || !ena`). Zero generated clocks, zero combinational loops, zero latches, and 2-FF synchronizers (`(* async_reg = "true" *)`) only at external pad inputs (`apex_spi_frame` and `tt_um_apex`).
3. **Verilog-2005 Port Discipline:** No unpacked 2D array ports on module boundaries. Every multi-context or multi-slot bus is flattened into a packed vector (`[COUNT*WIDTH-1:0]`) accessed via indexed part-selects (`[i*WIDTH +: WIDTH]`).
4. **Strict Single-Writer Register Ownership:** Every sequential `reg` is written in exactly one module inside a single `always @(posedge clk)` block.
5. **External Interfaces Preserved:**
   - `tt_um_apex(ui_in, uo_out, uio_in, uio_out, uio_oe, ena, clk, rst_n)`
   - `apex_loader(clk, rst_n, ena, cs_n, sck, mosi, miso, quiescent, restart, entry_pc, fetch, pc, instruction_valid, instruction)`
6. **Hierarchical Testbench Signal Compatibility Preserved:**
   - `tt_um_apex` (`dut`): `dut.loader_valid`, `dut.core_valid`, `dut.valid`, `dut.instruction`
   - `apex_core` (`dut.core`): `dut.core.issue`, `dut.core.id`, `dut.core.running`, `dut.core.timed`, `dut.core.used`

---

## 2. Top-Level & Core Structural Hierarchy

```text
tt_um_apex
├── spi  (apex_spi_frame)          -- 2-FF pad sync, CRC-16/CCITT-FALSE, SPI Mode 0 framing
├── imem (apex_program_store)      -- 2x 256B IMEM banks, live staging, atomic bank switch
└── core (apex_core)
    ├── u_addr_decode  (apex_addr_decode)     -- Combinational host command/address/range decoder
    ├── u_host_bus     (apex_host_bus)        -- Reply latch & response mux (sole reply writer)
    ├── u_fetch_arb    (apex_fetch_arbiter)   -- 5-context round-robin arbiter & issue strobe
    ├── u_alu          (apex_alu)             -- 32-bit combinational ALU (8 ops + shift check)
    ├── u_decoder      (apex_decoder)         -- Combinational 16-bit ISA decoder & trap detector
    ├── u_packet_store (apex_packet_store)    -- 4x 128-bit slots, tags, completion/fault masks
    ├── u_shared_regs  (apex_shared_regs)     -- Profiles, PCs, ACCs, scratch, cursors, barrier/CS
    ├── u_event_ctrl   (apex_event_ctrl)      -- 16 sticky events, IRQ mask/pin, combinational IRQ
    ├── u_monitor      (apex_monitor)         -- Countdown pin lease & diagnostic mux
    ├── u_gpio_router  (apex_gpio_router)     -- Registered GPIO outputs, dynamic OE, idle_value
    │   ├── u_alloc    (apex_gpio_alloc)      -- Pin claims, conflicts, direction legality predicates
    │   └── u_driver   (apex_gpio_port_driver)-- Modular read/write port drivers & dynamic OE
    └── engines[0..4].timing (apex_wave)      -- 5 independent local timing FSMs
```

---

## 3. Module Interfaces (Packed Verilog-2005 Port Specifications)

All widths below reference constants in `src/include/apex_config.vh` (e.g., `APEX_CTX_COUNT=5`, `APEX_SLOT_COUNT=4`, `APEX_SPI_BODY_BITS=192`, `APEX_OUT_PIN_COUNT=15`, `APEX_GPIO_TOTAL=20`, `APEX_GPIO_BIDIR_COUNT=8`).

### 3.1 `src/bus/apex_addr_decode.v` (Combinational)
Decodes incoming host SPI frames (`cmd`, `addr`, `len`, `mask`, `profile`, `flags`, `body_bytes`, `payload`), validates frame sizing, unused header fields, address boundaries, profile pin legality (`config_ok`, `pins_ext_ok`, `irq_pin_ok`), cross-field `CS` vs `DATA/SIDE` conflicts, and stripe divisibility (`unequal`).

```verilog
module apex_addr_decode (
    input  wire [`APEX_SPI_BODY_BITS-1:0]              body,
    input  wire [4:0]                                  body_bytes,
    input  wire [`APEX_CTX_COUNT*5-1:0]                tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]                side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]                cs_pin_flat,
    output wire [7:0]                                  cmd,
    output wire [7:0]                                  tag,
    output wire [`APEX_ADDR_BITS-1:0]                  addr,
    output wire [7:0]                                  len,
    output wire [7:0]                                  mask,
    output wire [7:0]                                  flags,
    output wire [127:0]                                payload,
    output wire [3:0]                                  dst,
    output wire [1:0]                                  sid,
    output wire [1:0]                                  reg_index,
    output wire [4:0]                                  selected_targets,
    output wire                                        stripe,
    output wire                                        hit_submit,
    output wire                                        hit_cfg_write,
    output wire                                        hit_cfg_read,
    output wire                                        hit_pins_ext_write,
    output wire                                        hit_pins_ext_read,
    output wire                                        hit_state_read,
    output wire                                        hit_slot_read,
    output wire                                        hit_slot_release,
    output wire                                        hit_snapshot,
    output wire                                        hit_irq_cfg,
    output wire                                        hit_evt_clr,
    output wire                                        hit_abort,
    output wire                                        hit_scratch_read,
    output wire                                        hit_scratch_write,
    output wire                                        err_frame,
    output wire                                        err_range,
    output wire                                        err_cmd
);
```

**Validation rules preserved:**
- `SUBMIT` (`cmd == 3`): `err_frame` if `len < 1 || len > 16 || body_bytes != 8 + len || flags > 1 || profile != 0 || mask[7:4] != 0`; `err_range` if `addr[15:12] != 2 || addr[7:0] != 0 || (dst < 4 && mask != (1 << dst)) || (dst >= 4 && dst != 14 && dst != 15) || (dst == 14 && mask == 0) || (dst == 15 && mask != 0) || (stripe && (dst != 14 || unequal))`.
- Non-`SUBMIT`: `err_frame` if `mask != 0 || profile != 0 || flags != 0 || (cmd == 2 ? (len > 16 || body_bytes != 8 + len) : body_bytes != 8)`.
- `0x3x00` (`len == 12`): `WRITE` validates `config_ok` (`data_pin < 15 || == 31`, `clock_pin < 15 || == 31`, `data != clock || == 31`, `input_pin < 8 || 15..19 || == 31`, `start_pc < 128 || == 255`) and `!(cs_pin[dst] < 8 && (cs_pin[dst] == data_pin || cs_pin[dst] == clock_pin))`.
- `0x3x0C` (`len == 2`): `WRITE` validates `cs` (`data_pin == 31 || (data_pin < 8 && data_pin != tx_pin[dst] && data_pin != side_pin[dst])`) and `go` (`clock_pin == 31 || (clock_pin < 20 && readable(clock_pin))`).
- `0x0F04` (`len == 3`, `WRITE`): validates `irq_pin < 15 || irq_pin == 31`.
- `0x0F0C` (`len == 1`, `WRITE`): requires `first == 8'hA5`, else `err_cmd`.

---

### 3.2 `src/bus/apex_host_bus.v` (Sequential + Mux)
Arbitrates host SPI reply generation and holds `reply_valid` / `reply[191:0]` until `consume`.

```verilog
module apex_host_bus (
    input  wire                              clk,
    input  wire                              reset,
    input  wire                              request,
    input  wire                              consume,
    input  wire [7:0]                        tag,
    input  wire [3:0]                        dst,
    input  wire [1:0]                        sid,
    input  wire [1:0]                        reg_index,
    input  wire                              hit_submit,
    input  wire                              hit_cfg_write,
    input  wire                              hit_cfg_read,
    input  wire                              hit_pins_ext_write,
    input  wire                              hit_pins_ext_read,
    input  wire                              hit_state_read,
    input  wire                              hit_slot_read,
    input  wire                              hit_slot_release,
    input  wire                              hit_snapshot,
    input  wire                              hit_irq_cfg,
    input  wire                              hit_evt_clr,
    input  wire                              hit_abort,
    input  wire                              hit_scratch_read,
    input  wire                              hit_scratch_write,
    input  wire                              err_frame,
    input  wire                              err_range,
    input  wire                              err_cmd,
    input  wire                              booted,
    input  wire [`APEX_CTX_COUNT-1:0]        running,
    input  wire [`APEX_CTX_COUNT-1:0]        timed,
    input  wire [`APEX_CTX_COUNT-1:0]        wave_error,
    input  wire [2:0]                        credits,
    input  wire [`APEX_SLOT_BITS-1:0]        free_slot,
    input  wire [`APEX_SLOT_COUNT-1:0]       used,
    input  wire                              duplicate_tag,
    input  wire                              submit_conflict,
    input  wire                              irq_pin_conflict,
    input  wire                              slot_tag_match,
    input  wire                              slot_finished_job,
    input  wire [7:0]                        slot_status,
    input  wire [7:0]                        slot_out_size,
    input  wire [`APEX_CTX_COUNT-1:0]        slot_finished_vec,
    input  wire [`APEX_CTX_COUNT-1:0]        slot_failed_vec,
    input  wire [7:0]                        slot_detail,
    input  wire [`APEX_SLOT_BITS_WIDE-1:0]   slot_packet,
    input  wire [95:0]                       ctx_cfg_sel,
    input  wire [4:0]                        ctx_cs_pin_sel,
    input  wire [4:0]                        ctx_trigger_pin_sel,
    input  wire [7:0]                        ctx_ip_sel,
    input  wire [4:0]                        ctx_cursor_sel,
    input  wire [`APEX_SLOT_BITS-1:0]        ctx_slot_sel,
    input  wire [31:0]                       ctx_acc_sel,
    input  wire [31:0]                       scratch_sel,
    input  wire [`APEX_CTX_COUNT*8-1:0]      ip_flat,
    input  wire [`APEX_EVENT_COUNT-1:0]      events,
    input  wire [`APEX_EVENT_COUNT-1:0]      irq_mask,
    input  wire [4:0]                        irq_pin,
    input  wire [4:0]                        monitor_pin_report,
    input  wire [4:0]                        monitor_src,
    output reg                               reply_valid,
    output reg  [`APEX_SPI_BODY_BITS-1:0]   reply,
    output wire                              do_submit,
    output wire                              do_cfg_write,
    output wire                              do_pins_ext_write,
    output wire                              do_slot_release,
    output wire                              do_irq_cfg,
    output wire                              do_evt_clr,
    output wire                              do_abort,
    output wire                              do_scratch_write
);
```

Notice the `do_*` pulses (`do_submit`, `do_cfg_write`, `do_pins_ext_write`, `do_slot_release`, `do_irq_cfg`, `do_evt_clr`, `do_abort`, `do_scratch_write`): they assert for 1 cycle only when `request` is true AND all admission checks pass (`!err_*`, `!busy`, `!conflict`, etc.), guaranteeing atomic side-effects and exact synchronization with `reply`/`reply_valid`.

---

### 3.3 `src/scalar/apex_fetch_arbiter.v` (Sequential + Combinational)
Circular round-robin selector across the 5 contexts (`0..3` lanes, `4` scalar).

```verilog
module apex_fetch_arbiter (
    input  wire                       clk,
    input  wire                       reset,
    input  wire                       restart,
    input  wire                       request,
    input  wire                       monitor_active,
    input  wire [`APEX_CTX_COUNT-1:0] running,
    input  wire [`APEX_CTX_COUNT-1:0] timed,
    input  wire [`APEX_CTX_COUNT-1:0] barrier,
    input  wire [`APEX_CTX_COUNT*8-1:0] ip_flat,
    output wire                       quiescent,
    output wire                       fetch,
    output wire [`APEX_PC_BITS-1:0]   pc,
    output wire                       issue,
    output reg  [`APEX_CTX_BITS-1:0]  id
);
```

**Internal state:** `reg [2:0] rr; reg pending;` (and `output reg [2:0] id;`).
- `quiescent = !(|running) && !pending && !monitor_active`
- `fetch = found && !request && !pending && !reset && !restart`
- `issue = pending && !request && !restart && !reset`
- `on reset`: `rr <= 0; id <= 0; pending <= 0;`
- `on restart`: `rr <= 0;` (and `pending <= 0` because `fetch == 0` when `restart == 1`)
- `if (fetch) id <= pick;`
- `if (issue) rr <= (id == 4) ? 3'd0 : (id + 3'd1);`

---

### 3.4 `src/scalar/apex_alu.v` (Combinational)
Shared 32-bit arithmetic/logic unit (lane writebacks truncate to `[7:0]` in `apex_shared_regs`).

```verilog
module apex_alu (
    input  wire [3:0]  sub,
    input  wire [31:0] a,
    input  wire [7:0]  imm,
    output reg  [31:0] result,
    output reg         bad
);
```

Implements `ADD`(0), `SUB`(1), `AND`(2), `OR`(3), `XOR`(4), `SHL`(5, `imm > 31` -> `bad`), `SHR`(6, `imm > 31` -> `bad`), `EQ`(7), and sets `bad = 1` for `sub > 7`.

---

### 3.5 `src/scalar/apex_decoder.v` (Combinational)
Decodes `ir[15:0]` for active context `id`, enforces ISA/role/pin-direction legality, and emits decoded control signals.

```verilog
module apex_decoder (
    input  wire [`APEX_INST_BITS-1:0] ir,
    input  wire                       instruction_valid,
    input  wire [`APEX_CTX_BITS-1:0]  id,
    input  wire                       ip_msb,
    input  wire [31:0]                a,
    input  wire [31:0]                alu_result,
    input  wire                       alu_bad,
    input  wire                       more,
    input  wire [4:0]                 next_pos,
    input  wire [4:0]                 job_size,
    input  wire                       read_only,
    input  wire [7:0]                 current_byte,
    input  wire [31:0]                scratch_val,
    input  wire [`APEX_CTX_COUNT-1:0] running,
    input  wire [`APEX_EVENT_COUNT-1:0] events,
    input  wire [`APEX_CTX_COUNT-1:0] wave_error,
    input  wire [4:0]                 cursor,
    input  wire [7:0]                 owner_tag,
    input  wire                       linked,
    input  wire                       ip_at_max,
    input  wire [4:0]                 tx_pin,
    input  wire [4:0]                 side_pin,
    input  wire [4:0]                 sense_pin,
    input  wire [4:0]                 cs_pin,
    input  wire [4:0]                 trigger_pin,
    input  wire [3:0]                 samples,
    input  wire [15:0]                period,
    input  wire [15:0]                high0,
    input  wire [15:0]                high1,
    input  wire                       monitor_active,
    input  wire                       mon_conflict,
    input  wire                       fwd_conflict,
    input  wire                       issue,
    output reg  [31:0]                value,
    output reg                        write_acc,
    output reg                        jump,
    output reg                        bad,
    output wire                       trap,
    output wire                       wave_issue
);
```

- `trap = !instruction_valid || ip_msb || bad || (ir[15:12] == APEX_OP_FAIL)`
- `wave_issue = issue && !trap && (op == APEX_OP_PIN || op == APEX_OP_DELAY || (op == APEX_OP_WAVE && sub != APEX_WAVE_SYNC) || ir == APEX_INST_ODBIT)`
- Enforces direction legality at decode time:
  - `FLOAT`/`DRAIN` (`PIN` sub 2..3), `ODBIT`/`INBIT` (`SYS` 12..13), `CSLOW`/`CSHIGH` (`SYS` 10..11): require bidirectional pin `< 8`.
  - `LOW`/`HIGH` (`PIN` sub 0..1), `WAVE TX` (`sub != 3`): require output-capable pin `< 15`.
  - `SAMPLE`/`WAIT0`/`WAIT1` (`PIN` sub 4..6), `WAVE RX` (`sub == 3`), `LD SENSE` (`MEM` ld reg 8): require readable pin (`p < 8 || (p >= 15 && p < 20)`).
  - `MONITOR`: requires `sub < 15`, `imm <= 26`, `a[15:0] != 0`, `!monitor_active`, `!mon_conflict`.

---

### 3.6 `src/memory/apex_packet_store.v` (Sequential + Combinational)
Owns the 4x 128-bit packet slots, tags, participation/completion/fault metadata, and byte-level read/write views.

```verilog
module apex_packet_store (
    input  wire                              clk,
    input  wire                              reset,
    // Host actions
    input  wire                              do_submit,
    input  wire                              do_slot_release,
    input  wire                              do_abort,
    input  wire [7:0]                        tag,
    input  wire [7:0]                        len,
    input  wire [127:0]                      payload,
    input  wire [4:0]                        selected_targets,
    input  wire                              stripe,
    input  wire [1:0]                        sid,
    // Execution actions
    input  wire                              issue,
    input  wire                              trap,
    input  wire [`APEX_INST_BITS-1:0]        ir,
    input  wire [`APEX_CTX_BITS-1:0]         id,
    input  wire [`APEX_SLOT_BITS-1:0]        job_slot,
    input  wire [4:0]                        byte_pos,
    input  wire [4:0]                        next_pos,
    input  wire [7:0]                        acc_low,
    input  wire                              instruction_valid,
    input  wire                              ip_msb,
    input  wire                              bad,
    input  wire [`APEX_CTX_COUNT-1:0]        running,
    // Status & read views
    output reg  [`APEX_SLOT_COUNT-1:0]       used,
    output wire [2:0]                        credits,
    output wire [`APEX_SLOT_BITS-1:0]        free_slot,
    output reg                               duplicate_tag,
    output wire                              slot_tag_match,
    output wire                              slot_finished_job,
    output wire [7:0]                        slot_status,
    output wire [7:0]                        slot_out_size,
    output wire [`APEX_CTX_COUNT-1:0]        slot_finished_vec,
    output wire [`APEX_CTX_COUNT-1:0]        slot_failed_vec,
    output wire [7:0]                        slot_detail,
    output wire [`APEX_SLOT_BITS_WIDE-1:0]   slot_packet,
    // Current executing context packet view
    output wire                              more,
    output wire [4:0]                        job_size,
    output wire                              job_read_only,
    output wire [7:0]                        current_byte,
    output wire [15:0]                       pair_data,
    output wire [7:0]                        job_owner_tag,
    // Flattened per-slot metadata for WAVE SYNC barrier checks
    output wire [`APEX_SLOT_COUNT*5-1:0]     participants_flat,
    output wire [`APEX_SLOT_COUNT*5-1:0]     finished_flat,
    output wire [`APEX_SLOT_COUNT*5-1:0]     failed_flat
);
```

---

### 3.7 `src/memory/apex_shared_regs.v` (Sequential)
Owns per-context configuration (`cfg_flat`, `cs_pin_flat`, `trigger_pin_flat`), execution registers (`acc_flat`, `ip_flat`, `link_flat`, `linked`, `running`, `barrier`, `cs_asserted`, `loops_flat`, `slot_flat`, `cursor_flat`, `stride_flat`, `base_flat`), shared scratch (`scratch_flat`), and `booted`.

```verilog
module apex_shared_regs (
    input  wire                              clk,
    input  wire                              reset,
    input  wire                              restart,
    input  wire [`APEX_PC_BITS-1:0]          entry_pc,
    // Host actions
    input  wire                              do_submit,
    input  wire                              do_cfg_write,
    input  wire                              do_pins_ext_write,
    input  wire                              do_abort,
    input  wire                              do_scratch_write,
    input  wire [3:0]                        dst,
    input  wire [1:0]                        reg_index,
    input  wire [127:0]                      payload,
    input  wire [4:0]                        selected_targets,
    input  wire [`APEX_SLOT_BITS-1:0]        free_slot,
    input  wire                              stripe,
    // Execution actions
    input  wire                              issue,
    input  wire                              trap,
    input  wire [`APEX_INST_BITS-1:0]        ir,
    input  wire [`APEX_CTX_BITS-1:0]         id,
    input  wire [31:0]                       dec_value,
    input  wire                              dec_write_acc,
    input  wire                              dec_jump,
    input  wire                              more,
    input  wire [4:0]                        job_size,
    // Asynchronous-to-issue local FSM updates
    input  wire [`APEX_CTX_COUNT-1:0]        together,
    input  wire [`APEX_CTX_COUNT-1:0]        got,
    input  wire [`APEX_CTX_COUNT*8-1:0]      received_flat,
    // Outputs
    output reg                               booted,
    output wire [`APEX_CTX_COUNT*96-1:0]     cfg_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]      cs_pin_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]      trigger_pin_flat,
    output wire [`APEX_CTX_COUNT*32-1:0]     acc_flat,
    output wire [`APEX_CTX_COUNT*8-1:0]      ip_flat,
    output reg  [`APEX_CTX_COUNT-1:0]        linked,
    output reg  [`APEX_CTX_COUNT-1:0]        running,
    output reg  [`APEX_CTX_COUNT-1:0]        barrier,
    output reg  [`APEX_CTX_COUNT-1:0]        cs_asserted,
    output wire [`APEX_CTX_COUNT*2-1:0]      slot_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]      cursor_flat,
    output wire [`APEX_CTX_COUNT*3-1:0]      stride_flat,
    output wire [31:0]                       scratch_sel_host,
    output wire [31:0]                       scratch_sel_exec
);
```

---

### 3.8 `src/event_controller/apex_event_ctrl.v` (Sequential + Combinational `irq`)
Owns `events[15:0]`, `irq_mask[15:0]`, and `irq_pin[4:0]`.

```verilog
module apex_event_ctrl (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         restart,
    input  wire                         do_irq_cfg,
    input  wire                         do_evt_clr,
    input  wire                         do_abort,
    input  wire [4:0]                   cfg_irq_pin,
    input  wire [15:0]                  cfg_irq_mask,
    input  wire [15:0]                  clr_mask,
    input  wire [`APEX_CTX_COUNT-1:0]   running,
    input  wire                         issue,
    input  wire                         trap,
    input  wire [`APEX_INST_BITS-1:0]   ir,
    input  wire [`APEX_CTX_BITS-1:0]    id,
    output reg  [`APEX_EVENT_COUNT-1:0] events,
    output reg  [`APEX_EVENT_COUNT-1:0] irq_mask,
    output reg  [4:0]                   irq_pin,
    output wire                         irq
);
```

- `irq = |(events & irq_mask)`
- `restart` clears `events <= 0` (preserving `irq_pin` and `irq_mask` across bank switches, matching baseline).
- `do_abort` sets `events <= events | ({11'd0, running} << 5)`.
- Retirement sets `events[id + 5] <= 1` on `trap`, or `events[id] <= 1` on `HALT`.
- `SIGNAL b` / `ACK b` sets/clears `events[b]`.

---

### 3.9 `src/event_controller/apex_monitor.v` (Sequential)
Owns `monitor_left[15:0]`, `monitor_pin[4:0]`, `monitor_src[4:0]`.

```verilog
module apex_monitor (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         do_abort,
    input  wire                         issue,
    input  wire                         trap,
    input  wire [`APEX_INST_BITS-1:0]   ir,
    input  wire [15:0]                  acc_low16,
    input  wire [26:0]                  monitor_bus,
    output wire                         monitor_active,
    output wire                         monitor_out,
    output reg  [4:0]                   monitor_pin,
    output wire [4:0]                   monitor_pin_report,
    output reg  [4:0]                   monitor_src
);
```

- `monitor_active = (monitor_left != 0)`
- `monitor_out = monitor_bus[monitor_src]` (with `monitor_src <= 26`)
- `monitor_pin_report = monitor_active ? monitor_pin : `APEX_GPIO_NONE`

---

### 3.10 `src/gpio/apex_gpio_alloc.v` (Combinational)
Computes per-context output pin masks, live occupancy, launch/forward/monitor/IRQ conflicts, and pin capability predicates.

```verilog
module apex_gpio_alloc (
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [4:0]                    targets,
    input  wire                          monitor_active,
    input  wire [4:0]                    monitor_pin,
    input  wire [4:0]                    irq_pin,
    input  wire [4:0]                    irq_cfg_pin,
    input  wire [3:0]                    mon_req_pin,
    output wire [`APEX_CTX_COUNT*15-1:0] outputs_flat,
    output wire [14:0]                   monitor_claim,
    output wire [14:0]                   irq_claim,
    output reg  [14:0]                   occupied,
    output reg                           conflict,
    output wire                          mon_conflict,
    output wire                          irq_conflict
);
```

---

### 3.11 `src/gpio/apex_gpio_port_driver.v` (Combinational)
Modular read/write port driver translating configured per-context port numbers into synchronized sample vectors (`samples_flat`) and driving `next_gpio[14:0]` + dynamic `next_oe[7:0]`.

```verilog
module apex_gpio_port_driver (
    input  wire [`APEX_GPIO_TOTAL-1:0]   pins,
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  sense_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  trigger_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT*15-1:0] outputs_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [`APEX_CTX_COUNT-1:0]    cs_asserted,
    input  wire [`APEX_CTX_COUNT*2-1:0]  drive_flat,
    input  wire [`APEX_CTX_COUNT*2-1:0]  oe_flat,
    input  wire [14:0]                   idle_value,
    input  wire [14:0]                   monitor_claim,
    input  wire                          monitor_out,
    input  wire [14:0]                   irq_claim,
    input  wire                          irq,
    output wire [`APEX_CTX_COUNT*4-1:0]  samples_flat,
    output reg  [14:0]                   next_gpio,
    output reg  [7:0]                    next_oe
);
```

**Read Port Mapping (`samples_flat[g*4 +: 4]`):**
- `bit 0` (DATA): `(tx_pin[g] < 8) ? pins[tx_pin[g]] : 1'b0`
- `bit 1` (SIDE): `(side_pin[g] < 8) ? pins[side_pin[g]] : 1'b0`
- `bit 2` (SENSE): `(sense_pin[g] < 8 || (sense_pin[g] >= 15 && sense_pin[g] < 20)) ? pins[sense_pin[g]] : 1'b0`
- `bit 3` (GO): `(trigger_pin[g] < 8 || (trigger_pin[g] >= 15 && trigger_pin[g] < 20)) ? pins[trigger_pin[g]] : 1'b0`

**Write & Dynamic Direction Mapping:**
- Initializes `next_gpio = idle_value`, `next_oe = 8'd0`.
- For each active context `p` (`running[p]`):
  - Clears `outputs[p]` bits from `next_gpio`, preserves `(idle_value & outputs[p] & 15'h7F00)` on `G8..G14` when `oe[p]` is not asserting on `tx[p]`/`side[p]`, and drives `drive[p][0]` onto `tx[p]` and `drive[p][1]` onto `side[p]`.
  - Sets `next_oe` bits `[7:0]` whenever `oe[p][0]` on `tx[p]`, `oe[p][1]` on `side[p]`, or `cs_asserted[p]` on `cs_pin[p]` is active (hardware bit slicing `[7:0]` ensures only `G0..G7` have dynamic OE).
- Overlays `irq_claim` (`irq`) and `monitor_claim` (`monitor_out`) onto `next_gpio` and `next_oe[7:0]`.

---

### 3.12 `src/gpio/apex_gpio_router.v` (Structural + Sequential)
Instantiates `apex_gpio_alloc` and `apex_gpio_port_driver`, and is the sole sequential writer of `gpio[14:0]`, `gpio_oe[7:0]`, and `idle_value[14:0]`.

```verilog
module apex_gpio_router (
    input  wire                          clk,
    input  wire                          reset,
    input  wire                          restart,
    input  wire                          do_abort,
    input  wire [`APEX_GPIO_TOTAL-1:0]   pins,
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  sense_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  trigger_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [`APEX_CTX_COUNT-1:0]    cs_asserted,
    input  wire [`APEX_CTX_COUNT*2-1:0]  drive_flat,
    input  wire [`APEX_CTX_COUNT*2-1:0]  oe_flat,
    input  wire [4:0]                    targets,
    input  wire                          monitor_active,
    input  wire [4:0]                    monitor_pin,
    input  wire                          monitor_out,
    input  wire [4:0]                    irq_pin,
    input  wire                          irq,
    input  wire [4:0]                    irq_cfg_pin,
    input  wire [3:0]                    mon_req_pin,
    input  wire                          issue,
    input  wire                          trap,
    input  wire                          ir_is_halt,
    input  wire [`APEX_CTX_BITS-1:0]     id,
    output wire [`APEX_CTX_COUNT*4-1:0]  samples_flat,
    output wire                          conflict,
    output wire                          mon_conflict,
    output wire                          irq_conflict,
    output reg  [14:0]                   gpio,
    output reg  [7:0]                    gpio_oe
);
```

---

## 4. Dynamic GPIO Direction Switching Contract

| Physical Pad Group | Logical Index | Pad Signals | Direction Capability | Dynamic Switching Behavior | Illegal Assignment Rejection |
|---|---|---|---|---|---|
| Bidirectional | `G0..G7` | `uio_in[7:0]`, `uio_out[7:0]`, `uio_oe[7:0]` | `BIDIR` / `OUT` / `IN` | `uio_oe[i]` dynamically toggles `0 <-> 1` on `posedge clk` from `apex_decoder` (`LOW`, `HIGH`, `FLOAT`, `DRAIN`, `ODBIT`, `CSLOW`, `CSHIGH`) and `apex_wave` FSMs (`UART`, `SPI0..3`, `PWM8/16`, `MANCHESTER`, `PAIR`, `SYNC`), plus `MONITOR`/`IRQ`. Releases `oe=0` on `FLOAT`, `CSHIGH`, `ODBIT` (`acc[7]==1`), context `HALT`/trap/`ABORT`, or `reset`/`!ena`. | Rejected if shared across concurrent active drivers (`BUSY` on `SUBMIT`/`IRQ_CFG`, `0xFD` trap on `MONITOR`/`FORWARD`) or duplicated between `DATA`/`SIDE`/`CS` on the same context (`BAD_RANGE` on `0x3x00`/`0x3x0C`). |
| Dedicated Output | `G8..G14` | `uo_out[7:1]` | `OUT` only (no OE pad) | Always physically output-enabled when `rst_n && ena`. Retains last driven `idle_value` after normal `HALT` completion until another context drives the pin or `restart`/`ABORT`/`reset` clears `idle_value <= 0`. | Config rejects `G8..G14` for `SENSE` (`0x3x00`) and `CS`/`GO` (`0x3x0C`) with `BAD_RANGE`. Decoder traps (`0xFD`) on `FLOAT`, `DRAIN`, `ODBIT`, `INBIT`, `SAMPLE`, `WAIT0`, `WAIT1`, `WAVE RX`, or `LD SENSE` bound to `G8..G14`. |
| Dedicated Input | `G15..G19` | `ui_in[7:3]` | `IN` only (never driven) | Sampled via 2-FF `sync_a`/`sync_b` in `tt_um_apex`. `next_gpio` covers only `15` pins (`0..14`) and `next_oe` covers only `8` pins (`0..7`). | Config rejects `G15..G19` for `DATA`/`SIDE` (`0x3x00`), `CS` (`0x3x0C`), and `IRQ` (`0x0F04`) with `BAD_RANGE`. Decoder rejects `MONITOR` pin `>= 15` (`0xFD`) and any output op on an unconfigured (`31`) pin (`0xFD`). |

**`ABORT` (`0x0F0C = 0xA5`) vs Normal `HALT`:**
- On `ABORT`: `gpio <= 0; gpio_oe <= 0; idle_value <= 0;` synchronously on that clock edge, immediately releasing all bidirectional pads and driving dedicated outputs low.
- On `HALT` (`ir == 16'h0000` and `!trap`): `idle_value` updates only for `outputs[id]`, capturing `drive[id]` for `tx[id]`/`side[id]` so `G8..G14` preserve UART/SPI idle polarity while `G0..G7` release `gpio_oe` as `running[id]` deasserts.

---

## 5. Single-Writer Register Ownership Matrix

| Module | Owned Sequential Registers (`always @(posedge clk)`) |
|---|---|
| `apex_host_bus` | `reply_valid`, `reply[191:0]` |
| `apex_fetch_arbiter` | `rr[2:0]`, `id[2:0]`, `pending` |
| `apex_packet_store` | `used[3:0]`, `packet[0:3]`, `owner_tag[0:3]`, `detail[0:3]`, `participants[0:3]`, `finished[0:3]`, `failed[0:3]`, `size[0:3]`, `read_only[3:0]` |
| `apex_shared_regs` | `booted`, `scratch[0:3]`, `cfg[0:4]`, `cs_pin[0:4]`, `trigger_pin[0:4]`, `acc[0:4]`, `ip[0:4]`, `link[0:4]`, `linked[4:0]`, `running[4:0]`, `barrier[4:0]`, `cs_asserted[4:0]`, `loops[0:4]`, `slot[0:4]`, `cursor[0:4]`, `stride[0:4]`, `base[0:4]` |
| `apex_event_ctrl` | `events[15:0]`, `irq_mask[15:0]`, `irq_pin[4:0]` |
| `apex_monitor` | `monitor_left[15:0]`, `monitor_pin[4:0]`, `monitor_src[4:0]` |
| `apex_gpio_router` | `gpio[14:0]`, `gpio_oe[7:0]`, `idle_value[14:0]` |
| `apex_wave` (x5) | `state[2:0]`, `ticks[15:0]`, `shift[15:0]`, `remaining[4:0]`, `role[1:0]`, `level`, `cpha`, `cpol`, `tx_only`, `manchester`, `drive[1:0]`, `oe[1:0]`, `error`, `received`, `result[7:0]` |
| `apex_spi_frame` | `cs_sync`, `sck_sync`, `mosi_sync`, `prev_cs`, `prev_sck`, `armed`, `active`, `fault`, `start_ready`, `start_valid`, `bit_count`, `rx_crc`, `tx_crc`, `incoming`, `dout`, `request`, `bad_frame`, `body`, `body_bytes`, `consume` |
| `apex_program_store` | `memory[0:511]`, `bank`, `transferring`, `writing`, `access_bank`, `staged_bytes`, `active_bytes`, `status`, `tag`, `offset`, `count`, `index`, `result_len`, `data`, `reply_valid`, `restart`, `entry_pc`, `instruction_valid`, `instruction` |
| `tt_um_apex` | `sync_a[12:0]`, `sync_b[12:0]` |

---

## 6. Verification Plan & Unverified Targets

- **Unit Verification:** Each extracted RTL block has a dedicated self-checking Icarus Verilog `-g2005 -Wall` testbench under `test/unit/tb_*.v` (`tb_apex_spi_frame`, `tb_apex_program_store`, `tb_apex_wave`, `tb_apex_alu`, `tb_apex_decoder`, `tb_apex_fetch_arbiter`, `tb_apex_addr_decode`, `tb_apex_host_bus`, `tb_apex_packet_store`, `tb_apex_shared_regs`, `tb_apex_event_ctrl`, `tb_apex_monitor`, `tb_apex_gpio`).
- **System & Coverage Preservation:** `test/tb_apex_loader.v`, `test/tb_apex_system.v`, `test/tb_parallel.v`, and `test/tb_protocols.v` (with `+coverage` checking all 58 instruction forms at issue) remain unmodified and must pass identically after modularization.
- **Directed V3 Verification:** `test/tb_directed_v3.v` and `test/tb_examples.v` exercise dynamic `G0..G7` OE switching, fixed `G8..G14`/`G15..G19` direction enforcement, illegal direction rejection at config (`BAD_RANGE`) and decode (`0xFD`), packet boundaries, ALU width/shift boundaries, and all 7 example programs.
- **Unverified Physical Targets:** `66 MHz` clock frequency and `0.80 mm²` CMOS5L ASIC area remain **design targets**, not verified synthesis/P&R results.
