# APEX V3.0 Macro Programming Manual

**Toolchain:** [`tools/apex_asm.py`](../tools/apex_asm.py) · **ISA Definition:** [`apex_isa.json`](../apex_isa.json) / [ISA.md](ISA.md) · **Libraries:** `programs/lib/*.inc` · **Examples:** `programs/examples/*.asm`

---

## 1. Assembler Overview & CLI (`tools/apex_asm.py`)

`tools/apex_asm.py` compiles APEX assembly and macro source into 16-bit hardware instructions strictly matching the **58 binary instruction forms** defined in `apex_isa.json`. Only the Python 3 standard library is required.

### CLI Usage
```powershell
python tools/apex_asm.py <source.asm> -o <output> [--hex] [--list <listing.lst>] [-I <include_dir>]
```
- **`-o <output>`**: Writes little-endian 16-bit binary words (`.bin`) by default, or one 4-digit uppercase hexadecimal word per line (`.hex`) when `--hex` is passed (for Verilog `$readmemh`).
- **`--list <file>`**: Generates a full assembly listing with per-word `Addr | Binary | Hex | Source | Expanded | Original`, `IMEM Utilization: X / 128 words`, `Remaining: (128 - X) words`, and `Labels` / `Equates` / `Ports` tables.
- **`-I <dir>`**: Adds an extra `.include` search directory (repeatable).

### Program Limits & Static Checks
1. **IMEM Limit (`1..128` words):** Programs must produce between `1` and `128` words (`APEX_IMEM_WORDS = 128`). Empty programs or programs exceeding `128` words fail assembly with a diagnostic error.
2. **Monotonic `.org`:** `.org <expr>` accepts word addresses `0..127` that are greater than or equal to the current word count; gaps are zero-padded with `HALT` (`0x0000`). Backward `.org` is rejected.
3. **Single-Level Hardware Return Link:** Hardware provides a single return link register (`link`, `linked`) per context. The assembler performs static reachability traversal from every `CALL target` across sequential fallthrough, `JMP`, conditional branches (`JZ`, `JNZ`, `MORE`, `END`, `JERR`), and `LOOP` (stopping paths at `RET`, `HALT`, `FAIL`, `FORWARD`). Any `CALL` at word address `127` or any `CALL` reachable inside a subroutine is rejected at assembly time.
4. **Source-Line Error Reporting:** All syntax, expression, macro, include, port-direction, range, and return-link errors raise `ValueError` formatted with `file:line` and active `[macro stack: ...]` tracebacks.

---

## 2. Assembler Syntax & Directives

- **Comments:** `#` or `;` outside string literals starts a line comment.
- **Labels:** `name:` defines a label at the current word address (case-insensitive; stored uppercase). Forward references in branches (`JMP`, `JZ`, `JNZ`, `MORE`, `END`, `JERR`, `CALL`, `LOOP`) and `.equ`/`.org` expressions are resolved in pass 2. Duplicate labels or labels colliding with `.equ`/`.port` names are rejected.
- **Two-Pass Safe AST Expressions:** All numeric operands, `.org` targets, and `.equ` right-hand sides are parsed via Python `ast` and evaluated safely with `+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `&`, `|`, `^`, unary `+`/`-`/`~`, parentheses, decimal / `0x` / `0b` integer literals, and defined symbols. Commas split operands at top-level parentheses so spaces inside expressions (e.g., `LDI BASE + 1`) work cleanly.

### `.equ` — Symbolic Constants
```asm
.equ NAME, EXPR
.equ NAME = EXPR
.equ NAME EXPR
```
Defines an integer constant `NAME`. Cannot shadow reserved hardware mnemonics, directives, predefined macros, or built-in constants (`G0..G19`, `GPIO_NONE`, `DATA`/`SIDE`/`SENSE`/`GO`, `SCRATCH0..3`/`BUSY`/`EVENTS`/`ERROR`/`CURSOR`/`SENSE`/`TAG`, `UART`/`SPI0..3`..., `IN`/`OUT`/`BIDIR`).

### `.port` — Physical GPIO Port Bindings & Direction Validation
```asm
.port NAME, PIN [, DIR]
```
Binds symbolic name `NAME` to physical GPIO index `PIN` (`0..19` or `31` / `GPIO_NONE`), optionally validating physical direction `DIR`:
- `BIDIR`: allowed only on `G0..G7` (`0..7`).
- `OUT`: allowed only on `G0..G14` (`0..14`).
- `IN`: allowed only on `G0..G7` or `G15..G19` (`0..7`, `15..19`).

**Important Distinction — Physical Pins vs. 2-Bit Hardware Roles:**
Physical GPIO numbers (`G0..G19`, `GPIO_NONE`, or `.port` names) represent pad indices used in host profile configuration (`0x3x00`, `0x3x0C`) and `MONITOR pin, src`. Hardware `PIN` instructions (`LOW`, `HIGH`, `FLOAT`, `DRAIN`, `SAMPLE`, `WAIT0`, `WAIT1`) and `PORT_*` macros take a **2-bit per-context ISA role** (`DATA=0`, `SIDE=1`, `SENSE=2`, `GO=3`). Passing a physical pin or `.port` symbol where a 2-bit role is expected (e.g. `LOW G0` or `PORT_HIGH UART_TX`) is explicitly rejected by the assembler.

### `.include` — File Inclusion
```asm
.include "path/to/file.inc"
```
Preserves path case and resolves relative paths in order:
1. Directory of the current source file
2. Directories supplied via `-I`
3. `<repo_root>/programs/`
4. `<repo_root>/programs/lib/`

Missing files and circular `.include` chains are rejected with the full include stack.

### `.macro` / `.endm` — Parameterized Macros & Local Labels
```asm
.macro NAME [p1, p2=default, ...]
    ...
.endm
```
- **Invocation:** Positional arguments (`MY_MACRO 10, 20`) and keyword arguments (`MY_MACRO p2=20, p1=10`) are supported; defaults fill omitted trailing parameters. Arity mismatches, duplicate parameter names, and non-default parameters after default parameters are rejected.
- **Parameter Substitution:** Case-insensitive bare identifier token matching on word boundaries outside quotes/comments, plus explicit `\param` form.
- **Local Labels (`@@label`):** Labels prefixed with `@@` inside a macro body are mangled uniquely per expansion instance (`__M<id>_<LABEL>`), allowing nested and repeated macro calls without label collisions. Using `@@` outside `.macro`/`.endm` is rejected.
- **Nesting & Recursion Protection:** Macros may invoke other macros up to `MAX_MACRO_DEPTH = 32`. Exceeding depth `32` (including direct or mutual recursion) raises a `ValueError` showing the macro call stack.

---

## 3. Predefined Macro-Coded Instructions & Port Drivers

Built-in assembler shorthands expand directly (1:1) to the existing 58 hardware instructions:

### Core Shorthands
| Macro Form | Expanded Hardware Instruction | Word Effect |
|---|---|---|
| `CLR` | `LDI 0` | `0x1000` (`ACC = 0`) |
| `INC` | `ADD 1` | `0x2001` (`ACC += 1`) |
| `DEC` | `SUB 1` | `0x2101` (`ACC -= 1`) |
| `NOT` | `XOR 255` | `0x24FF` (`ACC ^= 0xFF`) |
| `CMP imm` | `EQ imm` | `0x27ii` (`ACC = (ACC == imm)`) |
| `SAVE r` | `ST r` | `0x310r` (`SCRATCH[r] = ACC`, `r=0..3`) |
| `LOAD r` | `LD r` | `0x300r` (`ACC = reg[r]`, `r=0..9`) |
| `BSET_EVT b` | `SIGNAL b` | `0x800b` (`EVENTS[b] = 1`, `b=0..15`) |
| `BCLR_EVT b` | `ACK b` | `0x810b` (`EVENTS[b] = 0`, `b=0..15`) |

### Port Drivers (2-bit Role Operands)
| Macro Form | Expanded Hardware Instruction | Notes |
|---|---|---|
| `PORT_LOW role` | `LOW role` | Push-pull `0` (`role` = `DATA` or `SIDE`) |
| `PORT_HIGH role` | `HIGH role` | Push-pull `1` (`role` = `DATA` or `SIDE`) |
| `PORT_FLOAT role` | `FLOAT role` | Release open-drain OE (`G0..G7`, `DATA`/`SIDE`) |
| `PORT_DRAIN role` | `DRAIN role` | Pull open-drain low (`G0..G7`, `DATA`/`SIDE`) |
| `PORT_READ role` | `SAMPLE role` | Sample `DATA`, `SIDE`, or `SENSE` into `ACC` |
| `PORT_WAIT0 role` | `WAIT0 role` | Wait for `0` on `DATA`/`SIDE`/`SENSE`/`GO` |
| `PORT_WAIT1 role` | `WAIT1 role` | Wait for `1` on `DATA`/`SIDE`/`SENSE`/`GO` |
| `PORT_WRITE role, val` | `LOW role` (`val=0`) / `HIGH role` (`val=1`) | Rejects any `val` outside `{0, 1}` |
| `PORT_OD_WRITE_BIT` | `ODBIT` | Open-drain TX `ACC[7]` on `DATA`, `ACC <<= 1` (`G0..G7`) |
| `PORT_OD_READ_BIT` | `INBIT` | Sample `DATA` into `ACC[0]`, `ACC <<= 1` (`G0..G7`) |
| `PORT_CS_ASSERT` | `CSLOW` | Pull open-drain `CS` (`G0..G7`) low |
| `PORT_CS_RELEASE` | `CSHIGH` | Release open-drain `CS` (`G0..G7`) |

### Wave Mode Aliases
`WAVE_UART` (`WAVE UART`), `WAVE_SPI0` (`WAVE SPI0`), `WAVE_SPI1` (`WAVE SPI1`), `WAVE_SPI2` (`WAVE SPI2`), `WAVE_SPI3` (`WAVE SPI3`), `WAVE_RX` (`WAVE RX`), `WAVE_PWM8` (`WAVE PWM8`), `WAVE_PWM16` (`WAVE PWM16`), `WAVE_MANCH` (`WAVE MANCHESTER`), `WAVE_PAIR` (`WAVE PAIR`), `WAVE_SYNC` (`WAVE SYNC`).

---

## 4. Protocol Macro Libraries (`programs/lib/*.inc`)

### 4.1 `programs/lib/apex_core_macros.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `CLEAR_ACC` | None | None | Writes `ACC = 0` (`8b` lane / `32b` scalar) | 1 instruction (`2` clocks per issue) | Cannot trap |
| `LOAD_U16_BE` | None | None | **Scalar only:** reads 2 slot bytes into `ACC[15:0]` (`GET; NEXT; PACK`); `CURSOR += 1` | 3 instructions | Traps `0xFD` on lanes `0..3` or `<2` unread bytes |
| `LOAD_U16_IMM` | `imm16` (`0..65535`) | None | **Scalar only** for full 16b (`LDI; SHL 8; OR`) | 3 instructions | Assembler validates expression |
| `PACK_U32_SCRATCH` | `scratch_reg=SCRATCH0` | None | **Scalar only:** packs 4 BE bytes (`GET; NEXT; PACK...`), `ST scratch_reg`, `CURSOR += 3` | 8 instructions | Traps `0xFD` on lanes `0..3`, `<4` bytes, or `reg > 3` |
| `FOREACH_PACKET_BYTE` | `body_op` | Depends on `body_op` | Iterates `GET; body_op; NEXT; MORE`, advancing `CURSOR` to end | Branch overhead between bytes | `GET` traps `0xFD` if entered past `job_size` |
| `CALL_SAFE` | `target_lbl` | None | Sets single-level `LINK = PC+1`, jumps to `target_lbl` | 1 instruction | Static check rejects nested `CALL` / PC `127`; runtime trap `0xFD` if `linked` |

### 4.2 `programs/lib/apex_gpio_macros.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `PIN_SET_HIGH` | `pin_role=DATA` | `DATA`/`SIDE` on `G0..G14` | Drives `OE=1, DRIVE=1` | 1-clock output registration | Traps `0xFD` on `SENSE`/`GO` or `G15..G19`/`31` |
| `PIN_SET_LOW` | `pin_role=DATA` | `DATA`/`SIDE` on `G0..G14` | Drives `OE=1, DRIVE=0` | 1-clock output registration | Traps `0xFD` on `SENSE`/`GO` or `G15..G19`/`31` |
| `PIN_OD_DRAIN` | `pin_role=DATA` | `DATA`/`SIDE` on `G0..G7` (`BIDIR`) | Drives `OE=1, DRIVE=0` | Zero-contention `DRAIN`/`FLOAT` edge; external pull-up sets rise | Traps `0xFD` on `G8..G19`/`31` |
| `PIN_OD_FLOAT` | `pin_role=DATA` | `DATA`/`SIDE` on `G0..G7` (`BIDIR`) | Releases `OE=0` | 2-FF input sync latency before `SAMPLE`/`WAIT` | Traps `0xFD` on `G8..G19`/`31` |
| `PIN_SAMPLE` | `pin_role=SENSE` | `DATA`/`SIDE`/`SENSE` on `G0..G7` or `G15..G19` | Overwrites `ACC` with `0` or `1` | Reflects 2-FF synced input | Traps `0xFD` on `GO` or `G8..G14`/`31` |
| `PIN_SAMPLE_WAIT0` | `pin_role=SENSE`, `timeout_lbl=@@done` | Readable `G0..G7` or `G15..G19` | Clears `ERROR`; sets `ERROR=1` on timeout | `timeout=0` waits forever; wakeup aligns eligibility | `JERR timeout_lbl`; traps `0xFD` on non-readable |
| `PIN_SAMPLE_WAIT1` | `pin_role=SENSE`, `timeout_lbl=@@done` | Readable `G0..G7` or `G15..G19` | Clears `ERROR`; sets `ERROR=1` on timeout | `timeout=0` waits forever; 2-FF sync + RR | `JERR timeout_lbl`; traps `0xFD` on non-readable |
| `PIN_CS_LOW` | None | `CS` (`0x3x0C`) on `G0..G7` (`!= DATA/SIDE`) | Sets `cs_asserted=1` (`OE=1, DRIVE=0`) | Add `DELAY` before SPI if CS setup needed | Traps `0xFD` if `CS >= 8` |
| `PIN_CS_HIGH` | None | `CS` (`0x3x0C`) on `G0..G7` | Clears `cs_asserted=0` (`OE=0`) | Add `DELAY` after SPI before release if hold needed | Traps `0xFD` if `CS >= 8` |

### 4.3 `programs/lib/apex_uart.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `UART_TX_INIT` | `tx_role=DATA` | `DATA`/`SIDE` on `G0..G14` | Drives mark (`1`) idle | Issue before first `WAVE_UART` | Traps `0xFD` on `G15..G19`/`31` |
| `UART_TX_BYTE` | None | `DATA` on `G0..G14`; `period >= 8` | Reads `ACC[7:0]`, clears `ERROR` | `10 * period` clocks per 8N1 frame | Traps `0xFD` if `period < 8` or `DATA` invalid |
| `UART_TX_PACKET` | None | `DATA` on `G0..G14`; `period >= 8` | Streams `GET..NEXT..MORE`, advances `CURSOR` | Inter-byte stop-to-start gap includes branch overhead | Traps `0xFD` if OOB or invalid profile |
| `UART_RX_BYTE` | `err_lbl=@@rx_ok` | `SENSE` on `G0..G7` or `G15..G19`; `period >= 8` | Clears `ERROR`; writes `ACC[7:0]` on valid stop; sets `ERROR=1` on fail | Start detected through 2-FF sync; samples at `period/2 + k*period` | `JERR err_lbl` on timeout/false-start/bad-stop; traps `0xFD` if invalid |
| `UART_RX_PACKET` | `err_lbl=@@rx_pkt_fail` | `SENSE` on `G0..G7` or `G15..G19`; `period >= 8` | Writes received bytes in place via `PUT`, advances `CURSOR` | Sender needs `>= ~12` clocks + RR latency between frames | `JERR err_lbl`; `PUT` traps `0xFD` in multi-reader broadcast |

### 4.4 `programs/lib/apex_spi.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `SPI_IDLE_CPOL0` | None | `SIDE` (SCK) on `G0..G14` | Drives `SIDE=0` (modes `0, 1`) | Call prior to `CSLOW` | Traps `0xFD` if `SIDE >= 15` |
| `SPI_IDLE_CPOL1` | None | `SIDE` (SCK) on `G0..G14` | Drives `SIDE=1` (modes `2, 3`) | Call prior to `CSLOW` | Traps `0xFD` if `SIDE >= 15` |
| `SPI_XFER_BYTE_MODE` | `spi_mode=0` (`0..3`) | `DATA` (`G0..G14`), `SIDE` (`G0..G14`), `SENSE` (`G0..G7`/`G15..G19`), even `period >= 8` | TX `ACC[7:0]` MSB-first, RX into `ACC[7:0]`, clears `ERROR` | `period/2` per SCK half-cycle | Assembly rejects `spi_mode` outside `0..3`; runtime traps `0xFD` on odd/`<8` period |
| `SPI_XFER_PACKET` | `spi_mode=0`, `cs_delay=16` | Same + `CS` (`0x3x0C`) on `G0..G7` | `CSLOW`, full-duplex `PUT` per byte, `CSHIGH` | `>= cs_delay` CS setup/hold; CS stays low across packet | Traps `0xFD` if `CS >= 8` or broadcast `PUT` |

### 4.5 `programs/lib/apex_i2c.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `I2C_WAIT_BUS_FREE` | `timeout_lbl=i2c_timeout` | `DATA` (SDA), `SIDE` (SCL) on `G0..G7` with pull-ups | Clears `ERROR`; sets `ERROR=1` on timeout | 2-FF sync + `WAIT1` timeout | `JERR timeout_lbl`; traps `0xFD` if not `G0..G7` |
| `I2C_START` | `half_ticks=330` | `DATA`, `SIDE` on `G0..G7` | `DRAIN DATA`, `DRAIN SIDE` | `half_ticks` + fetch/exec latency | Traps `0xFD` if not `G0..G7` |
| `I2C_REP_START` | `half_ticks=330`, `timeout_lbl=i2c_timeout` | `DATA`, `SIDE` on `G0..G7` | `FLOAT SIDE`, `WAIT1 SIDE`, `DRAIN DATA`, `DRAIN SIDE` | Waits for target SCL stretch release | `JERR timeout_lbl` |
| `I2C_STOP` | `half_ticks=330`, `timeout_lbl=i2c_timeout` | `DATA`, `SIDE` on `G0..G7` | Leaves both released (`OE=0`) | `half_ticks` per phase + stretch wait | `JERR timeout_lbl` |
| `I2C_SUBROUTINES` | `half_ticks=330`, `q_high=160`, `q_low=170`, `err_nack=0x21`, `err_timeout=0x22` | `DATA`, `SIDE` on `G0..G7` | Emits `i2c_stop`, `i2c_write_byte`, `i2c_read_byte`, `i2c_clock`, `i2c_nack_failure`, `i2c_timeout` (`CALL`/`RET` subroutines) | Single-level `CALL`/`RET`; `< 100 kHz` @ `66 MHz` with `330` | Target NACK -> STOP + `FAIL err_nack`; stretch timeout -> `FAIL err_timeout` |
| `I2C_READ_REG` | `dev_addr_7bit`, `reg_addr`, `half_ticks=330`, `timeout_lbl=i2c_timeout` | `DATA`, `SIDE` on `G0..G7` (requires `I2C_SUBROUTINES`) | Writes `addr<<1`, `reg`, rep-START, `(addr<<1)\|1`, reads `1..16` bytes via `PUT` (ACK intermediate, NACK last), STOP | Uses single-level `CALL`s | NACK -> `FAIL 0x21`; timeout -> `FAIL 0x22` |

### 4.6 `programs/lib/apex_dshot.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `DSHOT_TX_FRAME` | None | `DATA` (`G0..G14`), `period >= 8`, `0 < high0, high1 < period` | Drives `DATA=0`, transmits 2 slot bytes (`WAVE PAIR`); `CURSOR` unchanged | 16 gap-free pulses (`150/300/600/1200`: `440/220/110/55` ticks @ `66 MHz`) | Traps `0xFD` if `<2` bytes remain or bad profile |
| `DSHOT_TX_PACKET` | None | `DATA` (`G0..G14`), even byte count (`2..16`) | Streams all 2-byte frames (`WAVE PAIR; NEXT; NEXT; MORE`) | Inter-frame gap includes branch overhead | Traps `0xFD` on odd byte count or bad profile |
| `DSHOT_TX_SCALAR_FRAME` | None | `DATA` (`G0..G14`) | **Scalar only:** `GET; NEXT; PACK; WAVE PWM16` | 16 gap-free pulses | Traps `0xFD` on lanes `0..3` or `<2` bytes |

### 4.7 `programs/lib/apex_manchester.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `MANCH_TX_BYTE` | None | `DATA` (`G0..G14`), even `period >= 8` | Sends `ACC[7:0]` MSB-first (`bit` then `!bit`), returns low | Gap-free within byte (`8 * period` clocks) | Traps `0xFD` if `period < 8` or odd |
| `MANCH_TX_PACKET` | None | `DATA` (`G0..G14`), even `period >= 8` | Streams all packet bytes via `GET; WAVE MANCHESTER; NEXT; MORE` | Inter-byte dispatch gap | Traps `0xFD` on bad period/pin or OOB `GET` |

### 4.8 `programs/lib/apex_pwm.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `PWM8_TX_BYTE` | None | `DATA` (`G0..G14`), `0 < high0, high1 < period >= 8` | Sends `ACC[7:0]` MSB-first (`WAVE PWM8`) | 8 gap-free pulses | Traps `0xFD` on bad pin/timing |
| `PWM8_TX_PACKET` | None | `DATA` (`G0..G14`), valid PWM profile | Drives `DATA=0`, streams all slot bytes via `PWM8` | Inter-byte dispatch gap | Traps `0xFD` on bad pin/timing or OOB `GET` |
| `PWM16_TX_WORD` | None | `DATA` (`G0..G14`), valid PWM profile | **Scalar only:** `LOW DATA; GET; NEXT; PACK; WAVE PWM16` | 16 gap-free pulses | Traps `0xFD` on lanes `0..3` or `<2` bytes |
| `PWM16_TX_IMM` | `word16` (`0..65535`) | `DATA` (`G0..G14`), valid PWM profile | **Scalar only:** loads `word16` into `ACC`, `WAVE PWM16` | 16 gap-free pulses | Traps `0xFD` on lanes `0..3` or bad profile |

### 4.9 `programs/lib/apex_sync.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `SYNC_TX_BYTE` | None | Distinct `DATA` (`G0..G14`) per lane; **1** lane owns `SIDE` clock, others `SIDE=GPIO_NONE`; equal even `period >= 8` | Rendezvous + simultaneous MSB-first mode-0 TX (`ACC`/`CURSOR` unchanged) | Exact same starting clock edge; identical `WAVE SYNC` counts required | Traps `0xFD` on bad period/pin; mismatched counts stay parked until `ABORT` |
| `SYNC_TX_PACKET` | None | Same (striped group job with equal byte counts) | `GET; WAVE SYNC; NEXT; MORE` across slice | All peers must execute equal iterations | Same as `SYNC_TX_BYTE` |

### 4.10 `programs/lib/apex_handshake.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `HS_REQ_ACK` | `out_role=DATA`, `in_role=SENSE`, `timeout_lbl=timeout` | `out_role` `G0..G14`; `in_role` `G0..G7`/`G15..G19` | `LOW out -> WAIT1 in -> HIGH out -> WAIT0 in -> LOW out`; clears/sets `ERROR` | 2-FF sync + RR wakeup | `JERR timeout_lbl`; traps `0xFD` on illegal pin |
| `HS_WAIT_GO` | `timeout_lbl=@@go_ready` | `GO` (`0x3x0C`) on `G0..G7` or `G15..G19` | `WAIT1 GO; JERR timeout_lbl` | Aligns eligibility, not cycle-exact issue | `JERR timeout_lbl`; traps `0xFD` if `GO` unreadable |
| `HS_WAIT_GO_LOW` | `timeout_lbl=@@go_low` | `GO` (`0x3x0C`) on `G0..G7` or `G15..G19` | `WAIT0 GO; JERR timeout_lbl` | 2-FF sync + RR wakeup | `JERR timeout_lbl`; traps `0xFD` if `GO` unreadable |

### 4.11 `programs/lib/apex_packet_events.inc`
| Macro | Parameters (Defaults) | Pin Profile | Register / Slot Effects | Timing Limitations | Error Handling |
|---|---|---|---|---|---|
| `PKT_FORWARD` | `lane_mask` (`1..15`) | Target lanes free & pin-conflict-free | **Scalar only:** ends scalar, launches `lane_mask` in broadcast mode with same tag | Target lanes start on next RR turns | Traps `0xFD` on lanes `0..3`, `mask==0`, busy lane, or pin conflict |
| `EVT_WAIT_TRIGGER` | `trig_role=SENSE`, `timeout_lbl=timeout` | `SENSE`/`GO` on `G0..G7` or `G15..G19` | `WAIT1 trig_role; JERR timeout_lbl` | 2-FF sync + RR wakeup | `JERR timeout_lbl`; traps `0xFD` on unreadable |
| `EVT_SIGNAL_DONE` | `evt_bit=10` (`0..15`) | Optional IRQ output (`0x0F04`) | `EVENTS[evt_bit] = 1` (`SIGNAL`) | 1 issue cycle | Assembler rejects `evt_bit > 15` |
| `EVT_CLEAR` | `evt_bit=10` (`0..15`) | None | `EVENTS[evt_bit] = 0` (`ACK`) | 1 issue cycle | Assembler rejects `evt_bit > 15` |
| `MON_LEASE` | `mon_pin`, `mon_src`, `clocks=24` | Free output `G0..G14` | `LDI clocks; MONITOR mon_pin, mon_src` | Exact `clocks` lease; blocks `ACTIVATE` while active | Traps `0xFD` on `clocks==0`, pin/src OOB, active monitor, or conflict |

---

## 5. Seven Example Programs — Source, Expanded Assembly & Machine Code

All 7 examples in `programs/examples/` were assembled with `tools/apex_asm.py --hex --list` and verified functionally in `test/tb_examples.v`.

### 5.1 `01_uart_packet_tx.asm` (`8 / 128` words, `120` remaining)
**User Source:**
```asm
.include "apex_core_macros.inc"
.include "apex_uart.inc"
.include "apex_packet_events.inc"
.port UART_TX, G8, OUT
.equ UART_BAUD_PERIOD, 573
.equ UART_IDLE_TICKS, 40
.equ UART_DONE_EVT, 10
uart_tx_main:
    UART_TX_INIT DATA
    DELAY UART_IDLE_TICKS
    UART_TX_PACKET
    EVT_SIGNAL_DONE UART_DONE_EVT
    HALT
```
**Expanded Assembly & Machine Code (`build/examples/01_uart_packet_tx.lst`):**
| Addr | Hex | Binary | Expanded | Source / Macro Stack |
|---:|---|---|---|---|
| `000` | `5100` | `0101000100000000` | `HIGH DATA` | `apex_uart.inc:31 [UART_TX_INIT@01_uart_packet_tx.asm:19]` |
| `001` | `6028` | `0110000000101000` | `DELAY 40` | `01_uart_packet_tx.asm:20` |
| `002` | `0003` | `0000000000000011` | `GET` | `apex_uart.inc:86 [UART_TX_PACKET@01_uart_packet_tx.asm:21]` |
| `003` | `7000` | `0111000000000000` | `WAVE UART` | `apex_uart.inc:87 [UART_TX_PACKET@01_uart_packet_tx.asm:21]` |
| `004` | `0005` | `0000000000000101` | `NEXT` | `apex_uart.inc:88 [UART_TX_PACKET@01_uart_packet_tx.asm:21]` |
| `005` | `4302` | `0100001100000010` | `MORE 2` | `apex_uart.inc:89 [UART_TX_PACKET@01_uart_packet_tx.asm:21]` |
| `006` | `800A` | `1000000000001010` | `SIGNAL 10` | `apex_packet_events.inc:88 [EVT_SIGNAL_DONE@01_uart_packet_tx.asm:22]` |
| `007` | `0000` | `0000000000000000` | `HALT` | `01_uart_packet_tx.asm:23` |

---

### 5.2 `02_spi_full_duplex.asm` (`11 / 128` words, `117` remaining)
**User Source:**
```asm
.include "apex_gpio_macros.inc"
.include "apex_spi.inc"
.port SPI_MOSI, G10, OUT
.port SPI_SCK,  G11, OUT
.port SPI_MISO, G16, IN
.port SPI_CS_N, G2,  BIDIR
.equ SPI_MODE,       0
.equ CS_GUARD_TICKS, 16
.equ SPI_CLK_PERIOD, 32
spi_main:
    SPI_IDLE_CPOL0
    SPI_XFER_PACKET SPI_MODE, CS_GUARD_TICKS
    HALT
```
**Expanded Assembly & Machine Code (`build/examples/02_spi_full_duplex.lst`):**
| Addr | Hex | Binary | Expanded | Source / Macro Stack |
|---:|---|---|---|---|
| `000` | `5010` | `0101000000010000` | `LOW SIDE` | `apex_spi.inc:29 [SPI_IDLE_CPOL0@02_spi_full_duplex.asm:23]` |
| `001` | `000A` | `0000000000001010` | `CSLOW` | `apex_spi.inc:120 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `002` | `6010` | `0110000000010000` | `DELAY 16` | `apex_spi.inc:121 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `003` | `0003` | `0000000000000011` | `GET` | `apex_spi.inc:123 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `004` | `7100` | `0111000100000000` | `WAVE SPI0` | `apex_spi.inc:87 [...->SPI_XFER_BYTE_MODE@apex_spi.inc:124]` |
| `005` | `0004` | `0000000000000100` | `PUT` | `apex_spi.inc:125 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `006` | `0005` | `0000000000000101` | `NEXT` | `apex_spi.inc:126 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `007` | `4303` | `0100001100000011` | `MORE 3` | `apex_spi.inc:127 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `008` | `6010` | `0110000000010000` | `DELAY 16` | `apex_spi.inc:128 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `009` | `000B` | `0000000000001011` | `CSHIGH` | `apex_spi.inc:129 [SPI_XFER_PACKET@02_spi_full_duplex.asm:24]` |
| `010` | `0000` | `0000000000000000` | `HALT` | `02_spi_full_duplex.asm:25` |

---

### 5.3 `03_i2c_sensor_read.asm` (`86 / 128` words, `42` remaining)
**User Source:**
```asm
.include "apex_i2c.inc"
.port I2C_SDA, G0, BIDIR
.port I2C_SCL, G1, BIDIR
.equ SENSOR_ADDR,    0x48
.equ SENSOR_REG,     0x0F
.equ I2C_HALF_TICKS, 330
.equ I2C_Q_HIGH,     160
.equ I2C_Q_LOW,      170
.equ ERR_I2C_NACK,   0x21
.equ ERR_I2C_TMO,    0x22
i2c_read_main:
    I2C_READ_REG SENSOR_ADDR, SENSOR_REG, I2C_HALF_TICKS, i2c_timeout
    HALT
    I2C_SUBROUTINES I2C_HALF_TICKS, I2C_Q_HIGH, I2C_Q_LOW, ERR_I2C_NACK, ERR_I2C_TMO
```
**Expanded Assembly & Machine Code Summary (`build/examples/03_i2c_sensor_read.lst`):**
- **Main Routine (`000..034`, 35 words):**
  - `000..003`: `5610 4555 5600 4555` (`WAIT1 SIDE; JERR 85; WAIT1 DATA; JERR 85` — `I2C_WAIT_BUS_FREE`)
  - `004..007`: `614A 5300 614A 5310` (`DELAY 330; DRAIN DATA; DELAY 330; DRAIN SIDE` — `I2C_START`)
  - `008..011`: `1090 462D 100F 462D` (`LDI 144; CALL 45; LDI 15; CALL 45` — write `0x90` + reg `0x0F`)
  - `012..019`: `614A 5210 5610 4555 614A 5300 614A 5310` (`I2C_REP_START` with SCL stretch wait)
  - `020..021`: `1091 462D` (`LDI 145; CALL 45` — write `0x91` read address)
  - `022..031`: `4641 0004 0005 431C 464D 4020 5300 464D 5200 4016` (`CALL 65 (i2c_read_byte); PUT; NEXT; MORE 28; CALL 77 (i2c_clock); JMP 32; DRAIN DATA; CALL 77; FLOAT DATA; JMP 22`)
  - `032..034`: `1000 4623 0000` (`LDI 0; CALL 35 (i2c_stop); HALT`)
- **Reusable Subroutines (`035..085`, 51 words from `I2C_SUBROUTINES`):**
  - `035..044` (`i2c_stop`): `5300 614A 5210 5610 4555 614A 5200 614A 4254 0002`
  - `045..064` (`i2c_write_byte`): `B008 000C 614A 5210 5610 4555 614A 5310 C02E 5200 614A 5210 5610 4555 60A0 5400 60AA 5310 4223 0002`
  - `065..076` (`i2c_read_byte`): `1000 B008 614A 5210 5610 4555 60A0 000D 60AA 5310 C043 0002`
  - `077..083` (`i2c_clock`): `614A 5210 5610 4555 614A 5310 0002`
  - `084..085` (`i2c_nack_failure` / `i2c_timeout`): `D021` (`FAIL 33`), `D022` (`FAIL 34`).

---

### 5.4 `04_dshot_tx.asm` (`6 / 128` words, `122` remaining)
**User Source:**
```asm
.include "apex_dshot.inc"
.port DSHOT_TX, G8, OUT
.equ DSHOT600_PERIOD,  110
.equ DSHOT600_ZERO_HI, 41
.equ DSHOT600_ONE_HI,  83
dshot_tx_main:
    DSHOT_TX_PACKET
    HALT
```
**Expanded Assembly & Machine Code (`build/examples/04_dshot_tx.lst`):**
| Addr | Hex | Binary | Expanded | Source / Macro Stack |
|---:|---|---|---|---|
| `000` | `5000` | `0101000000000000` | `LOW DATA` | `apex_dshot.inc:71 [DSHOT_TX_PACKET@04_dshot_tx.asm:25]` |
| `001` | `7600` | `0111011000000000` | `WAVE PAIR` | `apex_dshot.inc:73 [DSHOT_TX_PACKET@04_dshot_tx.asm:25]` |
| `002` | `0005` | `0000000000000101` | `NEXT` | `apex_dshot.inc:74 [DSHOT_TX_PACKET@04_dshot_tx.asm:25]` |
| `003` | `0005` | `0000000000000101` | `NEXT` | `apex_dshot.inc:75 [DSHOT_TX_PACKET@04_dshot_tx.asm:25]` |
| `004` | `4301` | `0100001100000001` | `MORE 1` | `apex_dshot.inc:76 [DSHOT_TX_PACKET@04_dshot_tx.asm:25]` |
| `005` | `0000` | `0000000000000000` | `HALT` | `04_dshot_tx.asm:26` |

---

### 5.5 `05_manchester_tx.asm` (`5 / 128` words, `123` remaining)
**User Source:**
```asm
.include "apex_manchester.inc"
.port MANCH_TX, G12, OUT
.equ MANCH_PERIOD, 132
manch_tx_main:
    MANCH_TX_PACKET
    HALT
```
**Expanded Assembly & Machine Code (`build/examples/05_manchester_tx.lst`):**
| Addr | Hex | Binary | Expanded | Source / Macro Stack |
|---:|---|---|---|---|
| `000` | `0003` | `0000000000000011` | `GET` | `apex_manchester.inc:61 [MANCH_TX_PACKET@05_manchester_tx.asm:18]` |
| `001` | `7500` | `0111010100000000` | `WAVE MANCHESTER` | `apex_manchester.inc:62 [MANCH_TX_PACKET@05_manchester_tx.asm:18]` |
| `002` | `0005` | `0000000000000101` | `NEXT` | `apex_manchester.inc:63 [MANCH_TX_PACKET@05_manchester_tx.asm:18]` |
| `003` | `4300` | `0100001100000000` | `MORE 0` | `apex_manchester.inc:64 [MANCH_TX_PACKET@05_manchester_tx.asm:18]` |
| `004` | `0000` | `0000000000000000` | `HALT` | `05_manchester_tx.asm:19` |

---

### 5.6 `06_parallel_four_lanes_scalar.asm` (`128 / 128` words, `0` remaining)
**User Source (abbreviated ports/equates; full source in `programs/examples/06_parallel_four_lanes_scalar.asm`):**
```asm
uart_entry:
    UART_TX_INIT DATA
    HS_WAIT_GO
    UART_TX_PACKET
    HALT
.org 8
spi_entry:
    SPI_IDLE_CPOL0
    HS_WAIT_GO
    SPI_XFER_PACKET 0, SPI_CS_DELAY
    HALT
.org 24
scalar_entry:
    HS_WAIT_GO
    PACK_U32_SCRATCH SCRATCH0
    REWIND
    MANCH_TX_PACKET
    HALT
.org 40
i2c_entry:
    HS_WAIT_GO
    I2C_READ_REG I2C_ADDR_7BIT, I2C_REG_ADDR, I2C_HALF_TICKS, i2c_timeout
    HALT
    I2C_SUBROUTINES I2C_HALF_TICKS, 160, 170, 0x21, 0x22
```
**Expanded Assembly & Machine Code (`build/examples/06_parallel_four_lanes_scalar.lst`):**
- **`000..007` (`UART_ENTRY`, Lanes 0 & 1):** `5100` (`HIGH DATA`), `5630` (`WAIT1 GO`), `4503` (`JERR 3`), `0003` (`GET`), `7000` (`WAVE UART`), `0005` (`NEXT`), `4303` (`MORE 3`), `0000` (`HALT`).
- **`008..020` (`SPI_ENTRY`, Lane 2, `.org 8`):** `5010` (`LOW SIDE`), `5630` (`WAIT1 GO`), `450B` (`JERR 11`), `000A` (`CSLOW`), `6010` (`DELAY 16`), `0003` (`GET`), `7100` (`WAVE SPI0`), `0004` (`PUT`), `0005` (`NEXT`), `430D` (`MORE 13`), `6010` (`DELAY 16`), `000B` (`CSHIGH`), `0000` (`HALT`), padded `021..023` (`0000`).
- **`024..039` (`SCALAR_ENTRY`, Scalar 4, `.org 24`):** `5630` (`WAIT1 GO`), `451A` (`JERR 26`), `0003 0005 0009 0005 0009 0005 0009 3100` (`PACK_U32_SCRATCH SCRATCH0`), `0006` (`REWIND`), `0003 7500 0005 4323` (`MANCH_TX_PACKET`), `0000` (`HALT`).
- **`040..127` (`I2C_ENTRY`, Lane 3, `.org 40`):** `5630 452A` (`HS_WAIT_GO`), `042..076` (`I2C_READ_REG` + `HALT`), `077..127` (`I2C_SUBROUTINES`: `I2C_STOP=77`, `I2C_WRITE_BYTE=87`, `I2C_READ_BYTE=107`, `I2C_CLOCK=119`, `I2C_NACK_FAILURE=126`, `I2C_TIMEOUT=127`).

---

### 5.7 `07_peripheral_forwarding.asm` (`24 / 128` words, `104` remaining)
**User Source:**
```asm
.include "apex_core_macros.inc"
.include "apex_uart.inc"
.include "apex_packet_events.inc"
.port RX_IN,  G15, IN
.port TX_OUT, G8,  OUT
.equ FWD_LANE0_MASK, 1
.equ TAG_OFFSET,     1
.equ RX_ERR_CODE,    0x31
.equ FWD_DONE_EVT,   10
.equ UART_IDLE_HOLD, 40
scalar_rx_fwd:
rx_fwd_loop:
    UART_RX_BYTE rx_fail
    ADD TAG_OFFSET
    PUT
    NEXT
    MORE rx_fwd_loop
    PKT_FORWARD FWD_LANE0_MASK
rx_fail:
    FAIL RX_ERR_CODE
.org 16
lane0_uart_tx:
    UART_TX_INIT DATA
    DELAY UART_IDLE_HOLD
    UART_TX_PACKET
    EVT_SIGNAL_DONE FWD_DONE_EVT
    HALT
```
**Expanded Assembly & Machine Code (`build/examples/07_peripheral_forwarding.lst`):**
| Addr | Hex | Binary | Expanded | Source / Macro Stack |
|---:|---|---|---|---|
| `000` | `7300` | `0111001100000000` | `WAVE RX` | `apex_uart.inc:119 [UART_RX_BYTE@07_peripheral_forwarding.asm:29]` |
| `001` | `4507` | `0100010100000111` | `JERR 7` | `apex_uart.inc:120 [UART_RX_BYTE@07_peripheral_forwarding.asm:29]` |
| `002` | `2001` | `0010000000000001` | `ADD 1` | `07_peripheral_forwarding.asm:30` |
| `003` | `0004` | `0000000000000100` | `PUT` | `07_peripheral_forwarding.asm:31` |
| `004` | `0005` | `0000000000000101` | `NEXT` | `07_peripheral_forwarding.asm:32` |
| `005` | `4300` | `0100001100000000` | `MORE 0` | `07_peripheral_forwarding.asm:33` |
| `006` | `A001` | `1010000000000001` | `FORWARD 1` | `apex_packet_events.inc:37 [PKT_FORWARD@07_peripheral_forwarding.asm:34]` |
| `007` | `D031` | `1101000000110001` | `FAIL 49` | `07_peripheral_forwarding.asm:36` |
| `008..015` | `0000` | `0000000000000000` | `HALT` (pad) | `.org 16` |
| `016` | `5100` | `0101000100000000` | `HIGH DATA` | `apex_uart.inc:31 [UART_TX_INIT@07_peripheral_forwarding.asm:40]` |
| `017` | `6028` | `0110000000101000` | `DELAY 40` | `07_peripheral_forwarding.asm:41` |
| `018` | `0003` | `0000000000000011` | `GET` | `apex_uart.inc:86 [UART_TX_PACKET@07_peripheral_forwarding.asm:42]` |
| `019` | `7000` | `0111000000000000` | `WAVE UART` | `apex_uart.inc:87 [UART_TX_PACKET@07_peripheral_forwarding.asm:42]` |
| `020` | `0005` | `0000000000000101` | `NEXT` | `apex_uart.inc:88 [UART_TX_PACKET@07_peripheral_forwarding.asm:42]` |
| `021` | `4312` | `0100001100010010` | `MORE 18` | `apex_uart.inc:89 [UART_TX_PACKET@07_peripheral_forwarding.asm:42]` |
| `022` | `800A` | `1000000000001010` | `SIGNAL 10` | `apex_packet_events.inc:88 [EVT_SIGNAL_DONE@07_peripheral_forwarding.asm:43]` |
| `023` | `0000` | `0000000000000000` | `HALT` | `07_peripheral_forwarding.asm:44` |
