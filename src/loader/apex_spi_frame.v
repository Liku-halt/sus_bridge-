// SPI Mode 0, oversampled only by clk. See version 3.0/SPI.md.
`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"

module apex_spi_frame (
    input  wire                             clk,
    input  wire                             rst_n,
    input  wire                             ena,
    input  wire                             cs_n,
    input  wire                             sck,
    input  wire                             mosi,
    output wire                             miso,
    input  wire                             ready,
    output reg                              request,
    output reg                              bad_frame,
    output reg  [`APEX_SPI_BODY_BITS-1:0]   body,
    output reg  [4:0]                       body_bytes,
    input  wire                             reply_valid,
    input  wire [`APEX_SPI_BODY_BITS-1:0]   reply,
    output reg                              consume
);
    (* async_reg = "true" *) reg [1:0] cs_sync, sck_sync, mosi_sync;
    reg prev_cs, prev_sck, armed, active, fault;
    reg start_ready, start_valid;
    reg [7:0] bit_count;
    reg [15:0] rx_crc, tx_crc;
    reg [7:0] incoming;
    reg dout;

    function [15:0] crc_step;
        input [15:0] old;
        input data_bit;
        begin
            crc_step = {old[14:0], 1'b0} ^
                       ((old[15] ^ data_bit) ? `APEX_CRC_POLY : 16'h0000);
        end
    endfunction

    wire cs = cs_sync[1];
    wire serial_clk = sck_sync[1];
    wire rise = serial_clk && !prev_sck;
    wire fall = !serial_clk && prev_sck;
    wire frame_ok = !fault && !serial_clk && !prev_sck &&
                    bit_count >= `APEX_SPI_MIN_BITS &&
                    bit_count <= `APEX_SPI_MAX_BITS &&
                    bit_count[2:0] == 3'd0 && rx_crc == 16'd0;
    wire fetch = (bit_count == `APEX_SPI_MAX_BITS) && (body == {`APEX_SPI_BODY_BITS{1'b0}});
    assign miso = ena && rst_n && active && dout;

    always @(posedge clk) begin
        if (!rst_n || !ena) begin
            // Require real deselection before accepting the first frame.
            cs_sync     <= 2'd0;
            sck_sync    <= 2'd0;
            mosi_sync   <= 2'd0;
            prev_cs     <= 1'b0;
            prev_sck    <= 1'b0;
            armed       <= 1'b0;
            active      <= 1'b0;
            fault       <= 1'b0;
            start_ready <= 1'b0;
            start_valid <= 1'b0;
            request     <= 1'b0;
            consume     <= 1'b0;
            bad_frame   <= 1'b0;
            dout        <= 1'b0;
            body_bytes  <= 5'd0;
            bit_count   <= 8'd0;
            incoming    <= 8'd0;
            rx_crc      <= `APEX_CRC_INIT;
            tx_crc      <= `APEX_CRC_INIT;
        end else begin
            cs_sync   <= {cs_sync[0], cs_n};
            sck_sync  <= {sck_sync[0], sck};
            mosi_sync <= {mosi_sync[0], mosi};
            prev_cs   <= cs;
            prev_sck  <= serial_clk;
            request   <= 1'b0;
            consume   <= 1'b0;
            bad_frame <= 1'b0;
            if (cs && !serial_clk)
                armed <= 1'b1;
            if (armed && prev_cs && !cs) begin
                active      <= 1'b1;
                fault       <= serial_clk || prev_sck;
                bit_count   <= 8'd0;
                rx_crc      <= `APEX_CRC_INIT;
                tx_crc      <= `APEX_CRC_INIT;
                start_ready <= ready;
                start_valid <= reply_valid;
                dout        <= reply_valid && reply[`APEX_SPI_BODY_BITS-1];
            end else if (active && cs) begin
                active <= 1'b0;
                dout   <= 1'b0;
                if (frame_ok && fetch) begin
                    consume <= start_valid;
                end else if (start_ready && ready) begin
                    if (!frame_ok || body[191:184] == `APEX_CMD_FETCH)
                        bad_frame <= 1'b1;
                    else begin
                        request    <= 1'b1;
                        body_bytes <= bit_count[7:3] - 5'd2;
                    end
                end
            end else if (active && rise) begin
                if (bit_count >= `APEX_SPI_MAX_BITS)
                    fault <= 1'b1;
                else begin
                    bit_count <= bit_count + 8'd1;
                    rx_crc    <= crc_step(rx_crc, mosi_sync[1]);
                    incoming  <= {incoming[6:0], mosi_sync[1]};
                    if (bit_count < `APEX_SPI_BODY_BITS) begin
                        tx_crc <= crc_step(tx_crc, dout);
                        if (bit_count[2:0] == 3'd7)
                            body[191 - 8*bit_count[7:3] -: 8]
                                <= {incoming[6:0], mosi_sync[1]};
                    end
                end
            end else if (active && fall) begin
                if (bit_count < `APEX_SPI_BODY_BITS)
                    dout <= start_valid && reply[191 - bit_count];
                else if (bit_count < `APEX_SPI_MAX_BITS)
                    dout <= tx_crc[207 - bit_count];
                else
                    dout <= 1'b0;
            end
        end
    end
endmodule
`default_nettype wire
