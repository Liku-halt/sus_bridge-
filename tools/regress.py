"""Run CPU-only Icarus simulations from the repository, without changing system PATH."""
from pathlib import Path
import os
import shutil
import struct
import subprocess
import sys
from apex_asm import assemble, ALU, BRANCH, PIN, SIMPLE, WAVES

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "build"
BUILD.mkdir(exist_ok=True)
ENV = os.environ.copy()
base = os.environ.get("IVERILOG_BIN")
if not base and os.name == "nt" and Path(r"C:\iverilog\bin\iverilog.exe").exists():
    base = r"C:\iverilog\bin"
if base:
    ENV["PATH"] = base + os.pathsep + ENV["PATH"]
if os.name == "nt":
    # Some 0.9.x launchers fail with the inherited Windows search path.
    iv = shutil.which("iverilog", path=ENV["PATH"])
    if iv:
        ENV["PATH"] = os.pathsep.join([str(Path(iv).parent),
                                     str(Path(os.environ["SystemRoot"]) / "System32")])
    ENV["TEMP"] = ENV["TMP"] = str(BUILD)

def run(*args):
    exe = shutil.which(args[0], path=ENV["PATH"])
    if not exe:
        raise SystemExit(f"Missing {args[0]}. Set IVERILOG_BIN to its directory.")
    print(" ".join(args), flush=True)
    p = subprocess.run([exe, *args[1:]], cwd=ROOT, env=ENV,
                       text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       timeout=150)
    if p.returncode:
        raise SystemExit(f"{p.stdout}\n{args[0]} exit {p.returncode}")
    return p.stdout

def check_assembler():
    tests = {"HALT":0, "PACK":9, "LDI 0xA5":0x10a5, "SHL 8":0x2508,
             "LD TAG":0x3009, "ST 3":0x3103, "again: JNZ again":0x4200,
             "WAIT1 GO":0x5630, "DELAY 8":0x6008, "WAVE PAIR":0x7600,
             "SIGNAL 10":0x800a,"MONITOR 12, 4":0x9c04,"FORWARD 5":0xa005,
             "COUNT 10":0xb00a, "LOOP 0":0xc000, "FAIL 5":0xd005}
    for source, expected in tests.items():
        if assemble(source)[0] != [expected]:
            raise SystemExit(f"Bad assembly: {source}")
    errors = ["JMP missing", "CALL 1", "HALT 0", "ST TAG", "COUNT 256",
              "MONITOR 15, 1", "WAIT0 4", "DELAY 0", "WAVE 11", ".org 128",
              "x: HALT\nx: RET", "SHL 32", "FORWARD 0", "LDI 4096", "HIGH SENSE"]
    for source in errors:
        try:
            assemble(source)
        except ValueError:
            continue
        raise SystemExit(f"Expected rejection: {source}")
    print(f"PASS: assembler {len(tests)} known words, {len(errors)} rejections")

def mnemonic(w):
    op, f = w >> 12, w >> 8 & 15
    if op == 0:
        return SIMPLE[w]
    if op == 2:
        return ALU[f]
    if op == 4:
        return BRANCH[f]
    if op == 5:
        return PIN[f]
    if op == 7:
        return f"WAVE{f}"
    return {1:"LDI", 3:"ST" if f else "LD", 6:"DELAY", 8:"ACK" if f else "SIGNAL",
            9:"MONITOR", 10:"FORWARD", 11:"COUNT", 12:"LOOP", 13:"FAIL"}[op]

def main():
    print(run("iverilog","-V").splitlines()[0])
    print(run("vvp","-V").splitlines()[0])
    check_assembler()
    covered = set()
    for top, program in [("tb_apex_loader",None), ("tb_apex_system","bridge"),
                         ("tb_parallel","parallel"), ("tb_protocols","protocols")]:
        if program:
            words, _ = assemble((ROOT/"programs"/(program+".asm")).read_text(encoding="utf8"))
            if len(words)!=128:
                raise SystemExit(f"{program} fixture requires 128 words")
            (BUILD/(program+".hex")).write_text("".join(f"{w:04x}\n" for w in words), encoding="ascii")
            (BUILD/(program+".bin")).write_bytes(struct.pack("<128H",*words))
        files = ["-f","test/rtl.f",f"test/{top}.v"] if program else ["-f","test/loader.f"]
        target=f"build/{top}.vvp"
        compiler=run("iverilog","-g2005","-Wall","-s",top,"-o",target,*files)
        (BUILD/(top+".compile.log")).write_text(compiler)
        result=run("vvp",target,"+coverage")
        (BUILD/(top+".log")).write_text(result)
        for line in result.splitlines():
            if line.startswith("ISSUE "):
                covered.add(mnemonic(int(line.split()[2],16)))
            else:
                print(line)
        if "FAIL" in result or "PASS:" not in result:
            raise SystemExit(f"Failed: {top}")
    expected=set(SIMPLE+ALU+BRANCH+PIN+"LDI LD ST DELAY ACK SIGNAL MONITOR FORWARD COUNT LOOP FAIL".split())
    expected.update(f"WAVE{i}" for i in set(WAVES.values()))
    if expected-covered:
        raise SystemExit(f"Unissued operations: {sorted(expected-covered)}")
    print(f"PASS: observed all {len(expected)} distinct instruction forms at issue")

if __name__ == "__main__":
    main()
