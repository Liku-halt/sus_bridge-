`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

// Structural + sequential GPIO router owning pad output registers, dynamic OE, and idle levels.
module apex_gpio_router (
    input  wire                          clk,
    input  wire                          reset,
    input  wire                          restart,
    input  wire                          do_abort,
    input  wire [`APEX_GPIO_TOTAL-1:0]   pins,
    input  wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  sense_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  trigger_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    input  wire [`APEX_CTX_COUNT-1:0]    running,
    input  wire [`APEX_CTX_COUNT-1:0]    cs_asserted,
    input  wire [`APEX_CTX_COUNT*2-1:0]  drive_flat,
    input  wire [`APEX_CTX_COUNT*2-1:0]  oe_flat,
    input  wire [4:0]                    targets,
    input  wire                          monitor_active,
    input  wire [4:0]                    monitor_pin,
    input  wire                          monitor_out,
    input  wire [4:0]                    irq_pin,
    input  wire                          irq,
    input  wire [4:0]                    irq_cfg_pin,
    input  wire [3:0]                    mon_req_pin,
    input  wire                          issue,
    input  wire                          trap,
    input  wire                          ir_is_halt,
    input  wire [`APEX_CTX_BITS-1:0]     id,
    output wire [`APEX_CTX_COUNT*4-1:0]  samples_flat,
    output wire                          conflict,
    output wire                          mon_conflict,
    output wire                          irq_conflict,
    output reg  [14:0]                   gpio,
    output reg  [7:0]                    gpio_oe
);
    reg [14:0] idle_value;

    wire [`APEX_CTX_COUNT*15-1:0] outputs_flat;
    wire [14:0] monitor_claim, irq_claim, occupied;
    wire [14:0] next_gpio;
    wire [7:0]  next_oe;

    function [14:0] pin_bit;
        input [4:0] p;
        begin
            pin_bit = (p < `APEX_OUT_PIN_COUNT) ? (15'd1 << p[3:0]) : 15'd0;
        end
    endfunction

    apex_gpio_alloc u_alloc (
        .tx_pin_flat(tx_pin_flat),
        .side_pin_flat(side_pin_flat),
        .cs_pin_flat(cs_pin_flat),
        .running(running),
        .targets(targets),
        .monitor_active(monitor_active),
        .monitor_pin(monitor_pin),
        .irq_pin(irq_pin),
        .irq_cfg_pin(irq_cfg_pin),
        .mon_req_pin(mon_req_pin),
        .outputs_flat(outputs_flat),
        .monitor_claim(monitor_claim),
        .irq_claim(irq_claim),
        .occupied(occupied),
        .conflict(conflict),
        .mon_conflict(mon_conflict),
        .irq_conflict(irq_conflict)
    );

    apex_gpio_port_driver u_driver (
        .pins(pins),
        .tx_pin_flat(tx_pin_flat),
        .side_pin_flat(side_pin_flat),
        .sense_pin_flat(sense_pin_flat),
        .trigger_pin_flat(trigger_pin_flat),
        .cs_pin_flat(cs_pin_flat),
        .outputs_flat(outputs_flat),
        .running(running),
        .cs_asserted(cs_asserted),
        .drive_flat(drive_flat),
        .oe_flat(oe_flat),
        .idle_value(idle_value),
        .monitor_claim(monitor_claim),
        .monitor_out(monitor_out),
        .irq_claim(irq_claim),
        .irq(irq),
        .samples_flat(samples_flat),
        .next_gpio(next_gpio),
        .next_oe(next_oe)
    );

    reg [14:0] outputs_id;
    reg [1:0]  drive_id;
    reg [4:0]  tx_id, side_id;
    always @* begin
        case (id)
            3'd0: begin
                outputs_id = outputs_flat[0*15 +: 15];
                drive_id   = drive_flat[0*2 +: 2];
                tx_id      = tx_pin_flat[0*5 +: 5];
                side_id    = side_pin_flat[0*5 +: 5];
            end
            3'd1: begin
                outputs_id = outputs_flat[1*15 +: 15];
                drive_id   = drive_flat[1*2 +: 2];
                tx_id      = tx_pin_flat[1*5 +: 5];
                side_id    = side_pin_flat[1*5 +: 5];
            end
            3'd2: begin
                outputs_id = outputs_flat[2*15 +: 15];
                drive_id   = drive_flat[2*2 +: 2];
                tx_id      = tx_pin_flat[2*5 +: 5];
                side_id    = side_pin_flat[2*5 +: 5];
            end
            3'd3: begin
                outputs_id = outputs_flat[3*15 +: 15];
                drive_id   = drive_flat[3*2 +: 2];
                tx_id      = tx_pin_flat[3*5 +: 5];
                side_id    = side_pin_flat[3*5 +: 5];
            end
            3'd4: begin
                outputs_id = outputs_flat[4*15 +: 15];
                drive_id   = drive_flat[4*2 +: 2];
                tx_id      = tx_pin_flat[4*5 +: 5];
                side_id    = side_pin_flat[4*5 +: 5];
            end
            default: begin
                outputs_id = 15'd0;
                drive_id   = 2'd0;
                tx_id      = `APEX_GPIO_NONE;
                side_id    = `APEX_GPIO_NONE;
            end
        endcase
    end

    always @(posedge clk) begin
        if (reset) begin
            idle_value <= 15'd0;
            gpio       <= 15'd0;
            gpio_oe    <= 8'd0;
        end else if (do_abort) begin
            idle_value <= 15'd0;
            gpio       <= 15'd0;
            gpio_oe    <= 8'd0;
        end else begin
            gpio    <= next_gpio;
            gpio_oe <= next_oe;
            if (restart)
                idle_value <= 15'd0;
            else if (issue && (trap || ir_is_halt)) begin
                idle_value <= (idle_value & ~outputs_id) |
                              (!trap && drive_id[0] ? pin_bit(tx_id)   : 15'd0) |
                              (!trap && drive_id[1] ? pin_bit(side_id) : 15'd0);
            end
        end
    end
endmodule
`default_nettype wire
