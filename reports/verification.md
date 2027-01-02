# APEX V3.0 verification record

**2 January 2027 · Windows · passed in Icarus Verilog**  
The final simulation used the source at `d2386fc` plus the working changes to `src/scalar/apex_core.v`, `test/tb_protocols.v` and `test/tb_parallel.v` for synchronized job isolation and optional VCD output.

Python 3.12.4, Icarus Verilog compiler 0.9.7 (v0_9_7) and runtime 0.9.7 (v0_9_7) from `C:\iverilog\bin`. The [runner](../tools/regress.py) restricted the Windows subprocess PATH to the compiler directory and System32 and set TMP and TEMP to the local build directory. This allowed the existing executables to run after [earlier launcher crashes](loader.md). The specific underlying cause remains unknown.

## Commands and outcomes

```powershell
python --version
python tools/regress.py
& C:\iverilog\bin\vvp.exe build/tb_parallel.vvp +vcd
python tools/apex_asm.py programs/parallel.asm -o build/parallel.bin
```

The runner wrote the three 128-word images as readmemh words and raw little-endian bytes. It executed the following compiler and simulator commands from the repository root.

```text
iverilog -V
vvp -V
iverilog -g2005 -Wall -s tb_apex_loader -o build/tb_apex_loader.vvp -f test/loader.f
vvp build/tb_apex_loader.vvp +coverage
iverilog -g2005 -Wall -s tb_apex_system -o build/tb_apex_system.vvp -f test/rtl.f test/tb_apex_system.v
vvp build/tb_apex_system.vvp +coverage
iverilog -g2005 -Wall -s tb_parallel -o build/tb_parallel.vvp -f test/rtl.f test/tb_parallel.v
vvp build/tb_parallel.vvp +coverage
iverilog -g2005 -Wall -s tb_protocols -o build/tb_protocols.vvp -f test/rtl.f test/tb_protocols.v
vvp build/tb_protocols.vvp +coverage
```

| Check | Observed result |
|---|---|
| Assembler | PASS, 16 known encodings and 15 rejected inputs |
| Standalone SPI and program store | PASS, 41 reply checks, 204,689 protected fetch cycles and two bank switches |
| Integrated system | PASS, 112 SPI transactions, including masks, credits, shared scratch, events, UART RX/TX, SPI, live staging, monitor, forwarding, abort and restart |
| Parallel run | PASS, 41 SPI transactions, all five contexts running for 2,221 sampled cycles and all five timing engines busy for 2,067 of those cycles |
| Additional protocols | PASS, 88 SPI transactions, DShot pulse widths, PWM, four-lane shared clock, SPI modes 0–3, handshake, ALU, traps and SYNC isolation |
| ISA trace | PASS, all 58 operation forms reached issue across the three integrated simulations. WAVE modes count separately, SPI and SPI0 are aliases |
| Optional VCD run | PASS, same parallel counts and decoded bytes. [Pin trace](parallel.svg) extracted from build/parallel.vcd |

Compiler logs contain array sensitivity warnings for combinational @* blocks in apex_core. The test runner checks PASS and FAIL text because $finish alone can exit successfully. Issue coverage includes intentionally trapped instructions and does not prove all operand combinations, branches, timing or error paths.

## Recorded five-context run

```text
armed: busy=1f timed=1f slots=0f, raising G19
lane 2 G10/G11/G16/G2: SPI TX 9643e50a RX cbd15a73
lane 0 G8: UART 41 43
scalar G12: Manchester 1234567890abcdef01020304fedcba98
lane 3 G0/G1: I2C 48 reg 0f repeated START ca fe STOP
lane 1 G9: UART 42 44
overlap: 2221 all running, 2067 all local engines busy
PASS: parallel 41 SPI transactions, independent payloads, stretch and NACK
```

[Reproduce the wiring and packets](../version%203.0/PROTOCOLS.md). The pin checkers sample actual outputs. The Manchester checker uses the scalar timing-machine start to align each byte, then checks both halves of each bit at G12. The overlap counter samples on falling clock edges after GO. A busy machine can be waiting for input. The system clock period in the tests is 10 ns. Rates computed for 66 MHz are targets.

## Fault reproduced and fixed

A lane which retired early from one job could later satisfy the earlier group's SYNC when reused for another slot. The added directed test first failed after 83 checks. A read of slot 0 returned OK when the expected status was BUSY. The reproducer used the same Windows subprocess environment and these commands.

```text
iverilog -g2005 -s tb_protocols -o build/test_sync.vvp -f test/rtl.f test/tb_protocols.v
vvp build/test_sync.vvp
```

The controller now requires an intact participant set for the original slot. The new job can finish and the old group stays parked until ABORT. The full run above includes this regression. Programs must still use matching SYNC counts.

## Synthesis and remaining checks

An earlier exploratory command `yowasp-yosys -l build/apex-yosys.log -s tools/apex.ys` ran generic synthesis on an earlier RTL revision with Yosys 0.72, git fef57373c. It exited successfully with three warnings about replacing stride, base and slot arrays with registers. That run predates the revision 2 protocol changes. It supplies no final area or timing evidence. Yosys is outside the regression.

Vivado simulation and implementation remain pending. There is no final synthesis, mapped-area, static timing, metastability or hardware interoperability result for this revision. Check those separately against the 66 MHz target, board clock and 0.80 mm² budget.
