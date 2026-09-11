// Single-cycle MIPS32 processor.
//
// Every instruction completes in one clock: fetch, decode, execute,
// memory and write-back all happen inside one cycle, so the clock period
// is set by the slowest instruction (a load, which walks the register
// file, the ALU and the data memory in series).
//
// Documented choices
//   Reset       synchronous, ACTIVE HIGH. PC returns to 0x00000000.
//   Endianness  little-endian, matching MARS and MIPS32 convention.
//               Only word accesses exist here, so it is visible only in
//               how the testbench packs bytes into words.
//   Delay slot  none. A taken branch or jump redirects the next fetch
//               immediately. Real MIPS executes the following
//               instruction first; assembling for this CPU must not
//               rely on that, and the test programs do not.
//   Overflow    add/addi/sub do not trap. There is no exception
//               mechanism, so they behave like their unsigned forms.
//
// Everything below is continuous assignments and module instances. The
// only behavioural code is inside pc_reg, reg_file, imem and dmem --
// the state.

`timescale 1ns/1ps
`default_nettype none

module mips_cpu (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high
    output wire [31:0] dbg_pc,
    output wire [31:0] dbg_instr
);
    // =================================================================
    // Fetch
    // =================================================================
    wire [31:0] pc, pc_next, pc_plus4, instr;

    pc_reg u_pc (
        .clk    (clk),
        .rst    (rst),
        .pc_next(pc_next),
        .pc     (pc)
    );

    add32 u_pc4 (.a(pc), .b(32'd4), .y(pc_plus4));

    imem u_imem (.addr(pc), .instr(instr));

    assign dbg_pc    = pc;
    assign dbg_instr = instr;

    // =================================================================
    // Decode
    // =================================================================
    wire [5:0]  op     = instr[31:26];
    wire [4:0]  rs     = instr[25:21];
    wire [4:0]  rt     = instr[20:16];
    wire [4:0]  rd     = instr[15:11];
    wire [4:0]  shamt  = instr[10:6];
    wire [5:0]  funct  = instr[5:0];
    wire [15:0] imm    = instr[15:0];
    wire [25:0] target = instr[25:0];

    wire [1:0] reg_dst;
    wire       alu_src, mem_to_reg, reg_write, mem_read, mem_write;
    wire       branch, jump, link, jr, imm_sign, shamt_sel;
    wire [2:0] branch_type;
    wire [3:0] alu_op;

    control_unit u_ctrl (
        .op         (op),
        .funct      (funct),
        .rt         (rt),
        .reg_dst    (reg_dst),
        .alu_src    (alu_src),
        .mem_to_reg (mem_to_reg),
        .reg_write  (reg_write),
        .mem_read   (mem_read),
        .mem_write  (mem_write),
        .branch     (branch),
        .branch_type(branch_type),
        .jump       (jump),
        .link       (link),
        .jr         (jr),
        .imm_sign   (imm_sign),
        .shamt_sel  (shamt_sel),
        .alu_op     (alu_op)
    );

    // Destination register: rt, rd, or $31 for jal.
    wire [4:0] write_addr = (reg_dst == 2'b10) ? 5'd31
                          : (reg_dst == 2'b01) ? rd
                          :                      rt;

    wire [31:0] rs_data, rt_data, write_data;

    reg_file u_rf (
        .clk (clk),
        .rst (rst),
        .we  (reg_write),
        .ra1 (rs),
        .ra2 (rt),
        .wa  (write_addr),
        .wd  (write_data),
        .rd1 (rs_data),
        .rd2 (rt_data)
    );

    wire [31:0] imm_ext;
    imm_extender u_ext (.imm(imm), .sign(imm_sign), .imm_ext(imm_ext));

    // =================================================================
    // Execute
    // =================================================================
    wire [31:0] alu_b   = alu_src ? imm_ext : rt_data;

    // Immediate shifts use the shamt field; the variable forms take the
    // amount from the low five bits of rs.
    wire [4:0]  shamt_eff = shamt_sel ? rs_data[4:0] : shamt;

    wire [4:0]  alu_sel;
    alu_control u_actrl (.alu_op(alu_op), .funct(funct), .alu_sel(alu_sel));

    wire [31:0] alu_y;
    wire        zero, lt_signed, lt_unsigned;

    alu u_alu (
        .a          (rs_data),
        .b          (alu_b),
        .shamt      (shamt_eff),
        .sel        (alu_sel),
        .y          (alu_y),
        .zero       (zero),
        .lt_signed  (lt_signed),
        .lt_unsigned(lt_unsigned)
    );

    // =================================================================
    // Memory
    // =================================================================
    wire [31:0] mem_rdata;

    dmem u_dmem (
        .clk      (clk),
        .mem_read (mem_read),
        .mem_write(mem_write),
        .addr     (alu_y),
        .wd       (rt_data),
        .rd       (mem_rdata)
    );

    // =================================================================
    // Write-back: ALU result, loaded word, or the link address.
    // =================================================================
    assign write_data = link       ? pc_plus4
                      : mem_to_reg ? mem_rdata
                      :              alu_y;

    // =================================================================
    // Next PC
    // =================================================================
    wire branch_taken;

    branch_unit u_br (
        .branch     (branch),
        .branch_type(branch_type),
        .zero       (zero),
        .rs_data    (rs_data),
        .taken      (branch_taken)
    );

    // The branch offset is in words, so it is shifted left by two and
    // added to the address of the following instruction.
    wire [31:0] branch_target;
    add32 u_bt (.a(pc_plus4), .b({imm_ext[29:0], 2'b00}), .y(branch_target));

    // A jump keeps the top four bits of the address it came from.
    wire [31:0] jump_target = {pc_plus4[31:28], target, 2'b00};

    assign pc_next = jr           ? rs_data
                   : jump         ? jump_target
                   : branch_taken ? branch_target
                   :                pc_plus4;

    // lt_signed and lt_unsigned reach the ALU result through SLT and
    // SLTU; naming them here keeps the flag set visible at the top
    // level, as the skeleton intends.
    wire _unused_flags = lt_signed | lt_unsigned;

endmodule

`default_nettype wire
