// Optional test-only commit trace for the assembler/RTL coverage cross-check.
always @(posedge clk)
    if ($test$plusargs("coverage") && dut.core.issue && dut.valid)
        $display("ISSUE %h %h", dut.core.id, dut.instruction);
