# ==============================================================================
# Example 04: DShot 16-Bit Pulse Frame Transmitter
#
# Host supplies 2-byte (or even-length) big-endian DShot frame(s) including
# telemetry bit and CRC nibble, plus timing profile:
#   DShot150:  period=440, high0=165, high1=330
#   DShot300:  period=220, high0=83,  high1=165
#   DShot600:  period=110, high0=41,  high1=83
#   DShot1200: period=55,  high0=21,  high1=41
#
# Host Profile Setup (Context 0, 0x3000):
#   DATA = DSHOT_TX (G8), SIDE = GPIO_NONE (31), SENSE = GPIO_NONE (31)
#   entry = 0 (dshot_tx_main)
# ==============================================================================

.include "apex_dshot.inc"

.port DSHOT_TX, G8, OUT

.equ DSHOT600_PERIOD,  110
.equ DSHOT600_ZERO_HI, 41
.equ DSHOT600_ONE_HI,  83

dshot_tx_main:
    DSHOT_TX_PACKET
    HALT
