# Multiple entry points in one IMEM. Configure per-context entry before SUBMIT.
# 0: replace every assigned byte by its complement.
invert: GET
    XOR 255
    PUT
    NEXT
    MORE invert
    HALT

.org 8
# Scalar datapath, return link and shared register test.
math: LDI 1
    SHL 20
    CALL increment
    ST 0
    HALT
increment: ADD 3
    RET

.org 16
send: HIGH DATA
    DELAY 40
send_next: GET
    WAVE UART
    NEXT
    MORE send_next
    HALT

.org 24
exchange: GET
    WAVE SPI
    PUT
    NEXT
    MORE exchange
    HALT

.org 32
wait_ready: WAIT1 SENSE
    JERR expired
    SIGNAL 10
    HALT
expired: FAIL 0x42

.org 40
trace: LDI 24
    MONITOR 12, 4
    DELAY 40
    HALT

.org 48
# DShot waveform only. Host provides the complete two-byte frame including checksum.
pulse: LOW DATA
    GET
    NEXT
    PACK
    WAVE PWM16
    HALT

.org 56
relay: GET
    ADD 1
    PUT
    FORWARD 1

.org 64
open_drain: DRAIN DATA
    DELAY 32
    FLOAT DATA
    WAIT1 DATA
    JERR expired
    SAMPLE DATA
    PUT
    HALT

.org 72
invalid: HIGH SIDE
    HALT

.org 80
receive: WAVE RX
    JERR expired
    PUT
    HALT

.org 88
long_wait: WAIT0 SENSE
    HALT

.org 96
loop_test: COUNT 4
    LDI 0
again: ADD 2
    LOOP again
    PUT
    HALT

.org 104
pulse16: LDI 0xA5
    SHL 8
    OR 0x3C
    WAVE PWM16
    HALT

.org 112
route: ID
    ST 3
    LD 3
    EQ 2
    JZ expired
    ACK 10
    HALT

.org 120
tx_only: GET
    WAVE PWM8
    HALT
.org 127
    HALT
