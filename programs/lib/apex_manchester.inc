# ==============================================================================
# APEX V3.0 Manchester Encoding Macro Library (programs/lib/apex_manchester.inc)
#
# Provides MSB-first Manchester byte and packet transmission macros where each
# bit sends value in the first half-period and !value in the second half-period.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: MANCH_TX_BYTE
#   Transmits ACC[7:0] MSB-first using IEEE 802.3 / phase-encoded Manchester
#   transitions (bit value for period/2, inverted bit value for period/2),
#   returning DATA low after bit 0.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile period MUST be even and >= 8 system clocks.
#
# Register/Slot Effects:
#   Reads ACC[7:0]; clears context ERROR on issue. CURSOR unchanged.
#
# Timing Limitations:
#   Period must be even and >= 8. All 8 bits within a byte run gap-free;
#   scheduler gaps can occur between bytes.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if period < 8, period is odd, or DATA >= 15.
# ------------------------------------------------------------------------------
.macro MANCH_TX_BYTE
    WAVE_MANCH
.endm

# ------------------------------------------------------------------------------
# Macro: MANCH_TX_PACKET
#   Transmits all remaining bytes in the assigned packet slice as MSB-first
#   Manchester waveforms on DATA, starting at CURSOR.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile period MUST be even and >= 8 system clocks.
#
# Register/Slot Effects:
#   Loads each byte into ACC via GET, executes WAVE MANCHESTER, and advances
#   CURSOR via NEXT until MORE is false.
#
# Timing Limitations:
#   Each byte is hardware-timed over 8 * period clocks; inter-byte turnaround
#   includes GET/NEXT/MORE dispatch latency.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if period < 8, period is odd, DATA >= 15, or
#   entered past end of packet.
# ------------------------------------------------------------------------------
.macro MANCH_TX_PACKET
@@manch_loop:
    GET
    WAVE_MANCH
    NEXT
    MORE @@manch_loop
.endm
