"""APEX V3 assembler. Input is UTF-8 text, output is raw little-endian or readmemh."""
from pathlib import Path
import argparse
import re
import struct

SIMPLE = "HALT NOP RET GET PUT NEXT REWIND ID LEN PACK CSLOW CSHIGH ODBIT INBIT".split()
ALU = "ADD SUB AND OR XOR SHL SHR EQ".split()
BRANCH = "JMP JZ JNZ MORE END JERR CALL".split()
PIN = "LOW HIGH FLOAT DRAIN SAMPLE WAIT0 WAIT1".split()
ROLES = {"DATA": 0, "SIDE": 1, "SENSE": 2, "GO": 3}
WAVES = {"UART": 0, "SPI": 1, "SPI0": 1, "PWM8": 2, "RX": 3, "PWM16": 4,
         "MANCHESTER": 5, "PAIR": 6, "SPI1": 7, "SPI2": 8, "SPI3": 9, "SYNC": 10}
REGS = {"BUSY": 4, "EVENTS": 5, "ERROR": 6, "CURSOR": 7, "SENSE": 8, "TAG": 9}

def operand(s, limit, names=None, minimum=0):
    n = names[s] if names and s in names else int(s, 0)
    if not minimum <= n <= limit:
        raise ValueError(f"{s} outside {minimum}..{limit}")
    return n

def encode(op, args, labels):
    count = 0 if op in SIMPLE else 2 if op == "MONITOR" else 1
    if len(args) != count:
        raise ValueError(f"{op} takes {count} operand(s)")
    if op in SIMPLE:
        return SIMPLE.index(op)
    arg = args[0]
    if op == "LDI":
        return 0x1000 | operand(arg, 4095)
    if op in ALU:
        limit = 31 if op in ("SHL","SHR") else 255
        return 0x2000 | ALU.index(op) << 8 | operand(arg, limit)
    if op in ("LD", "ST"):
        return (0x3000 if op == "LD" else 0x3100) | operand(arg, 9 if op=="LD" else 3, REGS)
    if op in BRANCH or op == "LOOP":
        base = 0xc000 if op == "LOOP" else 0x4000 | BRANCH.index(op) << 8
        return base | operand(arg, 127, labels)
    if op in PIN:
        limit = 1 if op in PIN[:4] else 2 if op == "SAMPLE" else 3
        return 0x5000 | PIN.index(op) << 8 | operand(arg, limit, ROLES) << 4
    if op == "DELAY":
        return 0x6000 | operand(arg, 4095, minimum=1)
    if op == "WAVE":
        return 0x7000 | operand(arg, 10, WAVES) << 8
    if op in ("SIGNAL", "ACK"):
        return (0x8000 if op=="SIGNAL" else 0x8100) | operand(arg, 15)
    if op == "MONITOR":
        return 0x9000 | operand(arg, 14) << 8 | operand(args[1], 26)
    if op == "FORWARD":
        return 0xa000 | operand(arg, 15, minimum=1)
    if op == "COUNT":
        return 0xb000 | operand(arg, 255)
    if op == "FAIL":
        return 0xd000 | operand(arg, 255, minimum=1)
    raise ValueError(f"unknown opcode {op}")

def assemble(text):
    labels, lines = {}, []
    for i, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#")[0].split(";")[0].strip().upper()
        if ":" in line:
            name, line = map(str.strip, line.split(":", 1))
            if not re.fullmatch("[A-Z_][A-Z_0-9]*", name) or name in labels:
                raise ValueError(f"line {i}: bad or duplicate label {name}")
            labels[name] = len(lines)
        if not line:
            continue
        op, *args = line.replace(",", " ").split()
        if op == ".ORG":
            if len(args) != 1:
                raise ValueError(f"line {i}: .org needs a word address")
            at = operand(args[0], 127, minimum=len(lines))
            lines.extend([(i, "HALT", [])] * (at - len(lines)))
        else:
            lines.append((i, op, args))
    if not 1 <= len(lines) <= 128:
        raise ValueError("image must contain 1..128 words")
    words = []
    for i, op, args in lines:
        try:
            word = encode(op, args, labels)
            if (op in BRANCH or op=="LOOP") and (word & 127) >= len(lines):
                raise ValueError("target outside image")
            words.append(word)
        except ValueError as exc:
            raise ValueError(f"line {i}: {exc}") from exc
    return words, labels

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("-o", "--output", type=Path, required=True)
    parser.add_argument("--hex", action="store_true", help="16-bit readmemh words")
    opts = parser.parse_args()
    try:
        words, labels = assemble(opts.source.read_text(encoding="utf-8"))
    except ValueError as exc:
        parser.error(str(exc))
    if opts.hex:
        opts.output.write_text("".join(f"{w:04X}\n" for w in words), encoding="ascii")
    else:
        opts.output.write_bytes(struct.pack(f"<{len(words)}H", *words))
    print(f"{len(words)} words", labels)

if __name__ == "__main__":
    main()
