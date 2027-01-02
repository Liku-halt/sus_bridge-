# ==============================================================================
# APEX V3.0 Core Macro Library (programs/lib/apex_core_macros.inc)
#
# Provides accumulator, immediate/packet loading, 32-bit scratch packing,
# packet iteration, and safe single-level subroutine call macros.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: CLEAR_ACC
#   Clears the current context's accumulator (ACC = 0).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   Writes ACC = 0 (8-bit on lanes 0..3, 32-bit on scalar context 4).
#   No packet slot, cursor, or event effects.
#
# Timing Limitations:
#   Single instruction (1 fetch + 1 execute cycle = 2 system clocks per issue,
#   subject to round-robin context arbitration).
#
# Error Handling:
#   Cannot trap.
# ------------------------------------------------------------------------------
.macro CLEAR_ACC
    CLR
.endm

# ------------------------------------------------------------------------------
# Macro: LOAD_U16_BE
#   Assembles a 16-bit big-endian value from the next two packet slot bytes
#   into Scalar ACC[15:0] (high byte at current cursor, low byte at cursor+1).
#   Advances cursor by 1 (to the second byte); pass step_next=1 to advance
#   past the second byte as well? (No: use NEXT after if reading multiple pairs,
#   or set post_next via NEXT explicitly).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4): PACK traps (0xFD) on lanes 0..3.
#   Reads 2 consecutive bytes from the assigned packet slot.
#   Sets ACC = (ACC[15:0] << 8) | byte1 with byte0 loaded first -> ACC[15:0].
#   Advances CURSOR by 1 stride (leaving CURSOR pointing at byte1).
#
# Timing Limitations:
#   3 instructions (GET, NEXT, PACK); subject to round-robin scheduling.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if executed on lanes 0..3 or if fewer than 2
#   unread bytes remain in the assigned packet slot.
# ------------------------------------------------------------------------------
.macro LOAD_U16_BE
    GET
    NEXT
    PACK
.endm

# ------------------------------------------------------------------------------
# Macro: LOAD_U16_IMM
#   Loads an arbitrary 16-bit unsigned constant into Scalar ACC[15:0].
#
# Parameters:
#   imm16 - 16-bit unsigned immediate value (0..65535).
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   SCALAR ONLY for full 16-bit width (lanes 0..3 truncate ACC to 8 bits).
#   Overwrites ACC with (imm16 & 0xFFFF).
#
# Timing Limitations:
#   3 instructions (LDI, SHL, OR); non-atomic across scheduler turns.
#
# Error Handling:
#   Assembler verifies valid integer expression; hardware clamps/masks bytes.
# ------------------------------------------------------------------------------
.macro LOAD_U16_IMM imm16
    LDI (((imm16) >> 8) & 0xFF)
    SHL 8
    OR ((imm16) & 0xFF)
.endm

# ------------------------------------------------------------------------------
# Macro: PACK_U32_SCRATCH
#   Packs 4 big-endian bytes starting at the current packet cursor into the
#   32-bit Scalar ACC and stores the result to a shared SCRATCH register.
#
# Parameters:
#   scratch_reg - Destination scratch register (SCRATCH0..SCRATCH3,
#                 default SCRATCH0).
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   SCALAR ONLY (context 4): PACK traps on lanes 0..3.
#   Reads 4 bytes from the packet slot, advances CURSOR by 3 strides,
#   writes ACC = 32-bit packed word, and writes SCRATCH[scratch_reg] = ACC.
#
# Timing Limitations:
#   8 instructions; non-atomic with respect to host scratch reads until ST
#   completes.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if called from lanes 0..3, if packet has fewer
#   than 4 bytes from cursor, or if scratch_reg is outside 0..3.
# ------------------------------------------------------------------------------
.macro PACK_U32_SCRATCH scratch_reg=SCRATCH0
    GET
    NEXT
    PACK
    NEXT
    PACK
    NEXT
    PACK
    ST scratch_reg
.endm

# ------------------------------------------------------------------------------
# Macro: FOREACH_PACKET_BYTE
#   Iterates from the current packet cursor through the end of the assigned
#   packet slice, loading each byte into ACC via GET and invoking a 0-operand
#   action macro/instruction on each byte.
#
# Parameters:
#   body_op - Single 0-operand instruction or macro name to execute per byte
#             (e.g., WAVE_UART, WAVE_MANCH, WAVE_PWM8, WAVE_SYNC).
#
# Required Pin Profile:
#   Depends on body_op (e.g., DATA output for UART/PWM/MANCH).
#
# Register/Slot Effects:
#   Reads each packet byte into ACC; advances CURSOR to end of assigned slice.
#   Additional slot/register effects depend on body_op.
#
# Timing Limitations:
#   Loop branch overhead (NEXT + MORE) occurs between consecutive bytes;
#   inter-byte timing is NOT guaranteed gap-free across scheduler rounds.
#
# Error Handling:
#   GET traps with 0xFD if entered when cursor is already at/past job_size.
# ------------------------------------------------------------------------------
.macro FOREACH_PACKET_BYTE body_op
@@loop_byte:
    GET
    body_op
    NEXT
    MORE @@loop_byte
.endm

# ------------------------------------------------------------------------------
# Macro: CALL_SAFE
#   Calls a subroutine using the single-level hardware return link.
#   The assembler statically verifies that no nested CALL is reachable from
#   target_lbl and that the CALL is not placed at IMEM address 127.
#
# Parameters:
#   target_lbl - Label or word address (0..127) of subroutine ending in RET.
#
# Required Pin Profile:
#   None
#
# Register/Slot Effects:
#   Sets context LINK = PC + 1 and sets linked flag; branches to target_lbl.
#   ACC, CURSOR, LOOP, and packet slot are preserved into the subroutine.
#
# Timing Limitations:
#   Single branch instruction (1 issue turn).
#
# Error Handling:
#   Assembler rejects nested CALL reachability or CALL at PC 127.
#   Hardware traps with 0xFD (ILLEGAL) if LINK is already active.
# ------------------------------------------------------------------------------
.macro CALL_SAFE target_lbl
    CALL target_lbl
.endm
