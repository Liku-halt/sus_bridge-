# V3.0 SPI program loader

The [wire contract](../../version%203.0/SPI.md) covers Mode 0 timing, CRC, readback and activation. The [self-checking bench](../../test/tb_apex_loader.v) drives the same interface intended for the core.

* `apex_loader.v` connects both modules and exposes one instruction fetch port.
* `apex_spi_frame.v` receives frames, checks CRC-16 and shifts out a held response.
* `apex_program_store.v` implements active and staging images, sequential byte writes, host readback and activation.

The host starts a new image with a WRITE at 0x1100, appends consecutive chunks and checks each reply using FETCH. Verify the staged bytes before ACTIVATE. If an old job is still running, the execution controller must keep quiescent low. On BUSY the image stays staged. A successful switch invalidates the old fetch and pulses restart. On reset or disable both images become invalid.

The standalone loader rejects core commands. The [system top](../top/tt_um_apex.v) routes them to [apex_core](../scalar/apex_core.v). Both configurations passed the [Icarus tests](../../reports/verification.md). Physical memory mapping remains unmeasured.
