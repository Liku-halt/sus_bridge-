# ==============================================================================
# Example 01: UART 8N1 Packet Transmitter
#
# Host Profile Setup (Context 0, 0x3000):
#   DATA = UART_TX (G8), SIDE = GPIO_NONE (31), SENSE = GPIO_NONE (31)
#   entry = 0 (uart_tx_main), period = UART_BAUD_PERIOD (e.g. 573 @ 66 MHz)
# ==============================================================================

.include "apex_core_macros.inc"
.include "apex_uart.inc"
.include "apex_packet_events.inc"

.port UART_TX, G8, OUT
.equ UART_BAUD_PERIOD, 573
.equ UART_IDLE_TICKS, 40
.equ UART_DONE_EVT, 10

uart_tx_main:
    UART_TX_INIT DATA
    DELAY UART_IDLE_TICKS
    UART_TX_PACKET
    EVT_SIGNAL_DONE UART_DONE_EVT
    HALT
