`timescale 1ns/1ps
`default_nettype none
`include "apex_isa.vh"

// Shared 32-bit combinational ALU with immediate shift-range validation.
module apex_alu (
    input  wire [3:0]  sub,
    input  wire [31:0] a,
    input  wire [7:0]  imm,
    output reg  [31:0] result,
    output reg         bad
);
    always @* begin
        result = 32'd0;
        bad    = 1'b0;
        case (sub)
            `APEX_ALU_ADD: result = a + {24'd0, imm};
            `APEX_ALU_SUB: result = a - {24'd0, imm};
            `APEX_ALU_AND: result = a & {24'd0, imm};
            `APEX_ALU_OR:  result = a | {24'd0, imm};
            `APEX_ALU_XOR: result = a ^ {24'd0, imm};
            `APEX_ALU_SHL: begin
                result = a << imm[4:0];
                bad    = (imm > 8'd31);
            end
            `APEX_ALU_SHR: begin
                result = a >> imm[4:0];
                bad    = (imm > 8'd31);
            end
            `APEX_ALU_EQ:  result = {31'd0, (a == {24'd0, imm})};
            default:       bad    = 1'b1;
        endcase
    end
endmodule
`default_nettype wire
