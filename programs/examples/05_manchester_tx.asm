# ==============================================================================
# Example 05: Manchester Packet Transmitter
#
# Transmits all bytes in the assigned packet slot MSB-first using IEEE phase
# Manchester encoding (first half = bit, second half = !bit; return low).
#
# Host Profile Setup (Context 0, 0x3000):
#   DATA = MANCH_TX (G12), SIDE = GPIO_NONE (31), SENSE = GPIO_NONE (31)
#   entry = 0 (manch_tx_main), period = MANCH_PERIOD (even >= 8, e.g. 132)
# ==============================================================================

.include "apex_manchester.inc"

.port MANCH_TX, G12, OUT
.equ MANCH_PERIOD, 132

manch_tx_main:
    MANCH_TX_PACKET
    HALT
