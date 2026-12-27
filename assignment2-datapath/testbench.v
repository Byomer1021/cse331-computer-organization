`timescale 1ns/1ps
//
// Self-checking testbench for the single-cycle datapath.
//
// Each instruction is applied while the clock is low, the combinational
// result is checked before the rising edge, and the rising edge commits
// the write to the register file. Later instructions read those
// registers back, so a write that silently failed shows up as a wrong
// answer two instructions later rather than passing unnoticed.
//
//   iverilog -g2012 -o tb.vvp *.v && vvp tb.vvp
//
module testbench;

    reg         clk = 0;
    reg         reset;
    reg  [31:0] instruction;
    wire [31:0] alu_result;
    wire [31:0] write_data;

    integer passes = 0;
    integer fails  = 0;
    integer i;
    reg [31:0] big;

    mips_single_cycle_datapath uut(
        .clk        (clk),
        .reset      (reset),
        .instruction(instruction),
        .alu_result (alu_result),
        .write_data (write_data)
    );

    always #5 clk = ~clk;

    // ---- encoders, so the tests read as assembly ---------------------
    function [31:0] rtype;
        input [4:0] rs, rt, rd;
        input [5:0] funct;
        begin
            rtype = {6'b000000, rs, rt, rd, 5'b00000, funct};
        end
    endfunction

    function [31:0] itype;
        input [5:0]  op;
        input [4:0]  rs, rt;
        input [15:0] imm;
        begin
            itype = {op, rs, rt, imm};
        end
    endfunction

    // ---- one instruction, one expectation ----------------------------
    task exec;
        input [31:0] instr;
        input [31:0] expected;
        input [255:0] name;
        begin
            @(negedge clk);
            instruction = instr;
            #4;                                 // settle before the edge
            if (alu_result !== expected) begin
                $display("FAIL  %0s", name);
                $display("        alu_result = 0x%08h (%0d)", alu_result, alu_result);
                $display("        expected   = 0x%08h (%0d)", expected, expected);
                fails = fails + 1;
            end else if (write_data !== alu_result) begin
                $display("FAIL  %0s : write_data 0x%08h does not match alu_result 0x%08h",
                         name, write_data, alu_result);
                fails = fails + 1;
            end else begin
                $display("pass  %-34s = 0x%08h (%0d)", name, alu_result, $signed(alu_result));
                passes = passes + 1;
            end
            @(posedge clk);                     // commit the write
        end
    endtask

    // ---- an instruction whose result does not matter -----------------
    task skip;
        input [31:0] instr;
        begin
            @(negedge clk);
            instruction = instr;
            @(posedge clk);
        end
    endtask

    initial begin
        reset       = 1;
        instruction = 32'h00000000;
        repeat (2) @(posedge clk);
        @(negedge clk);
        reset = 0;

        $display("");
        $display("=== I-type ===");
        // addi $1, $0, 10
        exec(itype(6'b001000, 5'd0, 5'd1, 16'd10), 32'd10, "addi $1, $0, 10");
        // addi $2, $0, 20
        exec(itype(6'b001000, 5'd0, 5'd2, 16'd20), 32'd20, "addi $2, $0, 20");
        // addi $3, $1, -15   -> sign extension must reach bit 31
        exec(itype(6'b001000, 5'd1, 5'd3, 16'hFFF1), 32'hFFFFFFFB, "addi $3, $1, -15");
        // andi $4, $2, 0x0F  -> 20 & 15 = 4
        exec(itype(6'b001100, 5'd2, 5'd4, 16'h000F), 32'd4, "andi $4, $2, 0x0F");
        // ori  $5, $1, 0x05  -> 10 | 5 = 15
        exec(itype(6'b001101, 5'd1, 5'd5, 16'h0005), 32'd15, "ori  $5, $1, 0x05");
        // xori $6, $1, 0x0F  -> 10 ^ 15 = 5
        exec(itype(6'b001110, 5'd1, 5'd6, 16'h000F), 32'd5,  "xori $6, $1, 0x0F");
        // slti $7, $1, 100   -> 10 < 100
        exec(itype(6'b001010, 5'd1, 5'd7, 16'd100), 32'd1,  "slti $7, $1, 100");
        // slti $8, $2, 5     -> 20 < 5 is false
        exec(itype(6'b001010, 5'd2, 5'd8, 16'd5),   32'd0,  "slti $8, $2, 5");

        $display("");
        $display("=== R-type ===");
        // add $9, $1, $2   -> 10 + 20
        exec(rtype(5'd1, 5'd2, 5'd9,  6'b100000), 32'd30, "add  $9, $1, $2");
        // sub $10, $2, $1  -> 20 - 10
        exec(rtype(5'd2, 5'd1, 5'd10, 6'b100010), 32'd10, "sub  $10, $2, $1");
        // and $11, $1, $2  -> 10 & 20 = 0
        exec(rtype(5'd1, 5'd2, 5'd11, 6'b100100), 32'd0,  "and  $11, $1, $2");
        // or  $12, $1, $2  -> 10 | 20 = 30
        exec(rtype(5'd1, 5'd2, 5'd12, 6'b100101), 32'd30, "or   $12, $1, $2");
        // xor $13, $1, $2  -> 10 ^ 20 = 30
        exec(rtype(5'd1, 5'd2, 5'd13, 6'b100110), 32'd30, "xor  $13, $1, $2");
        // slt $14, $1, $2  -> 10 < 20
        exec(rtype(5'd1, 5'd2, 5'd14, 6'b101010), 32'd1,  "slt  $14, $1, $2");
        // slt $15, $2, $1  -> 20 < 10 is false
        exec(rtype(5'd2, 5'd1, 5'd15, 6'b101010), 32'd0,  "slt  $15, $2, $1");

        $display("");
        $display("=== signed comparison, where an unsigned SLT would be wrong ===");
        // $3 holds -5 from the addi above; -5 < 10 must be true even
        // though 0xFFFFFFFB is the larger bit pattern.
        exec(rtype(5'd3, 5'd1, 5'd16, 6'b101010), 32'd1, "slt  $16, $3, $1   (-5 < 10)");
        exec(rtype(5'd1, 5'd3, 5'd17, 6'b101010), 32'd0, "slt  $17, $1, $3   (10 < -5)");
        // add across the sign: -5 + 20 = 15
        exec(rtype(5'd3, 5'd2, 5'd18, 6'b100000), 32'd15, "add  $18, $3, $2  (-5 + 20)");
        // sub producing a negative: 10 - 20 = -10
        exec(rtype(5'd1, 5'd2, 5'd19, 6'b100010), 32'hFFFFFFF6, "sub  $19, $1, $2  (10-20)");

        $display("");
        $display("=== register $0 ===");
        // Writing to $0 must not stick.
        exec(itype(6'b001000, 5'd0, 5'd0, 16'd99), 32'd99, "addi $0, $0, 99   (ALU sees 99)");
        // Reading $0 back must still give zero: $0 + $0 = 0.
        exec(rtype(5'd0, 5'd0, 5'd20, 6'b100000), 32'd0, "add  $20, $0, $0  ($0 still 0)");

        $display("");
        $display("=== equal operands ===");
        exec(rtype(5'd3, 5'd3, 5'd21, 6'b101010), 32'd0, "slt  $21, $3, $3  (-5 < -5)");
        exec(rtype(5'd3, 5'd3, 5'd22, 6'b100010), 32'd0, "sub  $22, $3, $3  (-5 - -5)");

        $display("");
        $display("=== SLT where the subtraction overflows ===");
        // There is no lui here, so double 0x7FFF sixteen times to get a
        // large number and subtract it from zero to get a small one.
        // Their difference does not fit in 32 bits, and its sign bit alone
        // would give the wrong answer both ways round.
        exec(itype(6'b001000, 5'd0, 5'd23, 16'h7FFF), 32'h00007FFF, "addi $23, $0, 0x7FFF");
        big = 32'h00007FFF;
        for (i = 0; i < 16; i = i + 1) begin
            big = big + big;
            exec(rtype(5'd23, 5'd23, 5'd23, 6'b100000), big, "add  $23, $23, $23");
        end
        exec(rtype(5'd0, 5'd23, 5'd24, 6'b100010), 32'h80010000, "sub  $24, $0, $23");
        exec(rtype(5'd23, 5'd24, 5'd25, 6'b101010), 32'd0, "slt  $25, $23, $24 (big < small)");
        exec(rtype(5'd24, 5'd23, 5'd25, 6'b101010), 32'd1, "slt  $25, $24, $23 (small < big)");

        $display("");
        $display("=== immediates with the top bit set ===");
        // addi and slti extend the sign, the bitwise ones fill with zeros.
        exec(itype(6'b001101, 5'd0, 5'd26, 16'h8001), 32'h00008001, "ori  $26, $0, 0x8001");
        exec(itype(6'b001110, 5'd3, 5'd26, 16'hFFFF), 32'hFFFF0004, "xori $26, $3, 0xFFFF");
        exec(itype(6'b001100, 5'd3, 5'd26, 16'hFFFF), 32'h0000FFFB, "andi $26, $3, 0xFFFF");
        exec(itype(6'b001010, 5'd0, 5'd26, 16'hFFFF), 32'd0,        "slti $26, $0, -1");

        $display("");
        $display("=== an instruction that is not one of the eleven ===");
        // nor and lui: $26 has to keep the value it gets here.
        exec(itype(6'b001000, 5'd0, 5'd26, 16'd77), 32'd77, "addi $26, $0, 77");
        skip(rtype(5'd1, 5'd2, 5'd26, 6'b100111));
        skip(itype(6'b001111, 5'd0, 5'd26, 16'h1234));
        exec(itype(6'b001000, 5'd26, 5'd27, 16'd0), 32'd77, "addi $27, $26, 0 (still 77)");

        $display("");
        $display("========================================");
        $display("  %0d passed, %0d failed", passes, fails);
        if (fails == 0)
            $display("  RESULT: PASS");
        else
            $display("  RESULT: FAIL");
        $display("========================================");
        $display("");

        if (fails != 0) $fatal(1, "testbench failed");
        $finish;
    end

    // Nothing here should take this long; a hang is a bug, not patience.
    initial begin
        #100000;
        $display("TIMEOUT: the testbench did not finish");
        $fatal(1, "timeout");
    end

endmodule
