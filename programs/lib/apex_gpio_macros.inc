# ==============================================================================
# APEX V3.0 GPIO & Pin Control Macro Library (programs/lib/apex_gpio_macros.inc)
#
# Wraps push-pull output, open-drain release/pull-low, synchronized pin wait,
# sampling, and open-drain chip-select (CS) control instructions.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: PIN_SET_HIGH
#   Drives the specified output role high (push-pull).
#
# Parameters:
#   pin_role - 2-bit ISA role: DATA or SIDE (default DATA).
#
# Required Pin Profile:
#   DATA or SIDE bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#   G15..G19 (IN) and GPIO_NONE (31) are illegal.
#
# Register/Slot Effects:
#   No register or packet slot changes. Asserts OE=1 and DRIVE=1 on pad.
#
# Timing Limitations:
#   Output registration adds 1 system clock; bidirectional G0..G7 switches
#   OE=1 cleanly on the same clock edge.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if pin_role is SENSE/GO or bound to G15..G19/31.
# ------------------------------------------------------------------------------
.macro PIN_SET_HIGH pin_role=DATA
    PORT_HIGH pin_role
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_SET_LOW
#   Drives the specified output role low (push-pull).
#
# Parameters:
#   pin_role - 2-bit ISA role: DATA or SIDE (default DATA).
#
# Required Pin Profile:
#   DATA or SIDE bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#
# Register/Slot Effects:
#   No register or packet slot changes. Asserts OE=1 and DRIVE=0 on pad.
#
# Timing Limitations:
#   Output registration adds 1 system clock.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if pin_role is SENSE/GO or bound to G15..G19/31.
# ------------------------------------------------------------------------------
.macro PIN_SET_LOW pin_role=DATA
    PORT_LOW pin_role
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_OD_DRAIN
#   Pulls an open-drain bidirectional wire low (OE=1, DRIVE=0).
#
# Parameters:
#   pin_role - 2-bit ISA role: DATA or SIDE (default DATA).
#
# Required Pin Profile:
#   DATA or SIDE MUST be bound to G0..G7 (BIDIR).
#   G8..G14 (OUT) and G15..G19 (IN) are rejected.
#
# Register/Slot Effects:
#   No register or packet slot changes. Asserts OE=1, DRIVE=0 on G0..G7.
#
# Timing Limitations:
#   Transitions between DRAIN and FLOAT occur on the next clk edge with zero
#   contention; external pull-up resistor determines rise time after release.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if pin_role is bound to G8..G14, G15..G19, or 31.
# ------------------------------------------------------------------------------
.macro PIN_OD_DRAIN pin_role=DATA
    PORT_DRAIN pin_role
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_OD_FLOAT
#   Releases an open-drain bidirectional wire (OE=0) so an external pull-up
#   can raise the line or a target device can drive it.
#
# Parameters:
#   pin_role - 2-bit ISA role: DATA or SIDE (default DATA).
#
# Required Pin Profile:
#   DATA or SIDE MUST be bound to G0..G7 (BIDIR).
#   External pull-up resistor required on wire.
#
# Register/Slot Effects:
#   No register or packet slot changes. Deasserts OE=0 on G0..G7.
#
# Timing Limitations:
#   Two-flip-flop input synchronization adds latency before SAMPLE/WAIT sees
#   the external pull-up transition.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if pin_role is bound to G8..G14, G15..G19, or 31.
# ------------------------------------------------------------------------------
.macro PIN_OD_FLOAT pin_role=DATA
    PORT_FLOAT pin_role
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_SAMPLE
#   Samples the current 2-FF synchronized level of a readable pin into ACC.
#
# Parameters:
#   pin_role - 2-bit ISA role: DATA, SIDE, or SENSE (default SENSE).
#
# Required Pin Profile:
#   Selected role MUST be bound to G0..G7 (BIDIR) or G15..G19 (IN).
#   Dedicated outputs G8..G14 (OUT) cannot be sampled.
#
# Register/Slot Effects:
#   Overwrites ACC with 0 or 1. Does not modify ERROR or CURSOR.
#
# Timing Limitations:
#   Reflects pin state synchronized through 2 input flip-flops.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if role is GO or bound to G8..G14 / GPIO_NONE.
# ------------------------------------------------------------------------------
.macro PIN_SAMPLE pin_role=SENSE
    PORT_READ pin_role
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_SAMPLE_WAIT0
#   Suspends the context until the specified readable role samples low (0)
#   or the configured wait timeout expires, then branches on timeout error.
#
# Parameters:
#   pin_role    - 2-bit ISA role: DATA, SIDE, SENSE, or GO (default SENSE).
#   timeout_lbl - Branch target if wait timeout expires (default local no-op).
#
# Required Pin Profile:
#   Selected role MUST be bound to G0..G7 (BIDIR) or G15..G19 (IN).
#
# Register/Slot Effects:
#   Clears context ERROR on issue; sets ERROR=1 if host-configured timeout
#   (nonzero) expires. ACC is preserved.
#
# Timing Limitations:
#   Host profile timeout=0 waits indefinitely. Wakeup aligns eligibility for
#   round-robin fetch rather than deterministic cycle-exact issue.
#
# Error Handling:
#   If timeout_lbl is supplied, JERR branches there on timeout (where firmware
#   can issue FAIL code). Traps 0xFD if pin_role is non-readable.
# ------------------------------------------------------------------------------
.macro PIN_SAMPLE_WAIT0 pin_role=SENSE, timeout_lbl=@@done
    PORT_WAIT0 pin_role
    JERR timeout_lbl
@@done:
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_SAMPLE_WAIT1
#   Suspends the context until the specified readable role samples high (1)
#   or the configured wait timeout expires, then branches on timeout error.
#
# Parameters:
#   pin_role    - 2-bit ISA role: DATA, SIDE, SENSE, or GO (default SENSE).
#   timeout_lbl - Branch target if wait timeout expires (default local no-op).
#
# Required Pin Profile:
#   Selected role MUST be bound to G0..G7 (BIDIR) or G15..G19 (IN).
#
# Register/Slot Effects:
#   Clears context ERROR on issue; sets ERROR=1 if host-configured timeout
#   (nonzero) expires. ACC is preserved.
#
# Timing Limitations:
#   Host profile timeout=0 waits indefinitely. Wakeup is subject to 2-FF input
#   synchronization and round-robin fetch arbitration.
#
# Error Handling:
#   If timeout_lbl is supplied, JERR branches there on timeout. Traps 0xFD if
#   pin_role is bound to G8..G14 or GPIO_NONE.
# ------------------------------------------------------------------------------
.macro PIN_SAMPLE_WAIT1 pin_role=SENSE, timeout_lbl=@@done
    PORT_WAIT1 pin_role
    JERR timeout_lbl
@@done:
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_CS_LOW
#   Asserts the context's dedicated open-drain chip-select pin low (OE=1, 0).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   CS (configured at 0x3x0C) MUST be bound to G0..G7 (BIDIR) with an external
#   pull-up resistor, and distinct from DATA/SIDE.
#
# Register/Slot Effects:
#   Sets context cs_asserted=1, driving CS pad low. No ACC/CURSOR change.
#
# Timing Limitations:
#   Takes effect on execute clock edge; insert DELAY before SPI clocks if the
#   target requires CS setup margin.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if CS pin >= 8 (including GPIO_NONE=31).
# ------------------------------------------------------------------------------
.macro PIN_CS_LOW
    PORT_CS_ASSERT
.endm

# ------------------------------------------------------------------------------
# Macro: PIN_CS_HIGH
#   Releases the context's open-drain chip-select pin (OE=0), allowing the
#   external pull-up resistor to return CS_N high.
#
# Parameters:
#   None
#
# Required Pin Profile:
#   CS (configured at 0x3x0C) MUST be bound to G0..G7 (BIDIR).
#   Note: HALT, trap, ABORT, and reset also automatically release CS.
#
# Register/Slot Effects:
#   Clears context cs_asserted=0. No ACC/CURSOR change.
#
# Timing Limitations:
#   Insert DELAY after final SPI byte before releasing CS if target requires
#   CS hold time.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if CS pin >= 8 (including GPIO_NONE=31).
# ------------------------------------------------------------------------------
.macro PIN_CS_HIGH
    PORT_CS_RELEASE
.endm
