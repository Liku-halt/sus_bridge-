# top

Tiny Tapeout top-level pad integration ([tt_um_apex.v](tt_um_apex.v)).

## `tt_um_apex` Contract

- **Ports:** Standard Tiny Tapeout interface `(ui_in[7:0], uo_out[7:0], uio_in[7:0], uio_out[7:0], uio_oe[7:0], ena, clk, rst_n)`.
- **Clock & Reset:** Single supplied `clk`; synchronous active-low enable/reset (`enabled = rst_n && ena`). When `!enabled`, `uo_out`, `uio_out`, and `uio_oe` are forced `0`, and `sync_a`/`sync_b` clear to `0`.
- **Pad Ownership:**
  - `ui_in[0]` SCK, `ui_in[1]` MOSI, `ui_in[2]` CS_N -> `apex_spi_frame` (`spi`).
  - `uo_out[0]` MISO <- `spi.miso`.
  - `uio[7:0]` (`G0..G7`): bidirectional pads (`uio_out`, dynamic `uio_oe`, `uio_in`).
  - `uo_out[7:1]` (`G8..G14`): dedicated output pads.
  - `ui_in[7:3]` (`G15..G19`): dedicated input pads.
- **2-FF Input Synchronizers:** `sync_a`/`sync_b` (`(* async_reg = "true" *)`, 13 bits) synchronize `{ui_in[7:3], uio_in}` before feeding `apex_core.pins`.
- **Command Routing & Reply Mux:** Routes `ACTIVATE` and `IMEM` (`0x1000`/`0x1100`) `READ`/`WRITE` to `apex_program_store` (`imem`), and all other host requests to `apex_core` (`core`). Holds `spi.ready = loader_ready && !core_valid` so one pending reply is served cleanly without overwriting.

See [test/rtl.f](../../test/rtl.f) and [version 3.0/PROTOCOLS.md](../../version%203.0/PROTOCOLS.md). Keep `CS_N` high through reset and for at least 8 `clk` cycles after `rst_n && ena` asserts.
