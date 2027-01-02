# ==============================================================================
# APEX V3.0 Request/Acknowledge & Trigger Handshake Macros
# (programs/lib/apex_handshake.inc)
#
# Provides 4-phase READY/ACK handshakes and shared GO trigger waits.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: HS_REQ_ACK
#   Executes a 4-phase READY/ACK handshake:
#     1) Initialize output role low (deasserted)
#     2) Wait for input role high (request/ready active)
#     3) Drive output role high (acknowledge)
#     4) Wait for input role low (request/ready cleared)
#     5) Drive output role low (deassert acknowledge)
#
# Parameters:
#   out_role    - 2-bit ISA role for outgoing handshake line: DATA or SIDE
#                 (default DATA).
#   in_role     - 2-bit ISA role for incoming handshake line: DATA, SIDE, SENSE,
#                 or GO (default SENSE).
#   timeout_lbl - Branch target on WAIT0/WAIT1 timeout (default timeout).
#
# Required Pin Profile:
#   out_role bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   in_role bound to G0..G7 (BIDIR) or G15..G19 (IN).
#   Configure host wait timeout (0 = wait forever, >0 = max clocks per wait).
#
# Register/Slot Effects:
#   Clears context ERROR on each WAIT; sets ERROR=1 if timeout expires.
#   ACC and CURSOR are preserved.
#
# Timing Limitations:
#   Each WAIT is subject to 2-FF input synchronization and scheduler dispatch
#   latency.
#
# Error Handling:
#   JERR branches to timeout_lbl if either WAIT1 or WAIT0 expires.
#   Traps with 0xFD (ILLEGAL) if out_role is not an output or in_role is not
#   readable.
# ------------------------------------------------------------------------------
.macro HS_REQ_ACK out_role=DATA, in_role=SENSE, timeout_lbl=timeout
    PORT_LOW out_role
    PORT_WAIT1 in_role
    JERR timeout_lbl
    PORT_HIGH out_role
    PORT_WAIT0 in_role
    JERR timeout_lbl
    PORT_LOW out_role
.endm

# ------------------------------------------------------------------------------
# Macro: HS_WAIT_GO
#   Suspends execution until the shared GO trigger pin samples high (1),
#   allowing multiple contexts armed in parallel to start together when GO rises.
#
# Parameters:
#   timeout_lbl - Optional branch target on wait timeout (default local pass-
#                 through for indefinite timeout=0 waits).
#
# Required Pin Profile:
#   GO (configured at 0x3x0C byte 1) MUST be bound to G0..G7 (BIDIR) or
#   G15..G19 (IN). Multiple contexts may share the same GO input pin.
#
# Register/Slot Effects:
#   Clears ERROR on WAIT1 GO; sets ERROR=1 if finite timeout expires.
#   ACC and CURSOR are preserved.
#
# Timing Limitations:
#   GO wait aligns context eligibility, NOT cycle-exact instruction issue
#   (use WAVE SYNC when simultaneous bit edges are required).
#
# Error Handling:
#   JERR branches to timeout_lbl if finite timeout expires. Traps 0xFD if GO
#   is GPIO_NONE (31) or otherwise non-readable.
# ------------------------------------------------------------------------------
.macro HS_WAIT_GO timeout_lbl=@@go_ready
    PORT_WAIT1 GO
    JERR timeout_lbl
@@go_ready:
.endm

# ------------------------------------------------------------------------------
# Macro: HS_WAIT_GO_LOW
#   Suspends execution until the shared GO trigger pin samples low (0).
#
# Parameters:
#   timeout_lbl - Optional branch target on wait timeout (default local pass).
#
# Required Pin Profile:
#   GO (configured at 0x3x0C byte 1) bound to G0..G7 or G15..G19.
#
# Register/Slot Effects:
#   Clears ERROR on WAIT0 GO; sets ERROR=1 if finite timeout expires.
#
# Timing Limitations:
#   Aligns fetch eligibility via 2-FF input synchronizer.
#
# Error Handling:
#   JERR branches to timeout_lbl on timeout. Traps 0xFD if GO is non-readable.
# ------------------------------------------------------------------------------
.macro HS_WAIT_GO_LOW timeout_lbl=@@go_low
    PORT_WAIT0 GO
    JERR timeout_lbl
@@go_low:
.endm
