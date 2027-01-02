# APEX version 3.0

One four-wire SPI connection carries code, data and status while the scalar and lanes execute from a shared program image. Every lane has its own PC and can branch independently. See the [current diagram](DECISIONS.md#functional-structure) and [live update proposal](DECISIONS.md#safe-runtime-programming).

This is the V3.0 project directory. Start with the [living architecture record](DECISIONS.md) for the latest decisions and open questions. The [repository instructions](../AGENTS.md) apply here.

V3.0 establishes the programmable hardware, shared instruction memory, packet handling and pin ownership. V3.1 will exercise those capabilities with protocol programs including DShot. The [older architecture](../docs/architecture.md), [ISA comparison](../docs/isa.md) and [handoff](../APEX_AGENT_HANDOFF.md) provide background.

The first RTL work covers the [SPI contract](SPI.md), [loader modules](../src/loader/README.md) and [self-checking bench](../test/README.md). The [verification record](../reports/loader.md) distinguishes the initial tool failure from the current untested revision. Core execution, packet routing, monitor, IRQ and physical implementation are pending.
