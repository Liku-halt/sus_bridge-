# Agent instructions

- Treat docs/architecture.md as a draft, not a frozen specification. Record proposed changes before implementing interfaces or encodings.
- Work on a feature branch; avoid concurrent edits by Codex and Antigravity. Keep commits focused.
- Use synthesizable Verilog/SystemVerilog compatible with the chosen Tiny Tapeout flow. No generated clocks or unsafe CDC. Define reset and pin ownership explicitly.
- Every RTL block needs a self-checking testbench. Record actual commands, versions, pass/fail, and synthesis reports; never invent results.
- Do not import third-party code without verifying license and pinning the upstream revision. Preserve notices.
- Do not commit secrets, private correspondence, PDK files or large generated build artifacts.
