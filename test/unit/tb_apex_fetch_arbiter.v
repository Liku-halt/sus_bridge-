`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

module tb_apex_fetch_arbiter;
    reg  clk, reset, restart, request, monitor_active;
    reg  [`APEX_CTX_COUNT-1:0]   running, timed, barrier;
    reg  [`APEX_CTX_COUNT*8-1:0] ip_flat;
    wire quiescent, fetch, issue;
    wire [`APEX_PC_BITS-1:0]  pc;
    wire [`APEX_CTX_BITS-1:0] id;

    apex_fetch_arbiter dut (
        .clk(clk), .reset(reset), .restart(restart),
        .request(request), .monitor_active(monitor_active),
        .running(running), .timed(timed), .barrier(barrier),
        .ip_flat(ip_flat),
        .quiescent(quiescent), .fetch(fetch), .pc(pc),
        .issue(issue), .id(id)
    );

    always #5 clk = ~clk;

    integer checks;
    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_fetch_arbiter at %0t: %0s", $time, msg);
            $finish;
        end
    endtask

    initial begin
        checks = 0;
        clk = 0; reset = 1; restart = 0; request = 0; monitor_active = 0;
        running = 5'b00000; timed = 5'b00000; barrier = 5'b00000;
        ip_flat = {8'h14, 8'h13, 8'h12, 8'h11, 8'h10};
        @(negedge clk);
        if (!quiescent || fetch || issue) fail("reset outputs");
        checks = checks + 1;

        reset = 0;
        @(negedge clk);
        if (!quiescent || fetch || issue) fail("idle quiescent");
        monitor_active = 1;
        #1;
        if (quiescent) fail("monitor_active must clear quiescent");
        monitor_active = 0;
        checks = checks + 1;

        // Enable contexts 1 and 4 -> expect round-robin: 1 then 4 then 1
        running = 5'b10010;
        #1;
        if (quiescent || !fetch || pc !== 7'h11 || issue) fail("first fetch ctx 1");
        @(posedge clk); #1;
        if (fetch || !issue || id !== 3'd1) fail("issue ctx 1");
        @(posedge clk); #1;
        if (!fetch || pc !== 7'h14 || issue) fail("second fetch ctx 4");
        @(posedge clk); #1;
        if (fetch || !issue || id !== 3'd4) fail("issue ctx 4");
        checks = checks + 1;

        // Host request holds off issue (unretired instruction will refetch)
        @(posedge clk); #1;
        if (!fetch || pc !== 7'h11) fail("fetch ctx 1 before request");
        @(posedge clk); #1;
        request = 1;
        #1;
        if (issue || fetch) fail("request must suppress issue and fetch");
        @(posedge clk); #1;
        request = 0;
        #1;
        if (!fetch || pc !== 7'h11 || issue) fail("refetch ctx 1 after request");
        checks = checks + 1;

        // Skip timed / barrier contexts
        running = 5'b11111;
        timed   = 5'b00010; // ctx 1 timed
        barrier = 5'b00100; // ctx 2 barrier
        @(posedge clk); #1; // issue ctx 1 (was pending from above)
        @(posedge clk); #1; // rr=2, skips 2 (barrier), picks 3
        if (!fetch || pc !== 7'h13) fail("skip timed/barrier");
        @(posedge clk); #1;
        if (!issue || id !== 3'd3) fail("issue ctx 3");
        checks = checks + 1;

        // Restart resets rr back to 0 and suppresses fetch/issue
        restart = 1;
        #1;
        if (fetch || issue) fail("restart suppress");
        @(posedge clk); #1;
        restart = 0;
        #1;
        if (!fetch || pc !== 7'h10) fail("restart must reset rr to 0");
        checks = checks + 1;

        $display("PASS: tb_apex_fetch_arbiter (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
