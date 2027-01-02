# ==============================================================================
# APEX V3.0 I2C Single-Controller Macro Library (programs/lib/apex_i2c.inc)
#
# Open-drain bit-banged I2C controller primitives with clock stretching support,
# repeated START, ACK/NACK verification, and CALL/RET subroutines to fit
# comfortably within the 128-word instruction memory.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: I2C_WAIT_BUS_FREE
#   Waits until both SCL (SIDE) and SDA (DATA) sample high (bus idle),
#   branching to timeout_lbl if either line remains low past the timeout.
#
# Parameters:
#   timeout_lbl - Label to branch on WAIT1 timeout (default i2c_timeout).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) MUST both be bound to G0..G7 (BIDIR) with
#   external pull-up resistors.
#
# Register/Slot Effects:
#   Clears ERROR on WAIT1; sets ERROR=1 if timeout expires. ACC unchanged.
#
# Timing Limitations:
#   Subject to 2-FF input synchronization and configured wait timeout
#   (timeout=0 waits indefinitely).
#
# Error Handling:
#   JERR branches to timeout_lbl if WAIT1 expires. Traps 0xFD if DATA or SIDE
#   is not readable (G0..G7).
# ------------------------------------------------------------------------------
.macro I2C_WAIT_BUS_FREE timeout_lbl=i2c_timeout
    PORT_WAIT1 SIDE
    JERR timeout_lbl
    PORT_WAIT1 DATA
    JERR timeout_lbl
.endm

# ------------------------------------------------------------------------------
# Macro: I2C_START
#   Generates an I2C START condition (SDA pulled low while SCL is high, then
#   SCL pulled low) using open-drain DRAIN operations.
#
# Parameters:
#   half_ticks - Half-bit delay in system clocks (1..4095, default 330).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) bound to G0..G7 (BIDIR) with pull-ups.
#   Both lines must currently be released high (e.g. via I2C_WAIT_BUS_FREE).
#
# Register/Slot Effects:
#   Drives DATA=0 (DRAIN) then SIDE=0 (DRAIN). No ACC/CURSOR changes.
#
# Timing Limitations:
#   Half-bit timing includes half_ticks plus instruction fetch/execute latency.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if DATA or SIDE is not G0..G7.
# ------------------------------------------------------------------------------
.macro I2C_START half_ticks=330
    DELAY half_ticks
    PORT_DRAIN DATA
    DELAY half_ticks
    PORT_DRAIN SIDE
.endm

# ------------------------------------------------------------------------------
# Macro: I2C_REP_START
#   Generates an I2C repeated START condition (releases SDA if needed? Caller
#   ensures SDA is already floated from ACK, releases SCL with clock-stretch
#   wait, pulls SDA low while SCL is high, then pulls SCL low).
#
# Parameters:
#   half_ticks  - Half-bit delay in system clocks (1..4095, default 330).
#   timeout_lbl - Branch target if SCL stretch wait expires (default i2c_timeout).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) bound to G0..G7 (BIDIR) with pull-ups.
#   DATA must be released high before calling I2C_REP_START.
#
# Register/Slot Effects:
#   Clears ERROR on WAIT1 SIDE. Sets SIDE=DRAIN, DATA=DRAIN on completion.
#
# Timing Limitations:
#   Respects target clock stretching via WAIT1 SIDE before SDA falling edge.
#
# Error Handling:
#   JERR branches to timeout_lbl on SCL stretch timeout. Traps 0xFD if pins
#   are not G0..G7.
# ------------------------------------------------------------------------------
.macro I2C_REP_START half_ticks=330, timeout_lbl=i2c_timeout
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR timeout_lbl
    DELAY half_ticks
    PORT_DRAIN DATA
    DELAY half_ticks
    PORT_DRAIN SIDE
.endm

# ------------------------------------------------------------------------------
# Macro: I2C_STOP
#   Generates an I2C STOP condition by pulling SDA low, releasing SCL high
#   (waiting for stretch release), and releasing SDA high. Uses the shared
#   i2c_stop subroutine if emitted by I2C_SUBROUTINES, or inline when
#   inline_mode is used; this macro emits the inline STOP sequence directly.
#
# Parameters:
#   half_ticks  - Half-bit delay in system clocks (1..4095, default 330).
#   timeout_lbl - Branch target if SCL stretch wait expires (default i2c_timeout).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) bound to G0..G7 (BIDIR) with pull-ups.
#
# Register/Slot Effects:
#   Leaves both DATA and SIDE released (OE=0). ACC unchanged.
#
# Timing Limitations:
#   Each phase adds half_ticks plus instruction scheduling latency.
#
# Error Handling:
#   JERR branches to timeout_lbl if target holds SCL low past timeout.
# ------------------------------------------------------------------------------
.macro I2C_STOP half_ticks=330, timeout_lbl=i2c_timeout
    PORT_DRAIN DATA
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR timeout_lbl
    DELAY half_ticks
    PORT_FLOAT DATA
    DELAY half_ticks
.endm

# ------------------------------------------------------------------------------
# Macro: I2C_SUBROUTINES
#   Emits reusable single-level CALL/RET subroutines to conserve IMEM:
#     - i2c_write_byte : transmits ACC[7:0] MSB-first via ODBIT, checks ACK;
#                        on NACK, jumps to i2c_stop_nack (STOP + FAIL err_nack).
#     - i2c_read_byte  : reads 8 bits MSB-first into ACC[7:0] via INBIT.
#     - i2c_clock      : pulses SCL high (with stretch wait) then low; used for
#                        controller ACK/NACK bit.
#     - i2c_stop       : emits STOP condition; jumps to i2c_nack_failure if
#                        ACC != 0, otherwise returns (RET).
#     - i2c_nack_failure : executes FAIL err_nack (default 0x21).
#     - i2c_timeout    : executes FAIL err_timeout (default 0x22).
#   Instantiate ONCE per program in a subroutine section (after HALT).
#
# Parameters:
#   half_ticks  - Half-bit delay in clocks (1..4095, default 330).
#   q_high      - Quarter-bit delay before mid-SCL sample (1..4095, default 160).
#   q_low       - Quarter-bit delay after mid-SCL sample (1..4095, default 170).
#   err_nack    - FAIL code on target NACK (1..255, default 0x21).
#   err_timeout - FAIL code on bus/stretch timeout (1..255, default 0x22).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) bound to G0..G7 (BIDIR) with external pull-ups.
#
# Register/Slot Effects:
#   i2c_write_byte: consumes ACC[7:0], overwrites LOOP (8), ACC=0 on ACK (1 on
#                   NACK before branching to i2c_stop).
#   i2c_read_byte : overwrites ACC with received byte, overwrites LOOP (8).
#   i2c_clock     : preserves ACC and CURSOR.
#   i2c_stop      : preserves ACC; returns if ACC==0, fails err_nack if ACC!=0.
#
# Timing Limitations:
#   Clock rate is bounded below 1 / (2 * half_ticks + scheduler overhead).
#   At 66 MHz with half_ticks=330, nominal SCL rate is < 100 kHz.
#   Wait timeout applies to every SCL high stretch check.
#   Single-level hardware return link: subroutines must NOT contain CALL.
#
# Error Handling:
#   Target NACK issues STOP then FAIL err_nack (0x21).
#   SCL stretch or bus-free wait timeout jumps to i2c_timeout -> FAIL err_timeout (0x22).
# ------------------------------------------------------------------------------
.macro I2C_SUBROUTINES half_ticks=330, q_high=160, q_low=170, err_nack=0x21, err_timeout=0x22
i2c_stop:
    PORT_DRAIN DATA
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR i2c_timeout
    DELAY half_ticks
    PORT_FLOAT DATA
    DELAY half_ticks
    JNZ i2c_nack_failure
    RET
i2c_write_byte:
    COUNT 8
@@outbit:
    PORT_OD_WRITE_BIT
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR i2c_timeout
    DELAY half_ticks
    PORT_DRAIN SIDE
    LOOP @@outbit
    PORT_FLOAT DATA
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR i2c_timeout
    DELAY q_high
    PORT_READ DATA
    DELAY q_low
    PORT_DRAIN SIDE
    JNZ i2c_stop
    RET
i2c_read_byte:
    CLR
    COUNT 8
@@inbit:
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR i2c_timeout
    DELAY q_high
    PORT_OD_READ_BIT
    DELAY q_low
    PORT_DRAIN SIDE
    LOOP @@inbit
    RET
i2c_clock:
    DELAY half_ticks
    PORT_FLOAT SIDE
    PORT_WAIT1 SIDE
    JERR i2c_timeout
    DELAY half_ticks
    PORT_DRAIN SIDE
    RET
i2c_nack_failure:
    FAIL err_nack
i2c_timeout:
    FAIL err_timeout
.endm

# ------------------------------------------------------------------------------
# Macro: I2C_READ_REG
#   Performs a complete I2C register-read transaction from a 7-bit target:
#   bus-free wait -> START -> write (addr<<1) -> write reg -> repeated START ->
#   write ((addr<<1)|1) -> read N bytes into packet slot via PUT (ACKing all
#   intermediate bytes and NACKing the final byte) -> STOP.
#   Requires I2C_SUBROUTINES to be instantiated in the same IMEM image.
#
# Parameters:
#   dev_addr_7bit - 7-bit I2C target address (e.g., 0x48).
#   reg_addr      - 8-bit target register address (e.g., 0x0F).
#   half_ticks    - Half-bit delay in clocks (1..4095, default 330).
#   timeout_lbl   - Timeout error label (default i2c_timeout).
#
# Required Pin Profile:
#   DATA (SDA) and SIDE (SCL) bound to G0..G7 (BIDIR) with external pull-ups.
#
# Register/Slot Effects:
#   Overwrites ACC and LOOP; replaces all remaining placeholder bytes in the
#   assigned packet slot from CURSOR onward via PUT, advancing CURSOR to end.
#
# Timing Limitations:
#   Uses single-level CALLs to i2c_write_byte, i2c_read_byte, i2c_clock, and
#   i2c_stop. Supports any packet length 1..16 bytes.
#
# Error Handling:
#   On address/register NACK, i2c_write_byte sends STOP and executes FAIL 0x21.
#   On bus-free or clock-stretch timeout, branches to timeout_lbl (FAIL 0x22).
# ------------------------------------------------------------------------------
.macro I2C_READ_REG dev_addr_7bit, reg_addr, half_ticks=330, timeout_lbl=i2c_timeout
    I2C_WAIT_BUS_FREE timeout_lbl
    I2C_START half_ticks
    LDI (((dev_addr_7bit) << 1) & 0xFE)
    CALL i2c_write_byte
    LDI ((reg_addr) & 0xFF)
    CALL i2c_write_byte
    I2C_REP_START half_ticks, timeout_lbl
    LDI ((((dev_addr_7bit) << 1) | 1) & 0xFF)
    CALL i2c_write_byte
@@rd_loop:
    CALL i2c_read_byte
    PUT
    NEXT
    MORE @@send_ack
    CALL i2c_clock
    JMP @@send_stop
@@send_ack:
    PORT_DRAIN DATA
    CALL i2c_clock
    PORT_FLOAT DATA
    JMP @@rd_loop
@@send_stop:
    CLR
    CALL i2c_stop
.endm
