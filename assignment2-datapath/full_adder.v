// 1-bit full adder from gates.
//
//   sum   = a XOR b XOR cin
//   cout  = (a AND b) OR (cin AND (a XOR b))
module full_adder(
    input  wire a,
    input  wire b,
    input  wire cin,
    output wire sum,
    output wire cout
);
    wire ab_xor, ab_and, cin_and;

    xor u_x0(ab_xor, a, b);
    xor u_x1(sum, ab_xor, cin);
    and u_a0(ab_and, a, b);
    and u_a1(cin_and, cin, ab_xor);
    or  u_o0(cout, ab_and, cin_and);
endmodule
