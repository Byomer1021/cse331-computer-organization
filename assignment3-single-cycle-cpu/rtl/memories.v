// Register file and the two memories.
//
// These are the parts the brief allows to be behavioural, because they
// are the state. Everything else in this CPU is continuous assignments.

`timescale 1ns/1ps
`default_nettype none

// ---------------------------------------------------------------------
// Register file: two asynchronous read ports, one synchronous write.
//
// $0 is forced to zero on both sides -- reads return zero, writes are
// dropped -- so the array can never disagree with the architecture.
//
// A write and a read of the same register in the same cycle returns the
// OLD value, which is what a single-cycle machine needs: the write
// happens at the edge that ends the instruction.
// ---------------------------------------------------------------------
module reg_file (
    input  wire        clk,
    input  wire        rst,
    input  wire        we,
    input  wire [4:0]  ra1,
    input  wire [4:0]  ra2,
    input  wire [4:0]  wa,
    input  wire [31:0] wd,
    output wire [31:0] rd1,
    output wire [31:0] rd2
);
    reg [31:0] regs [0:31];
    integer    i;

    assign rd1 = (ra1 == 5'd0) ? 32'd0 : regs[ra1];
    assign rd2 = (ra2 == 5'd0) ? 32'd0 : regs[ra2];

    always @(posedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1)
                regs[i] <= 32'd0;
        end else if (we && wa != 5'd0) begin
            regs[wa] <= wd;
        end
    end
endmodule


// ---------------------------------------------------------------------
// Instruction memory: read-only, asynchronous, word-addressed.
//
// Byte address in, word out. Instruction fetch is word-aligned, so
// addr[1:0] is ignored rather than trusted.
//
// The program is loaded by the testbench with $readmemh into this
// array through a hierarchical reference, so one CPU build can run
// several programs without re-elaborating.
// ---------------------------------------------------------------------
module imem #(
    parameter WORDS = 1024
)(
    input  wire [31:0] addr,
    output wire [31:0] instr
);
    reg [31:0] mem [0:WORDS-1];
    integer    i;

    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            mem[i] = 32'h0000_0000;
    end

    wire [31:0] word_index = addr >> 2;

    // Out of range fetches read as zero, which decodes to
    // "sll $0, $0, 0" -- a no-op -- instead of X propagating through
    // the whole datapath and making every later signal unreadable.
    assign instr = (word_index < WORDS) ? mem[word_index] : 32'h0000_0000;
endmodule


// ---------------------------------------------------------------------
// Data memory: asynchronous read, synchronous write, four bytes wide.
//
// It always reads the whole word. A store says which of the four bytes
// it means, and the others keep their value.
//
// Asynchronous read is what single-cycle requires: the load has to
// deliver its data in the same cycle it is issued. An FPGA block RAM
// would read synchronously and this would need a second cycle or a
// registered path -- noted in the README as the one compromise a real
// BRAM mapping would force.
// ---------------------------------------------------------------------
module dmem #(
    parameter WORDS = 1024
)(
    input  wire        clk,
    input  wire        mem_read,
    input  wire [3:0]  byte_en,
    input  wire [31:0] addr,
    input  wire [31:0] wd,
    output wire [31:0] rd
);
    reg [31:0] mem [0:WORDS-1];
    integer    i;

    initial begin
        for (i = 0; i < WORDS; i = i + 1)
            mem[i] = 32'h0000_0000;
    end

    wire [31:0] word_index = addr >> 2;

    assign rd = (mem_read && word_index < WORDS) ? mem[word_index] : 32'h0000_0000;

    always @(posedge clk) begin
        if (word_index < WORDS) begin
            if (byte_en[0]) mem[word_index][7:0]   <= wd[7:0];
            if (byte_en[1]) mem[word_index][15:8]  <= wd[15:8];
            if (byte_en[2]) mem[word_index][23:16] <= wd[23:16];
            if (byte_en[3]) mem[word_index][31:24] <= wd[31:24];
        end
    end
endmodule

`default_nettype wire
