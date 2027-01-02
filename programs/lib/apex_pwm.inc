# ==============================================================================
# APEX V3.0 PWM Pulse-Train Macro Library (programs/lib/apex_pwm.inc)
#
# Provides 8-bit (any context) and 16-bit (scalar-only) variable pulse-width
# transmission macros using host-configured period, high0, and high1 timings.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: PWM8_TX_BYTE
#   Transmits ACC[7:0] MSB-first as an 8-bit variable-duty pulse train on DATA
#   using host-configured period, high0 (for 0 bits), and high1 (for 1 bits).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   Reads ACC[7:0]; clears ERROR on issue; returns DATA low after bit 0.
#
# Timing Limitations:
#   All 8 pulses run gap-free at exact period intervals. Minimum period >= 8.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if DATA >= 15, period < 8, or high0/high1 are
#   outside 1..period-1.
# ------------------------------------------------------------------------------
.macro PWM8_TX_BYTE
    WAVE_PWM8
.endm

# ------------------------------------------------------------------------------
# Macro: PWM8_TX_PACKET
#   Initializes DATA low and transmits every remaining byte in the assigned
#   packet slice as 8-bit PWM pulse trains.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   Loads each byte into ACC via GET, executes WAVE PWM8, and advances CURSOR
#   until MORE is false.
#
# Timing Limitations:
#   Each 8-bit byte is gap-free; inter-byte turnaround includes GET/NEXT/MORE
#   dispatch latency.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) on invalid pin/timing profile or OOB GET.
# ------------------------------------------------------------------------------
.macro PWM8_TX_PACKET
    PORT_LOW DATA
@@pwm8_loop:
    GET
    WAVE_PWM8
    NEXT
    MORE @@pwm8_loop
.endm

# ------------------------------------------------------------------------------
# Macro: PWM16_TX_WORD
#   Drives DATA idle-low, packs 2 big-endian packet bytes into Scalar ACC[15:0],
#   and transmits the 16-bit pulse train via WAVE PWM16.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4): PACK and WAVE PWM16 trap on lanes 0..3.
#   Overwrites ACC[15:0] and advances CURSOR by 1.
#
# Timing Limitations:
#   All 16 pulses execute gap-free inside WAVE PWM16.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) on lanes 0..3, fewer than 2 packet bytes, or
#   invalid pin/timing profile.
# ------------------------------------------------------------------------------
.macro PWM16_TX_WORD
    PORT_LOW DATA
    GET
    NEXT
    PACK
    WAVE_PWM16
.endm

# ------------------------------------------------------------------------------
# Macro: PWM16_TX_IMM
#   Drives DATA idle-low, loads a 16-bit immediate word into Scalar ACC[15:0],
#   and transmits it via WAVE PWM16.
#
# Parameters:
#   word16 - 16-bit unsigned immediate value (0..65535).
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile: period >= 8, 0 < high0 < period, 0 < high1 < period.
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4). Overwrites ACC with (word16 & 0xFFFF).
#
# Timing Limitations:
#   All 16 pulses execute gap-free inside WAVE PWM16.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) on lanes 0..3 or invalid pin/timing profile.
# ------------------------------------------------------------------------------
.macro PWM16_TX_IMM word16
    PORT_LOW DATA
    LDI (((word16) >> 8) & 0xFF)
    SHL 8
    OR ((word16) & 0xFF)
    WAVE_PWM16
.endm
