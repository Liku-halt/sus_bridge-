`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"

module tb_apex_spi_frame;
    reg clk, rst_n, ena, cs_n, sck, mosi, ready, reply_valid;
    reg [`APEX_SPI_BODY_BITS-1:0] reply;
    wire miso, request, bad_frame, consume;
    wire [`APEX_SPI_BODY_BITS-1:0] body;
    wire [4:0] body_bytes;

    apex_spi_frame dut (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .cs_n(cs_n), .sck(sck), .mosi(mosi), .miso(miso),
        .ready(ready), .request(request), .bad_frame(bad_frame),
        .body(body), .body_bytes(body_bytes),
        .reply_valid(reply_valid), .reply(reply), .consume(consume)
    );

    always #5 clk = ~clk;

    integer checks, half;
    integer req_count, bad_count, con_count;
    reg [`APEX_SPI_BODY_BITS-1:0] last_body;
    reg [4:0] last_bytes;
    reg [207:0] rx;

    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_spi_frame at %0t: %0s", $time, msg);
            $finish;
        end
    endtask

    `include "test/spi_host.vh"

    always @(posedge clk) begin
        if (request) begin
            req_count  <= req_count + 1;
            last_body  <= body;
            last_bytes <= body_bytes;
        end
        if (bad_frame)
            bad_count <= bad_count + 1;
        if (consume)
            con_count <= con_count + 1;
    end

    reg [`APEX_SPI_BODY_BITS-1:0] cmd_word, expected_reply;
    initial begin
        checks = 0; half = 83;
        clk = 0; rst_n = 0; ena = 1; cs_n = 1; sck = 0; mosi = 0;
        ready = 1; reply_valid = 0; reply = 0;
        req_count = 0; bad_count = 0; con_count = 0;

        #100; rst_n = 1; #150;

        // 1. Valid WRITE 12-byte command
        cmd_word = {`APEX_CMD_WRITE, 8'h33, 16'h1100, 8'd4, 24'd0, 32'hAABB_CCDD, 96'd0};
        frame(cmd_word, 12, 0, 0);
        if (req_count !== 1 || bad_count !== 0 || last_bytes !== 5'd12 ||
            last_body[191:96] !== cmd_word[191:96])
            fail("valid command decode");
        checks = checks + 1;

        // 2. Corrupt CRC, short frame, extra bits, cmd==0 non-24B -> bad_frame
        frame(cmd_word, 12, 0, 1);
        frame(cmd_word, 7, 0, 0);
        frame(cmd_word, 12, 3, 0);
        frame({`APEX_CMD_FETCH, 8'h11, 16'h0000, 8'd0, 24'd0, 128'd0}, 8, 0, 0);
        if (bad_count !== 4 || req_count !== 1) fail("bad_frame rejections");
        checks = checks + 1;

        // 3. FETCH when reply_valid == 1 -> shifts out reply + CRC and pulses consume
        expected_reply = {`APEX_STS_OK, 8'h33, 8'hFF, 8'd0, 8'd4, 24'd0, 32'h1234_5678, 96'd0};
        reply = expected_reply;
        reply_valid = 1'b1;
        #20;
        frame({`APEX_SPI_BODY_BITS{1'b0}}, 24, 0, 0);
        if (con_count !== 1 || rx !== {expected_reply, checksum(expected_reply, 24)})
            fail("FETCH reply and consume");
        reply_valid = 1'b0;
        checks = checks + 1;

        // 4. FETCH when reply_valid == 0 -> no consume, all-zero body + CRC(0)
        frame({`APEX_SPI_BODY_BITS{1'b0}}, 24, 0, 0);
        if (con_count !== 1 || rx !== {192'd0, checksum(192'd0, 24)}) fail("FETCH empty reply");
        checks = checks + 1;

        // 5. ready == 0 blocks request/bad_frame publication
        ready = 1'b0;
        frame(cmd_word, 12, 0, 0);
        if (req_count !== 1 || bad_count !== 4) fail("ready==0 gating");
        checks = checks + 1;

        $display("PASS: tb_apex_spi_frame (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
