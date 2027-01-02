`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

// Combinational GPIO pin-mask allocator, occupancy tracker, and conflict detector.
module apex_gpio_alloc (
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [4:0]                    targets,
    input  wire                          monitor_active,
    input  wire [4:0]                    monitor_pin,
    input  wire [4:0]                    irq_pin,
    input  wire [4:0]                    irq_cfg_pin,
    input  wire [3:0]                    mon_req_pin,
    output wire [`APEX_CTX_COUNT*15-1:0] outputs_flat,
    output wire [14:0]                   monitor_claim,
    output wire [14:0]                   irq_claim,
    output reg  [14:0]                   occupied,
    output reg                           conflict,
    output wire                          mon_conflict,
    output wire                          irq_conflict
);
    function [14:0] pin_bit;
        input [4:0] p;
        begin
            pin_bit = (p < `APEX_OUT_PIN_COUNT) ? (15'd1 << p[3:0]) : 15'd0;
        end
    endfunction

    genvar g;
    generate for (g = 0; g < `APEX_CTX_COUNT; g = g + 1) begin: gen_outputs
        assign outputs_flat[g*15 +: 15] =
            pin_bit(tx_pin_flat[g*5 +: 5]) |
            pin_bit(side_pin_flat[g*5 +: 5]) |
            pin_bit(cs_pin_flat[g*5 +: 5]);
    end endgenerate

    assign monitor_claim = monitor_active ? pin_bit(monitor_pin) : 15'd0;
    assign irq_claim     = pin_bit(irq_pin);

    reg [14:0] claimed;
    integer j;
    always @* begin
        occupied = monitor_claim;
        for (j = 0; j < `APEX_CTX_COUNT; j = j + 1)
            if (running[j])
                occupied = occupied | outputs_flat[j*15 +: 15];

        claimed  = occupied | irq_claim;
        conflict = |(running & targets);
        for (j = 0; j < `APEX_CTX_COUNT; j = j + 1) begin
            if (targets[j]) begin
                if (|(claimed & outputs_flat[j*15 +: 15]))
                    conflict = 1'b1;
                claimed = claimed | outputs_flat[j*15 +: 15];
            end
        end
    end

    assign mon_conflict = |(pin_bit({1'b0, mon_req_pin}) & (occupied | irq_claim));
    assign irq_conflict = |(occupied & pin_bit(irq_cfg_pin));
endmodule
`default_nettype wire
