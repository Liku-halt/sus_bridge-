`timescale 1ns/1ps
`default_nettype none
module tb_apex_system;
    reg clk, rst_n, ena, cs_n, sck, mosi;
    reg [4:0] ext;
    wire [7:0] out, pad_out, oe;
    wire [7:0] pad_in = pad_out & oe | ~oe; // modeled pull-ups
    wire miso=out[0];
    // Loop G10 (SPI MOSI) back into G16 (sample input).
    tt_um_apex dut(.clk(clk),.rst_n(rst_n),.ena(ena),
        .ui_in({ext[4:2],out[3],ext[0],cs_n,mosi,sck}),
        .uo_out(out),.uio_in(pad_in),.uio_out(pad_out),.uio_oe(oe));
    always #5 clk=~clk;
    initial begin #50000000; fail("timeout"); end
    integer checks, half, i, k;
    reg [207:0] rx;
    reg [15:0] image [0:127];
    reg [127:0] block_data;
    reg [7:0] t;
    `include "test/system_host.vh"
    integer rises, low_ticks, monitor_ticks;
    reg [7:0] observed;
    always @(posedge out[4]) if (rst_n) begin
        rises=rises+1;
        observed={observed[6:0],out[3]};
    end
    always @(negedge clk) if (rst_n && ena) begin
        if (oe[0]) begin
            if (pad_out[0]!==0) fail("open drain driven high");
            low_ticks=low_ticks+1;
        end
        if (out[5]) monitor_ticks=monitor_ticks+1;
        if (dut.loader_valid && dut.core_valid) fail("two reply owners");
        if (oe[7:1]!==0) fail("unexpected pin enable");
    end
    integer b, pulse_start;
    reg [15:0] pattern;
    initial begin
        checks=0; half=83; clk=0; rst_n=0; ena=1; cs_n=1;
        mosi=0; sck=0; ext=0; rises=0; low_ticks=0; monitor_ticks=0;
        pattern=16'ha53c;
        $readmemh("build/bridge.hex",image);
        #100; rst_n=1; #150;
        submit(0,1,1,1,0,0,6);
        upload;
        // Test all four slots, duplicate tags, no credits, release and reuse.
        for (i=0;i<4;i=i+1) begin
            submit(i,i+1,2,1<<i,0,{16'h1020,112'd0},1);
            if (rx[191:184]!==i || rx[183:176]!==3-i) fail("slot allocation");
        end
        submit(0,7,1,1,0,0,5);
        for (i=0;i<4;i=i+1) begin
            result(i,i+1,1,1<<i,0,2,{16'hefdf,112'd0});
            release_slot(i,i+1);
        end
        submit(14,9,3,3,1,0,4);
        submit(14,9,4,0,0,0,4);
        submit(14,9,4,5,1,{32'h01234567,96'd0},1);
        submit(1,9,1,2,0,0,5);
        result(0,9,1,5,0,4,{32'hfedcba98,96'd0});
        release_slot(0,9);
        $display("PASS packet admission, masks, stripes, credits and atomic results");

        // Lane 3 sleeps. Scalar CALL/RET, independent PCs and IRQ still progress.
        setup(3,32,13,31,15,20,0,1);
        submit(3,10,1,8,0,0,1);
        result(0,10,5,0,0,0,0);
        send(4,10,16'h5000,0,0,0,0,5);
        setup(3,0,31,31,31,10,0,5);
        setup(2,0,13,31,31,10,0,1);
        submit(2,11,1,4,0,0,5);
        send(2,1,16'h0f04,3,0,0,{24'h0d0004,104'd0},5);
        send(2,1,16'h0f04,3,0,0,{24'h0e0004,104'd0},1);
        setup(4,8,31,31,31,20,0,1);
        submit(15,11,1,0,0,0,1);
        result(1,11,1,16,0,1,0);
        send(1,1,16'h0f10,4,0,0,0,1);
        if (rx[143:112]!==32'h03001000) fail("scalar 32-bit CALL");
        release_slot(1,11);
        send(6,1,16'h0f00,16,0,0,0,1);
        if (rx[143:128]!==16'h0808) fail("snapshot running and timed");
        // Stage a different image while the sensor context sleeps.
        send(2,2,16'h1100,2,0,0,0,1);
        send(5,2,16'h1000,2,0,0,{16'h0100,112'd0},5);
        ext[0]=1;
        result(0,10,1,8,0,1,0);
        if (out[7]!==1) fail("IRQ not asserted");
        release_slot(0,10);
        send(2,3,16'h0f08,2,0,0,{16'h0004,112'd0},1);
        if (out[7]!==0) fail("IRQ not cleared");
        $display("PASS independent wait, scalar, pin conflict, snapshot, live upload and IRQ");

        setup(0,16,8,31,31,40,0,1);
        setup(1,16,9,31,31,80,0,1);
        fork
            submit(14,12,4,3,1,{32'h5342a77e,96'd0},1);
            begin uart_check(1,40,8'h53); uart_check(1,40,8'ha7); end
            begin uart_check(2,80,8'h42); uart_check(2,80,8'h7e); end
        join
        result(0,12,1,3,0,4,{32'h5342a77e,96'd0});
        release_slot(0,12);
        submit(14,13,1,3,0,{8'hb1,120'd0},1);
        result(0,13,1,3,0,1,{8'hb1,120'd0});
        release_slot(0,13);
        setup(2,24,10,11,16,32,0,1);
        submit(2,14,1,4,0,{8'h96,120'd0},1);
        result(0,14,1,4,0,1,{8'h96,120'd0});
        if (rises!=8 || observed!==8'h96) fail("SPI pin trace");
        release_slot(0,14);
        $display("PASS simultaneous UART TX, broadcast and SPI exchange");

        setup(4,40,31,31,31,20,0,1);
        submit(15,15,1,0,0,0,1);
        if (monitor_ticks!=24) fail("MONITOR duration");
        release_slot(0,15);
        setup(4,48,8,31,31,16,0,1);
        fork
            submit(15,16,2,0,0,{pattern,112'd0},1);
            begin
                for (b=15;b>=0;b=b-1) begin
                    @(posedge out[1]);
                    if (b!=15 && $time-pulse_start!=160) fail("pulse interval");
                    pulse_start=$time;
                    @(negedge out[1]);
                    if ($time-pulse_start!=(pattern[b] ? 120 : 60)) fail("pulse width");
                end
            end
        join
        release_slot(0,16);
        setup(4,56,31,31,31,20,0,1);
        fork
            submit(15,17,1,0,0,{8'h52,120'd0},1);
            uart_check(1,40,8'h53);
        join
        result(0,17,1,1,0,1,{8'h53,120'd0});
        release_slot(0,17);
        $display("PASS MONITOR, 16-bit timed pulses and scalar-to-lane forwarding");

        setup(2,64,0,31,31,20,50,1);
        submit(2,18,1,4,0,0,1);
        result(0,18,1,4,0,1,{8'h01,120'd0});
        if (low_ticks<32 || oe[0]!==0) fail("I2C style release");
        release_slot(0,18);
        setup(2,72,31,31,31,20,0,1);
        submit(2,19,1,4,0,0,1);
        result(0,19,7,0,4,1,0);
        if (rx[151:144]!==8'hfd) fail("invalid instruction or pin trap");
        release_slot(0,19);
        ext[0]=0;
        setup(2,32,31,31,15,40,16,1);
        submit(2,20,1,4,0,0,1);
        result(0,20,7,0,4,1,0);
        if (rx[151:144]!==8'h42) fail("WAIT timeout recovery");
        release_slot(0,20);
        setup(2,80,31,31,15,40,10000,1);
        ext[0]=1;
        t=8'had;
        fork
            submit(2,21,1,4,0,0,1);
            begin
                wait (dut.core.timed[2]);
                #201; ext[0]=0;
                for (b=0;b<8;b=b+1) begin #400; ext[0]=t[b]; end
                #400; ext[0]=1;
            end
        join
        result(0,21,1,4,0,1,{8'had,120'd0});
        release_slot(0,21);
        setup(2,96,31,31,31,20,0,1);
        submit(2,22,1,4,0,0,1);
        result(0,22,1,4,0,1,{8'h08,120'd0});
        release_slot(0,22);
        setup(2,112,31,31,31,20,0,1);
        submit(2,23,1,4,0,0,1);
        result(0,23,1,4,0,1,0);
        release_slot(0,23);
        setup(2,88,31,31,15,20,0,1);
        submit(2,24,1,4,0,0,1);
        send(2,4,16'h0f0c,1,0,0,{8'ha5,120'd0},1);
        result(0,24,7,0,4,1,0);
        if (rx[151:144]!==8'hfe) fail("abort status");
        release_slot(0,24);
        send(5,2,16'h1000,2,0,0,{16'h0100,112'd0},1);
        submit(2,25,1,4,0,0,1);
        result(0,25,7,0,4,1,0);
        if (rx[151:144]!==8'hfc) fail("out-of-image trap");
        ena=0; #50;
        if (out!==0 || pad_out!==0 || oe!==0) fail("unsafe disable");
        ena=1; #200;
        submit(2,26,1,4,0,0,6);
        $display("PASS: system %0d SPI transactions including RX, faults, WAIT, restart and abort",checks);
        $finish;
    end
endmodule
`default_nettype wire
