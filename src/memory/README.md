# memory

Atomic 128-bit packet slot storage and shared/per-context execution register file.

## Modules

### `apex_packet_store` ([apex_packet_store.v](apex_packet_store.v))
- **Clock / Reset:** Single `clk`; synchronous `reset` clears `used`, `owner_tag`, `detail`, `participants`, `finished`, `failed`, `size`, and `read_only`.
- **Owned Registers:** `used[3:0]`, `packet[0:3]` (`4 × 128`-bit), `owner_tag[0:3]`, `detail[0:3]`, `participants[0:3]`, `finished[0:3]`, `failed[0:3]`, `size[0:3]`, `read_only[3:0]`.
- **Contract:**
  - `do_submit`: allocates lowest free slot, stores trimmed payload (`len` 1..16), sets `participants`, marks `read_only` for multi-reader broadcast groups.
  - `do_slot_release`: frees completed slot matching `tag` and `sid`.
  - Execution updates: `PUT` writes `acc_low` at `byte_pos`; `FORWARD` rebinds slot `participants` to free target lanes in broadcast mode (`read_only = 1`); `HALT` sets `finished[slot][id]`; `trap` sets `failed[slot][id]` and records fault `detail` (`0xFC` OOB, `0xFD` ILLEGAL, `0xFE` ABORT, or `FAIL` byte); `do_abort` marks active slots failed with `0xFE`.
  - Combinational read views: `more`, `job_size`, `job_read_only`, `current_byte`, `pair_data` (`16`-bit for `WAVE PAIR`), `job_owner_tag`, `slot_status`/`slot_packet` for `0x5x00` reads, and `participants_flat`/`finished_flat`/`failed_flat` for `WAVE SYNC`.

### `apex_shared_regs` ([apex_shared_regs.v](apex_shared_regs.v))
- **Clock / Reset:** Single `clk`; synchronous `reset` clears `booted`, `scratch`, `cfg`, `cs_pin`/`trigger_pin` (`APEX_GPIO_NONE`), `running`, `barrier`, `cs_asserted`, `linked`, `acc`, `ip`, `loops`, `slot`, `cursor`, `stride`, `base`.
- **Owned Registers:** `booted`, `scratch[0:3]` (`4 × 32`-bit), `cfg[0:4]` (`5 × 96`-bit), `cs_pin[0:4]`, `trigger_pin[0:4]`, `acc[0:4]` (`32`-bit each, lanes masked to `[7:0]` on write), `ip[0:4]`, `link[0:4]`, `linked[4:0]`, `running[4:0]`, `barrier[4:0]`, `cs_asserted[4:0]`, `loops[0:4]`, `slot[0:4]`, `cursor[0:4]`, `stride[0:4]`, `base[0:4]`.
- **Contract:** Handles `restart`, host config/scratch/abort writes, `SUBMIT`/`FORWARD` launch initialization (including striped cursor/stride assignment), `WAVE` RX `got` writebacks, `WAVE SYNC` `together` barrier release, and retired instruction state updates (`CALL`/`RET`/branches, `COUNT`/`LOOP`, `NEXT`/`REWIND`, `CSLOW`/`CSHIGH`, `ACC` writeback).

## Unit Verification
- `test/unit/tb_apex_packet_store.v` — tests submit trim & duplicate tag, `pair_data`/`PUT`, `FORWARD` rebinding, `HALT` + `0xFD` trap status, and `RELEASE`.
- `test/unit/tb_apex_shared_regs.v` — tests `restart`/`booted`, `cfg_write`, little-endian `scratch`, striped launch (`cursor`/`stride`), `CALL`/`RET`, lane 8-bit `ACC` truncation vs scalar 32-bit `ACC`, `got` RX writeback, and `together` barrier release.
