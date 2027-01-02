`timescale 1ns/1ps
`default_nettype none
`include "apex_config.vh"
`include "apex_isa.vh"

// Structural core integrating fetch arbiter, ALU, decoder, packet store,
// shared registers, event controller, monitor, GPIO router, and 5 wave FSMs.
module apex_core (
    input  wire                              clk,
    input  wire                              rst_n,
    input  wire                              ena,
    input  wire                              request,
    input  wire                              consume,
    input  wire [`APEX_SPI_BODY_BITS-1:0]    body,
    input  wire [4:0]                        body_bytes,
    output wire                              reply_valid,
    output wire [`APEX_SPI_BODY_BITS-1:0]    reply,
    output wire                              quiescent,
    output wire                              fetch,
    output wire [`APEX_PC_BITS-1:0]          pc,
    input  wire                              restart,
    input  wire                              instruction_valid,
    input  wire [`APEX_PC_BITS-1:0]          entry_pc,
    input  wire [`APEX_INST_BITS-1:0]        ir,
    input  wire [`APEX_GPIO_TOTAL-1:0]       pins,
    output wire [`APEX_OUT_PIN_COUNT-1:0]    gpio,
    output wire [`APEX_GPIO_BIDIR_COUNT-1:0] gpio_oe
);
    wire reset = !ena || !rst_n;

    // Preserved hierarchical debug/coverage probe wires
    wire issue;
    wire [`APEX_CTX_BITS-1:0] id;
    wire [`APEX_CTX_COUNT-1:0] running;
    wire [`APEX_CTX_COUNT-1:0] timed;
    wire [`APEX_SLOT_COUNT-1:0] used;

    // Decoded host command wires
    wire [7:0] cmd, tag, len, mask, flags;
    wire [`APEX_ADDR_BITS-1:0] addr;
    wire [127:0] payload;
    wire [3:0] dst;
    wire [1:0] sid, reg_index;
    wire [4:0] selected_targets;
    wire stripe;
    wire hit_submit, hit_cfg_write, hit_cfg_read, hit_pins_ext_write, hit_pins_ext_read;
    wire hit_state_read, hit_slot_space, hit_slot_read, hit_slot_release;
    wire hit_snapshot, hit_irq_cfg, hit_evt_clr, hit_abort, hit_scratch_read, hit_scratch_write;
    wire err_frame, err_range, err_cmd;

    // Host bus admitted write pulses
    wire do_submit, do_cfg_write, do_pins_ext_write, do_slot_release;
    wire do_irq_cfg, do_evt_clr, do_abort, do_scratch_write;

    // Shared register & profile buses
    wire booted;
    wire [`APEX_CTX_COUNT*96-1:0] cfg_flat;
    wire [`APEX_CTX_COUNT*5-1:0]  cs_pin_flat, trigger_pin_flat;
    wire [`APEX_CTX_COUNT*32-1:0] acc_flat;
    wire [`APEX_CTX_COUNT*8-1:0]  ip_flat;
    wire [`APEX_CTX_COUNT-1:0]    linked, barrier, cs_asserted;
    wire [`APEX_CTX_COUNT*2-1:0]  slot_flat;
    wire [`APEX_CTX_COUNT*5-1:0]  cursor_flat;
    wire [`APEX_CTX_COUNT*3-1:0]  stride_flat;
    wire [31:0] scratch_sel_host, scratch_sel_exec;

    // Extracted per-context profile fields (packed to avoid unpacked-array @* warnings)
    wire [`APEX_CTX_COUNT*5-1:0]  tx_pin_flat, side_pin_flat, sense_pin_flat;
    wire [`APEX_CTX_COUNT*16-1:0] period_flat, high0_flat, high1_flat, deadline_flat;

    // Packet store signals
    wire [2:0] credits;
    wire [`APEX_SLOT_BITS-1:0] free_slot;
    wire duplicate_tag, slot_tag_match, slot_finished_job;
    wire [7:0] slot_status, slot_out_size, slot_detail, job_owner_tag;
    wire [`APEX_CTX_COUNT-1:0] slot_finished_vec, slot_failed_vec;
    wire [`APEX_SLOT_BITS_WIDE-1:0] slot_packet;
    wire more, job_read_only;
    wire [4:0] job_size;
    wire [7:0] current_byte;
    wire [15:0] pair_data;
    wire [`APEX_SLOT_COUNT*5-1:0] participants_flat, finished_flat, failed_flat;

    // Events & monitor signals
    wire [`APEX_EVENT_COUNT-1:0] events, irq_mask;
    wire [4:0] irq_pin, monitor_pin, monitor_pin_report, monitor_src;
    wire irq, monitor_active, monitor_out;
    wire [26:0] monitor_bus = {events, irq, timed, running};

    // Wave engine & GPIO signals
    wire [`APEX_CTX_COUNT-1:0] wave_error, got, together;
    wire [`APEX_CTX_COUNT*2-1:0] drive_flat, oe_flat;
    wire [`APEX_CTX_COUNT*8-1:0] received_flat;
    wire [`APEX_CTX_COUNT*4-1:0] samples_flat;
    wire conflict, mon_conflict, irq_conflict;

    // Decoder & ALU signals
    wire [31:0] alu_result, dec_value;
    wire alu_bad, dec_write_acc, dec_jump, dec_bad, trap, wave_issue;

    // Host context mux (for dst in 0..4)
    reg [95:0] ctx_cfg_sel;
    reg [4:0]  ctx_cs_pin_sel, ctx_trigger_pin_sel;
    reg [7:0]  ctx_ip_sel;
    reg [4:0]  ctx_cursor_sel;
    reg [1:0]  ctx_slot_sel;
    reg [31:0] ctx_acc_sel;
    always @* begin
        case (dst)
            4'd0: begin
                ctx_cfg_sel         = cfg_flat[0*96 +: 96];
                ctx_cs_pin_sel      = cs_pin_flat[0*5 +: 5];
                ctx_trigger_pin_sel = trigger_pin_flat[0*5 +: 5];
                ctx_ip_sel          = ip_flat[0*8 +: 8];
                ctx_cursor_sel      = cursor_flat[0*5 +: 5];
                ctx_slot_sel        = slot_flat[0*2 +: 2];
                ctx_acc_sel         = acc_flat[0*32 +: 32];
            end
            4'd1: begin
                ctx_cfg_sel         = cfg_flat[1*96 +: 96];
                ctx_cs_pin_sel      = cs_pin_flat[1*5 +: 5];
                ctx_trigger_pin_sel = trigger_pin_flat[1*5 +: 5];
                ctx_ip_sel          = ip_flat[1*8 +: 8];
                ctx_cursor_sel      = cursor_flat[1*5 +: 5];
                ctx_slot_sel        = slot_flat[1*2 +: 2];
                ctx_acc_sel         = acc_flat[1*32 +: 32];
            end
            4'd2: begin
                ctx_cfg_sel         = cfg_flat[2*96 +: 96];
                ctx_cs_pin_sel      = cs_pin_flat[2*5 +: 5];
                ctx_trigger_pin_sel = trigger_pin_flat[2*5 +: 5];
                ctx_ip_sel          = ip_flat[2*8 +: 8];
                ctx_cursor_sel      = cursor_flat[2*5 +: 5];
                ctx_slot_sel        = slot_flat[2*2 +: 2];
                ctx_acc_sel         = acc_flat[2*32 +: 32];
            end
            4'd3: begin
                ctx_cfg_sel         = cfg_flat[3*96 +: 96];
                ctx_cs_pin_sel      = cs_pin_flat[3*5 +: 5];
                ctx_trigger_pin_sel = trigger_pin_flat[3*5 +: 5];
                ctx_ip_sel          = ip_flat[3*8 +: 8];
                ctx_cursor_sel      = cursor_flat[3*5 +: 5];
                ctx_slot_sel        = slot_flat[3*2 +: 2];
                ctx_acc_sel         = acc_flat[3*32 +: 32];
            end
            4'd4: begin
                ctx_cfg_sel         = cfg_flat[4*96 +: 96];
                ctx_cs_pin_sel      = cs_pin_flat[4*5 +: 5];
                ctx_trigger_pin_sel = trigger_pin_flat[4*5 +: 5];
                ctx_ip_sel          = ip_flat[4*8 +: 8];
                ctx_cursor_sel      = cursor_flat[4*5 +: 5];
                ctx_slot_sel        = slot_flat[4*2 +: 2];
                ctx_acc_sel         = acc_flat[4*32 +: 32];
            end
            default: begin
                ctx_cfg_sel         = 96'd0;
                ctx_cs_pin_sel      = `APEX_GPIO_NONE;
                ctx_trigger_pin_sel = `APEX_GPIO_NONE;
                ctx_ip_sel          = 8'd0;
                ctx_cursor_sel      = 5'd0;
                ctx_slot_sel        = 2'd0;
                ctx_acc_sel         = 32'd0;
            end
        endcase
    end

    // Active execution context mux (for id in 0..4)
    reg [31:0] acc_id;
    reg [7:0]  ip_id;
    reg [1:0]  slot_id;
    reg [4:0]  cursor_id;
    reg [2:0]  stride_id;
    reg        linked_id;
    reg [4:0]  tx_id, side_id, sense_id, cs_id, trigger_id;
    reg [3:0]  samples_id;
    reg [15:0] period_id, high0_id, high1_id;
    always @* begin
        case (id)
            3'd0: begin
                acc_id     = acc_flat[0*32 +: 32];
                ip_id      = ip_flat[0*8 +: 8];
                slot_id    = slot_flat[0*2 +: 2];
                cursor_id  = cursor_flat[0*5 +: 5];
                stride_id  = stride_flat[0*3 +: 3];
                linked_id  = linked[0];
                tx_id      = tx_pin_flat[0*5 +: 5];
                side_id    = side_pin_flat[0*5 +: 5];
                sense_id   = sense_pin_flat[0*5 +: 5];
                cs_id      = cs_pin_flat[0*5 +: 5];
                trigger_id = trigger_pin_flat[0*5 +: 5];
                samples_id = samples_flat[0*4 +: 4];
                period_id  = period_flat[0*16 +: 16];
                high0_id   = high0_flat[0*16 +: 16];
                high1_id   = high1_flat[0*16 +: 16];
            end
            3'd1: begin
                acc_id     = acc_flat[1*32 +: 32];
                ip_id      = ip_flat[1*8 +: 8];
                slot_id    = slot_flat[1*2 +: 2];
                cursor_id  = cursor_flat[1*5 +: 5];
                stride_id  = stride_flat[1*3 +: 3];
                linked_id  = linked[1];
                tx_id      = tx_pin_flat[1*5 +: 5];
                side_id    = side_pin_flat[1*5 +: 5];
                sense_id   = sense_pin_flat[1*5 +: 5];
                cs_id      = cs_pin_flat[1*5 +: 5];
                trigger_id = trigger_pin_flat[1*5 +: 5];
                samples_id = samples_flat[1*4 +: 4];
                period_id  = period_flat[1*16 +: 16];
                high0_id   = high0_flat[1*16 +: 16];
                high1_id   = high1_flat[1*16 +: 16];
            end
            3'd2: begin
                acc_id     = acc_flat[2*32 +: 32];
                ip_id      = ip_flat[2*8 +: 8];
                slot_id    = slot_flat[2*2 +: 2];
                cursor_id  = cursor_flat[2*5 +: 5];
                stride_id  = stride_flat[2*3 +: 3];
                linked_id  = linked[2];
                tx_id      = tx_pin_flat[2*5 +: 5];
                side_id    = side_pin_flat[2*5 +: 5];
                sense_id   = sense_pin_flat[2*5 +: 5];
                cs_id      = cs_pin_flat[2*5 +: 5];
                trigger_id = trigger_pin_flat[2*5 +: 5];
                samples_id = samples_flat[2*4 +: 4];
                period_id  = period_flat[2*16 +: 16];
                high0_id   = high0_flat[2*16 +: 16];
                high1_id   = high1_flat[2*16 +: 16];
            end
            3'd3: begin
                acc_id     = acc_flat[3*32 +: 32];
                ip_id      = ip_flat[3*8 +: 8];
                slot_id    = slot_flat[3*2 +: 2];
                cursor_id  = cursor_flat[3*5 +: 5];
                stride_id  = stride_flat[3*3 +: 3];
                linked_id  = linked[3];
                tx_id      = tx_pin_flat[3*5 +: 5];
                side_id    = side_pin_flat[3*5 +: 5];
                sense_id   = sense_pin_flat[3*5 +: 5];
                cs_id      = cs_pin_flat[3*5 +: 5];
                trigger_id = trigger_pin_flat[3*5 +: 5];
                samples_id = samples_flat[3*4 +: 4];
                period_id  = period_flat[3*16 +: 16];
                high0_id   = high0_flat[3*16 +: 16];
                high1_id   = high1_flat[3*16 +: 16];
            end
            3'd4: begin
                acc_id     = acc_flat[4*32 +: 32];
                ip_id      = ip_flat[4*8 +: 8];
                slot_id    = slot_flat[4*2 +: 2];
                cursor_id  = cursor_flat[4*5 +: 5];
                stride_id  = stride_flat[4*3 +: 3];
                linked_id  = linked[4];
                tx_id      = tx_pin_flat[4*5 +: 5];
                side_id    = side_pin_flat[4*5 +: 5];
                sense_id   = sense_pin_flat[4*5 +: 5];
                cs_id      = cs_pin_flat[4*5 +: 5];
                trigger_id = trigger_pin_flat[4*5 +: 5];
                samples_id = samples_flat[4*4 +: 4];
                period_id  = period_flat[4*16 +: 16];
                high0_id   = high0_flat[4*16 +: 16];
                high1_id   = high1_flat[4*16 +: 16];
            end
            default: begin
                acc_id     = 32'd0;
                ip_id      = 8'd0;
                slot_id    = 2'd0;
                cursor_id  = 5'd0;
                stride_id  = 3'd0;
                linked_id  = 1'b0;
                tx_id      = `APEX_GPIO_NONE;
                side_id    = `APEX_GPIO_NONE;
                sense_id   = `APEX_GPIO_NONE;
                cs_id      = `APEX_GPIO_NONE;
                trigger_id = `APEX_GPIO_NONE;
                samples_id = 4'd0;
                period_id  = 16'd0;
                high0_id   = 16'd0;
                high1_id   = 16'd0;
            end
        endcase
    end

    wire [4:0] next_pos = cursor_id + {2'd0, stride_id};
    wire [4:0] targets  = request ? selected_targets : {1'b0, ir[3:0]};

    apex_addr_decode u_addr_decode (
        .body(body),
        .body_bytes(body_bytes),
        .tx_pin_flat(tx_pin_flat),
        .side_pin_flat(side_pin_flat),
        .cs_pin_flat(cs_pin_flat),
        .cmd(cmd),
        .tag(tag),
        .addr(addr),
        .len(len),
        .mask(mask),
        .flags(flags),
        .payload(payload),
        .dst(dst),
        .sid(sid),
        .reg_index(reg_index),
        .selected_targets(selected_targets),
        .stripe(stripe),
        .hit_submit(hit_submit),
        .hit_cfg_write(hit_cfg_write),
        .hit_cfg_read(hit_cfg_read),
        .hit_pins_ext_write(hit_pins_ext_write),
        .hit_pins_ext_read(hit_pins_ext_read),
        .hit_state_read(hit_state_read),
        .hit_slot_space(hit_slot_space),
        .hit_slot_read(hit_slot_read),
        .hit_slot_release(hit_slot_release),
        .hit_snapshot(hit_snapshot),
        .hit_irq_cfg(hit_irq_cfg),
        .hit_evt_clr(hit_evt_clr),
        .hit_abort(hit_abort),
        .hit_scratch_read(hit_scratch_read),
        .hit_scratch_write(hit_scratch_write),
        .err_frame(err_frame),
        .err_range(err_range),
        .err_cmd(err_cmd)
    );

    apex_host_bus u_host_bus (
        .clk(clk),
        .reset(reset),
        .request(request),
        .consume(consume),
        .tag(tag),
        .dst(dst),
        .sid(sid),
        .hit_submit(hit_submit),
        .hit_cfg_write(hit_cfg_write),
        .hit_cfg_read(hit_cfg_read),
        .hit_pins_ext_write(hit_pins_ext_write),
        .hit_pins_ext_read(hit_pins_ext_read),
        .hit_state_read(hit_state_read),
        .hit_slot_space(hit_slot_space),
        .hit_slot_read(hit_slot_read),
        .hit_slot_release(hit_slot_release),
        .hit_snapshot(hit_snapshot),
        .hit_irq_cfg(hit_irq_cfg),
        .hit_evt_clr(hit_evt_clr),
        .hit_abort(hit_abort),
        .hit_scratch_read(hit_scratch_read),
        .hit_scratch_write(hit_scratch_write),
        .err_frame(err_frame),
        .err_range(err_range),
        .err_cmd(err_cmd),
        .booted(booted),
        .running(running),
        .timed(timed),
        .wave_error(wave_error),
        .credits(credits),
        .free_slot(free_slot),
        .used(used),
        .duplicate_tag(duplicate_tag),
        .submit_conflict(conflict),
        .irq_pin_conflict(irq_conflict),
        .slot_tag_match(slot_tag_match),
        .slot_finished_job(slot_finished_job),
        .slot_status(slot_status),
        .slot_out_size(slot_out_size),
        .slot_finished_vec(slot_finished_vec),
        .slot_failed_vec(slot_failed_vec),
        .slot_detail(slot_detail),
        .slot_packet(slot_packet),
        .ctx_cfg_sel(ctx_cfg_sel),
        .ctx_cs_pin_sel(ctx_cs_pin_sel),
        .ctx_trigger_pin_sel(ctx_trigger_pin_sel),
        .ctx_ip_sel(ctx_ip_sel),
        .ctx_cursor_sel(ctx_cursor_sel),
        .ctx_slot_sel(ctx_slot_sel),
        .ctx_acc_sel(ctx_acc_sel),
        .scratch_sel(scratch_sel_host),
        .ip_flat(ip_flat),
        .events(events),
        .irq_mask(irq_mask),
        .irq_pin(irq_pin),
        .monitor_pin_report(monitor_pin_report),
        .monitor_src(monitor_src),
        .reply_valid(reply_valid),
        .reply(reply),
        .do_submit(do_submit),
        .do_cfg_write(do_cfg_write),
        .do_pins_ext_write(do_pins_ext_write),
        .do_slot_release(do_slot_release),
        .do_irq_cfg(do_irq_cfg),
        .do_evt_clr(do_evt_clr),
        .do_abort(do_abort),
        .do_scratch_write(do_scratch_write)
    );

    apex_fetch_arbiter u_fetch_arb (
        .clk(clk),
        .reset(reset),
        .restart(restart),
        .request(request),
        .monitor_active(monitor_active),
        .running(running),
        .timed(timed),
        .barrier(barrier),
        .ip_flat(ip_flat),
        .quiescent(quiescent),
        .fetch(fetch),
        .pc(pc),
        .issue(issue),
        .id(id)
    );

    apex_alu u_alu (
        .sub(ir[11:8]),
        .a(acc_id),
        .imm(ir[7:0]),
        .result(alu_result),
        .bad(alu_bad)
    );

    apex_decoder u_decoder (
        .ir(ir),
        .instruction_valid(instruction_valid),
        .id(id),
        .ip_msb(ip_id[7]),
        .a(acc_id),
        .alu_result(alu_result),
        .alu_bad(alu_bad),
        .more(more),
        .next_pos(next_pos),
        .job_size(job_size),
        .read_only(job_read_only),
        .current_byte(current_byte),
        .scratch_val(scratch_sel_exec),
        .running(running),
        .events(events),
        .wave_error(wave_error),
        .cursor(cursor_id),
        .owner_tag(job_owner_tag),
        .linked(linked_id),
        .ip_at_max(ip_id == 8'd127),
        .tx_pin(tx_id),
        .side_pin(side_id),
        .sense_pin(sense_id),
        .cs_pin(cs_id),
        .trigger_pin(trigger_id),
        .samples(samples_id),
        .period(period_id),
        .high0(high0_id),
        .high1(high1_id),
        .monitor_active(monitor_active),
        .mon_conflict(mon_conflict),
        .fwd_conflict(conflict),
        .issue(issue),
        .value(dec_value),
        .write_acc(dec_write_acc),
        .jump(dec_jump),
        .bad(dec_bad),
        .trap(trap),
        .wave_issue(wave_issue)
    );

    apex_packet_store u_packet_store (
        .clk(clk),
        .reset(reset),
        .do_submit(do_submit),
        .do_slot_release(do_slot_release),
        .do_abort(do_abort),
        .tag(tag),
        .len(len),
        .payload(payload),
        .selected_targets(selected_targets),
        .stripe(stripe),
        .sid(sid),
        .issue(issue),
        .trap(trap),
        .ir(ir),
        .id(id),
        .job_slot(slot_id),
        .byte_pos(cursor_id),
        .next_pos(next_pos),
        .acc_low(acc_id[7:0]),
        .instruction_valid(instruction_valid),
        .ip_msb(ip_id[7]),
        .bad(dec_bad),
        .used(used),
        .credits(credits),
        .free_slot(free_slot),
        .duplicate_tag(duplicate_tag),
        .slot_tag_match(slot_tag_match),
        .slot_finished_job(slot_finished_job),
        .slot_status(slot_status),
        .slot_out_size(slot_out_size),
        .slot_finished_vec(slot_finished_vec),
        .slot_failed_vec(slot_failed_vec),
        .slot_detail(slot_detail),
        .slot_packet(slot_packet),
        .more(more),
        .job_size(job_size),
        .job_read_only(job_read_only),
        .current_byte(current_byte),
        .pair_data(pair_data),
        .job_owner_tag(job_owner_tag),
        .participants_flat(participants_flat),
        .finished_flat(finished_flat),
        .failed_flat(failed_flat)
    );

    apex_shared_regs u_shared_regs (
        .clk(clk),
        .reset(reset),
        .restart(restart),
        .entry_pc(entry_pc),
        .do_submit(do_submit),
        .do_cfg_write(do_cfg_write),
        .do_pins_ext_write(do_pins_ext_write),
        .do_abort(do_abort),
        .do_scratch_write(do_scratch_write),
        .dst(dst),
        .reg_index(reg_index),
        .payload(payload),
        .selected_targets(selected_targets),
        .free_slot(free_slot),
        .stripe(stripe),
        .issue(issue),
        .trap(trap),
        .ir(ir),
        .id(id),
        .dec_value(dec_value),
        .dec_write_acc(dec_write_acc),
        .dec_jump(dec_jump),
        .more(more),
        .job_size(job_size),
        .together(together),
        .got(got),
        .received_flat(received_flat),
        .booted(booted),
        .cfg_flat(cfg_flat),
        .cs_pin_flat(cs_pin_flat),
        .trigger_pin_flat(trigger_pin_flat),
        .acc_flat(acc_flat),
        .ip_flat(ip_flat),
        .linked(linked),
        .running(running),
        .barrier(barrier),
        .cs_asserted(cs_asserted),
        .slot_flat(slot_flat),
        .cursor_flat(cursor_flat),
        .stride_flat(stride_flat),
        .scratch_sel_host(scratch_sel_host),
        .scratch_sel_exec(scratch_sel_exec)
    );

    apex_event_ctrl u_event_ctrl (
        .clk(clk),
        .reset(reset),
        .restart(restart),
        .do_irq_cfg(do_irq_cfg),
        .do_evt_clr(do_evt_clr),
        .do_abort(do_abort),
        .cfg_irq_pin(payload[124:120]),
        .cfg_irq_mask({payload[111:104], payload[119:112]}),
        .clr_mask({payload[119:112], payload[127:120]}),
        .running(running),
        .issue(issue),
        .trap(trap),
        .ir(ir),
        .id(id),
        .events(events),
        .irq_mask(irq_mask),
        .irq_pin(irq_pin),
        .irq(irq)
    );

    apex_monitor u_monitor (
        .clk(clk),
        .reset(reset),
        .do_abort(do_abort),
        .issue(issue),
        .trap(trap),
        .ir(ir),
        .acc_low16(acc_id[15:0]),
        .monitor_bus(monitor_bus),
        .monitor_active(monitor_active),
        .monitor_out(monitor_out),
        .monitor_pin(monitor_pin),
        .monitor_pin_report(monitor_pin_report),
        .monitor_src(monitor_src)
    );

    apex_gpio_router u_gpio_router (
        .clk(clk),
        .reset(reset),
        .restart(restart),
        .do_abort(do_abort),
        .pins(pins),
        .tx_pin_flat(tx_pin_flat),
        .side_pin_flat(side_pin_flat),
        .sense_pin_flat(sense_pin_flat),
        .trigger_pin_flat(trigger_pin_flat),
        .cs_pin_flat(cs_pin_flat),
        .running(running),
        .cs_asserted(cs_asserted),
        .drive_flat(drive_flat),
        .oe_flat(oe_flat),
        .targets(targets),
        .monitor_active(monitor_active),
        .monitor_pin(monitor_pin),
        .monitor_out(monitor_out),
        .irq_pin(irq_pin),
        .irq(irq),
        .irq_cfg_pin(payload[124:120]),
        .mon_req_pin(ir[11:8]),
        .issue(issue),
        .trap(trap),
        .ir_is_halt(ir == `APEX_INST_HALT),
        .id(id),
        .samples_flat(samples_flat),
        .conflict(conflict),
        .mon_conflict(mon_conflict),
        .irq_conflict(irq_conflict),
        .gpio(gpio),
        .gpio_oe(gpio_oe)
    );

    genvar g;
    generate for (g = 0; g < `APEX_CTX_COUNT; g = g + 1) begin: engines
        wire [95:0] cfg_g = cfg_flat[g*96 +: 96];
        assign tx_pin_flat[g*5 +: 5]    = cfg_g[92:88];
        assign side_pin_flat[g*5 +: 5]  = cfg_g[84:80];
        assign sense_pin_flat[g*5 +: 5] = cfg_g[76:72];
        assign period_flat[g*16 +: 16]   = {cfg_g[55:48], cfg_g[63:56]};
        assign high0_flat[g*16 +: 16]    = {cfg_g[39:32], cfg_g[47:40]};
        assign high1_flat[g*16 +: 16]    = {cfg_g[23:16], cfg_g[31:24]};
        assign deadline_flat[g*16 +: 16] = {cfg_g[7:0],   cfg_g[15:8]};

        wire [1:0] slot_g = slot_flat[g*2 +: 2];
        wire [4:0] members = participants_flat[slot_g*5 +: 5];
        wire [4:0] fin_g   = finished_flat[slot_g*5 +: 5];
        wire [4:0] fail_g  = failed_flat[slot_g*5 +: 5];
        wire intact        = !(|(fin_g | fail_g));
        assign together[g] = barrier[g] && intact && ((barrier & members) == members);

        wire [31:0] acc_g = acc_flat[g*32 +: 32];
        apex_wave timing (
            .clk(clk),
            .reset(reset || !running[g]),
            .issue((wave_issue && (id == g)) || together[g]),
            .ir(together[g] ? `APEX_INST_WAVE_SYNC : ir),
            .value((!together[g] && (ir == `APEX_INST_WAVE_PAIR)) ? pair_data : acc_g[15:0]),
            .period(period_flat[g*16 +: 16]),
            .high0(high0_flat[g*16 +: 16]),
            .high1(high1_flat[g*16 +: 16]),
            .timeout(deadline_flat[g*16 +: 16]),
            .samples(samples_flat[g*4 +: 4]),
            .drive(drive_flat[g*2 +: 2]),
            .oe(oe_flat[g*2 +: 2]),
            .busy(timed[g]),
            .error(wave_error[g]),
            .received(got[g]),
            .result(received_flat[g*8 +: 8])
        );
    end endgenerate
endmodule
`default_nettype wire
