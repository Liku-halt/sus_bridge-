// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.
// APEX V3.0 architectural parameters and fault codes
`ifndef APEX_CONFIG_VH
`define APEX_CONFIG_VH

`define APEX_IMEM_WORDS       128
`define APEX_IMEM_BYTES       256
`define APEX_BANKS            2
`define APEX_PC_BITS          7
`define APEX_INST_BITS        16
`define APEX_ADDR_BITS        16

`define APEX_LANE_COUNT       4
`define APEX_SCALAR_ID        4
`define APEX_CTX_COUNT        5
`define APEX_CTX_BITS         3

`define APEX_SLOT_COUNT       4
`define APEX_SLOT_BITS        2
`define APEX_SLOT_BYTES       16
`define APEX_SLOT_BITS_WIDE   128
`define APEX_SCRATCH_COUNT    4
`define APEX_EVENT_COUNT      16

`define APEX_GPIO_TOTAL       20
`define APEX_GPIO_BIDIR_START 0
`define APEX_GPIO_BIDIR_END   7
`define APEX_GPIO_BIDIR_COUNT 8
`define APEX_GPIO_OUT_START   8
`define APEX_GPIO_OUT_END     14
`define APEX_GPIO_OUT_COUNT   7
`define APEX_GPIO_IN_START    15
`define APEX_GPIO_IN_END      19
`define APEX_GPIO_IN_COUNT    5
`define APEX_GPIO_NONE        5'd31
`define APEX_OUT_PIN_COUNT    15

`define APEX_SPI_BODY_BYTES   24
`define APEX_SPI_BODY_BITS    192
`define APEX_CRC_INIT         16'hFFFF
`define APEX_CRC_POLY         16'h1021
`define APEX_SPI_MIN_BITS     80
`define APEX_SPI_MAX_BITS     208

`define APEX_MIN_SPI_PERIOD   8
`define APEX_MON_SRC_MAX      26

`define APEX_FAULT_OOB        8'hFC
`define APEX_FAULT_ILLEGAL    8'hFD
`define APEX_FAULT_ABORT      8'hFE
`define APEX_ABORT_MAGIC      8'hA5

`endif // APEX_CONFIG_VH
