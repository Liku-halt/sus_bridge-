`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

module tb_apex_shared_regs;
    reg clk, reset, restart;
    reg [`APEX_PC_BITS-1:0] entry_pc;
    reg do_submit, do_cfg_write, do_pins_ext_write, do_abort, do_scratch_write;
    reg [3:0] dst;
    reg [1:0] reg_index;
    reg [127:0] payload;
    reg [4:0] selected_targets;
    reg [`APEX_SLOT_BITS-1:0] free_slot;
    reg stripe;
    reg issue, trap, dec_write_acc, dec_jump, more;
    reg [`APEX_INST_BITS-1:0] ir;
    reg [`APEX_CTX_BITS-1:0] id;
    reg [31:0] dec_value;
    reg [4:0] job_size;
    reg [`APEX_CTX_COUNT-1:0] together, got;
    reg [`APEX_CTX_COUNT*8-1:0] received_flat;

    wire booted;
    wire [`APEX_CTX_COUNT*96-1:0] cfg_flat;
    wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat, trigger_pin_flat;
    wire [`APEX_CTX_COUNT*32-1:0] acc_flat;
    wire [`APEX_CTX_COUNT*8-1:0]  ip_flat;
    wire [`APEX_CTX_COUNT-1:0]    linked, running, barrier, cs_asserted;
    wire [`APEX_CTX_COUNT*2-1:0]  slot_flat;
    wire [`APEX_CTX_COUNT*5-1:0]  cursor_flat;
    wire [`APEX_CTX_COUNT*3-1:0]  stride_flat;
    wire [31:0] scratch_sel_host, scratch_sel_exec;

    apex_shared_regs dut (
        .clk(clk), .reset(reset), .restart(restart), .entry_pc(entry_pc),
        .do_submit(do_submit), .do_cfg_write(do_cfg_write),
        .do_pins_ext_write(do_pins_ext_write), .do_abort(do_abort),
        .do_scratch_write(do_scratch_write), .dst(dst), .reg_index(reg_index),
        .payload(payload), .selected_targets(selected_targets),
        .free_slot(free_slot), .stripe(stripe),
        .issue(issue), .trap(trap), .ir(ir), .id(id),
        .dec_value(dec_value), .dec_write_acc(dec_write_acc),
        .dec_jump(dec_jump), .more(more), .job_size(job_size),
        .together(together), .got(got), .received_flat(received_flat),
        .booted(booted), .cfg_flat(cfg_flat),
        .cs_pin_flat(cs_pin_flat), .trigger_pin_flat(trigger_pin_flat),
        .acc_flat(acc_flat), .ip_flat(ip_flat), .linked(linked),
        .running(running), .barrier(barrier), .cs_asserted(cs_asserted),
        .slot_flat(slot_flat), .cursor_flat(cursor_flat),
        .stride_flat(stride_flat),
        .scratch_sel_host(scratch_sel_host), .scratch_sel_exec(scratch_sel_exec)
    );

    always #5 clk = ~clk;
    integer checks;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_shared_regs: %0s", msg);
            $finish;
        end
    endtask

    initial begin
        checks = 0; clk = 0; reset = 1; restart = 0; entry_pc = 7'd10;
        do_submit = 0; do_cfg_write = 0; do_pins_ext_write = 0;
        do_abort = 0; do_scratch_write = 0;
        dst = 0; reg_index = 0; payload = 0; selected_targets = 0;
        free_slot = 0; stripe = 0;
        issue = 0; trap = 0; ir = 0; id = 0;
        dec_value = 0; dec_write_acc = 0; dec_jump = 0; more = 1; job_size = 5'd4;
        together = 0; got = 0; received_flat = 0;

        @(negedge clk);
        if (booted || running !== 5'd0 || cs_pin_flat[4:0] !== `APEX_GPIO_NONE)
            fail("reset state");
        reset = 0;

        // Restart sets booted; cfg_write and scratch_write
        restart = 1;
        @(posedge clk); #1;
        restart = 0;
        if (!booted) fail("booted after restart");

        dst = 4'd1; payload = {8'd9, 8'd10, 8'd15, 8'hFF, 96'd0}; do_cfg_write = 1;
        @(posedge clk); #1;
        do_cfg_write = 0;
        if (cfg_flat[1*96 + 92 -: 5] !== 5'd9 || cfg_flat[1*96 + 71 -: 8] !== 8'hFF)
            fail("cfg_write");

        reg_index = 2'd2; payload = {32'h78563412, 96'd0}; do_scratch_write = 1;
        @(posedge clk); #1;
        do_scratch_write = 0;
        if (scratch_sel_host !== 32'h12345678) fail("scratch endianness");
        checks = checks + 1;

        // Striped submit on lanes 0 and 1 -> lane 1 uses entry_pc (10), cursor=1, stride=2
        selected_targets = 5'b00011; free_slot = 2'd2; stripe = 1'b1; do_submit = 1;
        @(posedge clk); #1;
        do_submit = 0;
        if (running !== 5'b00011 || ip_flat[1*8 +: 8] !== 8'd10 ||
            cursor_flat[1*5 +: 5] !== 5'd1 || stride_flat[1*3 +: 3] !== 3'd2 ||
            slot_flat[1*2 +: 2] !== 2'd2)
            fail("striped launch");
        checks = checks + 1;

        // CALL/RET on lane 1, and 8-bit truncation on lane acc vs 32-bit scalar
        id = 3'd1; ir = {`APEX_OP_BR, `APEX_BR_CALL, 8'd40}; dec_jump = 1; issue = 1;
        @(posedge clk); #1;
        dec_jump = 0;
        if (!linked[1] || ip_flat[1*8 +: 8] !== 8'd40) fail("CALL jump");
        ir = {`APEX_OP_SYS, `APEX_SYS_RET};
        @(posedge clk); #1;
        if (linked[1] || ip_flat[1*8 +: 8] !== 8'd11) fail("RET link");

        // Lane acc truncation
        ir = `APEX_INST_HALT + 16'd1; // NOP
        dec_write_acc = 1; dec_value = 32'hDEAD_BEEF;
        @(posedge clk); #1;
        dec_write_acc = 0; issue = 0;
        if (acc_flat[1*32 +: 32] !== 32'h0000_00EF) fail("lane 8-bit acc mask");
        checks = checks + 1;

        // WAVE SYNC barrier + together clear; got writeback
        id = 3'd0; ir = `APEX_INST_WAVE_SYNC; issue = 1;
        @(posedge clk); #1;
        issue = 0;
        if (!barrier[0]) fail("barrier set");
        together = 5'b00001; got = 5'b00010; received_flat[1*8 +: 8] = 8'hA5;
        @(posedge clk); #1;
        together = 0; got = 0;
        if (barrier[0] || acc_flat[1*32 +: 32] !== 32'h0000_00A5) fail("together/got");
        checks = checks + 1;

        // Abort clears running
        do_abort = 1;
        @(posedge clk); #1;
        do_abort = 0;
        if (running !== 5'd0) fail("abort running clear");
        checks = checks + 1;

        $display("PASS: tb_apex_shared_regs (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
