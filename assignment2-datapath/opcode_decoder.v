// One-hot decode of the six opcodes this datapath supports.
//
// Shared by the main control unit and the ALU control, so the encoding
// is written down in one place.
//
//   R-type 000000   ADDI 001000   SLTI 001010
//   ANDI   001100   ORI  001101   XORI 001110
module opcode_decoder(
    input  wire [5:0] opcode,
    output wire       is_rtype,
    output wire       is_addi,
    output wire       is_andi,
    output wire       is_ori,
    output wire       is_xori,
    output wire       is_slti
);
    wire n5, n4, n3, n2, n1, n0;
    wire any_bit;

    not u_n5(n5, opcode[5]);
    not u_n4(n4, opcode[4]);
    not u_n3(n3, opcode[3]);
    not u_n2(n2, opcode[2]);
    not u_n1(n1, opcode[1]);
    not u_n0(n0, opcode[0]);

    // R-type is the all-zero opcode: NOR of every bit.
    or  u_any(any_bit, opcode[5], opcode[4], opcode[3],
                       opcode[2], opcode[1], opcode[0]);
    not u_rt (is_rtype, any_bit);

    and u_addi(is_addi, n5, n4, opcode[3], n2,        n1,        n0);
    and u_slti(is_slti, n5, n4, opcode[3], n2,        opcode[1], n0);
    and u_andi(is_andi, n5, n4, opcode[3], opcode[2], n1,        n0);
    and u_ori (is_ori,  n5, n4, opcode[3], opcode[2], n1,        opcode[0]);
    and u_xori(is_xori, n5, n4, opcode[3], opcode[2], opcode[1], n0);
endmodule
