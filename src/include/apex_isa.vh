// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.
// APEX V3.0 Rev 2 instruction encodings
`ifndef APEX_ISA_VH
`define APEX_ISA_VH

// Major opcodes (ir[15:12])
`define APEX_OP_SYS          4'h0
`define APEX_OP_LDI          4'h1
`define APEX_OP_ALU          4'h2
`define APEX_OP_MEM          4'h3
`define APEX_OP_BR           4'h4
`define APEX_OP_PIN          4'h5
`define APEX_OP_DELAY        4'h6
`define APEX_OP_WAVE         4'h7
`define APEX_OP_EVT          4'h8
`define APEX_OP_MONITOR      4'h9
`define APEX_OP_FORWARD      4'hA
`define APEX_OP_COUNT        4'hB
`define APEX_OP_LOOP         4'hC
`define APEX_OP_FAIL         4'hD

// SYS sub-opcodes (ir[11:0])
`define APEX_SYS_HALT        12'h000
`define APEX_SYS_NOP         12'h001
`define APEX_SYS_RET         12'h002
`define APEX_SYS_GET         12'h003
`define APEX_SYS_PUT         12'h004
`define APEX_SYS_NEXT        12'h005
`define APEX_SYS_REWIND      12'h006
`define APEX_SYS_ID          12'h007
`define APEX_SYS_LEN         12'h008
`define APEX_SYS_PACK        12'h009
`define APEX_SYS_CSLOW       12'h00A
`define APEX_SYS_CSHIGH      12'h00B
`define APEX_SYS_ODBIT       12'h00C
`define APEX_SYS_INBIT       12'h00D

// ALU sub-opcodes (ir[11:8])
`define APEX_ALU_ADD         4'h0
`define APEX_ALU_SUB         4'h1
`define APEX_ALU_AND         4'h2
`define APEX_ALU_OR          4'h3
`define APEX_ALU_XOR         4'h4
`define APEX_ALU_SHL         4'h5
`define APEX_ALU_SHR         4'h6
`define APEX_ALU_EQ          4'h7

// MEM sub-opcodes (ir[11:8])
`define APEX_MEM_LD          4'h0
`define APEX_MEM_ST          4'h1

// BR sub-opcodes (ir[11:8])
`define APEX_BR_JMP          4'h0
`define APEX_BR_JZ           4'h1
`define APEX_BR_JNZ          4'h2
`define APEX_BR_MORE         4'h3
`define APEX_BR_END          4'h4
`define APEX_BR_JERR         4'h5
`define APEX_BR_CALL         4'h6

// PIN sub-opcodes (ir[11:8])
`define APEX_PIN_LOW         4'h0
`define APEX_PIN_HIGH        4'h1
`define APEX_PIN_FLOAT       4'h2
`define APEX_PIN_DRAIN       4'h3
`define APEX_PIN_SAMPLE      4'h4
`define APEX_PIN_WAIT0       4'h5
`define APEX_PIN_WAIT1       4'h6

// Pin roles (ir[5:4])
`define APEX_ROLE_DATA       2'd0
`define APEX_ROLE_SIDE       2'd1
`define APEX_ROLE_SENSE      2'd2
`define APEX_ROLE_GO         2'd3

// WAVE sub-opcodes (ir[11:8])
`define APEX_WAVE_UART       4'h0
`define APEX_WAVE_SPI        4'h1
`define APEX_WAVE_SPI0       4'h1
`define APEX_WAVE_PWM8       4'h2
`define APEX_WAVE_RX         4'h3
`define APEX_WAVE_PWM16      4'h4
`define APEX_WAVE_MANCHESTER 4'h5
`define APEX_WAVE_PAIR       4'h6
`define APEX_WAVE_SPI1       4'h7
`define APEX_WAVE_SPI2       4'h8
`define APEX_WAVE_SPI3       4'h9
`define APEX_WAVE_SYNC       4'hA

// EVT sub-opcodes (ir[11:8])
`define APEX_EVT_SIGNAL      4'h0
`define APEX_EVT_ACK         4'h1

// Derived 16-bit instruction word constants
`define APEX_INST_HALT       16'h0000
`define APEX_INST_ODBIT      16'h000C
`define APEX_INST_WAVE_PAIR  16'h7600
`define APEX_INST_WAVE_SYNC  16'h7A00

`endif // APEX_ISA_VH
