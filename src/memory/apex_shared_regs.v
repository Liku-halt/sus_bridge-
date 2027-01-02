`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

// Shared scratch registers, context profiles, PCs, accumulators, cursors, and barriers.
module apex_shared_regs (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         restart,
    input  wire [`APEX_PC_BITS-1:0]     entry_pc,
    // Host actions
    input  wire                         do_submit,
    input  wire                         do_cfg_write,
    input  wire                         do_pins_ext_write,
    input  wire                         do_abort,
    input  wire                         do_scratch_write,
    input  wire [3:0]                   dst,
    input  wire [1:0]                   reg_index,
    input  wire [127:0]                 payload,
    input  wire [4:0]                   selected_targets,
    input  wire [`APEX_SLOT_BITS-1:0]   free_slot,
    input  wire                         stripe,
    // Execution actions
    input  wire                         issue,
    input  wire                         trap,
    input  wire [`APEX_INST_BITS-1:0]   ir,
    input  wire [`APEX_CTX_BITS-1:0]    id,
    input  wire [31:0]                  dec_value,
    input  wire                         dec_write_acc,
    input  wire                         dec_jump,
    input  wire                         more,
    input  wire [4:0]                   job_size,
    // Local FSM asynchronous-to-issue updates
    input  wire [`APEX_CTX_COUNT-1:0]   together,
    input  wire [`APEX_CTX_COUNT-1:0]   got,
    input  wire [`APEX_CTX_COUNT*8-1:0] received_flat,
    // Outputs
    output reg                          booted,
    output wire [`APEX_CTX_COUNT*96-1:0] cfg_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]  trigger_pin_flat,
    output wire [`APEX_CTX_COUNT*32-1:0] acc_flat,
    output wire [`APEX_CTX_COUNT*8-1:0]  ip_flat,
    output reg  [`APEX_CTX_COUNT-1:0]    linked,
    output reg  [`APEX_CTX_COUNT-1:0]    running,
    output reg  [`APEX_CTX_COUNT-1:0]    barrier,
    output reg  [`APEX_CTX_COUNT-1:0]    cs_asserted,
    output wire [`APEX_CTX_COUNT*2-1:0]  slot_flat,
    output wire [`APEX_CTX_COUNT*5-1:0]  cursor_flat,
    output wire [`APEX_CTX_COUNT*3-1:0]  stride_flat,
    output wire [31:0]                   scratch_sel_host,
    output wire [31:0]                   scratch_sel_exec
);
    reg [95:0] cfg         [0:`APEX_CTX_COUNT-1];
    reg [31:0] scratch     [0:`APEX_SCRATCH_COUNT-1];
    reg [31:0] acc         [0:`APEX_CTX_COUNT-1];
    reg [7:0]  ip          [0:`APEX_CTX_COUNT-1];
    reg [`APEX_PC_BITS-1:0] link [0:`APEX_CTX_COUNT-1];
    reg [4:0]  cs_pin      [0:`APEX_CTX_COUNT-1];
    reg [4:0]  trigger_pin [0:`APEX_CTX_COUNT-1];
    reg [7:0]  loops       [0:`APEX_CTX_COUNT-1];
    reg [`APEX_SLOT_BITS-1:0] slot [0:`APEX_CTX_COUNT-1];
    reg [4:0]  cursor      [0:`APEX_CTX_COUNT-1];
    reg [2:0]  stride      [0:`APEX_CTX_COUNT-1];
    reg [2:0]  base        [0:`APEX_CTX_COUNT-1];

    function [2:0] pop4;
        input [3:0] x;
        begin
            pop4 = {2'd0, x[0]} + {2'd0, x[1]} + {2'd0, x[2]} + {2'd0, x[3]};
        end
    endfunction

    function [31:0] reverse_bytes;
        input [31:0] x;
        begin
            reverse_bytes = {x[7:0], x[15:8], x[23:16], x[31:24]};
        end
    endfunction

    task launch;
        input [4:0] group;
        input [1:0] index;
        input       interleave;
        integer h;
        reg [2:0] rank;
        begin
            rank = 3'd0;
            for (h = 0; h < `APEX_CTX_COUNT; h = h + 1) begin
                if (group[h]) begin
                    running[h]     <= 1'b1;
                    barrier[h]     <= 1'b0;
                    cs_asserted[h] <= 1'b0;
                    slot[h]        <= index;
                    linked[h]      <= 1'b0;
                    ip[h]          <= (cfg[h][71:64] == 8'hFF) ? {1'b0, entry_pc} : cfg[h][71:64];
                    cursor[h]      <= interleave ? {2'd0, rank} : 5'd0;
                    base[h]        <= interleave ? rank : 3'd0;
                    stride[h]      <= interleave ? pop4(group[3:0]) : 3'd1;
                    loops[h]       <= 8'd0;
                    acc[h]         <= 32'd0;
                    rank = rank + 3'd1;
                end
            end
        end
    endtask

    genvar c;
    generate for (c = 0; c < `APEX_CTX_COUNT; c = c + 1) begin: gen_ctx
        assign cfg_flat[c*96 +: 96]        = cfg[c];
        assign cs_pin_flat[c*5 +: 5]       = cs_pin[c];
        assign trigger_pin_flat[c*5 +: 5]  = trigger_pin[c];
        assign acc_flat[c*32 +: 32]        = acc[c];
        assign ip_flat[c*8 +: 8]           = ip[c];
        assign slot_flat[c*2 +: 2]         = slot[c];
        assign cursor_flat[c*5 +: 5]       = cursor[c];
        assign stride_flat[c*3 +: 3]       = stride[c];
    end endgenerate

    assign scratch_sel_host = scratch[reg_index];
    assign scratch_sel_exec = scratch[ir[1:0]];

    wire [3:0] op      = ir[15:12];
    wire [3:0] sub     = ir[11:8];
    wire [7:0] imm     = ir[7:0];
    wire [7:0] next_pc = ip[id] + 8'd1;
    wire [4:0] sum_pos = cursor[id] + {2'd0, stride[id]};

    integer k;
    always @(posedge clk) begin
        if (reset) begin
            booted      <= 1'b0;
            linked      <= {`APEX_CTX_COUNT{1'b0}};
            running     <= {`APEX_CTX_COUNT{1'b0}};
            barrier     <= {`APEX_CTX_COUNT{1'b0}};
            cs_asserted <= {`APEX_CTX_COUNT{1'b0}};
            for (k = 0; k < `APEX_SCRATCH_COUNT; k = k + 1)
                scratch[k] <= 32'd0;
            for (k = 0; k < `APEX_CTX_COUNT; k = k + 1) begin
                cfg[k]         <= {8'd31, 8'd31, 8'd31, 8'hFF, 64'd0};
                cs_pin[k]      <= `APEX_GPIO_NONE;
                trigger_pin[k] <= `APEX_GPIO_NONE;
                ip[k]          <= 8'd0;
                link[k]        <= {`APEX_PC_BITS{1'b0}};
                loops[k]       <= 8'd0;
                cursor[k]      <= 5'd0;
                stride[k]      <= 3'd0;
                base[k]        <= 3'd0;
                slot[k]        <= {`APEX_SLOT_BITS{1'b0}};
                acc[k]         <= 32'd0;
            end
        end else begin
            if (restart)
                booted <= 1'b1;

            for (k = 0; k < `APEX_CTX_COUNT; k = k + 1) begin
                if (together[k])
                    barrier[k] <= 1'b0;
                if (running[k] && got[k])
                    acc[k] <= {24'd0, received_flat[k*8 +: 8]};
            end

            if (do_submit) begin
                launch(selected_targets, free_slot, stripe);
            end else if (do_cfg_write) begin
                cfg[dst[2:0]] <= payload[127:32];
            end else if (do_pins_ext_write) begin
                cs_pin[dst[2:0]]      <= payload[124:120];
                trigger_pin[dst[2:0]] <= payload[116:112];
            end else if (do_abort) begin
                running     <= {`APEX_CTX_COUNT{1'b0}};
                cs_asserted <= {`APEX_CTX_COUNT{1'b0}};
                barrier     <= {`APEX_CTX_COUNT{1'b0}};
            end else if (do_scratch_write) begin
                scratch[reg_index] <= reverse_bytes(payload[127:96]);
            end else if (issue) begin
                if (trap || ir == `APEX_INST_HALT) begin
                    running[id] <= 1'b0;
                end else begin
                    ip[id] <= next_pc;
                    if (dec_write_acc)
                        acc[id] <= (id == `APEX_SCALAR_ID) ? dec_value : {24'd0, dec_value[7:0]};
                    case (op)
                        `APEX_OP_SYS: case (ir[11:0])
                            `APEX_SYS_RET: begin
                                ip[id]     <= {1'b0, link[id]};
                                linked[id] <= 1'b0;
                            end
                            `APEX_SYS_NEXT: if (more) begin
                                cursor[id] <= (sum_pos >= job_size) ? job_size : sum_pos;
                            end
                            `APEX_SYS_REWIND: cursor[id] <= {2'd0, base[id]};
                            `APEX_SYS_CSLOW,
                            `APEX_SYS_CSHIGH: cs_asserted[id] <= !ir[0];
                            default: ;
                        endcase

                        `APEX_OP_MEM: begin
                            if (sub == `APEX_MEM_ST)
                                scratch[imm[1:0]] <= acc[id];
                        end

                        `APEX_OP_BR: begin
                            if (dec_jump)
                                ip[id] <= imm;
                            if (sub == `APEX_BR_CALL) begin
                                link[id]   <= next_pc[`APEX_PC_BITS-1:0];
                                linked[id] <= 1'b1;
                            end
                        end

                        `APEX_OP_WAVE: begin
                            if (sub == `APEX_WAVE_SYNC)
                                barrier[id] <= 1'b1;
                        end

                        `APEX_OP_FORWARD: begin
                            running[`APEX_SCALAR_ID] <= 1'b0;
                            launch({1'b0, ir[3:0]}, slot[id], 1'b0);
                        end

                        `APEX_OP_COUNT: loops[id] <= imm;

                        `APEX_OP_LOOP: begin
                            if (loops[id] != 8'd0)
                                loops[id] <= loops[id] - 8'd1;
                            if (loops[id] > 8'd1)
                                ip[id] <= imm;
                        end

                        default: ;
                    endcase
                end
            end
        end
    end
endmodule
`default_nettype wire
