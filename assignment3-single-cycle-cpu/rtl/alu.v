// ALU and ALU control.
//
// The ALU computes every operation and selects one, and reports three
// flags the branch unit needs: zero, signed less-than and unsigned
// less-than. Keeping the comparisons here means the branch decision is
// a decode of flags rather than a second subtractor in the datapath.

`timescale 1ns/1ps
`default_nettype none

// ---------------------------------------------------------------------
// ALU operation encoding. One place, so alu_control and alu agree.
// ---------------------------------------------------------------------
//   00000 AND    00001 OR     00010 XOR    00011 NOR
//   00100 ADD    00101 SUB    00110 SLT    00111 SLTU
//   01000 SLL    01001 SRL    01010 SRA    01011 LUI
//   01100 PASS_B (used for the link address and for jr/jalr paths)
// ---------------------------------------------------------------------

module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [4:0]  shamt,
    input  wire [4:0]  sel,
    output wire [31:0] y,
    output wire        zero,
    output wire        lt_signed,
    output wire        lt_unsigned
);
    localparam [4:0] OP_AND  = 5'd0,  OP_OR   = 5'd1,  OP_XOR = 5'd2,
                     OP_NOR  = 5'd3,  OP_ADD  = 5'd4,  OP_SUB = 5'd5,
                     OP_SLT  = 5'd6,  OP_SLTU = 5'd7,  OP_SLL = 5'd8,
                     OP_SRL  = 5'd9,  OP_SRA  = 5'd10, OP_LUI = 5'd11,
                     OP_PASSB = 5'd12;

    wire [31:0] sum  = a + b;
    wire [31:0] diff = a - b;

    // Comparison flags. These describe a vs b regardless of which
    // operation was selected, so the branch unit can use them for beq /
    // bne / bltz / bgez / blez / bgtz without a second comparator.
    assign lt_signed   = ($signed(a) < $signed(b));
    assign lt_unsigned = (a < b);

    wire [31:0] shift_out;
    wire [1:0]  shift_mode = (sel == OP_SLL) ? 2'b00
                           : (sel == OP_SRL) ? 2'b01
                           :                   2'b10;

    shifter u_sh (
        .a    (b),            // shifts operate on rt
        .shamt(shamt),
        .mode (shift_mode),
        .y    (shift_out)
    );

    assign y = (sel == OP_AND)   ? (a & b)
             : (sel == OP_OR)    ? (a | b)
             : (sel == OP_XOR)   ? (a ^ b)
             : (sel == OP_NOR)   ? ~(a | b)
             : (sel == OP_ADD)   ? sum
             : (sel == OP_SUB)   ? diff
             : (sel == OP_SLT)   ? {31'b0, lt_signed}
             : (sel == OP_SLTU)  ? {31'b0, lt_unsigned}
             : (sel == OP_SLL)   ? shift_out
             : (sel == OP_SRL)   ? shift_out
             : (sel == OP_SRA)   ? shift_out
             : (sel == OP_LUI)   ? {b[15:0], 16'b0}
             : (sel == OP_PASSB) ? b
             :                     32'b0;

    // zero compares the two operands, not the result: beq needs
    // "a equals b", which is the subtraction being zero.
    assign zero = (a == b);
endmodule


// ---------------------------------------------------------------------
// ALU control: alu_op from the main control plus funct for R-type.
//
//   alu_op  meaning
//   0000    decode from funct (R-type)
//   0001    ADD      (addi, addiu, lw, sw)
//   0010    SUB      (unused by any instruction, kept for branches)
//   0011    AND      (andi)
//   0100    OR       (ori)
//   0101    XOR      (xori)
//   0110    SLT      (slti)
//   0111    SLTU     (sltiu)
//   1000    LUI      (lui)
//   1001    PASS_B   (link address write-back)
// ---------------------------------------------------------------------
module alu_control (
    input  wire [3:0] alu_op,
    input  wire [5:0] funct,
    output wire [4:0] alu_sel
);
    localparam [4:0] OP_AND  = 5'd0,  OP_OR   = 5'd1,  OP_XOR = 5'd2,
                     OP_NOR  = 5'd3,  OP_ADD  = 5'd4,  OP_SUB = 5'd5,
                     OP_SLT  = 5'd6,  OP_SLTU = 5'd7,  OP_SLL = 5'd8,
                     OP_SRL  = 5'd9,  OP_SRA  = 5'd10, OP_LUI = 5'd11,
                     OP_PASSB = 5'd12;

    // R-type funct decode.
    //
    // add and addu map to the same operation here, as do sub and subu.
    // The signed forms are specified to trap on overflow; this CPU has
    // no exception mechanism, so they wrap instead. That is a real
    // deviation from MIPS32 and it is written down rather than hidden.
    wire [4:0] from_funct =
          (funct == 6'b100000) ? OP_ADD      // add
        : (funct == 6'b100001) ? OP_ADD      // addu
        : (funct == 6'b100010) ? OP_SUB      // sub
        : (funct == 6'b100011) ? OP_SUB      // subu
        : (funct == 6'b100100) ? OP_AND      // and
        : (funct == 6'b100101) ? OP_OR       // or
        : (funct == 6'b100110) ? OP_XOR      // xor
        : (funct == 6'b100111) ? OP_NOR      // nor
        : (funct == 6'b101010) ? OP_SLT      // slt
        : (funct == 6'b101011) ? OP_SLTU     // sltu
        : (funct == 6'b000000) ? OP_SLL      // sll
        : (funct == 6'b000010) ? OP_SRL      // srl
        : (funct == 6'b000011) ? OP_SRA      // sra
        : (funct == 6'b000100) ? OP_SLL      // sllv
        : (funct == 6'b000110) ? OP_SRL      // srlv
        : (funct == 6'b000111) ? OP_SRA      // srav
        :                        OP_ADD;     // jr/jalr and anything else

    assign alu_sel = (alu_op == 4'b0000) ? from_funct
                   : (alu_op == 4'b0001) ? OP_ADD
                   : (alu_op == 4'b0010) ? OP_SUB
                   : (alu_op == 4'b0011) ? OP_AND
                   : (alu_op == 4'b0100) ? OP_OR
                   : (alu_op == 4'b0101) ? OP_XOR
                   : (alu_op == 4'b0110) ? OP_SLT
                   : (alu_op == 4'b0111) ? OP_SLTU
                   : (alu_op == 4'b1000) ? OP_LUI
                   : (alu_op == 4'b1001) ? OP_PASSB
                   :                       OP_ADD;
endmodule

`default_nettype wire
