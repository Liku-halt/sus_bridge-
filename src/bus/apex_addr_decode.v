`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_memory_map.vh"
`include "apex_host_commands.vh"

// Combinational host SPI command, address, frame, and pin-legality decoder.
module apex_addr_decode (
    input  wire [`APEX_SPI_BODY_BITS-1:0]   body,
    input  wire [4:0]                       body_bytes,
    input  wire [`APEX_CTX_COUNT*5-1:0]     tx_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]     side_pin_flat,
    input  wire [`APEX_CTX_COUNT*5-1:0]     cs_pin_flat,
    output wire [7:0]                       cmd,
    output wire [7:0]                       tag,
    output wire [`APEX_ADDR_BITS-1:0]       addr,
    output wire [7:0]                       len,
    output wire [7:0]                       mask,
    output wire [7:0]                       flags,
    output wire [127:0]                     payload,
    output wire [3:0]                       dst,
    output wire [1:0]                       sid,
    output wire [1:0]                       reg_index,
    output wire [4:0]                       selected_targets,
    output wire                             stripe,
    output wire                             hit_submit,
    output wire                             hit_cfg_write,
    output wire                             hit_cfg_read,
    output wire                             hit_pins_ext_write,
    output wire                             hit_pins_ext_read,
    output wire                             hit_state_read,
    output wire                             hit_slot_space,
    output wire                             hit_slot_read,
    output wire                             hit_slot_release,
    output wire                             hit_snapshot,
    output wire                             hit_irq_cfg,
    output wire                             hit_evt_clr,
    output wire                             hit_abort,
    output wire                             hit_scratch_read,
    output wire                             hit_scratch_write,
    output wire                             err_frame,
    output wire                             err_range,
    output wire                             err_cmd
);
    assign cmd       = body[191:184];
    assign tag       = body[183:176];
    assign addr      = body[175:160];
    assign len       = body[159:152];
    assign mask      = body[151:144];
    wire [7:0] profile = body[143:136];
    assign flags     = body[135:128];
    assign payload   = body[127:0];

    assign dst       = addr[11:8];
    assign sid       = dst[1:0];
    assign reg_index = addr[3:2];

    wire [7:0] first     = payload[127:120];
    wire [7:0] data_pin  = payload[127:120];
    wire [7:0] clock_pin = payload[119:112];
    wire [7:0] input_pin = payload[111:104];
    wire [7:0] start_pc  = payload[103:96];

    function [2:0] pop4;
        input [3:0] x;
        begin
            pop4 = {2'd0, x[0]} + {2'd0, x[1]} + {2'd0, x[2]} + {2'd0, x[3]};
        end
    endfunction

    function readable;
        input [7:0] p;
        begin
            readable = (p < 8'd8) || (p >= 8'd15 && p < 8'd20);
        end
    endfunction

    wire [2:0] lanes = pop4(mask[3:0]);
    wire unequal = (lanes == 3'd2 && len[0]) ||
                   (lanes == 3'd3 && len != 8'd3 && len != 8'd6 &&
                    len != 8'd9 && len != 8'd12 && len != 8'd15) ||
                   (lanes == 3'd4 && len[1:0] != 2'd0);

    assign selected_targets = (cmd == `APEX_CMD_SUBMIT && dst == `APEX_DST_SCALAR) ?
                              5'b10000 : {1'b0, mask[3:0]};
    assign stripe = (flags == `APEX_SUBMIT_STRIPE);

    // Multiplex registered pins for target context dst (0..4) without out-of-bounds indexing.
    reg [4:0] dst_tx_pin, dst_side_pin, dst_cs_pin;
    always @* begin
        case (dst)
            4'd0: begin
                dst_tx_pin   = tx_pin_flat[0*5 +: 5];
                dst_side_pin = side_pin_flat[0*5 +: 5];
                dst_cs_pin   = cs_pin_flat[0*5 +: 5];
            end
            4'd1: begin
                dst_tx_pin   = tx_pin_flat[1*5 +: 5];
                dst_side_pin = side_pin_flat[1*5 +: 5];
                dst_cs_pin   = cs_pin_flat[1*5 +: 5];
            end
            4'd2: begin
                dst_tx_pin   = tx_pin_flat[2*5 +: 5];
                dst_side_pin = side_pin_flat[2*5 +: 5];
                dst_cs_pin   = cs_pin_flat[2*5 +: 5];
            end
            4'd3: begin
                dst_tx_pin   = tx_pin_flat[3*5 +: 5];
                dst_side_pin = side_pin_flat[3*5 +: 5];
                dst_cs_pin   = cs_pin_flat[3*5 +: 5];
            end
            4'd4: begin
                dst_tx_pin   = tx_pin_flat[4*5 +: 5];
                dst_side_pin = side_pin_flat[4*5 +: 5];
                dst_cs_pin   = cs_pin_flat[4*5 +: 5];
            end
            default: begin
                dst_tx_pin   = `APEX_GPIO_NONE;
                dst_side_pin = `APEX_GPIO_NONE;
                dst_cs_pin   = `APEX_GPIO_NONE;
            end
        endcase
    end

    wire is_submit = (cmd == `APEX_CMD_SUBMIT);
    wire [8:0] expected_body_len = 9'd8 + {1'b0, len};
    wire submit_bad_frame = (len < 8'd1) || (len > 8'd16) ||
                            ({4'd0, body_bytes} != expected_body_len) ||
                            (flags > 8'd1) || (profile != 8'd0) || (mask[7:4] != 4'd0);
    wire other_bad_frame  = (mask != 8'd0) || (profile != 8'd0) || (flags != 8'd0) ||
                            ((cmd == `APEX_CMD_WRITE) ?
                             (len > 8'd16 || {4'd0, body_bytes} != expected_body_len) :
                             (body_bytes != 5'd8));

    assign err_frame = is_submit ? submit_bad_frame : other_bad_frame;

    wire config_ok = (data_pin < 8'd15 || data_pin == 8'd31) &&
                     (clock_pin < 8'd15 || clock_pin == 8'd31) &&
                     (data_pin != clock_pin || data_pin == 8'd31) &&
                     (readable(input_pin) || input_pin == 8'd31) &&
                     (start_pc < 8'd128 || start_pc == 8'd255);

    wire cfg_cs_conflict = ({3'd0, dst_cs_pin} < 8'd8) &&
                           (({3'd0, dst_cs_pin} == data_pin) ||
                            ({3'd0, dst_cs_pin} == clock_pin));

    wire pins_ext_bad = (data_pin != 8'd31 &&
                         (data_pin >= 8'd8 ||
                          data_pin == {3'd0, dst_tx_pin} ||
                          data_pin == {3'd0, dst_side_pin})) ||
                        (clock_pin != 8'd31 && !readable(clock_pin));

    wire submit_bad_range = (addr[15:12] != `APEX_RGN_SUBMIT) || (addr[7:0] != 8'd0) ||
                            (dst < 4'd4 && mask != (8'd1 << dst)) ||
                            (dst >= 4'd4 && dst != `APEX_DST_GROUP && dst != `APEX_DST_SCALAR) ||
                            (dst == `APEX_DST_GROUP && mask == 8'd0) ||
                            (dst == `APEX_DST_SCALAR && mask != 8'd0) ||
                            (stripe && (dst != `APEX_DST_GROUP || unequal));

    wire ctx_valid_dst = (addr[15:12] == `APEX_RGN_CTX) && (dst <= 4'd4);
    wire ctx_profile_space  = !is_submit && !other_bad_frame && ctx_valid_dst &&
                              (addr[7:0] == `APEX_CTX_OFF_PROFILE) && (len == `APEX_LEN_PROFILE);
    wire ctx_pins_ext_space = !is_submit && !other_bad_frame && ctx_valid_dst &&
                              (addr[7:0] == `APEX_CTX_OFF_PINS_EXT) && (len == `APEX_LEN_PINS_EXT);
    wire ctx_state_space    = !is_submit && !other_bad_frame && ctx_valid_dst &&
                              (addr[7:0] == `APEX_CTX_OFF_STATE) && (len == `APEX_LEN_STATE);
    wire slot_space         = !is_submit && !other_bad_frame &&
                              (addr[15:12] == `APEX_RGN_SLOT) && (dst < 4'd4) && (addr[7:0] == 8'd0);
    wire snapshot_space     = !is_submit && !other_bad_frame &&
                              (cmd == `APEX_CMD_SNAPSHOT) && (addr == `APEX_ADDR_SNAPSHOT) &&
                              (len == `APEX_LEN_SNAPSHOT);
    wire irq_cfg_space      = !is_submit && !other_bad_frame &&
                              (cmd == `APEX_CMD_WRITE) && (addr == `APEX_ADDR_IRQ_CFG) &&
                              (len == `APEX_LEN_IRQ_CFG);
    wire evt_clr_space      = !is_submit && !other_bad_frame &&
                              (cmd == `APEX_CMD_WRITE) && (addr == `APEX_ADDR_EVT_CLR) &&
                              (len == `APEX_LEN_EVT_CLR);
    wire abort_space        = !is_submit && !other_bad_frame &&
                              (cmd == `APEX_CMD_WRITE) && (addr == `APEX_ADDR_ABORT) &&
                              (len == `APEX_LEN_ABORT) && (first == `APEX_ABORT_MAGIC);
    wire scratch_space      = !is_submit && !other_bad_frame &&
                              (addr[15:4] == 12'h0F1) && (addr[1:0] == 2'd0) &&
                              (len == `APEX_LEN_SCRATCH) &&
                              (cmd == `APEX_CMD_READ || cmd == `APEX_CMD_WRITE);

    assign hit_submit         = is_submit && !submit_bad_frame;
    assign hit_cfg_read       = ctx_profile_space  && (cmd == `APEX_CMD_READ);
    assign hit_cfg_write      = ctx_profile_space  && (cmd == `APEX_CMD_WRITE);
    assign hit_pins_ext_read  = ctx_pins_ext_space && (cmd == `APEX_CMD_READ);
    assign hit_pins_ext_write = ctx_pins_ext_space && (cmd == `APEX_CMD_WRITE);
    assign hit_state_read     = ctx_state_space    && (cmd == `APEX_CMD_READ);
    assign hit_slot_space     = slot_space;
    assign hit_slot_read      = slot_space         && (cmd == `APEX_CMD_READ)    && (len == `APEX_LEN_SLOT_READ);
    assign hit_slot_release   = slot_space         && (cmd == `APEX_CMD_RELEASE) && (len == `APEX_LEN_SLOT_RELEASE);
    assign hit_snapshot       = snapshot_space;
    assign hit_irq_cfg        = irq_cfg_space;
    assign hit_evt_clr        = evt_clr_space;
    assign hit_abort          = abort_space;
    assign hit_scratch_read   = scratch_space      && (cmd == `APEX_CMD_READ);
    assign hit_scratch_write  = scratch_space      && (cmd == `APEX_CMD_WRITE);

    assign err_range = (hit_submit && submit_bad_range) ||
                       (hit_cfg_write && (!config_ok || cfg_cs_conflict)) ||
                       (hit_pins_ext_write && pins_ext_bad) ||
                       (hit_irq_cfg && (first >= 8'd15 && first != 8'd31));

    wire hit_any_valid_op = hit_submit || hit_cfg_read || hit_cfg_write ||
                            hit_pins_ext_read || hit_pins_ext_write || hit_state_read ||
                            hit_slot_read || hit_slot_release || hit_snapshot ||
                            hit_irq_cfg || hit_evt_clr || hit_abort ||
                            hit_scratch_read || hit_scratch_write;

    assign err_cmd = !err_frame && !hit_any_valid_op;
endmodule
`default_nettype wire
