// 32-bit ALU.
//
//   alu_control   operation
//   0000          AND
//   0001          OR
//   0010          ADD
//   0011          XOR
//   0110          SUB
//   0111          SLT (signed)
//
// Every unit computes in parallel and a mux chain picks one, which is
// how a real single-cycle ALU behaves: there is no sequencing to skip
// the units whose answers are not wanted.
module alu(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  alu_control,
    output wire [31:0] result,
    output wire        zero
);
    // ---- decode the operation, one-hot ------------------------------
    wire c3n, c2n, c1n, c0n;
    not u_c3(c3n, alu_control[3]);
    not u_c2(c2n, alu_control[2]);
    not u_c1(c1n, alu_control[1]);
    not u_c0(c0n, alu_control[0]);

    wire sel_and, sel_or, sel_add, sel_xor, sel_sub, sel_slt;
    and u_sand(sel_and, c3n, c2n, c1n, c0n);                          // 0000
    and u_sor (sel_or,  c3n, c2n, c1n, alu_control[0]);               // 0001
    and u_sadd(sel_add, c3n, c2n, alu_control[1], c0n);               // 0010
    and u_sxor(sel_xor, c3n, c2n, alu_control[1], alu_control[0]);    // 0011
    and u_ssub(sel_sub, c3n, alu_control[2], alu_control[1], c0n);    // 0110
    and u_sslt(sel_slt, c3n, alu_control[2], alu_control[1],
                        alu_control[0]);                              // 0111

    // ---- the units --------------------------------------------------
    wire [31:0] and_res, or_res, xor_res, add_res, sub_res, slt_res;
    wire        add_carry, sub_borrow, less;

    and32 u_and(.a(a), .b(b), .y(and_res));
    or32  u_or (.a(a), .b(b), .y(or_res));
    xor32 u_xor(.a(a), .b(b), .y(xor_res));

    adder_32bit u_add(
        .a(a), .b(b), .sum(add_res), .carry_out(add_carry)
    );

    subtractor_32bit u_sub(
        .a(a), .b(b), .difference(sub_res), .borrow_out(sub_borrow)
    );

    slt32 u_slt(.a(a), .b(b), .less(less));

    // SLT produces 1 or 0 in a 32-bit word: bit 0 is the comparison,
    // the rest are wired to zero.
    buf u_slt0(slt_res[0], less);
    genvar i;
    generate
        for (i = 1; i < 32; i = i + 1) begin : slt_high
            buf u_zero(slt_res[i], 1'b0);
        end
    endgenerate

    // ---- pick one ---------------------------------------------------
    // AND is the fall-through, matching alu_control 0000.
    wire [31:0] r1, r2, r3, r4;

    mux2to1_32bit u_m1(.input0(and_res), .input1(or_res),  .select(sel_or),  .out(r1));
    mux2to1_32bit u_m2(.input0(r1),      .input1(add_res), .select(sel_add), .out(r2));
    mux2to1_32bit u_m3(.input0(r2),      .input1(xor_res), .select(sel_xor), .out(r3));
    mux2to1_32bit u_m4(.input0(r3),      .input1(sub_res), .select(sel_sub), .out(r4));
    mux2to1_32bit u_m5(.input0(r4),      .input1(slt_res), .select(sel_slt), .out(result));

    zero_detect32 u_zd(.a(result), .is_zero(zero));
endmodule
