`timescale 1ns/1ps
//
// Self-checking testbench: the directed program, one instruction class
// at a time.
//
// The program stores each result to data memory and ends in a self-loop.
// The testbench waits for the PC to stop moving, then compares every
// stored word against the value computed by hand in the comments of
// programs/arith.asm.
//
//   iverilog -g2012 -o tb_arith.vvp rtl/*.v tb/tb_arith.v
//   vvp tb_arith.vvp
//
module tb_arith;

    reg  clk = 0;
    reg  rst = 1;
    wire [31:0] dbg_pc, dbg_instr;

    integer passes = 0;
    integer fails  = 0;
    integer cycles = 0;

    reg [31:0] prev_pc;
    reg        halted;

    mips_cpu dut (
        .clk      (clk),
        .rst      (rst),
        .dbg_pc   (dbg_pc),
        .dbg_instr(dbg_instr)
    );

    always #5 clk = ~clk;

    // Read a word of data memory by its byte address.
    function [31:0] dmem_word;
        input [31:0] byte_addr;
        begin
            dmem_word = dut.u_dmem.mem[byte_addr >> 2];
        end
    endfunction

    task check;
        input [31:0] byte_addr;
        input [31:0] expected;
        input [255:0] name;
        reg [31:0] got;
        begin
            got = dmem_word(byte_addr);
            if (got !== expected) begin
                $display("FAIL  %-0s", name);
                $display("        [0x%03h] = 0x%08h, expected 0x%08h",
                         byte_addr, got, expected);
                fails = fails + 1;
            end else begin
                $display("pass  %-28s [0x%03h] = 0x%08h", name, byte_addr, got);
                passes = passes + 1;
            end
        end
    endtask

    initial begin
        $readmemh("programs/arith.hex", dut.u_imem.mem);

        rst = 1;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;

        // Run until the PC stops changing -- the program's final
        // instruction is "halt: j halt".
        halted  = 0;
        prev_pc = 32'hFFFF_FFFF;
        while (!halted && cycles < 5000) begin
            @(posedge clk);
            #1;
            if (dbg_pc == prev_pc && cycles > 4)
                halted = 1;
            prev_pc = dbg_pc;
            cycles  = cycles + 1;
        end

        if (!halted) begin
            $display("TIMEOUT: no halt loop after %0d cycles (pc = 0x%08h)",
                     cycles, dbg_pc);
            $fatal(1, "timeout");
        end

        $display("");
        $display("halted after %0d cycles at pc = 0x%08h", cycles, dbg_pc);
        $display("");

        $display("=== arithmetic ===");
        check(32'h100, 32'd7,          "add   10 + -3");
        check(32'h104, 32'd7,          "addu  10 + -3");
        check(32'h108, 32'd13,         "sub   10 - -3");
        check(32'h10C, 32'd13,         "subu  10 - -3");
        check(32'h110, 32'd15,         "addiu 10 + 5");

        $display("");
        $display("=== logical ===");
        check(32'h114, 32'h0000000F,   "and   00FF & 0F0F");
        check(32'h118, 32'h00000FFF,   "or    00FF | 0F0F");
        check(32'h11C, 32'h00000FF0,   "xor   00FF ^ 0F0F");
        check(32'h120, 32'hFFFFF000,   "nor   ~(00FF | 0F0F)");
        check(32'h124, 32'h000000F0,   "andi  00FF & 00F0");
        check(32'h128, 32'h0000F0FF,   "ori   zero-extended imm");
        check(32'h12C, 32'h00000000,   "xori  00FF ^ 00FF");

        $display("");
        $display("=== shifts ===");
        check(32'h130, 32'h00000010,   "sll   80000001 << 4");
        check(32'h134, 32'h08000000,   "srl   80000001 >> 4");
        check(32'h138, 32'hF8000000,   "sra   sign bit copied in");
        check(32'h13C, 32'h00000010,   "sllv  amount from rs");
        check(32'h140, 32'h08000000,   "srlv  amount from rs");
        check(32'h144, 32'hF8000000,   "srav  amount from rs");

        $display("");
        $display("=== comparison ===");
        check(32'h148, 32'd1,          "slt   -3 < 10 signed");
        check(32'h14C, 32'd0,          "sltu  same bits, unsigned");
        check(32'h150, 32'd1,          "slti  -3 < 0");
        check(32'h154, 32'd0,          "sltiu sign-extended imm");

        $display("");
        $display("=== lui and memory ===");
        check(32'h158, 32'hABCD0000,   "lui   0xABCD");
        check(32'h160, 32'h12345678,   "lw    reads back what sw wrote");

        $display("");
        $display("=== bytes and halfwords ===");
        check(32'h174, 32'hFFFFFFF2,   "lb    negative byte");
        check(32'h178, 32'h00000034,   "lb    positive byte");
        check(32'h17C, 32'h00000080,   "lbu   no sign");
        check(32'h180, 32'hFFFF8034,   "lh    upper half, negative");
        check(32'h184, 32'h00008034,   "lhu   no sign");
        check(32'h188, 32'h1122DD44,   "sb    byte 1 only");
        check(32'h18C, 32'hCCDD3344,   "sh    upper half only");

        $display("");
        $display("=== control flow ===");
        check(32'h164, 32'd6,          "six branches, all correct");
        check(32'h168, 32'd12,         "j, jal and jr");
        check(32'h16C, 32'd6,          "jalr and the return through it");
        check(32'h170, 32'd55,         "loop summing 1..10");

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
        #200000;
        $display("TIMEOUT: testbench did not finish");
        $fatal(1, "timeout");
    end

endmodule
