// 1-bit 2-to-1 multiplexer, built from gates.
//
// Everything wider in this project is this module repeated, which is
// what the brief asks for: build the 1-bit cell, then instantiate it.
module mux2to1_1bit(
    input  wire input0,
    input  wire input1,
    input  wire select,
    output wire out
);
    wire not_select, a0, a1;

    not  u_not (not_select, select);
    and  u_and0(a0, input0, not_select);
    and  u_and1(a1, input1, select);
    or   u_or  (out, a0, a1);
endmodule
