// SPI program loader and single synchronous fetch port. See version 3.0/SPI.md.
`timescale 1ns/1ps
`default_nettype none
module apex_loader (
    input  wire        clk, rst_n, ena,
    input  wire        cs_n, sck, mosi,
    output wire        miso,
    input  wire        quiescent,
    output wire        restart,
    output wire [6:0]  entry_pc,
    input  wire        fetch,
    input  wire [6:0]  pc,
    output wire        instruction_valid,
    output wire [15:0] instruction
);
    wire ready, request, bad_frame, reply_valid, consume;
    wire [191:0] body, reply;
    wire [4:0] body_bytes;

    apex_spi_frame transport (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .cs_n(cs_n), .sck(sck), .mosi(mosi), .miso(miso),
        .ready(ready), .request(request), .bad_frame(bad_frame),
        .body(body), .body_bytes(body_bytes),
        .reply_valid(reply_valid), .reply(reply), .consume(consume)
    );

    apex_program_store programs (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .ready(ready), .request(request), .bad_frame(bad_frame),
        .body(body), .body_bytes(body_bytes),
        .reply_valid(reply_valid), .reply(reply), .consume(consume),
        .quiescent(quiescent), .restart(restart), .entry_pc(entry_pc),
        .fetch(fetch), .pc(pc),
        .instruction_valid(instruction_valid), .instruction(instruction)
    );
endmodule
`default_nettype wire
