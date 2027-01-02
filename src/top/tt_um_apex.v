`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"
`include "apex_memory_map.vh"

module tt_um_apex (
    input  wire [7:0] ui_in,
    output wire [7:0] uo_out,
    input  wire [7:0] uio_in,
    output wire [7:0] uio_out,
    output wire [7:0] uio_oe,
    input  wire       ena,
    input  wire       clk,
    input  wire       rst_n
);
    wire [`APEX_SPI_BODY_BITS-1:0] body, loader_reply, core_reply;
    wire [4:0] bytes;
    wire request, bad_frame, consume, loader_ready, loader_valid, core_valid;
    wire miso, quiescent, restart, fetch, valid;
    wire [`APEX_PC_BITS-1:0] entry_pc, pc;
    wire [`APEX_INST_BITS-1:0] instruction;
    wire [`APEX_OUT_PIN_COUNT-1:0] pins_out;
    wire [`APEX_GPIO_BIDIR_COUNT-1:0] oe;
    wire enabled = rst_n && ena;

    // Pins 8..14 are drive-only. Sample just the physical inputs.
    (* async_reg = "true" *) reg [12:0] sync_a, sync_b;
    always @(posedge clk) begin
        if (!enabled) begin
            sync_a <= 13'd0;
            sync_b <= 13'd0;
        end else begin
            sync_a <= {ui_in[7:3], uio_in};
            sync_b <= sync_a;
        end
    end

    assign uo_out  = enabled ? {pins_out[14:8], miso} : 8'd0;
    assign uio_out = enabled ? pins_out[7:0] : 8'd0;
    assign uio_oe  = enabled ? oe : 8'd0;

    wire load_command = (body[191:184] == `APEX_CMD_ACTIVATE) ||
        ((body[191:184] == `APEX_CMD_READ || body[191:184] == `APEX_CMD_WRITE) &&
         (body[175:172] == `APEX_RGN_IMEM));

    apex_spi_frame spi (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .cs_n(ui_in[2]), .sck(ui_in[0]), .mosi(ui_in[1]), .miso(miso),
        .ready(loader_ready && !core_valid),
        .request(request), .bad_frame(bad_frame),
        .body(body), .body_bytes(bytes),
        .reply_valid(loader_valid || core_valid),
        .reply(core_valid ? core_reply : loader_reply),
        .consume(consume)
    );

    apex_program_store imem (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .request(request && load_command), .bad_frame(bad_frame),
        .body(body), .body_bytes(bytes),
        .ready(loader_ready), .reply_valid(loader_valid),
        .reply(loader_reply), .consume(consume && loader_valid),
        .quiescent(quiescent), .restart(restart), .entry_pc(entry_pc),
        .fetch(fetch), .pc(pc),
        .instruction_valid(valid), .instruction(instruction)
    );

    apex_core core (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .request(request && !load_command), .consume(consume && core_valid),
        .body(body), .body_bytes(bytes),
        .reply_valid(core_valid), .reply(core_reply),
        .quiescent(quiescent), .fetch(fetch), .pc(pc), .restart(restart),
        .instruction_valid(valid), .entry_pc(entry_pc), .ir(instruction),
        .pins({sync_b[12:8], 7'b0, sync_b[7:0]}),
        .gpio(pins_out), .gpio_oe(oe)
    );
endmodule
`default_nettype wire
