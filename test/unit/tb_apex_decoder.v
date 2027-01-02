`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"
`include "apex_registers.vh"

module tb_apex_decoder;
    reg  [`APEX_INST_BITS-1:0]   ir;
    reg                          instruction_valid;
    reg  [`APEX_CTX_BITS-1:0]    id;
    reg                          ip_msb;
    reg  [31:0]                  a, alu_result, scratch_val;
    reg                          alu_bad, more, read_only;
    reg  [4:0]                   next_pos, job_size, cursor;
    reg  [7:0]                   current_byte, owner_tag;
    reg  [`APEX_CTX_COUNT-1:0]   running, wave_error;
    reg  [`APEX_EVENT_COUNT-1:0] events;
    reg                          linked, ip_at_max;
    reg  [4:0]                   tx_pin, side_pin, sense_pin, cs_pin, trigger_pin;
    reg  [3:0]                   samples;
    reg  [15:0]                  period, high0, high1;
    reg                          monitor_active, mon_conflict, fwd_conflict, issue;
    wire [31:0]                  value;
    wire                         write_acc, jump, bad, trap, wave_issue;

    apex_decoder dut (
        .ir(ir), .instruction_valid(instruction_valid), .id(id), .ip_msb(ip_msb),
        .a(a), .alu_result(alu_result), .alu_bad(alu_bad),
        .more(more), .next_pos(next_pos), .job_size(job_size),
        .read_only(read_only), .current_byte(current_byte),
        .scratch_val(scratch_val), .running(running), .events(events),
        .wave_error(wave_error), .cursor(cursor), .owner_tag(owner_tag),
        .linked(linked), .ip_at_max(ip_at_max),
        .tx_pin(tx_pin), .side_pin(side_pin), .sense_pin(sense_pin),
        .cs_pin(cs_pin), .trigger_pin(trigger_pin),
        .samples(samples), .period(period), .high0(high0), .high1(high1),
        .monitor_active(monitor_active), .mon_conflict(mon_conflict),
        .fwd_conflict(fwd_conflict), .issue(issue),
        .value(value), .write_acc(write_acc), .jump(jump),
        .bad(bad), .trap(trap), .wave_issue(wave_issue)
    );

    integer checks;
    task reset_inputs;
        begin
            ir = `APEX_INST_HALT;
            instruction_valid = 1'b1;
            id = 3'd0;
            ip_msb = 1'b0;
            a = 32'd10;
            alu_result = 32'd42;
            alu_bad = 1'b0;
            more = 1'b1;
            next_pos = 5'd1;
            job_size = 5'd4;
            read_only = 1'b0;
            current_byte = 8'h5A;
            scratch_val = 32'hCAFE_BABE;
            running = 5'b00001;
            events = 16'h00F0;
            wave_error = 5'b00000;
            cursor = 5'd2;
            owner_tag = 8'h33;
            linked = 1'b0;
            ip_at_max = 1'b0;
            tx_pin = 5'd0;
            side_pin = 5'd1;
            sense_pin = 5'd15;
            cs_pin = 5'd2;
            trigger_pin = 5'd16;
            samples = 4'b1101;
            period = 16'd20;
            high0 = 16'd5;
            high1 = 16'd10;
            monitor_active = 1'b0;
            mon_conflict = 1'b0;
            fwd_conflict = 1'b0;
            issue = 1'b1;
        end
    endtask

    task expect_state;
        input        e_bad, e_trap, e_wacc, e_jump, e_wave;
        input [31:0] e_val;
        input [8*48-1:0] label;
        begin
            #1;
            if (bad !== e_bad || trap !== e_trap || write_acc !== e_wacc ||
                jump !== e_jump || wave_issue !== e_wave || (!e_trap && e_wacc && value !== e_val)) begin
                $display("FAIL %0s: bad=%b(%b) trap=%b(%b) wacc=%b(%b) jump=%b(%b) wave=%b(%b) val=%h(%h)",
                         label, bad, e_bad, trap, e_trap, write_acc, e_wacc,
                         jump, e_jump, wave_issue, e_wave, value, e_val);
                $finish;
            end
            checks = checks + 1;
        end
    endtask

    initial begin
        checks = 0;
        reset_inputs;

        // SYS checks
        ir = `APEX_INST_HALT;
        expect_state(0, 0, 0, 0, 0, 0, "HALT");

        ir = {`APEX_OP_SYS, `APEX_SYS_GET};
        expect_state(0, 0, 1, 0, 0, 32'h5A, "GET");

        more = 0;
        expect_state(1, 1, 1, 0, 0, 32'h5A, "GET empty");
        more = 1;

        ir = {`APEX_OP_SYS, `APEX_SYS_PACK};
        expect_state(1, 1, 1, 0, 0, 0, "PACK lane trap");
        id = `APEX_SCALAR_ID;
        expect_state(0, 0, 1, 0, 0, {a[23:0], 8'h5A}, "PACK scalar");
        id = 0;

        ir = {`APEX_OP_SYS, `APEX_SYS_CSLOW};
        expect_state(0, 0, 0, 0, 0, 0, "CSLOW bidir");
        cs_pin = 5'd8;
        expect_state(1, 1, 0, 0, 0, 0, "CSLOW G8 trap");
        cs_pin = 5'd2;

        ir = `APEX_INST_ODBIT;
        expect_state(0, 0, 1, 0, 1, {a[30:0], 1'b0}, "ODBIT bidir");
        tx_pin = 5'd8;
        expect_state(1, 1, 1, 0, 0, 0, "ODBIT G8 trap");
        tx_pin = 5'd0;

        ir = {`APEX_OP_SYS, `APEX_SYS_INBIT};
        expect_state(0, 0, 1, 0, 0, {a[30:0], samples[0]}, "INBIT bidir");

        // PIN direction legality checks
        ir = {`APEX_OP_PIN, `APEX_PIN_LOW, 2'd0, `APEX_ROLE_DATA, 4'd0};
        tx_pin = 5'd8; // G8 output-only allowed for LOW
        expect_state(0, 0, 0, 0, 1, 0, "PIN LOW G8");
        tx_pin = 5'd15; // G15 input-only rejected for LOW
        expect_state(1, 1, 0, 0, 0, 0, "PIN LOW G15 trap");

        ir = {`APEX_OP_PIN, `APEX_PIN_FLOAT, 2'd0, `APEX_ROLE_DATA, 4'd0};
        tx_pin = 5'd8; // G8 output-only rejected for FLOAT
        expect_state(1, 1, 0, 0, 0, 0, "PIN FLOAT G8 trap");
        tx_pin = 5'd0;
        expect_state(0, 0, 0, 0, 1, 0, "PIN FLOAT G0");

        ir = {`APEX_OP_PIN, `APEX_PIN_SAMPLE, 2'd0, `APEX_ROLE_SENSE, 4'd0};
        sense_pin = 5'd8; // G8 rejected for SAMPLE
        expect_state(1, 1, 1, 0, 0, 0, "PIN SAMPLE G8 trap");
        sense_pin = 5'd15; // G15 allowed for SAMPLE
        expect_state(0, 0, 1, 0, 1, 32'd1, "PIN SAMPLE G15");

        // WAVE checks
        ir = {`APEX_OP_WAVE, `APEX_WAVE_UART, 8'd0};
        tx_pin = 5'd8;
        expect_state(0, 0, 0, 0, 1, 0, "WAVE UART G8");
        tx_pin = 5'd15;
        expect_state(1, 1, 0, 0, 0, 0, "WAVE UART G15 trap");
        tx_pin = 5'd0;

        ir = {`APEX_OP_WAVE, `APEX_WAVE_SYNC, 8'd0};
        expect_state(0, 0, 0, 0, 0, 0, "WAVE SYNC not wave_issue");

        ir = {`APEX_OP_WAVE, `APEX_WAVE_RX, 8'd0};
        sense_pin = 5'd9;
        expect_state(1, 1, 0, 0, 0, 0, "WAVE RX G9 trap");
        sense_pin = 5'd15;
        expect_state(0, 0, 0, 0, 1, 0, "WAVE RX G15");

        // CALL checks
        ir = {`APEX_OP_BR, `APEX_BR_CALL, 8'd5};
        expect_state(0, 0, 0, 1, 0, 0, "CALL ok");
        linked = 1'b1;
        expect_state(1, 1, 0, 1, 0, 0, "CALL nested trap");
        linked = 1'b0;
        ip_at_max = 1'b1;
        expect_state(1, 1, 0, 1, 0, 0, "CALL at 127 trap");
        ip_at_max = 1'b0;

        // MONITOR & FORWARD
        ir = {`APEX_OP_MONITOR, 4'd5, 8'd10};
        expect_state(0, 0, 0, 0, 0, 0, "MONITOR ok");
        ir = {`APEX_OP_MONITOR, 4'd15, 8'd10};
        expect_state(1, 1, 0, 0, 0, 0, "MONITOR pin 15 trap");
        ir = {`APEX_OP_MONITOR, 4'd5, 8'd10};
        mon_conflict = 1'b1;
        expect_state(1, 1, 0, 0, 0, 0, "MONITOR conflict trap");
        mon_conflict = 1'b0;

        ir = {`APEX_OP_FORWARD, 8'd0, 4'b0011};
        expect_state(1, 1, 0, 0, 0, 0, "FORWARD from lane trap");
        id = `APEX_SCALAR_ID;
        expect_state(0, 0, 0, 0, 0, 0, "FORWARD scalar ok");

        // FAIL and OOB
        ir = {`APEX_OP_FAIL, 4'd0, 8'h42};
        expect_state(0, 1, 0, 0, 0, 0, "FAIL trap");
        ir = {`APEX_OP_FAIL, 4'd0, 8'h00};
        expect_state(1, 1, 0, 0, 0, 0, "FAIL 0 bad");
        ir = `APEX_INST_HALT;
        instruction_valid = 1'b0;
        expect_state(0, 1, 0, 0, 0, 0, "invalid inst trap");
        instruction_valid = 1'b1;
        ip_msb = 1'b1;
        expect_state(0, 1, 0, 0, 0, 0, "ip_msb trap");

        $display("PASS: tb_apex_decoder (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
