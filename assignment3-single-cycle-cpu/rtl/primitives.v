// Small combinational parts, written as dataflow.
//
// Assignment 2 built these from gates; this project asks for the
// opposite style -- continuous assignments and module composition --
// so the same adder that took 32 full-adder instances there is one
// line here. The two assignments are the same circuit described at two
// levels, not a progression.

`timescale 1ns/1ps
`default_nettype none

// ---------------------------------------------------------------------
// 32-bit adder.
// ---------------------------------------------------------------------
module add32 (
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] y
);
    assign y = a + b;
endmodule


// ---------------------------------------------------------------------
// Immediate extension.
//
// sign=1 replicates bit 15; sign=0 pads with zeros. ANDI, ORI and XORI
// zero-extend; everything else with a 16-bit immediate sign-extends.
// ---------------------------------------------------------------------
module imm_extender (
    input  wire [15:0] imm,
    input  wire        sign,
    output wire [31:0] imm_ext
);
    assign imm_ext = sign ? {{16{imm[15]}}, imm} : {16'b0, imm};
endmodule


// ---------------------------------------------------------------------
// Barrel shifter.
//
//   mode 00 SLL, 01 SRL, 10 SRA
//
// SRA shifts a signed value, and getting that right in Verilog takes
// more care than it looks.
//
// Writing the obvious thing inline does NOT work:
//
//     assign y = (mode == 2'b00) ? (a << shamt)
//              : (mode == 2'b01) ? (a >> shamt)
//              : (mode == 2'b10) ? ($signed(a) >>> shamt)   // WRONG HERE
//              : a;
//
// Signedness in Verilog is a property of the whole expression, not of
// one branch. The other arms of that conditional are unsigned, so the
// result type is unsigned, and the $signed() is coerced straight back --
// which turns >>> into a plain logical shift. The testbench caught it:
// sra of 0x80000001 by 4 gave 0x08000000 instead of 0xF8000000, and
// srav gave the same wrong answer.
//
// Computing the arithmetic shift in its own continuous assignment keeps
// it in a self-contained signed context, where >>> means what it says.
// ---------------------------------------------------------------------
module shifter (
    input  wire [31:0] a,
    input  wire [4:0]  shamt,
    input  wire [1:0]  mode,
    output wire [31:0] y
);
    wire signed [31:0] a_signed = a;
    wire        [31:0] sra_y    = a_signed >>> shamt;

    assign y = (mode == 2'b00) ? (a << shamt)
             : (mode == 2'b01) ? (a >> shamt)
             : (mode == 2'b10) ? sra_y
             : a;
endmodule


// ---------------------------------------------------------------------
// Program counter.
//
// Synchronous, ACTIVE-HIGH reset, documented here and in the README.
// On reset the PC returns to the reset vector 0x00000000, which is also
// where the instruction memory starts.
// ---------------------------------------------------------------------
module pc_reg (
    input  wire        clk,
    input  wire        rst,
    input  wire [31:0] pc_next,
    output reg  [31:0] pc
);
    always @(posedge clk) begin
        if (rst)
            pc <= 32'h0000_0000;
        else
            pc <= pc_next;
    end
endmodule

`default_nettype wire
