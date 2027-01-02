// Auto-generated from apex_isa.json by tools/gen_isa.py — do not edit manually.
// APEX V3.0 host-visible address map and transaction lengths
`ifndef APEX_MEMORY_MAP_VH
`define APEX_MEMORY_MAP_VH

// Address regions (addr[15:12])
`define APEX_RGN_GLOBAL         4'h0
`define APEX_RGN_IMEM           4'h1
`define APEX_RGN_SUBMIT         4'h2
`define APEX_RGN_CTX            4'h3
`define APEX_RGN_SLOT           4'h5

// IMEM bank selectors (addr[15:8])
`define APEX_IMEM_ACTIVE_RGN    8'h10
`define APEX_IMEM_STAGE_RGN     8'h11

// Global register addresses
`define APEX_ADDR_SNAPSHOT      16'h0F00
`define APEX_ADDR_IRQ_CFG       16'h0F04
`define APEX_ADDR_EVT_CLR       16'h0F08
`define APEX_ADDR_ABORT         16'h0F0C
`define APEX_ADDR_SCRATCH_BASE  16'h0F10

// SUBMIT destination nibbles (addr[11:8])
`define APEX_DST_GROUP          4'hE
`define APEX_DST_SCALAR         4'hF

// Per-context register offsets (addr[7:0])
`define APEX_CTX_OFF_PROFILE    8'h00
`define APEX_CTX_OFF_STATE      8'h04
`define APEX_CTX_OFF_PINS_EXT   8'h0C

// Expected payload/reply lengths
`define APEX_LEN_PROFILE        8'd12
`define APEX_LEN_STATE          8'd8
`define APEX_LEN_PINS_EXT       8'd2
`define APEX_LEN_SLOT_READ      8'd16
`define APEX_LEN_SLOT_RELEASE   8'd0
`define APEX_LEN_SNAPSHOT       8'd16
`define APEX_LEN_IRQ_CFG        8'd3
`define APEX_LEN_EVT_CLR        8'd2
`define APEX_LEN_ABORT          8'd1
`define APEX_LEN_SCRATCH        8'd4
`define APEX_LEN_ACTIVATE       8'd2

// SUBMIT mode flags
`define APEX_SUBMIT_BROADCAST   8'h00
`define APEX_SUBMIT_STRIPE      8'h01

`endif // APEX_MEMORY_MAP_VH
