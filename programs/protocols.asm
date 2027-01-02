# DShot application supplies checksum and throttle/command in network byte order.
dshot: WAVE PAIR
    HALT
.org 4
sync: GET
    WAVE SYNC
    HALT
.org 8
mode0: LOW SIDE
    CSLOW
    GET
    WAVE SPI0
    PUT
    CSHIGH
    HALT
.org 16
mode1: LOW SIDE
    CSLOW
    GET
    WAVE SPI1
    PUT
    CSHIGH
    HALT
.org 24
mode2: HIGH SIDE
    CSLOW
    GET
    WAVE SPI2
    PUT
    CSHIGH
    HALT
.org 32
mode3: HIGH SIDE
    CSLOW
    GET
    WAVE SPI3
    PUT
    CSHIGH
    HALT
.org 40
# Ready / acknowledge handshake with a bounded wait.
handshake: LOW DATA
    WAIT1 SENSE
    JERR timeout
    HIGH DATA
    WAIT0 SENSE
    JERR timeout
    LOW DATA
    HALT
timeout: FAIL 9

.org 52
# Remaining ALU and branch tests. Expected output bytes 05 and 07.
alu: NOP
    LEN
    EQ 2
    JZ timeout
    GET
    SUB 1
    AND 0x0f
    OR 0x80
    SHR 1
    XOR 0x40
    PUT
    NEXT
    END timeout
    GET
    ADD 255
    PUT
    NEXT
    END done
    JMP timeout
done: HALT
.org 80
bad_return: RET
.org 84
short_packet: GET
    NEXT
    GET
    HALT
.org 88
pwm: GET
    WAVE PWM8
    HALT
.org 92
branch: JMP done
.org 96
# Demo of host sensor -> UART. Pin data is UART TX, sense is external ready.
one_byte: HIGH DATA
    WAIT1 SENSE
    JERR timeout
    GET
    WAVE UART
    HALT
.org 127
    HALT
