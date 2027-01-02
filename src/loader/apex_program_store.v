// Shared logical IMEM with live SPI staging and a safe bank switch.
`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_host_commands.vh"
`include "apex_memory_map.vh"

module apex_program_store (
    input  wire                             clk,
    input  wire                             rst_n,
    input  wire                             ena,
    input  wire                             request,
    input  wire                             bad_frame,
    input  wire [`APEX_SPI_BODY_BITS-1:0]   body,
    input  wire [4:0]                       body_bytes,
    output wire                             ready,
    output reg                              reply_valid,
    output wire [`APEX_SPI_BODY_BITS-1:0]   reply,
    input  wire                             consume,
    input  wire                             quiescent,
    output reg                              restart,
    output reg  [`APEX_PC_BITS-1:0]         entry_pc,
    input  wire                             fetch,
    input  wire [`APEX_PC_BITS-1:0]         pc,
    output reg                              instruction_valid,
    output reg  [`APEX_INST_BITS-1:0]       instruction
);
    reg [7:0] memory [0:`APEX_BANKS*`APEX_IMEM_BYTES-1];
    reg bank, transferring, writing, access_bank;
    reg [8:0] staged_bytes, active_bytes;
    reg [7:0] status, tag, offset;
    reg [4:0] count, index, result_len;
    reg [127:0] data;

    wire [7:0] op     = body[191:184];
    wire [7:0] region = body[175:168];
    wire [7:0] addr   = body[167:160];
    wire [7:0] len    = body[159:152];
    wire [8:0] limit  = {1'b0, addr} + {1'b0, len};
    wire [7:0] words  = body[127:120];
    wire [7:0] entry  = body[119:112];
    wire [8:0] byte_index  = {access_bank, offset};
    wire [8:0] fetch_index = {bank, pc, 1'b0};

    assign ready = !transferring && !reply_valid && rst_n && ena;
    assign reply = {status, tag, 8'hFF, 8'd0, 3'd0, result_len, 24'd0,
                    (result_len == 5'd0 ? 128'd0 : data)};

    always @(posedge clk) begin
        if (!rst_n || !ena) begin
            bank              <= 1'b0;
            active_bytes      <= 9'd0;
            staged_bytes      <= 9'd0;
            transferring      <= 1'b0;
            reply_valid       <= 1'b0;
            instruction_valid <= 1'b0;
            restart           <= 1'b0;
            entry_pc          <= {`APEX_PC_BITS{1'b0}};
        end else begin
            restart <= 1'b0;
            instruction_valid <= fetch && ({1'b0, pc, 1'b0} < active_bytes);
            if (fetch)
                instruction <= {memory[fetch_index + 9'd1], memory[fetch_index]};
            if (consume)
                reply_valid <= 1'b0;
            if (transferring) begin
                if (writing)
                    memory[byte_index] <= data[127 - index*8 -: 8];
                else
                    data[127 - index*8 -: 8] <= memory[byte_index];
                offset <= offset + 8'd1;
                index  <= index + 5'd1;
                if (index + 5'd1 == count) begin
                    transferring <= 1'b0;
                    reply_valid  <= 1'b1;
                    if (writing)
                        staged_bytes <= {1'b0, offset} + 9'd1;
                    else
                        result_len <= count;
                end
            end else if (ready && (request || bad_frame)) begin
                tag         <= bad_frame ? 8'd0 : body[183:176];
                status      <= `APEX_STS_OK;
                result_len  <= 5'd0;
                reply_valid <= 1'b1;
                if (bad_frame)
                    status <= `APEX_STS_BAD_FRAME;
                else if (body[151:128] != 24'd0)
                    status <= `APEX_STS_BAD_COMMAND;
                else if (op == `APEX_CMD_READ || op == `APEX_CMD_WRITE) begin
                    if (len == 8'd0 || len > 8'd16 ||
                        {4'd0, body_bytes} != (op == `APEX_CMD_READ ? 9'd8 : 9'd8 + {1'b0, len}))
                        status <= `APEX_STS_BAD_FRAME;
                    else if (region != `APEX_IMEM_ACTIVE_RGN && region != `APEX_IMEM_STAGE_RGN)
                        status <= `APEX_STS_BAD_RANGE;
                    else if (op == `APEX_CMD_WRITE &&
                             (region != `APEX_IMEM_STAGE_RGN || limit > `APEX_IMEM_BYTES ||
                              (addr != 8'd0 && {1'b0, addr} != staged_bytes)))
                        status <= `APEX_STS_BAD_RANGE;
                    else if (op == `APEX_CMD_READ &&
                             limit > (region == `APEX_IMEM_ACTIVE_RGN ? active_bytes : staged_bytes))
                        status <= `APEX_STS_BAD_RANGE;
                    else begin
                        transferring <= 1'b1;
                        reply_valid  <= 1'b0;
                        writing      <= (op == `APEX_CMD_WRITE);
                        access_bank  <= (region == `APEX_IMEM_ACTIVE_RGN) ? bank : !bank;
                        count        <= len[4:0];
                        offset       <= addr;
                        index        <= 5'd0;
                        data         <= (op == `APEX_CMD_WRITE) ? body[127:0] : 128'd0;
                    end
                end else if (op == `APEX_CMD_ACTIVATE) begin
                    if (len != `APEX_LEN_ACTIVATE || body_bytes != 5'd10)
                        status <= `APEX_STS_BAD_FRAME;
                    else if (region != `APEX_IMEM_ACTIVE_RGN || addr != 8'd0 ||
                             words == 8'd0 || words > `APEX_IMEM_WORDS || entry >= words)
                        status <= `APEX_STS_BAD_RANGE;
                    else if ({words, 1'b0} != staged_bytes)
                        status <= `APEX_STS_INCOMPLETE;
                    else if (!quiescent)
                        status <= `APEX_STS_BUSY;
                    else begin
                        bank              <= !bank;
                        active_bytes      <= staged_bytes;
                        staged_bytes      <= 9'd0;
                        entry_pc          <= entry[`APEX_PC_BITS-1:0];
                        instruction_valid <= 1'b0;
                        restart           <= 1'b1;
                    end
                end else begin
                    status <= `APEX_STS_BAD_COMMAND;
                end
            end
        end
    end
endmodule
`default_nettype wire
