`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

// One local timing machine per context. No generated clocks.
module apex_wave (
    input  wire                       clk,
    input  wire                       reset,
    input  wire                       issue,
    input  wire [`APEX_INST_BITS-1:0] ir,
    input  wire [15:0]                value,
    input  wire [15:0]                period,
    input  wire [15:0]                high0,
    input  wire [15:0]                high1,
    input  wire [15:0]                timeout,
    input  wire [3:0]                 samples,
    output reg  [1:0]                 drive,
    output reg  [1:0]                 oe,
    output wire                       busy,
    output reg                        error,
    output reg                        received,
    output reg  [7:0]                 result
);
    localparam [2:0] IDLE     = 3'd0,
                     DELAY    = 3'd1,
                     WAIT_PIN = 3'd2,
                     UART     = 3'd3,
                     SPI      = 3'd4,
                     PULSE    = 3'd5,
                     RX_START = 3'd6,
                     RX_BITS  = 3'd7;

    reg [2:0] state;
    reg [15:0] ticks, shift;
    reg [4:0] remaining;
    reg [1:0] role;
    reg level, cpha, cpol, tx_only, manchester;

    assign busy = (state != IDLE) || received;
    wire [3:0] op  = ir[15:12];
    wire [3:0] sub = ir[11:8];
    wire [15:0] width = shift[15] ? high1 : high0;

    always @(posedge clk) begin
        if (reset) begin
            drive    <= 2'd0;
            oe       <= 2'd0;
            state    <= IDLE;
            received <= 1'b0;
            error    <= 1'b0;
        end else begin
            received <= 1'b0;
            case (state)
                IDLE: if (issue) begin
                    if (ir == `APEX_INST_ODBIT) begin
                        drive[0] <= 1'b0;
                        oe[0]    <= !value[7];
                    end else if (op == `APEX_OP_PIN && sub < `APEX_PIN_SAMPLE) begin
                        drive[ir[4]] <= (sub == `APEX_PIN_HIGH);
                        oe[ir[4]]    <= (sub != `APEX_PIN_FLOAT);
                    end else if (op == `APEX_OP_PIN && sub >= `APEX_PIN_WAIT0) begin
                        state <= WAIT_PIN;
                        ticks <= timeout;
                        role  <= ir[5:4];
                        level <= (sub == `APEX_PIN_WAIT1);
                        error <= 1'b0;
                    end else if (op == `APEX_OP_DELAY) begin
                        state <= DELAY;
                        ticks <= {4'd0, ir[11:0]};
                    end else if (op == `APEX_OP_WAVE) begin
                        error     <= 1'b0;
                        ticks     <= period;
                        remaining <= 5'd8;
                        result    <= 8'd0;
                        case (sub)
                            `APEX_WAVE_UART: begin
                                state     <= UART;
                                drive[0]  <= 1'b0;
                                oe[0]     <= 1'b1;
                                shift     <= {8'hFF, value[7:0]};
                                remaining <= 5'd10;
                            end
                            `APEX_WAVE_SPI0,
                            `APEX_WAVE_SPI1,
                            `APEX_WAVE_SPI2,
                            `APEX_WAVE_SPI3,
                            `APEX_WAVE_SYNC: begin
                                state   <= SPI;
                                oe      <= 2'd3;
                                cpol    <= (sub == `APEX_WAVE_SPI2) || (sub == `APEX_WAVE_SPI3);
                                cpha    <= (sub == `APEX_WAVE_SPI1) || (sub == `APEX_WAVE_SPI3);
                                tx_only <= (sub == `APEX_WAVE_SYNC);
                                drive   <= {((sub == `APEX_WAVE_SPI2) || (sub == `APEX_WAVE_SPI3)), value[7]};
                                shift   <= {value[7:0], 8'd0};
                            end
                            `APEX_WAVE_PWM8,
                            `APEX_WAVE_PWM16,
                            `APEX_WAVE_MANCHESTER,
                            `APEX_WAVE_PAIR: begin
                                state      <= PULSE;
                                manchester <= (sub == `APEX_WAVE_MANCHESTER);
                                oe[0]      <= 1'b1;
                                drive[0]   <= (sub == `APEX_WAVE_MANCHESTER) ? value[7] : 1'b1;
                                remaining  <= (sub == `APEX_WAVE_PWM8 || sub == `APEX_WAVE_MANCHESTER) ? 5'd8 : 5'd16;
                                shift      <= (sub == `APEX_WAVE_PWM8 || sub == `APEX_WAVE_MANCHESTER) ? {value[7:0], 8'd0} : value;
                            end
                            `APEX_WAVE_RX: begin
                                state <= RX_START;
                                ticks <= timeout;
                            end
                            default: error <= 1'b1;
                        endcase
                    end
                end

                DELAY: begin
                    ticks <= ticks - 16'd1;
                    if (ticks == 16'd1)
                        state <= IDLE;
                end

                WAIT_PIN, RX_START: begin
                    if (state == RX_START ? !samples[2] : (samples[role] == level)) begin
                        if (state == RX_START) begin
                            state     <= RX_BITS;
                            remaining <= 5'd10;
                            ticks     <= period >> 1;
                        end else begin
                            state <= IDLE;
                        end
                    end else if (ticks != 16'd0) begin
                        ticks <= ticks - 16'd1;
                        if (ticks == 16'd1) begin
                            state <= IDLE;
                            error <= 1'b1;
                        end
                    end
                end

                RX_BITS: begin
                    ticks <= ticks - 16'd1;
                    if (ticks == 16'd1) begin
                        ticks     <= period;
                        remaining <= remaining - 5'd1;
                        if (remaining == 5'd10) begin
                            if (samples[2]) begin
                                state <= IDLE;
                                error <= 1'b1;
                            end
                        end else if (remaining == 5'd1) begin
                            state    <= IDLE;
                            error    <= !samples[2];
                            received <= samples[2];
                        end else begin
                            result <= {samples[2], result[7:1]};
                        end
                    end
                end

                UART, SPI, PULSE: begin
                    ticks <= ticks - 16'd1;
                    if (ticks == (period >> 1) + 16'd1) begin
                        if (state == SPI) begin
                            drive[1] <= !cpol;
                            if (cpha)
                                drive[0] <= shift[15];
                            else
                                result <= {result[6:0], samples[2]};
                        end
                        if (state == PULSE && manchester)
                            drive[0] <= !shift[15];
                    end
                    if (state == PULSE && !manchester && ticks == (period - width + 16'd1))
                        drive[0] <= 1'b0;
                    if (ticks == 16'd1) begin
                        if (state == SPI && cpha)
                            result <= {result[6:0], samples[2]};
                        ticks     <= period;
                        remaining <= remaining - 5'd1;
                        if (remaining == 5'd1) begin
                            state <= IDLE;
                            if (state == SPI) begin
                                drive[1] <= cpol;
                                received <= !tx_only;
                            end
                            if (state == PULSE)
                                drive[0] <= 1'b0;
                        end else if (state == UART) begin
                            drive[0] <= shift[0];
                            shift    <= {1'b1, shift[15:1]};
                        end else begin
                            shift <= shift << 1;
                            if (state == SPI)
                                drive <= {cpol, (cpha ? drive[0] : shift[14])};
                            else
                                drive[0] <= manchester ? shift[14] : 1'b1;
                        end
                    end
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
