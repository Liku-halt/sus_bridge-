`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

module tb_apex_monitor;
    reg clk, reset, do_abort, issue, trap;
    reg [`APEX_INST_BITS-1:0] ir;
    reg [15:0] acc_low16;
    reg [26:0] monitor_bus;

    wire monitor_active, monitor_out;
    wire [4:0] monitor_pin, monitor_pin_report, monitor_src;

    apex_monitor dut (
        .clk(clk), .reset(reset), .do_abort(do_abort),
        .issue(issue), .trap(trap), .ir(ir),
        .acc_low16(acc_low16), .monitor_bus(monitor_bus),
        .monitor_active(monitor_active), .monitor_out(monitor_out),
        .monitor_pin(monitor_pin), .monitor_pin_report(monitor_pin_report),
        .monitor_src(monitor_src)
    );

    always #5 clk = ~clk;
    integer checks;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_monitor: %0s", msg);
            $finish;
        end
    endtask

    initial begin
        checks = 0; clk = 0; reset = 1; do_abort = 0;
        issue = 0; trap = 0; ir = 0; acc_low16 = 0; monitor_bus = 27'd0;

        @(negedge clk);
        if (monitor_active || monitor_pin_report !== `APEX_GPIO_NONE) fail("reset");
        reset = 0;

        // Start 3-cycle lease on pin 12 watching src 10 (IRQ bit)
        ir = {`APEX_OP_MONITOR, 4'd12, 8'd10};
        acc_low16 = 16'd3;
        monitor_bus = 27'd1 << 10;
        issue = 1;
        @(posedge clk); #1;
        issue = 0;
        if (!monitor_active || monitor_pin !== 5'd12 ||
            monitor_pin_report !== 5'd12 || monitor_src !== 5'd10 || !monitor_out)
            fail("monitor start");
        checks = checks + 1;

        monitor_bus = 27'd0;
        #1;
        if (monitor_out) fail("monitor_out live tracking");

        // Countdown 3 -> 2 -> 1 -> 0
        @(posedge clk); #1;
        if (!monitor_active) fail("cycle 2 active");
        @(posedge clk); #1;
        if (!monitor_active) fail("cycle 1 active");
        @(posedge clk); #1;
        if (monitor_active || monitor_pin_report !== `APEX_GPIO_NONE) fail("expired");
        checks = checks + 1;

        // Abort cancels active monitor immediately
        acc_low16 = 16'd100; issue = 1;
        @(posedge clk); #1;
        issue = 0;
        if (!monitor_active) fail("re-armed");
        do_abort = 1;
        @(posedge clk); #1;
        do_abort = 0;
        if (monitor_active) fail("abort did not clear monitor");
        checks = checks + 1;

        $display("PASS: tb_apex_monitor (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
