# Self-checking Icarus tests

From the repository root use Python 3 and Icarus with both iverilog and vvp installed.

```powershell
$env:IVERILOG_BIN = 'C:\iverilog\bin'
python tools/regress.py
```

The environment setting is optional for that Windows installation or if the tools are already on PATH. The [runner](../tools/regress.py) changes PATH and TEMP only for its child processes on Windows. It creates build/, assembles test images, checks encodings and invalid source, then compiles and runs the following tops.

| Top | Source list | What it checks |
|---|---|---|
| [tb_apex_loader](tb_apex_loader.v) | [loader.f](loader.f), bench included | SPI, bad frames, readback, protection during execution, activation, reset and disable |
| [tb_apex_system](tb_apex_system.v) | [rtl.f](rtl.f) plus bench | Slot policies, live upload, ALU, UART, SPI, events, GPIO, monitor, forwarding and faults |
| [tb_parallel](tb_parallel.v) | rtl.f plus bench | Four overlapping jobs on five contexts, pin decoding, clock stretch, NACK and scalar data |
| [tb_protocols](tb_protocols.v) | rtl.f plus bench | DShot, shared strobe, SPI modes, handshake, ALU, traps and isolation on slot reuse |

The [host helper](system_host.vh) uses [SPI pin tasks](spi_host.vh). The [issue trace](coverage.vh) checks operation coverage. The runner rejects nonzero exits, missing PASS markers, FAIL messages and unobserved forms. Each bench has a timeout. VVP can return success even after Verilog $finish reports a failed check. Inspect messages when running a bench manually.

To record the device pins and job masks after a successful build on Windows, use the following command.

```powershell
& 'C:\iverilog\bin\vvp.exe' build/tb_parallel.vvp +vcd
```

Open `build/parallel.vcd` or see the [plot](../reports/parallel.svg). Logs are in build/*.log. The [record](../reports/verification.md) gives exact commands, versions and results.
