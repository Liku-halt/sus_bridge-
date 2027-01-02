`timescale 1ns/1ps
`default_nettype none
module tb_apex_loader;
    reg clk, rst_n, ena, cs_n, sck, mosi, quiescent, fetch;
    reg [6:0] pc;
    wire miso, restart, instruction_valid;
    wire [6:0] entry_pc;
    wire [15:0] instruction;
    apex_loader dut (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .cs_n(cs_n), .sck(sck), .mosi(mosi), .miso(miso),
        .quiescent(quiescent), .restart(restart), .entry_pc(entry_pc),
        .fetch(fetch), .pc(pc),
        .instruction_valid(instruction_valid), .instruction(instruction)
    );
    always #5 clk = ~clk;
    integer checks, restarts, guard_cycles, half, k;
    reg protect;
    reg [207:0] rx;
    reg [127:0] payload;
    reg [191:0] cmd;
    reg [7:0] tag;

    task fail;
        input [8*64-1:0] message;
        begin
            $display("FAIL at %0t check %0d: %0s",$time,checks,message);
            $finish;
        end
    endtask
    initial begin #20000000; fail("timeout"); end
    always @(negedge clk) begin
        if (restart) begin
            restarts = restarts+1;
            if (instruction_valid !== 0) fail("old fetch during activation");
        end
        if (protect) begin
            guard_cycles = guard_cycles+1;
            if (instruction_valid !== 1 || instruction !== 16'h1234)
                fail("active program changed during upload");
        end
    end

    `include "test/spi_host.vh"

    task poll;
        input [7:0] status, expected_tag, n;
        input [127:0] value;
        reg [191:0] expected;
        begin
            frame(0,24,0,0);
            expected = {status,expected_tag,8'hff,8'd0,n,24'd0,value};
            if (status == 0) expected = 0;
            if (rx !== {expected,checksum(expected,24)}) begin
                $display("got %h expected body %h",rx,expected);
                fail("FETCH body or response CRC");
            end
            checks = checks+1;
        end
    endtask

    task issue;
        input [7:0] op;
        input [15:0] address;
        input [7:0] len;
        input [127:0] value;
        input [7:0] status;
        input [127:0] result;
        begin
            tag = tag + 1;
            cmd = {op,tag,address,len,24'd0,value};
            frame(cmd,op==1 ? 8 : 8+len,0,0);
            poll(status,tag,(op==1 && status==1) ? len : 0,result);
        end
    endtask

    initial begin
        checks=0; restarts=0; guard_cycles=0; protect=0; half=81; tag=0;
        clk=0; rst_n=0; ena=1; cs_n=1; sck=0; mosi=0;
        fetch=1; pc=0; quiescent=1;
        #102; rst_n=1; #120;
        if (checksum({"123456789",120'd0},9) !== 16'h29b1) fail("CRC reference");
        if (instruction_valid !== 0) fail("reset image valid");
        poll(0,0,0,0);
        issue(1,16'h1000,2,0,4,0);
        issue(2,16'h1100,4,{32'h34127856,96'd0},1,0);
        issue(1,16'h1100,4,0,1,{32'h34127856,96'd0});
        issue(5,16'h1000,2,{16'h0300,112'd0},6,0);
        issue(5,16'h1000,2,{16'h0202,112'd0},4,0);
        issue(5,16'h1000,2,{16'h0201,112'd0},1,0);
        if (entry_pc !== 1 || restarts != 1) fail("entry or restart count");
        pc=1; #30;
        if (instruction !== 16'h5678 || !instruction_valid) fail("word ordering");
        pc=2; #30;
        if (instruction_valid !== 0) fail("fetch past end");
        pc=0; #30; protect=1; quiescent=0;
        issue(2,16'h1000,4,0,4,0);
        issue(2,16'h1104,4,0,4,0);
        issue(3,16'h2000,1,0,3,0);
        // Malformed and damaged requests cannot publish staging bytes.
        cmd={8'h02,8'h31,16'h1100,8'd1,24'd0,128'd0};
        frame(cmd,9,0,1); poll(2,0,0,0);
        frame(cmd,9,-1,0); poll(2,0,0,0);
        frame(cmd,24,1,0); poll(2,0,0,0);
        frame(cmd,8,0,0); poll(2,8'h31,0,0);
        issue(1,16'h1100,1,0,4,0);
        // Invalid FETCH and a competing command must preserve a pending reply.
        cmd={8'h02,8'h31,16'h1100,8'd1,24'd0,128'd0};
        frame(cmd,9,0,0);
        frame(0,24,0,1);
        frame(0,24,-8,0);
        frame({8'h02,8'h32,16'h1100,8'd1,24'd0,128'hffff0000000000000000000000000000},9,0,0);
        poll(1,8'h31,0,0);
        issue(1,16'h1100,1,0,1,0);
        // Write all 256 bytes while the original PC continuously reads 0x1234.
        for (k=0;k<16;k=k+1) begin
            half=80+((k*7)%29);
            payload={16{k[7:0]}};
            issue(2,16'h1100+k*16,16,payload,1,0);
        end
        issue(1,16'h11f0,16,0,1,{16{8'h0f}});
        issue(2,16'h11ff,2,0,4,0);
        issue(5,16'h1000,2,{16'h807f,112'd0},5,0);
        protect=0;
        if (restarts != 1) fail("unsafe activation");
        quiescent=1;
        issue(5,16'h1000,2,{16'h807f,112'd0},1,0);
        pc=127; #30;
        if (restarts != 2 || entry_pc !== 127 ||
            instruction_valid !== 1 || instruction !== 16'h0f0f)
            fail("last IMEM word");
        issue(1,16'h10ff,1,0,1,{8'h0f,120'd0});
        // Reset while selected. Remainder of frame must be ignored.
        cs_n=0; #200; sck=1; #100; rst_n=0; #100;
        sck=0; rst_n=1; #300; cs_n=1; #250;
        poll(0,0,0,0);
        if (instruction_valid !== 0) fail("reset during frame");
        frame(cmd,9,0,0);
        ena=0; #120; ena=1; #120;
        poll(0,0,0,0);
        issue(1,16'h1100,1,0,4,0);
        $display("PASS: %0d reply checks, %0d protected fetch cycles, %0d bank switches",
                 checks,guard_cycles,restarts);
        $finish;
    end
endmodule
`default_nettype wire
