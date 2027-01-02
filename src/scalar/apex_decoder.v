`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"
`include "apex_registers.vh"

// Combinational 16-bit ISA instruction decoder and pin/range trap detector.
module apex_decoder (
    input  wire [`APEX_INST_BITS-1:0]   ir,
    input  wire                         instruction_valid,
    input  wire [`APEX_CTX_BITS-1:0]    id,
    input  wire                         ip_msb,
    input  wire [31:0]                  a,
    input  wire [31:0]                  alu_result,
    input  wire                         alu_bad,
    input  wire                         more,
    input  wire [4:0]                   next_pos,
    input  wire [4:0]                   job_size,
    input  wire                         read_only,
    input  wire [7:0]                   current_byte,
    input  wire [31:0]                  scratch_val,
    input  wire [`APEX_CTX_COUNT-1:0]   running,
    input  wire [`APEX_EVENT_COUNT-1:0] events,
    input  wire [`APEX_CTX_COUNT-1:0]   wave_error,
    input  wire [4:0]                   cursor,
    input  wire [7:0]                   owner_tag,
    input  wire                         linked,
    input  wire                         ip_at_max,
    input  wire [4:0]                   tx_pin,
    input  wire [4:0]                   side_pin,
    input  wire [4:0]                   sense_pin,
    input  wire [4:0]                   cs_pin,
    input  wire [4:0]                   trigger_pin,
    input  wire [3:0]                   samples,
    input  wire [15:0]                  period,
    input  wire [15:0]                  high0,
    input  wire [15:0]                  high1,
    input  wire                         monitor_active,
    input  wire                         mon_conflict,
    input  wire                         fwd_conflict,
    input  wire                         issue,
    output reg  [31:0]                  value,
    output reg                          write_acc,
    output reg                          jump,
    output reg                          bad,
    output wire                         trap,
    output wire                         wave_issue
);
    wire [3:0] op  = ir[15:12];
    wire [3:0] sub = ir[11:8];
    wire [7:0] imm = ir[7:0];

    function readable;
        input [4:0] p;
        begin
            readable = (p < 5'd8) || (p >= 5'd15 && p < 5'd20);
        end
    endfunction

    wire [4:0] selected_pin = (ir[5:4] == `APEX_ROLE_DATA)  ? tx_pin :
                              (ir[5:4] == `APEX_ROLE_SIDE)  ? side_pin :
                              (ir[5:4] == `APEX_ROLE_SENSE) ? sense_pin : trigger_pin;

    always @* begin
        value     = 32'd0;
        write_acc = 1'b0;
        jump      = 1'b0;
        bad       = 1'b0;
        case (op)
            `APEX_OP_SYS: case (ir[11:0])
                `APEX_SYS_HALT,
                `APEX_SYS_NOP,
                `APEX_SYS_NEXT,
                `APEX_SYS_REWIND: bad = 1'b0;
                `APEX_SYS_RET:    bad = !linked;
                `APEX_SYS_GET: begin
                    bad       = !more;
                    write_acc = 1'b1;
                    value     = {24'd0, current_byte};
                end
                `APEX_SYS_PUT:    bad = !more || read_only;
                `APEX_SYS_ID: begin
                    write_acc = 1'b1;
                    value     = {29'd0, id};
                end
                `APEX_SYS_LEN: begin
                    write_acc = 1'b1;
                    value     = {27'd0, job_size};
                end
                `APEX_SYS_PACK: begin
                    bad       = !more || (id != `APEX_SCALAR_ID);
                    write_acc = 1'b1;
                    value     = {a[23:0], current_byte};
                end
                `APEX_SYS_CSLOW,
                `APEX_SYS_CSHIGH: bad = (cs_pin >= `APEX_GPIO_OUT_START);
                `APEX_SYS_ODBIT,
                `APEX_SYS_INBIT: begin
                    bad       = (tx_pin >= `APEX_GPIO_OUT_START);
                    write_acc = 1'b1;
                    value     = {a[30:0], ir[0] && samples[0]};
                end
                default: bad = 1'b1;
            endcase

            `APEX_OP_LDI: begin
                write_acc = 1'b1;
                value     = {20'd0, ir[11:0]};
            end

            `APEX_OP_ALU: begin
                write_acc = 1'b1;
                value     = alu_result;
                bad       = alu_bad;
            end

            `APEX_OP_MEM: begin
                bad       = (sub > `APEX_MEM_ST) || (sub == `APEX_MEM_ST && imm > 8'd3);
                write_acc = (sub == `APEX_MEM_LD);
                case (imm)
                    `APEX_REG_SCRATCH0,
                    `APEX_REG_SCRATCH1,
                    `APEX_REG_SCRATCH2,
                    `APEX_REG_SCRATCH3: value = scratch_val;
                    `APEX_REG_BUSY:     value = {27'd0, running};
                    `APEX_REG_EVENTS:   value = {16'd0, events};
                    `APEX_REG_ERROR:    value = {31'd0, wave_error[id]};
                    `APEX_REG_CURSOR:   value = {27'd0, cursor};
                    `APEX_REG_SENSE: begin
                        value = {31'd0, samples[2]};
                        bad   = (sub != `APEX_MEM_LD) || !readable(sense_pin);
                    end
                    `APEX_REG_TAG:      value = {24'd0, owner_tag};
                    default:            bad   = 1'b1;
                endcase
            end

            `APEX_OP_BR: begin
                bad = imm[7];
                case (sub)
                    `APEX_BR_JMP:  jump = 1'b1;
                    `APEX_BR_JZ:   jump = (a == 32'd0);
                    `APEX_BR_JNZ:  jump = (a != 32'd0);
                    `APEX_BR_MORE: jump = more;
                    `APEX_BR_END:  jump = !more;
                    `APEX_BR_JERR: jump = wave_error[id];
                    `APEX_BR_CALL: begin
                        jump = 1'b1;
                        bad  = imm[7] || linked || ip_at_max;
                    end
                    default: bad = 1'b1;
                endcase
            end

            `APEX_OP_PIN: begin
                bad = (imm[7:6] != 2'd0) || (imm[3:0] != 4'd0) ||
                      (imm[5:4] == `APEX_ROLE_GO && sub < `APEX_PIN_WAIT0) ||
                      (sub > `APEX_PIN_WAIT1);
                if (sub < `APEX_PIN_SAMPLE) begin
                    bad = bad || imm[5] ||
                          (selected_pin >= `APEX_OUT_PIN_COUNT) ||
                          (sub >= `APEX_PIN_FLOAT && selected_pin >= `APEX_GPIO_OUT_START);
                end else begin
                    bad       = bad || !readable(selected_pin);
                    write_acc = (sub == `APEX_PIN_SAMPLE);
                    value     = {31'd0, samples[ir[5:4]]};
                end
            end

            `APEX_OP_DELAY: bad = (ir[11:0] == 12'd0);

            `APEX_OP_WAVE: begin
                bad = (imm != 8'd0) || (sub > `APEX_WAVE_SYNC) ||
                      (period < `APEX_MIN_SPI_PERIOD) ||
                      (sub != `APEX_WAVE_RX && tx_pin >= `APEX_OUT_PIN_COUNT);
                if (sub == `APEX_WAVE_MANCHESTER || sub == `APEX_WAVE_SYNC)
                    bad = bad || period[0];
                if (sub == `APEX_WAVE_PAIR)
                    bad = bad || !more || (next_pos >= job_size);
                if (sub == `APEX_WAVE_SPI0 ||
                    (sub >= `APEX_WAVE_SPI1 && sub <= `APEX_WAVE_SPI3))
                    bad = bad || (side_pin >= `APEX_OUT_PIN_COUNT) || period[0];
                if (sub == `APEX_WAVE_RX)
                    bad = bad || !readable(sense_pin);
                if (sub == `APEX_WAVE_PWM8 || sub == `APEX_WAVE_PWM16 || sub == `APEX_WAVE_PAIR)
                    bad = bad || (sub == `APEX_WAVE_PWM16 && id != `APEX_SCALAR_ID) ||
                          (high0 == 16'd0) || (high1 == 16'd0) ||
                          (high0 >= period) || (high1 >= period);
            end

            `APEX_OP_EVT:     bad = (sub > `APEX_EVT_ACK) || (imm > 8'd15);
            `APEX_OP_MONITOR: bad = (sub == 4'd15) || (imm > `APEX_MON_SRC_MAX) ||
                                    (a[15:0] == 16'd0) || monitor_active || mon_conflict;
            `APEX_OP_FORWARD: bad = (id != `APEX_SCALAR_ID) || (ir[11:4] != 8'd0) ||
                                    (ir[3:0] == 4'd0) || fwd_conflict;
            `APEX_OP_COUNT:   bad = (sub != 4'd0);
            `APEX_OP_LOOP:    bad = (sub != 4'd0) || imm[7];
            `APEX_OP_FAIL:    bad = (sub != 4'd0) || (imm == 8'd0);
            default:          bad = 1'b1;
        endcase
    end

    assign trap = !instruction_valid || ip_msb || bad || (op == `APEX_OP_FAIL);
    assign wave_issue = issue && !trap &&
                        (op == `APEX_OP_PIN || op == `APEX_OP_DELAY ||
                         (op == `APEX_OP_WAVE && sub != `APEX_WAVE_SYNC) ||
                         ir == `APEX_INST_ODBIT);
endmodule
`default_nettype wire
