# ==============================================================================
# Example 07: Peripheral-to-Peripheral Packet Forwarding (UART RX -> Scalar -> UART TX)
#
# Scalar (Context 4, entry 0) receives 8N1 UART byte(s) from external peripheral
# on SENSE (G15), adds TAG_OFFSET (+1) to transform each payload byte, stores it
# back into the packet slot via PUT, and issues FORWARD 1 to hand the modified
# packet atomically to Lane 0 (Context 0, entry 16) for UART TX on DATA (G8).
#
# Host Profile Setup:
#   Scalar (0x3400): SENSE = RX_IN (G15), entry = 0, period = 40, timeout = 10000
#   Lane 0 (0x3000): DATA  = TX_OUT (G8), entry = 16, period = 40
# ==============================================================================

.include "apex_core_macros.inc"
.include "apex_uart.inc"
.include "apex_packet_events.inc"

.port RX_IN,  G15, IN
.port TX_OUT, G8,  OUT

.equ FWD_LANE0_MASK, 1
.equ TAG_OFFSET,     1
.equ RX_ERR_CODE,    0x31
.equ FWD_DONE_EVT,   10
.equ UART_IDLE_HOLD, 40

scalar_rx_fwd:
rx_fwd_loop:
    UART_RX_BYTE rx_fail
    ADD TAG_OFFSET
    PUT
    NEXT
    MORE rx_fwd_loop
    PKT_FORWARD FWD_LANE0_MASK
rx_fail:
    FAIL RX_ERR_CODE

.org 16
lane0_uart_tx:
    UART_TX_INIT DATA
    DELAY UART_IDLE_HOLD
    UART_TX_PACKET
    EVT_SIGNAL_DONE FWD_DONE_EVT
    HALT
