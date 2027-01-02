"""Generate concise 10-slide APEX V3.0 presentation and 300-DPI assets.

Outputs:
  presentation/assets/*.png
  presentation/APEX_V3_0_Presentation.pptx
"""
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.patches as mpatches
from matplotlib.patches import FancyBboxPatch, FancyArrowPatch

from pptx import Presentation
from pptx.util import Inches, Pt
from pptx.dml.color import RGBColor
from pptx.enum.text import PP_ALIGN, MSO_ANCHOR
from pptx.enum.shapes import MSO_SHAPE

OUT_DIR = Path(__file__).resolve().parent
ASSETS = OUT_DIR / "assets"
ASSETS.mkdir(parents=True, exist_ok=True)
PPTX_PATH = OUT_DIR / "APEX_V3_0_Presentation.pptx"

HEX = {
    "navy": "#0F1B2D",
    "navy_mid": "#1B2E4B",
    "bg": "#F6F8FC",
    "card": "#FFFFFF",
    "border": "#CBD5E1",
    "border_lt": "#E2E8F0",
    "teal": "#0D9488",
    "teal_lt": "#CCFBF1",
    "teal_dk": "#0F766E",
    "blue": "#2563EB",
    "blue_lt": "#DBEAFE",
    "emerald": "#059669",
    "emerald_lt": "#D1FAE5",
    "amber": "#D97706",
    "amber_lt": "#FEF3C7",
    "rose": "#DC2626",
    "rose_lt": "#FEE2E2",
    "slate": "#1E293B",
    "muted": "#475569",
    "subtle": "#64748B",
    "gray_lt": "#F1F5F9",
    "purple": "#6D28D9",
    "purple_lt": "#EDE9FE",
}


def rgb(name: str) -> RGBColor:
    h = HEX[name].lstrip("#")
    return RGBColor(int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


plt.rcParams["font.family"] = "DejaVu Sans"
plt.rcParams["axes.unicode_minus"] = False


# ==============================================================================
# 1. HIGH-DPI DIAGRAMS & CHARTS
# ==============================================================================

def draw_box(ax, x, y, w, h, title, subtitle="", fc="#FFFFFF", ec="#0F1B2D",
             tc="#0F1B2D", sc="#475569", lw=1.6, title_fs=9.5, sub_fs=7.3, radius=0.02):
    patch = FancyBboxPatch(
        (x, y), w, h,
        boxstyle=f"round,pad=0.005,rounding_size={radius}",
        facecolor=fc, edgecolor=ec, linewidth=lw, zorder=3
    )
    ax.add_patch(patch)
    if subtitle:
        ax.text(x + w / 2, y + h * 0.66, title, ha="center", va="center",
                fontsize=title_fs, fontweight="bold", color=tc, zorder=4)
        ax.text(x + w / 2, y + h * 0.30, subtitle, ha="center", va="center",
                fontsize=sub_fs, color=sc, linespacing=1.28, zorder=4)
    else:
        ax.text(x + w / 2, y + h / 2, title, ha="center", va="center",
                fontsize=title_fs, fontweight="bold", color=tc, zorder=4)


def draw_arrow(ax, x1, y1, x2, y2, color="#475569", lw=1.5, both=False, label="", lx=None, ly=None):
    style = "<|-|>" if both else "-|>"
    arr = FancyArrowPatch(
        (x1, y1), (x2, y2),
        arrowstyle=f"{style},head_length=6,head_width=3.8",
        color=color, linewidth=lw, mutation_scale=1.0, zorder=2
    )
    ax.add_patch(arr)
    if label:
        mx = (x1 + x2) / 2 if lx is None else lx
        my = (y1 + y2) / 2 if ly is None else ly
        ax.text(mx, my, label, fontsize=6.6, color=color, fontweight="bold",
                ha="center", va="center",
                bbox=dict(boxstyle="round,pad=0.14", fc="white", ec="none", alpha=0.92), zorder=5)


def make_arch_diagram():
    fig, ax = plt.subplots(figsize=(10.5, 4.9), dpi=300)
    fig.patch.set_facecolor("white")
    ax.set_xlim(0, 1)
    ax.set_ylim(0, 1)
    ax.axis("off")

    z_exec = FancyBboxPatch((0.23, 0.25), 0.54, 0.69,
                            boxstyle="round,pad=0.008,rounding_size=0.025",
                            fc="#F8FAFC", ec="#CBD5E1", ls="--", lw=1.1, zorder=0)
    ax.add_patch(z_exec)
    ax.text(0.45, 0.922, "Single Clock Domain  (66 MHz Target*  ·  No Generated Clocks)",
            ha="center", va="center", fontsize=7.4, color="#475569", fontweight="bold")

    draw_box(ax, 0.02, 0.59, 0.165, 0.25, "Host SPI",
             "Mode 0 · CRC-16\n2-FF Sync\nui_in[0:2], uo_out[0]",
             fc="#EFF6FF", ec=HEX["blue"], tc="#1E3A8A", lw=1.8, title_fs=9.2, sub_fs=7.0)
    draw_box(ax, 0.02, 0.30, 0.165, 0.21, "Host Pads (4)",
             "SCK · MOSI\nCS_N · MISO",
             fc="#F1F5F9", ec="#64748B", lw=1.3, title_fs=8.6, sub_fs=7.0)
    draw_arrow(ax, 0.102, 0.51, 0.102, 0.59, HEX["blue"], both=True)

    draw_box(ax, 0.25, 0.65, 0.20, 0.21, "Dual Program Store",
             "2 × 256 B Banks\n128 × 16 Active\nLive Stage + Swap",
             fc="#CCFBF1", ec=HEX["teal"], tc="#115E59", lw=1.8, title_fs=8.8, sub_fs=7.0)
    draw_box(ax, 0.25, 0.33, 0.20, 0.23, "Packet & Reg Store",
             "4 × 128b Slots\n4 × 32b Scratch\nProfiles · Tags",
             fc="#EDE9FE", ec=HEX["purple"], tc="#4C1D95", lw=1.6, title_fs=8.8, sub_fs=7.0)

    draw_box(ax, 0.51, 0.65, 0.24, 0.21, "Shared Fetch / Decode",
             "5 PCs (Round-Robin)\n1 Decoder · 1 ALU\n2-Cycle Execute",
             fc="#DBEAFE", ec=HEX["blue"], tc="#1E3A8A", lw=1.8, title_fs=8.8, sub_fs=7.0)

    draw_box(ax, 0.51, 0.44, 0.175, 0.145, "4 × 8-bit Lanes",
             "L0–L3 · 4 Local FSMs",
             fc="#D1FAE5", ec=HEX["emerald"], tc="#065F46", lw=1.6, title_fs=8.4, sub_fs=6.8)
    draw_box(ax, 0.51, 0.28, 0.175, 0.135, "32-bit Scalar",
             "Ctx 4 · 1 Local FSM",
             fc="#FEF3C7", ec=HEX["amber"], tc="#92400E", lw=1.6, title_fs=8.4, sub_fs=6.8)

    draw_box(ax, 0.70, 0.28, 0.06, 0.305, "EV\n/\nIRQ\n/\nMON",
             "", fc="#FEE2E2", ec=HEX["rose"], tc="#991B1B", lw=1.4, title_fs=7.1)

    draw_box(ax, 0.805, 0.33, 0.175, 0.53, "GPIO Router\n& Drivers",
             "src/gpio (planned)\n\nDynamic OE via\nDecoder + FSM\n\nG0–G7   uio[7:0]\nG8–G14  uo_out\nG15–G19 ui_in",
             fc="#0F1B2D", ec=HEX["teal"], tc="#FFFFFF", sc="#CBD5E1", lw=2.0,
             title_fs=9.0, sub_fs=6.8, radius=0.025)

    draw_box(ax, 0.23, 0.05, 0.75, 0.14, "Shared 20-GPIO Peripheral Pool",
             "UART   ·   SPI 0–3   ·   I²C   ·   DShot   ·   Manchester   ·   PWM   ·   Handshake",
             fc="#F8FAFC", ec="#0F1B2D", tc="#0F1B2D", sc="#334155", lw=1.5, title_fs=8.8, sub_fs=7.3)

    draw_arrow(ax, 0.185, 0.75, 0.25, 0.75, HEX["teal"], label="0x1000/1100", ly=0.80)
    draw_arrow(ax, 0.185, 0.64, 0.25, 0.48, HEX["purple"], both=True, label="Cmd/Data", lx=0.205, ly=0.55)
    draw_arrow(ax, 0.45, 0.755, 0.51, 0.755, HEX["teal"], label="16b IR")
    draw_arrow(ax, 0.45, 0.46, 0.51, 0.51, HEX["purple"], both=True)
    draw_arrow(ax, 0.45, 0.37, 0.51, 0.345, HEX["purple"], both=True)
    draw_arrow(ax, 0.597, 0.65, 0.597, 0.585, HEX["blue"], label="ctrl")
    draw_arrow(ax, 0.685, 0.51, 0.805, 0.62, HEX["emerald"], both=True, label="data/OE", lx=0.742, ly=0.615)
    draw_arrow(ax, 0.685, 0.345, 0.70, 0.345, HEX["rose"])
    draw_arrow(ax, 0.76, 0.43, 0.805, 0.43, HEX["rose"], label="IRQ/MON", lx=0.782, ly=0.475)
    draw_arrow(ax, 0.892, 0.33, 0.892, 0.19, HEX["teal"], both=True, label="20 GPIOs")
    ax.plot([0.892, 0.892], [0.86, 0.90], color=HEX["muted"], lw=1.1)
    ax.annotate("", xy=(0.597, 0.86), xytext=(0.892, 0.90),
                arrowprops=dict(arrowstyle="-|>", color=HEX["muted"], lw=1.1,
                                connectionstyle="angle,angleA=180,angleB=90,rad=6"))
    ax.text(0.76, 0.910, "2-FF Feedback", fontsize=6.3, color=HEX["muted"],
            ha="center", va="bottom", bbox=dict(fc="white", ec="none", pad=0.6))

    items = [
        mpatches.Patch(fc="#EFF6FF", ec=HEX["blue"], label="Host / Control"),
        mpatches.Patch(fc="#CCFBF1", ec=HEX["teal"], label="IMEM"),
        mpatches.Patch(fc="#D1FAE5", ec=HEX["emerald"], label="Lanes L0–L3"),
        mpatches.Patch(fc="#FEF3C7", ec=HEX["amber"], label="Scalar Ctx 4"),
        mpatches.Patch(fc="#EDE9FE", ec=HEX["purple"], label="Slots / Regs"),
    ]
    ax.legend(handles=items, loc="lower left", bbox_to_anchor=(0.01, 0.045),
              ncol=1, frameon=True, facecolor="white", edgecolor="#E2E8F0", fontsize=6.6)
    plt.tight_layout(pad=0.2)
    fig.savefig(ASSETS / "arch_diagram.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_isa_formats():
    fig, ax = plt.subplots(figsize=(10.2, 4.35), dpi=300)
    fig.patch.set_facecolor("white")
    ax.set_xlim(0, 17.5)
    ax.set_ylim(-0.2, 6.85)
    ax.axis("off")

    formats = [
        ("A · Standard", "ADD 25 -> 0x2019",
         [(4, "OPCODE\n[15:12]", "#1E3A8A", "white"),
          (4, "SUB-OP\n[11:8]", "#0D9488", "white"),
          (8, "OPERAND\n[7:0]", "#DBEAFE", "#0F1B2D")]),
        ("B · Immediate", "LDI 255 -> 0x10FF",
         [(4, "OPCODE\n[15:12]", "#1E3A8A", "white"),
          (12, "IMMEDIATE (0..4095)\n[11:0]", "#CCFBF1", "#0F1B2D")]),
        ("C · Branch", "JNZ 36 -> 0x4224",
         [(4, "OPCODE\n[15:12]", "#1E3A8A", "white"),
          (4, "COND\n[11:8]", "#0D9488", "white"),
          (1, "0", "#E2E8F0", "#475569"),
          (7, "TARGET ADDR (0..127)\n[6:0]", "#EDE9FE", "#0F1B2D")]),
        ("D · GPIO Role", "HIGH DATA -> 0x5100",
         [(4, "0101\n[15:12]", "#1E3A8A", "white"),
          (4, "OP\n[11:8]", "#0D9488", "white"),
          (2, "00", "#E2E8F0", "#475569"),
          (2, "ROLE\n[5:4]", "#FEF3C7", "#92400E"),
          (4, "0000\n[3:0]", "#E2E8F0", "#475569")]),
        ("E · Waveform", "WAVE UART -> 0x7000",
         [(4, "0111\n[15:12]", "#1E3A8A", "white"),
          (4, "WAVE ID\n[11:8]", "#059669", "white"),
          (8, "00000000\n[7:0]", "#E2E8F0", "#475569")]),
        ("F · Monitor", "MONITOR 12,4 -> 0x9C04",
         [(4, "1001\n[15:12]", "#1E3A8A", "white"),
          (4, "GPIO\n[11:8]", "#D97706", "white"),
          (8, "SOURCE (0..26)\n[7:0]", "#FEE2E2", "#991B1B")]),
    ]

    for b in range(16):
        x = 2.55 + (15 - b) * 0.70
        ax.text(x + 0.35, 6.50, str(b), ha="center", va="center", fontsize=6.9,
                color="#64748B", fontweight="bold")

    y_top = 5.62
    for idx, (fname, ex, fields) in enumerate(formats):
        y = y_top - idx * 0.98
        ax.text(0.1, y + 0.34, fname, ha="left", va="center", fontsize=9.2,
                fontweight="bold", color="#0F1B2D")
        x = 2.55
        for width_bits, lbl, fc, tc in fields:
            w = width_bits * 0.70
            rect_p = mpatches.Rectangle((x, y + 0.05), w, 0.58,
                                        facecolor=fc, edgecolor="white", linewidth=1.4, zorder=3)
            ax.add_patch(rect_p)
            fs = 6.2 if width_bits <= 2 else 7.3
            ax.text(x + w / 2, y + 0.34, lbl, ha="center", va="center",
                    fontsize=fs, fontweight="bold", color=tc, linespacing=1.15, zorder=4)
            x += w
        ax.text(13.95, y + 0.34, ex, ha="left", va="center", fontsize=7.6,
                color="#334155", family="DejaVu Sans Mono")

    plt.tight_layout(pad=0.2)
    fig.savefig(ASSETS / "isa_formats.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_isa_breakdown():
    groups = [
        ("0x0  BASIC / PKT / OD", 14, HEX["blue"]),
        ("0x7  WAVE (FSM)", 11, HEX["emerald"]),
        ("0x2  ALU", 8, HEX["teal"]),
        ("0x4  BRANCH / CALL", 7, HEX["purple"]),
        ("0x5  GPIO Role", 7, HEX["amber"]),
        ("0x3  REG (LD/ST)", 2, "#475569"),
        ("0x8  EVENT", 2, HEX["rose"]),
        ("0x1  LDI", 1, HEX["teal"]),
        ("0x6  DELAY", 1, HEX["emerald"]),
        ("0x9  MONITOR", 1, HEX["amber"]),
        ("0xA  FORWARD", 1, HEX["purple"]),
        ("0xB  COUNT", 1, "#475569"),
        ("0xC  LOOP", 1, "#475569"),
        ("0xD  FAIL", 1, HEX["rose"]),
        ("0xE  Reserved", 0, "#CBD5E1"),
        ("0xF  Reserved", 0, "#CBD5E1"),
    ][::-1]
    labels = [g[0] for g in groups]
    counts = [g[1] for g in groups]
    colors = [g[2] for g in groups]

    fig, ax = plt.subplots(figsize=(6.3, 4.35), dpi=300)
    fig.patch.set_facecolor("white")
    bars = ax.barh(labels, counts, color=colors, height=0.68, edgecolor="white", linewidth=0.5)
    for bar, c in zip(bars, counts):
        ax.text(c + 0.3, bar.get_y() + bar.get_height() / 2, "Reserved" if c == 0 else str(c),
                va="center", ha="left", fontsize=7.6,
                fontweight="bold" if c > 0 else "normal",
                color="#0F1B2D" if c > 0 else "#94A3B8")
    ax.set_xlim(0, 17.5)
    ax.set_xlabel("Instruction Forms (Total = 58)", fontsize=8.5, fontweight="bold", color="#334155")
    ax.tick_params(axis="y", labelsize=7.7, colors="#1E293B")
    ax.tick_params(axis="x", labelsize=7.8, colors="#475569")
    ax.grid(axis="x", color="#E2E8F0", linewidth=0.7, linestyle="--")
    ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.spines["left"].set_color("#CBD5E1")
    ax.spines["bottom"].set_color("#CBD5E1")
    plt.tight_layout(pad=0.3)
    fig.savefig(ASSETS / "isa_breakdown.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_pad_map():
    fig, ax = plt.subplots(figsize=(10.5, 2.15), dpi=300)
    fig.patch.set_facecolor("white")
    ax.set_xlim(-0.3, 24.3)
    ax.set_ylim(-0.05, 2.18)
    ax.axis("off")

    pads = [
        (0, 4, "HOST SPI\nui_in[0:2] · uo_out[0]", "#1E3A8A", "white",
         ["SCK", "MOSI", "CS_N", "MISO"]),
        (4, 8, "G0–G7 · Bidirectional (uio[7:0])\nDynamic OE (Decoder + FSM)", HEX["teal"], "white",
         [f"G{i}" for i in range(8)]),
        (12, 7, "G8–G14 · Output Only (uo_out[7:1])\nFixed + Optional IRQ / MON", HEX["blue"], "white",
         [f"G{i}" for i in range(8, 15)]),
        (19, 5, "G15–G19 · Input Only (ui_in[7:3])\n2-FF Sync Feedback / GO", HEX["amber"], "white",
         [f"G{i}" for i in range(15, 20)]),
    ]
    for start, count, header, fc, tc, names in pads:
        hdr = FancyBboxPatch((start + 0.06, 1.12), count - 0.12, 0.80,
                             boxstyle="round,pad=0.02,rounding_size=0.10",
                             fc=fc, ec="white", lw=1.2)
        ax.add_patch(hdr)
        ax.text(start + count / 2, 1.52, header, ha="center", va="center",
                fontsize=7.5, fontweight="bold", color=tc, linespacing=1.25)
        for k, nm in enumerate(names):
            bx = FancyBboxPatch((start + k + 0.07, 0.22), 0.86, 0.72,
                                boxstyle="round,pad=0.01,rounding_size=0.08",
                                fc="#F1F5F9", ec=fc, lw=1.2)
            ax.add_patch(bx)
            ax.text(start + k + 0.5, 0.58, nm, ha="center", va="center",
                    fontsize=7.7, fontweight="bold", color="#0F1B2D")
    plt.tight_layout(pad=0.08)
    fig.savefig(ASSETS / "pad_map.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_imem_savings():
    fig, ax = plt.subplots(figsize=(5.1, 2.75), dpi=300)
    fig.patch.set_facecolor("white")
    labels = ["Inline Macro\n(5 × 20)", "CALL / RET\n(20 + 5)"]
    vals = [100, 25]
    bars = ax.bar(labels, vals, color=[HEX["amber"], HEX["teal"]], width=0.50, edgecolor="white")
    ax.axhline(128, color=HEX["rose"], linestyle="--", linewidth=1.3, label="128-Word Limit")
    for b, v in zip(bars, vals):
        ax.text(b.get_x() + b.get_width() / 2, v + 3, f"{v} words ({v/128*100:.0f}%)",
                ha="center", va="bottom", fontsize=7.9, fontweight="bold", color="#0F1B2D")
    ax.set_ylim(0, 148)
    ax.set_ylabel("Words", fontsize=8.2, fontweight="bold", color="#334155")
    ax.set_title("5× I2C_WRITE_BYTE (75% Saved)", fontsize=9.5, fontweight="bold", color="#0F1B2D", pad=8)
    ax.legend(loc="upper right", fontsize=7.1, frameon=True, facecolor="white", edgecolor="#E2E8F0")
    ax.grid(axis="y", color="#E2E8F0", linewidth=0.7, linestyle="--")
    ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.spines["left"].set_color("#CBD5E1")
    ax.spines["bottom"].set_color("#CBD5E1")
    ax.tick_params(labelsize=7.8)
    plt.tight_layout(pad=0.28)
    fig.savefig(ASSETS / "imem_savings.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_dshot_timing():
    protocols = ["DShot1200", "DShot600", "DShot300", "DShot150"]
    zero_h = [21, 41, 83, 165]
    one_h = [41, 83, 165, 330]
    period = [55, 110, 220, 440]

    y = list(range(len(protocols)))
    h = 0.25
    fig, ax = plt.subplots(figsize=(5.8, 3.25), dpi=300)
    fig.patch.set_facecolor("white")
    b1 = ax.barh([i + h for i in y], zero_h, h, label="0-High", color=HEX["teal"])
    b2 = ax.barh(y, one_h, h, label="1-High", color=HEX["blue"])
    b3 = ax.barh([i - h for i in y], period, h, label="Period", color="#94A3B8")
    for bars in (b1, b2, b3):
        for bar in bars:
            w = bar.get_width()
            ax.text(w + 6, bar.get_y() + bar.get_height() / 2, str(int(w)),
                    va="center", fontsize=7.2, fontweight="bold", color="#1E293B")
    ax.set_yticks(y)
    ax.set_yticklabels(protocols, fontsize=8.3, fontweight="bold", color="#1E293B")
    ax.set_xlim(0, 505)
    ax.set_xlabel("Clocks @ 66 MHz Target*", fontsize=8.1, fontweight="bold", color="#475569")
    ax.set_title("DShot Pulse Budgets", fontsize=9.8, fontweight="bold", color="#0F1B2D", pad=8)
    ax.legend(loc="lower right", fontsize=7.4, frameon=True, facecolor="white", edgecolor="#E2E8F0")
    ax.grid(axis="x", color="#E2E8F0", linewidth=0.7, linestyle="--")
    ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.spines["left"].set_color("#CBD5E1")
    ax.spines["bottom"].set_color("#CBD5E1")
    plt.tight_layout(pad=0.28)
    fig.savefig(ASSETS / "dshot_timing.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_parallel_overlap():
    fig, ax = plt.subplots(figsize=(5.5, 2.75), dpi=300)
    fig.patch.set_facecolor("white")
    cats = ["All 5 Running", "All 5 FSMs Busy"]
    vals = [2221, 2067]
    bars = ax.barh(cats, vals, color=[HEX["blue"], HEX["teal"]], height=0.48, edgecolor="white")
    for bar, v in zip(bars, vals):
        ax.text(v + 45, bar.get_y() + bar.get_height() / 2, f"{v:,} cyc",
                va="center", fontsize=9.0, fontweight="bold", color="#0F1B2D")
    ax.set_xlim(0, 2900)
    ax.set_title("5-Context Overlap (tb_parallel)", fontsize=9.6, fontweight="bold", color="#0F1B2D", pad=8)
    ax.tick_params(axis="y", labelsize=8.3, colors="#1E293B")
    ax.tick_params(axis="x", labelsize=7.6, colors="#64748B")
    ax.grid(axis="x", color="#E2E8F0", linewidth=0.7, linestyle="--")
    ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.spines["left"].set_color("#CBD5E1")
    ax.spines["bottom"].set_color("#CBD5E1")
    ax.invert_yaxis()
    plt.tight_layout(pad=0.25)
    fig.savefig(ASSETS / "parallel_overlap.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


def make_bench_results():
    fig, ax = plt.subplots(figsize=(5.5, 2.75), dpi=300)
    fig.patch.set_facecolor("white")
    benches = ["tb_protocols", "tb_parallel", "tb_apex_system", "tb_apex_loader"]
    counts = [88, 41, 112, 41]
    colors = [HEX["purple"], HEX["teal"], HEX["blue"], HEX["emerald"]]
    bars = ax.barh(benches, counts, color=colors, height=0.56, edgecolor="white")
    for bar, v in zip(bars, counts):
        ax.text(v + 2.5, bar.get_y() + bar.get_height() / 2, f"{v} PASS",
                va="center", fontsize=8.3, fontweight="bold", color="#0F1B2D")
    ax.set_xlim(0, 145)
    ax.set_title("Icarus 0.9.7 Regression (282 / 282 PASS)", fontsize=9.6, fontweight="bold", color="#0F1B2D", pad=8)
    ax.tick_params(axis="y", labelsize=8.2, colors="#1E293B")
    ax.tick_params(axis="x", labelsize=7.6, colors="#64748B")
    ax.grid(axis="x", color="#E2E8F0", linewidth=0.7, linestyle="--")
    ax.set_axisbelow(True)
    for sp in ("top", "right"):
        ax.spines[sp].set_visible(False)
    ax.spines["left"].set_color("#CBD5E1")
    ax.spines["bottom"].set_color("#CBD5E1")
    plt.tight_layout(pad=0.25)
    fig.savefig(ASSETS / "bench_results.png", dpi=300, bbox_inches="tight", facecolor="white")
    plt.close(fig)


# ==============================================================================
# 2. PPTX HELPERS
# ==============================================================================

SLIDE_W = Inches(13.333)
SLIDE_H = Inches(7.5)
TOTAL = 10
FONT = "Segoe UI"
MONO = "Consolas"


def set_bg(slide, color_name):
    fill = slide.background.fill
    fill.solid()
    fill.fore_color.rgb = rgb(color_name)


def rect(slide, x, y, w, h, fc="card", ec=None, lw=0.8, shape=MSO_SHAPE.ROUNDED_RECTANGLE, radius=0.04):
    s = slide.shapes.add_shape(shape, Inches(x), Inches(y), Inches(w), Inches(h))
    s.fill.solid()
    s.fill.fore_color.rgb = rgb(fc)
    if ec:
        s.line.color.rgb = rgb(ec)
        s.line.width = Pt(lw)
    else:
        s.line.fill.background()
    if shape == MSO_SHAPE.ROUNDED_RECTANGLE:
        try:
            s.adjustments[0] = radius
        except Exception:
            pass
    s.shadow.inherit = False
    return s


def textbox(slide, x, y, w, h, text, size=12, color="slate", bold=False, italic=False,
            align=PP_ALIGN.LEFT, font=FONT, valign=MSO_ANCHOR.TOP, line_spacing=1.18):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.vertical_anchor = valign
    tf.margin_left = Inches(0.03)
    tf.margin_right = Inches(0.03)
    tf.margin_top = Inches(0.02)
    tf.margin_bottom = Inches(0.02)
    for idx, ln in enumerate(text.split("\n")):
        p = tf.paragraphs[0] if idx == 0 else tf.add_paragraph()
        p.alignment = align
        p.line_spacing = line_spacing
        r = p.add_run()
        r.text = ln
        r.font.name = font
        r.font.size = Pt(size)
        r.font.bold = bold
        r.font.italic = italic
        r.font.color.rgb = rgb(color)
    return tb


def bullets(slide, x, y, w, h, items, size=11.5, color="slate", space_after=8):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.margin_left = Inches(0.04)
    tf.margin_right = Inches(0.04)
    for idx, item in enumerate(items):
        p = tf.paragraphs[0] if idx == 0 else tf.add_paragraph()
        p.space_after = Pt(space_after)
        p.line_spacing = 1.18
        r = p.add_run()
        r.text = "▪  " + item
        r.font.name = FONT
        r.font.size = Pt(size)
        r.font.color.rgb = rgb(color)
    return tb


def badge(slide, x, y, w, h, text, fc="teal_lt", tc="teal_dk", size=8.5, ec=None):
    rect(slide, x, y, w, h, fc=fc, ec=ec or fc, lw=0.75, radius=0.35)
    textbox(slide, x, y, w, h, text, size=size, color=tc, bold=True,
            align=PP_ALIGN.CENTER, valign=MSO_ANCHOR.MIDDLE)


def chrome(slide, section, title, num, status_badge=None):
    set_bg(slide, "bg")
    rect(slide, 0, 0, 13.333, 0.08, fc="teal", shape=MSO_SHAPE.RECTANGLE)
    rect(slide, 0, 0, 3.6, 0.08, fc="navy", shape=MSO_SHAPE.RECTANGLE)
    textbox(slide, 0.6, 0.24, 9.0, 0.26, section.upper(), size=8.8, color="teal_dk", bold=True)
    textbox(slide, 0.6, 0.48, 10.6, 0.50, title, size=25, color="navy", bold=True)
    if status_badge:
        lbl, fc, tc = status_badge
        badge(slide, 10.55, 0.46, 2.18, 0.34, lbl, fc=fc, tc=tc, size=8.2)
    rect(slide, 0.6, 1.04, 12.13, 0.016, fc="border", shape=MSO_SHAPE.RECTANGLE)
    rect(slide, 0.6, 7.06, 12.13, 0.012, fc="border_lt", shape=MSO_SHAPE.RECTANGLE)
    textbox(slide, 0.6, 7.11, 7.0, 0.26, "APEX V3.0  ·  Programmable Protocol Bridge", size=8.2, color="subtle")
    textbox(slide, 11.4, 7.11, 1.33, 0.26, f"{num} / {TOTAL}", size=8.5, color="muted", bold=True, align=PP_ALIGN.RIGHT)


def make_table(slide, x, y, w, h, headers, rows, col_widths=None, font_size=9.2,
               hdr_fc="navy", row_alt="gray_lt", mono_cols=None):
    tbl_shape = slide.shapes.add_table(len(rows) + 1, len(headers),
                                       Inches(x), Inches(y), Inches(w), Inches(h))
    tbl = tbl_shape.table
    tbl.first_row = True
    tbl.horz_banding = False
    if col_widths:
        for idx, cw in enumerate(col_widths):
            tbl.columns[idx].width = Inches(cw)
    for c, htxt in enumerate(headers):
        cell = tbl.cell(0, c)
        cell.fill.solid()
        cell.fill.fore_color.rgb = rgb(hdr_fc)
        cell.vertical_anchor = MSO_ANCHOR.MIDDLE
        cell.margin_left = Inches(0.08)
        cell.margin_right = Inches(0.08)
        cell.margin_top = Inches(0.05)
        cell.margin_bottom = Inches(0.05)
        p = cell.text_frame.paragraphs[0]
        r = p.add_run()
        r.text = htxt
        r.font.name = FONT
        r.font.size = Pt(font_size)
        r.font.bold = True
        r.font.color.rgb = rgb("card")
    mono_cols = mono_cols or set()
    for ri, row in enumerate(rows):
        fc = "card" if ri % 2 == 0 else row_alt
        for c, val in enumerate(row):
            cell = tbl.cell(ri + 1, c)
            cell.fill.solid()
            cell.fill.fore_color.rgb = rgb(fc)
            cell.vertical_anchor = MSO_ANCHOR.MIDDLE
            cell.margin_left = Inches(0.08)
            cell.margin_right = Inches(0.08)
            cell.margin_top = Inches(0.04)
            cell.margin_bottom = Inches(0.04)
            p = cell.text_frame.paragraphs[0]
            p.line_spacing = 1.14
            r = p.add_run()
            r.text = val
            r.font.name = MONO if c in mono_cols else FONT
            r.font.size = Pt(font_size - 0.4)
            r.font.bold = (c == 0)
            if "Pending PDF" in val or "Unverified" in val:
                r.font.color.rgb = rgb("amber")
                r.font.italic = True
            else:
                r.font.color.rgb = rgb("slate")
    return tbl_shape


def kpi_card(slide, x, y, w, h, value, label, accent="teal"):
    rect(slide, x, y, w, h, fc="card", ec="border_lt", lw=1.0, radius=0.05)
    rect(slide, x, y, 0.08, h, fc=accent, shape=MSO_SHAPE.RECTANGLE)
    textbox(slide, x + 0.22, y + 0.14, w - 0.3, 0.42, value, size=22, color="navy", bold=True)
    textbox(slide, x + 0.22, y + 0.56, w - 0.3, 0.28, label, size=9.2, color="muted")


def add_notes(slide, text):
    slide.notes_slide.notes_text_frame.text = text


# ==============================================================================
# 3. BUILD 10-SLIDE RAZOR-SHARP DECK
# ==============================================================================

def build_pptx():
    prs = Presentation()
    prs.slide_width = SLIDE_W
    prs.slide_height = SLIDE_H
    blank = prs.slide_layouts[6]

    # ------------------------------------------------------------------
    # SLIDE 1 — Title
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    set_bg(s, "navy")
    rect(s, 0, 0, 0.22, 7.5, fc="teal", shape=MSO_SHAPE.RECTANGLE)
    rect(s, 9.6, 0, 3.733, 7.5, fc="navy_mid", shape=MSO_SHAPE.RECTANGLE)

    textbox(s, 10.0, 1.55, 3.0, 0.34, "5 PARALLEL CONTEXTS", size=9.5, color="teal_lt", bold=True)
    for i, (w, fc, lbl) in enumerate([
        (2.55, "teal", "L0  UART 115.2 kbps"),
        (1.85, "blue", "L1  UART 9.6 kbps"),
        (2.85, "emerald", "L2  SPI Mode 0"),
        (1.50, "amber", "L3  I²C + Stretch"),
        (2.20, "purple", "Scalar  Manchester"),
    ]):
        rect(s, 10.0, 2.15 + i * 0.68, w, 0.22, fc=fc, radius=0.45)
        textbox(s, 10.0, 2.41 + i * 0.68, 3.0, 0.26, lbl, size=9.0, color="border_lt", font=MONO)

    badge(s, 0.85, 1.35, 2.7, 0.36, "APEX V3.0  ·  TINY TAPEOUT", fc="navy_mid", tc="teal_lt", size=8.6, ec="teal")
    textbox(s, 0.85, 1.98, 8.35, 1.55,
            "Programmable Multi-Protocol\nCommunication Bridge",
            size=38, color="card", bold=True, line_spacing=1.12)
    textbox(s, 0.85, 3.88, 7.9, 0.55,
            "16-Bit Custom ISA  ·  5 Local Timing FSMs  ·  Dynamic GPIO",
            size=16.5, color="border_lt")

    rect(s, 0.85, 4.78, 7.8, 0.02, fc="teal", shape=MSO_SHAPE.RECTANGLE)
    textbox(s, 0.85, 5.10, 2.4, 0.72, "58\nISA Forms", size=12, color="card", bold=True, line_spacing=1.35)
    textbox(s, 3.35, 5.10, 2.5, 0.72, "282 PASS\nIcarus Baseline", size=12, color="teal_lt", bold=True, line_spacing=1.35)
    textbox(s, 5.95, 5.10, 3.0, 0.72, "66 MHz / 0.80 mm²\nUnverified Targets*", size=12, color="amber_lt", bold=True, line_spacing=1.35)

    textbox(s, 0.85, 6.62, 8.2, 0.32,
            "Jane Street × Tiny Tapeout (IHP 130 nm CMOS5L)  ·  2 Jan 2027",
            size=9.5, color="subtle")
    add_notes(s, "Title slide. *66 MHz clock closure and 0.80 mm² area budget are design targets, not yet verified in Vivado or ASIC P&R.")

    # ------------------------------------------------------------------
    # SLIDE 2 — NOVELTY (NEW — Crisp & Punchy)
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "01 · Novelty", "What Makes APEX V3.0 Novel?", 2,
           status_badge=("Core Contributions", "teal_lt", "teal_dk"))

    novelties = [
        ("01", "Hybrid Fetch +\nLocal FSMs", "1 shared decoder\n5 parallel bit timers", "teal", "teal_lt"),
        ("02", "Pin-Role\nAbstraction", "Same binary runs on\nany valid GPIO pin", "blue", "blue_lt"),
        ("03", "Dynamic GPIO\nDirection", "Decoder + FSM switch\nuio_oe live (no hardcode)", "emerald", "emerald_lt"),
        ("04", "Tear-Free\nLive Updates", "Dual-bank SPI swap\nwhile jobs run", "purple", "purple_lt"),
        ("05", "Macro-Coded\nProtocols", "Add new protocols\nwithout RTL edits", "amber", "amber_lt"),
    ]
    cw = 2.26
    gap = 0.21
    for i, (num, ttl, desc, acc, lfc) in enumerate(novelties):
        cx = 0.6 + i * (cw + gap)
        rect(s, cx, 1.48, cw, 3.05, fc="card", ec=acc, lw=1.6, radius=0.06)
        badge(s, cx + 0.18, 1.72, 0.62, 0.34, num, fc=lfc, tc="navy", size=10.5, ec=acc)
        textbox(s, cx + 0.18, 2.28, cw - 0.36, 0.86, ttl, size=15.5, color="navy", bold=True, line_spacing=1.15)
        rect(s, cx + 0.18, 3.24, 0.65, 0.04, fc=acc, shape=MSO_SHAPE.RECTANGLE)
        textbox(s, cx + 0.18, 3.44, cw - 0.36, 0.86, desc, size=11, color="muted", line_spacing=1.30)

    # Bottom contrast strip (vs. alternatives)
    rect(s, 0.6, 5.02, 12.13, 1.50, fc="navy", ec="teal", lw=1.2, radius=0.05)
    comparisons = [
        ("vs. Fixed Protocol IP", "Reprogrammable + custom waveforms", "teal_lt"),
        ("vs. MCU Bit-Banging", "Zero CPU jitter via local FSMs", "blue_lt"),
        ("vs. 5 Full Processors", "1 shared fetch / decode / ALU", "amber_lt"),
    ]
    for i, (h, v, hc) in enumerate(comparisons):
        bx = 0.92 + i * 3.92
        textbox(s, bx, 5.30, 3.6, 0.34, h, size=12, color=hc, bold=True)
        textbox(s, bx, 5.72, 3.6, 0.44, v, size=13, color="card", bold=True)
    add_notes(s, "Highlights five novel architectural contributions compared against fixed-function IP, software bit-banging, and replicated multi-CPU engines. Note: dynamic src/gpio driver refactor and macro library are in progress.")

    # ------------------------------------------------------------------
    # SLIDE 3 — System Architecture
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "02 · Architecture", "System Architecture Overview", 3,
           status_badge=("RTL Baseline PASS", "emerald_lt", "emerald"))
    p_arch = s.shapes.add_picture(str(ASSETS / "arch_diagram.png"), Inches(0.55), Inches(1.18), height=Inches(4.68))
    p_arch.left = int((SLIDE_W - p_arch.width) / 2)
    for i, (v, l, a) in enumerate([
        ("5 Contexts", "4 lanes + 1 scalar", "teal"),
        ("128 × 16 b", "2 × 256 B banks", "blue"),
        ("4 × 128 b", "Atomic slots", "purple"),
        ("20 GPIOs", "8 bidir · 7 out · 5 in", "amber"),
    ]):
        kpi_card(s, 0.6 + i * 3.09, 6.02, 2.86, 0.90, v, l, accent=a)
    add_notes(s, "Single clock domain, 2-cycle fetch/execute shared by 5 PCs, 5 local timing FSMs (apex_wave).")

    # ------------------------------------------------------------------
    # SLIDE 4 — Pad Map & Dynamic GPIO Direction
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "02 · GPIO Drivers", "24-Pad Map & Dynamic Direction Control", 4,
           status_badge=("src/gpio Planned", "amber_lt", "amber"))
    s.shapes.add_picture(str(ASSETS / "pad_map.png"), Inches(0.58), Inches(1.30), width=Inches(12.17))

    rect(s, 0.6, 4.18, 5.9, 2.52, fc="card", ec="border", lw=1.0, radius=0.05)
    textbox(s, 0.88, 4.38, 5.3, 0.34, "Port-Number Assignment", size=14, color="navy", bold=True)
    bullets(s, 0.84, 4.86, 5.4, 1.68, [
        "4 roles: DATA, SIDE, SENSE, GO",
        "Assign G0–G19 in profile regs (0x3x00)",
        "Same binary relocates across pins",
        "Atomic reserve — conflicts return BUSY",
    ], size=12, space_after=8)

    rect(s, 6.83, 4.18, 5.9, 2.52, fc="card", ec="teal", lw=1.4, radius=0.05)
    textbox(s, 7.11, 4.38, 5.3, 0.34, "Dynamic Direction Drivers (src/gpio)", size=14, color="teal_dk", bold=True)
    bullets(s, 7.07, 4.86, 5.4, 1.68, [
        "G0–G7 (uio): live OE from decoder + FSM",
        "DRAIN/ODBIT drive 0 · FLOAT releases OE",
        "G8–G14 out-only · G15–G19 in-only",
        "Illegal directions rejected before drive",
    ], size=12, space_after=8)
    add_notes(s, "Tiny Tapeout physical pad constraints preserved: ui_in input-only, uo_out output-only, uio bidirectional dynamic OE controlled by decoder and FSM outputs.")

    # ------------------------------------------------------------------
    # SLIDE 5 — Custom 16-Bit ISA Formats
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "03 · Custom ISA", "16-Bit Instruction Formats (A–F)", 5)
    for i, (v, l) in enumerate([
        ("16 bits", "Width"),
        ("128 words", "Active IMEM"),
        ("32b / 8b", "Scalar / Lane"),
        ("14 / 16", "Opcodes used"),
        ("58", "Distinct forms"),
        ("2 cycles", "Fetch + Exec"),
    ]):
        rect(s, 0.6 + i * 2.04, 1.22, 1.92, 0.72, fc="card", ec="border_lt", lw=0.9, radius=0.06)
        textbox(s, 0.66 + i * 2.04, 1.27, 1.80, 0.34, v, size=14.5, color="teal_dk", bold=True, align=PP_ALIGN.CENTER)
        textbox(s, 0.66 + i * 2.04, 1.60, 1.80, 0.26, l, size=8.3, color="muted", align=PP_ALIGN.CENTER)

    p_isa = s.shapes.add_picture(str(ASSETS / "isa_formats.png"), Inches(0.58), Inches(2.10), height=Inches(4.72))
    p_isa.left = int((SLIDE_W - p_isa.width) / 2)
    add_notes(s, "Word-addressed 128 × 16-bit instructions, little-endian on SPI wire. ROLE: 00=DATA, 01=SIDE, 10=SENSE, 11=GO. 2-cycle ideal fetch/exec = 33 MIPS shared at 66 MHz target.")

    # ------------------------------------------------------------------
    # SLIDE 6 — 58 Forms & Rev 2 Primitives
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "03 · Custom ISA", "58 Instruction Forms & Rev 2 Primitives", 6)
    s.shapes.add_picture(str(ASSETS / "isa_breakdown.png"), Inches(0.52), Inches(1.26), width=Inches(6.75))

    make_table(
        s, 7.52, 1.30, 5.21, 4.10,
        ["Hex", "Instruction", "Function"],
        [
            ["000A/B", "CSLOW / CSHIGH", "Open-drain CS control"],
            ["000C/D", "ODBIT / INBIT", "1-bit open-drain TX / RX"],
            ["5530/5630", "WAIT0/1 GO", "Trigger sync wait"],
            ["7500", "WAVE MANCH.", "Manchester TX"],
            ["7600", "WAVE PAIR", "16-bit pulse (DShot)"],
            ["7700–7900", "WAVE SPI1–3", "SPI modes 1–3"],
            ["7A00", "WAVE SYNC", "4-lane edge barrier"],
            ["9pss", "MONITOR p,s", "Timed pin status"],
            ["A00m", "FORWARD m", "Scalar → lane handoff"],
            ["D0bb", "FAIL code", "Application fault"],
        ],
        col_widths=[1.12, 1.56, 2.53],
        font_size=8.8,
        mono_cols={0, 1}
    )
    rect(s, 7.52, 5.64, 5.21, 1.06, fc="blue_lt", ec="blue", lw=1.0, radius=0.05)
    textbox(s, 7.75, 5.79, 4.78, 0.76,
            "Registers:  0–3 Scratch (32b R/W)   4 BUSY   5 EVENTS\n"
            "            6 ERROR   7 CURSOR   8 SENSE   9 TAG\n"
            "Reserved primary opcodes: 0xE, 0xF",
            size=9.2, color="navy", font=MONO, line_spacing=1.34)
    add_notes(s, "Primary opcode sum: 14+1+8+2+7+7+1+11+2+1+1+1+1+1 = 58 distinct forms. SPI is an alias for SPI0 (0x7100).")

    # ------------------------------------------------------------------
    # SLIDE 7 — Macro-Coded Protocols & IMEM Savings
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "04 · Macro Layer", "Macro-Coded Protocols & 128-Word Budget", 7,
           status_badge=("In Progress", "blue_lt", "blue"))

    stack = [
        ("LEVEL 3  ·  Protocol Program", "I2C_START  ·  I2C_WRITE 0x90  ·  I2C_READ_ACK", "navy", "card", "border_lt"),
        ("LEVEL 2  ·  Macros + CALL/RET", ".macro / .include / .equ  ·  Port drivers", "teal", "card", "teal_lt"),
        ("LEVEL 1  ·  16-Bit Hardware ISA", "58 encodings  ·  No RTL change", "blue_lt", "navy", "slate"),
    ]
    for i, (t, sub, fc, tc, sc) in enumerate(stack):
        ly = 1.42 + i * 1.18
        rect(s, 0.6, ly, 6.1, 0.88, fc=fc, ec="teal" if i == 1 else "border", lw=1.2, radius=0.06)
        textbox(s, 0.86, ly + 0.14, 5.6, 0.30, t, size=12, color=tc, bold=True)
        textbox(s, 0.86, ly + 0.48, 5.6, 0.30, sub, size=9.4, color=sc, font=MONO)
        if i < 2:
            textbox(s, 3.4, ly + 0.88, 0.5, 0.28, "▼", size=12, color="teal", align=PP_ALIGN.CENTER)

    rect(s, 0.6, 5.06, 6.1, 1.66, fc="navy", ec="teal", lw=1.1, radius=0.05)
    textbox(s, 0.85, 5.20, 5.6, 0.26, "I2C_START  →  8 MACHINE WORDS", size=8.6, color="teal_lt", bold=True)
    textbox(s, 0.85, 5.56, 5.6, 1.00,
            "WAIT1 SIDE  5610    JERR timeout  45aa\n"
            "WAIT1 DATA  5600    JERR timeout  45aa\n"
            "DELAY 330   614A    DRAIN DATA    5300\n"
            "DELAY 330   614A    DRAIN SIDE    5310",
            size=9.4, color="card", font=MONO, line_spacing=1.30)

    s.shapes.add_picture(str(ASSETS / "imem_savings.png"), Inches(7.05), Inches(1.42), width=Inches(5.65))
    rect(s, 7.05, 4.78, 5.65, 1.94, fc="card", ec="border", lw=1.0, radius=0.05)
    textbox(s, 7.32, 4.96, 5.1, 0.32, "Key Assembler Safeguards", size=12.5, color="navy", bold=True)
    bullets(s, 7.28, 5.38, 5.15, 1.25, [
        "1-level return link (no nested CALL)",
        "Unique local labels + recursion guard",
        "Listing + hard reject > 128 words",
    ], size=11, space_after=8)
    add_notes(s, "Single apex_isa.json generator will emit src/include/*.vh and Python assembler constants. Macro library covers UART, SPI 0–3, I²C, DShot, Manchester, PWM, SYNC, handshake, events, and monitor.")

    # ------------------------------------------------------------------
    # SLIDE 8 — Protocol Timing & Host SPI Transport
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "05 · Timing & Host", "Protocol Budgets & SPI Mode 0 Transport", 8)

    make_table(
        s, 0.6, 1.26, 6.15, 3.85,
        ["Protocol", "Primitive", "Nominal @ 66 MHz*"],
        [
            ["UART TX/RX", "WAVE UART / RX", "9.6k · 115.2k · 1M"],
            ["SPI 0–3", "WAVE SPI0–3", "1 MHz · 3 MHz"],
            ["I²C Ctrl", "ODBIT / INBIT", "100k · 400k (SW delay)"],
            ["DShot TX", "WAVE PAIR", "150–1200 kbit/s"],
            ["Manchester", "WAVE MANCH.", "500 kbit/s"],
            ["PWM 8/16", "WAVE PWM8/16", "Prog. high0 / high1"],
            ["Sync Serial", "WAVE SYNC", "1 MHz shared strobe"],
            ["Host SPI", "Mode 0 · CRC-16", "4.125 MHz max (1→3)"],
        ],
        col_widths=[1.45, 2.05, 2.65],
        font_size=8.9,
    )
    s.shapes.add_picture(str(ASSETS / "dshot_timing.png"), Inches(6.95), Inches(1.26), width=Inches(5.78))

    # Bottom SPI frame strip
    textbox(s, 0.6, 5.38, 12.1, 0.28, "HOST SPI FRAME  (MSB-first · max 26 B · live dual-bank staging at 0x1100 → ACTIVATE 0x1000)",
            size=9.2, color="navy", bold=True)
    fields = [
        (1.08, "OP\nB0", "navy", "card"),
        (1.08, "TAG\nB1", "blue", "card"),
        (1.85, "ADDR\nB2–3", "teal", "card"),
        (0.98, "LEN\nB4", "emerald", "card"),
        (1.08, "MASK\nB5", "purple", "card"),
        (1.08, "PROF\nB6", "amber", "card"),
        (1.08, "FLAGS\nB7", "subtle", "card"),
        (2.50, "PAYLOAD\n0–16 B", "teal_lt", "navy"),
        (1.40, "CRC-16\n2 B", "rose", "card"),
    ]
    fx = 0.6
    for fw, lbl, fc, tc in fields:
        rect(s, fx, 5.74, fw - 0.04, 0.72, fc=fc, ec="card", lw=0.8, radius=0.08)
        textbox(s, fx, 5.76, fw - 0.04, 0.68, lbl, size=8.4, color=tc, bold=True,
                align=PP_ALIGN.CENTER, valign=MSO_ANCHOR.MIDDLE, line_spacing=1.18)
        fx += fw
    textbox(s, 0.6, 6.60, 12.13, 0.28,
            "*Nominal arithmetic at 66 MHz target; Icarus runs at 10 ns clock. Timing closure unverified.",
            size=8.2, color="amber", italic=True)
    add_notes(s, "Combines protocol timing budgets (PROTOCOLS.md) and SPI Mode 0 framing (SPI.md). CRC-16/CCITT-FALSE protects every request and reply.")

    # ------------------------------------------------------------------
    # SLIDE 9 — 5-Context Demo & Icarus Baseline
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "06 · Verification", "5-Context Parallel Demo & Icarus Results", 9,
           status_badge=("282 / 282 PASS", "emerald_lt", "emerald"))

    make_table(
        s, 0.6, 1.24, 12.13, 2.52,
        ["Context", "Slot / Tag", "Pins", "Period (cyc)", "Verified Observed Data (Hex)"],
        [
            ["L0 · UART TX", "0 / 0x31", "G8, G19 GO", "573", "41 43  (even striped)"],
            ["L1 · UART TX", "0 / 0x31", "G9, G19 GO", "6,875", "42 44  (odd striped)"],
            ["L2 · SPI Mode 0", "1 / 0x32", "G10/11/16/G2", "66", "TX 9643E50A → RX CBD15A73"],
            ["L3 · I²C Ctrl", "2 / 0x33", "G0 SDA, G1 SCL", "660 (stretch)", "48/0F → rSTART → CA FE  (+NACK test)"],
            ["Scalar · Manch.", "3 / 0x34", "G12, G19 GO", "132", "1234567890ABCDEF01020304FEDCBA98"],
        ],
        col_widths=[1.75, 1.15, 2.15, 1.48, 5.60],
        font_size=8.8,
        mono_cols={1, 4}
    )

    p_ov = s.shapes.add_picture(str(ASSETS / "parallel_overlap.png"), Inches(0.60), Inches(3.96), height=Inches(2.58))
    p_ov.left = int(Inches(0.60) + (Inches(5.85) - p_ov.width) / 2)
    p_br = s.shapes.add_picture(str(ASSETS / "bench_results.png"), Inches(6.85), Inches(3.96), height=Inches(2.58))
    p_br.left = int(Inches(6.85) + (Inches(5.85) - p_br.width) / 2)

    textbox(s, 0.6, 6.66, 12.13, 0.28,
            "Icarus 0.9.7  ·  58 / 58 opcodes issued  ·  204,689 protected fetch cycles (loader)  ·  SYNC slot-reuse bug caught & fixed",
            size=8.8, color="emerald", bold=True, align=PP_ALIGN.CENTER)
    add_notes(s, "All values verified verbatim from build/tb_parallel.log, tb_protocols.log, tb_apex_system.log, and tb_apex_loader.log. Yosys/Vivado not run.")

    # ------------------------------------------------------------------
    # SLIDE 10 — IEEE Literature Comparison & Project Status
    # ------------------------------------------------------------------
    s = prs.slides.add_slide(blank)
    chrome(s, "07 · Benchmark & Status", "IEEE Literature Comparison & Readiness", 10,
           status_badge=("Targets Unverified", "amber_lt", "amber"))

    make_table(
        s, 0.6, 1.28, 12.13, 3.85,
        ["Metric", "APEX V3.0", "Raju et al. (2025)\nICICSP · pp. 677–681",
         "Trehan et al. (2024)\nDICCT · pp. 324–329", "Oudjida et al. (2009)\nICECS · pp. 507–510"],
        [
            ["Architecture", "16b ISA · 4 lanes + scalar", "Fixed MPCU (COSE)", "Fixed MPCU (COSE)", "I²C vs. SPI IP cores"],
            ["Protocols", "UART, SPI 0–3, I²C,\nDShot, Manch., PWM", "SPI, I²C, UART\n(N-byte)", "SPI, I²C, UART\n(8-bit)", "I²C & SPI"],
            ["Runtime Prog.", "Yes (live SPI + macros)", "No", "No", "No"],
            ["Area / LUTs", "Unverified (0.80 mm²)", "Pending PDF", "Pending PDF", "Pending PDF"],
            ["Fmax / Power", "Unverified (66 MHz)", "Pending PDF", "Pending PDF", "Pending PDF"],
            ["Verification", "282 Icarus PASS (58/58)", "99.3% ATPG (abstract)", "HDL sim (abstract)", "Pending PDF (90 cites)"],
        ],
        col_widths=[1.55, 2.75, 2.65, 2.58, 2.60],
        font_size=8.6,
    )

    textbox(s, 0.6, 5.24, 12.13, 0.28,
            "All 3 IEEE papers are closed-access (DOIs in presentation/papers/README.md). Drop institutional PDFs there to populate 'Pending PDF' cells.",
            size=8.2, color="subtle", italic=True)

    # Clean 3-chip status footer
    chips = [
        ("DONE · SIMULATED", "RTL Baseline · 58 ISA · 282 Icarus PASS", "emerald", "emerald_lt"),
        ("IN PROGRESS", "apex_isa.vh · Modular RTL · src/gpio · Macros", "blue", "blue_lt"),
        ("NEXT · UNVERIFIED", "IEEE PDFs · Vivado · 66 MHz · 0.80 mm²", "amber", "amber_lt"),
    ]
    for i, (h, b, acc, lfc) in enumerate(chips):
        cx = 0.6 + i * 4.13
        rect(s, cx, 5.74, 3.87, 1.02, fc=lfc, ec=acc, lw=1.3, radius=0.06)
        textbox(s, cx + 0.2, 5.90, 3.47, 0.28, h, size=9.2, color="navy", bold=True)
        textbox(s, cx + 0.2, 6.24, 3.47, 0.36, b, size=10.2, color="slate", bold=True)
    add_notes(s, "Zero fabricated numbers: only verified abstract facts are shown (99.3% ATPG from Raju et al. 2025). 66 MHz and 0.80 mm² remain unverified physical targets.")

    prs.save(str(PPTX_PATH))
    print(f"Saved {PPTX_PATH} ({len(prs.slides)} slides)")


if __name__ == "__main__":
    make_arch_diagram()
    make_isa_formats()
    make_isa_breakdown()
    make_pad_map()
    make_imem_savings()
    make_dshot_timing()
    make_parallel_overlap()
    make_bench_results()
    build_pptx()
