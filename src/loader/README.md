# loader

Oversampled SPI Mode 0 frame receiver, CRC-16/CCITT-FALSE verifier, and dual-bank instruction memory store. See [SPI.md](../../version%203.0/SPI.md).

## Modules

### `apex_spi_frame` ([apex_spi_frame.v](apex_spi_frame.v))
- **Clock / Reset:** Single `clk`; synchronous active-low reset (`!rst_n || !ena`).
- **Owned Registers:** 2-FF pad synchronizers (`cs_sync`, `sck_sync`, `mosi_sync`), edge/state (`prev_cs`, `prev_sck`, `armed`, `active`, `fault`, `start_ready`, `start_valid`), bit/CRC shift (`bit_count`, `rx_crc`, `tx_crc`, `incoming`, `dout`), and frame publication (`request`, `bad_frame`, `body`, `body_bytes`, `consume`).
- **Contract:** Oversamples CS_N/SCK/MOSI, checks CRC-16/CCITT-FALSE (`init=0xFFFF`, `poly=0x1021`), shifts out `reply` during `FETCH` (24-byte zero body), and pulses `consume` on valid `FETCH` completion when `reply_valid` was snapshotted at `CS_N` fall.

### `apex_program_store` ([apex_program_store.v](apex_program_store.v))
- **Clock / Reset:** Single `clk`; synchronous active-low reset (`!rst_n || !ena`) invalidates `staged_bytes` and `active_bytes` and clears `reply_valid`/`instruction_valid`.
- **Owned Registers:** `memory[0:511]` (`2 × 256` bytes), `bank`, `transferring`, `writing`, `access_bank`, `staged_bytes`, `active_bytes`, `status`, `tag`, `offset`, `count`, `index`, `result_len`, `data`, `reply_valid`, `restart`, `entry_pc`, `instruction_valid`, `instruction`.
- **Contract:** Writes contiguous chunks to inactive staging bank (`0x1100`), allows `READ` back (`0x1000`/`0x1100`), validates `ACTIVATE` (`0x1000`: exact byte match, `1..128` words, `entry < words`, `quiescent == 1`) to atomically swap `bank` and pulse `restart`, and serves 1-cycle synchronous `fetch` reads (`instruction_valid`, `instruction`).

### `apex_loader` ([apex_loader.v](apex_loader.v))
- **Role:** Standalone integration wrapper connecting `apex_spi_frame` and `apex_program_store` for [test/loader.f](../../test/loader.f). (`tt_um_apex` instantiates `apex_spi_frame` and `apex_program_store` directly alongside `apex_core`.)

## Unit & Loader Verification
- `test/unit/tb_apex_spi_frame.v` — checks valid commands, CRC/short/overlong `bad_frame`, `FETCH` reply + `consume`, empty `FETCH`, and `ready == 0` gating.
- `test/unit/tb_apex_program_store.v` — checks active write rejection, contiguous staging, readback, `ACTIVATE` length/entry/`quiescent` validation, and isolated concurrent active fetch during staging.
- `test/tb_apex_loader.v` — integrated standalone loader bench (41 reply checks, 204,689 protected fetch cycles, 2 bank switches).
