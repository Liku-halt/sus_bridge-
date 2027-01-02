#!/usr/bin/env python3
"""Generate Verilog-2005 headers and Python ISA definitions from apex_isa.json."""
from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ISA_JSON = ROOT / "apex_isa.json"


def load_spec() -> dict:
    return json.loads(ISA_JSON.read_text(encoding="utf-8"))


def vh_header(guard: str, title: str, lines: list[str]) -> str:
    out = [
        f"// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.",
        f"// {title}",
        f"`ifndef {guard}",
        f"`define {guard}",
        "",
        *lines,
        "",
        f"`endif // {guard}",
        "",
    ]
    return "\n".join(out)


def render_apex_config_vh(spec: dict) -> str:
    cfg = spec["config"]
    faults = cfg["fault_codes"]
    lines = [
        f"`define APEX_IMEM_WORDS       {cfg['imem_words']}",
        f"`define APEX_IMEM_BYTES       {cfg['imem_bytes']}",
        f"`define APEX_BANKS            {cfg['imem_banks']}",
        f"`define APEX_PC_BITS          {cfg['pc_bits']}",
        f"`define APEX_INST_BITS        {cfg['inst_bits']}",
        f"`define APEX_ADDR_BITS        {cfg['addr_bits']}",
        "",
        f"`define APEX_LANE_COUNT       {cfg['lane_count']}",
        f"`define APEX_SCALAR_ID        {cfg['scalar_id']}",
        f"`define APEX_CTX_COUNT        {cfg['ctx_count']}",
        f"`define APEX_CTX_BITS         {cfg['ctx_bits']}",
        "",
        f"`define APEX_SLOT_COUNT       {cfg['slot_count']}",
        f"`define APEX_SLOT_BITS        {cfg['slot_bits']}",
        f"`define APEX_SLOT_BYTES       {cfg['slot_bytes']}",
        f"`define APEX_SLOT_BITS_WIDE   {cfg['slot_bits_wide']}",
        f"`define APEX_SCRATCH_COUNT    {cfg['scratch_count']}",
        f"`define APEX_EVENT_COUNT      {cfg['event_count']}",
        "",
        f"`define APEX_GPIO_TOTAL       {cfg['gpio_total']}",
        f"`define APEX_GPIO_BIDIR_START {cfg['gpio_bidir_start']}",
        f"`define APEX_GPIO_BIDIR_END   {cfg['gpio_bidir_end']}",
        f"`define APEX_GPIO_BIDIR_COUNT {cfg['gpio_bidir_count']}",
        f"`define APEX_GPIO_OUT_START   {cfg['gpio_out_start']}",
        f"`define APEX_GPIO_OUT_END     {cfg['gpio_out_end']}",
        f"`define APEX_GPIO_OUT_COUNT   {cfg['gpio_out_count']}",
        f"`define APEX_GPIO_IN_START    {cfg['gpio_in_start']}",
        f"`define APEX_GPIO_IN_END      {cfg['gpio_in_end']}",
        f"`define APEX_GPIO_IN_COUNT    {cfg['gpio_in_count']}",
        f"`define APEX_GPIO_NONE        5'd{cfg['gpio_none']}",
        f"`define APEX_OUT_PIN_COUNT    {cfg['out_pin_count']}",
        "",
        f"`define APEX_SPI_BODY_BYTES   {cfg['spi_body_bytes']}",
        f"`define APEX_SPI_BODY_BITS    {cfg['spi_body_bits']}",
        f"`define APEX_CRC_INIT         16'h{cfg['crc_init']:04X}",
        f"`define APEX_CRC_POLY         16'h{cfg['crc_poly']:04X}",
        f"`define APEX_SPI_MIN_BITS     {cfg['spi_min_bits']}",
        f"`define APEX_SPI_MAX_BITS     {cfg['spi_max_bits']}",
        "",
        f"`define APEX_MIN_SPI_PERIOD   {cfg['min_spi_period']}",
        f"`define APEX_MON_SRC_MAX      {cfg['mon_src_max']}",
        "",
        f"`define APEX_FAULT_OOB        8'h{faults['OOB']:02X}",
        f"`define APEX_FAULT_ILLEGAL    8'h{faults['ILLEGAL']:02X}",
        f"`define APEX_FAULT_ABORT      8'h{faults['ABORT']:02X}",
        f"`define APEX_ABORT_MAGIC      8'h{cfg['abort_magic']:02X}",
    ]
    return vh_header("APEX_CONFIG_VH", "APEX V3.0 architectural parameters and fault codes", lines)


def render_apex_isa_vh(spec: dict) -> str:
    opcodes = spec["opcodes"]
    insts = spec["instructions"]
    roles = spec["roles"]

    sys_insts = sorted([i for i in insts if i["op"] == opcodes["SYS"]], key=lambda x: x["func12"])
    alu_insts = sorted([i for i in insts if i["op"] == opcodes["ALU"]], key=lambda x: x["sub"])
    mem_insts = sorted([i for i in insts if i["op"] == opcodes["MEM"]], key=lambda x: x["sub"])
    br_insts = sorted([i for i in insts if i["op"] == opcodes["BR"]], key=lambda x: x["sub"])
    pin_insts = sorted([i for i in insts if i["op"] == opcodes["PIN"]], key=lambda x: x["sub"])
    wave_insts = sorted([i for i in insts if i["op"] == opcodes["WAVE"]], key=lambda x: x["sub"])
    evt_insts = sorted([i for i in insts if i["op"] == opcodes["EVT"]], key=lambda x: x["sub"])

    lines: list[str] = ["// Major opcodes (ir[15:12])"]
    for name, val in opcodes.items():
        lines.append(f"`define APEX_OP_{name:<12s} 4'h{val:X}")

    lines += ["", "// SYS sub-opcodes (ir[11:0])"]
    for inst in sys_insts:
        lines.append(f"`define APEX_SYS_{inst['mnemonic']:<11s} 12'h{inst['func12']:03X}")

    lines += ["", "// ALU sub-opcodes (ir[11:8])"]
    for inst in alu_insts:
        lines.append(f"`define APEX_ALU_{inst['mnemonic']:<11s} 4'h{inst['sub']:X}")

    lines += ["", "// MEM sub-opcodes (ir[11:8])"]
    for inst in mem_insts:
        lines.append(f"`define APEX_MEM_{inst['mnemonic']:<11s} 4'h{inst['sub']:X}")

    lines += ["", "// BR sub-opcodes (ir[11:8])"]
    for inst in br_insts:
        lines.append(f"`define APEX_BR_{inst['mnemonic']:<12s} 4'h{inst['sub']:X}")

    lines += ["", "// PIN sub-opcodes (ir[11:8])"]
    for inst in pin_insts:
        lines.append(f"`define APEX_PIN_{inst['mnemonic']:<11s} 4'h{inst['sub']:X}")

    lines += ["", "// Pin roles (ir[5:4])"]
    for name, val in roles.items():
        lines.append(f"`define APEX_ROLE_{name:<10s} 2'd{val}")

    lines += ["", "// WAVE sub-opcodes (ir[11:8])"]
    for inst in wave_insts:
        mode = inst["mnemonic"].split()[-1]
        if mode == "SPI0":
            lines.append(f"`define APEX_WAVE_{'SPI':<10s} 4'h{inst['sub']:X}")
        lines.append(f"`define APEX_WAVE_{mode:<10s} 4'h{inst['sub']:X}")

    lines += ["", "// EVT sub-opcodes (ir[11:8])"]
    for inst in evt_insts:
        lines.append(f"`define APEX_EVT_{inst['mnemonic']:<11s} 4'h{inst['sub']:X}")

    halt_word = (opcodes["SYS"] << 12) | next(i["func12"] for i in sys_insts if i["mnemonic"] == "HALT")
    odbit_word = (opcodes["SYS"] << 12) | next(i["func12"] for i in sys_insts if i["mnemonic"] == "ODBIT")
    pair_word = (opcodes["WAVE"] << 12) | (next(i["sub"] for i in wave_insts if i["mnemonic"] == "WAVE PAIR") << 8)
    sync_word = (opcodes["WAVE"] << 12) | (next(i["sub"] for i in wave_insts if i["mnemonic"] == "WAVE SYNC") << 8)

    lines += [
        "",
        "// Derived 16-bit instruction word constants",
        f"`define APEX_INST_HALT       16'h{halt_word:04X}",
        f"`define APEX_INST_ODBIT      16'h{odbit_word:04X}",
        f"`define APEX_INST_WAVE_PAIR  16'h{pair_word:04X}",
        f"`define APEX_INST_WAVE_SYNC  16'h{sync_word:04X}",
    ]
    return vh_header("APEX_ISA_VH", "APEX V3.0 Rev 2 instruction encodings", lines)


def render_apex_registers_vh(spec: dict) -> str:
    regs = spec["registers"]
    play = spec["profile_layout"]
    flags = play["state_flags"]
    evts = play["event_bits"]
    mons = play["monitor_sources"]

    lines: list[str] = ["// Register indices for LD / ST"]
    for name, val in regs.items():
        lines.append(f"`define APEX_REG_{name:<11s} 8'd{val}")

    lines += ["", "// Per-context state flag bit positions (0x3x04)"]
    for name, val in flags.items():
        lines.append(f"`define APEX_FLAG_{name:<10s} {val}")

    lines += ["", "// Event bit base offsets"]
    for name, val in evts.items():
        lines.append(f"`define APEX_EVT_{name}_BASE    {val}")

    lines += ["", "// Monitor source base indices"]
    lines.append(f"`define APEX_MON_RUN_BASE    {mons['RUN']}")
    lines.append(f"`define APEX_MON_TIMED_BASE  {mons['TIMED']}")
    lines.append(f"`define APEX_MON_IRQ         {mons['IRQ']}")
    lines.append(f"`define APEX_MON_EVT_BASE    {mons['EVT']}")
    return vh_header("APEX_REGISTERS_VH", "APEX V3.0 register, flag, event, and monitor indices", lines)


def render_apex_memory_map_vh(spec: dict) -> str:
    mm = spec["memory_map"]
    rgns = mm["regions"]
    imem = mm["imem_regions"]
    glbl = mm["global_addresses"]
    dsts = mm["submit_destinations"]
    offs = mm["context_offsets"]
    lens = mm["lengths"]
    sflags = mm["submit_flags"]

    lines = [
        "// Address regions (addr[15:12])",
        f"`define APEX_RGN_GLOBAL         4'h{rgns['GLOBAL']:X}",
        f"`define APEX_RGN_IMEM           4'h{rgns['IMEM']:X}",
        f"`define APEX_RGN_SUBMIT         4'h{rgns['SUBMIT']:X}",
        f"`define APEX_RGN_CTX            4'h{rgns['CTX']:X}",
        f"`define APEX_RGN_SLOT           4'h{rgns['SLOT']:X}",
        "",
        "// IMEM bank selectors (addr[15:8])",
        f"`define APEX_IMEM_ACTIVE_RGN    8'h{imem['ACTIVE']:02X}",
        f"`define APEX_IMEM_STAGE_RGN     8'h{imem['STAGE']:02X}",
        "",
        "// Global register addresses",
        f"`define APEX_ADDR_SNAPSHOT      16'h{glbl['SNAPSHOT']:04X}",
        f"`define APEX_ADDR_IRQ_CFG       16'h{glbl['IRQ_CFG']:04X}",
        f"`define APEX_ADDR_EVT_CLR       16'h{glbl['EVT_CLR']:04X}",
        f"`define APEX_ADDR_ABORT         16'h{glbl['ABORT']:04X}",
        f"`define APEX_ADDR_SCRATCH_BASE  16'h{glbl['SCRATCH_BASE']:04X}",
        "",
        "// SUBMIT destination nibbles (addr[11:8])",
        f"`define APEX_DST_GROUP          4'h{dsts['GROUP']:X}",
        f"`define APEX_DST_SCALAR         4'h{dsts['SCALAR']:X}",
        "",
        "// Per-context register offsets (addr[7:0])",
        f"`define APEX_CTX_OFF_PROFILE    8'h{offs['PROFILE']['offset']:02X}",
        f"`define APEX_CTX_OFF_STATE      8'h{offs['STATE']['offset']:02X}",
        f"`define APEX_CTX_OFF_PINS_EXT   8'h{offs['PINS_EXT']['offset']:02X}",
        "",
        "// Expected payload/reply lengths",
    ]
    for name, val in lens.items():
        lines.append(f"`define APEX_LEN_{name:<14s} 8'd{val}")

    lines += [
        "",
        "// SUBMIT mode flags",
        f"`define APEX_SUBMIT_BROADCAST   8'h{sflags['BROADCAST']:02X}",
        f"`define APEX_SUBMIT_STRIPE      8'h{sflags['STRIPE']:02X}",
    ]
    return vh_header("APEX_MEMORY_MAP_VH", "APEX V3.0 host-visible address map and transaction lengths", lines)


def render_apex_host_commands_vh(spec: dict) -> str:
    cmds = spec["host_commands"]
    stss = spec["status_codes"]
    lines = ["// Host SPI command opcodes"]
    for name, val in cmds.items():
        lines.append(f"`define APEX_CMD_{name:<13s} 8'h{val:02X}")

    lines += ["", "// Host SPI status codes"]
    for name, val in stss.items():
        lines.append(f"`define APEX_STS_{name:<13s} 8'h{val:02X}")
    return vh_header("APEX_HOST_COMMANDS_VH", "APEX V3.0 host SPI commands and status codes", lines)


def render_apex_isa_defs_py(spec: dict) -> str:
    opcodes = spec["opcodes"]
    insts = spec["instructions"]
    simple = [i["mnemonic"] for i in sorted([x for x in insts if x["op"] == opcodes["SYS"]], key=lambda x: x["func12"])]
    alu = [i["mnemonic"] for i in sorted([x for x in insts if x["op"] == opcodes["ALU"]], key=lambda x: x["sub"])]
    branch = [i["mnemonic"] for i in sorted([x for x in insts if x["op"] == opcodes["BR"]], key=lambda x: x["sub"])]
    pin = [i["mnemonic"] for i in sorted([x for x in insts if x["op"] == opcodes["PIN"]], key=lambda x: x["sub"])]

    waves = {}
    for inst in sorted([x for x in insts if x["op"] == opcodes["WAVE"]], key=lambda x: x["sub"]):
        mode = inst["mnemonic"].split()[-1]
        if mode == "SPI0":
            waves["SPI"] = inst["sub"]
        waves[mode] = inst["sub"]

    lines = [
        '"""Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually."""',
        "",
        f"SCHEMA_VERSION = {spec['schema_version']!r}",
        f"ISA_REVISION = {spec['isa_revision']!r}",
        f"OPCODES = {opcodes!r}",
        f"SIMPLE = {simple!r}",
        f"ALU = {alu!r}",
        f"BRANCH = {branch!r}",
        f"PIN = {pin!r}",
        f"ROLES = {spec['roles']!r}",
        f"WAVES = {waves!r}",
        f"REGS = {spec['registers']!r}",
        f"CMD = {spec['host_commands']!r}",
        f"STATUS = {spec['status_codes']!r}",
        f"CONFIG = {spec['config']!r}",
        f"MEM_MAP = {spec['memory_map']!r}",
        f"FAULT_CODES = {spec['config']['fault_codes']!r}",
        f"PROFILE_LAYOUT = {spec['profile_layout']!r}",
        f"INSTRUCTIONS_58 = {insts!r}",
        "",
    ]
    return "\n".join(lines)


def build_outputs(spec: dict) -> dict[Path, str]:
    assert len(spec["instructions"]) == 58, f"Expected 58 instructions, got {len(spec['instructions'])}"
    return {
        ROOT / "src" / "include" / "apex_config.vh": render_apex_config_vh(spec),
        ROOT / "src" / "include" / "apex_isa.vh": render_apex_isa_vh(spec),
        ROOT / "src" / "include" / "apex_registers.vh": render_apex_registers_vh(spec),
        ROOT / "src" / "include" / "apex_memory_map.vh": render_apex_memory_map_vh(spec),
        ROOT / "src" / "include" / "apex_host_commands.vh": render_apex_host_commands_vh(spec),
        ROOT / "tools" / "apex_isa_defs.py": render_apex_isa_defs_py(spec),
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="Verify generated files match apex_isa.json byte-for-byte")
    args = parser.parse_args()

    spec = load_spec()
    outputs = build_outputs(spec)

    if args.check:
        mismatches = []
        for path, expected in outputs.items():
            rel = path.relative_to(ROOT)
            if not path.exists():
                mismatches.append(f"MISSING: {rel}")
                continue
            actual = path.read_bytes()
            exp_bytes = expected.encode("utf-8")
            if actual != exp_bytes:
                mismatches.append(f"MISMATCH: {rel}")
        if mismatches:
            for m in mismatches:
                print(m, file=sys.stderr)
            return 1
        print(f"OK: {len(outputs)} generated ISA files match apex_isa.json")
        return 0

    for path, content in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content.encode("utf-8"))
        print(f"Wrote {path.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
