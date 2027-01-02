`timescale 1ns/1ps
`default_nettype none
module tb_examples;
    reg clk, rst_n, ena, cs_n, sck, mosi;
    reg g15_in, spi_in, go;
    reg slave_data, stretch;
    wire [7:0] out, pad_out, oe;
    wire [7:0] resolved = (pad_out & oe | ~oe) & {6'h3F, ~stretch, ~slave_data};
    wire sda = resolved[0], scl = resolved[1], select_n = resolved[2];
    wire miso = out[0];

    tt_um_apex dut(
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .ui_in({go, 2'b00, spi_in, g15_in, cs_n, mosi, sck}),
        .uo_out(out), .uio_in(resolved), .uio_out(pad_out), .uio_oe(oe)
    );

    always #5 clk = ~clk;
    initial begin #60000000; fail("tb_examples global timeout"); end

    integer checks, half, i, b, bitno, all_running, all_timed;
    reg overlap_enable;
    reg [207:0] rx;
    reg [15:0] image [0:127];
    reg [127:0] block_data;

    `include "test/system_host.vh"

    always @(negedge clk) if (rst_n && ena) begin
        if (overlap_enable && go && dut.core.running == 5'd31) begin
            all_running = all_running + 1;
            if (dut.core.timed == 5'd31)
                all_timed = all_timed + 1;
        end
    end

    task reset_dut;
        begin
            overlap_enable = 1'b0;
            rst_n = 1'b0; ena = 1'b1; cs_n = 1'b1; sck = 1'b0; mosi = 1'b0;
            g15_in = 1'b1; spi_in = 1'b0; go = 1'b0;
            slave_data = 1'b0; stretch = 1'b0;
            #100; rst_n = 1'b1; #150;
        end
    endtask

    // Variable-length SPI program upload & ACTIVATE for staged_bytes == 2*words_count
    task upload_prog;
        input integer words_count;
        input [7:0] entry;
        integer w, n, chunk_words;
        reg [7:0] chunk_bytes;
        begin
            w = 0;
            while (w < words_count) begin
                chunk_words = (words_count - w >= 8) ? 8 : (words_count - w);
                chunk_bytes = chunk_words[6:0] * 2;
                block_data = 128'd0;
                for (n = 0; n < chunk_words; n = n + 1)
                    block_data[127 - 16*n -: 16] = {image[w+n][7:0], image[w+n][15:8]};
                send(8'd2, 8'h80 + w[7:0], 16'h1100 + w[15:0]*2, chunk_bytes, 8'd0, 8'd0, block_data, 8'd1);
                w = w + chunk_words;
            end
            send(8'd5, 8'h11, 16'h1000, 8'd2, 8'd0, 8'd0, {words_count[7:0], entry, 112'd0}, 8'd1);
        end
    endtask

    task setup_ext;
        input [7:0] who, cs_p, go_p, status;
        begin
            send(8'd2, 8'hE2, 16'h300C + who * 16'h0100, 8'd2, 8'd0, 8'd0,
                 {cs_p, go_p, 112'd0}, status);
        end
    endtask

    // I2C bus monitor helpers
    task start_edge;
        begin
            @(negedge sda);
            if (scl !== 1'b1) fail("I2C missing START");
            @(negedge scl);
        end
    endtask

    task stop_edge;
        begin
            @(posedge scl);
            if (sda !== 1'b0) fail("I2C bad STOP setup");
            @(posedge sda);
            if (scl !== 1'b1) fail("I2C bad STOP");
        end
    endtask

    task accept_byte;
        input [7:0] expected;
        input nack, hold;
        integer j;
        reg [7:0] seen;
        begin
            for (j = 7; j >= 0; j = j - 1) begin
                @(posedge scl); seen[j] = sda;
                @(negedge scl);
            end
            if (seen !== expected) begin
                $display("I2C expected %h saw %h", expected, seen);
                fail("I2C sensor byte");
            end
            #30; slave_data = !nack;
            if (hold) begin
                stretch = 1'b1;
                repeat (600) @(negedge clk);
                if (oe[1] !== 1'b0 || scl !== 1'b0) fail("I2C stretch ignored");
                stretch = 1'b0;
                #1;
            end else begin
                @(posedge scl);
            end
            if (sda !== nack) fail("I2C controller did not release SDA");
            @(negedge scl); #30; slave_data = 1'b0;
        end
    endtask

    task transmit_byte;
        input [7:0] value;
        input last;
        integer j;
        begin
            for (j = 7; j >= 0; j = j - 1) begin
                #30; slave_data = !value[j];
                @(posedge scl);
                if (oe[0] !== 1'b0) fail("I2C SDA contention");
                @(negedge scl);
            end
            #30; slave_data = 1'b0;
            @(posedge scl);
            if (sda !== last) fail("I2C bad controller ACK or final NACK");
            @(negedge scl);
        end
    endtask

    task pulses_check;
        input integer ticks, short_high, long_high, bits;
        input [15:0] frame_data;
        integer n, start_t;
        begin
            for (n = bits - 1; n >= 0; n = n - 1) begin
                @(posedge out[1]);
                if (n != bits - 1 && ($time - start_t) !== ticks * 10) fail("DShot period");
                start_t = $time;
                @(negedge out[1]);
                if (($time - start_t) !== 10 * (frame_data[n] ? long_high : short_high))
                    fail("DShot pulse width");
            end
        end
    endtask

    task check_manchester_128;
        input integer ctx_idx;
        input [127:0] expected;
        input integer num_bytes;
        integer j, n;
        reg [127:0] decoded;
        begin
            decoded = 128'd0;
            for (j = 0; j < num_bytes; j = j + 1) begin
                @(posedge dut.core.timed[ctx_idx]);
                @(posedge clk);
                for (n = 0; n < 8; n = n + 1) begin
                    #330; decoded[127 - 8*j - n] = out[5];
                    #660;
                    if (out[5] !== !decoded[127 - 8*j - n]) fail("Manchester missing edge");
                    #330;
                end
            end
            if (decoded !== expected) begin
                $display("Manchester got=%h exp=%h", decoded, expected);
                fail("Manchester payload mismatch");
            end
        end
    endtask

    task send_uart_g15;
        input [7:0] val;
        input integer bit_clocks;
        integer k;
        begin
            g15_in = 1'b0; // start bit
            #(bit_clocks * 10);
            for (k = 0; k < 8; k = k + 1) begin
                g15_in = val[k];
                #(bit_clocks * 10);
            end
            g15_in = 1'b1; // stop bit + inter-byte margin
            #(bit_clocks * 20);
        end
    endtask

    localparam [127:0] LARGE = 128'h12345678_90abcdef_01020304_fedcba98;
    localparam [31:0]  SPI_TX = 32'h9643E50A, SPI_RX = 32'hCBD15A73;

    initial begin
        checks = 0; half = 83; clk = 0;

        // ====================================================================
        // Example 01: 01_uart_packet_tx (8 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/01_uart_packet_tx.hex", image, 0, 7);
        upload_prog(8, 8'd0);
        setup(8'd0, 8'd0, 8'd8, 8'd31, 8'd31, 16'd573, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h11, 8'd3, 8'd1, 8'd0, {24'h55A37E, 104'd0}, 8'd1);
            begin
                uart_check(1, 573, 8'h55);
                uart_check(1, 573, 8'hA3);
                uart_check(1, 573, 8'h7E);
            end
        join
        repeat (700) @(posedge clk); // finish stop bit
        result(8'd0, 8'h11, 8'd1, 8'd1, 8'd0, 8'd3, {24'h55A37E, 104'd0});
        release_slot(8'd0, 8'h11);
        send(8'd6, 8'h12, 16'h0F00, 8'd16, 8'd0, 8'd0, 128'd0, 8'd1);
        if ((rx[119:112] & 8'h04) !== 8'h04) fail("01 UART done event 10 missing");
        $display("PASS: 01_uart_packet_tx (8 words, UART 55 A3 7E on G8, evt 10)");

        // ====================================================================
        // Example 02: 02_spi_full_duplex (11 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/02_spi_full_duplex.hex", image, 0, 10);
        upload_prog(11, 8'd0);
        setup(8'd0, 8'd0, 8'd10, 8'd11, 8'd16, 16'd32, 16'd0, 8'd1);
        setup_ext(8'd0, 8'd2, 8'd31, 8'd1);
        fork
            submit(8'd0, 8'h21, 8'd4, 8'd1, 8'd0, {SPI_TX, 96'd0}, 8'd1);
            begin
                @(negedge select_n);
                if (oe[2] !== 1'b1 || out[4] !== 1'b0) fail("02 SPI CS or CPOL0");
                for (bitno = 31; bitno >= 0; bitno = bitno - 1) begin
                    spi_in = SPI_RX[bitno];
                    @(posedge out[4]);
                    if (select_n !== 1'b0 || out[3] !== SPI_TX[bitno]) fail("02 SPI MOSI/CS");
                    @(negedge out[4]);
                end
                @(posedge select_n);
                if (oe[2] !== 1'b0) fail("02 SPI CS not released");
            end
        join
        result(8'd0, 8'h21, 8'd1, 8'd1, 8'd0, 8'd4, {SPI_RX, 96'd0});
        release_slot(8'd0, 8'h21);
        $display("PASS: 02_spi_full_duplex (11 words, TX %h RX %h, CS G2)", SPI_TX, SPI_RX);

        // ====================================================================
        // Example 03: 03_i2c_sensor_read (86 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/03_i2c_sensor_read.hex", image, 0, 85);
        upload_prog(86, 8'd0);
        setup(8'd0, 8'd0, 8'd0, 8'd1, 8'd31, 16'd660, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h31, 8'd2, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                start_edge;
                accept_byte(8'h90, 1'b0, 1'b1);
                accept_byte(8'h0F, 1'b0, 1'b0);
                start_edge;
                accept_byte(8'h91, 1'b0, 1'b0);
                transmit_byte(8'hCA, 1'b0);
                transmit_byte(8'hFE, 1'b1);
                stop_edge;
            end
        join
        result(8'd0, 8'h31, 8'd1, 8'd1, 8'd0, 8'd2, {16'hCAFE, 112'd0});
        release_slot(8'd0, 8'h31);
        // NACK -> FAIL 0x21
        fork
            submit(8'd0, 8'h32, 8'd2, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                start_edge;
                accept_byte(8'h90, 1'b1, 1'b0);
                stop_edge;
            end
        join
        result(8'd0, 8'h32, 8'd7, 8'd0, 8'd1, 8'd2, 128'd0);
        if (rx[151:144] !== 8'h21) fail("03 I2C NACK detail != 0x21");
        release_slot(8'd0, 8'h32);
        $display("PASS: 03_i2c_sensor_read (86 words, 0x48 reg 0x0F -> CA FE + stretch + NACK 0x21)");

        // ====================================================================
        // Example 04: 04_dshot_tx (6 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/04_dshot_tx.hex", image, 0, 5);
        upload_prog(6, 8'd0);
        // DShot150 (440/165/330)
        send(8'd2, 8'h40, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd0, 16'hB801, 16'hA500, 16'h4A01, 16'h0000, 32'd0}, 8'd1);
        fork
            submit(8'd0, 8'h41, 8'd2, 8'd1, 8'd0, {16'h0606, 112'd0}, 8'd1);
            pulses_check(440, 165, 330, 16, 16'h0606);
        join
        result(8'd0, 8'h41, 8'd1, 8'd1, 8'd0, 8'd2, {16'h0606, 112'd0});
        release_slot(8'd0, 8'h41);
        // DShot600 (110/41/83)
        send(8'd2, 8'h42, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd0, 16'h6E00, 16'h2900, 16'h5300, 16'h0000, 32'd0}, 8'd1);
        fork
            submit(8'd0, 8'h43, 8'd2, 8'd1, 8'd0, {16'hA53C, 112'd0}, 8'd1);
            pulses_check(110, 41, 83, 16, 16'hA53C);
        join
        result(8'd0, 8'h43, 8'd1, 8'd1, 8'd0, 8'd2, {16'hA53C, 112'd0});
        release_slot(8'd0, 8'h43);
        $display("PASS: 04_dshot_tx (6 words, DShot150 440/165/330 & DShot600 110/41/83)");

        // ====================================================================
        // Example 05: 05_manchester_tx (5 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/05_manchester_tx.hex", image, 0, 4);
        upload_prog(5, 8'd0);
        setup(8'd0, 8'd0, 8'd12, 8'd31, 8'd31, 16'd132, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h51, 8'd16, 8'd1, 8'd0, LARGE, 8'd1);
            check_manchester_128(0, LARGE, 16);
        join
        result(8'd0, 8'h51, 8'd1, 8'd1, 8'd0, 8'd16, LARGE);
        release_slot(8'd0, 8'h51);
        $display("PASS: 05_manchester_tx (5 words, G12 Manchester 16 bytes)");

        // ====================================================================
        // Example 06: 06_parallel_four_lanes_scalar (128 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/06_parallel_four_lanes_scalar.hex", image, 0, 127);
        upload_prog(128, 8'd0);
        setup(8'd0, 8'd0,  8'd8,  8'd31, 8'd31, 16'd573,  16'd0, 8'd1);
        setup(8'd1, 8'd0,  8'd9,  8'd31, 8'd31, 16'd6875, 16'd0, 8'd1);
        setup(8'd2, 8'd8,  8'd10, 8'd11, 8'd16, 16'd66,   16'd0, 8'd1);
        setup(8'd3, 8'd40, 8'd0,  8'd1,  8'd31, 16'd660,  16'd0, 8'd1);
        setup(8'd4, 8'd24, 8'd12, 8'd31, 8'd31, 16'd132,  16'd0, 8'd1);
        for (i = 0; i < 5; i = i + 1)
            setup_ext(i[7:0], (i == 2 ? 8'd2 : 8'd31), 8'd19, 8'd1);
        submit(8'd14, 8'h61, 8'd4,  8'd3, 8'd1, {32'h41424344, 96'd0}, 8'd1);
        submit(8'd2,  8'h62, 8'd4,  8'd4, 8'd0, {SPI_TX, 96'd0}, 8'd1);
        submit(8'd3,  8'h63, 8'd2,  8'd8, 8'd0, 128'd0, 8'd1);
        submit(8'd15, 8'h64, 8'd16, 8'd0, 8'd0, LARGE, 8'd1);
        send(8'd6, 8'h60, 16'h0F00, 8'd16, 8'd0, 8'd0, 128'd0, 8'd1);
        if (rx[143:128] !== 16'h1F1F || rx[111:104] !== 8'd15) fail("06 parallel armed snapshot");
        all_running = 0; all_timed = 0; overlap_enable = 1'b1;
        fork
            begin #123; go = 1'b1; end
            begin
                uart_check(1, 573, 8'h41);
                uart_check(1, 573, 8'h43);
            end
            begin
                uart_check(2, 6875, 8'h42);
                uart_check(2, 6875, 8'h44);
            end
            begin
                @(negedge select_n);
                for (bitno = 31; bitno >= 0; bitno = bitno - 1) begin
                    spi_in = SPI_RX[bitno];
                    @(posedge out[4]);
                    if (select_n !== 1'b0 || out[3] !== SPI_TX[bitno]) fail("06 SPI MOSI/CS");
                    @(negedge out[4]);
                end
                @(posedge select_n);
            end
            begin
                start_edge;
                accept_byte(8'h90, 1'b0, 1'b1);
                accept_byte(8'h0F, 1'b0, 1'b0);
                start_edge;
                accept_byte(8'h91, 1'b0, 1'b0);
                transmit_byte(8'hCA, 1'b0);
                transmit_byte(8'hFE, 1'b1);
                stop_edge;
            end
            check_manchester_128(4, LARGE, 16);
        join
        overlap_enable = 1'b0;
        if (all_running < 1000 || all_timed < 1000) fail("06 insufficient overlap");
        repeat (3500) @(posedge clk);
        result(8'd0, 8'h61, 8'd1, 8'd3,  8'd0, 8'd4,  {32'h41424344, 96'd0});
        result(8'd1, 8'h62, 8'd1, 8'd4,  8'd0, 8'd4,  {SPI_RX, 96'd0});
        result(8'd2, 8'h63, 8'd1, 8'd8,  8'd0, 8'd2,  {16'hCAFE, 112'd0});
        result(8'd3, 8'h64, 8'd1, 8'd16, 8'd0, 8'd16, LARGE);
        send(8'd1, 8'h65, 16'h0F10, 8'd4, 8'd0, 8'd0, 128'd0, 8'd1);
        if (rx[143:112] !== 32'h78563412) fail("06 scalar SCRATCH0 pack mismatch");
        release_slot(8'd0, 8'h61);
        release_slot(8'd1, 8'h62);
        release_slot(8'd2, 8'h63);
        release_slot(8'd3, 8'h64);
        $display("PASS: 06_parallel_four_lanes_scalar (128 words, overlap=%0d/%0d, SCRATCH0=78563412)",
                 all_running, all_timed);

        // ====================================================================
        // Example 07: 07_peripheral_forwarding (24 words)
        // ====================================================================
        reset_dut;
        $readmemh("build/examples/07_peripheral_forwarding.hex", image, 0, 23);
        upload_prog(24, 8'd0);
        setup(8'd4, 8'd0,  8'd31, 8'd31, 8'd15, 16'd40, 16'd10000, 8'd1);
        setup(8'd0, 8'd16, 8'd8,  8'd31, 8'd31, 16'd40, 16'd0,     8'd1);
        fork
            submit(8'd15, 8'h71, 8'd2, 8'd0, 8'd0, 128'd0, 8'd1);
            begin
                wait (dut.core.timed[4]);
                #150;
                send_uart_g15(8'h52, 40);
                send_uart_g15(8'hA0, 40);
            end
            begin
                uart_check(1, 40, 8'h53);
                uart_check(1, 40, 8'hA1);
            end
        join
        repeat (100) @(posedge clk);
        result(8'd0, 8'h71, 8'd1, 8'd1, 8'd0, 8'd2, {16'h53A1, 112'd0});
        release_slot(8'd0, 8'h71);
        send(8'd6, 8'h72, 16'h0F00, 8'd16, 8'd0, 8'd0, 128'd0, 8'd1);
        if ((rx[119:112] & 8'h04) !== 8'h04) fail("07 forwarding done event 10 missing");
        // Verify scalar RX timeout -> FAIL 0x31
        setup(8'd4, 8'd0, 8'd31, 8'd31, 8'd15, 16'd40, 16'd40, 8'd1);
        submit(8'd15, 8'h73, 8'd1, 8'd0, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h73, 8'd7, 8'd0, 8'd16, 8'd1, 128'd0);
        if (rx[151:144] !== 8'h31) fail("07 RX timeout detail != 0x31");
        release_slot(8'd0, 8'h73);
        $display("PASS: 07_peripheral_forwarding (24 words, RX 52/A0 -> +1 -> TX 53/A1 on G8 + RX timeout 0x31)");

        $display("PASS: tb_examples all 7 examples verified (%0d SPI transactions)", checks);
        $finish;
    end
endmodule
`default_nettype wire
