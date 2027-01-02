# Assembler and simulation

Run these from the root. The first command creates `build/`, assembles all example images and runs the regression. The other two commands reproduce the parallel image alone.

```powershell
python tools/regress.py
python tools/apex_asm.py programs/parallel.asm -o build/parallel.bin
python tools/apex_asm.py programs/parallel.asm -o build/parallel.hex --hex
```

[apex_asm.py](apex_asm.py) accepts case-insensitive instructions, decimal or 0x-prefixed operands, labels and forward .org word addresses. The assembler fills gaps with HALT and rejects out-of-image branch targets. A hash sign or semicolon starts a comment. Binary output stores the low byte of each word first. The hex option writes one 16-bit word per line for Verilog readmemh. Only the Python standard library is needed.

See [ISA](../version%203.0/ISA.md) and [simulation](../test/README.md). The earlier Yosys script is independent of the Icarus workflow.
