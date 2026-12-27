// The processor with its two memories: what the testbenches run.
//
// The instruction and the data memory are separate arrays that both start
// at address 0. The size of each is a parameter.

`timescale 1ns/1ps
`default_nettype none

module mips_cpu #(
    parameter IMEM_WORDS = 1024,
    parameter DMEM_WORDS = 1024
)(
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr,
    output wire        syscall,
    output wire        illegal
);
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_byte_en;
    wire        mem_read;

    mips_core u_core (
        .clk        (clk),
        .rst        (rst),
        .pc         (dbg_pc),
        .instr      (dbg_instr),
        .mem_addr   (mem_addr),
        .mem_read   (mem_read),
        .mem_byte_en(mem_byte_en),
        .mem_wdata  (mem_wdata),
        .mem_rdata  (mem_rdata),
        .syscall    (syscall),
        .illegal    (illegal)
    );

    imem #(.WORDS(IMEM_WORDS)) u_imem (
        .addr (dbg_pc),
        .instr(dbg_instr)
    );

    dmem #(.WORDS(DMEM_WORDS)) u_dmem (
        .clk     (clk),
        .mem_read(mem_read),
        .byte_en (mem_byte_en),
        .addr    (mem_addr),
        .wd      (mem_wdata),
        .rd      (mem_rdata)
    );
endmodule

`default_nettype wire
