# ==============================================================================
# APEX V3.0 SPI Controller Macro Library (programs/lib/apex_spi.inc)
#
# Supports all four SPI CPOL/CPHA modes (0..3) full-duplex MSB-first exchange
# with open-drain CS control and in-place packet RX writeback.
# ==============================================================================

# ------------------------------------------------------------------------------
# Macro: SPI_IDLE_CPOL0
#   Sets the SPI clock line (SIDE) to its idle-low level for SPI Mode 0 or 1.
#   Must be called before asserting chip select (CSLOW).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   SIDE bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#
# Register/Slot Effects:
#   Drives SIDE=0. No ACC, CURSOR, or packet slot effects.
#
# Timing Limitations:
#   Single PIN instruction; call prior to PIN_CS_LOW / CSLOW.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if SIDE is bound to G15..G19 or GPIO_NONE.
# ------------------------------------------------------------------------------
.macro SPI_IDLE_CPOL0
    PORT_LOW SIDE
.endm

# ------------------------------------------------------------------------------
# Macro: SPI_IDLE_CPOL1
#   Sets the SPI clock line (SIDE) to its idle-high level for SPI Mode 2 or 3.
#   Must be called before asserting chip select (CSLOW).
#
# Parameters:
#   None
#
# Required Pin Profile:
#   SIDE bound to G0..G7 (BIDIR) or G8..G14 (OUT).
#
# Register/Slot Effects:
#   Drives SIDE=1. No ACC, CURSOR, or packet slot effects.
#
# Timing Limitations:
#   Single PIN instruction; call prior to PIN_CS_LOW / CSLOW.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if SIDE is bound to G15..G19 or GPIO_NONE.
# ------------------------------------------------------------------------------
.macro SPI_IDLE_CPOL1
    PORT_HIGH SIDE
.endm

# ------------------------------------------------------------------------------
# Macro: SPI_XFER_BYTE_MODE
#   Exchanges 1 byte full-duplex MSB-first in the selected SPI mode (0..3):
#     mode 0: CPOL=0, CPHA=0 (WAVE SPI0)
#     mode 1: CPOL=0, CPHA=1 (WAVE SPI1)
#     mode 2: CPOL=1, CPHA=0 (WAVE SPI2)
#     mode 3: CPOL=1, CPHA=1 (WAVE SPI3)
#
# Parameters:
#   spi_mode - Integer constant 0..3 (default 0). Maps 0->SPI0(1), 1->SPI1(7),
#              2->SPI2(8), 3->SPI3(9); out-of-range values fail assembly.
#
# Required Pin Profile:
#   DATA (MOSI) bound to G0..G14; SIDE (SCK) bound to G0..G14 (distinct);
#   SENSE (MISO) bound to G0..G7 or G15..G19 (readable).
#   Host profile period MUST be even and >= 8 system clocks.
#
# Register/Slot Effects:
#   Transmits ACC[7:0] on DATA while clocking SIDE; replaces ACC[7:0] with
#   the 8 bits sampled from SENSE. Clears ERROR on issue.
#
# Timing Limitations:
#   Each bit spans exactly period clocks (period/2 per half-cycle).
#   Minimum period >= 8 and even. Idle clock polarity should match spi_mode
#   via SPI_IDLE_CPOL0 (0,1) or SPI_IDLE_CPOL1 (2,3) before CS assertion.
#
# Error Handling:
#   Assembly fails if spi_mode is outside 0..3. Runtime traps with 0xFD
#   (ILLEGAL) if period < 8, period is odd, or DATA/SIDE pins are invalid.
# ------------------------------------------------------------------------------
.macro SPI_XFER_BYTE_MODE spi_mode=0
    WAVE (1 + (spi_mode) + 5 * (((spi_mode) + 3) >> 2) + 100 * ((spi_mode) >> 2))
.endm

# ------------------------------------------------------------------------------
# Macro: SPI_XFER_PACKET
#   Asserts open-drain CS low, exchanges all remaining bytes in the assigned
#   packet slot full-duplex in the given SPI mode (writing RX bytes back via
#   PUT), and releases CS high.
#   Caller must initialize idle SCK polarity (SPI_IDLE_CPOL0/1) first.
#
# Parameters:
#   spi_mode - SPI mode 0..3 (default 0).
#   cs_delay - System clock delay after CS assert and before CS release
#              (1..4095, default 16).
#
# Required Pin Profile:
#   DATA (MOSI): G0..G14; SIDE (SCK): G0..G14; SENSE (MISO): G0..G7 or G15..G19;
#   CS (CS_N): G0..G7 (BIDIR, distinct from DATA/SIDE, with external pull-up).
#   Host profile period MUST be even and >= 8.
#
# Register/Slot Effects:
#   Overwrites ACC and replaces every assigned slot byte in place with MISO RX
#   data. Advances CURSOR to end of assigned slice. Asserts/releases CS.
#
# Timing Limitations:
#   CS setup and hold delays are >= cs_delay clocks. Inter-byte gaps exist
#   while CS remains continuously asserted low across the packet.
#
# Error Handling:
#   Traps with 0xFD (ILLEGAL) if CS >= 8, period < 8/odd, or PUT is executed
#   in a multi-reader broadcast group.
# ------------------------------------------------------------------------------
.macro SPI_XFER_PACKET spi_mode=0, cs_delay=16
    PORT_CS_ASSERT
    DELAY cs_delay
@@spi_byte:
    GET
    SPI_XFER_BYTE_MODE spi_mode
    PUT
    NEXT
    MORE @@spi_byte
    DELAY cs_delay
    PORT_CS_RELEASE
.endm
