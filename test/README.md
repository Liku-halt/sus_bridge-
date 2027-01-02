# Tests

The V3.0 loader bench is `tb_apex_loader`. The [source list](loader.f) uses paths relative to the repository root. It includes the SPI receiver, program store, integration wrapper and pin-level testbench.

The bench checks the reference CRC, reply contents and padding, short and overlong frames, pending reply preservation, rejected writes, instruction byte order, continuous fetch during upload, activation while busy, the final address, reset mid-frame and disable. It includes a timeout. Require the final PASS message and no FAIL message. This bench uses Verilog `$finish`, so the process exit code alone cannot establish a pass.

For a later authorized run, use the following PowerShell commands from the repository root. No setup script runs automatically.

```powershell
$simBin = 'C:\iverilog\bin'
New-Item -ItemType Directory -Force -Path build | Out-Null
& (Join-Path $simBin 'iverilog.exe') -g2005 -Wall -s tb_apex_loader -o build/apex_loader.vvp -f test/loader.f
if ($LASTEXITCODE -ne 0) { throw 'Compilation failed' }
$result = & (Join-Path $simBin 'vvp.exe') build/apex_loader.vvp
$result
if ($LASTEXITCODE -ne 0 -or !($result -match '^PASS:') -or ($result -match 'FAIL')) { throw 'Loader simulation did not pass' }
```

See the [verification record](../reports/loader.md) for actual attempts. These commands describe the updated source list and have not yet been run.
