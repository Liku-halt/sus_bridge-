# ==============================================================================
# APEX V3.0 Synchronized Multilane Macro Library (programs/lib/apex_sync.inc)
#
# Coordinates simultaneous edge-aligned MSB-first mode-0 serial output across
# participating lanes in a group slot via WAVE SYNC.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: SYNC_TX_BYTE
#   Rendezvous with all live participating lanes in the same group slot and
#   transmits ACC[7:0] MSB-first mode-0 starting on the exact same clock edge.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   Each participating lane (0..3) reserves a distinct DATA output (G0..G14).
#   Exactly ONE lane owns a SIDE clock/strobe output (G0..G14); all other
#   participating lanes MUST set SIDE = GPIO_NONE (31).
#   All participating lanes MUST configure equal, even period >= 8 clocks.
#
# Register/Slot Effects:
#   Transmits ACC[7:0] without RX writeback. Clears ERROR on issue.
#   ACC and CURSOR are unchanged.
#
# Timing Limitations:
#   All participating lanes start bit 7 on the exact same clock edge.
#   SYNC Isolation: only live peers in the same slot satisfy the rendezvous;
#   all peers MUST execute identical SYNC counts.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if period < 8, period is odd, or DATA >= 15.
#   If a peer exits early, remaining lanes stay parked until host ABORT (0xFE).
# ------------------------------------------------------------------------------
.macro SYNC_TX_BYTE
    WAVE_SYNC
.endm

# ------------------------------------------------------------------------------
# Macro: SYNC_TX_PACKET
#   Transmits all remaining bytes in the assigned lane slice synchronously
#   with peer lanes in the same group slot.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   Submitted as a group job (typically striped mode flags=1 with equal byte
#   counts per lane). One lane owns SIDE clock, others have SIDE=GPIO_NONE,
#   and all share equal, even period >= 8.
#
# Register/Slot Effects:
#   Loads each byte via GET, synchronizes via WAVE SYNC, and advances CURSOR
#   via NEXT until MORE is false.
#
# Timing Limitations:
#   Every participating lane MUST iterate the same number of bytes (equal
#   stripe length) so rendezvous counts match exactly.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) on invalid period/pin or OOB GET. Mismatched peer
#   counts stall remaining waiters until host ABORT (0xFE).
# ------------------------------------------------------------------------------
.macro SYNC_TX_PACKET
@@sync_loop:
    GET
    WAVE_SYNC
    NEXT
    MORE @@sync_loop
.endm
