`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"
`include "apex_host_commands.vh"

module tb_apex_packet_store;
    reg clk, reset;
    reg do_submit, do_slot_release, do_abort;
    reg [7:0] tag, len, acc_low;
    reg [127:0] payload;
    reg [4:0] selected_targets;
    reg stripe;
    reg [1:0] sid, job_slot;
    reg issue, trap, instruction_valid, ip_msb, bad;
    reg [`APEX_INST_BITS-1:0] ir;
    reg [`APEX_CTX_BITS-1:0] id;
    reg [4:0] byte_pos, next_pos;

    wire [`APEX_SLOT_COUNT-1:0] used;
    wire [2:0] credits;
    wire [`APEX_SLOT_BITS-1:0] free_slot;
    wire duplicate_tag, slot_tag_match, slot_finished_job, more, job_read_only;
    wire [7:0] slot_status, slot_out_size, slot_detail, current_byte, job_owner_tag;
    wire [`APEX_CTX_COUNT-1:0] slot_finished_vec, slot_failed_vec;
    wire [`APEX_SLOT_BITS_WIDE-1:0] slot_packet;
    wire [4:0] job_size;
    wire [15:0] pair_data;
    wire [`APEX_SLOT_COUNT*5-1:0] participants_flat, finished_flat, failed_flat;

    apex_packet_store dut (
        .clk(clk), .reset(reset),
        .do_submit(do_submit), .do_slot_release(do_slot_release), .do_abort(do_abort),
        .tag(tag), .len(len), .payload(payload),
        .selected_targets(selected_targets), .stripe(stripe), .sid(sid),
        .issue(issue), .trap(trap), .ir(ir), .id(id), .job_slot(job_slot),
        .byte_pos(byte_pos), .next_pos(next_pos), .acc_low(acc_low),
        .instruction_valid(instruction_valid), .ip_msb(ip_msb), .bad(bad),
        .used(used), .credits(credits), .free_slot(free_slot),
        .duplicate_tag(duplicate_tag), .slot_tag_match(slot_tag_match),
        .slot_finished_job(slot_finished_job), .slot_status(slot_status),
        .slot_out_size(slot_out_size), .slot_finished_vec(slot_finished_vec),
        .slot_failed_vec(slot_failed_vec), .slot_detail(slot_detail),
        .slot_packet(slot_packet), .more(more), .job_size(job_size),
        .job_read_only(job_read_only), .current_byte(current_byte),
        .pair_data(pair_data), .job_owner_tag(job_owner_tag),
        .participants_flat(participants_flat),
        .finished_flat(finished_flat), .failed_flat(failed_flat)
    );

    always #5 clk = ~clk;
    integer checks;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_packet_store: %0s", msg);
            $finish;
        end
    endtask

    initial begin
        checks = 0; clk = 0; reset = 1;
        do_submit = 0; do_slot_release = 0; do_abort = 0;
        tag = 0; len = 0; payload = 0; selected_targets = 0; stripe = 0;
        sid = 0; job_slot = 0; issue = 0; trap = 0; ir = 0; id = 0;
        byte_pos = 0; next_pos = 1; acc_low = 0;
        instruction_valid = 1; ip_msb = 0; bad = 0;

        @(negedge clk);
        if (used !== 4'd0 || credits !== 3'd4 || free_slot !== 2'd0) fail("reset state");
        reset = 0;

        // Submit 2-byte scalar job
        tag = 8'h11; len = 8'd2; payload = {16'hABCD, {112{1'b1}}};
        selected_targets = 5'b10000; stripe = 0; do_submit = 1;
        @(posedge clk); #1;
        do_submit = 0;
        if (used !== 4'b0001 || credits !== 3'd3 || free_slot !== 2'd1 ||
            !duplicate_tag || slot_packet !== {16'hABCD, 112'd0} || job_read_only)
            fail("submit trim & duplicate");
        checks = checks + 1;

        // Read pair_data & PUT byte 1
        job_slot = 2'd0; byte_pos = 5'd0; next_pos = 5'd1;
        #1;
        if (!more || job_size !== 5'd2 || current_byte !== 8'hAB || pair_data !== 16'hABCD)
            fail("pair_data / current_byte");
        byte_pos = 5'd1; acc_low = 8'hEF;
        ir = {`APEX_OP_SYS, `APEX_SYS_PUT}; id = 3'd4; issue = 1;
        @(posedge clk); #1;
        issue = 0;
        if (slot_packet !== {16'hABEF, 112'd0}) fail("PUT byte 1");
        checks = checks + 1;

        // FORWARD from scalar to lanes 0 and 1 (broadcast -> read_only)
        ir = {`APEX_OP_FORWARD, 8'd0, 4'b0011}; id = 3'd4; issue = 1;
        @(posedge clk); #1;
        issue = 0;
        if (!job_read_only || participants_flat[0*5 +: 5] !== 5'b00011 || slot_finished_job)
            fail("FORWARD rebind");
        checks = checks + 1;

        // Lane 0 HALTs, lane 1 hits 0xFD trap
        ir = `APEX_INST_HALT; id = 3'd0; issue = 1;
        @(posedge clk); #1;
        ir = 16'hFFFF; id = 3'd1; trap = 1; bad = 1;
        @(posedge clk); #1;
        issue = 0; trap = 0; bad = 0;
        if (!slot_finished_job || slot_status !== `APEX_STS_JOB_FAULT ||
            slot_finished_vec !== 5'b00001 || slot_failed_vec !== 5'b00010 ||
            slot_detail !== `APEX_FAULT_ILLEGAL)
            fail("completion + trap status");
        checks = checks + 1;

        // Release slot 0
        sid = 2'd0; tag = 8'h11; do_slot_release = 1;
        @(posedge clk); #1;
        do_slot_release = 0;
        if (used !== 4'd0 || credits !== 3'd4) fail("release slot 0");
        checks = checks + 1;

        // Submit striped group & ABORT -> 0xFE fault
        tag = 8'h22; len = 8'd4; payload = {32'h11223344, 96'd0};
        selected_targets = 5'b00011; stripe = 1'b1; do_submit = 1;
        @(posedge clk); #1;
        do_submit = 0;
        if (job_read_only) fail("striped job must be writable");
        do_abort = 1;
        @(posedge clk); #1;
        do_abort = 0;
        if (!slot_finished_job || slot_status !== `APEX_STS_JOB_FAULT ||
            slot_detail !== `APEX_FAULT_ABORT || slot_failed_vec !== 5'b00011)
            fail("abort detail");
        checks = checks + 1;

        $display("PASS: tb_apex_packet_store (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
