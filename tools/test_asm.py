"""Comprehensive unit and regression tests for the APEX V3.0 macro assembler."""
from __future__ import annotations

import hashlib
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

TOOLS_DIR = Path(__file__).resolve().parent
REPO_ROOT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

import apex_asm  # noqa: E402
from apex_asm import (  # noqa: E402
    ALU,
    BRANCH,
    PIN,
    SIMPLE,
    WAVES,
    assemble,
    assemble_program,
)
import apex_isa_defs  # noqa: E402


class TestBaselineCompatibility(unittest.TestCase):
    def test_reexports_from_isa_defs(self) -> None:
        self.assertEqual(SIMPLE, apex_isa_defs.SIMPLE)
        self.assertEqual(ALU, apex_isa_defs.ALU)
        self.assertEqual(BRANCH, apex_isa_defs.BRANCH)
        self.assertEqual(PIN, apex_isa_defs.PIN)
        self.assertEqual(WAVES, apex_isa_defs.WAVES)

    def test_baseline_16_encodings(self) -> None:
        cases = {
            "HALT": 0x0000,
            "PACK": 0x0009,
            "LDI 0xA5": 0x10A5,
            "SHL 8": 0x2508,
            "LD TAG": 0x3009,
            "ST 3": 0x3103,
            "again: JNZ again": 0x4200,
            "WAIT1 GO": 0x5630,
            "DELAY 8": 0x6008,
            "WAVE PAIR": 0x7600,
            "SIGNAL 10": 0x800A,
            "MONITOR 12, 4": 0x9C04,
            "FORWARD 5": 0xA005,
            "COUNT 10": 0xB00A,
            "LOOP 0": 0xC000,
            "FAIL 5": 0xD005,
        }
        for src, expected in cases.items():
            with self.subTest(src=src):
                words, _ = assemble(src)
                self.assertEqual(words, [expected])

    def test_baseline_15_rejections(self) -> None:
        errors = [
            "JMP missing",
            "CALL 1",
            "HALT 0",
            "ST TAG",
            "COUNT 256",
            "MONITOR 15, 1",
            "WAIT0 4",
            "DELAY 0",
            "WAVE 11",
            ".org 128",
            "x: HALT\nx: RET",
            "SHL 32",
            "FORWARD 0",
            "LDI 4096",
            "HIGH SENSE",
        ]
        for src in errors:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)

    def test_baseline_programs_bit_exact(self) -> None:
        # Exact expected 128-word binaries verified against baseline assembler
        expected_meta = {
            "bridge.asm": {
                "first8": [0x0003, 0x24FF, 0x0004, 0x0005, 0x4300, 0x0000, 0x0000, 0x0000],
                "labels": {
                    "INVERT": 0, "MATH": 8, "INCREMENT": 13, "SEND": 16, "SEND_NEXT": 18,
                    "EXCHANGE": 24, "WAIT_READY": 32, "EXPIRED": 36, "TRACE": 40, "PULSE": 48,
                    "RELAY": 56, "OPEN_DRAIN": 64, "INVALID": 72, "RECEIVE": 80,
                    "LONG_WAIT": 88, "LOOP_TEST": 96, "AGAIN": 98, "PULSE16": 104,
                    "ROUTE": 112, "TX_ONLY": 120,
                },
                "sha256": "1ad8bff5ca2bcf8b265d6809aa14b53c1df5c285ed15c119ae7107204b710f07",
            },
            "parallel.asm": {
                "first8": [0x5100, 0x5630, 0x0003, 0x7000, 0x0005, 0x4302, 0x0000, 0x0000],
                "labels": {
                    "UART": 0, "U_BYTE": 2, "SPI": 8, "S_BYTE": 12, "WIDE": 20, "W_BYTE": 30,
                    "I2C": 36, "STOP": 69, "WRITE_BYTE": 79, "OUTBIT": 80, "READ_BYTE": 99,
                    "INBIT": 101, "CLOCK": 111, "NACK_FAILURE": 118, "TIMEOUT": 119,
                },
                "sha256": "1c6f9b50fc61ee9992a0851a58577be7b34dcbec88ebfa03aae19e8c9c2206db",
            },
            "protocols.asm": {
                "first8": [0x7600, 0x0000, 0x0000, 0x0000, 0x0003, 0x7A00, 0x0000, 0x0000],
                "labels": {
                    "DSHOT": 0, "SYNC": 4, "MODE0": 8, "MODE1": 16, "MODE2": 24, "MODE3": 32,
                    "HANDSHAKE": 40, "TIMEOUT": 48, "ALU": 52, "DONE": 71, "BAD_RETURN": 80,
                    "SHORT_PACKET": 84, "PWM": 88, "BRANCH": 92, "ONE_BYTE": 96,
                },
                "sha256": "73f630f454f646c92fb1827b2cb5cbcd396d2d8b0d36053a4a8307ea2a924572",
            },
        }
        for name, meta in expected_meta.items():
            path = REPO_ROOT / "programs" / name
            text = path.read_text(encoding="utf-8")
            words, labels = assemble(text, source_path=path)
            res = assemble_program(text, source_path=path)
            self.assertEqual(len(words), 128)
            self.assertEqual(res.words, words)
            self.assertEqual(res.used_words, 128)
            self.assertEqual(res.remaining_words, 0)
            self.assertEqual(words[:8], meta["first8"])
            digest = hashlib.sha256(struct.pack("<128H", *words)).hexdigest()
            self.assertEqual(digest, meta["sha256"])
            self.assertEqual(labels, meta["labels"])

    def test_package_import_supported(self) -> None:
        if str(REPO_ROOT) not in sys.path:
            sys.path.insert(0, str(REPO_ROOT))
        from tools import apex_asm as pkg_asm  # noqa: E402
        self.assertEqual(pkg_asm.assemble("HALT")[0], [0])


class TestEquAndExpressions(unittest.TestCase):
    def test_equ_syntaxes_and_operators(self) -> None:
        src = """
        .equ BASE, 10
        .equ SHIFTED = (1 << 4) | 0b0101
        .equ MASK 0xFF & ~0x0F
        .equ MATH_RES, ((BASE + 6) * 3 - 4) / 2 % 17 ^ (32 >> 2)
        .equ NEG_CHECK, -5 + 15
        .equ MON_PIN, G12
        .equ NONE_VAL, GPIO_NONE
        LDI BASE + 1
        LDI SHIFTED
        AND MASK
        LDI MATH_RES
        ADD NEG_CHECK
        MONITOR MON_PIN, DATA + 4
        LDI NONE_VAL
        LD SENSE
        WAIT1 SENSE
        HALT
        """
        res = assemble_program(src)
        self.assertEqual(res.words[0], 0x1000 | 11)
        self.assertEqual(res.words[1], 0x1000 | 21)
        self.assertEqual(res.words[2], 0x22F0)
        expected_math = (((10 + 6) * 3 - 4) // 2 % 17) ^ (32 >> 2)  # (22 % 17) ^ 8 = 5 ^ 8 = 13
        self.assertEqual(res.words[3], 0x1000 | expected_math)
        self.assertEqual(res.words[4], 0x200A)
        self.assertEqual(res.words[5], 0x9C04)
        self.assertEqual(res.words[6], 0x101F)
        self.assertEqual(res.words[7], 0x3008)  # LD SENSE -> reg 8
        self.assertEqual(res.words[8], 0x5620)  # WAIT1 SENSE -> role 2
        self.assertEqual(res.equates["BASE"], 10)
        self.assertEqual(res.equates["NONE_VAL"], 31)

    def test_equ_rejections(self) -> None:
        bad_programs = [
            ".equ A, 1\n.equ A, 2\nHALT",
            ".equ HALT, 1\nHALT",
            ".equ CLR, 1\nHALT",
            ".equ PORT_LOW, 1\nHALT",
            ".equ WAVE_UART, 1\nHALT",
            ".equ G0, 5\nHALT",
            ".equ DATA, 5\nHALT",
            ".equ SCRATCH0, 5\nHALT",
            ".equ UART, 5\nHALT",
            ".equ ORG, 5\nHALT",
            ".equ DIV0, 10 / 0\nHALT",
            ".equ MOD0, 10 % 0\nHALT",
            ".equ BAD_AST, __import__('os')\nHALT",
            ".equ BAD_BOOL, True\nHALT",
            ".equ BAD_STR, 'abc'\nHALT",
            ".equ UNDEF, NO_SUCH_SYM\nHALT",
        ]
        for src in bad_programs:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)


class TestPortDirectiveAndRoles(unittest.TestCase):
    def test_valid_ports_and_usage(self) -> None:
        src = """
        .port SDA, G0, BIDIR
        .port SCL, 7, BIDIR
        .port TX, G8, OUT
        .port MON_OUT, G14, OUT
        .port RX_IN, G15, IN
        .port GO_IN, 19, IN
        .port FLEX, G3
        .port UNUSED, GPIO_NONE
        MONITOR MON_OUT, 0
        LDI SDA + SCL + TX + RX_IN + GO_IN + FLEX + UNUSED
        HALT
        """
        res = assemble_program(src)
        self.assertEqual(res.ports["SDA"], {"pin": 0, "dir": "BIDIR"})
        self.assertEqual(res.ports["MON_OUT"], {"pin": 14, "dir": "OUT"})
        self.assertEqual(res.ports["RX_IN"], {"pin": 15, "dir": "IN"})
        self.assertEqual(res.ports["FLEX"], {"pin": 3, "dir": None})
        self.assertEqual(res.ports["UNUSED"], {"pin": 31, "dir": None})
        self.assertEqual(res.words[0], 0x9E00)
        self.assertEqual(res.words[1], 0x1000 | (0 + 7 + 8 + 15 + 19 + 3 + 31))

    def test_illegal_port_directions_rejected(self) -> None:
        bad_ports = [
            ".port P, G8, BIDIR\nHALT",
            ".port P, G15, BIDIR\nHALT",
            ".port P, GPIO_NONE, BIDIR\nHALT",
            ".port P, G15, OUT\nHALT",
            ".port P, GPIO_NONE, OUT\nHALT",
            ".port P, G8, IN\nHALT",
            ".port P, G14, IN\nHALT",
            ".port P, GPIO_NONE, IN\nHALT",
            ".port P, 20\nHALT",
            ".port P, G0, TRISTATE\nHALT",
            ".port P, G0, IN\n.port P, G1, IN\nHALT",
        ]
        for src in bad_ports:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)

    def test_physical_pins_rejected_as_roles(self) -> None:
        bad_role_uses = [
            "LOW G0",
            "HIGH G8",
            "FLOAT GPIO_NONE",
            "DRAIN 4",
            "SAMPLE G2",
            "WAIT0 G15",
            "PORT_LOW G0",
            "PORT_HIGH G8",
            "PORT_WAIT1 4",
            ".port MY_TX, G1, OUT\nLOW MY_TX",
            ".port MY_TX, G1, OUT\nPORT_HIGH MY_TX",
        ]
        for src in bad_role_uses:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)


class TestIncludeDirective(unittest.TestCase):
    def test_include_search_order_and_case_preservation(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            inc_dir = root / "IncDir"
            inc_dir.mkdir()
            sub_dir = root / "sub"
            sub_dir.mkdir()

            # Case-sensitive mixed-case include file inside sub_dir and inc_dir
            (sub_dir / "LocalDefs.Inc").write_text(".equ VAL_LOCAL, 7\n", encoding="utf-8")
            (inc_dir / "ExtraLib.Inc").write_text(
                ".macro EMIT_ADD x\n  ADD x\n.endm\n", encoding="utf-8"
            )
            main_file = sub_dir / "main.asm"
            main_src = (
                '.include "LocalDefs.Inc"\n'
                '.include "ExtraLib.Inc"\n'
                "LDI VAL_LOCAL\n"
                "EMIT_ADD 3\n"
                "HALT\n"
            )
            main_file.write_text(main_src, encoding="utf-8")

            res = assemble_program(main_src, source_path=main_file, include_dirs=[inc_dir])
            self.assertEqual(res.words, [0x1007, 0x2003, 0x0000])

    def test_include_missing_and_circular(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            a = root / "a.inc"
            b = root / "b.inc"
            a.write_text('.include "b.inc"\n', encoding="utf-8")
            b.write_text('.include "a.inc"\n', encoding="utf-8")

            with self.assertRaises(ValueError) as cm:
                assemble('.include "a.inc"\nHALT', source_path=root / "main.asm")
            self.assertIn("circular", str(cm.exception).lower())

            with self.assertRaises(ValueError):
                assemble('.include "nonexistent_file_xyz.inc"\nHALT', source_path=root / "main.asm")


class TestMacrosAndLocalLabels(unittest.TestCase):
    def test_macro_params_defaults_named_and_backslash(self) -> None:
        src = """
        .macro LOAD_ADD base, off=1, shift=0
            LDI (base) + (off)
            SHL \\shift
        .endm
        LOAD_ADD 10
        LOAD_ADD 10, 5, 2
        LOAD_ADD shift=3, base=4
        HALT
        """
        words, _ = assemble(src)
        self.assertEqual(words, [
            0x100B, 0x2500,
            0x100F, 0x2502,
            0x1005, 0x2503,
            0x0000,
        ])

    def test_word_boundary_and_comment_string_preservation(self) -> None:
        src = """
        .macro TEST_SUB val
            # val in comment should not break
            LDI val + 0x0F
            LDI 1 # val
        .endm
        TEST_SUB 5
        HALT
        """
        words, _ = assemble(src)
        self.assertEqual(words, [0x1014, 0x1001, 0x0000])

    def test_local_labels_unique_and_nested(self) -> None:
        src = """
        .macro SPIN n
            COUNT n
        @@loop:
            NOP
            LOOP @@loop
        .endm
        .macro OUTER k
            SPIN k
        @@loop:
            WAIT1 GO
            JERR @@loop
        .endm
        OUTER 2
        OUTER 4
        HALT
        """
        words, labels = assemble(src)
        # OUTER 2 -> SPIN 2 (COUNT 2 @0, NOP @1, LOOP 1 @2), WAIT1 GO @3, JERR 3 @4
        # OUTER 4 -> SPIN 4 (COUNT 4 @5, NOP @6, LOOP 6 @7), WAIT1 GO @8, JERR 8 @9
        # HALT @10
        self.assertEqual(words, [
            0xB002, 0x0001, 0xC001, 0x5630, 0x4503,
            0xB004, 0x0001, 0xC006, 0x5630, 0x4508,
            0x0000,
        ])
        self.assertEqual(len(labels), 4)

    def test_local_label_outside_macro_rejected(self) -> None:
        for src in ["@@bad: HALT", "JMP @@bad\nHALT"]:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)

    def test_macro_depth_limit_32(self) -> None:
        # Depth 32 (non-recursive chain M0 -> M1 -> ... -> M31) must succeed
        lines_32 = []
        for i in range(31, 0, -1):
            lines_32.append(f".macro M{i}\n  M{i-1}\n.endm")
        lines_32.append(".macro M0\n  HALT\n.endm")
        # Calling M31 -> M30 -> ... -> M0 has stack depth 32 at M0
        lines_32.append("M31")
        words, _ = assemble("\n".join(lines_32))
        self.assertEqual(words, [0x0000])

        # Depth 33 (> 32) must fail with recursion error and call stack
        lines_33 = [f".macro M{i}\n  M{i-1}\n.endm" for i in range(32, 0, -1)]
        lines_33.append(".macro M0\n  HALT\n.endm")
        lines_33.append("M32")
        with self.assertRaises(ValueError) as cm:
            assemble("\n".join(lines_33))
        self.assertIn("MAX_MACRO_DEPTH", str(cm.exception))

        # Direct recursion must also be caught cleanly
        with self.assertRaises(ValueError):
            assemble(".macro REC\n  REC\n.endm\nREC")

    def test_macro_syntax_and_arity_errors(self) -> None:
        bad = [
            ".macro UNCLOSED\n  NOP",
            ".endm\nHALT",
            ".macro DUP\n  NOP\n.endm\n.macro DUP\n  HALT\n.endm\nHALT",
            ".macro LDI x\n  NOP\n.endm\nHALT",
            ".macro BAD_DEF a=1, b\n  NOP\n.endm\nHALT",
            ".macro NEED1 a\n  LDI a\n.endm\nNEED1",
            ".macro NEED1 a\n  LDI a\n.endm\nNEED1 1, 2",
            ".macro NEED1 a\n  LDI a\n.endm\nNEED1 b=1",
            ".macro NEED2 a, b\n  LDI a\n.endm\nNEED2 a=1, 2",
            ".macro NEED1 a\n  LDI a\n.endm\nNEED1 1, a=2",
        ]
        for src in bad:
            with self.subTest(src=src):
                with self.assertRaises(ValueError):
                    assemble(src)


class TestPredefinedMacrosAndEquivalence(unittest.TestCase):
    def test_all_predefined_macros_and_wave_aliases(self) -> None:
        macro_src = """
        CLR
        INC
        DEC
        NOT
        CMP 42
        SAVE SCRATCH2
        LOAD ERROR
        BSET_EVT 7
        BCLR_EVT 7
        PORT_LOW DATA
        PORT_HIGH SIDE
        PORT_FLOAT DATA
        PORT_DRAIN SIDE
        PORT_READ SENSE
        PORT_WAIT0 GO
        PORT_WAIT1 SENSE
        PORT_WRITE DATA, 0
        PORT_WRITE SIDE, 1
        PORT_OD_WRITE_BIT
        PORT_OD_READ_BIT
        PORT_CS_ASSERT
        PORT_CS_RELEASE
        WAVE_UART
        WAVE_SPI0
        WAVE_SPI1
        WAVE_SPI2
        WAVE_SPI3
        WAVE_RX
        WAVE_PWM8
        WAVE_PWM16
        WAVE_MANCH
        WAVE_PAIR
        WAVE_SYNC
        HALT
        """
        raw_src = """
        LDI 0
        ADD 1
        SUB 1
        XOR 255
        EQ 42
        ST 2
        LD ERROR
        SIGNAL 7
        ACK 7
        LOW DATA
        HIGH SIDE
        FLOAT DATA
        DRAIN SIDE
        SAMPLE SENSE
        WAIT0 GO
        WAIT1 SENSE
        LOW DATA
        HIGH SIDE
        ODBIT
        INBIT
        CSLOW
        CSHIGH
        WAVE UART
        WAVE SPI0
        WAVE SPI1
        WAVE SPI2
        WAVE SPI3
        WAVE RX
        WAVE PWM8
        WAVE PWM16
        WAVE MANCHESTER
        WAVE PAIR
        WAVE SYNC
        HALT
        """
        self.assertEqual(assemble(macro_src)[0], assemble(raw_src)[0])

    def test_port_write_rejects_non_binary_values(self) -> None:
        for bad in ["PORT_WRITE DATA, 2", "PORT_WRITE DATA, -1", "PORT_WRITE SENSE, 1"]:
            with self.subTest(bad=bad):
                with self.assertRaises(ValueError):
                    assemble(bad)

    def test_macro_equivalence_against_handwritten_uart_loop(self) -> None:
        macro_prog = """
        .macro SEND_UART_PKT
            PORT_WRITE DATA, 1
            PORT_WAIT1 GO
        @@next_b:
            GET
            WAVE_UART
            NEXT
            MORE @@next_b
            HALT
        .endm
        SEND_UART_PKT
        """
        hand_prog = """
            HIGH DATA
            WAIT1 GO
        u_byte:
            GET
            WAVE UART
            NEXT
            MORE u_byte
            HALT
        """
        self.assertEqual(assemble(macro_prog)[0], assemble(hand_prog)[0])


class TestBoundsForwardRefsAndReturnLink(unittest.TestCase):
    def test_forward_references_and_org(self) -> None:
        src = """
        .equ START_OFF, 4
        JMP target
        HALT
        .org START_OFF
        target: LDI 0x55
        JMP done + 0
        done: HALT
        """
        words, labels = assemble(src)
        self.assertEqual(labels, {"TARGET": 4, "DONE": 6})
        self.assertEqual(words, [0x4004, 0x0000, 0x0000, 0x0000, 0x1055, 0x4006, 0x0000])

    def test_imem_bounds(self) -> None:
        with self.assertRaises(ValueError):
            assemble("")
        with self.assertRaises(ValueError):
            assemble("# comment only\n")
        # Exactly 128 words succeeds
        ok_128 = "\n".join(["NOP"] * 127 + ["HALT"])
        self.assertEqual(len(assemble(ok_128)[0]), 128)
        # 129 words fails
        bad_129 = "\n".join(["NOP"] * 129)
        with self.assertRaises(ValueError):
            assemble(bad_129)
        # Non-monotonic .org fails
        with self.assertRaises(ValueError):
            assemble(".org 10\nNOP\n.org 10\nHALT")

    def test_static_return_link_check(self) -> None:
        # Valid CALL -> RET with conditional JERR -> FAIL and LOOP -> RET
        valid_sub = """
        CALL sub1
        HALT
        sub1: COUNT 4
        loop_l: NOP
        JERR err
        LOOP loop_l
        RET
        err: FAIL 1
        """
        assemble(valid_sub)

        # Standalone RET (as in protocols.asm) allowed when unreachable from CALL
        assemble("bad_return: RET")

        # Direct nested CALL inside subroutine -> reject
        with self.assertRaises(ValueError):
            assemble("CALL a\nHALT\na: CALL b\nRET\nb: RET")

        # Nested CALL reachable via JMP inside subroutine -> reject
        with self.assertRaises(ValueError):
            assemble("CALL a\nHALT\na: JMP c\nc: CALL b\nRET\nb: RET")

        # Nested CALL reachable via conditional branch -> reject
        with self.assertRaises(ValueError):
            assemble("CALL a\nHALT\na: JZ c\nRET\nc: CALL b\nRET\nb: RET")

        # Self-recursive CALL -> reject
        with self.assertRaises(ValueError):
            assemble("CALL a\nHALT\na: CALL a\nRET")

        # CALL -> FORWARD stops path without flagging subsequent unreachable CALL
        assemble("CALL a\nHALT\na: FORWARD 1\nCALL a")

        # CALL -> LOOP -> CALL nested rejection
        with self.assertRaises(ValueError):
            assemble("CALL a\nHALT\na: COUNT 2\nl: LOOP l\nCALL b\nRET\nb: RET")

        # CALL at PC 127 -> reject
        at_127 = ".org 126\nsub: RET\nCALL sub"
        with self.assertRaises(ValueError):
            assemble(at_127)


class TestListingAndCLI(unittest.TestCase):
    def test_listing_format_and_cli(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            src = root / "prog.asm"
            out_hex = root / "prog.hex"
            out_bin = root / "prog.bin"
            out_lst = root / "prog.lst"
            src.write_text(
                ".equ VAL, 0x12\n"
                ".macro PUT_VAL x\n"
                "  LDI x\n"
                "  PUT\n"
                ".endm\n"
                "PUT_VAL VAL\n"
                "HALT\n",
                encoding="utf-8",
            )
            p1 = subprocess.run(
                [sys.executable, str(TOOLS_DIR / "apex_asm.py"), str(src), "-o", str(out_hex), "--hex", "--list", str(out_lst)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(p1.returncode, 0, p1.stderr)
            self.assertEqual(out_hex.read_text(encoding="ascii").splitlines(), ["1012", "0004", "0000"])
            lst = out_lst.read_text(encoding="utf-8")
            self.assertIn("000  | 0001000000010010 | 1012", lst)
            self.assertIn("PUT_VAL@prog.asm:6", lst)
            self.assertIn("IMEM Utilization: 3 / 128 words", lst)
            self.assertIn("Remaining: 125 words", lst)

            p2 = subprocess.run(
                [sys.executable, str(TOOLS_DIR / "apex_asm.py"), str(src), "-o", str(out_bin)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(p2.returncode, 0, p2.stderr)
            self.assertEqual(struct.unpack("<3H", out_bin.read_bytes()), (0x1012, 0x0004, 0x0000))


if __name__ == "__main__":
    suite = unittest.defaultTestLoader.loadTestsFromModule(sys.modules[__name__])
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)
    if not result.wasSuccessful():
        sys.exit(1)
    print(f"PASS: assembler unit/regression suite ({result.testsRun} tests)")
