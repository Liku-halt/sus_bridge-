# V3.0 integrated RTL

Use the five files in [test/rtl.f](../test/rtl.f) with top [tt_um_apex](top/tt_um_apex.v). Design files are Verilog-2005. The three integrated benches use the same source list.

| Instance | Source | Function |
|---|---|---|
| tt_um_apex | [Top](top/tt_um_apex.v) | Pad allocation, synchronizers, command selection and response mux |
| spi | [Frame receiver](loader/apex_spi_frame.v) | CRC and SPI request, reply and consume logic |
| imem | [Program store](loader/apex_program_store.v) | Two banks, readback, staging and instruction fetch |
| core | [Execution and packet logic](scalar/apex_core.v) | Single issue, five contexts, packet slots, events, scratch, profile state and GPIO ownership |
| core.engines[0–4].timing | [Timing FSM](vector/apex_wave.v) | Local delays, input waits, shifts and pulse generation |

[apex_loader](loader/apex_loader.v) is a separate standalone test wrapper. The system instantiates its two component blocks directly. No other subdirectory is required by the source list. See the [schematic](../version%203.0/SCHEMATIC.svg) and [test matrix](../reports/verification.md).
