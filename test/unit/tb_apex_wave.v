`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

module tb_apex_wave;
    reg clk, reset, issue;
    reg [`APEX_INST_BITS-1:0] ir;
    reg [15:0] value, period, high0, high1, timeout;
    reg [3:0] samples;

    wire [1:0] drive, oe;
    wire busy, error, received;
    wire [7:0] result;

    apex_wave dut (
        .clk(clk), .reset(reset), .issue(issue),
        .ir(ir), .value(value), .period(period),
        .high0(high0), .high1(high1), .timeout(timeout),
        .samples(samples),
        .drive(drive), .oe(oe), .busy(busy),
        .error(error), .received(received), .result(result)
    );

    always #5 clk = ~clk;
    integer checks, b;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_wave at %0t: %0s", $time, msg);
            $finish;
        end
    endtask

    task pulse_issue;
        input [`APEX_INST_BITS-1:0] t_ir;
        input [15:0] t_val;
        begin
            @(negedge clk);
            ir = t_ir; value = t_val; issue = 1'b1;
            @(posedge clk); #1;
            issue = 1'b0;
        end
    endtask

    reg [9:0] uart_cap;
    reg [7:0] spi_miso_word;
    initial begin
        checks = 0; clk = 0; reset = 1; issue = 0;
        ir = 0; value = 0; period = 16'd10; high0 = 16'd3; high1 = 16'd7;
        timeout = 16'd20; samples = 4'b1111;

        @(negedge clk); #20;
        reset = 0;

        // 1. Direct PIN LOW/HIGH/FLOAT/DRAIN and ODBIT dynamic OE toggling
        pulse_issue({`APEX_OP_PIN, `APEX_PIN_HIGH, 2'd0, `APEX_ROLE_DATA, 4'd0}, 16'd0);
        if (drive[0] !== 1'b1 || oe[0] !== 1'b1 || busy) fail("PIN HIGH DATA");
        pulse_issue({`APEX_OP_PIN, `APEX_PIN_FLOAT, 2'd0, `APEX_ROLE_DATA, 4'd0}, 16'd0);
        if (oe[0] !== 1'b0) fail("PIN FLOAT DATA");
        pulse_issue(`APEX_INST_ODBIT, 16'h0000); // MSB==0 -> drive=0, oe=1
        if (drive[0] !== 1'b0 || oe[0] !== 1'b1) fail("ODBIT 0");
        pulse_issue(`APEX_INST_ODBIT, 16'h0080); // MSB==1 -> oe=0
        if (oe[0] !== 1'b0) fail("ODBIT 1");
        checks = checks + 1;

        // 2. DELAY exact cycle count
        pulse_issue({`APEX_OP_DELAY, 12'd5}, 16'd0);
        if (!busy) fail("DELAY should be busy");
        repeat (4) @(posedge clk);
        #1; if (!busy) fail("DELAY finished too early");
        @(posedge clk); #1;
        if (busy) fail("DELAY did not finish on cycle 5");
        checks = checks + 1;

        // 3. WAIT0 timeout & success
        samples = 4'b1111; timeout = 16'd4;
        pulse_issue({`APEX_OP_PIN, `APEX_PIN_WAIT0, 2'd0, `APEX_ROLE_SENSE, 4'd0}, 16'd0);
        repeat (4) @(posedge clk);
        #1;
        if (busy || !error) fail("WAIT0 timeout");
        samples = 4'b1011; // sense bit 2 == 0
        pulse_issue({`APEX_OP_PIN, `APEX_PIN_WAIT0, 2'd0, `APEX_ROLE_SENSE, 4'd0}, 16'd0);
        @(posedge clk); #1;
        if (busy || error) fail("WAIT0 immediate match");
        checks = checks + 1;

        // 4. UART TX 8N1 (0x53)
        period = 16'd10;
        pulse_issue({`APEX_OP_WAVE, `APEX_WAVE_UART, 8'd0}, 16'h0053);
        for (b = 0; b < 10; b = b + 1) begin
            repeat (5) @(posedge clk);
            uart_cap[b] = drive[0];
            repeat (5) @(posedge clk);
        end
        #1;
        if (uart_cap !== {1'b1, 8'h53, 1'b0} || busy) fail("UART 8N1 frame");
        checks = checks + 1;

        // 5. SPI Mode 0 full-duplex transfer (TX=0xA5, RX=0x3C)
        spi_miso_word = 8'h3C;
        samples[2] = spi_miso_word[7];
        pulse_issue({`APEX_OP_WAVE, `APEX_WAVE_SPI0, 8'd0}, 16'h00A5);
        for (b = 7; b >= 0; b = b - 1) begin
            samples[2] = spi_miso_word[b];
            @(posedge drive[1]);
            if (drive[0] !== (8'hA5 >> b & 1'b1)) fail("SPI0 MOSI");
            @(negedge drive[1]);
        end
        #1;
        if (!received || result !== 8'h3C) fail("SPI0 RX");
        @(posedge clk); #1;
        if (busy) fail("SPI0 idle");
        checks = checks + 1;

        // 6. UART RX valid byte (0xD2)
        samples[2] = 1'b1; period = 16'd10; timeout = 16'd50;
        pulse_issue({`APEX_OP_WAVE, `APEX_WAVE_RX, 8'd0}, 16'd0);
        repeat (3) @(posedge clk);
        samples[2] = 1'b0; // start bit
        for (b = 0; b < 8; b = b + 1) begin
            repeat (10) @(posedge clk);
            samples[2] = (8'hD2 >> b) & 1'b1;
        end
        repeat (10) @(posedge clk);
        samples[2] = 1'b1; // stop bit
        while (busy && !received) @(negedge clk);
        #1;
        if (!received || error || result !== 8'hD2) fail("UART RX byte");
        checks = checks + 1;

        $display("PASS: tb_apex_wave (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
