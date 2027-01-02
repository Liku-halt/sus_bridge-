# V3.0 initial RTL contract — SPI and live program memory

Recorded before RTL on 2 January 2027. This defines the first vertical slice. The SPI transport handles arbitrary operation bytes. The loader endpoint below implements the program subset. A later router will add packet jobs, monitor and device registers. Neither a lane ISA nor a PLL macro is part of this slice.

## Pins, framing and reset

One supplied system clock. Mode 0 target, MSB first, host drives SCK, MOSI and active-low CS. Dedicated MISO is low when deselected. Use a point-to-point link. Synchronize incoming pins through two registers. Sample on detected rising SCK, advance MISO on detected falling SCK. Require at least eight system cycles each of SCK low, high, CS setup, hold after the final falling edge, and deselected gap. CS must begin and end with SCK low. Keep CS high for at least eight clocks after reset or re-enable. A synchronous active-low reset or enable low invalidates both images and any outstanding reply. MISO is forced low during reset or disable. No storage contents are assumed initialized. A frame held open has no effect until deselected.

## Frame bytes

* Request body in wire order is operation, tag, address high, address low, length, lane mask, profile, flags, then 0–16 bytes. Append CRC high byte then low byte. Maximum 26 bytes. WRITE and SUBMIT payload length equals length. READ uses length for the requested count and sends no payload. ACTIVATE sends two bytes. FETCH sends 24 zero body bytes. All loader commands require mask, profile and flags zero.
* CRC-16/CCITT-FALSE over body only, initial FFFF, polynomial 1021, no reflection or final XOR. ASCII 123456789 gives 29B1. The receiver checks the zero residue including the CRC. This catches accidental bit errors that a length check misses. It is not authentication.
* Response body is status, echoed tag, FF (no slot), zero credits, result length, zero done mask, zero fault mask, zero detail, then 16 result bytes padded with zero. Append the same CRC. Results are byte-addressed, low instruction byte first. MISO shifts the previous response starting at bit zero. No response means a zero body with a valid CRC. Only a complete valid FETCH consumes a ready reply. One request outstanding. Issue FETCH until a nonzero status arrives. An early FETCH may show NOT_READY. A competing command is rejected while busy and cannot replace a reply. Do not replay writes blindly after losing a response. Use readback. Future job deduplication needs separate live tag tracking.
* Status 00 NOT_READY, 01 OK, 02 BAD_FRAME, 03 BAD_COMMAND, 04 BAD_RANGE, 05 BUSY, 06 INCOMPLETE. Framing and CRC errors return BAD_FRAME with tag 00 when the endpoint was free. An invalid FETCH never clears an older response. SPI length or CRC failures are reported on the next FETCH.

## Operation bytes and memory

| Op | Contract |
|---|---|
| 00 FETCH | 24 zero bytes plus CRC. Empty poll is allowed |
| 01 READ | 1–16 bytes from active 0x1000 or staged 0x1100 within the valid extent |
| 02 WRITE | 1–16 bytes to 0x1100 plus byte offset. Offset zero starts or restarts an upload. Later offsets must append exactly. Reject overflow and gaps. No active writes |
| 03 SUBMIT | Reserved for packet router, unsupported by loader |
| 04 RELEASE | Reserved for slot router |
| 05 ACTIVATE | Address 0x1000, length 2, payload [instruction count, entry word index]. Must match all staged bytes exactly, count 1–128, entry below count |
| 06 SNAPSHOT | Reserved for status router |

A single logical instruction space uses two physical banks behind an atomic select. Up to 128 little-endian 16-bit instructions per image. Active fetch is synchronous, one 7-bit word index per clock. Staging writes take one byte per cycle. READ access is for host verification. Physical RAM inference and port costs must be measured. An accepted ACTIVATE only switches if the caller holds quiescent high at the commit edge, meaning no old work including outstanding fetches. Otherwise respond BUSY, preserve staging and retry after drain. At activation suppress the old fetch, emit a one-cycle restart and invalidate staging. Entry and image size checks do not inspect instructions. Branch validation belongs to the assembler and execution unit.

## Internal boundary

The integration module `apex_loader` connects the SPI pins to the program store. Its inputs are clk, rst_n, ena, cs_n, sck, mosi, quiescent, fetch and pc[6:0]. Its outputs are miso, restart, entry_pc[6:0], instruction_valid and instruction[15:0]. The consumer samples instruction only while instruction_valid is asserted. The execution controller owns quiescent and must coordinate restart for every context. The module does not own any device GPIO. The testbench supplies the execution controller inputs until that logic exists.

The SPI receiver emits a one-cycle request or bad-frame pulse only for a free endpoint. Body bits 191:184 are byte 0, down to 7:0 for byte 23. Only the indicated body bytes are meaningful. The endpoint latches the request, keeps ready low while processing or holding a response, and holds reply data stable through the consume pulse. The frontend snapshots reply availability at CS assertion. This dedicated boundary has one initiator and one outstanding command. A future shared router must insert a holding register for downstream stalls. No internal generated clocks.
