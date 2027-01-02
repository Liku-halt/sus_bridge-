`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

module tb_apex_event_ctrl;
    reg clk, reset, restart;
    reg do_irq_cfg, do_evt_clr, do_abort;
    reg [4:0] cfg_irq_pin;
    reg [15:0] cfg_irq_mask, clr_mask;
    reg [`APEX_CTX_COUNT-1:0] running;
    reg issue, trap;
    reg [`APEX_INST_BITS-1:0] ir;
    reg [`APEX_CTX_BITS-1:0] id;

    wire [`APEX_EVENT_COUNT-1:0] events, irq_mask;
    wire [4:0] irq_pin;
    wire irq;

    apex_event_ctrl dut (
        .clk(clk), .reset(reset), .restart(restart),
        .do_irq_cfg(do_irq_cfg), .do_evt_clr(do_evt_clr), .do_abort(do_abort),
        .cfg_irq_pin(cfg_irq_pin), .cfg_irq_mask(cfg_irq_mask), .clr_mask(clr_mask),
        .running(running), .issue(issue), .trap(trap), .ir(ir), .id(id),
        .events(events), .irq_mask(irq_mask), .irq_pin(irq_pin), .irq(irq)
    );

    always #5 clk = ~clk;
    integer checks;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_event_ctrl: %0s (events=%h mask=%h irq=%b)",
                     msg, events, irq_mask, irq);
            $finish;
        end
    endtask

    initial begin
        checks = 0; clk = 0; reset = 1; restart = 0;
        do_irq_cfg = 0; do_evt_clr = 0; do_abort = 0;
        cfg_irq_pin = `APEX_GPIO_NONE; cfg_irq_mask = 0; clr_mask = 0;
        running = 0; issue = 0; trap = 0; ir = 0; id = 0;

        @(negedge clk);
        if (events !== 16'd0 || irq_pin !== `APEX_GPIO_NONE || irq) fail("reset");
        reset = 0;

        // Configure IRQ pin 14 and mask bit 5 (ctx 0 fault) + bit 11 (SW event 11)
        cfg_irq_pin = 5'd14; cfg_irq_mask = 16'h0820; do_irq_cfg = 1;
        @(posedge clk); #1;
        do_irq_cfg = 0;
        if (irq_pin !== 5'd14 || irq_mask !== 16'h0820 || irq) fail("irq_cfg");
        checks = checks + 1;

        // HALT ctx 2 sets bit 2 (unmasked -> irq stays 0)
        id = 3'd2; ir = `APEX_INST_HALT; issue = 1;
        @(posedge clk); #1;
        if (events !== 16'h0004 || irq) fail("HALT event bit");

        // SIGNAL 11 sets bit 11 (masked -> irq goes 1)
        ir = {`APEX_OP_EVT, `APEX_EVT_SIGNAL, 8'd11};
        @(posedge clk); #1;
        if (events !== 16'h0804 || !irq) fail("SIGNAL 11 irq assert");

        // ACK 11 clears bit 11 (irq goes 0)
        ir = {`APEX_OP_EVT, `APEX_EVT_ACK, 8'd11};
        @(posedge clk); #1;
        issue = 0;
        if (events !== 16'h0004 || irq) fail("ACK 11 irq clear");
        checks = checks + 1;

        // Abort sets fault bits for running contexts (e.g. ctx 0 and 4 -> bits 5 and 9)
        running = 5'b10001; do_abort = 1;
        @(posedge clk); #1;
        do_abort = 0;
        if (events !== 16'h0224 || !irq) fail("abort fault bits");
        checks = checks + 1;

        // Event clear clears bit 5
        clr_mask = 16'h0020; do_evt_clr = 1;
        @(posedge clk); #1;
        do_evt_clr = 0;
        if (events !== 16'h0204 || irq) fail("evt_clr");
        checks = checks + 1;

        // Restart clears events while preserving irq_pin/irq_mask
        restart = 1;
        @(posedge clk); #1;
        restart = 0;
        if (events !== 16'd0 || irq_pin !== 5'd14 || irq_mask !== 16'h0820)
            fail("restart preserve irq cfg");
        checks = checks + 1;

        $display("PASS: tb_apex_event_ctrl (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
