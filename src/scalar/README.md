# scalar

Shared fetch/decode engine, 32-bit ALU, round-robin context arbiter, and structural `apex_core` integration.

## Modules

### `apex_fetch_arbiter` ([apex_fetch_arbiter.v](apex_fetch_arbiter.v))
- **Type:** Sequential + combinational round-robin arbiter.
- **Owned Registers:** `rr[2:0]`, `id[2:0]`, `pending`.
- **Contract:** Scans `running & ~timed & ~barrier` circularly from `rr`. Drives `fetch` and `pc[6:0]` when idle and `!request && !restart && !reset`; asserts `issue` on the execute cycle; holds off `issue` on host `request` (causing unretired instruction refetch without losing state); resets `rr <= 0` on `restart`. Exports `quiescent = !(|running) && !pending && !monitor_active`.

### `apex_alu` ([apex_alu.v](apex_alu.v))
- **Type:** Combinational.
- **Contract:** Computes 32-bit `ADD` (0), `SUB` (1), `AND` (2), `OR` (3), `XOR` (4), `SHL` (5), `SHR` (6), and `EQ` (7) on `(a[31:0], imm[7:0])`. Flags `bad = 1` for `sub > 7` or `SHL`/`SHR` with `imm > 31`. (Lane contexts 0..3 truncate writeback to `[7:0]` in `apex_shared_regs`.)

### `apex_decoder` ([apex_decoder.v](apex_decoder.v))
- **Type:** Combinational 16-bit ISA decoder and trap detector.
- **Contract:** Decodes all 58 instruction forms (`ir[15:0]`) for active context `id`, producing `value[31:0]`, `write_acc`, `jump`, `bad`, `trap`, and `wave_issue`. Enforces scalar-only (`PACK`, `FORWARD`), read-only slot (`PUT`), pin-direction legality (`FLOAT`/`DRAIN`/`ODBIT`/`INBIT`/`CSLOW`/`CSHIGH` require `G0..G7`; `LOW`/`HIGH`/`WAVE TX`/`MONITOR` require `G0..G14`; `SAMPLE`/`WAIT`/`WAVE RX`/`LD SENSE` require readable `G0..G7` or `G15..G19`), `WAVE` timing bounds (`period >= 8`, even for SPI/Manchester, `0 < high < period`), and `MONITOR`/`FORWARD` conflict traps (`0xFD`).

### `apex_core` ([apex_core.v](apex_core.v))
- **Type:** Structural top-level integration of `u_addr_decode`, `u_host_bus`, `u_fetch_arb`, `u_alu`, `u_decoder`, `u_packet_store`, `u_shared_regs`, `u_event_ctrl`, `u_monitor`, `u_gpio_router`, and `engines[0..4].timing` (`apex_wave`).
- **Preserved Hierarchy Signals:** Exposes `issue`, `id`, `running`, `timed`, `used` for testbench and coverage inspection.

## Unit Verification
- `test/unit/tb_apex_fetch_arbiter.v` — tests reset/quiescent, round-robin skipping, `request` stall/refetch, `timed`/`barrier` masking, and `restart` reset.
- `test/unit/tb_apex_alu.v` — tests all 8 ALU ops, 32-bit wrap, `EQ`, valid `0..31` shifts, and `bad` on `>= 32` shifts and invalid `sub > 7`.
- `test/unit/tb_apex_decoder.v` — tests `SYS`, `ALU`, `MEM`, `BR`/`CALL`/`RET`, `PIN`, `WAVE`, `MONITOR`, `FORWARD`, `FAIL`, and illegal pin-direction traps.
