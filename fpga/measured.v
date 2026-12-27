// What measure.py puts on the FPGA besides the designs themselves.

`timescale 1ns/1ps
`default_nettype none

// ---------------------------------------------------------------------
// The processor with a program and 4 KB of data memory. The data memory has
// to answer within the cycle, which a block RAM does not do, so it becomes
// distributed RAM, made of LUTs. The program fits into a block RAM after
// all: its address is the PC, a register, and Yosys moves that register into
// the memory.
// ---------------------------------------------------------------------
module processor (
    input  wire        clk,
    input  wire        rst,
    output wire [31:0] pc,
    output wire        syscall,
    output wire        illegal
);
    parameter PROGRAM = "textanalyze.hex";

    reg [31:0] rom [0:255];
    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1) rom[i] = 32'd0;
        $readmemh(PROGRAM, rom);
    end

    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_byte_en;
    wire        mem_read;

    mips_core u_core (
        .clk        (clk),
        .rst        (rst),
        .pc         (pc),
        .instr      (rom[pc[9:2]]),
        .mem_addr   (mem_addr),
        .mem_read   (mem_read),
        .mem_byte_en(mem_byte_en),
        .mem_wdata  (mem_wdata),
        .mem_rdata  (mem_rdata),
        .syscall    (syscall),
        .illegal    (illegal)
    );

    dmem #(.WORDS(1024)) u_dmem (
        .clk     (clk),
        .mem_read(mem_read),
        .byte_en (mem_byte_en),
        .addr    (mem_addr),
        .wd      (mem_wdata),
        .rd      (mem_rdata)
    );
endmodule


// ---------------------------------------------------------------------
// The operators that the briefs rule out, to see what the rules cost.
// ---------------------------------------------------------------------
module adder_operator (
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] sum,
    output wire        carry_out
);
    assign {carry_out, sum} = a + b;
endmodule

module multiplier_operator (
    input  wire [31:0] multiplicand,
    input  wire [31:0] multiplier,
    output wire [63:0] product
);
    assign product = multiplicand * multiplier;
endmodule

`default_nettype wire
