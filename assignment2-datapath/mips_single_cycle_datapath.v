// Single-cycle MIPS datapath, instruction supplied from outside.
//
// There is no program counter and no instruction memory: the brief has
// the instruction arrive as an input, one per clock, so the whole design
// is decode plus execute plus writeback.
//
//        instruction[31:0]
//              |
//   [31:26] ---+--> control_unit --> reg_dst, alu_src, reg_write, alu_op
//   [25:21] rs |
//   [20:16] rt |     RegDst mux picks rt or rd as the write address
//   [15:11] rd |
//   [15:0]  imm|     sign_extender widens the immediate, with zeros for
//              |     andi, ori and xori
//   [5:0]   funct
//              v
//        register_file --> read_data1, read_data2
//                              |          |
//                              |     ALUSrc mux picks read_data2 or imm
//                              v          v
//                                 alu  -->  alu_result  --> write_data
//
// Everything between the ports is wires and module instances.
module mips_single_cycle_datapath(
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] instruction,
    output wire [31:0] alu_result,
    output wire [31:0] write_data
);
    // ---- instruction fields -----------------------------------------
    // Bit selects are wiring, not logic: no gate is implied here.
    wire [5:0]  opcode    = instruction[31:26];
    wire [4:0]  rs        = instruction[25:21];
    wire [4:0]  rt        = instruction[20:16];
    wire [4:0]  rd        = instruction[15:11];
    wire [4:0]  shamt     = instruction[10:6];    // unused in this project
    wire [5:0]  funct     = instruction[5:0];
    wire [15:0] immediate = instruction[15:0];

    // ---- control ----------------------------------------------------
    wire       reg_dst, alu_src, reg_write, imm_signed, alu_known;
    wire [1:0] alu_op;
    wire [3:0] alu_ctrl;

    control_unit u_ctrl(
        .opcode   (opcode),
        .reg_dst  (reg_dst),
        .alu_src  (alu_src),
        .reg_write(reg_write),
        .imm_signed(imm_signed),
        .alu_op   (alu_op)
    );

    alu_control u_aluctrl(
        .alu_op     (alu_op),
        .funct      (funct),
        .opcode     (opcode),
        .alu_control(alu_ctrl),
        .known      (alu_known)
    );

    // Without the second input, an R-type instruction that is not one of
    // the six would write rs AND rt to rd. The first version did that.
    wire write_enable;
    and u_we(write_enable, reg_write, alu_known);

    // ---- write address: rt for I-type, rd for R-type -----------------
    wire [4:0] write_reg;

    mux2to1_5bit u_regdst(
        .input0(rt),
        .input1(rd),
        .select(reg_dst),
        .out   (write_reg)
    );

    // ---- registers ---------------------------------------------------
    wire [31:0] read_data1, read_data2;

    register_file u_rf(
        .clk       (clk),
        .reset     (reset),
        .reg_write (write_enable),
        .read_reg1 (rs),
        .read_reg2 (rt),
        .write_reg (write_reg),
        .write_data(write_data),
        .read_data1(read_data1),
        .read_data2(read_data2)
    );

    // ---- second ALU operand: register or immediate --------------------
    wire [31:0] imm_ext, alu_b;

    sign_extender u_se(
        .immediate_in (immediate),
        .is_signed    (imm_signed),
        .immediate_out(imm_ext)
    );

    mux2to1_32bit u_alusrc(
        .input0(read_data2),
        .input1(imm_ext),
        .select(alu_src),
        .out   (alu_b)
    );

    // ---- execute ------------------------------------------------------
    wire zero;

    alu u_alu(
        .a          (read_data1),
        .b          (alu_b),
        .alu_control(alu_ctrl),
        .result     (alu_result),
        .zero       (zero)
    );

    // With no data memory there is nothing to select between: what the
    // ALU produced is what goes back to the register file.
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : wb
            buf u_buf(write_data[i], alu_result[i]);
        end
    endgenerate
endmodule
