`timescale 1ns/1ps
`default_nettype none
`include "apex_isa.vh"

module tb_apex_alu;
    reg  [3:0]  sub;
    reg  [31:0] a;
    reg  [7:0]  imm;
    wire [31:0] result;
    wire        bad;

    apex_alu dut (
        .sub(sub), .a(a), .imm(imm),
        .result(result), .bad(bad)
    );

    integer checks;

    task check;
        input [3:0]  t_sub;
        input [31:0] t_a;
        input [7:0]  t_imm;
        input [31:0] exp_res;
        input        exp_bad;
        begin
            sub = t_sub;
            a   = t_a;
            imm = t_imm;
            #1;
            if (bad !== exp_bad || (!exp_bad && result !== exp_res)) begin
                $display("FAIL sub=%0d a=%h imm=%h got res=%h bad=%b expected res=%h bad=%b",
                         t_sub, t_a, t_imm, result, bad, exp_res, exp_bad);
                $finish;
            end
            checks = checks + 1;
        end
    endtask

    initial begin
        checks = 0;
        check(`APEX_ALU_ADD, 32'h0000_00FF, 8'h05, 32'h0000_0104, 1'b0);
        check(`APEX_ALU_ADD, 32'hFFFF_FFF0, 8'h20, 32'h0000_0010, 1'b0);
        check(`APEX_ALU_SUB, 32'h0000_0010, 8'h20, 32'hFFFF_FFF0, 1'b0);
        check(`APEX_ALU_AND, 32'hABCD_EF5A, 8'h0F, 32'h0000_000A, 1'b0);
        check(`APEX_ALU_OR,  32'h1234_5600, 8'hA5, 32'h1234_56A5, 1'b0);
        check(`APEX_ALU_XOR, 32'h0000_00FF, 8'hA5, 32'h0000_005A, 1'b0);
        check(`APEX_ALU_SHL, 32'h0000_0001, 8'd0,  32'h0000_0001, 1'b0);
        check(`APEX_ALU_SHL, 32'h0000_0001, 8'd31, 32'h8000_0000, 1'b0);
        check(`APEX_ALU_SHL, 32'h0000_0001, 8'd32, 32'h0000_0000, 1'b1);
        check(`APEX_ALU_SHL, 32'h0000_0001, 8'd255,32'h0000_0000, 1'b1);
        check(`APEX_ALU_SHR, 32'h8000_0000, 8'd31, 32'h0000_0001, 1'b0);
        check(`APEX_ALU_SHR, 32'h8000_0000, 8'd32, 32'h0000_0000, 1'b1);
        check(`APEX_ALU_EQ,  32'h0000_00A5, 8'hA5, 32'h0000_0001, 1'b0);
        check(`APEX_ALU_EQ,  32'h0000_01A5, 8'hA5, 32'h0000_0000, 1'b0);
        check(4'd8,          32'h0000_0000, 8'd0,  32'h0000_0000, 1'b1);
        check(4'd15,         32'h1234_5678, 8'd1,  32'h0000_0000, 1'b1);
        $display("PASS: tb_apex_alu (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
