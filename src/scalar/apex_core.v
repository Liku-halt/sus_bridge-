`timescale 1ns/1ps
`default_nettype none
// Five independently resumable contexts, one fetch port and one decoder.
module apex_core(
    input wire clk, rst_n, ena,
    input wire request, consume,
    input wire [191:0] body,
    input wire [4:0] body_bytes,
    output reg reply_valid,
    output reg [191:0] reply,
    output wire quiescent, fetch,
    output wire [6:0] pc,
    input wire restart, instruction_valid,
    input wire [6:0] entry_pc,
    input wire [15:0] ir,
    input wire [19:0] pins,
    output reg [14:0] gpio,
    output reg [7:0] gpio_oe
);
    localparam OK=1, FRAME=2, COMMAND=3, RANGE=4, BUSY=5, EMPTY=6, FAILED=7;
    wire reset = !ena || !rst_n;
    wire [7:0] cmd = body[191:184];
    wire [7:0] tag = body[183:176];
    wire [15:0] addr = body[175:160];
    wire [7:0] len = body[159:152];
    wire [7:0] mask = body[151:144];
    wire [7:0] profile = body[143:136];
    wire [7:0] flags = body[135:128];
    wire [127:0] payload = body[127:0];
    wire [3:0] dst = addr[11:8];
    wire [1:0] sid = dst[1:0];
    wire [7:0] first = payload[127:120];

    // Context profiles use wire byte order. 31 means disconnected.
    reg [95:0] cfg [0:4];
    reg [31:0] scratch [0:3];
    reg [31:0] acc [0:4];
    reg [7:0] ip [0:4];
    reg [6:0] link [0:4];
    reg [4:0] linked, running, barrier, cs_asserted;
    reg [4:0] cs_pin [0:4], trigger_pin [0:4];
    reg [7:0] loops [0:4];
    reg [1:0] slot [0:4];
    reg [4:0] cursor [0:4];
    reg [2:0] stride [0:4], base [0:4];
    reg [3:0] used;
    reg [127:0] packet [0:3];
    reg [7:0] owner_tag [0:3], detail [0:3];
    reg [4:0] participants [0:3], finished [0:3], failed [0:3], size [0:3];
    reg [3:0] read_only;
    reg booted;
    reg [15:0] events, irq_mask, monitor_left;
    reg [4:0] irq_pin, monitor_pin, monitor_src;
    reg [14:0] idle_value;
    wire irq = |(events & irq_mask);
    wire [4:0] timed, wave_error, got;
    wire [1:0] drive [0:4], oe [0:4];
    wire [7:0] received [0:4];
    wire [4:0] tx [0:4], side [0:4], sense [0:4];
    wire [15:0] period [0:4], high0 [0:4], high1 [0:4], deadline [0:4];
    wire [3:0] samples [0:4];
    wire [14:0] outputs [0:4];
    wire [26:0] monitor_bus = {events,irq,timed,running};

    function [14:0] pin_bit;
        input [4:0] p;
        begin pin_bit = 15'd1 << p; end
    endfunction
    function readable;
        input [4:0] p;
        begin readable = p < 8 || (p >= 15 && p < 20); end
    endfunction
    function [31:0] reverse_bytes;
        input [31:0] x;
        begin reverse_bytes = {x[7:0],x[15:8],x[23:16],x[31:24]}; end
    endfunction
    function [2:0] pop4;
        input [3:0] x;
        begin pop4 = {2'd0,x[0]} + x[1] + x[2] + x[3]; end
    endfunction
    function [127:0] trim;
        input [127:0] x;
        input [4:0] n;
        integer b;
        begin
            trim = 0;
            for (b=0;b<16;b=b+1)
                if (b<n) trim[127-8*b -: 8] = x[127-8*b -: 8];
        end
    endfunction

    // A host access wins against issue. An unretired instruction is refetched.
    reg [2:0] rr, id, pick;
    reg pending, found;
    integer i, candidate;
    always @* begin
        pick=0;
        found=0;
        for (i=0;i<5;i=i+1) begin
            candidate=rr+i;
            if (candidate>=5) candidate=candidate-5;
            if (!found && running[candidate] && !timed[candidate] && !barrier[candidate]) begin
                pick=candidate[2:0];
                found=1;
            end
        end
    end
    assign quiescent = !(|running) && !pending && monitor_left==0;
    assign fetch = found && !request && !pending && !reset && !restart;
    assign pc = ip[pick][6:0];
    wire issue = pending && !request && !restart && !reset;
    wire [3:0] op = ir[15:12];
    wire [3:0] sub = ir[11:8];
    wire [7:0] imm = ir[7:0];
    wire [31:0] a = acc[id];
    wire [1:0] job = slot[id];
    wire more = cursor[id] < size[job];
    wire [127:0] current_packet = packet[job];
    wire [4:0] byte_pos = cursor[id];
    wire [6:0] lsb = {~byte_pos[3:0],3'b000};
    wire [7:0] current_byte = current_packet[lsb +: 8];
    wire [4:0] next_pos = byte_pos + stride[id];
    wire [6:0] next_lsb = {~next_pos[3:0],3'b000};
    wire [15:0] pair_data = {current_byte,current_packet[next_lsb +: 8]};
    wire [127:0] updated_packet = (current_packet & ~(128'hff << lsb)) |
                                  ({120'd0,a[7:0]} << lsb);
    wire [4:0] selected_pin = ir[5:4]==0 ? tx[id] :
                              ir[5:4]==1 ? side[id] : ir[5:4]==2 ? sense[id] : trigger_pin[id];
    wire [4:0] selected = cmd==3 && dst==15 ? 5'b10000 : {1'b0,mask[3:0]};
    wire [4:0] targets = request ? selected : {1'b0,ir[3:0]};
    wire [2:0] lanes = pop4(mask[3:0]);
    wire stripe = flags==1;
    wire unequal = (lanes==2 && len[0]) ||
                   (lanes==3 && len!=3 && len!=6 && len!=9 && len!=12 && len!=15) ||
                   (lanes==4 && len[1:0]!=0);
    wire [2:0] credits = pop4(~used);
    wire [1:0] free_slot = !used[0] ? 0 : !used[1] ? 1 : !used[2] ? 2 : 3;
    wire [14:0] monitor_claim = monitor_left!=0 ? pin_bit(monitor_pin) : 0;
    wire [14:0] irq_claim = pin_bit(irq_pin);
    reg [14:0] occupied, claimed;
    reg conflict, duplicate;
    integer j;
    always @* begin
        occupied = monitor_claim;
        duplicate=0;
        for (j=0;j<4;j=j+1)
            if (used[j] && owner_tag[j]==tag) duplicate=1;
        for (j=0;j<5;j=j+1)
            if (running[j]) occupied=occupied | outputs[j];
        claimed=occupied | irq_claim;
        conflict=|(running & targets);
        for (j=0;j<5;j=j+1)
            if (targets[j]) begin
                if (|(claimed & outputs[j])) conflict=1;
                claimed=claimed | outputs[j];
            end
    end

    wire [7:0] data_pin=payload[127:120];
    wire [7:0] clock_pin=payload[119:112];
    wire [7:0] input_pin=payload[111:104];
    wire [7:0] start_pc=payload[103:96];
    wire config_ok=(data_pin<15 || data_pin==31) &&
                   (clock_pin<15 || clock_pin==31) &&
                   (data_pin!=clock_pin || data_pin==31) &&
                   (input_pin<8 || (input_pin>=15 && input_pin<20) || input_pin==31) &&
                   (start_pc<128 || start_pc==255);

    // A single combinational decoder. Backpressure is implemented by sleeping
    // contexts and failed reservations, never by repeating a committed write.
    reg [31:0] value;
    reg write_acc, jump, bad;
    wire [14:0] mon_target = pin_bit({1'b0,sub});
    always @* begin
        value=0;
        write_acc=0;
        jump=0;
        bad=0;
        case (op)
            0: case (ir[11:0])
                0,1,5,6: bad=0;
                2: bad=!linked[id];
                3: begin
                    bad=!more;
                    write_acc=1;
                    value=current_byte;
                end
                4: bad=!more || read_only[job];
                7: begin write_acc=1; value=id; end
                8: begin write_acc=1; value=size[job]; end
                9: begin
                    bad=!more || id!=4;
                    write_acc=1;
                    value={a[23:0],current_byte};
                end
                10,11: bad=cs_pin[id]>=8;
                12,13: begin
                    bad=tx[id]>=8;
                    write_acc=1;
                    value={a[30:0],ir[0] && samples[id][0]};
                end
                default: bad=1;
            endcase
            1: begin write_acc=1; value=ir[11:0]; end
            2: begin
                write_acc=1;
                case(sub)
                    0: value=a+imm;
                    1: value=a-imm;
                    2: value=a&imm;
                    3: value=a|imm;
                    4: value=a^imm;
                    5: begin value=a<<imm[4:0]; bad=imm>31; end
                    6: begin value=a>>imm[4:0]; bad=imm>31; end
                    7: value=a==imm;
                    default: bad=1;
                endcase
            end
            3: begin
                bad=sub>1 || (sub==1 && imm>3);
                write_acc=sub==0;
                case (imm)
                    0,1,2,3: value=scratch[imm[1:0]];
                    4: value=running;
                    5: value=events;
                    6: value=wave_error[id];
                    7: value=cursor[id];
                    8: begin value=samples[id][2]; bad=sub!=0 || !readable(sense[id]); end
                    9: value=owner_tag[job];
                    default: bad=1;
                endcase
            end
            4: begin
                bad=imm[7];
                case(sub)
                    0: jump=1;
                    1: jump=a==0;
                    2: jump=a!=0;
                    3: jump=more;
                    4: jump=!more;
                    5: jump=wave_error[id];
                    6: begin jump=1; bad=imm[7] || linked[id] || ip[id]==127; end
                    default: bad=1;
                endcase
            end
            5: begin
                bad=imm[7:6]!=0 || imm[3:0]!=0 || (imm[5:4]==3 && sub<5) || sub>6;
                if (sub<4)
                    bad=bad || imm[5] || selected_pin>=15 || (sub>=2 && selected_pin>=8);
                else begin
                    bad=bad || !readable(selected_pin);
                    write_acc=sub==4;
                    value=samples[id][imm[5:4]];
                end
            end
            6: bad=ir[11:0]==0;
            7: begin
                bad=imm!=0 || sub>10 || period[id]<8 || (sub!=3 && tx[id]==31);
                if (sub==5 || sub==10) bad=bad || period[id][0];
                if (sub==6) bad=bad || !more || next_pos>=size[job];
                if (sub==1 || (sub>=7 && sub<=9)) bad=bad || side[id]==31 || period[id][0];
                if (sub==3) bad=bad || !readable(sense[id]);
                if (sub==2 || sub==4 || sub==6)
                    bad=bad || (sub==4 && id!=4) || high0[id]==0 || high1[id]==0 ||
                        high0[id]>=period[id] || high1[id]>=period[id];
            end
            8: bad=sub>1 || imm>15;
            9: bad=sub==15 || imm>26 || a[15:0]==0 || monitor_left!=0 ||
                   |(mon_target & (occupied|irq_claim));
            10: bad=id!=4 || ir[11:4]!=0 || ir[3:0]==0 || conflict;
            11: bad=sub!=0;
            12: bad=sub!=0 || imm[7];
            13: bad=sub!=0 || imm==0;
            default: bad=1;
        endcase
    end
    wire trap = !instruction_valid || ip[id][7] || bad || op==13;
    wire wave_issue = issue && !trap && (op==5 || op==6 || (op==7 && sub!=10) || ir==12);
    wire [4:0] together;
    genvar g;
    generate for (g=0;g<5;g=g+1) begin: engines
        assign tx[g]=cfg[g][92:88];
        assign side[g]=cfg[g][84:80];
        assign sense[g]=cfg[g][76:72];
        assign period[g]={cfg[g][55:48],cfg[g][63:56]};
        assign high0[g]={cfg[g][39:32],cfg[g][47:40]};
        assign high1[g]={cfg[g][23:16],cfg[g][31:24]};
        assign deadline[g]={cfg[g][7:0],cfg[g][15:8]};
        assign outputs[g]=pin_bit(tx[g]) | pin_bit(side[g]) | pin_bit(cs_pin[g]);
        assign samples[g] = {trigger_pin[g]<20 ? pins[trigger_pin[g]] : 1'b0,
                             sense[g]<20 ? pins[sense[g]] : 1'b0,
                             side[g]<8 ? pins[side[g]] : 1'b0,
                             tx[g]<8 ? pins[tx[g]] : 1'b0};
        wire [4:0] members = participants[slot[g]];
        // Until the first retirement every member is still bound to this
        // slot. A retired member's bit may now belong to an unrelated job.
        wire intact = !(|(finished[slot[g]] | failed[slot[g]]));
        assign together[g] = barrier[g] && intact && (barrier & members)==members;
        apex_wave timing(.clk(clk),.reset(reset || !running[g]),
            .issue((wave_issue && id==g) || together[g]),
            .ir(together[g] ? 16'h7a00 : ir),
            .value(!together[g] && ir==16'h7600 ? pair_data : acc[g][15:0]),
            .period(period[g]),.high0(high0[g]),.high1(high1[g]),
            .timeout(deadline[g]),.samples(samples[g]),
            .drive(drive[g]),.oe(oe[g]),.busy(timed[g]),
            .error(wave_error[g]),.received(got[g]),.result(received[g]));
    end endgenerate

    // Registered routing prevents decoder transitions from reaching pads.
    reg [14:0] next_gpio, next_oe;
    integer p;
    always @* begin
        next_gpio=idle_value;
        next_oe=0;
        for (p=0;p<5;p=p+1) begin
            if (running[p]) begin
                // Preserve a dedicated output's previous idle level until
                // firmware explicitly drives it, especially between UART jobs.
                next_gpio=(next_gpio & ~outputs[p]) |
                    (idle_value & outputs[p] & 15'h7f00 &
                     ~(oe[p][0] ? pin_bit(tx[p]) : 15'd0) &
                     ~(oe[p][1] ? pin_bit(side[p]) : 15'd0)) |
                    (drive[p][0] ? pin_bit(tx[p]) : 0) |
                    (drive[p][1] ? pin_bit(side[p]) : 0);
                next_oe=next_oe | (oe[p][0] ? pin_bit(tx[p]) : 0) |
                                  (oe[p][1] ? pin_bit(side[p]) : 0) |
                                  (cs_asserted[p] ? pin_bit(cs_pin[p]) : 0);
            end
        end
        next_gpio=(next_gpio & ~(irq_claim|monitor_claim)) |
                  (irq ? irq_claim : 0) | (monitor_bus[monitor_src] ? monitor_claim : 0);
        next_oe=next_oe | monitor_claim | irq_claim;
    end

    task respond;
        input [7:0] status;
        input [7:0] which;
        input [7:0] n;
        input [127:0] bytes;
        begin
            reply <= {status,tag,which,5'b0,credits,n,24'b0,bytes};
            reply_valid <= 1;
        end
    endtask
    task launch;
        input [4:0] group;
        input [1:0] index;
        input interleave;
        integer h;
        reg [2:0] rank;
        begin
            rank=0;
            participants[index]<=group;
            finished[index]<=0;
            failed[index]<=0;
            detail[index]<=0;
            read_only[index]<=!interleave && pop4(group[3:0])>1;
            for (h=0;h<5;h=h+1) begin
                if (group[h]) begin
                    running[h]<=1;
                    barrier[h]<=0;
                    cs_asserted[h]<=0;
                    slot[h]<=index;
                    linked[h]<=0;
                    ip[h]<=cfg[h][71:64]==255 ? {1'b0,entry_pc} : cfg[h][71:64];
                    cursor[h]<=interleave ? rank : 0;
                    base[h]<=interleave ? rank : 0;
                    stride[h]<=interleave ? pop4(group[3:0]) : 1;
                    loops[h]<=0;
                    acc[h]<=0;
                    rank=rank+1'b1;
                end
            end
        end
    endtask
    wire [1:0] reg_index = addr[3:2];
    wire [3:0] slot_mask = 4'b0001 << sid;
    wire finished_job = (finished[sid] | failed[sid])==participants[sid];
    wire [7:0] slot_status = !finished_job ? BUSY : |failed[sid] ? FAILED : OK;
    wire [7:0] out_size = finished_job ? {3'b0,size[sid]} : 0;
    wire [7:0] next_pc = ip[id]+1'b1;
    integer c;
    always @(posedge clk) begin
        if (reset) begin
            booted<=0;
            pending<=0;
            id<=0;
            rr<=0;
            running<=0;
            barrier<=0;
            cs_asserted<=0;
            used<=0;
            reply_valid<=0;
            events<=0;
            irq_mask<=0;
            irq_pin<=31;
            monitor_left<=0;
            monitor_src<=0;
            monitor_pin<=31;
            idle_value<=0;
            gpio<=0;
            gpio_oe<=0;
            for (c=0;c<4;c=c+1) scratch[c]<=0;
            for (c=0;c<5;c=c+1) begin
                cfg[c]<={8'd31,8'd31,8'd31,8'hff,64'd0};
                cs_pin[c]<=31;
                trigger_pin[c]<=31;
                ip[c]<=0;
                cursor[c]<=0;
                slot[c]<=0;
                acc[c]<=0;
            end
        end else begin
            gpio<=next_gpio;
            gpio_oe<=next_oe[7:0];
            if (monitor_left!=0) monitor_left<=monitor_left-1'b1;
            if (consume) reply_valid<=0;
            if (restart) begin
                booted<=1;
                rr<=0;
                events<=0;
                idle_value<=0;
            end
            pending<=fetch;
            if (fetch) id<=pick;
            for (c=0;c<5;c=c+1) begin
                if (together[c]) barrier[c]<=0;
                if (running[c] && got[c]) acc[c]<={24'd0,received[c]};
            end
            if (request) begin
                if (cmd==3) begin
                    if (len<1 || len>16 || body_bytes!=8+len || flags>1 ||
                        profile!=0 || mask[7:4]!=0) respond(FRAME,255,0,0);
                    else if (addr[15:12]!=2 || addr[7:0]!=0 ||
                        (dst<4 && mask!=(8'd1<<dst)) ||
                        (dst>=4 && dst!=14 && dst!=15) ||
                        (dst==14 && mask==0) || (dst==15 && mask!=0) ||
                        (stripe && (dst!=14 || unequal)))
                        respond(RANGE,255,0,0);
                    else if (!booted) respond(EMPTY,255,0,0);
                    else if (duplicate || credits==0 || conflict) respond(BUSY,255,0,0);
                    else begin
                        used[free_slot]<=1;
                        owner_tag[free_slot]<=tag;
                        packet[free_slot]<=trim(payload,len[4:0]);
                        size[free_slot]<=len[4:0];
                        launch(selected,free_slot,stripe);
                        reply_valid<=1;
                        reply<={8'd1,tag,6'd0,free_slot,5'd0,credits-3'd1,160'd0};
                    end
                end else if (mask!=0 || profile!=0 || flags!=0 ||
                     (cmd==2 ? (len>16 || body_bytes!=8+len) : body_bytes!=8))
                    respond(FRAME,255,0,0);
                else if (addr[15:12]==3 && dst<=4 && addr[7:0]==0 && len==12) begin
                    if (cmd==1) respond(OK,255,12,{cfg[dst],32'd0});
                    else if (cmd!=2) respond(COMMAND,255,0,0);
                    else if (running[dst]) respond(BUSY,255,0,0);
                    else if (!config_ok || (cs_pin[dst]<8 &&
                             (cs_pin[dst]==data_pin || cs_pin[dst]==clock_pin))) respond(RANGE,255,0,0);
                    else begin
                        cfg[dst]<=payload[127:32];
                        respond(OK,255,0,0);
                    end
                end else if (addr[15:12]==3 && dst<=4 && addr[7:0]==12 && len==2) begin
                    if (cmd==1)
                        respond(OK,255,2,{3'b0,cs_pin[dst],3'b0,trigger_pin[dst],112'b0});
                    else if (cmd!=2) respond(COMMAND,255,0,0);
                    else if (running[dst]) respond(BUSY,255,0,0);
                    else if ((data_pin!=31 && (data_pin>=8 || data_pin==tx[dst] || data_pin==side[dst])) ||
                             (clock_pin!=31 && (clock_pin>=20 || !readable(clock_pin[4:0]))))
                        respond(RANGE,255,0,0);
                    else begin
                        cs_pin[dst]<=data_pin[4:0];
                        trigger_pin[dst]<=clock_pin[4:0];
                        respond(OK,255,0,0);
                    end
                end else if (addr[15:12]==3 && dst<=4 && addr[7:0]==4 && len==8 && cmd==1)
                    respond(OK,255,8,{ip[dst],3'd0,cursor[dst],6'd0,slot[dst],5'd0,
                            wave_error[dst],timed[dst],running[dst],reverse_bytes(acc[dst]),64'd0});
                else if (addr[15:12]==5 && dst<4 && addr[7:0]==0) begin
                    if (!used[sid]) respond(EMPTY,255,0,0);
                    else if (tag!=owner_tag[sid]) respond(RANGE,255,0,0);
                    else if (cmd==1 && len==16) begin
                        reply_valid<=1;
                        reply<={slot_status,tag,6'd0,sid,5'd0,credits,out_size,
                               3'd0,finished[sid],3'd0,failed[sid],detail[sid],
                               (finished_job ? packet[sid] : 128'd0)};
                    end else if (cmd==4 && len==0) begin
                        if (!finished_job) respond(BUSY,255,0,0);
                        else begin
                            used<=used & ~slot_mask;
                            reply_valid<=1;
                            reply<={8'd1,tag,6'd0,sid,5'd0,credits+3'd1,160'd0};
                        end
                    end else respond(COMMAND,255,0,0);
                end else if (cmd==6 && addr==16'h0f00 && len==16)
                    respond(OK,255,16,{3'd0,running,3'd0,timed,events[7:0],events[15:8],
                        4'd0,used,3'd0,irq_pin,3'd0,(monitor_left==0 ? 5'd31 : monitor_pin),
                        3'd0,monitor_src,ip[0],ip[1],ip[2],ip[3],ip[4],7'd0,booted,
                        irq_mask[7:0],irq_mask[15:8]});
                else if (cmd==2 && addr==16'h0f04 && len==3) begin
                    if (first>=15 && first!=31) respond(RANGE,255,0,0);
                    else if (|(occupied & pin_bit(first[4:0]))) respond(BUSY,255,0,0);
                    else begin
                        irq_pin<=first[4:0];
                        irq_mask<={payload[111:104],payload[119:112]};
                        respond(OK,255,0,0);
                    end
                end else if (cmd==2 && addr==16'h0f08 && len==2) begin
                    events<=events & ~{payload[119:112],first};
                    respond(OK,255,0,0);
                end else if (cmd==2 && addr==16'h0f0c && len==1 && first==8'ha5) begin
                    running<=0;
                    cs_asserted<=0;
                    barrier<=0;
                    monitor_left<=0;
                    idle_value<=0;
                    gpio<=0;
                    gpio_oe<=0;
                    events<=events | ({11'd0,running}<<5);
                    for (c=0;c<4;c=c+1)
                        if (used[c] && (finished[c]|failed[c])!=participants[c]) begin
                            failed[c]<=participants[c] & ~finished[c];
                            detail[c]<=8'hfe;
                        end
                    respond(OK,255,0,0);
                end else if (addr[15:4]==12'h0f1 && addr[1:0]==0 && len==4 &&
                             (cmd==1 || cmd==2)) begin
                    if (cmd==1) respond(OK,255,4,{reverse_bytes(scratch[reg_index]),96'd0});
                    else begin
                        scratch[reg_index]<=reverse_bytes(payload[127:96]);
                        respond(OK,255,0,0);
                    end
                end else respond(COMMAND,255,0,0);
            end else if (issue) begin
                rr<=id==4 ? 0 : id+3'd1;
                if (trap || ir==0) begin
                    running[id]<=0;
                    idle_value<=(idle_value & ~outputs[id]) |
                        (!trap && drive[id][0] ? pin_bit(tx[id]) : 0) |
                        (!trap && drive[id][1] ? pin_bit(side[id]) : 0);
                    if (trap) begin
                        failed[job]<=failed[job] | (5'b1<<id);
                        detail[job]<=!instruction_valid || ip[id][7] ? 8'hfc :
                                     bad ? 8'hfd : imm;
                        events[id+5]<=1;
                    end else begin
                        finished[job]<=finished[job] | (5'b1<<id);
                        events[id]<=1;
                    end
                end else begin
                    ip[id]<=next_pc;
                    if (write_acc) acc[id]<=id==4 ? value : {24'b0,value[7:0]};
                    case(op)
                        0: case (ir[11:0])
                            2: begin ip[id]<={1'b0,link[id]}; linked[id]<=0; end
                            4: packet[job]<=updated_packet;
                            5: if (more)
                                cursor[id]<=cursor[id]+stride[id] >= size[job] ?
                                            size[job] : cursor[id]+stride[id];
                            6: cursor[id]<={2'd0,base[id]};
                            10,11: cs_asserted[id]<=!ir[0];
                            default: ;
                        endcase
                        3: if (sub==1) scratch[imm[1:0]]<=a;
                        4: begin
                            if (jump) ip[id]<=imm;
                            if (sub==6) begin link[id]<=next_pc[6:0]; linked[id]<=1; end
                        end
                        7: if (sub==10) barrier[id]<=1;
                        8: events[imm[3:0]]<=sub==0;
                        9: begin
                            monitor_pin<={1'b0,sub};
                            monitor_src<=imm[4:0];
                            monitor_left<=a[15:0];
                        end
                        10: begin
                            running[4]<=0;
                            launch(targets,job,1'b0);
                        end
                        11: loops[id]<=imm;
                        12: begin
                            if (loops[id]!=0) loops[id]<=loops[id]-1'b1;
                            if (loops[id]>1) ip[id]<=imm;
                        end
                        default: ;
                    endcase
                end
            end
        end
    end
endmodule
`default_nettype wire
