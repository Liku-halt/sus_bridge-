# ==============================================================================
# APEX V3.0 Packet Forwarding, Events & Monitor Lease Macros
# (programs/lib/apex_packet_events.inc)
#
# Provides scalar-to-lane packet forwarding, external trigger waits, software
# event signaling/clearing, and temporary GPIO monitor leasing.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: PKT_FORWARD
#   Ends the Scalar context (context 4) and atomically hands the current
#   (possibly modified) packet slot to the free lanes selected by lane_mask
#   in broadcast mode with the same owner tag.
#
# Parameters:
#   lane_mask - 4-bit nonzero lane mask (1..15, bit i selects lane i).
#
# Required Pin Profile:
#   No pins required on Scalar; target lanes must be idle and have conflict-
#   free configured output pins at FORWARD execution time.
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4): traps on lanes 0..3.
#   Clears scalar running state without retiring the slot, resets target lane
#   cursors/state, and starts selected lanes at their configured entry PCs.
#
# Timing Limitations:
#   Scalar must be idle-compatible with target lanes; target lanes begin
#   fetching on subsequent round-robin turns.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if executed on lanes 0..3, if lane_mask is 0,
#   if any target lane is already running, or if target lane outputs conflict
#   with live contexts/monitor/IRQ.
# ------------------------------------------------------------------------------
.macro PKT_FORWARD lane_mask
    FORWARD lane_mask
.endm

# ------------------------------------------------------------------------------
# Macro: EVT_WAIT_TRIGGER
#   Waits for an external trigger pin (SENSE or GO) to go high (1) and
#   branches to timeout_lbl if the configured wait timeout expires.
#
# Parameters:
#   trig_role   - 2-bit ISA role: SENSE or GO (default SENSE).
#   timeout_lbl - Branch target on timeout error (default timeout).
#
# Required Pin Profile:
#   trig_role bound to G0..G7 (BIDIR) or G15..G19 (IN).
#
# Register/Slot Effects:
#   Clears ERROR on issue; sets ERROR=1 on timeout. ACC preserved.
#
# Timing Limitations:
#   2-FF input synchronizer + round-robin wakeup latency.
#
# Error Handling:
#   JERR branches to timeout_lbl on timeout. Traps 0xFD if pin is non-readable.
# ------------------------------------------------------------------------------
.macro EVT_WAIT_TRIGGER trig_role=SENSE, timeout_lbl=timeout
    PORT_WAIT1 trig_role
    JERR timeout_lbl
.endm

# ------------------------------------------------------------------------------
# Macro: EVT_SIGNAL_DONE
#   Sets an event bit in the shared 16-bit EVENTS register (causing an IRQ on
#   the configured IRQ pin if unmasked by the host).
#
# Parameters:
#   evt_bit - Event bit index 0..15 (default 10; bits 0..4 are hardware done,
#             5..9 hardware fault, 10..15 software events).
#
# Required Pin Profile:
#   None (optional IRQ output pin configured via host WRITE 0x0F04).
#
# Register/Slot Effects:
#   Sets EVENTS[evt_bit] = 1. Simultaneous SIGNAL wins over ACK on same bit.
#
# Timing Limitations:
#   Updates EVENTS on execute edge (1 instruction).
#
# Error Handling:
#   Assembler rejects evt_bit outside 0..15.
# ------------------------------------------------------------------------------
.macro EVT_SIGNAL_DONE evt_bit=10
    BSET_EVT evt_bit
.endm

# ------------------------------------------------------------------------------
# Macro: EVT_CLEAR
#   Clears an event bit in the shared 16-bit EVENTS register.
#
# Parameters:
#   evt_bit - Event bit index 0..15 (default 10).
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   Clears EVENTS[evt_bit] = 0 (unless concurrently set by SIGNAL/retirement).
#
# Timing Limitations:
#   Updates EVENTS on execute edge (1 instruction).
#
# Error Handling:
#   Assembler rejects evt_bit outside 0..15.
# ------------------------------------------------------------------------------
.macro EVT_CLEAR evt_bit=10
    BCLR_EVT evt_bit
.endm

# ------------------------------------------------------------------------------
# Macro: MON_LEASE
#   Leases a physical output pin (G0..G14) for the specified number of system
#   clocks to stream a live internal status source onto the pad.
#
# Parameters:
#   mon_pin - Physical output pin 0..14 (G0..G14) or .port symbol.
#   mon_src - Monitor source index 0..26:
#               0..4   context 0..4 running
#               5..9   context 0..4 timed busy
#               10     IRQ
#               11..26 event bits 0..15
#   clocks  - Lease duration in system clocks (1..4095, default 24).
#
# Required Pin Profile:
#   mon_pin MUST be an unowned physical output G0..G14 (not claimed by any
#   live context's DATA/SIDE/CS or IRQ, and no monitor currently active).
#
# Register/Slot Effects:
#   Overwrites ACC with clocks; starts hardware monitor countdown timer.
#
# Timing Limitations:
#   Lease runs for exact system clocks; host ACTIVATE waits for monitor idle.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if clocks == 0, mon_pin >= 15, mon_src > 26,
#   a monitor lease is already active, or mon_pin conflicts with live outputs.
# ------------------------------------------------------------------------------
.macro MON_LEASE mon_pin, mon_src, clocks=24
    LDI clocks
    MONITOR mon_pin, mon_src
.endm
