`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"
`include "apex_memory_map.vh"

module tb_apex_program_store;
    reg clk, rst_n, ena, request, bad_frame, consume, quiescent, fetch;
    reg [`APEX_SPI_BODY_BITS-1:0] body;
    reg [4:0] body_bytes;
    reg [`APEX_PC_BITS-1:0] pc;

    wire ready, reply_valid, restart, instruction_valid;
    wire [`APEX_SPI_BODY_BITS-1:0] reply;
    wire [`APEX_PC_BITS-1:0] entry_pc;
    wire [`APEX_INST_BITS-1:0] instruction;

    apex_program_store dut (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .request(request), .bad_frame(bad_frame),
        .body(body), .body_bytes(body_bytes),
        .ready(ready), .reply_valid(reply_valid), .reply(reply), .consume(consume),
        .quiescent(quiescent), .restart(restart), .entry_pc(entry_pc),
        .fetch(fetch), .pc(pc),
        .instruction_valid(instruction_valid), .instruction(instruction)
    );

    always #5 clk = ~clk;
    integer checks;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_program_store at %0t: %0s (reply=%h)", $time, msg, reply);
            $finish;
        end
    endtask

    task send_req;
        input [`APEX_SPI_BODY_BITS-1:0] b;
        input [4:0] bb;
        input bf;
        input [7:0] exp_sts;
        input [127:0] exp_data;
        input check_data;
        begin
            @(negedge clk);
            body = b; body_bytes = bb;
            request = !bf; bad_frame = bf;
            @(posedge clk); #1;
            request = 0; bad_frame = 0;
            while (!reply_valid) @(posedge clk);
            #1;
            if (reply[191:184] !== exp_sts) fail("unexpected status");
            if (check_data && reply[127:0] !== exp_data) fail("unexpected read data");
            consume = 1;
            @(posedge clk); #1;
            consume = 0;
            checks = checks + 1;
        end
    endtask

    initial begin
        checks = 0; clk = 0; rst_n = 0; ena = 1;
        request = 0; bad_frame = 0; consume = 0;
        quiescent = 1; fetch = 1; pc = 0; body = 0; body_bytes = 0;

        #50; rst_n = 1; #20;
        if (!ready || instruction_valid) fail("reset state");

        // 1. bad_frame -> BAD_FRAME
        send_req(192'd0, 5'd8, 1'b1, `APEX_STS_BAD_FRAME, 128'd0, 1'b0);

        // 2. Write to active IMEM (0x1000) -> BAD_RANGE; non-contiguous stage -> BAD_RANGE
        send_req({`APEX_CMD_WRITE, 8'h01, 16'h1000, 8'd2, 24'd0, 128'd0},
                 5'd10, 1'b0, `APEX_STS_BAD_RANGE, 128'd0, 1'b0);
        send_req({`APEX_CMD_WRITE, 8'h02, 16'h1102, 8'd2, 24'd0, 128'd0},
                 5'd10, 1'b0, `APEX_STS_BAD_RANGE, 128'd0, 1'b0);

        // 3. Stage 2 words (4 bytes) little-endian: word0=0x1234, word1=0x5678
        send_req({`APEX_CMD_WRITE, 8'h03, 16'h1100, 8'd4, 24'd0, {32'h3412_7856, 96'd0}},
                 5'd12, 1'b0, `APEX_STS_OK, 128'd0, 1'b0);
        send_req({`APEX_CMD_READ, 8'h04, 16'h1100, 8'd4, 24'd0, 128'd0},
                 5'd8, 1'b0, `APEX_STS_OK, {32'h3412_7856, 96'd0}, 1'b1);

        // 4. ACTIVATE validation: incomplete, entry >= words, !quiescent, valid
        send_req({`APEX_CMD_ACTIVATE, 8'h05, 16'h1000, 8'd2, 24'd0, {16'h0300, 112'd0}},
                 5'd10, 1'b0, `APEX_STS_INCOMPLETE, 128'd0, 1'b0);
        send_req({`APEX_CMD_ACTIVATE, 8'h06, 16'h1000, 8'd2, 24'd0, {16'h0202, 112'd0}},
                 5'd10, 1'b0, `APEX_STS_BAD_RANGE, 128'd0, 1'b0);
        quiescent = 0;
        send_req({`APEX_CMD_ACTIVATE, 8'h07, 16'h1000, 8'd2, 24'd0, {16'h0201, 112'd0}},
                 5'd10, 1'b0, `APEX_STS_BUSY, 128'd0, 1'b0);
        quiescent = 1;
        send_req({`APEX_CMD_ACTIVATE, 8'h08, 16'h1000, 8'd2, 24'd0, {16'h0201, 112'd0}},
                 5'd10, 1'b0, `APEX_STS_OK, 128'd0, 1'b0);

        if (entry_pc !== 7'd1) fail("entry_pc");
        pc = 7'd1;
        @(posedge clk); #1;
        if (!instruction_valid || instruction !== 16'h5678) fail("fetched word 1");
        pc = 7'd2;
        @(posedge clk); #1;
        if (instruction_valid) fail("out of active_bytes must be invalid");
        checks = checks + 1;

        // 5. Write new staged image while continuously fetching active word 0 (0x1234)
        pc = 7'd0;
        @(posedge clk); #1;
        send_req({`APEX_CMD_WRITE, 8'h09, 16'h1100, 8'd2, 24'd0, {16'hBEEF, 112'd0}},
                 5'd10, 1'b0, `APEX_STS_OK, 128'd0, 1'b0);
        if (!instruction_valid || instruction !== 16'h1234) fail("active bank corrupted");
        checks = checks + 1;

        $display("PASS: tb_apex_program_store (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
