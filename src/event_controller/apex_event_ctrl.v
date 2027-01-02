`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"
`include "apex_registers.vh"

// Sticky 16-bit event register, IRQ mask/pin configuration, and combinational IRQ output.
module apex_event_ctrl (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         restart,
    input  wire                         do_irq_cfg,
    input  wire                         do_evt_clr,
    input  wire                         do_abort,
    input  wire [4:0]                   cfg_irq_pin,
    input  wire [15:0]                  cfg_irq_mask,
    input  wire [15:0]                  clr_mask,
    input  wire [`APEX_CTX_COUNT-1:0]   running,
    input  wire                         issue,
    input  wire                         trap,
    input  wire [`APEX_INST_BITS-1:0]   ir,
    input  wire [`APEX_CTX_BITS-1:0]    id,
    output reg  [`APEX_EVENT_COUNT-1:0] events,
    output reg  [`APEX_EVENT_COUNT-1:0] irq_mask,
    output reg  [4:0]                   irq_pin,
    output wire                         irq
);
    assign irq = |(events & irq_mask);

    always @(posedge clk) begin
        if (reset) begin
            events   <= {`APEX_EVENT_COUNT{1'b0}};
            irq_mask <= {`APEX_EVENT_COUNT{1'b0}};
            irq_pin  <= `APEX_GPIO_NONE;
        end else begin
            if (restart)
                events <= {`APEX_EVENT_COUNT{1'b0}};

            if (do_irq_cfg) begin
                irq_pin  <= cfg_irq_pin;
                irq_mask <= cfg_irq_mask;
            end else if (do_evt_clr) begin
                events <= events & ~clr_mask;
            end else if (do_abort) begin
                events <= events | ({11'd0, running} << `APEX_EVT_FAULT_BASE);
            end else if (issue) begin
                if (trap)
                    events[id + `APEX_EVT_FAULT_BASE] <= 1'b1;
                else if (ir == `APEX_INST_HALT)
                    events[id] <= 1'b1;
                else if (ir[15:12] == `APEX_OP_EVT)
                    events[ir[3:0]] <= (ir[11:8] == `APEX_EVT_SIGNAL);
            end
        end
    end
endmodule
`default_nettype wire
