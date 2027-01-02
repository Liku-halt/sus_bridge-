# gpio

Shared 20-GPIO pool allocation, conflict detection, modular read/write port drivers, and registered pad output/OE control.

## Modules

### `apex_gpio_alloc` ([apex_gpio_alloc.v](apex_gpio_alloc.v))
- **Type:** Combinational.
- **Role:** Builds per-context 15-bit output masks `outputs_flat` (over `G0..G14` only; `G15..G19` never appear in output masks), tracks live `occupied[14:0]`, and detects launch/forward overlap (`conflict`), monitor pin overlap (`mon_conflict`), and IRQ pin overlap (`irq_conflict`).

### `apex_gpio_port_driver` ([apex_gpio_port_driver.v](apex_gpio_port_driver.v))
- **Type:** Combinational read/write port driver.
- **Read Port Mapping (`samples_flat`):** Maps physical `pins[19:0]` via configured per-context port indices (`tx_pin_flat`, `side_pin_flat`, `sense_pin_flat`, `trigger_pin_flat`) to 4-bit `samples_flat[ctx*4 +: 4]` (`{GO, SENSE, SIDE, DATA}`), forcing `0` for `GPIO_NONE` (31) or output-only `G8..G14`.
- **Write & Dynamic OE Mapping:** Computes `next_gpio[14:0]` and `next_oe[7:0]` from `drive_flat`, `oe_flat`, `cs_asserted`, `idle_value`, `monitor_claim`/`monitor_out`, and `irq_claim`/`irq`:
  - `G0..G7` (`uio_oe[7:0]`): dynamically switched per cycle by decoder direct pin ops (`LOW`, `HIGH`, `FLOAT`, `DRAIN`, `ODBIT`, `CSLOW`, `CSHIGH`), local `apex_wave` FSMs, `MONITOR`, and `IRQ`.
  - `G8..G14` (`uo_out[7:1]`): dedicated output-only pads; retain `idle_value` between jobs until reassigned, reset, or aborted.
  - `G15..G19` (`ui_in[7:3]`): dedicated input-only pads; never driven (`next_gpio` is 15 bits, `next_oe` is 8 bits).

### `apex_gpio_router` ([apex_gpio_router.v](apex_gpio_router.v))
- **Type:** Structural + sequential.
- **Instantiates:** `apex_gpio_alloc` (`u_alloc`) and `apex_gpio_port_driver` (`u_driver`).
- **Owned Registers:** Sole writer of `gpio[14:0]`, `gpio_oe[7:0]`, and `idle_value[14:0]`.
- **Reset / Abort / Halt Ownership:** `reset` and `do_abort` synchronously clear `gpio`, `gpio_oe`, and `idle_value` to `0` on that clock edge. Normal `HALT` updates `idle_value` only for the retiring context's `outputs[id]` (preserving `G8..G14` idle polarity) while `G0..G7` release `gpio_oe` when `running[id]` clears.

## Unit Verification
- `test/unit/tb_apex_gpio.v` — instantiates and self-checks `apex_gpio_alloc`, `apex_gpio_port_driver`, and `apex_gpio_router` individually (occupancy, conflicts, read/write port mapping, dynamic `gpio_oe` toggling, `idle_value` retention on `HALT`, and synchronous clear on `do_abort`).
