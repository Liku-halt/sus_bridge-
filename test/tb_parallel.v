`timescale 1ns/1ps
`default_nettype none
module tb_parallel;
    reg clk, rst_n, ena, cs_n, sck, mosi, go, slave_data, stretch, spi_in;
    wire [7:0] out, pad_out, oe;
    wire [7:0] resolved = (pad_out & oe | ~oe) & {6'h3f,~stretch,~slave_data};
    wire sda=resolved[0], scl=resolved[1], select_n=resolved[2], miso=out[0];
    tt_um_apex dut(.clk(clk),.rst_n(rst_n),.ena(ena),
        .ui_in({go,2'b00,spi_in,1'b0,cs_n,mosi,sck}),
        .uo_out(out),.uio_in(resolved),.uio_out(pad_out),.uio_oe(oe));
    always #5 clk=~clk;
    integer checks, half, all_running, all_timed;
    initial if ($test$plusargs("vcd")) begin
        $dumpfile("build/parallel.vcd");
        $dumpvars(0, cs_n, sck, mosi, miso, go, out, oe, sda, scl, select_n,
                  spi_in, dut.core.running, dut.core.timed, dut.core.used);
    end
    reg [207:0] rx;
    reg [15:0] image [0:127];
    reg [127:0] block_data;
    initial begin #40000000; fail("parallel timeout"); end
    `include "test/system_host.vh"
    always @(negedge clk) if (rst_n && ena) begin
        if ((oe & pad_out) != 0 || oe[7:3]!=0) fail("illegal open drain or spare output");
        if (go && dut.core.running==31) begin
            all_running=all_running+1;
            if (dut.core.timed==31) all_timed=all_timed+1;
        end
    end
    task start_edge;
        begin
            @(negedge sda);
            if (scl!==1) fail("missing START");
            @(negedge scl);
        end
    endtask
    task stop_edge;
        begin
            @(posedge scl);
            if (sda!==0) fail("bad STOP setup");
            @(posedge sda);
            if (scl!==1) fail("bad STOP");
        end
    endtask
    task accept_byte;
        input [7:0] expected;
        input nack, hold;
        integer j;
        reg [7:0] seen;
        begin
            for (j=7;j>=0;j=j-1) begin
                @(posedge scl); seen[j]=sda;
                @(negedge scl);
            end
            if (seen!==expected) fail("sensor byte");
            #30; slave_data=!nack;
            if (hold) begin
                stretch=1;
                repeat (600) @(negedge clk);
                if (oe[1]!==0 || scl!==0) fail("stretch ignored");
                stretch=0;
                #1;
            end else @(posedge scl);
            if (sda!==nack) fail("controller did not release SDA");
            @(negedge scl); #30; slave_data=0;
        end
    endtask
    task transmit_byte;
        input [7:0] value;
        input last;
        integer j;
        begin
            for (j=7;j>=0;j=j-1) begin
                #30; slave_data=!value[j];
                @(posedge scl);
                if (oe[0]!==0) fail("SDA contention");
                @(negedge scl);
            end
            #30; slave_data=0;
            @(posedge scl);
            if (sda!==last) fail("bad controller ACK or final NACK");
            @(negedge scl);
        end
    endtask
    localparam [127:0] LARGE=128'h12345678_90abcdef_01020304_fedcba98;
    localparam [31:0] TX=32'h9643e50a, RX=32'hcbd15a73;
    integer i, bitno;
    task check_manchester;
        integer j,n;
        reg [127:0] decoded;
        begin
            // First bit of each byte may equal idle. Use the phase FSM
            // launch to locate the byte, then check both halves on the pad.
            for (j=0;j<16;j=j+1) begin
                @(posedge dut.core.timed[4]);
                @(posedge clk);
                for (n=0;n<8;n=n+1) begin
                    #330; decoded[127-8*j-n]=out[5];
                    #660;
                    if (out[5]!==!decoded[127-8*j-n]) fail("Manchester missing edge");
                    #330;
                end
            end
            if (decoded!==LARGE) fail("Manchester payload");
            $display("scalar G12: Manchester %h",decoded);
        end
    endtask
    initial begin
        checks=0; half=83; clk=0; rst_n=0; ena=1; cs_n=1; sck=0; mosi=0;
        go=0; slave_data=0; stretch=0; spi_in=0; all_running=0; all_timed=0;
        $readmemh("build/parallel.hex",image);
        #100; rst_n=1; #150;
        upload;
        setup(0,0,8,31,31,573,0,1);
        setup(1,0,9,31,31,6875,0,1);
        setup(2,8,10,11,16,66,0,1);
        setup(3,36,0,1,31,660,0,1);
        setup(4,20,12,31,31,132,0,1);
        for (i=0;i<5;i=i+1)
            send(2,8'hf0+i,16'h300c+256*i,2,0,0,
                 {(i==2 ? 8'd2 : 8'd31),8'd19,112'd0},1);
        submit(14,8'h31,4,3,1,{32'h41424344,96'd0},1);
        submit(2,8'h32,4,4,0,{TX,96'd0},1);
        submit(3,8'h33,2,8,0,0,1);
        submit(15,8'h34,16,0,0,LARGE,1);
        send(6,0,16'h0f00,16,0,0,0,1);
        if (rx[143:128]!==16'h1f1f || rx[111:104]!==15) fail("five ready contexts");
        $display("armed: busy=1f timed=1f slots=0f, raising G19");
        fork
            begin #123; go=1; end
            begin
                uart_check(1,573,8'h41); uart_check(1,573,8'h43);
                $display("lane 0 G8: UART 41 43");
            end
            begin
                uart_check(2,6875,8'h42); uart_check(2,6875,8'h44);
                $display("lane 1 G9: UART 42 44");
            end
            begin
                @(negedge select_n);
                for (bitno=31;bitno>=0;bitno=bitno-1) begin
                    spi_in=RX[bitno];
                    @(posedge out[4]);
                    if (select_n || out[3]!==TX[bitno]) fail("SPI output or CS");
                    @(negedge out[4]);
                end
                @(posedge select_n);
                $display("lane 2 G10/G11/G16/G2: SPI TX %h RX %h",TX,RX);
            end
            begin
                start_edge;
                accept_byte(8'h90,0,1);
                accept_byte(8'h0f,0,0);
                start_edge;
                accept_byte(8'h91,0,0);
                transmit_byte(8'hca,0);
                transmit_byte(8'hfe,1);
                stop_edge;
                $display("lane 3 G0/G1: I2C 48 reg 0f repeated START ca fe STOP");
            end
            check_manchester;
            begin
                repeat (200) @(posedge clk);
                send(6,0,16'h0f00,16,0,0,0,1);
                if (rx[143:136]!==8'h1f) fail("concurrent SPI host snapshot");
            end
        join
        if (all_running<1000 || all_timed<1000) fail("insufficient measured overlap");
        // UART checker samples mid-stop. Completion follows the full stop bit.
        repeat (3500) @(posedge clk);
        result(0,8'h31,1,3,0,4,{32'h41424344,96'd0});
        result(1,8'h32,1,4,0,4,{RX,96'd0});
        result(2,8'h33,1,8,0,2,{16'hcafe,112'd0});
        result(3,8'h34,1,16,0,16,LARGE);
        send(1,1,16'h0f10,4,0,0,0,1);
        if (rx[143:112]!==32'h78563412) fail("scalar pack");
        $display("overlap: %0d all running, %0d all local engines busy",all_running,all_timed);
        release_slot(2,8'h33);
        fork
            submit(3,8'h35,2,8,0,0,1);
            begin start_edge; accept_byte(8'h90,1,0); stop_edge; end
        join
        result(2,8'h35,7,0,8,2,0);
        if (rx[151:144]!==8'h21) fail("NACK failure code");
        $display("PASS: parallel %0d SPI transactions, independent payloads, stretch and NACK",checks);
        $finish;
    end
endmodule
`default_nettype wire
