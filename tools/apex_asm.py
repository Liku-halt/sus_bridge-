"""APEX V3 extended macro assembler. Input is UTF-8 text, output is raw little-endian or readmemh."""
from __future__ import annotations

import argparse
import ast
from dataclasses import dataclass, field
from pathlib import Path
import re
import struct
from typing import Any

try:
    import apex_isa_defs
except ImportError:
    from tools import apex_isa_defs

SIMPLE = list(apex_isa_defs.SIMPLE)
ALU = list(apex_isa_defs.ALU)
BRANCH = list(apex_isa_defs.BRANCH)
PIN = list(apex_isa_defs.PIN)
ROLES = dict(apex_isa_defs.ROLES)
WAVES = dict(apex_isa_defs.WAVES)
REGS = dict(apex_isa_defs.REGS)
CONFIG = dict(apex_isa_defs.CONFIG)
OPCODES = dict(apex_isa_defs.OPCODES)
FAULT_CODES = dict(apex_isa_defs.FAULT_CODES)
INSTRUCTIONS_58 = list(apex_isa_defs.INSTRUCTIONS_58)

REPO_ROOT = Path(__file__).resolve().parents[1]
IMEM_WORDS = CONFIG["imem_words"]
MAX_MACRO_DEPTH = 32

GPIO_CONSTANTS: dict[str, int] = {f"G{i}": i for i in range(CONFIG["gpio_total"])}
GPIO_CONSTANTS["GPIO_NONE"] = CONFIG["gpio_none"]

PIN_BUILTIN_NAMES: set[str] = set(GPIO_CONSTANTS.keys())

PREDEFINED_CORE_MACROS = {
    "CLR", "INC", "DEC", "NOT", "CMP", "SAVE", "LOAD", "BSET_EVT", "BCLR_EVT",
}
PREDEFINED_PORT_MACROS = {
    "PORT_LOW", "PORT_HIGH", "PORT_FLOAT", "PORT_DRAIN",
    "PORT_READ", "PORT_WAIT0", "PORT_WAIT1", "PORT_WRITE",
    "PORT_OD_WRITE_BIT", "PORT_OD_READ_BIT", "PORT_CS_ASSERT", "PORT_CS_RELEASE",
}
PREDEFINED_WAVE_ALIASES: dict[str, str] = {
    "WAVE_UART": "UART",
    "WAVE_SPI0": "SPI0",
    "WAVE_SPI1": "SPI1",
    "WAVE_SPI2": "SPI2",
    "WAVE_SPI3": "SPI3",
    "WAVE_RX": "RX",
    "WAVE_PWM8": "PWM8",
    "WAVE_PWM16": "PWM16",
    "WAVE_MANCH": "MANCHESTER",
    "WAVE_PAIR": "PAIR",
    "WAVE_SYNC": "SYNC",
}

HARDWARE_MNEMONICS: set[str] = (
    set(SIMPLE)
    | {"LDI"}
    | set(ALU)
    | {"LD", "ST"}
    | set(BRANCH)
    | set(PIN)
    | {"DELAY", "WAVE", "SIGNAL", "ACK", "MONITOR", "FORWARD", "COUNT", "LOOP", "FAIL"}
)
DIRECTIVE_KEYWORDS: set[str] = {"EQU", "PORT", "INCLUDE", "MACRO", "ENDM", "ORG"}
BUILTIN_SYMBOL_NAMES: set[str] = (
    set(GPIO_CONSTANTS.keys())
    | set(ROLES.keys())
    | set(REGS.keys())
    | set(WAVES.keys())
    | {"IN", "OUT", "BIDIR"}
)
RESERVED_KEYWORDS: set[str] = (
    HARDWARE_MNEMONICS
    | PREDEFINED_CORE_MACROS
    | PREDEFINED_PORT_MACROS
    | set(PREDEFINED_WAVE_ALIASES.keys())
    | DIRECTIVE_KEYWORDS
    | BUILTIN_SYMBOL_NAMES
)
RESERVED_MACRO_NAMES: set[str] = (
    HARDWARE_MNEMONICS
    | PREDEFINED_CORE_MACROS
    | PREDEFINED_PORT_MACROS
    | set(PREDEFINED_WAVE_ALIASES.keys())
    | DIRECTIVE_KEYWORDS
)

VALID_IDENT_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
LABEL_PREFIX_RE = re.compile(r'^\s*([^\s"]+?)\s*:(.*)$')
EQU_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)\s*(?:,|=|\s)\s*(.+)$")
INCLUDE_RE = re.compile(r'^"([^"]+)"$')
PARAM_TOKEN_RE = re.compile(
    r"\\([A-Za-z_][A-Za-z0-9_]*)|(?<![A-Za-z0-9_@\\])([A-Za-z_][A-Za-z0-9_]*)(?![A-Za-z0-9_])"
)
LOCAL_LABEL_RE = re.compile(r"@@([A-Za-z_][A-Za-z0-9_]*)")

ROLE_NAME_BY_VAL = {0: "DATA", 1: "SIDE", 2: "SENSE", 3: "GO"}


@dataclass
class MacroDef:
    name: str
    params: list[tuple[str, str | None]]
    body: list[tuple[str, str, int]]  # (raw_line, source_file, source_line)
    defined_file: str
    defined_line: int


@dataclass
class PreprocessedLine:
    code: str
    original: str
    source_file: str
    source_line: int
    macro_stack: list[dict[str, Any]] = field(default_factory=list)


class _DictAccessMixin:
    def __getitem__(self, key: str) -> Any:
        try:
            return getattr(self, key)
        except AttributeError as exc:
            raise KeyError(key) from exc

    def get(self, key: str, default: Any = None) -> Any:
        return getattr(self, key, default)

    def __contains__(self, key: str) -> bool:
        return hasattr(self, key) and not key.startswith("_")


@dataclass
class ListingEntry(_DictAccessMixin):
    addr: int
    word: int
    binary: str
    hex: str
    source_file: str
    source_line: int
    macro_stack: list[dict[str, Any]]
    expanded: str
    original: str


@dataclass
class AssemblyResult(_DictAccessMixin):
    words: list[int]
    labels: dict[str, int]
    equates: dict[str, int]
    ports: dict[str, dict[str, Any]]
    listing: list[ListingEntry]
    used_words: int
    remaining_words: int

    def format_listing(self) -> str:
        lines = [
            "Addr | Binary           | Hex  | Source                           | Expanded                 | Original",
            "-----+------------------+------+----------------------------------+--------------------------+---------",
        ]
        for entry in self.listing:
            src_name = Path(entry.source_file).name if entry.source_file not in ("<string>", "<generated>") else entry.source_file
            src_loc = f"{src_name}:{entry.source_line}"
            if entry.macro_stack:
                stack_str = "->".join(
                    f"{m['macro']}@{Path(m['file']).name}:{m['line']}"
                    for m in entry.macro_stack
                )
                src_loc = f"{src_loc} [{stack_str}]"
            lines.append(
                f"{entry.addr:03d}  | {entry.binary} | {entry.hex} | "
                f"{src_loc:<32} | {entry.expanded:<24} | {entry.original.strip()}"
            )
        lines.append("")
        lines.append(f"IMEM Utilization: {self.used_words} / {IMEM_WORDS} words")
        lines.append(f"Remaining: {self.remaining_words} words")
        if self.labels:
            lines.append("Labels: " + ", ".join(f"{k}={v}" for k, v in self.labels.items()))
        if self.equates:
            lines.append("Equates: " + ", ".join(f"{k}={v}" for k, v in self.equates.items()))
        if self.ports:
            lines.append(
                "Ports: "
                + ", ".join(
                    f"{k}=G{v['pin']}({v['dir'] or 'ANY'})"
                    if v["pin"] != CONFIG["gpio_none"]
                    else f"{k}=GPIO_NONE"
                    for k, v in self.ports.items()
                )
            )
        return "\n".join(lines) + "\n"


def _strip_comment(raw: str) -> str:
    in_quote = False
    for idx, ch in enumerate(raw):
        if ch == '"':
            in_quote = not in_quote
        elif not in_quote and ch in ("#", ";"):
            return raw[:idx]
    return raw


def _split_top_level(text: str, delimiter: str = ",") -> list[str]:
    parts: list[str] = []
    cur: list[str] = []
    depth = 0
    in_quote = False
    for ch in text:
        if ch == '"':
            in_quote = not in_quote
            cur.append(ch)
        elif not in_quote:
            if ch == "(":
                depth += 1
                cur.append(ch)
            elif ch == ")":
                depth -= 1
                if depth < 0:
                    raise ValueError(f"unbalanced parentheses in '{text}'")
                cur.append(ch)
            elif ch == delimiter and depth == 0:
                parts.append("".join(cur).strip())
                cur = []
            else:
                cur.append(ch)
        else:
            cur.append(ch)
    if in_quote:
        raise ValueError(f"unterminated string literal in '{text}'")
    if depth != 0:
        raise ValueError(f"unbalanced parentheses in '{text}'")
    parts.append("".join(cur).strip())
    return parts


def _split_operands(text: str) -> list[str]:
    stripped = text.strip()
    if not stripped:
        return []
    parts = _split_top_level(stripped, ",")
    if any(p == "" for p in parts):
        raise ValueError(f"empty operand in '{text}'")
    return parts


def _has_outside_strings(text: str, needle: str) -> bool:
    in_quote = False
    i = 0
    nlen = len(needle)
    while i < len(text):
        ch = text[i]
        if ch == '"':
            in_quote = not in_quote
            i += 1
        elif not in_quote and text.startswith(needle, i):
            return True
        else:
            i += 1
    return False


def _transform_outside_strings(text: str, fn) -> str:
    out: list[str] = []
    buf: list[str] = []
    in_quote = False
    for ch in text:
        if ch == '"':
            if in_quote:
                buf.append(ch)
                out.append("".join(buf))
                buf = []
                in_quote = False
            else:
                if buf:
                    out.append(fn("".join(buf)))
                    buf = []
                buf.append(ch)
                in_quote = True
        else:
            buf.append(ch)
    if buf:
        if in_quote:
            out.append("".join(buf))
        else:
            out.append(fn("".join(buf)))
    return "".join(out)


def _substitute_macro_params(code: str, param_map: dict[str, str]) -> str:
    if not param_map:
        return code

    def _repl_segment(seg: str) -> str:
        def _repl(match: re.Match[str]) -> str:
            tok = match.group(1) if match.group(1) is not None else match.group(2)
            upper = tok.upper()
            if upper in param_map:
                return param_map[upper]
            return match.group(0)

        return PARAM_TOKEN_RE.sub(_repl, seg)

    return _transform_outside_strings(code, _repl_segment)


def _mangle_local_labels(code: str, exp_id: int) -> str:
    def _repl_segment(seg: str) -> str:
        mangled = LOCAL_LABEL_RE.sub(lambda m: f"__M{exp_id}_{m.group(1).upper()}", seg)
        if "@@" in mangled:
            raise ValueError(f"invalid local label syntax near '@@' in '{code}'")
        return mangled

    return _transform_outside_strings(code, _repl_segment)


def _eval_ast_node(
    node: ast.AST,
    symbols: dict[str, int],
    forbidden_names: set[str] | None,
    expr_text: str,
) -> int:
    if isinstance(node, ast.Expression):
        return _eval_ast_node(node.body, symbols, forbidden_names, expr_text)
    if isinstance(node, ast.Constant):
        if isinstance(node.value, bool) or not isinstance(node.value, int):
            raise ValueError(f"non-integer literal in expression '{expr_text}'")
        return int(node.value)
    if isinstance(node, ast.Name):
        name = node.id.upper()
        if forbidden_names and name in forbidden_names:
            raise ValueError(f"physical pin/port '{node.id}' cannot be used where a 2-bit role is expected")
        if name not in symbols:
            raise ValueError(f"undefined symbol '{node.id}' in expression '{expr_text}'")
        return int(symbols[name])
    if isinstance(node, ast.UnaryOp):
        val = _eval_ast_node(node.operand, symbols, forbidden_names, expr_text)
        if isinstance(node.op, ast.UAdd):
            return +val
        if isinstance(node.op, ast.USub):
            return -val
        if isinstance(node.op, ast.Invert):
            return ~val
        raise ValueError(f"unsupported unary operator in '{expr_text}'")
    if isinstance(node, ast.BinOp):
        left = _eval_ast_node(node.left, symbols, forbidden_names, expr_text)
        right = _eval_ast_node(node.right, symbols, forbidden_names, expr_text)
        if isinstance(node.op, ast.Add):
            return left + right
        if isinstance(node.op, ast.Sub):
            return left - right
        if isinstance(node.op, ast.Mult):
            return left * right
        if isinstance(node.op, (ast.Div, ast.FloorDiv)):
            if right == 0:
                raise ValueError(f"division by zero in '{expr_text}'")
            return left // right
        if isinstance(node.op, ast.Mod):
            if right == 0:
                raise ValueError(f"modulo by zero in '{expr_text}'")
            return left % right
        if isinstance(node.op, ast.LShift):
            if right < 0 or right > 64:
                raise ValueError(f"invalid shift count {right} in '{expr_text}'")
            return left << right
        if isinstance(node.op, ast.RShift):
            if right < 0 or right > 64:
                raise ValueError(f"invalid shift count {right} in '{expr_text}'")
            return left >> right
        if isinstance(node.op, ast.BitAnd):
            return left & right
        if isinstance(node.op, ast.BitOr):
            return left | right
        if isinstance(node.op, ast.BitXor):
            return left ^ right
        raise ValueError(f"unsupported binary operator in '{expr_text}'")
    raise ValueError(f"unsupported expression syntax '{expr_text}'")


def eval_expr(
    expr_text: str,
    symbols: dict[str, int],
    forbidden_names: set[str] | None = None,
) -> int:
    cleaned = expr_text.strip()
    if not cleaned:
        raise ValueError("empty expression")
    try:
        tree = ast.parse(cleaned, mode="eval")
    except SyntaxError as exc:
        raise ValueError(f"invalid expression '{expr_text}'") from exc
    return _eval_ast_node(tree, symbols, forbidden_names, expr_text)


def _format_loc(source_file: str, source_line: int, macro_stack: list[dict[str, Any]] | None = None) -> str:
    base = f"{source_file}:{source_line}"
    if macro_stack:
        chain = " -> ".join(f"{m['macro']}({m['file']}:{m['line']})" for m in macro_stack)
        return f"{base} [macro stack: {chain}]"
    return base


class _Preprocessor:
    def __init__(self, include_dirs: list[Path] | None = None):
        self.user_include_dirs: list[Path] = [Path(d) for d in (include_dirs or [])]
        self.macros: dict[str, MacroDef] = {}
        self.expansion_counter = 0
        self.output: list[PreprocessedLine] = []

    def _resolve_include(
        self,
        inc_rel: str,
        current_file: Path | None,
        include_stack: list[Path],
        caller_loc: str,
    ) -> Path:
        inc_path = Path(inc_rel)
        if inc_path.is_absolute():
            if inc_path.is_file():
                return inc_path.resolve()
            raise ValueError(f"{caller_loc}: include file not found: '{inc_rel}'")

        search_dirs: list[Path] = []
        if current_file is not None:
            search_dirs.append(current_file.parent)
        search_dirs.extend(self.user_include_dirs)
        search_dirs.append(REPO_ROOT / "programs")
        search_dirs.append(REPO_ROOT / "programs" / "lib")

        for directory in search_dirs:
            candidate = directory / inc_path
            if candidate.is_file():
                return candidate.resolve()

        searched = ", ".join(str(d) for d in search_dirs)
        stack_str = " -> ".join(str(p) for p in include_stack)
        raise ValueError(
            f"{caller_loc}: include file not found: '{inc_rel}' "
            f"(searched: [{searched}]" + (f", include stack: {stack_str}" if stack_str else "") + ")"
        )

    def _parse_macro_header(self, rest: str, loc: str) -> tuple[str, list[tuple[str, str | None]]]:
        parts = rest.strip().split(None, 1)
        if not parts:
            raise ValueError(f"{loc}: .macro requires a name")
        name_raw = parts[0]
        if not VALID_IDENT_RE.fullmatch(name_raw):
            raise ValueError(f"{loc}: invalid macro name '{name_raw}'")
        name = name_raw.upper()
        if name in RESERVED_MACRO_NAMES:
            raise ValueError(f"{loc}: .macro cannot shadow reserved keyword '{name}'")
        if name in self.macros:
            prev = self.macros[name]
            raise ValueError(
                f"{loc}: duplicate .macro '{name}' (previously defined at {prev.defined_file}:{prev.defined_line})"
            )

        params: list[tuple[str, str | None]] = []
        seen_params: set[str] = set()
        saw_default = False
        if len(parts) > 1 and parts[1].strip():
            raw_params = _split_operands(parts[1])
            for item in raw_params:
                if "=" in item:
                    eq_parts = _split_top_level(item, "=")
                    if len(eq_parts) != 2 or not eq_parts[0] or not eq_parts[1]:
                        raise ValueError(f"{loc}: invalid macro parameter default '{item}'")
                    pname_raw, pdefault = eq_parts[0], eq_parts[1]
                    if not VALID_IDENT_RE.fullmatch(pname_raw):
                        raise ValueError(f"{loc}: invalid macro parameter name '{pname_raw}'")
                    pname = pname_raw.upper()
                    if pname in seen_params:
                        raise ValueError(f"{loc}: duplicate macro parameter '{pname}'")
                    seen_params.add(pname)
                    saw_default = True
                    params.append((pname, pdefault))
                else:
                    if not VALID_IDENT_RE.fullmatch(item):
                        raise ValueError(f"{loc}: invalid macro parameter name '{item}'")
                    pname = item.upper()
                    if pname in seen_params:
                        raise ValueError(f"{loc}: duplicate macro parameter '{pname}'")
                    if saw_default:
                        raise ValueError(
                            f"{loc}: non-default parameter '{pname}' cannot follow default parameter"
                        )
                    seen_params.add(pname)
                    params.append((pname, None))
        return name, params

    def _bind_macro_args(self, macro: MacroDef, arg_text: str, loc: str) -> dict[str, str]:
        raw_args = _split_operands(arg_text) if arg_text.strip() else []
        bound: dict[str, str] = {}
        param_names = [p for p, _ in macro.params]
        saw_kw = False
        pos_idx = 0

        for item in raw_args:
            eq_parts = _split_top_level(item, "=")
            if len(eq_parts) > 2:
                raise ValueError(f"{loc}: invalid macro argument '{item}'")
            if len(eq_parts) == 2:
                saw_kw = True
                k_raw, val = eq_parts[0], eq_parts[1]
                if not VALID_IDENT_RE.fullmatch(k_raw) or not val:
                    raise ValueError(f"{loc}: invalid keyword argument '{item}'")
                k = k_raw.upper()
                if k not in param_names:
                    raise ValueError(f"{loc}: unknown parameter '{k}' for macro '{macro.name}'")
                if k in bound:
                    raise ValueError(f"{loc}: duplicate value for parameter '{k}' in macro '{macro.name}'")
                bound[k] = val
            else:
                if saw_kw:
                    raise ValueError(
                        f"{loc}: positional argument '{item}' follows keyword argument in macro '{macro.name}'"
                    )
                if pos_idx >= len(macro.params):
                    raise ValueError(
                        f"{loc}: too many arguments for macro '{macro.name}' "
                        f"(expected at most {len(macro.params)}, got {len(raw_args)})"
                    )
                bound[param_names[pos_idx]] = item
                pos_idx += 1

        for pname, default in macro.params:
            if pname not in bound:
                if default is None:
                    raise ValueError(
                        f"{loc}: missing required parameter '{pname}' for macro '{macro.name}'"
                    )
                bound[pname] = default

        return bound

    def _expand_macro(
        self,
        macro: MacroDef,
        arg_text: str,
        call_file: str,
        call_line: int,
        macro_stack: list[dict[str, Any]],
    ) -> None:
        loc = _format_loc(call_file, call_line, macro_stack)
        if len(macro_stack) >= MAX_MACRO_DEPTH:
            raise ValueError(
                f"{loc}: macro recursion depth exceeded MAX_MACRO_DEPTH ({MAX_MACRO_DEPTH}) calling '{macro.name}'"
            )
        bound = self._bind_macro_args(macro, arg_text, loc)
        self.expansion_counter += 1
        exp_id = self.expansion_counter
        new_stack = [*macro_stack, {"macro": macro.name, "file": call_file, "line": call_line}]

        for raw_body_line, def_file, def_line in macro.body:
            code = _strip_comment(raw_body_line).strip()
            if not code:
                continue
            try:
                sub = _substitute_macro_params(code, bound)
                sub = _mangle_local_labels(sub, exp_id)
            except ValueError as exc:
                raise ValueError(f"{_format_loc(def_file, def_line, new_stack)}: {exc}") from exc

            self._emit_or_expand(sub, raw_body_line, def_file, def_line, new_stack)

    def _emit_or_expand(
        self,
        code: str,
        original: str,
        source_file: str,
        source_line: int,
        macro_stack: list[dict[str, Any]],
    ) -> None:
        rest = code.strip()
        if not rest:
            return

        label_part = ""
        m = LABEL_PREFIX_RE.match(rest)
        if m:
            label_part = m.group(1).strip()
            rest = m.group(2).strip()
            if not rest:
                self.output.append(
                    PreprocessedLine(
                        code=f"{label_part}:",
                        original=original,
                        source_file=source_file,
                        source_line=source_line,
                        macro_stack=list(macro_stack),
                    )
                )
                return

        parts = rest.split(None, 1)
        op_upper = parts[0].upper()
        arg_text = parts[1].strip() if len(parts) > 1 else ""

        if op_upper in self.macros:
            if label_part:
                self.output.append(
                    PreprocessedLine(
                        code=f"{label_part}:",
                        original=original,
                        source_file=source_file,
                        source_line=source_line,
                        macro_stack=list(macro_stack),
                    )
                )
            self._expand_macro(self.macros[op_upper], arg_text, source_file, source_line, macro_stack)
        else:
            final_code = f"{label_part}: {rest}" if label_part else rest
            self.output.append(
                PreprocessedLine(
                    code=final_code,
                    original=original,
                    source_file=source_file,
                    source_line=source_line,
                    macro_stack=list(macro_stack),
                )
            )

    def process_text(
        self,
        text: str,
        source_file: str,
        current_file: Path | None,
        include_stack: list[Path],
    ) -> None:
        active_macro: MacroDef | None = None

        for line_no, raw in enumerate(text.splitlines(), 1):
            loc = f"{source_file}:{line_no}"
            code = _strip_comment(raw).strip()

            if active_macro is not None:
                if code:
                    first = code.split(None, 1)
                    head = first[0].upper()
                    if head == ".ENDM":
                        if len(first) > 1 and first[1].strip():
                            raise ValueError(f"{loc}: .endm takes no arguments")
                        self.macros[active_macro.name] = active_macro
                        active_macro = None
                        continue
                    if head == ".MACRO":
                        raise ValueError(f"{loc}: nested .macro definition inside '{active_macro.name}' is not allowed")
                    if head == ".INCLUDE":
                        raise ValueError(f"{loc}: .include inside .macro body is not supported")
                active_macro.body.append((raw, source_file, line_no))
                continue

            if not code:
                continue

            parts = code.split(None, 1)
            head = parts[0].upper()
            rest = parts[1].strip() if len(parts) > 1 else ""

            if head == ".ENDM":
                raise ValueError(f"{loc}: orphan .endm without matching .macro")

            if head == ".MACRO":
                mname, mparams = self._parse_macro_header(rest, loc)
                active_macro = MacroDef(
                    name=mname,
                    params=mparams,
                    body=[],
                    defined_file=source_file,
                    defined_line=line_no,
                )
                continue

            if head == ".INCLUDE":
                inc_m = INCLUDE_RE.fullmatch(rest)
                if not inc_m:
                    raise ValueError(f'{loc}: .include requires a quoted path like .include "file.inc"')
                inc_rel = inc_m.group(1)
                resolved = self._resolve_include(inc_rel, current_file, include_stack, loc)
                if resolved in include_stack:
                    chain = " -> ".join([*(str(p) for p in include_stack), str(resolved)])
                    raise ValueError(f"{loc}: circular .include detected: {chain}")
                inc_text = resolved.read_text(encoding="utf-8")
                self.process_text(inc_text, str(resolved), resolved, [*include_stack, resolved])
                continue

            if _has_outside_strings(code, "@@"):
                raise ValueError(f"{loc}: local label '@@...' used outside .macro/.endm")

            self._emit_or_expand(code, raw, source_file, line_no, [])

        if active_macro is not None:
            raise ValueError(
                f"{active_macro.defined_file}:{active_macro.defined_line}: "
                f"missing .endm for .macro '{active_macro.name}'"
            )


def _check_range(val: int, minimum: int, limit: int, desc: str) -> int:
    if not minimum <= val <= limit:
        raise ValueError(f"{desc} ({val}) outside {minimum}..{limit}")
    return val


def _validate_symbol_name(name_raw: str, loc: str, defined: set[str]) -> str:
    if not VALID_IDENT_RE.fullmatch(name_raw):
        raise ValueError(f"{loc}: invalid symbol name '{name_raw}'")
    name = name_raw.upper()
    if name in RESERVED_KEYWORDS:
        raise ValueError(f"{loc}: symbol '{name}' cannot shadow reserved mnemonic/keyword")
    if name in defined:
        raise ValueError(f"{loc}: duplicate symbol '{name}'")
    return name


def _check_single_level_return_link(words: list[int], line_infos: list[dict[str, Any]]) -> None:
    call_op = OPCODES["BR"]
    call_sub = BRANCH.index("CALL")
    jmp_sub = BRANCH.index("JMP")
    cond_subs = {BRANCH.index(b) for b in ("JZ", "JNZ", "MORE", "END", "JERR")}

    halt_word = SIMPLE.index("HALT")
    ret_word = SIMPLE.index("RET")
    forward_op = OPCODES["FORWARD"]
    loop_op = OPCODES["LOOP"]
    fail_op = OPCODES["FAIL"]

    for pc, w in enumerate(words):
        if ((w >> 12) & 0xF) == call_op and ((w >> 8) & 0xF) == call_sub:
            if pc == IMEM_WORDS - 1:
                info = line_infos[pc]
                raise ValueError(
                    f"{_format_loc(info['source_file'], info['source_line'], info['macro_stack'])}: "
                    f"CALL at PC {IMEM_WORDS - 1} overflows 7-bit hardware return link"
                )
            target = w & 0x7F
            visited: set[int] = set()
            worklist: list[int] = [target]
            while worklist:
                curr = worklist.pop()
                if curr in visited or curr >= len(words):
                    continue
                visited.add(curr)
                cw = words[curr]
                cop = (cw >> 12) & 0xF
                csub = (cw >> 8) & 0xF
                cimm7 = cw & 0x7F

                if cop == call_op and csub == call_sub:
                    caller_info = line_infos[pc]
                    nested_info = line_infos[curr]
                    raise ValueError(
                        f"{_format_loc(caller_info['source_file'], caller_info['source_line'], caller_info['macro_stack'])}: "
                        f"nested CALL at PC {curr} ({nested_info['source_file']}:{nested_info['source_line']}) "
                        f"is reachable from CALL at PC {pc} (single-level hardware return link)"
                    )

                if (cop == 0 and cw in (halt_word, ret_word)) or cop in (forward_op, fail_op):
                    continue
                if cop == call_op and csub == jmp_sub:
                    worklist.append(cimm7)
                elif cop == call_op and csub in cond_subs:
                    worklist.append(cimm7)
                    worklist.append(curr + 1)
                elif cop == loop_op:
                    worklist.append(cimm7)
                    worklist.append(curr + 1)
                else:
                    worklist.append(curr + 1)


def assemble_program(
    text: str,
    source_path: str | Path | None = None,
    include_dirs: list[str | Path] | None = None,
) -> AssemblyResult:
    if source_path is not None:
        src_p = Path(source_path)
        current_file = src_p.resolve()
        source_file_str = str(src_p)
        init_stack = [current_file]
    else:
        current_file = None
        source_file_str = "<string>"
        init_stack = []

    inc_paths = [Path(d) for d in (include_dirs or [])]
    prep = _Preprocessor(include_dirs=inc_paths)
    prep.process_text(text, source_file_str, current_file, init_stack)

    labels: dict[str, int] = {}
    equates: dict[str, int] = {}
    ports: dict[str, dict[str, Any]] = {}
    defined_symbols: set[str] = set()  # equates + ports
    pin_forbidden_for_role: set[str] = set(PIN_BUILTIN_NAMES)

    base_general_symbols: dict[str, int] = {}
    base_general_symbols.update(GPIO_CONSTANTS)
    base_general_symbols.update(WAVES)
    base_general_symbols.update(REGS)
    base_general_symbols.update(ROLES)

    def _current_symbols(extra: dict[str, int] | None = None, include_labels: bool = False) -> dict[str, int]:
        sym = dict(base_general_symbols)
        if include_labels:
            sym.update(labels)
        sym.update(equates)
        for pname, pinfo in ports.items():
            sym[pname] = pinfo["pin"]
        if extra:
            sym.update(extra)
        return sym

    # Pass 1: handle labels, .equ, .port, .org, and collect instruction entries
    ir_lines: list[dict[str, Any]] = []

    for pl in prep.output:
        loc = _format_loc(pl.source_file, pl.source_line, pl.macro_stack)
        line = pl.code.strip()

        m_lbl = LABEL_PREFIX_RE.match(line)
        if m_lbl:
            lbl_raw = m_lbl.group(1).strip()
            line = m_lbl.group(2).strip()
            lbl_upper = lbl_raw.upper()
            if not VALID_IDENT_RE.fullmatch(lbl_raw) or lbl_upper in labels or lbl_upper in defined_symbols:
                raise ValueError(f"{loc}: bad or duplicate label {lbl_upper}")
            labels[lbl_upper] = len(ir_lines)

        if not line:
            continue

        parts = line.split(None, 1)
        op = parts[0].upper()
        rest = parts[1].strip() if len(parts) > 1 else ""

        if op == ".EQU":
            m_equ = EQU_RE.fullmatch(rest)
            if not m_equ:
                raise ValueError(f"{loc}: .equ syntax is '.equ NAME, EXPR' or '.equ NAME = EXPR'")
            sym_name = _validate_symbol_name(m_equ.group(1), loc, defined_symbols | set(labels.keys()))
            try:
                val = eval_expr(m_equ.group(2), _current_symbols(include_labels=True))
            except ValueError as exc:
                raise ValueError(f"{loc}: {exc}") from exc
            equates[sym_name] = val
            defined_symbols.add(sym_name)
            continue

        if op == ".PORT":
            try:
                p_args = _split_operands(rest)
            except ValueError as exc:
                raise ValueError(f"{loc}: {exc}") from exc
            if len(p_args) not in (2, 3):
                raise ValueError(f"{loc}: .port requires 'NAME, PIN [, DIR]'")
            port_name = _validate_symbol_name(p_args[0], loc, defined_symbols | set(labels.keys()))
            try:
                pin_val = eval_expr(p_args[1], _current_symbols(include_labels=True))
            except ValueError as exc:
                raise ValueError(f"{loc}: {exc}") from exc
            gpio_none = CONFIG["gpio_none"]
            if not (0 <= pin_val <= CONFIG["gpio_total"] - 1 or pin_val == gpio_none):
                raise ValueError(f"{loc}: .port pin {pin_val} outside 0..19 or {gpio_none}")
            dir_val: str | None = None
            if len(p_args) == 3:
                dir_val = p_args[2].strip().upper()
                if dir_val == "BIDIR":
                    if not (CONFIG["gpio_bidir_start"] <= pin_val <= CONFIG["gpio_bidir_end"]):
                        raise ValueError(f"{loc}: illegal .port direction BIDIR on pin {pin_val} (allowed 0..7)")
                elif dir_val == "OUT":
                    if not (0 <= pin_val <= CONFIG["gpio_out_end"]):
                        raise ValueError(f"{loc}: illegal .port direction OUT on pin {pin_val} (allowed 0..14)")
                elif dir_val == "IN":
                    if not (
                        (CONFIG["gpio_bidir_start"] <= pin_val <= CONFIG["gpio_bidir_end"])
                        or (CONFIG["gpio_in_start"] <= pin_val <= CONFIG["gpio_in_end"])
                    ):
                        raise ValueError(f"{loc}: illegal .port direction IN on pin {pin_val} (allowed 0..7 or 15..19)")
                else:
                    raise ValueError(f"{loc}: invalid .port direction '{p_args[2]}' (expected IN, OUT, or BIDIR)")
            ports[port_name] = {"pin": pin_val, "dir": dir_val}
            defined_symbols.add(port_name)
            pin_forbidden_for_role.add(port_name)
            continue

        if op == ".ORG":
            try:
                o_args = _split_operands(rest)
            except ValueError as exc:
                raise ValueError(f"{loc}: {exc}") from exc
            if len(o_args) != 1:
                raise ValueError(f"{loc}: .org needs a word address")
            try:
                at = eval_expr(o_args[0], _current_symbols(include_labels=True))
                _check_range(at, len(ir_lines), IMEM_WORDS - 1, ".org address")
            except ValueError as exc:
                raise ValueError(f"{loc}: {exc}") from exc
            pad_count = at - len(ir_lines)
            for _ in range(pad_count):
                ir_lines.append({
                    "op": "HALT",
                    "args": [],
                    "original": f"{pl.original.strip()} (pad)",
                    "source_file": pl.source_file,
                    "source_line": pl.source_line,
                    "macro_stack": list(pl.macro_stack),
                })
            continue

        try:
            args = _split_operands(rest)
        except ValueError as exc:
            raise ValueError(f"{loc}: {exc}") from exc

        ir_lines.append({
            "op": op,
            "args": args,
            "original": pl.original,
            "source_file": pl.source_file,
            "source_line": pl.source_line,
            "macro_stack": list(pl.macro_stack),
        })

    if not 1 <= len(ir_lines) <= IMEM_WORDS:
        raise ValueError(f"image must contain 1..{IMEM_WORDS} words (got {len(ir_lines)})")

    # Pass 2: encode all words
    words: list[int] = []
    listing: list[ListingEntry] = []

    pass2_general_symbols = _current_symbols(include_labels=True)
    pass2_reg_symbols = _current_symbols(extra=REGS, include_labels=True)
    pass2_role_symbols = _current_symbols(extra=ROLES, include_labels=True)
    pass2_wave_symbols = _current_symbols(extra=WAVES, include_labels=True)

    for addr, info in enumerate(ir_lines):
        op = info["op"]
        args = info["args"]
        loc = _format_loc(info["source_file"], info["source_line"], info["macro_stack"])

        try:
            word, expanded = _encode_instruction(
                op,
                args,
                len(ir_lines),
                pass2_general_symbols,
                pass2_reg_symbols,
                pass2_role_symbols,
                pass2_wave_symbols,
                pin_forbidden_for_role,
            )
        except ValueError as exc:
            raise ValueError(f"{loc}: {exc}") from exc

        words.append(word)
        listing.append(
            ListingEntry(
                addr=addr,
                word=word,
                binary=f"{word:016b}",
                hex=f"{word:04X}",
                source_file=info["source_file"],
                source_line=info["source_line"],
                macro_stack=info["macro_stack"],
                expanded=expanded,
                original=info["original"],
            )
        )

    _check_single_level_return_link(words, ir_lines)

    return AssemblyResult(
        words=words,
        labels=labels,
        equates=equates,
        ports=ports,
        listing=listing,
        used_words=len(words),
        remaining_words=IMEM_WORDS - len(words),
    )


def _encode_instruction(
    op: str,
    args: list[str],
    image_len: int,
    general_syms: dict[str, int],
    reg_syms: dict[str, int],
    role_syms: dict[str, int],
    wave_syms: dict[str, int],
    pin_forbidden_for_role: set[str],
) -> tuple[int, str]:
    # Predefined macro-coded core shorthands
    if op == "CLR":
        if args:
            raise ValueError("CLR takes 0 operand(s)")
        return (OPCODES["LDI"] << 12) | 0, "LDI 0"
    if op == "INC":
        if args:
            raise ValueError("INC takes 0 operand(s)")
        return (OPCODES["ALU"] << 12) | (ALU.index("ADD") << 8) | 1, "ADD 1"
    if op == "DEC":
        if args:
            raise ValueError("DEC takes 0 operand(s)")
        return (OPCODES["ALU"] << 12) | (ALU.index("SUB") << 8) | 1, "SUB 1"
    if op == "NOT":
        if args:
            raise ValueError("NOT takes 0 operand(s)")
        return (OPCODES["ALU"] << 12) | (ALU.index("XOR") << 8) | 255, "XOR 255"
    if op == "CMP":
        if len(args) != 1:
            raise ValueError("CMP takes 1 operand(s)")
        imm = _check_range(eval_expr(args[0], general_syms), 0, 255, args[0])
        return (OPCODES["ALU"] << 12) | (ALU.index("EQ") << 8) | imm, f"EQ {imm}"
    if op == "SAVE":
        if len(args) != 1:
            raise ValueError("SAVE takes 1 operand(s)")
        reg = _check_range(eval_expr(args[0], reg_syms), 0, 3, args[0])
        return (OPCODES["MEM"] << 12) | 0x0100 | reg, f"ST {reg}"
    if op == "LOAD":
        if len(args) != 1:
            raise ValueError("LOAD takes 1 operand(s)")
        reg = _check_range(eval_expr(args[0], reg_syms), 0, 9, args[0])
        return (OPCODES["MEM"] << 12) | reg, f"LD {reg}"
    if op == "BSET_EVT":
        if len(args) != 1:
            raise ValueError("BSET_EVT takes 1 operand(s)")
        bit = _check_range(eval_expr(args[0], general_syms), 0, 15, args[0])
        return (OPCODES["EVT"] << 12) | bit, f"SIGNAL {bit}"
    if op == "BCLR_EVT":
        if len(args) != 1:
            raise ValueError("BCLR_EVT takes 1 operand(s)")
        bit = _check_range(eval_expr(args[0], general_syms), 0, 15, args[0])
        return (OPCODES["EVT"] << 12) | 0x0100 | bit, f"ACK {bit}"

    # Predefined port driver macros
    port_pin_map = {
        "PORT_LOW": "LOW",
        "PORT_HIGH": "HIGH",
        "PORT_FLOAT": "FLOAT",
        "PORT_DRAIN": "DRAIN",
        "PORT_READ": "SAMPLE",
        "PORT_WAIT0": "WAIT0",
        "PORT_WAIT1": "WAIT1",
    }
    if op in port_pin_map:
        op = port_pin_map[op]
    elif op == "PORT_WRITE":
        if len(args) != 2:
            raise ValueError("PORT_WRITE takes 2 operand(s)")
        role = _check_range(
            eval_expr(args[0], role_syms, forbidden_names=pin_forbidden_for_role),
            0,
            1,
            args[0],
        )
        val = eval_expr(args[1], general_syms)
        if val not in (0, 1):
            raise ValueError(f"PORT_WRITE value ({val}) must be 0 or 1")
        pin_op = "LOW" if val == 0 else "HIGH"
        word = (OPCODES["PIN"] << 12) | (PIN.index(pin_op) << 8) | (role << 4)
        return word, f"{pin_op} {ROLE_NAME_BY_VAL[role]}"
    elif op == "PORT_OD_WRITE_BIT":
        if args:
            raise ValueError("PORT_OD_WRITE_BIT takes 0 operand(s)")
        return SIMPLE.index("ODBIT"), "ODBIT"
    elif op == "PORT_OD_READ_BIT":
        if args:
            raise ValueError("PORT_OD_READ_BIT takes 0 operand(s)")
        return SIMPLE.index("INBIT"), "INBIT"
    elif op == "PORT_CS_ASSERT":
        if args:
            raise ValueError("PORT_CS_ASSERT takes 0 operand(s)")
        return SIMPLE.index("CSLOW"), "CSLOW"
    elif op == "PORT_CS_RELEASE":
        if args:
            raise ValueError("PORT_CS_RELEASE takes 0 operand(s)")
        return SIMPLE.index("CSHIGH"), "CSHIGH"
    elif op in PREDEFINED_WAVE_ALIASES:
        if args:
            raise ValueError(f"{op} takes 0 operand(s)")
        wname = PREDEFINED_WAVE_ALIASES[op]
        return (OPCODES["WAVE"] << 12) | (WAVES[wname] << 8), f"WAVE {wname}"

    # Standard 58 hardware encodings
    if op in SIMPLE:
        if args:
            raise ValueError(f"{op} takes 0 operand(s)")
        return SIMPLE.index(op), op

    if op == "LDI":
        if len(args) != 1:
            raise ValueError("LDI takes 1 operand(s)")
        imm = _check_range(eval_expr(args[0], general_syms), 0, 4095, args[0])
        return (OPCODES["LDI"] << 12) | imm, f"LDI {imm}"

    if op in ALU:
        if len(args) != 1:
            raise ValueError(f"{op} takes 1 operand(s)")
        limit = 31 if op in ("SHL", "SHR") else 255
        imm = _check_range(eval_expr(args[0], general_syms), 0, limit, args[0])
        return (OPCODES["ALU"] << 12) | (ALU.index(op) << 8) | imm, f"{op} {imm}"

    if op in ("LD", "ST"):
        if len(args) != 1:
            raise ValueError(f"{op} takes 1 operand(s)")
        limit = 9 if op == "LD" else 3
        reg = _check_range(eval_expr(args[0], reg_syms), 0, limit, args[0])
        sub = 0 if op == "LD" else 1
        return (OPCODES["MEM"] << 12) | (sub << 8) | reg, f"{op} {reg}"

    if op in BRANCH or op == "LOOP":
        if len(args) != 1:
            raise ValueError(f"{op} takes 1 operand(s)")
        target = _check_range(eval_expr(args[0], general_syms), 0, IMEM_WORDS - 1, args[0])
        if target >= image_len:
            raise ValueError("target outside image")
        base = (OPCODES["LOOP"] << 12) if op == "LOOP" else (OPCODES["BR"] << 12) | (BRANCH.index(op) << 8)
        return base | target, f"{op} {target}"

    if op in PIN:
        if len(args) != 1:
            raise ValueError(f"{op} takes 1 operand(s)")
        limit = 1 if op in PIN[:4] else 2 if op == "SAMPLE" else 3
        role = _check_range(
            eval_expr(args[0], role_syms, forbidden_names=pin_forbidden_for_role),
            0,
            limit,
            args[0],
        )
        return (OPCODES["PIN"] << 12) | (PIN.index(op) << 8) | (role << 4), f"{op} {ROLE_NAME_BY_VAL[role]}"

    if op == "DELAY":
        if len(args) != 1:
            raise ValueError("DELAY takes 1 operand(s)")
        ticks = _check_range(eval_expr(args[0], general_syms), 1, 4095, args[0])
        return (OPCODES["DELAY"] << 12) | ticks, f"DELAY {ticks}"

    if op == "WAVE":
        if len(args) != 1:
            raise ValueError("WAVE takes 1 operand(s)")
        mode = _check_range(eval_expr(args[0], wave_syms), 0, 10, args[0])
        wname = next((k for k, v in WAVES.items() if v == mode and k != "SPI"), str(mode))
        return (OPCODES["WAVE"] << 12) | (mode << 8), f"WAVE {wname}"

    if op in ("SIGNAL", "ACK"):
        if len(args) != 1:
            raise ValueError(f"{op} takes 1 operand(s)")
        bit = _check_range(eval_expr(args[0], general_syms), 0, 15, args[0])
        sub = 0 if op == "SIGNAL" else 1
        return (OPCODES["EVT"] << 12) | (sub << 8) | bit, f"{op} {bit}"

    if op == "MONITOR":
        if len(args) != 2:
            raise ValueError("MONITOR takes 2 operand(s)")
        pin = _check_range(eval_expr(args[0], general_syms), 0, 14, args[0])
        src = _check_range(eval_expr(args[1], general_syms), 0, CONFIG["mon_src_max"], args[1])
        return (OPCODES["MONITOR"] << 12) | (pin << 8) | src, f"MONITOR {pin}, {src}"

    if op == "FORWARD":
        if len(args) != 1:
            raise ValueError("FORWARD takes 1 operand(s)")
        mask = _check_range(eval_expr(args[0], general_syms), 1, 15, args[0])
        return (OPCODES["FORWARD"] << 12) | mask, f"FORWARD {mask}"

    if op == "COUNT":
        if len(args) != 1:
            raise ValueError("COUNT takes 1 operand(s)")
        cnt = _check_range(eval_expr(args[0], general_syms), 0, 255, args[0])
        return (OPCODES["COUNT"] << 12) | cnt, f"COUNT {cnt}"

    if op == "FAIL":
        if len(args) != 1:
            raise ValueError("FAIL takes 1 operand(s)")
        code = _check_range(eval_expr(args[0], general_syms), 1, 255, args[0])
        return (OPCODES["FAIL"] << 12) | code, f"FAIL {code}"

    raise ValueError(f"unknown opcode {op}")


def assemble(
    text: str,
    source_path: str | Path | None = None,
    include_dirs: list[str | Path] | None = None,
) -> tuple[list[int], dict[str, int]]:
    res = assemble_program(text, source_path=source_path, include_dirs=include_dirs)
    return res.words, res.labels


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("-o", "--output", type=Path, required=True)
    parser.add_argument("--hex", action="store_true", help="16-bit readmemh words")
    parser.add_argument("--list", type=Path, default=None, help="write assembly listing file")
    parser.add_argument("-I", "--include", dest="include_dirs", action="append", default=[],
                        help="additional include search directory")
    opts = parser.parse_args()
    try:
        text = opts.source.read_text(encoding="utf-8")
        result = assemble_program(text, source_path=opts.source, include_dirs=opts.include_dirs)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))

    opts.output.parent.mkdir(parents=True, exist_ok=True)
    if opts.hex:
        opts.output.write_text("".join(f"{w:04X}\n" for w in result.words), encoding="ascii")
    else:
        opts.output.write_bytes(struct.pack(f"<{len(result.words)}H", *result.words))
    if opts.list is not None:
        opts.list.parent.mkdir(parents=True, exist_ok=True)
        opts.list.write_text(result.format_listing(), encoding="utf-8")
    print(f"{len(result.words)} words", result.labels)


if __name__ == "__main__":
    main()
