# ==============================================================================
# Example 06: Four Parallel Lanes + Independent Scalar (Macro Architecture)
#
# Matches the exact 5-context concurrent architecture of programs/parallel.asm:
#   - Lane 0 (entry 0):  UART TX on G8  (striped group slot with Lane 1)
#   - Lane 1 (entry 0):  UART TX on G9  (striped group slot with Lane 0)
#   - Lane 2 (entry 8):  SPI Mode 0 full-duplex on G10/G11/G16 with CS G2
#   - Scalar (entry 24): PACK first 32 bits -> SCRATCH0, REWIND, Manchester G12
#   - Lane 3 (entry 40): I2C sensor read 0x48 reg 0x0F on G0/G1 (with stretch/NACK)
# All five contexts arm on shared GO trigger G19 (ui_in[7]).
# ==============================================================================

.include "apex_core_macros.inc"
.include "apex_handshake.inc"
.include "apex_uart.inc"
.include "apex_spi.inc"
.include "apex_manchester.inc"
.include "apex_i2c.inc"

.port L0_UART_TX,   G8,  OUT
.port L1_UART_TX,   G9,  OUT
.port L2_SPI_MOSI,  G10, OUT
.port L2_SPI_SCK,   G11, OUT
.port L2_SPI_MISO,  G16, IN
.port L2_SPI_CS,    G2,  BIDIR
.port L3_I2C_SDA,   G0,  BIDIR
.port L3_I2C_SCL,   G1,  BIDIR
.port SCALAR_MANCH, G12, OUT
.port SHARED_GO,    G19, IN

.equ SPI_CS_DELAY,   16
.equ I2C_ADDR_7BIT,  0x48
.equ I2C_REG_ADDR,   0x0F
.equ I2C_HALF_TICKS, 330

# Lanes 0 & 1: Striped UART TX (PC 0)
uart_entry:
    UART_TX_INIT DATA
    HS_WAIT_GO
    UART_TX_PACKET
    HALT

# Lane 2: SPI Mode 0 Full-Duplex with Open-Drain CS (PC 8)
.org 8
spi_entry:
    SPI_IDLE_CPOL0
    HS_WAIT_GO
    SPI_XFER_PACKET 0, SPI_CS_DELAY
    HALT

# Context 4 (Scalar): Pack 32 bits to SCRATCH0, rewind, Manchester TX (PC 24)
.org 24
scalar_entry:
    HS_WAIT_GO
    PACK_U32_SCRATCH SCRATCH0
    REWIND
    MANCH_TX_PACKET
    HALT

# Lane 3: I2C Single-Controller Sensor Register Read (PC 40)
.org 40
i2c_entry:
    HS_WAIT_GO
    I2C_READ_REG I2C_ADDR_7BIT, I2C_REG_ADDR, I2C_HALF_TICKS, i2c_timeout
    HALT

    I2C_SUBROUTINES I2C_HALF_TICKS, 160, 170, 0x21, 0x22
