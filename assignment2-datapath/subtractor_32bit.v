// 32-bit subtractor by two's complement: a - b == a + (~b) + 1.
//
// borrow_out is the inverted carry-out, the usual convention: the adder
// produces a carry when no borrow was needed.
module subtractor_32bit(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] difference,
    output wire        borrow_out
);
    wire [31:0] b_not;
    wire        carry_out;

    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : invert
            not u_not(b_not[i], b[i]);
        end
    endgenerate

    adder_32bit_cin u_add(
        .a        (a),
        .b        (b_not),
        .carry_in (1'b1),         // the +1 of the two's complement
        .sum      (difference),
        .carry_out(carry_out)
    );

    not u_borrow(borrow_out, carry_out);
endmodule
