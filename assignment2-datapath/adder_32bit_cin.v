// The same ripple-carry adder with an exposed carry-in, so subtraction
// can reuse it: a + ~b + 1 is a - b.
module adder_32bit_cin(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        carry_in,
    output wire [31:0] sum,
    output wire        carry_out
);
    wire [32:0] carry;

    buf u_cin(carry[0], carry_in);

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
