`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"

// Directly instantiates and self-checks apex_gpio_alloc, apex_gpio_port_driver,
// and apex_gpio_router individually.
module tb_apex_gpio;
    integer checks;
    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_gpio at %0t: %0s", $time, msg);
            $finish;
        end
    endtask

    // ------------------------------------------------------------------------
    // 1. Standalone test of apex_gpio_alloc
    // ------------------------------------------------------------------------
    reg  [`APEX_CTX_COUNT*5-1:0]  a_tx, a_side, a_cs;
    reg  [`APEX_CTX_COUNT-1:0]    a_running, a_targets;
    reg                           a_mon_active;
    reg  [4:0]                    a_mon_pin, a_irq_pin, a_irq_cfg_pin;
    reg  [3:0]                    a_mon_req_pin;
    wire [`APEX_CTX_COUNT*15-1:0] a_outputs;
    wire [14:0]                   a_mon_claim, a_irq_claim, a_occupied;
    wire                          a_conflict, a_mon_conflict, a_irq_conflict;

    apex_gpio_alloc u_alloc (
        .tx_pin_flat(a_tx), .side_pin_flat(a_side), .cs_pin_flat(a_cs),
        .running(a_running), .targets(a_targets),
        .monitor_active(a_mon_active), .monitor_pin(a_mon_pin),
        .irq_pin(a_irq_pin), .irq_cfg_pin(a_irq_cfg_pin),
        .mon_req_pin(a_mon_req_pin),
        .outputs_flat(a_outputs), .monitor_claim(a_mon_claim),
        .irq_claim(a_irq_claim), .occupied(a_occupied),
        .conflict(a_conflict), .mon_conflict(a_mon_conflict),
        .irq_conflict(a_irq_conflict)
    );

    // ------------------------------------------------------------------------
    // 2. Standalone test of apex_gpio_port_driver
    // ------------------------------------------------------------------------
    reg  [`APEX_GPIO_TOTAL-1:0]   d_pins;
    reg  [`APEX_CTX_COUNT*5-1:0]  d_tx, d_side, d_sense, d_trig, d_cs;
    reg  [`APEX_CTX_COUNT*15-1:0] d_outputs;
    reg  [`APEX_CTX_COUNT-1:0]    d_running, d_cs_asserted;
    reg  [`APEX_CTX_COUNT*2-1:0]  d_drive, d_oe;
    reg  [14:0]                   d_idle_val, d_mon_claim, d_irq_claim;
    reg                           d_mon_out, d_irq;
    wire [`APEX_CTX_COUNT*4-1:0]  d_samples;
    wire [14:0]                   d_next_gpio;
    wire [7:0]                    d_next_oe;

    apex_gpio_port_driver u_driver (
        .pins(d_pins), .tx_pin_flat(d_tx), .side_pin_flat(d_side),
        .sense_pin_flat(d_sense), .trigger_pin_flat(d_trig), .cs_pin_flat(d_cs),
        .outputs_flat(d_outputs), .running(d_running), .cs_asserted(d_cs_asserted),
        .drive_flat(d_drive), .oe_flat(d_oe), .idle_value(d_idle_val),
        .monitor_claim(d_mon_claim), .monitor_out(d_mon_out),
        .irq_claim(d_irq_claim), .irq(d_irq),
        .samples_flat(d_samples), .next_gpio(d_next_gpio), .next_oe(d_next_oe)
    );

    // ------------------------------------------------------------------------
    // 3. Standalone test of apex_gpio_router
    // ------------------------------------------------------------------------
    reg                           r_clk, r_reset, r_restart, r_do_abort;
    reg  [`APEX_GPIO_TOTAL-1:0]   r_pins;
    reg  [`APEX_CTX_COUNT*5-1:0]  r_tx, r_side, r_sense, r_trig, r_cs;
    reg  [`APEX_CTX_COUNT-1:0]    r_running, r_cs_asserted;
    reg  [`APEX_CTX_COUNT*2-1:0]  r_drive, r_oe;
    reg  [4:0]                    r_targets;
    reg                           r_mon_active, r_mon_out, r_irq;
    reg  [4:0]                    r_mon_pin, r_irq_pin, r_irq_cfg_pin;
    reg  [3:0]                    r_mon_req_pin;
    reg                           r_issue, r_trap, r_ir_is_halt;
    reg  [`APEX_CTX_BITS-1:0]     r_id;
    wire [`APEX_CTX_COUNT*4-1:0]  r_samples;
    wire                          r_conflict, r_mon_conflict, r_irq_conflict;
    wire [14:0]                   r_gpio;
    wire [7:0]                    r_gpio_oe;

    apex_gpio_router u_router (
        .clk(r_clk), .reset(r_reset), .restart(r_restart), .do_abort(r_do_abort),
        .pins(r_pins), .tx_pin_flat(r_tx), .side_pin_flat(r_side),
        .sense_pin_flat(r_sense), .trigger_pin_flat(r_trig), .cs_pin_flat(r_cs),
        .running(r_running), .cs_asserted(r_cs_asserted),
        .drive_flat(r_drive), .oe_flat(r_oe),
        .targets(r_targets), .monitor_active(r_mon_active),
        .monitor_pin(r_mon_pin), .monitor_out(r_mon_out),
        .irq_pin(r_irq_pin), .irq(r_irq),
        .irq_cfg_pin(r_irq_cfg_pin), .mon_req_pin(r_mon_req_pin),
        .issue(r_issue), .trap(r_trap), .ir_is_halt(r_ir_is_halt), .id(r_id),
        .samples_flat(r_samples), .conflict(r_conflict),
        .mon_conflict(r_mon_conflict), .irq_conflict(r_irq_conflict),
        .gpio(r_gpio), .gpio_oe(r_gpio_oe)
    );

    always #5 r_clk = ~r_clk;

    initial begin
        checks = 0;

        // --- Test 1: apex_gpio_alloc ---
        a_tx          = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd8, 5'd0};
        a_side        = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd9, 5'd1};
        a_cs          = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd2};
        a_running     = 5'b00001;
        a_targets     = 5'b00010; // ctx 1 uses G8, G9 -> no overlap with ctx 0 (G0, G1, G2)
        a_mon_active  = 1'b1;
        a_mon_pin     = 5'd12;
        a_irq_pin     = 5'd14;
        a_irq_cfg_pin = 5'd2;
        a_mon_req_pin = 4'd1;
        #1;
        if (a_outputs[0*15 +: 15] !== 15'h0007 || a_occupied !== 15'h1007 ||
            a_conflict || !a_mon_conflict || !a_irq_conflict)
            fail("alloc baseline");
        // Now share pin 8 between ctx 1 and ctx 2 -> target-to-target conflict
        a_tx[2*5 +: 5] = 5'd8;
        a_targets = 5'b00110;
        #1;
        if (!a_conflict) fail("alloc multi-target conflict");
        // Dedicated input G15..G19 never appears in outputs
        a_tx[3*5 +: 5] = 5'd15;
        #1;
        if (a_outputs[3*15 +: 15] !== 15'd0) fail("alloc G15 must have 0 output bit");
        checks = checks + 1;

        // --- Test 2: apex_gpio_port_driver ---
        d_pins        = 20'b10101_1111111_10101010;
        d_tx          = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd8, 5'd1};
        d_side        = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd9, 5'd3};
        d_sense       = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd10, 5'd15};
        d_trig        = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd31, 5'd19};
        d_cs          = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd2};
        d_outputs     = {15'd0, 15'd0, 15'd0, 15'h0300, 15'h000E};
        d_running     = 5'b00011;
        d_cs_asserted = 5'b00001;
        d_drive       = {2'd0, 2'd0, 2'd0, 2'b01, 2'b10}; // ctx0 side=1 (G3), ctx1 tx=1 (G8)
        d_oe          = {2'd0, 2'd0, 2'd0, 2'b01, 2'b11}; // ctx0 tx+side OE (G1,G3) + CS (G2)
        d_idle_val    = 15'h0200; // G9 was idle high
        d_mon_claim   = 15'h0010; // G4
        d_mon_out     = 1'b1;
        d_irq_claim   = 15'h4000; // G14
        d_irq         = 1'b1;
        #1;
        // Read port check: ctx0 tx=G1(1), side=G3(1), sense=G15(1), trig=G19(1) -> 4'b1111
        // ctx1 tx=G8(0 forced!), side=G9(0 forced!), sense=G10(0 forced!), trig=31(0) -> 4'b0000
        if (d_samples[0*4 +: 4] !== 4'b1111 || d_samples[1*4 +: 4] !== 4'b0000)
            fail("driver read samples");
        // Write & dynamic OE check:
        // next_oe[7:0]: G1,G2,G3,G4 -> 8'b0001_1110 = 8'h1E
        // next_gpio: G3=1, G4(mon)=1, G8=1, G9(idle preserved)=1, G14(irq)=1 -> 15'h4318
        if (d_next_oe !== 8'h1E || d_next_gpio !== 15'h4318)
            fail("driver next_gpio / next_oe");
        // Dynamic OE drop on G1 (tx) while keeping CS (G2)
        d_oe[1:0] = 2'b10;
        #1;
        if (d_next_oe !== 8'h1C) fail("driver dynamic OE toggle 1->0");
        checks = checks + 1;

        // --- Test 3: apex_gpio_router ---
        r_clk = 0; r_reset = 1; r_restart = 0; r_do_abort = 0;
        r_pins = 20'd0;
        r_tx          = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd8, 5'd0};
        r_side        = {`APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, `APEX_GPIO_NONE, 5'd1};
        r_sense       = {5{`APEX_GPIO_NONE}};
        r_trig        = {5{`APEX_GPIO_NONE}};
        r_cs          = {5{`APEX_GPIO_NONE}};
        r_running     = 5'b00011;
        r_cs_asserted = 5'b00000;
        r_drive       = {2'd0, 2'd0, 2'd0, 2'b01, 2'b01}; // ctx0 G0=1, ctx1 G8=1
        r_oe          = {2'd0, 2'd0, 2'd0, 2'b01, 2'b01}; // ctx0 G0 OE=1
        r_targets     = 5'd0;
        r_mon_active  = 0; r_mon_out = 0; r_irq = 0;
        r_mon_pin     = `APEX_GPIO_NONE; r_irq_pin = `APEX_GPIO_NONE;
        r_irq_cfg_pin = `APEX_GPIO_NONE; r_mon_req_pin = 4'd0;
        r_issue = 0; r_trap = 0; r_ir_is_halt = 0; r_id = 3'd0;

        @(negedge r_clk);
        if (r_gpio !== 15'd0 || r_gpio_oe !== 8'd0) fail("router reset");
        r_reset = 0;

        @(posedge r_clk); #1;
        if (r_gpio !== 15'h0101 || r_gpio_oe !== 8'h01) fail("router active drive");

        // Dynamic OE release on G0 while active
        r_oe[1:0] = 2'b00;
        @(posedge r_clk); #1;
        if (r_gpio_oe !== 8'h00) fail("router dynamic OE release");

        // Normal HALT on ctx 1 retains idle_value on G8 (dedicated output)
        r_id = 3'd1; r_ir_is_halt = 1'b1; r_issue = 1'b1;
        @(posedge r_clk); #1;
        r_issue = 1'b0; r_ir_is_halt = 1'b0;
        r_running[1] = 1'b0;
        @(posedge r_clk); #1;
        if (r_gpio[8] !== 1'b1) fail("router idle_value retention on G8 after HALT");

        // ABORT synchronously clears gpio, gpio_oe, and idle_value on that exact clock edge
        r_oe[1:0] = 2'b01;
        @(posedge r_clk); #1;
        if (r_gpio_oe !== 8'h01) fail("router pre-abort OE");
        r_do_abort = 1'b1;
        @(posedge r_clk); #1;
        r_do_abort = 1'b0;
        if (r_gpio !== 15'd0 || r_gpio_oe !== 8'd0) fail("router ABORT immediate clear");
        // Verify idle_value on G8 stayed 0 on the cycle after ABORT
        @(posedge r_clk); #1;
        if (r_gpio[8] !== 1'b0) fail("router ABORT cleared idle_value");
        checks = checks + 1;

        $display("PASS: tb_apex_gpio (%0d checks across alloc, driver, router)", checks);
        $finish;
    end
endmodule
`default_nettype wire
