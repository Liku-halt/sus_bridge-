# Verification plan

Use self-checking simulations with explicit assertions and timeout. Test SPI framing/readback, CDC assumptions, memory bounds, branch/wait, independent lane operands, masks, command busy/done, mailbox backpressure, simultaneous events and reset during work. Check GPIO contention and output-enable safety. Compare protocol waveforms to documented timing requirements.

Record tool versions, commands, commit SHA, logs and measured area/timing. Run official Tiny Tapeout checks after integration. No test has been run in this initial scaffold.
