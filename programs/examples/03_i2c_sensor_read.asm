# ==============================================================================
# Example 03: I2C Single-Controller Sensor Register Read
#
# Reads 1..16 bytes from 7-bit target 0x48 (0x90 write / 0x91 read), register 0x0F,
# using repeated START, SCL clock-stretching wait, ACK/NACK handling (FAIL 0x21),
# timeout detection (FAIL 0x22), and reusable CALL/RET subroutines.
#
# Host Profile Setup (Context 0, 0x3000):
#   DATA = I2C_SDA (G0), SIDE = I2C_SCL (G1), SENSE = GPIO_NONE (31)
#   entry = 0 (i2c_read_main), period = 660, timeout = 0 (or finite budget)
# ==============================================================================

.include "apex_i2c.inc"

.port I2C_SDA, G0, BIDIR
.port I2C_SCL, G1, BIDIR

.equ SENSOR_ADDR,    0x48
.equ SENSOR_REG,     0x0F
.equ I2C_HALF_TICKS, 330
.equ I2C_Q_HIGH,     160
.equ I2C_Q_LOW,      170
.equ ERR_I2C_NACK,   0x21
.equ ERR_I2C_TMO,    0x22

i2c_read_main:
    I2C_READ_REG SENSOR_ADDR, SENSOR_REG, I2C_HALF_TICKS, i2c_timeout
    HALT

    I2C_SUBROUTINES I2C_HALF_TICKS, I2C_Q_HIGH, I2C_Q_LOW, ERR_I2C_NACK, ERR_I2C_TMO
