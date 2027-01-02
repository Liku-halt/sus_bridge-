# APEX V3.0 Tools & Regression Suite

All tools require only Python 3 (standard library) and Icarus Verilog (`iverilog` / `vvp`, tested with `0.9.7` at `C:\iverilog\bin`).

## Tooling Overview

| File | Purpose | Canonical Command |
|---|---|---|
| [gen_isa.py](gen_isa.py) | Generates `src/include/apex_{config,isa,registers,memory_map,host_commands}.vh` and `tools/apex_isa_defs.py` from `apex_isa.json` | `python tools/gen_isa.py` (regenerate) / `python tools/gen_isa.py --check` (verify byte-for-byte) |
| [apex_isa_defs.py](apex_isa_defs.py) | Auto-generated Python ISA constants (`SIMPLE`, `ALU`, `BRANCH`, `PIN`, `ROLES`, `WAVES`, `REGS`, `CMD`, `STATUS`, `CONFIG`, `MEM_MAP`, `FAULT_CODES`, `INSTRUCTIONS_58`) | Imported by `apex_asm.py` and `regress.py` (do not edit manually) |
| [apex_asm.py](apex_asm.py) | Extended macro assembler: `.macro`/`.endm`, `.include`, `.equ`, `.port`, `@@local` labels, safe AST expressions, forward references, predefined core/port/wave macros, 128-word IMEM check, static single-level `CALL`/`RET` verification, and `--list` listing output | `python tools/apex_asm.py <src.asm> -o <out.hex> --hex --list <out.lst>` |
| [test_asm.py](test_asm.py) | Comprehensive `unittest` suite for `apex_asm.py`: 16 baseline encodings, 15 baseline rejections, bit-exact SHA-256 checks on `bridge`/`parallel`/`protocols`, `.equ`/`.port`/`.include`/macro/local-label tests, recursion depth `>32`, macro-vs-handwritten equivalence, IMEM overflow, static nested `CALL`, and `--list` CLI | `python tools/test_asm.py` |
| [regress.py](regress.py) | Full CPU-only Icarus regression runner (ISA check, `test_asm.py` + baseline assembler checks, 7 example assemblies, 13 unit testbenches, 4 baseline integrated benches + 58-instruction coverage, `tb_directed_v3`, `tb_examples`) | `$env:IVERILOG_BIN = 'C:\iverilog\bin'; python tools/regress.py` |
| [apex.ys](apex.ys) | Historical exploratory Yosys generic synthesis script (not part of `regress.py`; not run in V3.0 modular closure) | — |

## Assembler CLI Options (`tools/apex_asm.py`)

```powershell
python tools/apex_asm.py programs/examples/06_parallel_four_lanes_scalar.asm `
    -o build/examples/06_parallel_four_lanes_scalar.hex --hex `
    --list build/examples/06_parallel_four_lanes_scalar.lst
```

- `-o <path>` (required): Output `.bin` (little-endian 16-bit words) or `.hex` (with `--hex`, 4-digit uppercase hex words for `$readmemh`).
- `--list <path>`: Writes per-word listing (`Addr | Binary | Hex | Source | Expanded | Original`), `IMEM Utilization: X / 128 words`, `Remaining: (128 - X) words`, and `Labels`/`Equates`/`Ports` tables.
- `-I <dir>`: Optional extra `.include` search directory (repeatable). Default search order: current file's directory -> `-I` dirs -> `programs/` -> `programs/lib/`.
