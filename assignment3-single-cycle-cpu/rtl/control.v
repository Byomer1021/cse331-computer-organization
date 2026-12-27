// Main control and the branch decision.

`timescale 1ns/1ps
`default_nettype none

// ---------------------------------------------------------------------
// Main control unit.
//
// DEVIATION FROM THE SKELETON: reg_dst is two bits, not one.
//
// The skeleton gives a 1-bit reg_dst (rt or rd) plus a separate link
// bit. That covers jalr, which is an R-type and writes rd, but not jal,
// which writes $31 -- a third destination that one bit cannot name.
// Encoding it as reg_dst=10 keeps the destination decision in one signal
// instead of spreading it across reg_dst and link at the mux.
// ---------------------------------------------------------------------
module control_unit (
    input  wire [5:0] op,
    input  wire [5:0] funct,
    input  wire [4:0] rt,            // selects bltz vs bgez under op 000001

    output wire [1:0] reg_dst,       // 00 rt, 01 rd, 10 $31
    output wire       alu_src,       // 0 rt_data, 1 immediate
    output wire       mem_to_reg,
    output wire       reg_write,
    output wire       mem_read,
    output wire       mem_write,
    output wire [1:0] mem_size,      // 00 byte, 01 halfword, 10 word
    output wire       mem_unsigned,  // lbu / lhu fill with zeros
    output wire       branch,
    output wire [2:0] branch_type,   // 000 beq 001 bne 010 bltz
                                     // 011 bgez 100 blez 101 bgtz
    output wire       jump,          // j / jal
    output wire       link,          // jal / jalr write the return address
    output wire       jr,            // jr / jalr take the PC from rs
    output wire       imm_sign,      // 1 sign-extend, 0 zero-extend
    output wire       shamt_sel,     // 1 variable shift (amount from rs)
    output wire       syscall,       // hand over to whoever plays the system
    output wire       illegal,       // not an instruction of this CPU
    output wire [3:0] alu_op
);
    // ---- opcodes ----------------------------------------------------
    localparam [5:0] OP_RTYPE = 6'b000000, OP_REGIMM = 6'b000001,
                     OP_J     = 6'b000010, OP_JAL    = 6'b000011,
                     OP_BEQ   = 6'b000100, OP_BNE    = 6'b000101,
                     OP_BLEZ  = 6'b000110, OP_BGTZ   = 6'b000111,
                     OP_ADDI  = 6'b001000, OP_ADDIU  = 6'b001001,
                     OP_SLTI  = 6'b001010, OP_SLTIU  = 6'b001011,
                     OP_ANDI  = 6'b001100, OP_ORI    = 6'b001101,
                     OP_XORI  = 6'b001110, OP_LUI    = 6'b001111,
                     OP_LB    = 6'b100000, OP_LH     = 6'b100001,
                     OP_LW    = 6'b100011, OP_LBU    = 6'b100100,
                     OP_LHU   = 6'b100101, OP_SB     = 6'b101000,
                     OP_SH    = 6'b101001, OP_SW     = 6'b101011;

    // ---- R-type functs that are not ALU work ------------------------
    localparam [5:0] F_JR   = 6'b001000, F_JALR = 6'b001001,
                     F_SLL  = 6'b000000, F_SRL  = 6'b000010,
                     F_SRA  = 6'b000011, F_SLLV = 6'b000100,
                     F_SRLV = 6'b000110, F_SRAV = 6'b000111,
                     F_SYSCALL = 6'b001100;

    wire is_rtype = (op == OP_RTYPE);
    wire is_jr    = is_rtype && (funct == F_JR);
    wire is_jalr  = is_rtype && (funct == F_JALR);
    assign syscall = is_rtype && (funct == F_SYSCALL);

    wire is_load  = (op == OP_LB  || op == OP_LH || op == OP_LW ||
                     op == OP_LBU || op == OP_LHU);
    wire is_store = (op == OP_SB  || op == OP_SH || op == OP_SW);

    // Immediate shifts take their amount from the shamt field; the
    // variable forms take it from rs.
    wire is_shift_imm = is_rtype && (funct == F_SLL || funct == F_SRL ||
                                     funct == F_SRA);
    wire is_shift_var = is_rtype && (funct == F_SLLV || funct == F_SRLV ||
                                     funct == F_SRAV);

    // add addu sub subu and or xor nor: 100000 to 100111, no gaps.
    // slt sltu: 101010 and 101011.
    wire is_alu_r = is_rtype && (funct[5:3] == 3'b100 ||
                                 funct[5:1] == 5'b10101);
    wire is_regimm = (op == OP_REGIMM) && (rt == 5'd0 || rt == 5'd1);

    // ---- anything else ------------------------------------------------
    // The first version had no such list, and an instruction it did not
    // know still wrote a register: mflo $t0 left rs + rt in $t0. Now it
    // writes nothing and says so on a wire.
    wire is_alu_i = (op == OP_ADDI  || op == OP_ADDIU ||
                     op == OP_SLTI  || op == OP_SLTIU ||
                     op == OP_ANDI  || op == OP_ORI   ||
                     op == OP_XORI  || op == OP_LUI);
    wire is_jump   = (op == OP_J || op == OP_JAL);
    assign illegal = ~(is_alu_r || is_shift_imm || is_shift_var ||
                       is_jr || is_jalr || syscall || is_alu_i ||
                       is_load || is_store || branch || is_jump);

    // ---- destination -------------------------------------------------
    assign reg_dst = (op == OP_JAL) ? 2'b10          // $31
                   : is_rtype       ? 2'b01          // rd (jalr included)
                   :                  2'b00;         // rt

    // ---- register write ----------------------------------------------
    // Everything that produces a value, minus the stores, branches and
    // plain jumps. jr writes nothing; jalr does.
    assign reg_write = is_alu_r || is_shift_imm || is_shift_var ||
                       is_jalr || is_alu_i || is_load || (op == OP_JAL);

    // ---- operand and immediate ---------------------------------------
    assign alu_src = is_alu_i || is_load || is_store;

    // ANDI, ORI and XORI zero-extend. SLTIU sign-extends its immediate
    // and then compares unsigned -- a MIPS quirk that looks like a bug
    // until you check the spec, so it is called out here.
    assign imm_sign = ~(op == OP_ANDI || op == OP_ORI || op == OP_XORI);

    assign shamt_sel = is_shift_var;

    // ---- memory --------------------------------------------------------
    assign mem_read   = is_load;
    assign mem_write  = is_store;
    assign mem_to_reg = is_load;

    // The low two opcode bits carry the size in loads and stores alike,
    // and bit 2 separates lbu and lhu from lb and lh.
    assign mem_size     = op[1] ? 2'b10 : op[0] ? 2'b01 : 2'b00;
    assign mem_unsigned = op[2];

    // ---- control flow ---------------------------------------------------
    assign branch = (op == OP_BEQ  || op == OP_BNE ||
                     op == OP_BLEZ || op == OP_BGTZ ||
                     is_regimm);

    // Under REGIMM the rt field is the selector, not a register.
    assign branch_type = (op == OP_BEQ)  ? 3'b000
                       : (op == OP_BNE)  ? 3'b001
                       : (op == OP_BLEZ) ? 3'b100
                       : (op == OP_BGTZ) ? 3'b101
                       : (op == OP_REGIMM && rt == 5'b00000) ? 3'b010   // bltz
                       : (op == OP_REGIMM && rt == 5'b00001) ? 3'b011   // bgez
                       :                                       3'b000;

    assign jump = is_jump;
    assign jr   = is_jr || is_jalr;
    assign link = (op == OP_JAL) || is_jalr;

    // ---- ALU operation --------------------------------------------------
    assign alu_op = is_rtype        ? 4'b0000    // from funct
                  : (op == OP_ADDI  || op == OP_ADDIU ||
                     is_load || is_store)              ? 4'b0001  // ADD
                  : (op == OP_ANDI)  ? 4'b0011
                  : (op == OP_ORI)   ? 4'b0100
                  : (op == OP_XORI)  ? 4'b0101
                  : (op == OP_SLTI)  ? 4'b0110
                  : (op == OP_SLTIU) ? 4'b0111
                  : (op == OP_LUI)   ? 4'b1000
                  :                    4'b0001;
endmodule


// ---------------------------------------------------------------------
// Branch decision.
//
// beq and bne use the ALU's equality flag. The four REGIMM-style
// branches compare rs against zero, which is not a comparison the ALU is
// doing -- its second operand is rt -- so they read rs directly.
// ---------------------------------------------------------------------
module branch_unit (
    input  wire        branch,
    input  wire [2:0]  branch_type,
    input  wire        zero,          // rs == rt, from the ALU
    input  wire [31:0] rs_data,
    output wire        taken
);
    wire rs_neg  = rs_data[31];
    wire rs_zero = (rs_data == 32'b0);

    wire cond = (branch_type == 3'b000) ?  zero                  // beq
              : (branch_type == 3'b001) ? ~zero                  // bne
              : (branch_type == 3'b010) ?  rs_neg                // bltz
              : (branch_type == 3'b011) ? ~rs_neg                // bgez
              : (branch_type == 3'b100) ? (rs_neg | rs_zero)     // blez
              : (branch_type == 3'b101) ? (~rs_neg & ~rs_zero)   // bgtz
              :                            1'b0;

    assign taken = branch & cond;
endmodule

`default_nettype wire
