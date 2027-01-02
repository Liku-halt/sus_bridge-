`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_memory_map.vh"
`include "apex_host_commands.vh"

module tb_apex_addr_decode;
    reg [`APEX_SPI_BODY_BITS-1:0] body;
    reg [4:0]                     body_bytes;
    reg [`APEX_CTX_COUNT*5-1:0]   tx_pin_flat, side_pin_flat, cs_pin_flat;

    wire [7:0]                 cmd, tag, len, mask, flags;
    wire [`APEX_ADDR_BITS-1:0] addr;
    wire [127:0]               payload;
    wire [3:0]                 dst;
    wire [1:0]                 sid, reg_index;
    wire [4:0]                 selected_targets;
    wire                       stripe;
    wire hit_submit, hit_cfg_write, hit_cfg_read, hit_pins_ext_write, hit_pins_ext_read;
    wire hit_state_read, hit_slot_space, hit_slot_read, hit_slot_release;
    wire hit_snapshot, hit_irq_cfg, hit_evt_clr, hit_abort, hit_scratch_read, hit_scratch_write;
    wire err_frame, err_range, err_cmd;

    apex_addr_decode dut (
        .body(body), .body_bytes(body_bytes),
        .tx_pin_flat(tx_pin_flat), .side_pin_flat(side_pin_flat), .cs_pin_flat(cs_pin_flat),
        .cmd(cmd), .tag(tag), .addr(addr), .len(len), .mask(mask), .flags(flags),
        .payload(payload), .dst(dst), .sid(sid), .reg_index(reg_index),
        .selected_targets(selected_targets), .stripe(stripe),
        .hit_submit(hit_submit), .hit_cfg_write(hit_cfg_write), .hit_cfg_read(hit_cfg_read),
        .hit_pins_ext_write(hit_pins_ext_write), .hit_pins_ext_read(hit_pins_ext_read),
        .hit_state_read(hit_state_read), .hit_slot_space(hit_slot_space),
        .hit_slot_read(hit_slot_read), .hit_slot_release(hit_slot_release),
        .hit_snapshot(hit_snapshot), .hit_irq_cfg(hit_irq_cfg),
        .hit_evt_clr(hit_evt_clr), .hit_abort(hit_abort),
        .hit_scratch_read(hit_scratch_read), .hit_scratch_write(hit_scratch_write),
        .err_frame(err_frame), .err_range(err_range), .err_cmd(err_cmd)
    );

    integer checks;
    task fail;
        input [8*64-1:0] msg;
        begin
            $display("FAIL tb_apex_addr_decode: %0s (ef=%b er=%b ec=%b)",
                     msg, err_frame, err_range, err_cmd);
            $finish;
        end
    endtask

    initial begin
        checks = 0;
        tx_pin_flat   = {5{`APEX_GPIO_NONE}};
        side_pin_flat = {5{`APEX_GPIO_NONE}};
        cs_pin_flat   = {5{`APEX_GPIO_NONE}};

        // Valid SUBMIT group striped 4 bytes across 2 lanes
        body = {`APEX_CMD_SUBMIT, 8'h11, 16'h2E00, 8'd4, 8'h03, 8'd0, `APEX_SUBMIT_STRIPE, 128'd0};
        body_bytes = 5'd12;
        #1;
        if (!hit_submit || err_frame || err_range || err_cmd ||
            selected_targets !== 5'b00011 || !stripe)
            fail("valid striped group submit");
        checks = checks + 1;

        // Unequal stripe length -> err_range
        body = {`APEX_CMD_SUBMIT, 8'h12, 16'h2E00, 8'd3, 8'h03, 8'd0, `APEX_SUBMIT_STRIPE, 128'd0};
        body_bytes = 5'd11;
        #1;
        if (!hit_submit || err_frame || !err_range) fail("unequal stripe range");
        checks = checks + 1;

        // Config write 0x3000 valid vs G15 tx_pin (illegal direction) vs cs_pin conflict
        body = {`APEX_CMD_WRITE, 8'h20, 16'h3000, 8'd12, 24'd0,
                {8'd8, 8'd31, 8'd15, 8'd0, 96'd0}};
        body_bytes = 5'd20;
        #1;
        if (!hit_cfg_write || err_frame || err_range || err_cmd) fail("valid 0x3000 write");
        checks = checks + 1;

        // G15 as data_pin -> err_range
        body = {`APEX_CMD_WRITE, 8'h21, 16'h3000, 8'd12, 24'd0,
                {8'd15, 8'd31, 8'd31, 8'd0, 96'd0}};
        #1;
        if (!hit_cfg_write || !err_range) fail("0x3000 G15 output reject");
        checks = checks + 1;

        // G8 as input_pin -> err_range
        body = {`APEX_CMD_WRITE, 8'h22, 16'h3000, 8'd12, 24'd0,
                {8'd0, 8'd31, 8'd8, 8'd0, 96'd0}};
        #1;
        if (!hit_cfg_write || !err_range) fail("0x3000 G8 input reject");
        checks = checks + 1;

        // cs_pin[0] == 2 conflicts with data_pin == 2 on 0x3000
        cs_pin_flat[0*5 +: 5] = 5'd2;
        body = {`APEX_CMD_WRITE, 8'h23, 16'h3000, 8'd12, 24'd0,
                {8'd2, 8'd31, 8'd31, 8'd0, 96'd0}};
        #1;
        if (!hit_cfg_write || !err_range) fail("0x3000 cs_pin conflict");
        cs_pin_flat[0*5 +: 5] = `APEX_GPIO_NONE;
        checks = checks + 1;

        // 0x300C pins_ext write: cs must be <8 or 31, != tx/side; go must be readable
        tx_pin_flat[0*5 +: 5] = 5'd2;
        body = {`APEX_CMD_WRITE, 8'h24, 16'h300C, 8'd2, 24'd0, {8'd2, 8'd15, 112'd0}};
        body_bytes = 5'd10;
        #1;
        if (!hit_pins_ext_write || !err_range) fail("0x300C cs==tx conflict");
        body = {`APEX_CMD_WRITE, 8'h25, 16'h300C, 8'd2, 24'd0, {8'd8, 8'd15, 112'd0}};
        #1;
        if (!hit_pins_ext_write || !err_range) fail("0x300C cs G8 reject");
        body = {`APEX_CMD_WRITE, 8'h26, 16'h300C, 8'd2, 24'd0, {8'd3, 8'd9, 112'd0}};
        #1;
        if (!hit_pins_ext_write || !err_range) fail("0x300C go G9 reject");
        body = {`APEX_CMD_WRITE, 8'h27, 16'h300C, 8'd2, 24'd0, {8'd3, 8'd19, 112'd0}};
        #1;
        if (!hit_pins_ext_write || err_range || err_cmd) fail("0x300C valid");
        checks = checks + 1;

        // 0x0F04 IRQ cfg G15 reject, G14 accept
        body = {`APEX_CMD_WRITE, 8'h30, `APEX_ADDR_IRQ_CFG, 8'd3, 24'd0, {8'd15, 16'h0001, 104'd0}};
        body_bytes = 5'd11;
        #1;
        if (!hit_irq_cfg || !err_range) fail("0x0F04 G15 reject");
        body = {`APEX_CMD_WRITE, 8'h31, `APEX_ADDR_IRQ_CFG, 8'd3, 24'd0, {8'd14, 16'h0001, 104'd0}};
        #1;
        if (!hit_irq_cfg || err_range || err_cmd) fail("0x0F04 G14 ok");
        checks = checks + 1;

        // 0x0F0C ABORT magic check
        body = {`APEX_CMD_WRITE, 8'h40, `APEX_ADDR_ABORT, 8'd1, 24'd0, {8'h5A, 120'd0}};
        body_bytes = 5'd9;
        #1;
        if (hit_abort || !err_cmd) fail("0x0F0C bad magic must err_cmd");
        body = {`APEX_CMD_WRITE, 8'h41, `APEX_ADDR_ABORT, 8'd1, 24'd0, {`APEX_ABORT_MAGIC, 120'd0}};
        #1;
        if (!hit_abort || err_cmd || err_frame || err_range) fail("0x0F0C valid abort");
        checks = checks + 1;

        // Scratch & snapshot & slot
        body = {`APEX_CMD_READ, 8'h50, 16'h0F18, 8'd4, 24'd0, 128'd0};
        body_bytes = 5'd8;
        #1;
        if (!hit_scratch_read || reg_index !== 2'd2 || err_cmd) fail("scratch read");
        body = {`APEX_CMD_SNAPSHOT, 8'h51, `APEX_ADDR_SNAPSHOT, 8'd16, 24'd0, 128'd0};
        #1;
        if (!hit_snapshot || err_cmd) fail("snapshot");
        body = {`APEX_CMD_RELEASE, 8'h52, 16'h5200, 8'd0, 24'd0, 128'd0};
        #1;
        if (!hit_slot_space || !hit_slot_release || sid !== 2'd2 || err_cmd) fail("slot release");
        checks = checks + 1;

        $display("PASS: tb_apex_addr_decode (%0d checks)", checks);
        $finish;
    end
endmodule
`default_nettype wire
