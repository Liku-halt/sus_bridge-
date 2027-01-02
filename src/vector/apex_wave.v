`timescale 1ns/1ps
`default_nettype none
// One local timing machine per context. No generated clocks.
module apex_wave(
    input wire clk, reset, issue,
    input wire [15:0] ir, value, period, high0, high1, timeout,
    input wire [3:0] samples,
    output reg [1:0] drive, oe,
    output wire busy,
    output reg error, received,
    output reg [7:0] result
);
    localparam IDLE=0, DELAY=1, WAIT_PIN=2, UART=3, SPI=4,
               PULSE=5, RX_START=6, RX_BITS=7;
    reg [2:0] state;
    reg [15:0] ticks, shift;
    reg [4:0] remaining;
    reg [1:0] role;
    reg level, cpha, cpol, tx_only, manchester;
    assign busy = state != IDLE || received;
    wire [3:0] op = ir[15:12];
    wire [3:0] sub = ir[11:8];
    wire [15:0] width = shift[15] ? high1 : high0;
    always @(posedge clk) begin
        if (reset) begin
            drive <= 0;
            oe <= 0;
            state <= IDLE;
            received <= 0;
            error <= 0;
        end else begin
            received <= 0;
            case (state)
                IDLE: if (issue) begin
                    if (ir == 16'h000c) begin
                        drive[0] <= 0;
                        oe[0] <= !value[7];
                    end else if (op == 5 && sub < 4) begin
                        drive[ir[4]] <= sub == 1;
                        oe[ir[4]] <= sub != 2;
                    end else if (op == 5 && sub >= 5) begin
                        state <= WAIT_PIN;
                        ticks <= timeout;
                        role <= ir[5:4];
                        level <= sub == 6;
                        error <= 0;
                    end else if (op == 6) begin
                        state <= DELAY;
                        ticks <= {4'b0,ir[11:0]};
                    end else if (op == 7) begin
                        error <= 0;
                        ticks <= period;
                        remaining <= 8;
                        result <= 0;
                        case (sub)
                            0: begin
                                state <= UART;
                                drive[0] <= 0;
                                oe[0] <= 1;
                                shift <= {8'hff,value[7:0]};
                                remaining <= 10;
                            end
                            1,7,8,9,10: begin
                                state <= SPI;
                                oe <= 3;
                                cpol <= sub==8 || sub==9;
                                cpha <= sub==7 || sub==9;
                                tx_only <= sub==10;
                                drive <= {sub==8 || sub==9,value[7]};
                                shift <= {value[7:0],8'b0};
                            end
                            2,4,5,6: begin
                                state <= PULSE;
                                manchester <= sub==5;
                                oe[0] <= 1;
                                drive[0] <= sub==5 ? value[7] : 1'b1;
                                remaining <= (sub==2 || sub==5) ? 8 : 16;
                                shift <= (sub==2 || sub==5) ? {value[7:0],8'b0} : value;
                            end
                            3: begin
                                state <= RX_START;
                                ticks <= timeout;
                            end
                            default: error <= 1;
                        endcase
                    end
                end
                DELAY: begin
                    ticks <= ticks-1'b1;
                    if (ticks == 1) state <= IDLE;
                end
                WAIT_PIN, RX_START: begin
                    if (state == RX_START ? !samples[2] : samples[role] == level) begin
                        if (state == RX_START) begin
                            state <= RX_BITS;
                            remaining <= 10;
                            ticks <= period >> 1;
                        end else state <= IDLE;
                    end else if (ticks != 0) begin
                        ticks <= ticks-1'b1;
                        if (ticks == 1) begin
                            state <= IDLE;
                            error <= 1;
                        end
                    end
                end
                RX_BITS: begin
                    ticks <= ticks-1'b1;
                    if (ticks == 1) begin
                        ticks <= period;
                        remaining <= remaining-1'b1;
                        if (remaining == 10) begin
                            if (samples[2]) begin
                                state <= IDLE;
                                error <= 1;
                            end
                        end else if (remaining == 1) begin
                            state <= IDLE;
                            error <= !samples[2];
                            received <= samples[2];
                        end else result <= {samples[2],result[7:1]};
                    end
                end
                UART, SPI, PULSE: begin
                    ticks <= ticks-1'b1;
                    if (ticks == (period >> 1)+1'b1) begin
                        if (state == SPI) begin
                            drive[1] <= !cpol;
                            if (cpha) drive[0] <= shift[15];
                            else result <= {result[6:0],samples[2]};
                        end
                        if (state == PULSE && manchester) drive[0] <= !shift[15];
                    end
                    if (state == PULSE && !manchester && ticks == period-width+1'b1)
                        drive[0] <= 0;
                    if (ticks == 1) begin
                        if (state == SPI && cpha)
                            result <= {result[6:0],samples[2]};
                        ticks <= period;
                        remaining <= remaining-1'b1;
                        if (remaining == 1) begin
                            state <= IDLE;
                            if (state == SPI) begin
                                drive[1] <= cpol;
                                received <= !tx_only;
                            end
                            if (state == PULSE) drive[0] <= 0;
                        end else if (state == UART) begin
                            drive[0] <= shift[0];
                            shift <= {1'b1,shift[15:1]};
                        end else begin
                            shift <= shift << 1;
                            if (state == SPI) drive <= {cpol,cpha ? drive[0] : shift[14]};
                            else drive[0] <= manchester ? shift[14] : 1'b1;
                        end
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
