// Signed set-less-than.
//
// The naive test -- subtract and look at the sign bit -- is wrong when
// the subtraction overflows: 0x7FFFFFFF - 0xFFFFFFFF overflows and lands
// on a negative result even though the left operand is the larger one.
// The correct answer is the sign bit XOR the overflow flag.
//
//   overflow = ( a31 & ~b31 & ~d31) | (~a31 &  b31 &  d31)
//   less     = d31 ^ overflow
module slt32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire        less
);
    wire [31:0] diff;
    wire        borrow;
    wire        a31_n, b31_n, d31_n;
    wire        ovf_pos, ovf_neg, overflow;

    subtractor_32bit u_sub(
        .a         (a),
        .b         (b),
        .difference(diff),
        .borrow_out(borrow)
    );

    not u_na(a31_n, a[31]);
    not u_nb(b31_n, b[31]);
    not u_nd(d31_n, diff[31]);

    // positive minus negative should be positive; a negative result overflowed
    and u_ovf_p(ovf_pos, a[31], b31_n, d31_n);
    // negative minus positive should be negative; a positive result overflowed
    and u_ovf_n(ovf_neg, a31_n, b[31], diff[31]);
    or  u_ovf  (overflow, ovf_pos, ovf_neg);

    xor u_less (less, diff[31], overflow);
endmodule
