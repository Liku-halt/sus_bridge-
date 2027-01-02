# ==============================================================================
# APEX V3.0 DShot Pulse-Train Macro Library (programs/lib/apex_dshot.inc)
#
# Generates DShot-style 16-bit variable-duty pulse frames using hardware
# WAVE PAIR (any context, reading 2 consecutive packet bytes) or WAVE PWM16
# (scalar context). Host configures period, zero-high (high0), and one-high
# (high1) widths, and supplies the CRC/telemetry bit in the 16-bit frame.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: DSHOT_TX_FRAME
#   Drives DATA idle-low and transmits one 16-bit DShot frame from the current
#   and next assigned packet bytes (high byte first, MSB first) using WAVE PAIR.
#   Does NOT advance CURSOR.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#   Nominal 66 MHz timings:
#     DShot150: period=440, high0=165, high1=330
#     DShot300: period=220, high0=83,  high1=165
#     DShot600: period=110, high0=41,  high1=83
#     DShot1200: period=55, high0=21,  high1=41
#
# Register/Slot Effects:
#   Reads current byte and next byte from packet slot without modifying CURSOR
#   or ACC. Clears ERROR on WAVE PAIR issue; returns DATA low on completion.
#
# Timing Limitations:
#   All 16 bit pulses run gap-free at exact period intervals inside one WAVE.
#   Minimum period >= 8 clocks; high0 and high1 strictly inside 1..period-1.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if fewer than 2 bytes remain from CURSOR, if
#   DATA >= 15, or if period/high0/high1 constraints are violated.
# ------------------------------------------------------------------------------
.macro DSHOT_TX_FRAME
    PORT_LOW DATA
    WAVE_PAIR
.endm

# ------------------------------------------------------------------------------
# Macro: DSHOT_TX_PACKET
#   Transmits all 16-bit DShot frames in the assigned packet slot (in pairs of
#   bytes, high byte first) starting at CURSOR.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Packet slice MUST contain an even number of bytes (2, 4, ..., 16).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   Reads consecutive 2-byte frames from the packet slot and advances CURSOR
#   by 2 per frame until end of slice. ACC is unchanged.
#
# Timing Limitations:
#   Each 16-bit frame is gap-free; inter-frame spacing includes NEXT/NEXT/MORE
#   scheduler latency.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if remaining byte count is odd (WAVE PAIR checks
#   next_pos < job_size) or if timing/pin profile checks fail.
# ------------------------------------------------------------------------------
.macro DSHOT_TX_PACKET
    PORT_LOW DATA
@@dshot_loop:
    WAVE_PAIR
    NEXT
    NEXT
    MORE @@dshot_loop
.endm

# ------------------------------------------------------------------------------
# Macro: DSHOT_TX_SCALAR_FRAME
#   Scalar-only alternative that packs 2 big-endian packet bytes into Scalar
#   ACC[15:0] and transmits them via WAVE PWM16.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G14; host period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4): PACK and WAVE PWM16 trap on lanes 0..3.
#   Overwrites ACC[15:0] and advances CURSOR by 1.
#
# Timing Limitations:
#   All 16 pulses execute gap-free inside WAVE PWM16.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) on lanes 0..3, insufficient packet bytes, or
#   invalid PWM timing/pin config.
# ------------------------------------------------------------------------------
.macro DSHOT_TX_SCALAR_FRAME
    PORT_LOW DATA
    GET
    NEXT
    PACK
    WAVE_PWM16
.endm
