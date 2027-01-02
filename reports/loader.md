# V3.0 SPI loader verification record

**Historical diagnostics.** The [current regression](verification.md) passed with the same Windows Icarus installation. Initial attempts below used Icarus Verilog / VVP 0.9.7, based on repository commit `d6e5ddff9a47448c454f9e152ddfae0c14324bf5` with uncommitted source changes.

| Command run before the wrapper was added | Result |
|---|---|
| `iverilog -g2005 -Wall -tnull src/loader/apex_spi_frame.v src/loader/apex_program_store.v` | Returned 0 once for the two modules. No testbench was executed |
| `iverilog -g2005 -Wall -s tb_apex_loader -o build/apex_loader.vvp src/loader/apex_spi_frame.v src/loader/apex_program_store.v test/tb_apex_loader.v` | Compiler exited with Windows status -1073741819 (0xC0000005). No simulation output |
| `iverilog -o build/t.vvp build/t.v` | A minimal diagnostic input also produced -1073741819. The cause remains unknown |

Subsequent runs used the [regression script](../tools/regress.py) with a short child-process PATH and a workspace temporary directory. The revised standalone loader bench passed 41 reply checks, 204,689 protected fetch cycles and two bank switches. See the [run instructions](../test/README.md).
