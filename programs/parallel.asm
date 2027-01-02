# V3.0 concurrent demonstration. The four slots hold four different jobs.
# Contexts 0 and 1 share a striped packet. Each has its own UART bit period.
uart: HIGH DATA
    WAIT1 GO
u_byte:
    GET
    WAVE UART
    NEXT
    MORE u_byte
    HALT

.org 8
# Context 2. Full-duplex SPI mode 0 with open-drain CS.
spi: LOW SIDE
    WAIT1 GO
    CSLOW
    DELAY 16
s_byte:
    GET
    WAVE SPI
    PUT
    NEXT
    MORE s_byte
    DELAY 16
    CSHIGH
    HALT

.org 20
# Scalar. Record first 32 bits and Manchester-code all 16 bytes.
wide: WAIT1 GO
    GET
    NEXT
    PACK
    NEXT
    PACK
    NEXT
    PACK
    ST 0
    REWIND
w_byte:
    GET
    WAVE MANCHESTER
    NEXT
    MORE w_byte
    HALT

.org 36
# Lane 3. I2C single controller, 7-bit address 0x48, register 0x0F.
# The two payload bytes start as placeholders and are replaced with RX data.
i2c: WAIT1 GO
    WAIT1 SIDE
    JERR timeout
    WAIT1 DATA
    JERR timeout
    DELAY 330
    DRAIN DATA
    DELAY 330
    DRAIN SIDE
    LDI 0x90
    CALL write_byte
    LDI 0x0F
    CALL write_byte
    # Repeated START with SDA released before SCL rises
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 330
    DRAIN DATA
    DELAY 330
    DRAIN SIDE
    LDI 0x91
    CALL write_byte
    CALL read_byte
    PUT
    NEXT
    DRAIN DATA
    CALL clock
    FLOAT DATA
    CALL read_byte
    PUT
    CALL clock
    LDI 0
stop:
    DRAIN DATA
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 330
    FLOAT DATA
    DELAY 330
    JNZ nack_failure
    HALT
write_byte:
    COUNT 8
outbit:
    ODBIT
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 330
    DRAIN SIDE
    LOOP outbit
    FLOAT DATA
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 160
    SAMPLE DATA
    DELAY 170
    DRAIN SIDE
    JNZ stop
    RET
read_byte:
    LDI 0
    COUNT 8
inbit:
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 160
    INBIT
    DELAY 170
    DRAIN SIDE
    LOOP inbit
    RET
clock:
    DELAY 330
    FLOAT SIDE
    WAIT1 SIDE
    JERR timeout
    DELAY 330
    DRAIN SIDE
    RET
nack_failure:
    FAIL 0x21
timeout:
    FAIL 0x22
.org 127
    HALT
