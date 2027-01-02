`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

// Circular 5-context round-robin fetch arbiter and 1-cycle issue strobe generator.
module apex_fetch_arbiter (
    input  wire                         clk,
    input  wire                         reset,
    input  wire                         restart,
    input  wire                         request,
    input  wire                         monitor_active,
    input  wire [`APEX_CTX_COUNT-1:0]   running,
    input  wire [`APEX_CTX_COUNT-1:0]   timed,
    input  wire [`APEX_CTX_COUNT-1:0]   barrier,
    input  wire [`APEX_CTX_COUNT*8-1:0] ip_flat,
    output wire                         quiescent,
    output wire                         fetch,
    output reg  [`APEX_PC_BITS-1:0]     pc,
    output wire                         issue,
    output reg  [`APEX_CTX_BITS-1:0]    id
);
    reg [2:0] rr, pick;
    reg pending, found;
    integer i, candidate;

    always @* begin
        pick  = 3'd0;
        found = 1'b0;
        for (i = 0; i < `APEX_CTX_COUNT; i = i + 1) begin
            candidate = rr + i;
            if (candidate >= `APEX_CTX_COUNT)
                candidate = candidate - `APEX_CTX_COUNT;
            if (!found && running[candidate] && !timed[candidate] && !barrier[candidate]) begin
                pick  = candidate[2:0];
                found = 1'b1;
            end
        end
    end

    always @* begin
        case (pick)
            3'd0: pc = ip_flat[0*8 +: `APEX_PC_BITS];
            3'd1: pc = ip_flat[1*8 +: `APEX_PC_BITS];
            3'd2: pc = ip_flat[2*8 +: `APEX_PC_BITS];
            3'd3: pc = ip_flat[3*8 +: `APEX_PC_BITS];
            3'd4: pc = ip_flat[4*8 +: `APEX_PC_BITS];
            default: pc = {`APEX_PC_BITS{1'b0}};
        endcase
    end

    assign quiescent = !(|running) && !pending && !monitor_active;
    assign fetch     = found && !request && !pending && !reset && !restart;
    assign issue     = pending && !request && !restart && !reset;

    always @(posedge clk) begin
        if (reset) begin
            rr      <= 3'd0;
            id      <= 3'd0;
            pending <= 1'b0;
        end else begin
            if (restart)
                rr <= 3'd0;
            else if (issue)
                rr <= (id == 3'd4) ? 3'd0 : (id + 3'd1);
            pending <= fetch;
            if (fetch)
                id <= pick;
        end
    end
endmodule
`default_nettype wire
