`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"
`include "apex_host_commands.vh"

// Atomic 4x128-bit packet slot store, ownership tags, and per-slot job status.
module apex_packet_store (
    input  wire                            clk,
    input  wire                            reset,
    // Host actions
    input  wire                            do_submit,
    input  wire                            do_slot_release,
    input  wire                            do_abort,
    input  wire [7:0]                      tag,
    input  wire [7:0]                      len,
    input  wire [127:0]                    payload,
    input  wire [4:0]                      selected_targets,
    input  wire                            stripe,
    input  wire [1:0]                      sid,
    // Execution actions
    input  wire                            issue,
    input  wire                            trap,
    input  wire [`APEX_INST_BITS-1:0]      ir,
    input  wire [`APEX_CTX_BITS-1:0]       id,
    input  wire [`APEX_SLOT_BITS-1:0]      job_slot,
    input  wire [4:0]                      byte_pos,
    input  wire [4:0]                      next_pos,
    input  wire [7:0]                      acc_low,
    input  wire                            instruction_valid,
    input  wire                            ip_msb,
    input  wire                            bad,
    // Status & read views
    output reg  [`APEX_SLOT_COUNT-1:0]     used,
    output wire [2:0]                      credits,
    output wire [`APEX_SLOT_BITS-1:0]      free_slot,
    output wire                            duplicate_tag,
    output wire                            slot_tag_match,
    output wire                            slot_finished_job,
    output wire [7:0]                      slot_status,
    output wire [7:0]                      slot_out_size,
    output wire [`APEX_CTX_COUNT-1:0]      slot_finished_vec,
    output wire [`APEX_CTX_COUNT-1:0]      slot_failed_vec,
    output wire [7:0]                      slot_detail,
    output wire [`APEX_SLOT_BITS_WIDE-1:0] slot_packet,
    // Current executing context packet view
    output wire                            more,
    output wire [4:0]                      job_size,
    output wire                            job_read_only,
    output wire [7:0]                      current_byte,
    output wire [15:0]                     pair_data,
    output wire [7:0]                      job_owner_tag,
    // Flattened per-slot metadata for WAVE SYNC barrier checks
    output wire [`APEX_SLOT_COUNT*5-1:0]   participants_flat,
    output wire [`APEX_SLOT_COUNT*5-1:0]   finished_flat,
    output wire [`APEX_SLOT_COUNT*5-1:0]   failed_flat
);
    reg [`APEX_SLOT_BITS_WIDE-1:0] packet       [0:`APEX_SLOT_COUNT-1];
    reg [7:0]                      owner_tag    [0:`APEX_SLOT_COUNT-1];
    reg [7:0]                      detail       [0:`APEX_SLOT_COUNT-1];
    reg [`APEX_CTX_COUNT-1:0]      participants [0:`APEX_SLOT_COUNT-1];
    reg [`APEX_CTX_COUNT-1:0]      finished     [0:`APEX_SLOT_COUNT-1];
    reg [`APEX_CTX_COUNT-1:0]      failed       [0:`APEX_SLOT_COUNT-1];
    reg [4:0]                      size         [0:`APEX_SLOT_COUNT-1];
    reg [`APEX_SLOT_COUNT-1:0]     read_only;

    function [2:0] pop4;
        input [3:0] x;
        begin
            pop4 = {2'd0, x[0]} + {2'd0, x[1]} + {2'd0, x[2]} + {2'd0, x[3]};
        end
    endfunction

    function [`APEX_SLOT_BITS_WIDE-1:0] trim;
        input [`APEX_SLOT_BITS_WIDE-1:0] x;
        input [4:0] n;
        integer b;
        begin
            trim = {`APEX_SLOT_BITS_WIDE{1'b0}};
            for (b = 0; b < `APEX_SLOT_BYTES; b = b + 1)
                if (b < n)
                    trim[127 - 8*b -: 8] = x[127 - 8*b -: 8];
        end
    endfunction

    assign credits   = pop4(~used);
    assign free_slot = !used[0] ? 2'd0 : !used[1] ? 2'd1 : !used[2] ? 2'd2 : 2'd3;

    assign duplicate_tag = (used[0] && owner_tag[0] == tag) ||
                           (used[1] && owner_tag[1] == tag) ||
                           (used[2] && owner_tag[2] == tag) ||
                           (used[3] && owner_tag[3] == tag);

    assign slot_tag_match    = (tag == owner_tag[sid]);
    assign slot_finished_vec = finished[sid];
    assign slot_failed_vec   = failed[sid];
    assign slot_finished_job = (finished[sid] | failed[sid]) == participants[sid];
    assign slot_status       = !slot_finished_job ? `APEX_STS_BUSY :
                               (|failed[sid] ? `APEX_STS_JOB_FAULT : `APEX_STS_OK);
    assign slot_out_size     = slot_finished_job ? {3'd0, size[sid]} : 8'd0;
    assign slot_detail       = detail[sid];
    assign slot_packet       = packet[sid];

    wire [`APEX_SLOT_BITS_WIDE-1:0] current_packet = packet[job_slot];
    wire [6:0] lsb      = {~byte_pos[3:0], 3'b000};
    wire [6:0] next_lsb = {~next_pos[3:0], 3'b000};
    wire [`APEX_SLOT_BITS_WIDE-1:0] updated_packet =
        (current_packet & ~(128'hFF << lsb)) | ({120'd0, acc_low} << lsb);

    assign more          = (byte_pos < size[job_slot]);
    assign job_size      = size[job_slot];
    assign job_read_only = read_only[job_slot];
    assign current_byte  = current_packet[lsb +: 8];
    assign pair_data     = {current_byte, current_packet[next_lsb +: 8]};
    assign job_owner_tag = owner_tag[job_slot];

    genvar s;
    generate for (s = 0; s < `APEX_SLOT_COUNT; s = s + 1) begin: gen_meta
        assign participants_flat[s*5 +: 5] = participants[s];
        assign finished_flat[s*5 +: 5]     = finished[s];
        assign failed_flat[s*5 +: 5]       = failed[s];
    end endgenerate

    wire [3:0] slot_mask = 4'b0001 << sid;
    integer c;
    always @(posedge clk) begin
        if (reset) begin
            used      <= {`APEX_SLOT_COUNT{1'b0}};
            read_only <= {`APEX_SLOT_COUNT{1'b0}};
            for (c = 0; c < `APEX_SLOT_COUNT; c = c + 1) begin
                packet[c]       <= {`APEX_SLOT_BITS_WIDE{1'b0}};
                owner_tag[c]    <= 8'd0;
                detail[c]       <= 8'd0;
                participants[c] <= {`APEX_CTX_COUNT{1'b0}};
                finished[c]     <= {`APEX_CTX_COUNT{1'b0}};
                failed[c]       <= {`APEX_CTX_COUNT{1'b0}};
                size[c]         <= 5'd0;
            end
        end else begin
            if (do_submit) begin
                used[free_slot]         <= 1'b1;
                owner_tag[free_slot]    <= tag;
                packet[free_slot]       <= trim(payload, len[4:0]);
                size[free_slot]         <= len[4:0];
                participants[free_slot] <= selected_targets;
                finished[free_slot]     <= {`APEX_CTX_COUNT{1'b0}};
                failed[free_slot]       <= {`APEX_CTX_COUNT{1'b0}};
                detail[free_slot]       <= 8'd0;
                read_only[free_slot]    <= !stripe && (pop4(selected_targets[3:0]) > 3'd1);
            end else if (do_slot_release) begin
                used <= used & ~slot_mask;
            end else if (do_abort) begin
                for (c = 0; c < `APEX_SLOT_COUNT; c = c + 1) begin
                    if (used[c] && (finished[c] | failed[c]) != participants[c]) begin
                        failed[c] <= participants[c] & ~finished[c];
                        detail[c] <= `APEX_FAULT_ABORT;
                    end
                end
            end else if (issue) begin
                if (trap) begin
                    failed[job_slot] <= failed[job_slot] | (5'b00001 << id);
                    detail[job_slot] <= (!instruction_valid || ip_msb) ? `APEX_FAULT_OOB :
                                        (bad ? `APEX_FAULT_ILLEGAL : ir[7:0]);
                end else if (ir == `APEX_INST_HALT) begin
                    finished[job_slot] <= finished[job_slot] | (5'b00001 << id);
                end else if (ir[15:12] == `APEX_OP_SYS && ir[11:0] == `APEX_SYS_PUT) begin
                    packet[job_slot] <= updated_packet;
                end else if (ir[15:12] == `APEX_OP_FORWARD) begin
                    participants[job_slot] <= {1'b0, ir[3:0]};
                    finished[job_slot]     <= {`APEX_CTX_COUNT{1'b0}};
                    failed[job_slot]       <= {`APEX_CTX_COUNT{1'b0}};
                    detail[job_slot]       <= 8'd0;
                    read_only[job_slot]    <= (pop4(ir[3:0]) > 3'd1);
                end
            end
        end
    end
endmodule
`default_nettype wire
