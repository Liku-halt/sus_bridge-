`timescale 1ns/1ps
`default_nettype none
module tb_directed_v3;
    reg clk, rst_n, ena, cs_n, sck, mosi;
    reg [4:0] ext_in;
    reg [7:0] pull_down;
    wire [7:0] out, pad_out, oe;
    wire [7:0] pad_in = (pad_out & oe | ~oe) & ~pull_down;
    wire miso = out[0];

    // G0..G7: uio[7:0] (bidir with modeled external pull-ups and optional pull_down)
    // G8..G14: uo_out[7:1] (dedicated outputs)
    // G15..G19: ui_in[7:3] = {ext_in[4:2], (ext_in[1] ? ext_in[1] : out[3]), ext_in[0]}
    // Wait: let's keep G15..G19 cleanly controlled, with optional SPI loopback via spi_loop_en.
    reg spi_loop_en;
    wire g16_in = spi_loop_en ? out[3] : ext_in[1];

    tt_um_apex dut(
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .ui_in({ext_in[4:2], g16_in, ext_in[0], cs_n, mosi, sck}),
        .uo_out(out), .uio_in(pad_in), .uio_out(pad_out), .uio_oe(oe)
    );

    always #5 clk = ~clk;
    initial begin #80000000; fail("directed_v3 global timeout"); end

    integer checks, half, i, b, t0, t1, w1, w20;
    reg [207:0] rx;
    reg [15:0] image [0:127];
    reg [127:0] block_data;
    reg [7:0] oe_hist;
    reg [7:0] expected_oe;

    `include "test/system_host.vh"

    // ------------------------------------------------------------------------
    // Instruction encoding helpers (Verilog-2005, matches apex_isa.json)
    // ------------------------------------------------------------------------
    localparam [15:0]
        I_HALT   = 16'h0000,
        I_NOP    = 16'h0001,
        I_RET    = 16'h0002,
        I_GET    = 16'h0003,
        I_PUT    = 16'h0004,
        I_NEXT   = 16'h0005,
        I_REWIND = 16'h0006,
        I_ID     = 16'h0007,
        I_LEN    = 16'h0008,
        I_PACK   = 16'h0009,
        I_CSLOW  = 16'h000A,
        I_CSHIGH = 16'h000B,
        I_ODBIT  = 16'h000C,
        I_INBIT  = 16'h000D;

    localparam [3:0]
        F_ADD = 4'd0, F_SUB = 4'd1, F_AND = 4'd2, F_OR = 4'd3,
        F_XOR = 4'd4, F_SHL = 4'd5, F_SHR = 4'd6, F_EQ = 4'd7;

    localparam [3:0]
        B_JMP = 4'd0, B_JZ = 4'd1, B_JNZ = 4'd2, B_MORE = 4'd3,
        B_END = 4'd4, B_JERR = 4'd5, B_CALL = 4'd6;

    localparam [3:0]
        P_LOW = 4'd0, P_HIGH = 4'd1, P_FLOAT = 4'd2, P_DRAIN = 4'd3,
        P_SAMPLE = 4'd4, P_WAIT0 = 4'd5, P_WAIT1 = 4'd6;

    localparam [1:0]
        R_DATA = 2'd0, R_SIDE = 2'd1, R_SENSE = 2'd2, R_GO = 2'd3;

    localparam [3:0]
        W_UART = 4'd0, W_SPI0 = 4'd1, W_PWM8 = 4'd2, W_RX = 4'd3,
        W_PWM16 = 4'd4, W_MANCH = 4'd5, W_PAIR = 4'd6;

    function [15:0] op_ldi;   input [11:0] imm; begin op_ldi = {4'h1, imm}; end endfunction
    function [15:0] op_alu;   input [3:0] f; input [7:0] imm; begin op_alu = {4'h2, f, imm}; end endfunction
    function [15:0] op_ld;    input [7:0] r; begin op_ld = {4'h3, 4'h0, r}; end endfunction
    function [15:0] op_st;    input [7:0] r; begin op_st = {4'h3, 4'h1, r}; end endfunction
    function [15:0] op_br;    input [3:0] c; input [6:0] tgt; begin op_br = {4'h4, c, 1'b0, tgt}; end endfunction
    function [15:0] op_pin;   input [3:0] f; input [1:0] r; begin op_pin = {4'h5, f, 2'b00, r, 4'h0}; end endfunction
    function [15:0] op_delay; input [11:0] t; begin op_delay = {4'h6, t}; end endfunction
    function [15:0] op_wave;  input [3:0] m; begin op_wave = {4'h7, m, 8'h00}; end endfunction
    function [15:0] op_sig;   input [3:0] b; begin op_sig = {4'h8, 4'h0, 4'h0, b}; end endfunction
    function [15:0] op_ack;   input [3:0] b; begin op_ack = {4'h8, 4'h1, 4'h0, b}; end endfunction
    function [15:0] op_mon;   input [3:0] p; input [7:0] s; begin op_mon = {4'h9, p, s}; end endfunction
    function [15:0] op_fwd;   input [3:0] m; begin op_fwd = {4'hA, 8'h00, m}; end endfunction
    function [15:0] op_count; input [7:0] c; begin op_count = {4'hB, 4'h0, c}; end endfunction
    function [15:0] op_loop;  input [6:0] t; begin op_loop = {4'hC, 5'h00, t}; end endfunction
    function [15:0] op_fail;  input [7:0] c; begin op_fail = {4'hD, 4'h0, c}; end endfunction

    task clear_image;
        integer idx;
        begin
            for (idx = 0; idx < 128; idx = idx + 1)
                image[idx] = I_HALT;
        end
    endtask

    task upload_n;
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
            send(8'd2, 8'he2, 16'h300C + who * 16'h0100, 8'd2, 8'd0, 8'd0,
                 {cs_p, go_p, 112'd0}, status);
        end
    endtask

    task check_scratch;
        input [1:0] reg_idx;
        input [31:0] expected;
        begin
            send(8'd1, 8'h70 + {6'd0, reg_idx}, 16'h0F10 + {12'd0, reg_idx, 2'd0}, 8'd4, 8'd0, 8'd0, 128'd0, 8'd1);
            if (rx[143:112] !== {expected[7:0], expected[15:8], expected[23:16], expected[31:24]}) begin
                $display("scratch[%0d] got=%h exp=%h", reg_idx,
                         {rx[119:112], rx[127:120], rx[135:128], rx[143:136]}, expected);
                fail("scratch value mismatch");
            end
        end
    endtask

    task expect_fault;
        input [7:0] who;
        input [7:0] tag_val;
        input [7:0] mask_val;
        input [7:0] exp_fault_vec;
        input [7:0] exp_detail;
        begin
            submit(who, tag_val, 8'd1, mask_val, 8'd0, {8'h5A, 120'd0}, 8'd1);
            result(8'd0, tag_val, 8'd7, 8'd0, exp_fault_vec, 8'd1, {8'h5A, 120'd0});
            if (rx[151:144] !== exp_detail) begin
                $display("expected detail %h got %h", exp_detail, rx[151:144]);
                fail("fault detail mismatch");
            end
            release_slot(8'd0, tag_val);
        end
    endtask

    task reset_all;
        begin
            rst_n = 0; ena = 1; cs_n = 1; sck = 0; mosi = 0;
            ext_in = 5'd0; pull_down = 8'd0; spi_loop_en = 1'b0;
            #100; rst_n = 1; #150;
        end
    endtask

    initial begin
        checks = 0; half = 83; clk = 0;
        reset_all;

        // ====================================================================
        // SECTION 1: Instruction Correctness (Scalar vs Lane, Shifts, Traps,
        //            ID/LEN/PACK, COUNT/LOOP, LD/ST)
        // ====================================================================
        clear_image;
        // 0..24: Scalar 32-bit ALU + LDI 0xFFF + SHL 31 / SHR 31 + EQ + PACK + ST
        image[0]  = op_ldi(12'hFFF);                 // ACC = 0x00000FFF
        image[1]  = op_st(8'd0);                     // scratch0 = 0x00000FFF
        image[2]  = op_alu(F_ADD, 8'd1);             // ACC = 0x00001000
        image[3]  = op_alu(F_SUB, 8'd2);             // ACC = 0x00000FFE
        image[4]  = op_alu(F_AND, 8'h0F);            // ACC = 0x0000000E
        image[5]  = op_alu(F_OR,  8'hF0);            // ACC = 0x000000FE
        image[6]  = op_alu(F_XOR, 8'h55);            // ACC = 0x000000AB
        image[7]  = op_alu(F_EQ,  8'hAB);            // ACC = 1
        image[8]  = op_alu(F_SHL, 8'd31);            // ACC = 0x80000000
        image[9]  = op_st(8'd1);                     // scratch1 = 0x80000000
        image[10] = op_alu(F_SHR, 8'd31);            // ACC = 1
        image[11] = op_alu(F_SUB, 8'd2);             // ACC = 0xFFFFFFFF
        image[12] = op_alu(F_EQ,  8'hFF);            // 0xFFFFFFFF != 0xFF -> ACC = 0
        image[13] = op_st(8'd2);                     // scratch2 = 0
        // PACK test on 4-byte packet {0x11, 0x22, 0x33, 0x44}
        image[14] = I_GET;
        image[15] = I_NEXT;
        image[16] = I_PACK;
        image[17] = I_NEXT;
        image[18] = I_PACK;
        image[19] = I_NEXT;
        image[20] = I_PACK;
        image[21] = op_st(8'd3);                     // scratch3 = 0x11223344
        image[22] = op_ld(8'd7);                     // LD CURSOR -> should be 3 (PACK leaves cursor unchanged)
        image[23] = I_PUT;                           // overwrite byte 3 with 3
        image[24] = I_HALT;

        // 30..45: Lane 8-bit truncation + LDI 0xFFF + SHL/SHR 31 + ST zero-extend
        image[30] = op_ldi(12'hFFF);                 // truncated to 0xFF on lane
        image[31] = op_st(8'd0);                     // scratch0 = 0x000000FF
        image[32] = op_alu(F_ADD, 8'd1);             // wraps to 0x00
        image[33] = op_alu(F_SUB, 8'd1);             // wraps to 0xFF
        image[34] = op_alu(F_AND, 8'h3C);            // 0x3C
        image[35] = op_alu(F_OR,  8'h81);            // 0xBD
        image[36] = op_alu(F_XOR, 8'hFF);            // 0x42
        image[37] = op_alu(F_EQ,  8'h42);            // 1
        image[38] = op_alu(F_SHL, 8'd31);            // 0 (8-bit truncation!)
        image[39] = op_st(8'd1);                     // scratch1 = 0
        image[40] = op_ldi(12'h080);
        image[41] = op_alu(F_SHR, 8'd31);            // 0
        image[42] = op_st(8'd2);                     // scratch2 = 0
        image[43] = I_ID;                            // lane id (2)
        image[44] = I_PUT;                           // packet[0] = 2
        image[45] = I_HALT;

        // 48..51: Traps (SHL 32, SHR 32, PACK on lane, ST TAG)
        image[48] = op_alu(F_SHL, 8'd32);
        image[49] = op_alu(F_SHR, 8'd32);
        image[50] = I_PACK;
        image[51] = op_st(8'd9);                     // ST TAG illegal

        // 56..77: COUNT 0, COUNT 1, COUNT 5 + LEN + LD BUSY/EVENTS/TAG
        image[56] = op_count(8'd0);
        image[57] = op_ldi(12'd0);
        image[58] = op_alu(F_ADD, 8'd1);             // loop body runs once for COUNT 0
        image[59] = op_loop(7'd58);
        image[60] = I_PUT;                           // byte 0 = 1
        image[61] = I_NEXT;
        image[62] = op_count(8'd1);
        image[63] = op_ldi(12'd0);
        image[64] = op_alu(F_ADD, 8'd1);             // loop body runs once for COUNT 1
        image[65] = op_loop(7'd64);
        image[66] = I_PUT;                           // byte 1 = 1
        image[67] = I_NEXT;
        image[68] = op_count(8'd5);
        image[69] = op_ldi(12'd0);
        image[70] = op_alu(F_ADD, 8'd3);             // loop body runs 5 times -> 15 (0x0F)
        image[71] = op_loop(7'd70);
        image[72] = I_PUT;                           // byte 2 = 0x0F
        image[73] = I_NEXT;
        image[74] = I_LEN;                           // len = 5
        image[75] = I_PUT;                           // byte 3 = 5
        image[76] = I_NEXT;
        image[77] = op_ld(8'd9);                     // LD TAG
        image[78] = I_PUT;                           // byte 4 = tag
        image[79] = I_HALT;

        // 82..91: LD BUSY (4), LD EVENTS (5) with SIGNAL/ACK, LD SENSE (8)
        image[82] = op_sig(4'd12);
        image[83] = op_ld(8'd5);                     // events low byte (bit 12 in high byte -> 0 on lane? Let's run on scalar!)
        image[84] = op_st(8'd0);
        image[85] = op_ack(4'd12);
        image[86] = op_ld(8'd5);                     // events after ACK
        image[87] = op_st(8'd1);
        image[88] = op_ld(8'd4);                     // LD BUSY -> 0x10 (scalar bit 4)
        image[89] = op_st(8'd2);
        image[90] = op_ld(8'd8);                     // LD SENSE (G15)
        image[91] = I_PUT;
        image[92] = I_HALT;

        upload_n(93, 8'd0);

        // Run scalar 32-bit ALU + PACK
        setup(8'd4, 8'd0, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd15, 8'h01, 8'd4, 8'd0, 8'd0, {32'h11223344, 96'd0}, 8'd1);
        result(8'd0, 8'h01, 8'd1, 8'd16, 8'd0, 8'd4, {32'h11223303, 96'd0});
        release_slot(8'd0, 8'h01);
        check_scratch(2'd0, 32'h00000FFF);
        check_scratch(2'd1, 32'h80000000);
        check_scratch(2'd2, 32'h00000000);
        check_scratch(2'd3, 32'h11223344);

        // Run lane 2 8-bit truncation
        setup(8'd2, 8'd30, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd2, 8'h02, 8'd1, 8'd4, 8'd0, {8'hFF, 120'd0}, 8'd1);
        result(8'd0, 8'h02, 8'd1, 8'd4, 8'd0, 8'd1, {8'h02, 120'd0});
        release_slot(8'd0, 8'h02);
        check_scratch(2'd0, 32'h000000FF);
        check_scratch(2'd1, 32'h00000000);
        check_scratch(2'd2, 32'h00000000);

        // Run traps: SHL 32, SHR 32, PACK on lane, ST TAG
        setup(8'd4, 8'd48, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd15, 8'h03, 8'd0, 8'h10, 8'hFD);
        setup(8'd4, 8'd49, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd15, 8'h04, 8'd0, 8'h10, 8'hFD);
        setup(8'd0, 8'd50, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd0,  8'h05, 8'd1, 8'h01, 8'hFD);
        setup(8'd4, 8'd51, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd15, 8'h06, 8'd0, 8'h10, 8'hFD);

        // Run COUNT 0 / 1 / 5 + LEN + LD TAG
        setup(8'd1, 8'd56, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd1, 8'hA7, 8'd5, 8'd2, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'hA7, 8'd1, 8'd2, 8'd0, 8'd5, {40'h01_01_0F_05_A7, 88'd0});
        release_slot(8'd0, 8'hA7);

        // Clear events before testing LD BUSY/EVENTS/SENSE
        send(8'd2, 8'h07, 16'h0F08, 8'd2, 8'd0, 8'd0, {16'hFFFF, 112'd0}, 8'd1);
        ext_in[0] = 1'b1; // G15 = 1
        setup(8'd4, 8'd82, 8'd31, 8'd31, 8'd15, 16'd20, 16'd0, 8'd1);
        submit(8'd15, 8'h08, 8'd1, 8'd0, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h08, 8'd1, 8'd16, 8'd0, 8'd1, {8'h01, 120'd0});
        release_slot(8'd0, 8'h08);
        check_scratch(2'd0, 32'h00001000); // bit 12 set
        check_scratch(2'd1, 32'h00000000); // bit 12 cleared
        check_scratch(2'd2, 32'h00000010); // scalar running bit
        ext_in[0] = 1'b0;
        // Also check LD SENSE when G15=0
        submit(8'd15, 8'h09, 8'd1, 8'd0, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h09, 8'd1, 8'd16, 8'd0, 8'd1, {8'h00, 120'd0});
        release_slot(8'd0, 8'h09);
        $display("PASS: Section 1 instruction correctness (scalar vs lane, shifts, traps, COUNT/LOOP, LD/ST)");
        checks = checks + 1;

        // ====================================================================
        // SECTION 2: Packet Boundary Tests
        // ====================================================================
        clear_image;
        // 0..6: 1-byte and 16-byte loop: invert all bytes
        image[0] = I_GET;
        image[1] = op_alu(F_XOR, 8'hFF);
        image[2] = I_PUT;
        image[3] = I_NEXT;
        image[4] = op_br(B_MORE, 7'd0);
        image[5] = I_HALT;

        // 8..10: GET past end
        image[8]  = I_NEXT;
        image[9]  = I_GET;
        image[10] = I_HALT;

        // 12..14: PUT past end
        image[12] = I_NEXT;
        image[13] = I_PUT;
        image[14] = I_HALT;

        // 16..18: PACK past end (scalar)
        image[16] = I_NEXT;
        image[17] = I_PACK;
        image[18] = I_HALT;

        // 20..22: PUT in broadcast group (lane 0 PUT, lane 1 NOP+HALT)
        image[20] = I_ID;
        image[21] = op_br(B_JNZ, 7'd23);
        image[22] = I_PUT;
        image[23] = I_HALT;

        // 24..33: NEXT saturation at size + REWIND
        image[24] = I_NEXT;      // cursor 1
        image[25] = I_NEXT;      // cursor 2 (size)
        image[26] = I_NEXT;      // stays 2 (saturated)
        image[27] = op_ld(8'd7); // LD CURSOR -> 2
        image[28] = op_st(8'd0); // scratch0 = 2
        image[29] = I_REWIND;    // cursor 0
        image[30] = op_ld(8'd7); // LD CURSOR -> 0
        image[31] = op_st(8'd1); // scratch1 = 0
        image[32] = I_GET;       // byte 0
        image[33] = op_st(8'd2); // scratch2 = byte 0
        image[34] = I_HALT;

        // 36..40: WAVE PAIR on 1-byte (traps) or 3-byte (pair at 0 ok, pair at 2 traps)
        image[36] = op_wave(W_PAIR);
        image[37] = I_NEXT;
        image[38] = I_NEXT;
        image[39] = op_wave(W_PAIR);
        image[40] = I_HALT;

        // 42..43: WAIT1 SENSE for duplicate live tag test
        image[42] = op_pin(P_WAIT1, R_SENSE);
        image[43] = I_HALT;

        upload_n(44, 8'd0);

        // 1-byte packet
        setup(8'd0, 8'd0, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd0, 8'h10, 8'd1, 8'd1, 8'd0, {8'h5A, 120'd0}, 8'd1);
        result(8'd0, 8'h10, 8'd1, 8'd1, 8'd0, 8'd1, {8'hA5, 120'd0});
        release_slot(8'd0, 8'h10);

        // 16-byte packet
        submit(8'd0, 8'h11, 8'd16, 8'd1, 8'd0, 128'h01234567_89abcdef_fedcba98_76543210, 8'd1);
        result(8'd0, 8'h11, 8'd1, 8'd1, 8'd0, 8'd16, 128'hfedcba98_76543210_01234567_89abcdef);
        release_slot(8'd0, 8'h11);

        // GET / PUT / PACK past end -> 0xFD
        setup(8'd0, 8'd8, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd0, 8'h12, 8'd1, 8'h01, 8'hFD);
        setup(8'd0, 8'd12, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd0, 8'h13, 8'd1, 8'h01, 8'hFD);
        setup(8'd4, 8'd16, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd15, 8'h14, 8'd0, 8'h10, 8'hFD);

        // PUT in broadcast group -> lane 0 traps 0xFD, lane 1 finishes done=2
        setup(8'd0, 8'd20, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        setup(8'd1, 8'd20, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd14, 8'h15, 8'd1, 8'd3, 8'd0, {8'hAA, 120'd0}, 8'd1);
        result(8'd0, 8'h15, 8'd7, 8'd2, 8'd1, 8'd1, {8'hAA, 120'd0});
        if (rx[151:144] !== 8'hFD) fail("broadcast PUT did not trap 0xFD");
        release_slot(8'd0, 8'h15);

        // NEXT saturation + REWIND
        setup(8'd4, 8'd24, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd15, 8'h16, 8'd2, 8'd0, 8'd0, {16'hCAFE, 112'd0}, 8'd1);
        result(8'd0, 8'h16, 8'd1, 8'd16, 8'd0, 8'd2, {16'hCAFE, 112'd0});
        release_slot(8'd0, 8'h16);
        check_scratch(2'd0, 32'd2);
        check_scratch(2'd1, 32'd0);
        check_scratch(2'd2, 32'h000000CA);

        // WAVE PAIR out-of-bounds: 1-byte packet and 3-byte packet (odd byte at end)
        send(8'd2, 8'h17, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd36, 16'h1000, 16'h0400, 16'h0800, 16'h0000, 32'd0}, 8'd1);
        expect_fault(8'd0, 8'h18, 8'd1, 8'h01, 8'hFD);
        submit(8'd0, 8'h19, 8'd3, 8'd1, 8'd0, {24'h010203, 104'd0}, 8'd1);
        result(8'd0, 8'h19, 8'd7, 8'd0, 8'd1, 8'd3, {24'h010203, 104'd0});
        if (rx[151:144] !== 8'hFD) fail("WAVE PAIR trailing odd byte did not trap 0xFD");
        release_slot(8'd0, 8'h19);

        // Invalid stripe counts -> BAD_RANGE (4)
        submit(8'd14, 8'h1A, 8'd3, 8'd3,  8'd1, 128'd0, 8'd4); // 2 lanes, len 3
        submit(8'd14, 8'h1B, 8'd4, 8'd7,  8'd1, 128'd0, 8'd4); // 3 lanes, len 4
        submit(8'd14, 8'h1C, 8'd6, 8'd15, 8'd1, 128'd0, 8'd4); // 4 lanes, len 6

        // Zero-length and >16-byte SUBMIT -> BAD_FRAME (2)
        submit(8'd0, 8'h1D, 8'd0,  8'd1, 8'd0, 128'd0, 8'd2);
        // Send len=17 with 24 body bytes (len > 16 and body_bytes mismatch)
        frame({8'd3, 8'h1E, 16'h2000, 8'd17, 8'd1, 8'd0, 8'd0, 128'd0}, 24, 0, 0);
        frame(0, 24, 0, 0);
        if (rx[207:192] !== {8'd2, 8'h1E} || rx[15:0] !== checksum(rx[207:16], 24))
            fail("SUBMIT len=17 BAD_FRAME");

        // Duplicate live tag -> BUSY (5), then release and reuse -> OK (1)
        ext_in[0] = 1'b0;
        setup(8'd0, 8'd42, 8'd31, 8'd31, 8'd15, 16'd20, 16'd0, 8'd1);
        setup(8'd1, 8'd42, 8'd31, 8'd31, 8'd15, 16'd20, 16'd0, 8'd1);
        submit(8'd0, 8'h22, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        submit(8'd1, 8'h22, 8'd1, 8'd2, 8'd0, 128'd0, 8'd5); // duplicate live tag!
        ext_in[0] = 1'b1;
        result(8'd0, 8'h22, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h22);
        submit(8'd1, 8'h22, 8'd1, 8'd2, 8'd0, 128'd0, 8'd1); // reused after release
        result(8'd0, 8'h22, 8'd1, 8'd2, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h22);
        ext_in[0] = 1'b0;
        $display("PASS: Section 2 packet boundary tests");
        checks = checks + 1;

        // ====================================================================
        // SECTION 3: Timing Checks (DELAY 1 vs 20, PWM8/PWM16, Invalid Periods,
        //            WAIT0/WAIT1 timeout + JERR recovery)
        // ====================================================================
        reset_all;
        clear_image;
        // 0..3: DELAY 1 pulse on G8
        image[0] = op_pin(P_HIGH, R_DATA);
        image[1] = op_delay(12'd1);
        image[2] = op_pin(P_LOW, R_DATA);
        image[3] = I_HALT;
        // 4..7: DELAY 20 pulse on G8
        image[4] = op_pin(P_HIGH, R_DATA);
        image[5] = op_delay(12'd20);
        image[6] = op_pin(P_LOW, R_DATA);
        image[7] = I_HALT;
        // 8..10: WAVE PWM8 on G8
        image[8]  = op_pin(P_LOW, R_DATA);
        image[9]  = I_GET;
        image[10] = op_wave(W_PWM8);
        image[11] = I_HALT;
        // 12..16: WAVE PWM16 on G8 (scalar)
        image[12] = op_pin(P_LOW, R_DATA);
        image[13] = I_GET;
        image[14] = I_NEXT;
        image[15] = I_PACK;
        image[16] = op_wave(W_PWM16);
        image[17] = I_HALT;
        // 18..21: Invalid wave period/mode tests
        image[18] = op_wave(W_UART);
        image[19] = op_wave(W_SPI0);
        image[20] = op_wave(W_MANCH);
        image[21] = op_wave(W_PWM8);
        image[22] = op_wave(W_PWM16);
        // 24..30: WAIT1 timeout recovery
        image[24] = op_pin(P_WAIT1, R_SENSE);
        image[25] = op_br(B_JERR, 7'd27);
        image[26] = op_fail(8'h11);
        image[27] = op_ld(8'd6); // LD ERROR -> 1
        image[28] = I_PUT;
        image[29] = op_sig(4'd11);
        image[30] = I_HALT;
        // 32..38: WAIT0 timeout recovery
        image[32] = op_pin(P_WAIT0, R_SENSE);
        image[33] = op_br(B_JERR, 7'd35);
        image[34] = op_fail(8'h12);
        image[35] = op_ld(8'd6);
        image[36] = I_PUT;
        image[37] = I_HALT;
        // 40..46: WAIT1 GO timeout recovery
        image[40] = op_pin(P_WAIT1, R_GO);
        image[41] = op_br(B_JERR, 7'd43);
        image[42] = op_fail(8'h13);
        image[43] = op_ld(8'd6);
        image[44] = I_PUT;
        image[45] = I_HALT;

        upload_n(46, 8'd0);

        // DELAY 1 vs DELAY 20
        setup(8'd0, 8'd0, 8'd8, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h30, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge out[1]); t0 = $time;
                @(negedge out[1]); w1 = $time - t0;
            end
        join
        result(8'd0, 8'h30, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h30);

        setup(8'd0, 8'd4, 8'd8, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h31, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge out[1]); t0 = $time;
                @(negedge out[1]); w20 = $time - t0;
            end
        join
        result(8'd0, 8'h31, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h31);
        if (w20 - w1 !== 190) begin
            $display("DELAY 1=%0d ns DELAY 20=%0d ns diff=%0d", w1, w20, w20 - w1);
            fail("DELAY 20 - DELAY 1 should be 190 ns (19 clocks)");
        end

        // WAVE PWM8: period=20, high0=5, high1=13, byte=0xA5 (10100101)
        send(8'd2, 8'h32, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd8, 16'h1400, 16'h0500, 16'h0D00, 16'h0000, 32'd0}, 8'd1);
        fork
            submit(8'd0, 8'h33, 8'd1, 8'd1, 8'd0, {8'hA5, 120'd0}, 8'd1);
            begin : pwm8_chk
                reg [7:0] p8;
                p8 = 8'hA5;
                for (b = 7; b >= 0; b = b - 1) begin
                    @(posedge out[1]);
                    if (b != 7 && ($time - t1) !== 200) fail("PWM8 period");
                    t1 = $time;
                    @(negedge out[1]);
                    if (($time - t1) !== (p8[b] ? 130 : 50)) fail("PWM8 high width");
                end
            end
        join
        result(8'd0, 8'h33, 8'd1, 8'd1, 8'd0, 8'd1, {8'hA5, 120'd0});
        release_slot(8'd0, 8'h33);

        // WAVE PWM16: period=24, high0=7, high1=17, word=0xA53C
        send(8'd2, 8'h34, 16'h3400, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd12, 16'h1800, 16'h0700, 16'h1100, 16'h0000, 32'd0}, 8'd1);
        fork
            submit(8'd15, 8'h35, 8'd2, 8'd0, 8'd0, {16'hA53C, 112'd0}, 8'd1);
            begin : pwm16_chk
                reg [15:0] p16;
                p16 = 16'hA53C;
                for (b = 15; b >= 0; b = b - 1) begin
                    @(posedge out[1]);
                    if (b != 15 && ($time - t1) !== 240) fail("PWM16 period");
                    t1 = $time;
                    @(negedge out[1]);
                    if (($time - t1) !== (p16[b] ? 170 : 70)) fail("PWM16 high width");
                end
            end
        join
        result(8'd0, 8'h35, 8'd1, 8'd16, 8'd0, 8'd2, {16'hA53C, 112'd0});
        release_slot(8'd0, 8'h35);

        // Invalid period < 8 / odd SPI/Manch / high >= period / high == 0 -> 0xFD
        setup(8'd0, 8'd18, 8'd8, 8'd31, 8'd31, 16'd7, 16'd0, 8'd1); // period=7 < 8
        expect_fault(8'd0, 8'h36, 8'd1, 8'h01, 8'hFD);
        setup(8'd0, 8'd19, 8'd8, 8'd9,  8'd31, 16'd9, 16'd0, 8'd1); // odd SPI period=9
        expect_fault(8'd0, 8'h37, 8'd1, 8'h01, 8'hFD);
        setup(8'd0, 8'd20, 8'd8, 8'd31, 8'd31, 16'd9, 16'd0, 8'd1); // odd Manch period=9
        expect_fault(8'd0, 8'h38, 8'd1, 8'd1, 8'hFD);
        // PWM8 high0 == period (16 >= 16)
        send(8'd2, 8'h39, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd21, 16'h1000, 16'h1000, 16'h0800, 16'h0000, 32'd0}, 8'd1);
        expect_fault(8'd0, 8'h3A, 8'd1, 8'h01, 8'hFD);
        // PWM8 high0 == 0
        send(8'd2, 8'h3B, 16'h3000, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd21, 16'h1000, 16'h0000, 16'h0800, 16'h0000, 32'd0}, 8'd1);
        expect_fault(8'd0, 8'h3C, 8'd1, 8'h01, 8'hFD);
        // PWM16 high1 > period (20 >= 16)
        send(8'd2, 8'h3D, 16'h3400, 8'd12, 8'd0, 8'd0,
             {8'd8, 8'd31, 8'd31, 8'd22, 16'h1000, 16'h0400, 16'h1400, 16'h0000, 32'd0}, 8'd1);
        expect_fault(8'd15, 8'h3E, 8'd0, 8'h10, 8'hFD);

        // WAIT1 timeout recovery (G15=0, timeout=25)
        ext_in[0] = 1'b0;
        setup(8'd0, 8'd24, 8'd31, 8'd31, 8'd15, 16'd20, 16'd25, 8'd1);
        submit(8'd0, 8'h3F, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h3F, 8'd1, 8'd1, 8'd0, 8'd1, {8'h01, 120'd0});
        release_slot(8'd0, 8'h3F);
        // Check event 11 set by SIGNAL 11
        send(8'd6, 8'h40, 16'h0F00, 8'd16, 8'd0, 8'd0, 128'd0, 8'd1);
        if ((rx[119:112] & 8'h08) !== 8'h08) fail("WAIT1 recovery SIGNAL 11 missing");
        send(8'd2, 8'h41, 16'h0F08, 8'd2, 8'd0, 8'd0, {16'hFFFF, 112'd0}, 8'd1);

        // WAIT0 timeout recovery (G15=1, timeout=25)
        ext_in[0] = 1'b1;
        setup(8'd0, 8'd32, 8'd31, 8'd31, 8'd15, 16'd20, 16'd25, 8'd1);
        submit(8'd0, 8'h42, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h42, 8'd1, 8'd1, 8'd0, 8'd1, {8'h01, 120'd0});
        release_slot(8'd0, 8'h42);
        ext_in[0] = 1'b0;

        // WAIT1 GO timeout recovery (G19=0, timeout=25)
        ext_in[4] = 1'b0;
        setup(8'd0, 8'd40, 8'd31, 8'd31, 8'd31, 16'd20, 16'd25, 8'd1);
        setup_ext(8'd0, 8'd31, 8'd19, 8'd1);
        submit(8'd0, 8'h43, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h43, 8'd1, 8'd1, 8'd0, 8'd1, {8'h01, 120'd0});
        release_slot(8'd0, 8'h43);
        $display("PASS: Section 3 timing checks (DELAY, PWM8/16, invalid periods, WAIT timeouts)");
        checks = checks + 1;

        // ====================================================================
        // SECTION 4: Pin Ownership, Dynamic Decoder/FSM Direction Switching,
        //            Fixed Outputs/Inputs, Illegal Direction Rejection
        // ====================================================================
        reset_all;
        clear_image;
        // 0..10: Dynamic decoder DRAIN -> FLOAT -> HIGH -> LOW -> FLOAT on G3
        image[0]  = op_pin(P_DRAIN, R_DATA);
        image[1]  = op_delay(12'd12);
        image[2]  = op_pin(P_FLOAT, R_DATA);
        image[3]  = op_delay(12'd12);
        image[4]  = op_pin(P_HIGH, R_DATA);
        image[5]  = op_delay(12'd12);
        image[6]  = op_pin(P_LOW, R_DATA);
        image[7]  = op_delay(12'd12);
        image[8]  = op_pin(P_FLOAT, R_DATA);
        image[9]  = op_delay(12'd12);
        image[10] = I_HALT;

        // 12..30: ODBIT dynamic OE switching for 0xA5 (10100101 -> oe 0,1,0,1,1,0,1,0)
        image[12] = op_ldi(12'h0A5);
        image[13] = I_ODBIT; image[14] = op_delay(12'd10);
        image[15] = I_ODBIT; image[16] = op_delay(12'd10);
        image[17] = I_ODBIT; image[18] = op_delay(12'd10);
        image[19] = I_ODBIT; image[20] = op_delay(12'd10);
        image[21] = I_ODBIT; image[22] = op_delay(12'd10);
        image[23] = I_ODBIT; image[24] = op_delay(12'd10);
        image[25] = I_ODBIT; image[26] = op_delay(12'd10);
        image[27] = I_ODBIT; image[28] = op_delay(12'd10);
        image[29] = I_HALT;

        // 32..37: CSLOW / CSHIGH dynamic OE toggle on G4
        image[32] = I_CSLOW;
        image[33] = op_delay(12'd12);
        image[34] = I_CSHIGH;
        image[35] = op_delay(12'd12);
        image[36] = I_HALT;

        // 38..41: WAVE UART on bidir G5
        image[38] = op_pin(P_HIGH, R_DATA);
        image[39] = op_ldi(12'h055);
        image[40] = op_wave(W_UART);
        image[41] = I_HALT;

        // 42..44: WAVE SPI0 on bidir G5/G6
        image[42] = op_ldi(12'h0A3);
        image[43] = op_wave(W_SPI0);
        image[44] = I_HALT;

        // 46..48: WAVE MANCHESTER on bidir G5 (for ABORT test)
        image[46] = op_ldi(12'h05A);
        image[47] = op_wave(W_MANCH);
        image[48] = I_HALT;

        // 50..52: Dedicated G8 idle_value retention after HALT
        image[50] = op_pin(P_HIGH, R_DATA);
        image[51] = I_HALT;

        // 54..66: Decode-time illegal direction traps on G8/G9 and unconfigured SENSE/MONITOR
        image[54] = op_pin(P_FLOAT,  R_DATA);
        image[55] = op_pin(P_DRAIN,  R_DATA);
        image[56] = I_ODBIT;
        image[57] = I_INBIT;
        image[58] = op_pin(P_SAMPLE, R_DATA);
        image[59] = op_pin(P_WAIT0,  R_DATA);
        image[60] = op_pin(P_WAIT1,  R_DATA);
        image[61] = op_pin(P_FLOAT,  R_SIDE);
        image[62] = op_wave(W_RX);
        image[63] = op_ld(8'd8);          // LD SENSE when sense=31
        image[64] = op_mon(4'd15, 8'd0);  // MONITOR pin 15 invalid
        image[65] = op_ldi(12'd20);
        image[66] = op_mon(4'd8, 8'd0);   // MONITOR pin 8 conflict while ctx0 owns G8

        // 67..70: G15..G19 fixed input-only readback (WAIT1 GO + SAMPLE SENSE -> PUT)
        image[67] = op_pin(P_WAIT1, R_GO);
        image[68] = op_pin(P_SAMPLE, R_SENSE);
        image[69] = I_PUT;
        image[70] = I_HALT;

        upload_n(71, 8'd0);

        // 4a. Decoder DRAIN / FLOAT / HIGH / LOW / FLOAT dynamic uio_oe[3] check
        setup(8'd0, 8'd0, 8'd3, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h50, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge oe[3]);
                if (pad_out[3] !== 1'b0) fail("DRAIN drove high");
                @(negedge oe[3]); // FLOAT
                @(posedge oe[3]); // HIGH
                @(posedge clk); #1;
                if (pad_out[3] !== 1'b1) fail("HIGH did not drive 1");
                @(negedge pad_out[3]); // LOW
                if (oe[3] !== 1'b1) fail("LOW dropped OE");
                @(negedge oe[3]); // FLOAT
            end
        join
        result(8'd0, 8'h50, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h50);

        // 4b. ODBIT dynamic OE check for 0xA5 (expected oe sequence: 0,1,0,1,1,0,1,0)
        // Start with FLOAT/release so oe[3]==0; note bit 7=1 leaves oe=0, bit 6=0 asserts oe=1, etc.
        setup(8'd0, 8'd12, 8'd3, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expected_oe = 8'b0101_1010; // inverted 8'hA5 because oe=1 when bit=0!
        oe_hist = 8'd0;
        fork
            submit(8'd0, 8'h51, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                // Sample during each DELAY 10 window (when timed[0] rises on DELAY issue, oe[3] is already updated)
                for (b = 7; b >= 0; b = b - 1) begin
                    @(posedge dut.core.timed[0]);
                    @(posedge clk); #1;
                    oe_hist[b] = oe[3];
                    if (oe[3] && pad_out[3] !== 1'b0) fail("ODBIT drove 1 instead of open-drain 0");
                end
            end
        join
        result(8'd0, 8'h51, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h51);
        if (oe_hist !== expected_oe) begin
            $display("ODBIT oe_hist=%b expected=%b", oe_hist, expected_oe);
            fail("ODBIT dynamic OE sequence mismatch");
        end

        // 4c. CSLOW / CSHIGH dynamic uio_oe[4] check
        setup(8'd0, 8'd32, 8'd31, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        setup_ext(8'd0, 8'd4, 8'd31, 8'd1);
        fork
            submit(8'd0, 8'h52, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge oe[4]);
                if (pad_out[4] !== 1'b0) fail("CSLOW drove high");
                @(negedge oe[4]); // CSHIGH
            end
        join
        result(8'd0, 8'h52, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h52);
        setup_ext(8'd0, 8'd31, 8'd31, 8'd1);

        // 4d. WAVE UART / SPI0 FSM dynamic uio_oe + release on HALT
        setup(8'd0, 8'd38, 8'd5, 8'd31, 8'd31, 16'd16, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h53, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge oe[5]);
                @(negedge oe[5]); // released on HALT
            end
        join
        result(8'd0, 8'h53, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h53);

        setup(8'd0, 8'd42, 8'd5, 8'd6, 8'd16, 16'd16, 16'd0, 8'd1);
        fork
            submit(8'd0, 8'h54, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
            begin
                @(posedge oe[5]);
                if (oe[6] !== 1'b1) fail("SPI0 did not assert SIDE OE");
                @(negedge oe[5]);
                @(posedge clk); #1;
                if (oe[6] !== 1'b0) fail("SPI0 did not release SIDE OE on HALT");
            end
        join
        result(8'd0, 8'h54, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h54);

        // 4e. WAVE MANCHESTER FSM release on ABORT (0x0F0C = 0xA5)
        setup(8'd0, 8'd46, 8'd5, 8'd31, 8'd31, 16'd1000, 16'd0, 8'd1);
        submit(8'd0, 8'h55, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        if (oe[5] !== 1'b1) fail("MANCHESTER did not assert OE[5]");
        send(8'd2, 8'h56, 16'h0F0C, 8'd1, 8'd0, 8'd0, {8'hA5, 120'd0}, 8'd1);
        if (oe[5] !== 1'b0 || oe !== 8'd0) fail("ABORT did not release uio_oe");
        result(8'd0, 8'h55, 8'd7, 8'd0, 8'd1, 8'd1, 128'd0);
        if (rx[151:144] !== 8'hFE) fail("ABORT detail != FE");
        release_slot(8'd0, 8'h55);

        // 4f. WAVE MANCHESTER FSM release on !ena
        setup(8'd0, 8'd46, 8'd5, 8'd31, 8'd31, 16'd1000, 16'd0, 8'd1);
        submit(8'd0, 8'h57, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        if (oe[5] !== 1'b1) fail("pre-!ena OE[5] not asserted");
        ena = 1'b0; #40;
        if (oe !== 8'd0 || pad_out !== 8'd0 || out !== 8'd0) fail("!ena did not gate outputs/OE to 0");
        reset_all;
        upload_n(71, 8'd0);

        // Verify G15..G19 fixed input-only (SENSE/GO readback, zero output drivers)
        ext_in[0] = 1'b1; // G15 = 1
        ext_in[4] = 1'b0; // G19 = 0
        setup(8'd0, 8'd67, 8'd31, 8'd31, 8'd15, 16'd20, 16'd0, 8'd1);
        setup_ext(8'd0, 8'd31, 8'd19, 8'd1);
        submit(8'd0, 8'h5C, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        if (oe !== 8'd0 || out[7:1] !== 7'd0) fail("output drivers active during input-only test");
        ext_in[4] = 1'b1; // raise G19
        result(8'd0, 8'h5C, 8'd1, 8'd1, 8'd0, 8'd1, {8'h01, 120'd0});
        release_slot(8'd0, 8'h5C);
        if (oe !== 8'd0 || out[7:1] !== 7'd0) fail("output drivers active after input-only test");
        ext_in[0] = 1'b0; ext_in[4] = 1'b0;
        setup_ext(8'd0, 8'd31, 8'd31, 8'd1);

        // 4g. G8..G14 idle_value retention after HALT, cleared on ABORT and restart
        setup(8'd0, 8'd50, 8'd8, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        submit(8'd0, 8'h58, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h58, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h58);
        if (out[1] !== 1'b1) fail("G8 idle_value not retained after normal HALT");
        send(8'd2, 8'h59, 16'h0F0C, 8'd1, 8'd0, 8'd0, {8'hA5, 120'd0}, 8'd1);
        if (out[1] !== 1'b0) fail("ABORT did not clear G8 idle_value");

        // Re-set G8 high, then verify ACTIVATE (restart) clears G8 idle_value
        submit(8'd0, 8'h5A, 8'd1, 8'd1, 8'd0, 128'd0, 8'd1);
        result(8'd0, 8'h5A, 8'd1, 8'd1, 8'd0, 8'd1, 128'd0);
        release_slot(8'd0, 8'h5A);
        if (out[1] !== 1'b1) fail("G8 idle_value not retained before restart");
        upload_n(71, 8'd0);
        if (out[1] !== 1'b0) fail("restart (ACTIVATE) did not clear G8 idle_value");

        // 4h. Illegal direction rejection at CONFIG (BAD_RANGE = 4)
        // G8/G14 as SENSE in 0x3000
        setup(8'd0, 8'd0, 8'd31, 8'd31, 8'd8,  16'd20, 16'd0, 8'd4);
        setup(8'd0, 8'd0, 8'd31, 8'd31, 8'd14, 16'd20, 16'd0, 8'd4);
        // G8 as CS, G9 as GO in 0x300C
        setup_ext(8'd0, 8'd8,  8'd31, 8'd4);
        setup_ext(8'd0, 8'd31, 8'd9,  8'd4);
        // G15/G19 as DATA, G16 as SIDE in 0x3000
        setup(8'd0, 8'd0, 8'd15, 8'd31, 8'd31, 16'd20, 16'd0, 8'd4);
        setup(8'd0, 8'd0, 8'd19, 8'd31, 8'd31, 16'd20, 16'd0, 8'd4);
        setup(8'd0, 8'd0, 8'd31, 8'd16, 8'd31, 16'd20, 16'd0, 8'd4);
        // G15 as CS in 0x300C, G15 as IRQ in 0x0F04
        setup_ext(8'd0, 8'd15, 8'd31, 8'd4);
        send(8'd2, 8'h5B, 16'h0F04, 8'd3, 8'd0, 8'd0, {8'd15, 16'h0001, 104'd0}, 8'd4);
        // Duplicate DATA == SIDE
        setup(8'd0, 8'd0, 8'd8, 8'd8, 8'd31, 16'd20, 16'd0, 8'd4);
        setup(8'd0, 8'd0, 8'd0, 8'd0, 8'd31, 16'd20, 16'd0, 8'd4);
        // CS == DATA and CS == SIDE (both write orders)
        setup(8'd0, 8'd0, 8'd2, 8'd3, 8'd31, 16'd20, 16'd0, 8'd1);
        setup_ext(8'd0, 8'd2, 8'd31, 8'd4);
        setup_ext(8'd0, 8'd3, 8'd31, 8'd4);
        setup_ext(8'd0, 8'd4, 8'd31, 8'd1);
        setup(8'd0, 8'd0, 8'd4, 8'd31, 8'd31, 16'd20, 16'd0, 8'd4);
        setup(8'd0, 8'd0, 8'd31, 8'd4, 8'd31, 16'd20, 16'd0, 8'd4);
        setup_ext(8'd0, 8'd31, 8'd31, 8'd1);

        // 4i. Decode-time illegal direction/pin traps (0xFD) on G8/G9 & unconfigured SENSE & MONITOR
        for (i = 54; i <= 63; i = i + 1) begin
            setup(8'd0, i[7:0], 8'd8, 8'd9, 8'd31, 16'd20, 16'd0, 8'd1);
            expect_fault(8'd0, 8'h60 + i[7:0], 8'd1, 8'h01, 8'hFD);
        end
        // MONITOR pin 15 -> 0xFD
        setup(8'd0, 8'd64, 8'd8, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd0, 8'hA0, 8'd1, 8'h01, 8'hFD);
        // MONITOR pin 8 conflict -> 0xFD
        setup(8'd0, 8'd65, 8'd8, 8'd31, 8'd31, 16'd20, 16'd0, 8'd1);
        expect_fault(8'd0, 8'hA1, 8'd1, 8'h01, 8'hFD);

        $display("PASS: Section 4 pin ownership, dynamic OE, retention, and illegal direction checks");
        $display("PASS: tb_directed_v3 completed (%0d sections, %0d host SPI checks)", 4, checks);
        $finish;
    end
endmodule
`default_nettype wire
