// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.
// APEX V3.0 host SPI commands and status codes
`ifndef APEX_HOST_COMMANDS_VH
`define APEX_HOST_COMMANDS_VH

// Host SPI command opcodes
`define APEX_CMD_FETCH         8'h00
`define APEX_CMD_READ          8'h01
`define APEX_CMD_WRITE         8'h02
`define APEX_CMD_SUBMIT        8'h03
`define APEX_CMD_RELEASE       8'h04
`define APEX_CMD_ACTIVATE      8'h05
`define APEX_CMD_SNAPSHOT      8'h06

// Host SPI status codes
`define APEX_STS_NOT_READY     8'h00
`define APEX_STS_OK            8'h01
`define APEX_STS_BAD_FRAME     8'h02
`define APEX_STS_BAD_COMMAND   8'h03
`define APEX_STS_BAD_RANGE     8'h04
`define APEX_STS_BUSY          8'h05
`define APEX_STS_INCOMPLETE    8'h06
`define APEX_STS_JOB_FAULT     8'h07

`endif // APEX_HOST_COMMANDS_VH
