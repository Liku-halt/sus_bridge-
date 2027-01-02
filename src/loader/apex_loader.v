// SPI program loader and single synchronous fetch port. See version 3.0/SPI.md.
`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

module apex_loader (
    input  wire                        clk,
    input  wire                        rst_n,
    input  wire                        ena,
    input  wire                        cs_n,
    input  wire                        sck,
    input  wire                        mosi,
    output wire                        miso,
    input  wire                        quiescent,
    output wire                        restart,
    output wire [`APEX_PC_BITS-1:0]    entry_pc,
    input  wire                        fetch,
    input  wire [`APEX_PC_BITS-1:0]    pc,
    output wire                        instruction_valid,
    output wire [`APEX_INST_BITS-1:0]  instruction
);
    wire ready, request, bad_frame, reply_valid, consume;
    wire [`APEX_SPI_BODY_BITS-1:0] body, reply;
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
