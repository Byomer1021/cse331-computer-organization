// Main control: opcode in, datapath control signals out.
//
//   opcode   instruction  RegDst  ALUSrc  RegWrite  ALUOp  ImmSigned
//   000000   R-type         1       0        1       10       -
//   001000   ADDI           0       1        1       00       1
//   001100   ANDI           0       1        1       11       0
//   001101   ORI            0       1        1       11       0
//   001110   XORI           0       1        1       11       0
//   001010   SLTI           0       1        1       01       1
//
// RegWrite is the OR of the supported opcodes rather than a constant 1,
// so an instruction this datapath does not implement writes nothing
// instead of writing whatever the ALU happened to produce for it.
// The opcode alone cannot tell which R-type instructions are supported.
// alu_control knows that, and the datapath asks it before writing.
module control_unit(
    input  wire [5:0] opcode,
    output wire       reg_dst,
    output wire       alu_src,
    output wire       reg_write,
    output wire       imm_signed,
    output wire [1:0] alu_op
);
    wire is_rtype, is_addi, is_andi, is_ori, is_xori, is_slti;
    wire is_itype, is_bitwise;

    opcode_decoder u_dec(
        .opcode  (opcode),
        .is_rtype(is_rtype),
        .is_addi (is_addi),
        .is_andi (is_andi),
        .is_ori  (is_ori),
        .is_xori (is_xori),
        .is_slti (is_slti)
    );

    or  u_bitwise(is_bitwise, is_andi, is_ori, is_xori);
    or  u_itype  (is_itype, is_addi, is_slti, is_bitwise);

    buf u_regdst(reg_dst, is_rtype);      // rd for R-type, rt otherwise
    buf u_alusrc(alu_src, is_itype);      // immediate for I-type
    or  u_regwr (reg_write, is_rtype, is_itype);

    not u_immsgn(imm_signed, is_bitwise); // andi, ori, xori: zero fill

    or  u_aluop1(alu_op[1], is_rtype, is_bitwise);
    or  u_aluop0(alu_op[0], is_slti,  is_bitwise);
endmodule
