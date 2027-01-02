# Local timing machines

[apex_wave](apex_wave.v) runs once per lane and once for the scalar. DELAY, WAIT, serial transfers and pulse trains advance on the system clock. The [protocol tests](../../test/tb_protocols.v) check timed edges and synchronization. The [parallel test](../../test/tb_parallel.v) checks independent progress and sampled feedback.
