// 32-bit ripple-carry adder: 32 full adders, carry chained.
//
// Slow by construction -- the carry has to walk all 32 stages -- which
// is the point of building it this way rather than writing a + b.
module adder_32bit(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] sum,
    output wire        carry_out
);
    wire [32:0] carry;

    // Carry into the least significant stage is 0 for plain addition.
    buf u_cin(carry[0], 1'b0);

    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : stage
            full_adder u_fa(
                .a   (a[i]),
                .b   (b[i]),
                .cin (carry[i]),
                .sum (sum[i]),
                .cout(carry[i+1])
            );
        end
    endgenerate

    buf u_cout(carry_out, carry[32]);
endmodule
