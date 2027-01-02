# event_controller

Sticky event capture, optional masked host IRQ generation, and temporary GPIO pin-lease monitoring.

## Modules

### `apex_event_ctrl` ([apex_event_ctrl.v](apex_event_ctrl.v))
- **Type:** Sequential + combinational `irq`.
- **Clock / Reset:** Single `clk`; synchronous `reset` clears `events <= 0`, `irq_mask <= 0`, `irq_pin <= APEX_GPIO_NONE` (31). `restart` (bank switch) clears `events <= 0` while preserving `irq_mask` and `irq_pin`.
- **Owned Registers:** Sole writer of `events[15:0]`, `irq_mask[15:0]`, and `irq_pin[4:0]`.
- **Operation:**
  - `irq = |(events & irq_mask)` (combinational).
  - Bits `0..4`: context `0..4` clean `HALT` completion; bits `5..9`: context `0..4` trap or host `ABORT` fault; bits `10..15`: software events (`SIGNAL`/`ACK`, where simultaneous set wins over clear).
  - Host writes `irq_pin`/`irq_mask` via `do_irq_cfg` (`0x0F04`) and clears masked bits via `do_evt_clr` (`0x0F08`).

### `apex_monitor` ([apex_monitor.v](apex_event_ctrl/../apex_monitor.v))
- **Type:** Sequential + combinational diagnostic mux.
- **Clock / Reset:** Single `clk`; synchronous `reset` clears `monitor_left <= 0`, `monitor_pin <= APEX_GPIO_NONE`, `monitor_src <= 0`.
- **Owned Registers:** Sole writer of `monitor_left[15:0]`, `monitor_pin[4:0]`, and `monitor_src[4:0]`.
- **Operation:**
  - Armed on valid `MONITOR pin, src` (`issue && !trap`) with duration `acc_low16` clocks (`1..65535`).
  - Decrements `monitor_left` by 1 each clock while active; cancelled immediately on `do_abort` (`0x0F0C = 0xA5`).
  - `monitor_out` samples `monitor_bus[monitor_src]` (`0..4` running, `5..9` timed busy, `10` `irq`, `11..26` `events[0..15]`). `monitor_pin_report` returns `APEX_GPIO_NONE` (31) when idle.

## Unit Verification
- `test/unit/tb_apex_event_ctrl.v` — checks reset, `do_irq_cfg`, `HALT` event bit, `SIGNAL`/`ACK` IRQ assertion/deassertion, `do_abort` fault bits, `do_evt_clr`, and `restart` preservation.
- `test/unit/tb_apex_monitor.v` — checks `MONITOR` arming, live `monitor_out` muxing, exact cycle countdown, `monitor_pin_report`, and `do_abort` cancellation.
