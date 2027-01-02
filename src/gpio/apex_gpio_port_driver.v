`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

// Modular read/write GPIO port driver with per-cycle dynamic OE control on G0..G7.
module apex_gpio_port_driver (
    input  wire [`APEX_GPIO_TOTAL-1:0]   pins,
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  sense_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  trigger_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT*15-1:0] outputs_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [`APEX_CTX_COUNT-1:0]    cs_asserted,
    input  wire [`APEX_CTX_COUNT*2-1:0]  drive_flat,
    input  wire [`APEX_CTX_COUNT*2-1:0]  oe_flat,
    input  wire [14:0]                   idle_value,
    input  wire [14:0]                   monitor_claim,
    input  wire                          monitor_out,
    input  wire [14:0]                   irq_claim,
    input  wire                          irq,
    output wire [`APEX_CTX_COUNT*4-1:0]  samples_flat,
    output reg  [14:0]                   next_gpio,
    output reg  [7:0]                    next_oe
);
    function [14:0] pin_bit;
        input [4:0] p;
        begin
            pin_bit = (p < `APEX_OUT_PIN_COUNT) ? (15'd1 << p[3:0]) : 15'd0;
        end
    endfunction

    function readable;
        input [4:0] p;
        begin
            readable = (p < 5'd8) || (p >= 5'd15 && p < 5'd20);
        end
    endfunction

    genvar g;
    generate for (g = 0; g < `APEX_CTX_COUNT; g = g + 1) begin: gen_samples
        wire [4:0] tx_p   = tx_pin_flat[g*5 +: 5];
        wire [4:0] side_p = side_pin_flat[g*5 +: 5];
        wire [4:0] sns_p  = sense_pin_flat[g*5 +: 5];
        wire [4:0] trg_p  = trigger_pin_flat[g*5 +: 5];
        assign samples_flat[g*4 +: 4] = {
            readable(trg_p) ? pins[trg_p]       : 1'b0,
            readable(sns_p) ? pins[sns_p]       : 1'b0,
            (side_p < 5'd8) ? pins[side_p[2:0]] : 1'b0,
            (tx_p   < 5'd8) ? pins[tx_p[2:0]]   : 1'b0
        };
    end endgenerate

    reg [14:0] full_oe;
    integer p;
    always @* begin
        next_gpio = idle_value;
        full_oe   = 15'd0;
        for (p = 0; p < `APEX_CTX_COUNT; p = p + 1) begin
            if (running[p]) begin
                next_gpio = (next_gpio & ~outputs_flat[p*15 +: 15]) |
                    (idle_value & outputs_flat[p*15 +: 15] & 15'h7F00 &
                     ~(oe_flat[p*2]     ? pin_bit(tx_pin_flat[p*5 +: 5])   : 15'd0) &
                     ~(oe_flat[p*2 + 1] ? pin_bit(side_pin_flat[p*5 +: 5]) : 15'd0)) |
                    (drive_flat[p*2]     ? pin_bit(tx_pin_flat[p*5 +: 5])   : 15'd0) |
                    (drive_flat[p*2 + 1] ? pin_bit(side_pin_flat[p*5 +: 5]) : 15'd0);
                full_oe = full_oe |
                    (oe_flat[p*2]     ? pin_bit(tx_pin_flat[p*5 +: 5])   : 15'd0) |
                    (oe_flat[p*2 + 1] ? pin_bit(side_pin_flat[p*5 +: 5]) : 15'd0) |
                    (cs_asserted[p]   ? pin_bit(cs_pin_flat[p*5 +: 5])   : 15'd0);
            end
        end
        next_gpio = (next_gpio & ~(irq_claim | monitor_claim)) |
                    (irq ? irq_claim : 15'd0) |
                    (monitor_out ? monitor_claim : 15'd0);
        full_oe = full_oe | monitor_claim | irq_claim;
        next_oe = full_oe[7:0];
    end
endmodule
`default_nettype wire
