// Shared logical IMEM with live SPI staging and a safe bank switch.
`timescale 1ns/1ps
`default_nettype none
module apex_program_store (
    input wire clk, rst_n, ena,
    input wire request, bad_frame,
    input wire [191:0] body,
    input wire [4:0] body_bytes,
    output wire ready,
    output reg reply_valid,
    output wire [191:0] reply,
    input wire consume,
    input wire quiescent,
    output reg restart,
    output reg [6:0] entry_pc,
    input wire fetch,
    input wire [6:0] pc,
    output reg instruction_valid,
    output reg [15:0] instruction
);
    localparam [7:0] READ=1, WRITE=2, ACTIVATE=5;
    localparam [7:0] OK=1, BAD_FRAME=2, BAD_COMMAND=3,
                     BAD_RANGE=4, BUSY=5, INCOMPLETE=6;
    reg [7:0] memory [0:511];
    reg bank, transferring, writing, access_bank;
    reg [8:0] staged_bytes, active_bytes;
    reg [7:0] status, tag, offset;
    reg [4:0] count, index, result_len;
    reg [127:0] data;
    wire [7:0] op = body[191:184];
    wire [7:0] region = body[175:168];
    wire [7:0] addr = body[167:160];
    wire [7:0] len = body[159:152];
    wire [8:0] limit = {1'b0,addr} + {1'b0,len};
    wire [7:0] words = body[127:120];
    wire [7:0] entry = body[119:112];
    wire [8:0] byte_index = {access_bank,offset};
    wire [8:0] fetch_index = {bank,pc,1'b0};
    assign ready = !transferring && !reply_valid && rst_n && ena;
    assign reply = {status,tag,8'hff,8'd0,3'd0,result_len,24'd0,
                    (result_len == 0 ? 128'd0 : data)};

    always @(posedge clk) begin
        if (!rst_n || !ena) begin
            bank <= 0;
            active_bytes <= 0;
            staged_bytes <= 0;
            transferring <= 0;
            reply_valid <= 0;
            instruction_valid <= 0;
            restart <= 0;
            entry_pc <= 0;
        end else begin
            restart <= 0;
            instruction_valid <= fetch && ({1'b0,pc,1'b0} < active_bytes);
            if (fetch)
                instruction <= {memory[fetch_index+9'd1],memory[fetch_index]};
            if (consume)
                reply_valid <= 0;
            if (transferring) begin
                if (writing)
                    memory[byte_index] <= data[127-index*8 -: 8];
                else
                    data[127-index*8 -: 8] <= memory[byte_index];
                offset <= offset + 1'b1;
                index <= index + 1'b1;
                if (index+5'd1 == count) begin
                    transferring <= 0;
                    reply_valid <= 1;
                    if (writing)
                        staged_bytes <= {1'b0,offset} + 9'd1;
                    else
                        result_len <= count;
                end
            end else if (ready && (request || bad_frame)) begin
                tag <= bad_frame ? 8'd0 : body[183:176];
                status <= OK;
                result_len <= 0;
                reply_valid <= 1;
                if (bad_frame)
                    status <= BAD_FRAME;
                else if (body[151:128] != 0)
                    status <= BAD_COMMAND;
                else if (op == READ || op == WRITE) begin
                    if (len == 0 || len > 16 ||
                        body_bytes != (op == READ ? 8 : 8+len))
                        status <= BAD_FRAME;
                    else if (region != 8'h10 && region != 8'h11)
                        status <= BAD_RANGE;
                    else if (op == WRITE && (region != 8'h11 || limit > 256 ||
                             (addr != 0 && {1'b0,addr} != staged_bytes)))
                        status <= BAD_RANGE;
                    else if (op == READ && limit >
                             (region == 8'h10 ? active_bytes : staged_bytes))
                        status <= BAD_RANGE;
                    else begin
                        transferring <= 1;
                        reply_valid <= 0;
                        writing <= op == WRITE;
                        access_bank <= region == 8'h10 ? bank : !bank;
                        count <= len[4:0];
                        offset <= addr;
                        index <= 0;
                        data <= op == WRITE ? body[127:0] : 128'd0;
                    end
                end else if (op == ACTIVATE) begin
                    if (len != 2 || body_bytes != 10)
                        status <= BAD_FRAME;
                    else if (region != 8'h10 || addr != 0 ||
                             words == 0 || words > 128 || entry >= words)
                        status <= BAD_RANGE;
                    else if ({words,1'b0} != staged_bytes)
                        status <= INCOMPLETE;
                    else if (!quiescent)
                        status <= BUSY;
                    else begin
                        bank <= !bank;
                        active_bytes <= staged_bytes;
                        staged_bytes <= 0;
                        entry_pc <= entry[6:0];
                        instruction_valid <= 0;
                        restart <= 1;
                    end
                end else
                    status <= BAD_COMMAND;
            end
        end
    end
endmodule
`default_nettype wire
