`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

// Countdown pin lease monitor and diagnostic multiplexer.
module apex_monitor (
    input  wire                       clk,
    input  wire                       reset,
    input  wire                       do_abort,
    input  wire                       issue,
    input  wire                       trap,
    input  wire [`APEX_INST_BITS-1:0] ir,
    input  wire [15:0]                acc_low16,
    input  wire [26:0]                monitor_bus,
    output wire                       monitor_active,
    output wire                       monitor_out,
    output reg  [4:0]                 monitor_pin,
    output wire [4:0]                 monitor_pin_report,
    output reg  [4:0]                 monitor_src
);
    reg [15:0] monitor_left;

    assign monitor_active     = (monitor_left != 16'd0);
    assign monitor_out        = (monitor_src <= `APEX_MON_SRC_MAX) ?
                                monitor_bus[monitor_src] : 1'b0;
    assign monitor_pin_report = monitor_active ? monitor_pin : `APEX_GPIO_NONE;

    always @(posedge clk) begin
        if (reset) begin
            monitor_left <= 16'd0;
            monitor_pin  <= `APEX_GPIO_NONE;
            monitor_src  <= 5'd0;
        end else begin
            if (monitor_left != 16'd0)
                monitor_left <= monitor_left - 16'd1;

            if (do_abort) begin
                monitor_left <= 16'd0;
            end else if (issue && !trap && ir[15:12] == `APEX_OP_MONITOR) begin
                monitor_pin  <= {1'b0, ir[11:8]};
                monitor_src  <= ir[4:0];
                monitor_left <= acc_low16;
            end
        end
    end
endmodule
`default_nettype wire
