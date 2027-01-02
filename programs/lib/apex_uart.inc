# ==============================================================================
# APEX V3.0 UART Protocol Macro Library (programs/lib/apex_uart.inc)
#
# Provides 8N1 UART TX initialization, single-byte and packet-loop TX,
# and 8N1 UART RX single-byte and packet-loop macros.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: UART_TX_INIT
#   Sets the UART TX line to idle-high (mark state) prior to transmission.
#
# Parameters:
#   tx_role - 2-bit ISA role for TX line: DATA or SIDE (default DATA).
#
# Required Pin Profile:
#   DATA (or tx_role) bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Dedicated output G8..G14 retains idle-high after normal HALT until
#   reassigned; G0..G7 releases on HALT (requires external pull-up).
#
# Register/Slot Effects:
#   Drives tx_role high. No ACC, CURSOR, or packet slot effects.
#
# Timing Limitations:
#   Issue before first WAVE_UART (optionally followed by DELAY for receiver
#   idle synchronization).
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if tx_role is invalid or bound to G15..G19/31.
# ------------------------------------------------------------------------------
.macro UART_TX_INIT tx_role=DATA
    PORT_HIGH tx_role
.endm

# ------------------------------------------------------------------------------
# Macro: UART_TX_BYTE
#   Transmits ACC[7:0] as an 8N1 UART frame (1 start low, 8 LSB-first data
#   bits, 1 stop high) on DATA using the host-configured bit period.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   Host profile period >= 8 system clocks (e.g., 573 for ~115200 baud at 66 MHz).
#
# Register/Slot Effects:
#   Reads ACC[7:0] and clears context ERROR on issue. Does not alter CURSOR.
#
# Timing Limitations:
#   Each frame spans 10 * period clocks with exact internal bit boundaries.
#   Minimum period >= 8 clocks; scheduler gaps can occur between bytes.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if period < 8 or DATA is not an output pin.
# ------------------------------------------------------------------------------
.macro UART_TX_BYTE
    WAVE_UART
.endm

# ------------------------------------------------------------------------------
# Macro: UART_TX_PACKET
#   Transmits all remaining bytes in the assigned packet slice over 8N1 UART
#   on DATA starting from the current CURSOR.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   DATA bound to G0..G7 (BIDIR) or G8..G14 (OUT); host period >= 8.
#   Caller should run UART_TX_INIT before starting transmission.
#
# Register/Slot Effects:
#   Loads each byte into ACC via GET, drives WAVE UART, advances CURSOR via
#   NEXT until MORE is false.
#
# Timing Limitations:
#   Bit timing within each byte is hardware-timed (10 * period clocks).
#   Inter-byte stop-to-start gap includes GET/NEXT/MORE scheduler overhead.
#
# Error Handling:
#   GET traps 0xFD if entered past end of packet; WAVE_UART traps 0xFD if
#   period < 8 or DATA is invalid.
# ------------------------------------------------------------------------------
.macro UART_TX_PACKET
@@tx_loop:
    GET
    WAVE_UART
    NEXT
    MORE @@tx_loop
.endm

# ------------------------------------------------------------------------------
# Macro: UART_RX_BYTE
#   Waits for a start bit on SENSE, samples an 8N1 UART byte (LSB first) at
#   mid-bit using host period/timeout, and branches to err_lbl on error.
#
# Parameters:
#   err_lbl - Branch target if timeout, false start, or missing stop bit
#             occurs (default local pass-through; ERROR still set).
#
# Required Pin Profile:
#   SENSE bound to G0..G7 (BIDIR) or G15..G19 (IN).
#   Host profile period >= 8; timeout = 0 waits indefinitely for start bit.
#
# Register/Slot Effects:
#   Clears ERROR on issue. On valid stop bit, replaces ACC[7:0] with the
#   received byte. On timeout/framing error, sets context ERROR = 1.
#
# Timing Limitations:
#   Minimum period >= 8 clocks. Start edge detection passes through 2-FF
#   input synchronizer; samples occur at period/2 + k*period.
#
# Error Handling:
#   JERR branches to err_lbl on timeout, high start sample, or low stop bit
#   (where firmware can execute FAIL code). Traps 0xFD if period < 8 or SENSE
#   is not readable.
# ------------------------------------------------------------------------------
.macro UART_RX_BYTE err_lbl=@@rx_ok
    WAVE_RX
    JERR err_lbl
@@rx_ok:
.endm

# ------------------------------------------------------------------------------
# Macro: UART_RX_PACKET
#   Receives 8N1 UART bytes on SENSE and writes them sequentially into all
#   remaining placeholder bytes of the assigned packet slot via PUT.
#
# Parameters:
#   err_lbl - Branch target on timeout or framing error (default local pass).
#
# Required Pin Profile:
#   SENSE bound to G0..G7 (BIDIR) or G15..G19 (IN); host period >= 8.
#
# Register/Slot Effects:
#   Overwrites ACC and each assigned packet slot byte from CURSOR onward.
#   Advances CURSOR to end of assigned slice. Sets ERROR=1 on RX failure.
#
# Timing Limitations:
#   Inter-byte loop overhead (JERR/PUT/NEXT/MORE) runs between stop bit and
#   next start bit wait; sender must allow >= ~12 system clocks between frames
#   plus worst-case 5-way scheduler latency.
#
# Error Handling:
#   JERR branches to err_lbl on RX error before PUT. PUT traps 0xFD if run in
#   a multi-reader broadcast group.
# ------------------------------------------------------------------------------
.macro UART_RX_PACKET err_lbl=@@rx_pkt_fail
@@rx_loop:
    WAVE_RX
    JERR err_lbl
    PUT
    NEXT
    MORE @@rx_loop
@@rx_pkt_fail:
.endm
