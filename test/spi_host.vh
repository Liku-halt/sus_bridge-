// Byte-oriented reference implementation, checked against a known vector.
    function [15:0] checksum;
        input [191:0] data;
        input integer n;
        integer i, j;
        reg [15:0] crc;
        begin
            crc = 16'hffff;
            for (i=0;i<n;i=i+1) begin
                crc = crc ^ {data[191:184],8'b0};
                data = data << 8;
                for (j=0;j<8;j=j+1)
                    crc = (crc << 1) ^ (crc[15] ? 16'h1021 : 0);
            end
            checksum = crc;
        end
    endfunction

    task frame;
        input [191:0] data;
        input integer bytes;
        input integer extra_bits;
        input integer corrupt;
        integer i;
        reg [207:0] stream;
        begin
            stream = {data,16'd0};
            stream[207-8*bytes -: 16] = checksum(data,bytes);
            if (corrupt) stream[175] = ~stream[175];
            rx = 0;
            #13;
            cs_n = 0;
            #93;
            for (i=0;i<8*bytes+16+extra_bits;i=i+1) begin
                mosi = stream[207];
                stream = stream << 1;
                #(half);
                rx = {rx[206:0],miso};
                sck = 1;
                #(half);
                sck = 0;
            end
            #91;
            cs_n = 1;
            #310;
            if (miso !== 0) fail("MISO idle");
        end
    endtask
