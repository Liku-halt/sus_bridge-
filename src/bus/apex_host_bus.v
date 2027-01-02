`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"

// Host SPI reply latch, response multiplexer, and admitted write-pulse generator.
module apex_host_bus (
    input  wire                            clk,
    input  wire                            reset,
    input  wire                            request,
    input  wire                            consume,
    input  wire [7:0]                      tag,
    input  wire [3:0]                      dst,
    input  wire [1:0]                      sid,
    input  wire                            hit_submit,
    input  wire                            hit_cfg_write,
    input  wire                            hit_cfg_read,
    input  wire                            hit_pins_ext_write,
    input  wire                            hit_pins_ext_read,
    input  wire                            hit_state_read,
    input  wire                            hit_slot_space,
    input  wire                            hit_slot_read,
    input  wire                            hit_slot_release,
    input  wire                            hit_snapshot,
    input  wire                            hit_irq_cfg,
    input  wire                            hit_evt_clr,
    input  wire                            hit_abort,
    input  wire                            hit_scratch_read,
    input  wire                            hit_scratch_write,
    input  wire                            err_frame,
    input  wire                            err_range,
    input  wire                            err_cmd,
    input  wire                            booted,
    input  wire [`APEX_CTX_COUNT-1:0]      running,
    input  wire [`APEX_CTX_COUNT-1:0]      timed,
    input  wire [`APEX_CTX_COUNT-1:0]      wave_error,
    input  wire [2:0]                      credits,
    input  wire [`APEX_SLOT_BITS-1:0]      free_slot,
    input  wire [`APEX_SLOT_COUNT-1:0]     used,
    input  wire                            duplicate_tag,
    input  wire                            submit_conflict,
    input  wire                            irq_pin_conflict,
    input  wire                            slot_tag_match,
    input  wire                            slot_finished_job,
    input  wire [7:0]                      slot_status,
    input  wire [7:0]                      slot_out_size,
    input  wire [`APEX_CTX_COUNT-1:0]      slot_finished_vec,
    input  wire [`APEX_CTX_COUNT-1:0]      slot_failed_vec,
    input  wire [7:0]                      slot_detail,
    input  wire [`APEX_SLOT_BITS_WIDE-1:0] slot_packet,
    input  wire [95:0]                     ctx_cfg_sel,
    input  wire [4:0]                      ctx_cs_pin_sel,
    input  wire [4:0]                      ctx_trigger_pin_sel,
    input  wire [7:0]                      ctx_ip_sel,
    input  wire [4:0]                      ctx_cursor_sel,
    input  wire [`APEX_SLOT_BITS-1:0]      ctx_slot_sel,
    input  wire [31:0]                     ctx_acc_sel,
    input  wire [31:0]                     scratch_sel,
    input  wire [`APEX_CTX_COUNT*8-1:0]    ip_flat,
    input  wire [`APEX_EVENT_COUNT-1:0]    events,
    input  wire [`APEX_EVENT_COUNT-1:0]    irq_mask,
    input  wire [4:0]                      irq_pin,
    input  wire [4:0]                      monitor_pin_report,
    input  wire [4:0]                      monitor_src,
    output reg                             reply_valid,
    output reg  [`APEX_SPI_BODY_BITS-1:0]  reply,
    output wire                            do_submit,
    output wire                            do_cfg_write,
    output wire                            do_pins_ext_write,
    output wire                            do_slot_release,
    output wire                            do_irq_cfg,
    output wire                            do_evt_clr,
    output wire                            do_abort,
    output wire                            do_scratch_write
);
    function [31:0] reverse_bytes;
        input [31:0] x;
        begin
            reverse_bytes = {x[7:0], x[15:8], x[23:16], x[31:24]};
        end
    endfunction

    wire [2:0] dst_ctx = (dst <= 4'd4) ? dst[2:0] : 3'd0;
    wire dst_running   = running[dst_ctx];
    wire dst_timed     = timed[dst_ctx];
    wire dst_werr      = wave_error[dst_ctx];

    assign do_submit         = request && hit_submit && !err_frame && !err_range &&
                               booted && !duplicate_tag && (credits != 3'd0) && !submit_conflict;
    assign do_cfg_write      = request && hit_cfg_write && !dst_running && !err_range;
    assign do_pins_ext_write = request && hit_pins_ext_write && !dst_running && !err_range;
    assign do_slot_release   = request && hit_slot_release && used[sid] &&
                               slot_tag_match && slot_finished_job;
    assign do_irq_cfg        = request && hit_irq_cfg && !err_range && !irq_pin_conflict;
    assign do_evt_clr        = request && hit_evt_clr;
    assign do_abort          = request && hit_abort;
    assign do_scratch_write  = request && hit_scratch_write;

    task respond;
        input [7:0]   status;
        input [7:0]   which;
        input [7:0]   n;
        input [127:0] bytes;
        begin
            reply <= {status, tag, which, 5'd0, credits, n, 24'd0, bytes};
            reply_valid <= 1'b1;
        end
    endtask

    wire [7:0] ip0 = ip_flat[0*8 +: 8];
    wire [7:0] ip1 = ip_flat[1*8 +: 8];
    wire [7:0] ip2 = ip_flat[2*8 +: 8];
    wire [7:0] ip3 = ip_flat[3*8 +: 8];
    wire [7:0] ip4 = ip_flat[4*8 +: 8];

    always @(posedge clk) begin
        if (reset) begin
            reply_valid <= 1'b0;
            reply       <= {`APEX_SPI_BODY_BITS{1'b0}};
        end else begin
            if (consume)
                reply_valid <= 1'b0;
            if (request) begin
                if (err_frame) begin
                    respond(`APEX_STS_BAD_FRAME, 8'd255, 8'd0, 128'd0);
                end else if (hit_submit) begin
                    if (err_range)
                        respond(`APEX_STS_BAD_RANGE, 8'd255, 8'd0, 128'd0);
                    else if (!booted)
                        respond(`APEX_STS_INCOMPLETE, 8'd255, 8'd0, 128'd0);
                    else if (duplicate_tag || credits == 3'd0 || submit_conflict)
                        respond(`APEX_STS_BUSY, 8'd255, 8'd0, 128'd0);
                    else begin
                        reply_valid <= 1'b1;
                        reply <= {`APEX_STS_OK, tag, 6'd0, free_slot,
                                  5'd0, (credits - 3'd1), 160'd0};
                    end
                end else if (hit_cfg_read) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd12, {ctx_cfg_sel, 32'd0});
                end else if (hit_cfg_write) begin
                    if (dst_running)
                        respond(`APEX_STS_BUSY, 8'd255, 8'd0, 128'd0);
                    else if (err_range)
                        respond(`APEX_STS_BAD_RANGE, 8'd255, 8'd0, 128'd0);
                    else
                        respond(`APEX_STS_OK, 8'd255, 8'd0, 128'd0);
                end else if (hit_pins_ext_read) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd2,
                            {3'd0, ctx_cs_pin_sel, 3'd0, ctx_trigger_pin_sel, 112'd0});
                end else if (hit_pins_ext_write) begin
                    if (dst_running)
                        respond(`APEX_STS_BUSY, 8'd255, 8'd0, 128'd0);
                    else if (err_range)
                        respond(`APEX_STS_BAD_RANGE, 8'd255, 8'd0, 128'd0);
                    else
                        respond(`APEX_STS_OK, 8'd255, 8'd0, 128'd0);
                end else if (hit_state_read) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd8,
                            {ctx_ip_sel, 3'd0, ctx_cursor_sel, 6'd0, ctx_slot_sel,
                             5'd0, dst_werr, dst_timed, dst_running,
                             reverse_bytes(ctx_acc_sel), 64'd0});
                end else if (hit_slot_space) begin
                    if (!used[sid])
                        respond(`APEX_STS_INCOMPLETE, 8'd255, 8'd0, 128'd0);
                    else if (!slot_tag_match)
                        respond(`APEX_STS_BAD_RANGE, 8'd255, 8'd0, 128'd0);
                    else if (hit_slot_read) begin
                        reply_valid <= 1'b1;
                        reply <= {slot_status, tag, 6'd0, sid, 5'd0, credits, slot_out_size,
                                  3'd0, slot_finished_vec, 3'd0, slot_failed_vec, slot_detail,
                                  (slot_finished_job ? slot_packet : 128'd0)};
                    end else if (hit_slot_release) begin
                        if (!slot_finished_job)
                            respond(`APEX_STS_BUSY, 8'd255, 8'd0, 128'd0);
                        else begin
                            reply_valid <= 1'b1;
                            reply <= {`APEX_STS_OK, tag, 6'd0, sid,
                                      5'd0, (credits + 3'd1), 160'd0};
                        end
                    end else begin
                        respond(`APEX_STS_BAD_COMMAND, 8'd255, 8'd0, 128'd0);
                    end
                end else if (hit_snapshot) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd16,
                            {3'd0, running, 3'd0, timed, events[7:0], events[15:8],
                             4'd0, used, 3'd0, irq_pin, 3'd0, monitor_pin_report,
                             3'd0, monitor_src, ip0, ip1, ip2, ip3, ip4,
                             7'd0, booted, irq_mask[7:0], irq_mask[15:8]});
                end else if (hit_irq_cfg) begin
                    if (err_range)
                        respond(`APEX_STS_BAD_RANGE, 8'd255, 8'd0, 128'd0);
                    else if (irq_pin_conflict)
                        respond(`APEX_STS_BUSY, 8'd255, 8'd0, 128'd0);
                    else
                        respond(`APEX_STS_OK, 8'd255, 8'd0, 128'd0);
                end else if (hit_evt_clr || hit_abort || hit_scratch_write) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd0, 128'd0);
                end else if (hit_scratch_read) begin
                    respond(`APEX_STS_OK, 8'd255, 8'd4, {reverse_bytes(scratch_sel), 96'd0});
                end else if (err_cmd) begin
                    respond(`APEX_STS_BAD_COMMAND, 8'd255, 8'd0, 128'd0);
                end else begin
                    respond(`APEX_STS_BAD_COMMAND, 8'd255, 8'd0, 128'd0);
                end
            end
        end
    end
endmodule
`default_nettype wire
