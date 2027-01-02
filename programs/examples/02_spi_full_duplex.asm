# ==============================================================================
# Example 02: SPI Mode 0 Full-Duplex Controller with Open-Drain CS
#
# Host Profile Setup (Context 0, 0x3000 + 0x300C):
#   DATA = SPI_MOSI (G10), SIDE = SPI_SCK (G11), SENSE = SPI_MISO (G16)
#   CS   = SPI_CS_N (G2, open-drain with external pull-up), GO = GPIO_NONE (31)
#   entry = 0 (spi_main), period = SPI_CLK_PERIOD (even >= 8, e.g. 32)
# ==============================================================================

.include "apex_gpio_macros.inc"
.include "apex_spi.inc"

.port SPI_MOSI, G10, OUT
.port SPI_SCK,  G11, OUT
.port SPI_MISO, G16, IN
.port SPI_CS_N, G2,  BIDIR

.equ SPI_MODE,       0
.equ CS_GUARD_TICKS, 16
.equ SPI_CLK_PERIOD, 32

spi_main:
    SPI_IDLE_CPOL0
    SPI_XFER_PACKET SPI_MODE, CS_GUARD_TICKS
    HALT
