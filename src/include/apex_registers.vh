// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.
// APEX V3.0 register, flag, event, and monitor indices
`ifndef APEX_REGISTERS_VH
`define APEX_REGISTERS_VH

// Register indices for LD / ST
`define APEX_REG_SCRATCH0    8'd0
`define APEX_REG_SCRATCH1    8'd1
`define APEX_REG_SCRATCH2    8'd2
`define APEX_REG_SCRATCH3    8'd3
`define APEX_REG_BUSY        8'd4
`define APEX_REG_EVENTS      8'd5
`define APEX_REG_ERROR       8'd6
`define APEX_REG_CURSOR      8'd7
`define APEX_REG_SENSE       8'd8
`define APEX_REG_TAG         8'd9

// Per-context state flag bit positions (0x3x04)
`define APEX_FLAG_RUNNING    0
`define APEX_FLAG_TIMED      1
`define APEX_FLAG_ERROR      2

// Event bit base offsets
`define APEX_EVT_DONE_BASE    0
`define APEX_EVT_FAULT_BASE    5
`define APEX_EVT_SW_BASE    10

// Monitor source base indices
`define APEX_MON_RUN_BASE    0
`define APEX_MON_TIMED_BASE  5
`define APEX_MON_IRQ         10
`define APEX_MON_EVT_BASE    11

`endif // APEX_REGISTERS_VH
