`timescale 1ns/1ps
//
// The assignment 1 text analyzer, running on the assignment 3 processor.
//
// The testbench writes a string into data memory one character per word,
// runs the CPU until it halts, and checks the five counts the program
// leaves at 0x300. The expected numbers are the ones the MARS version of
// this algorithm prints for the same input, including the worked example
// from the assignment 1 brief -- so a disagreement means the processor
// and the assembler-level program disagree about MIPS, which is exactly
// what this test is for.
//
//   iverilog -g2012 -o tb_text.vvp rtl/*.v tb/tb_textanalyze.v
//   vvp tb_text.vvp
//
module tb_textanalyze;

    localparam STR_BASE = 32'h200;
    localparam RES_BASE = 32'h300;

    reg  clk = 0;
    reg  rst = 1;
    wire [31:0] dbg_pc, dbg_instr;

    integer passes = 0;
    integer fails  = 0;

    mips_cpu dut (
        .clk      (clk),
        .rst      (rst),
        .dbg_pc   (dbg_pc),
        .dbg_instr(dbg_instr)
    );

    always #5 clk = ~clk;

    // ---- put a string into data memory, one character per word -------
    task load_string;
        input [255:0] s;        // right-aligned, as Verilog packs strings
        input integer len;
        integer i;
        reg [7:0] ch;
        begin
            for (i = 0; i < len; i = i + 1) begin
                ch = s[8*(len-1-i) +: 8];
                dut.u_dmem.mem[(STR_BASE >> 2) + i] = {24'b0, ch};
            end
            dut.u_dmem.mem[(STR_BASE >> 2) + len] = 32'd0;   // terminator
        end
    endtask

    task clear_results;
        integer i;
        begin
            for (i = 0; i < 5; i = i + 1)
                dut.u_dmem.mem[(RES_BASE >> 2) + i] = 32'hDEAD_BEEF;
        end
    endtask

    // ---- reset, run to the halt loop ---------------------------------
    task run_cpu;
        integer cycles;
        reg [31:0] prev_pc;
        reg halted;
        begin
            rst = 1;
            repeat (2) @(posedge clk);
            @(negedge clk);
            rst = 0;

            halted  = 0;
            prev_pc = 32'hFFFF_FFFF;
            cycles  = 0;
            while (!halted && cycles < 20000) begin
                @(posedge clk);
                #1;
                if (dbg_pc == prev_pc && cycles > 4) halted = 1;
                prev_pc = dbg_pc;
                cycles  = cycles + 1;
            end
            if (!halted) begin
                $display("TIMEOUT: no halt loop after %0d cycles (pc = 0x%08h)",
                         cycles, dbg_pc);
                $fatal(1, "timeout");
            end
        end
    endtask

    task check_one;
        input [31:0] offset;
        input [31:0] expected;
        input [127:0] name;
        reg [31:0] got;
        begin
            got = dut.u_dmem.mem[(RES_BASE + offset) >> 2];
            if (got !== expected) begin
                $display("        FAIL %-12s got %0d, expected %0d",
                         name, got, expected);
                fails = fails + 1;
            end else begin
                $display("        %-12s %0d", name, got);
                passes = passes + 1;
            end
        end
    endtask

    task analyze;
        input [255:0] s;
        input integer len;
        input integer n_chars, n_vowels, n_cons, n_digits, n_spaces;
        begin
            $display("");
            $display("  \"%0s\"", s);
            clear_results();
            load_string(s, len);
            run_cpu();
            check_one(32'd0,  n_chars,  "characters");
            check_one(32'd4,  n_vowels, "vowels");
            check_one(32'd8,  n_cons,   "consonants");
            check_one(32'd12, n_digits, "digits");
            check_one(32'd16, n_spaces, "spaces");
        end
    endtask

    initial begin
        $readmemh("programs/textanalyze.hex", dut.u_imem.mem);

        $display("");
        $display("=== the assignment 1 algorithm, on the assignment 3 CPU ===");

        // Every row here was produced by running the MARS version of the
        // same algorithm on the same string, not by counting in my head.
        // The MIPS Assembly row is why: I wrote 4 vowels for it, and both
        // implementations said 3. They were right -- y is not a vowel
        // under the definition assignment 1 uses.
        //
        //       string              len  chars vowels cons digits spaces
        analyze("Hello World 123",   15,  15,   3,     7,   3,     2);
        analyze("aeiou",              5,   5,   5,     0,   0,     0);
        analyze("MIPS Assembly 2025", 18, 18,   3,     9,   4,     2);
        analyze("   ",                3,   3,   0,     0,   0,     3);
        analyze("AEIOUaeiou",        10,  10,  10,     0,   0,     0);
        analyze("a1 b2",              5,   5,   1,     1,   2,     1);

        $display("");
        $display("========================================");
        $display("  %0d passed, %0d failed", passes, fails);
        if (fails == 0) $display("  RESULT: PASS");
        else            $display("  RESULT: FAIL");
        $display("========================================");
        $display("");

        if (fails != 0) $fatal(1, "testbench failed");
        $finish;
    end

    initial begin
        #2000000;
        $display("TIMEOUT: testbench did not finish");
        $fatal(1, "timeout");
    end

endmodule
