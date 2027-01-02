`include "test/coverage.vh"
    task fail;
        input [8*80-1:0] message;
        begin
            $display("FAIL %0s at %0t after %0d checks, rx=%h",message,$time,checks,rx);
            $finish;
        end
    endtask
    `include "test/spi_host.vh"

    task send;
        input [7:0] op, tag;
        input [15:0] addr;
        input [7:0] len, mask, flags;
        input [127:0] data;
        input [7:0] status;
        begin
            frame({op,tag,addr,len,mask,8'd0,flags,data},
                (op==2 || op==3 || op==5) ? 8+len : 8,0,0);
            frame(0,24,0,0);
            if (rx[207:192] !== {status,tag} || rx[15:0] !== checksum(rx[207:16],24)) begin
                $display("op=%h addr=%h expected status=%h tag=%h",op,addr,status,tag);
                fail("status, tag or CRC");
            end
            checks=checks+1;
        end
    endtask
    task setup;
        input [7:0] who, entry, d, s, r;
        input [15:0] period, timeout;
        input [7:0] status;
        begin
            send(2,8'he1,16'h3000+who*256,12,0,0,
                 {d,s,r,entry,period[7:0],period[15:8],16'h0600,16'h0c00,
                  timeout[7:0],timeout[15:8],32'd0},status);
        end
    endtask
    task submit;
        input [7:0] who, tag, len, mask, striped;
        input [127:0] data;
        input [7:0] status;
        begin send(3,tag,16'h2000+who*256,len,mask,striped,data,status); end
    endtask
    task result;
        input [7:0] slot, tag, status, done, fault, len;
        input [127:0] value;
        begin
            send(1,tag,16'h5000+slot*256,16,0,0,0,status);
            if (rx[191:184]!==slot || rx[175:152]!=={len,done,fault}
                    || rx[143:16]!==value) fail("slot status or payload");
        end
    endtask
    task release_slot;
        input [7:0] slot, tag;
        begin send(4,tag,16'h5000+slot*256,0,0,0,0,1); end
    endtask

    // Decode actual serial edges, independent of the instruction decoder.
    task automatic uart_check;
        input integer pin, bit_clocks;
        input [7:0] value;
        integer b;
        begin
            @(negedge out[pin]);
            #(bit_clocks*5);
            if (out[pin]!==0) fail("UART start");
            for (b=0;b<8;b=b+1) begin
                #(bit_clocks*10);
                if (out[pin]!==value[b]) fail("UART data");
            end
            #(bit_clocks*10);
            if (out[pin]!==1) fail("UART stop");
        end
    endtask
    task upload;
        integer w, n;
        begin
            for (w=0;w<128;w=w+8) begin
                for (n=0;n<8;n=n+1)
                    block_data[127-16*n -: 16]={image[w+n][7:0],image[w+n][15:8]};
                send(2,8'h80+w,16'h1100+2*w,16,0,0,block_data,1);
            end
            send(5,8'h11,16'h1000,2,0,0,{16'h8000,112'd0},1);
        end
    endtask
