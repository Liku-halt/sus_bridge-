`timescale 1ns/1ps
`default_nettype none
module tb_protocols;
    reg clk, rst_n, ena, cs_n, sck, mosi, ready;
    wire [7:0] out, pad_out, oe;
    wire [7:0] pad_in = pad_out | ~oe;
    wire miso=out[0], select_n=pad_in[2];
    tt_um_apex dut(.clk(clk),.rst_n(rst_n),.ena(ena),
        .ui_in({3'd0,out[1],ready,cs_n,mosi,sck}),
        .uo_out(out),.uio_in(pad_in),.uio_out(pad_out),.uio_oe(oe));
    always #5 clk=~clk;
    integer checks, half;
    reg [207:0] rx;
    reg [15:0] image [0:127];
    reg [127:0] block_data;
    initial begin #25000000; fail("protocols timeout"); end
    `include "test/system_host.vh"

    task pulses;
        input integer ticks, short_high, long_high, bits;
        input [15:0] frame_data;
        integer n, start;
        begin
            for (n=bits-1;n>=0;n=n-1) begin
                @(posedge out[1]);
                if (n!=bits-1 && $time-start!=ticks*10) fail("PWM period");
                start=$time;
                @(negedge out[1]);
                if ($time-start!=10*(frame_data[n] ? long_high : short_high))
                    fail("PWM duty");
            end
        end
    endtask
    task dshot;
        input [15:0] ticks, short_high, long_high;
        begin
            send(2,0,16'h3000,12,0,0,
                {32'h081f1f00,ticks[7:0],ticks[15:8],short_high[7:0],short_high[15:8],
                 long_high[7:0],long_high[15:8],48'd0},1);
            fork
                submit(0,9,2,1,0,{16'h0606,112'd0},1);
                pulses(ticks,short_high,long_high,16,16'h0606);
            join
            release_slot(0,9);
        end
    endtask
    integer i, k;
    reg [31:0] lanes;
    reg [7:0] captured;
    initial begin
        checks=0; half=83; clk=0; rst_n=0; ena=1; cs_n=1; sck=0; mosi=0; ready=0;
        #100; rst_n=1; #200;
        $readmemh("build/protocols.hex",image);
        upload;
        dshot(440,165,330);
        dshot(220,83,165);
        dshot(110,41,83);
        dshot(55,21,41);
        setup(0,88,8,31,31,16,0,1);
        fork
            submit(0,10,1,1,0,{8'hc3,120'd0},1);
            pulses(16,6,12,8,16'h00c3);
        join
        release_slot(0,10);
        $display("PASS DShot150/300/600/1200 cycle counts and PWM8");
        for (i=0;i<4;i=i+1) setup(i,4,8+i,i==0 ? 12 : 31,31,66,0,1);
        lanes=0;
        fork
            submit(14,11,4,15,1,{32'h964ba51e,96'd0},1);
            begin
                for (k=0;k<8;k=k+1) begin
                    @(posedge out[5]);
                    lanes={lanes[30:24],out[1],lanes[22:16],out[2],
                           lanes[14:8],out[3],lanes[6:0],out[4]};
                end
            end
        join
        if (lanes!==32'h964ba51e) fail("shared strobe");
        result(0,11,1,15,0,4,{lanes,96'd0});
        release_slot(0,11);
        $display("PASS synchronized four-lane bytes %h",lanes);

        send(2,0,16'h300c,2,0,0,{16'h021f,112'd0},1);
        for (i=0;i<4;i=i+1) begin
            setup(0,8+8*i,8,9,16,32,0,1);
            captured=0;
            fork
                submit(0,12,1,1,0,{8'h53,120'd0},1);
                begin
                    @(negedge select_n);
                    if (out[2]!==i[1]) fail("SPI idle polarity");
                    for (k=0;k<8;k=k+1) begin
                        if (i[1]^i[0]) @(negedge out[2]);
                        else @(posedge out[2]);
                        if (select_n) fail("SPI CS");
                        captured={captured[6:0],out[1]};
                    end
                    @(posedge select_n);
                    if (out[2]!==i[1] || captured!==8'h53) fail("SPI phase/byte");
                end
            join
            result(0,12,1,1,0,1,{8'h53,120'd0});
            release_slot(0,12);
        end
        $display("PASS four SPI modes with CS and synchronized loopback");
        setup(0,40,8,31,15,32,1000,1);
        fork
            submit(0,13,1,1,0,0,1);
            begin
                @(negedge out[1]); #200; ready=1;
                @(posedge out[1]); #220; ready=0;
                @(negedge out[1]);
            end
        join
        result(0,13,1,1,0,1,0);
        release_slot(0,13);
        setup(0,52,8,31,15,32,0,1);
        submit(0,14,2,1,0,{16'hfb08,112'd0},1);
        result(0,14,1,1,0,2,{16'h0507,112'd0});
        release_slot(0,14);
        setup(0,80,8,31,15,32,0,1);
        submit(0,15,1,1,0,0,1);
        result(0,15,7,0,1,1,0);
        release_slot(0,15);
        setup(0,84,8,31,15,32,0,1);
        submit(0,16,1,1,0,0,1);
        result(0,16,7,0,1,1,0);
        release_slot(0,16);
        setup(0,92,8,31,15,32,0,1);
        submit(0,17,1,1,0,0,1);
        result(0,17,1,1,0,1,0);
        release_slot(0,17);
        // Lane 1 leaves group A before SYNC. Its new job B must never
        // satisfy lane 0's outstanding rendezvous in group A.
        setup(0,4,8,12,31,66,0,1);
        setup(1,6,9,31,31,66,0,1);
        submit(14,18,2,3,1,{16'hd2a3,112'd0},1);
        result(0,18,5,2,0,0,0);
        setup(1,4,9,31,31,66,0,1);
        submit(1,19,1,2,0,{8'h57,120'd0},1);
        result(1,19,1,2,0,1,{8'h57,120'd0});
        result(0,18,5,2,0,0,0);
        send(2,20,16'h0f0c,1,0,0,{8'ha5,120'd0},1);
        result(0,18,7,2,1,2,{16'hd2a3,112'd0});
        release_slot(0,18);
        release_slot(1,19);
        $display("PASS SYNC isolation across slot and lane reuse");
        $display("PASS: protocols %0d SPI transactions including handshake, ALU and traps",checks);
        $finish;
    end
endmodule
`default_nettype wire
