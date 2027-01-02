"""Run CPU-only Icarus simulations and ISA/assembler checks from the repository."""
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
EXAMPLES_BUILD = BUILD / "examples"
EXAMPLES_BUILD.mkdir(parents=True, exist_ok=True)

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
                       timeout=240)
    if p.returncode:
        raise SystemExit(f"{p.stdout}\n{args[0]} exit {p.returncode}")
    return p.stdout


def run_python(*args):
    cmd = [sys.executable, *args]
    print("python " + " ".join(args), flush=True)
    p = subprocess.run(cmd, cwd=ROOT, env=ENV,
                       text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                       timeout=240)
    if p.returncode:
        raise SystemExit(f"{p.stdout}\npython exit {p.returncode}")
    return p.stdout


def check_isa_consistency():
    out = run_python("tools/gen_isa.py", "--check")
    (BUILD / "gen_isa_check.log").write_text(out, encoding="utf-8")
    for line in out.splitlines():
        print(line)
    if "FAIL" in out or "MISMATCH" in out or "MISSING" in out:
        raise SystemExit("ISA consistency check failed")


def check_assembler():
    tests = {"HALT": 0, "PACK": 9, "LDI 0xA5": 0x10a5, "SHL 8": 0x2508,
             "LD TAG": 0x3009, "ST 3": 0x3103, "again: JNZ again": 0x4200,
             "WAIT1 GO": 0x5630, "DELAY 8": 0x6008, "WAVE PAIR": 0x7600,
             "SIGNAL 10": 0x800a, "MONITOR 12, 4": 0x9c04, "FORWARD 5": 0xa005,
             "COUNT 10": 0xb00a, "LOOP 0": 0xc000, "FAIL 5": 0xd005}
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

    asm_out = run_python("tools/test_asm.py")
    (BUILD / "test_asm.log").write_text(asm_out, encoding="utf-8")
    for line in asm_out.splitlines():
        if line.startswith("PASS:") or line.startswith("Ran "):
            print(line)
    if "FAIL" in asm_out or "PASS:" not in asm_out:
        raise SystemExit(f"Failed: tools/test_asm.py\n{asm_out}")


def assemble_examples():
    example_files = sorted((ROOT / "programs" / "examples").glob("*.asm"))
    if len(example_files) != 7:
        raise SystemExit(f"Expected 7 example programs, found {len(example_files)}")
    for asm_path in example_files:
        stem = asm_path.stem
        out_hex = EXAMPLES_BUILD / f"{stem}.hex"
        out_bin = EXAMPLES_BUILD / f"{stem}.bin"
        out_lst = EXAMPLES_BUILD / f"{stem}.lst"
        rel_src = str(asm_path.relative_to(ROOT))
        out_h = run_python("tools/apex_asm.py", rel_src, "-o", str(out_hex.relative_to(ROOT)),
                           "--hex", "--list", str(out_lst.relative_to(ROOT)))
        out_b = run_python("tools/apex_asm.py", rel_src, "-o", str(out_bin.relative_to(ROOT)))
        hex_lines = [ln for ln in out_hex.read_text(encoding="ascii").splitlines() if ln.strip()]
        if not 1 <= len(hex_lines) <= 128:
            raise SystemExit(f"{stem}: invalid word count {len(hex_lines)}")
        if out_bin.stat().st_size != 2 * len(hex_lines):
            raise SystemExit(f"{stem}: binary size mismatch")
        if "IMEM Utilization:" not in out_lst.read_text(encoding="utf-8"):
            raise SystemExit(f"{stem}: missing IMEM Utilization in listing")
        print(f"PASS: assembled {rel_src} ({len(hex_lines)} words)")
    print(f"PASS: assembled all {len(example_files)} example programs into build/examples/")


UNIT_TESTS = [
    ("tb_apex_spi_frame", ["src/loader/apex_spi_frame.v"]),
    ("tb_apex_program_store", ["src/loader/apex_program_store.v"]),
    ("tb_apex_wave", ["src/vector/apex_wave.v"]),
    ("tb_apex_alu", ["src/scalar/apex_alu.v"]),
    ("tb_apex_decoder", ["src/scalar/apex_decoder.v"]),
    ("tb_apex_fetch_arbiter", ["src/scalar/apex_fetch_arbiter.v"]),
    ("tb_apex_addr_decode", ["src/bus/apex_addr_decode.v"]),
    ("tb_apex_host_bus", ["src/bus/apex_host_bus.v"]),
    ("tb_apex_packet_store", ["src/memory/apex_packet_store.v"]),
    ("tb_apex_shared_regs", ["src/memory/apex_shared_regs.v"]),
    ("tb_apex_event_ctrl", ["src/event_controller/apex_event_ctrl.v"]),
    ("tb_apex_monitor", ["src/event_controller/apex_monitor.v"]),
    ("tb_apex_gpio", [
        "src/gpio/apex_gpio_alloc.v",
        "src/gpio/apex_gpio_port_driver.v",
        "src/gpio/apex_gpio_router.v",
    ]),
]


def run_unit_tests():
    for top, deps in UNIT_TESTS:
        target = f"build/{top}.vvp"
        compiler = run("iverilog", "-g2005", "-Wall", "-Isrc/include",
                       "-s", top, "-o", target, *deps, f"test/unit/{top}.v")
        (BUILD / f"{top}.compile.log").write_text(compiler, encoding="utf-8")
        if "error:" in compiler.lower():
            raise SystemExit(f"Compile error in {top}:\n{compiler}")
        result = run("vvp", target)
        (BUILD / f"{top}.log").write_text(result, encoding="utf-8")
        for line in result.splitlines():
            print(line)
        if "FAIL" in result or "PASS:" not in result:
            raise SystemExit(f"Failed: {top}")
    print(f"PASS: all {len(UNIT_TESTS)} RTL unit testbenches passed")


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
    return {1: "LDI", 3: "ST" if f else "LD", 6: "DELAY", 8: "ACK" if f else "SIGNAL",
            9: "MONITOR", 10: "FORWARD", 11: "COUNT", 12: "LOOP", 13: "FAIL"}[op]


def run_baseline_benches():
    covered = set()
    for top, program in [("tb_apex_loader", None), ("tb_apex_system", "bridge"),
                         ("tb_parallel", "parallel"), ("tb_protocols", "protocols")]:
        if program:
            words, _ = assemble((ROOT / "programs" / (program + ".asm")).read_text(encoding="utf8"))
            if len(words) != 128:
                raise SystemExit(f"{program} fixture requires 128 words")
            (BUILD / (program + ".hex")).write_text("".join(f"{w:04x}\n" for w in words), encoding="ascii")
            (BUILD / (program + ".bin")).write_bytes(struct.pack("<128H", *words))
        files = ["-f", "test/rtl.f", f"test/{top}.v"] if program else ["-f", "test/loader.f"]
        target = f"build/{top}.vvp"
        compiler = run("iverilog", "-g2005", "-Wall", "-s", top, "-o", target, *files)
        (BUILD / (top + ".compile.log")).write_text(compiler, encoding="utf-8")
        if "error:" in compiler.lower():
            raise SystemExit(f"Compile error in {top}:\n{compiler}")
        result = run("vvp", target, "+coverage")
        (BUILD / (top + ".log")).write_text(result, encoding="utf-8")
        for line in result.splitlines():
            if line.startswith("ISSUE "):
                covered.add(mnemonic(int(line.split()[2], 16)))
            else:
                print(line)
        if "FAIL" in result or "PASS:" not in result:
            raise SystemExit(f"Failed: {top}")
    expected = set(SIMPLE + ALU + BRANCH + PIN + "LDI LD ST DELAY ACK SIGNAL MONITOR FORWARD COUNT LOOP FAIL".split())
    expected.update(f"WAVE{i}" for i in set(WAVES.values()))
    if expected - covered:
        raise SystemExit(f"Unissued operations: {sorted(expected - covered)}")
    print(f"PASS: observed all {len(expected)} distinct instruction forms at issue")


def run_v3_benches():
    for top in ("tb_directed_v3", "tb_examples"):
        target = f"build/{top}.vvp"
        compiler = run("iverilog", "-g2005", "-Wall", "-s", top, "-o", target,
                       "-f", "test/rtl.f", f"test/{top}.v")
        (BUILD / f"{top}.compile.log").write_text(compiler, encoding="utf-8")
        if "error:" in compiler.lower():
            raise SystemExit(f"Compile error in {top}:\n{compiler}")
        result = run("vvp", target)
        (BUILD / f"{top}.log").write_text(result, encoding="utf-8")
        for line in result.splitlines():
            print(line)
        if "FAIL" in result or "PASS:" not in result:
            raise SystemExit(f"Failed: {top}")


def main():
    print(run("iverilog", "-V").splitlines()[0])
    print(run("vvp", "-V").splitlines()[0])
    check_isa_consistency()
    check_assembler()
    assemble_examples()
    run_unit_tests()
    run_baseline_benches()
    run_v3_benches()
    print("PASS: full APEX V3.0 regression suite complete")


if __name__ == "__main__":
    main()
