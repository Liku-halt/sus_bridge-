`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"

module tb_apex_host_bus;
    reg clk, reset, request, consume;
    reg [7:0] tag;
    reg [3:0] dst;
    reg [1:0] sid;
    reg hit_submit, hit_cfg_write, hit_cfg_read, hit_pins_ext_write, hit_pins_ext_read;
    reg hit_state_read, hit_slot_space, hit_slot_read, hit_slot_release;
    reg hit_snapshot, hit_irq_cfg, hit_evt_clr, hit_abort, hit_scratch_read, hit_scratch_write;
    reg err_frame, err_range, err_cmd, booted;
    reg [`APEX_CTX_COUNT-1:0] running, timed, wave_error;
    reg [2:0] credits;
    reg [`APEX_SLOT_BITS-1:0] free_slot;
    reg [`APEX_SLOT_COUNT-1:0] used;
    reg duplicate_tag, submit_conflict, irq_pin_conflict, slot_tag_match, slot_finished_job;
    reg [7:0] slot_status, slot_out_size, slot_detail;
    reg [`APEX_CTX_COUNT-1:0] slot_finished_vec, slot_failed_vec;
    reg [`APEX_SLOT_BITS_WIDE-1:0] slot_packet;
    reg [95:0] ctx_cfg_sel;
    reg [4:0] ctx_cs_pin_sel, ctx_trigger_pin_sel, ctx_cursor_sel;
    reg [7:0] ctx_ip_sel;
    reg [`APEX_SLOT_BITS-1:0] ctx_slot_sel;
    reg [31:0] ctx_acc_sel, scratch_sel;
    reg [`APEX_CTX_COUNT*8-1:0] ip_flat;
    reg [`APEX_EVENT_COUNT-1:0] events, irq_mask;
    reg [4:0] irq_pin, monitor_pin_report, monitor_src;

    wire reply_valid;
    wire [`APEX_SPI_BODY_BITS-1:0] reply;
    wire do_submit, do_cfg_write, do_pins_ext_write, do_slot_release;
    wire do_irq_cfg, do_evt_clr, do_abort, do_scratch_write;

    apex_host_bus dut (
        .clk(clk), .reset(reset), .request(request), .consume(consume),
        .tag(tag), .dst(dst), .sid(sid),
        .hit_submit(hit_submit), .hit_cfg_write(hit_cfg_write), .hit_cfg_read(hit_cfg_read),
        .hit_pins_ext_write(hit_pins_ext_write), .hit_pins_ext_read(hit_pins_ext_read),
        .hit_state_read(hit_state_read), .hit_slot_space(hit_slot_space),
        .hit_slot_read(hit_slot_read), .hit_slot_release(hit_slot_release),
        .hit_snapshot(hit_snapshot), .hit_irq_cfg(hit_irq_cfg), .hit_evt_clr(hit_evt_clr),
        .hit_abort(hit_abort), .hit_scratch_read(hit_scratch_read),
        .hit_scratch_write(hit_scratch_write),
        .err_frame(err_frame), .err_range(err_range), .err_cmd(err_cmd),
        .booted(booted), .running(running), .timed(timed), .wave_error(wave_error),
        .credits(credits), .free_slot(free_slot), .used(used),
        .duplicate_tag(duplicate_tag), .submit_conflict(submit_conflict),
        .irq_pin_conflict(irq_pin_conflict), .slot_tag_match(slot_tag_match),
        .slot_finished_job(slot_finished_job), .slot_status(slot_status),
        .slot_out_size(slot_out_size), .slot_finished_vec(slot_finished_vec),
        .slot_failed_vec(slot_failed_vec), .slot_detail(slot_detail),
        .slot_packet(slot_packet), .ctx_cfg_sel(ctx_cfg_sel),
        .ctx_cs_pin_sel(ctx_cs_pin_sel), .ctx_trigger_pin_sel(ctx_trigger_pin_sel),
        .ctx_ip_sel(ctx_ip_sel), .ctx_cursor_sel(ctx_cursor_sel),
        .ctx_slot_sel(ctx_slot_sel), .ctx_acc_sel(ctx_acc_sel),
        .scratch_sel(scratch_sel), .ip_flat(ip_flat), .events(events),
        .irq_mask(irq_mask), .irq_pin(irq_pin),
        .monitor_pin_report(monitor_pin_report), .monitor_src(monitor_src),
        .reply_valid(reply_valid), .reply(reply),
        .do_submit(do_submit), .do_cfg_write(do_cfg_write),
        .do_pins_ext_write(do_pins_ext_write), .do_slot_release(do_slot_release),
        .do_irq_cfg(do_irq_cfg), .do_evt_clr(do_evt_clr),
        .do_abort(do_abort), .do_scratch_write(do_scratch_write)
    );

    always #5 clk = ~clk;
    integer checks;

    task clear_hits;
        begin
            request = 0; consume = 0;
            hit_submit = 0; hit_cfg_write = 0; hit_cfg_read = 0;
            hit_pins_ext_write = 0; hit_pins_ext_read = 0; hit_state_read = 0;
            hit_slot_space = 0; hit_slot_read = 0; hit_slot_release = 0;
            hit_snapshot = 0; hit_irq_cfg = 0; hit_evt_clr = 0;
            hit_abort = 0; hit_scratch_read = 0; hit_scratch_write = 0;
            err_frame = 0; err_range = 0; err_cmd = 0;
        end
    endtask

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_host_bus: %0s (reply=%h)", msg, reply);
            $finish;
        end
    endtask

    initial begin
        checks = 0; clk = 0; reset = 1;
        clear_hits;
        tag = 8'h42; dst = 4'd0; sid = 2'd1;
        booted = 1'b1; running = 5'b00000; timed = 5'b00000; wave_error = 5'b00000;
        credits = 3'd3; free_slot = 2'd2; used = 4'b0010;
        duplicate_tag = 0; submit_conflict = 0; irq_pin_conflict = 0;
        slot_tag_match = 1; slot_finished_job = 1;
        slot_status = `APEX_STS_OK; slot_out_size = 8'd4;
        slot_finished_vec = 5'b00001; slot_failed_vec = 5'b00000; slot_detail = 8'd0;
        slot_packet = {32'hDEAD_BEEF, 96'd0};
        ctx_cfg_sel = 96'h1122_3344_5566_7788_99AA_BBCC;
        ctx_cs_pin_sel = 5'd2; ctx_trigger_pin_sel = 5'd16;
        ctx_ip_sel = 8'h07; ctx_cursor_sel = 5'd3; ctx_slot_sel = 2'd1;
        ctx_acc_sel = 32'h1234_5678; scratch_sel = 32'hAABB_CCDD;
        ip_flat = {8'h05, 8'h04, 8'h03, 8'h02, 8'h01};
        events = 16'h0005; irq_mask = 16'h00FF; irq_pin = 5'd14;
        monitor_pin_report = 5'd31; monitor_src = 5'd0;

        @(negedge clk);
        if (reply_valid) fail("reset reply_valid");
        reset = 0;

        // Admitted submit
        hit_submit = 1; request = 1;
        #1;
        if (!do_submit || do_abort) fail("do_submit pulse");
        @(posedge clk); #1;
        clear_hits;
        if (!reply_valid || reply[191:184] !== `APEX_STS_OK ||
            reply[175:168] !== 8'd2 || reply[167:160] !== 8'd2)
            fail("submit reply");
        checks = checks + 1;

        // Consume clears reply_valid
        consume = 1;
        @(posedge clk); #1;
        consume = 0;
        if (reply_valid) fail("consume did not clear reply_valid");
        checks = checks + 1;

        // Config write BUSY has priority over err_range
        running = 5'b00001; hit_cfg_write = 1; err_range = 1; request = 1;
        #1;
        if (do_cfg_write) fail("cfg_write must be blocked when running");
        @(posedge clk); #1;
        clear_hits;
        if (!reply_valid || reply[191:184] !== `APEX_STS_BUSY) fail("BUSY priority over RANGE");
        running = 5'b00000;
        checks = checks + 1;

        // Slot space priority: !used -> INCOMPLETE
        sid = 2'd3; hit_slot_space = 1; err_cmd = 1; request = 1;
        @(posedge clk); #1;
        clear_hits;
        if (reply[191:184] !== `APEX_STS_INCOMPLETE) fail("unused slot INCOMPLETE");
        checks = checks + 1;

        // Scratch read reverses bytes
        hit_scratch_read = 1; request = 1;
        @(posedge clk); #1;
        clear_hits;
        if (reply[191:184] !== `APEX_STS_OK || reply[127:96] !== 32'hDDCC_BBAA)
            fail("scratch read byte swap");
        checks = checks + 1;

        // Snapshot reply
        hit_snapshot = 1; request = 1;
        @(posedge clk); #1;
        clear_hits;
        if (reply[191:184] !== `APEX_STS_OK || reply[159:152] !== 8'd16)
            fail("snapshot reply");
        checks = checks + 1;

        $display("PASS: tb_apex_host_bus (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
