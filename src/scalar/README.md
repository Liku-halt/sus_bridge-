# Shared instruction and packet control

[apex_core](apex_core.v) implements all five architectural contexts, slot allocation, shared scratch and event registers, monitor, IRQ and registered GPIO routing. The scalar uses the same decoder as the four lanes. See the [ISA](../../version%203.0/ISA.md) for widths, restrictions and programming rules.
