// ALU control: ALUOp and the instruction fields in, ALU operation out.
//
//   ALUOp  source            operation
//   00     ADDI              ADD
//   01     SLTI              SLT
//   10     R-type, by funct  ADD SUB AND OR XOR SLT
//   11     ANDI/ORI/XORI     AND OR XOR
//
// DEVIATION FROM THE BRIEF, and why.
//
// The brief's table gives ALUOp=11 to ANDI, ORI and XORI together and
// says to tell them apart "See funct". That cannot work. funct is
// instruction[5:0], and in an I-type instruction those six bits are the
// bottom of the 16-bit immediate, not a function code: andi $1,$2,0xFF
// and ori $1,$2,0xFF have identical bits there. No decoder can separate
// them from funct.
//
// There is no room in ALUOp either -- two bits are already spent on the
// four cases above. So this module takes the opcode as a third input and
// decodes the three bitwise-immediate instructions from it: opcodes
// 001100 / 001101 / 001110, which differ in their low two bits.
//
// The alternative was a 3-bit ALUOp, which changes the control unit's
// interface too and abandons the brief's encoding table. Adding one
// input here keeps that table exactly as written.
module alu_control(
    input  wire [1:0] alu_op,
    input  wire [5:0] funct,
    input  wire [5:0] opcode,       // added; see the note above
    output wire [3:0] alu_control,
    output wire       known         // 0 for an R-type funct not listed above
);
    wire n_aluop1, n_aluop0;
    wire op_addi, op_slti, op_rtype, op_bitwise;

    not u_na1(n_aluop1, alu_op[1]);
    not u_na0(n_aluop0, alu_op[0]);

    and u_c00(op_addi,    n_aluop1,  n_aluop0);    // 00
    and u_c01(op_slti,    n_aluop1,  alu_op[0]);   // 01
    and u_c10(op_rtype,   alu_op[1], n_aluop0);    // 10
    and u_c11(op_bitwise, alu_op[1], alu_op[0]);   // 11

    // ---- R-type funct decode ---------------------------------------
    //   add 100000   sub 100010   and 100100
    //   or  100101   xor 100110   slt 101010
    wire f5n, f4n, f3n, f2n, f1n, f0n;
    not u_f5(f5n, funct[5]);
    not u_f4(f4n, funct[4]);
    not u_f3(f3n, funct[3]);
    not u_f2(f2n, funct[2]);
    not u_f1(f1n, funct[1]);
    not u_f0(f0n, funct[0]);

    wire f_add, f_sub, f_and, f_or, f_xor, f_slt;
    and u_fadd(f_add, funct[5], f4n, f3n,       f2n,       f1n,       f0n);
    and u_fsub(f_sub, funct[5], f4n, f3n,       f2n,       funct[1],  f0n);
    and u_fand(f_and, funct[5], f4n, f3n,       funct[2],  f1n,       f0n);
    and u_for (f_or,  funct[5], f4n, f3n,       funct[2],  f1n,       funct[0]);
    and u_fxor(f_xor, funct[5], f4n, f3n,       funct[2],  funct[1],  f0n);
    and u_fslt(f_slt, funct[5], f4n, funct[3],  f2n,       funct[1],  f0n);

    // ---- bitwise-immediate decode, from the opcode -------------------
    wire is_rtype_op, is_addi_op, is_andi, is_ori, is_xori, is_slti_op;
    opcode_decoder u_dec(
        .opcode  (opcode),
        .is_rtype(is_rtype_op),
        .is_addi (is_addi_op),
        .is_andi (is_andi),
        .is_ori  (is_ori),
        .is_xori (is_xori),
        .is_slti (is_slti_op)
    );

    // ---- which ALU operation, one-hot -------------------------------
    wire r_add, r_sub, r_and, r_or, r_xor, r_slt;
    and u_radd(r_add, op_rtype, f_add);
    and u_rsub(r_sub, op_rtype, f_sub);
    and u_rand(r_and, op_rtype, f_and);
    and u_ror (r_or,  op_rtype, f_or);
    and u_rxor(r_xor, op_rtype, f_xor);
    and u_rslt(r_slt, op_rtype, f_slt);

    wire i_and, i_or, i_xor;
    and u_iand(i_and, op_bitwise, is_andi);
    and u_ior (i_or,  op_bitwise, is_ori);
    and u_ixor(i_xor, op_bitwise, is_xori);

    wire sel_add, sel_sub, sel_and, sel_or, sel_xor, sel_slt;
    or u_sadd(sel_add, op_addi, r_add);
    buf u_ssub(sel_sub, r_sub);
    or u_sand(sel_and, r_and, i_and);
    or u_sor (sel_or,  r_or,  i_or);
    or u_sxor(sel_xor, r_xor, i_xor);
    or u_sslt(sel_slt, op_slti, r_slt);

    or u_known(known, sel_add, sel_sub, sel_and, sel_or, sel_xor, sel_slt);

    // ---- encode -----------------------------------------------------
    //   AND 0000   OR 0001   ADD 0010   XOR 0011   SUB 0110   SLT 0111
    buf u_b3(alu_control[3], 1'b0);
    or  u_b2(alu_control[2], sel_sub, sel_slt);
    or  u_b1(alu_control[1], sel_add, sel_xor, sel_sub, sel_slt);
    or  u_b0(alu_control[0], sel_or,  sel_xor, sel_slt);
endmodule
