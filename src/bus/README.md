# bus

Host SPI command/address decoding and response multiplexing inside `apex_core`.

## Modules

### `apex_addr_decode` ([apex_addr_decode.v](apex_addr_decode.v))
- **Type:** Purely combinational.
- **Role:** Extracts `cmd`, `tag`, `addr`, `len`, `mask`, `flags`, `payload`, `dst`, `sid`, `reg_index`, `selected_targets`, and `stripe` from the 192-bit SPI `body` (`body_bytes` valid byte count).
- **Validation:**
  - Enforces frame lengths and zeroed reserved header fields (`err_frame`).
  - Validates `SUBMIT` unicast/group/scalar addressing, lane mask matching, and equal stripe divisibility (`err_range`).
  - Validates `0x3x00` profile pin legality (`data < 15 || 31`, `clock < 15 || 31`, `data != clock`, `input < 8 || 15..19 || 31`, `start_pc < 128 || 255`) and cross-checks against registered `cs_pin_flat` (`err_range`).
  - Validates `0x3x0C` extension pins (`cs < 8 || 31` disjoint from `tx_pin_flat`/`side_pin_flat`, readable `go`), `0x0F04` IRQ pin (`< 15 || 31`), and `0x0F0C` abort magic `0xA5` (`err_cmd`).
- **Outputs:** One-hot decoded target strobes (`hit_submit`, `hit_cfg_write`, `hit_cfg_read`, `hit_pins_ext_write`, `hit_pins_ext_read`, `hit_state_read`, `hit_slot_space`, `hit_slot_read`, `hit_slot_release`, `hit_snapshot`, `hit_irq_cfg`, `hit_evt_clr`, `hit_abort`, `hit_scratch_read`, `hit_scratch_write`) and error flags (`err_frame`, `err_range`, `err_cmd`).

### `apex_host_bus` ([apex_host_bus.v](apex_host_bus.v))
- **Type:** Sequential + combinational reply multiplexer.
- **Clock / Reset:** Single `clk`; synchronous active-high `reset` (`!rst_n || !ena`).
- **Owned Registers:** Sole writer of `reply_valid` and `reply[191:0]`.
- **Role:** Combines decoded `hit_*`/`err_*` signals with admission checks (`booted`, `running`, `credits`, `duplicate_tag`, `submit_conflict`, `irq_pin_conflict`, `slot_tag_match`, `slot_finished_job`) to emit single-cycle `do_*` write pulses (`do_submit`, `do_cfg_write`, `do_pins_ext_write`, `do_slot_release`, `do_irq_cfg`, `do_evt_clr`, `do_abort`, `do_scratch_write`) and latch the 192-bit reply until `consume`.

## Unit Verification
- `test/unit/tb_apex_addr_decode.v` — tests valid/unequal striped `SUBMIT`, `0x3x00` and `0x3x0C` pin/direction legality and `cs`/`tx` cross-checks, `0x0F04` IRQ validation, `0x0F0C` abort magic, and `err_frame`/`err_range`/`err_cmd`.
- `test/unit/tb_apex_host_bus.v` — tests `reply_valid` latch/consume, admission `do_*` pulse gating, `BUSY` / `BAD_RANGE` / `BAD_FRAME` / `BAD_COMMAND` status formation, and `SNAPSHOT` / slot / context / scratch read muxing.
