// Optional test-only issue trace, including instructions that may trap.
always @(posedge clk)
    if ($test$plusargs("coverage") && dut.core.issue && dut.valid)
        $display("ISSUE %h %h", dut.core.id, dut.instruction);
