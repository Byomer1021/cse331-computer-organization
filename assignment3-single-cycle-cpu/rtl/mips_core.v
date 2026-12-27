// Single-cycle MIPS32 processor, everything but the memories.
//
// Every instruction completes in one clock: fetch, decode, execute,
// memory and write-back all happen inside one cycle, so the clock period
// is set by the slowest instruction (a load, which walks the register
// file, the ALU and the data memory in series).
//
// Documented choices
//   Reset       synchronous, ACTIVE HIGH. PC returns to 0x00000000.
//   Endianness  little-endian, as MARS has it. Byte 0 of a word is its
//               low byte.
//   Alignment   lw and sw ignore the low two address bits, lh, lhu and
//               sh the lowest. Real MIPS raises an address error.
//   Delay slot  none. A taken branch or jump redirects the next fetch
//               immediately. Real MIPS executes the following
//               instruction first; assembling for this CPU must not
//               rely on that, and the test programs do not.
//   Overflow    add/addi/sub do not trap. There is no exception
//               mechanism, so they behave like their unsigned forms.
//   syscall     changes nothing in here. The syscall output is high for
//               the cycle, and whoever surrounds the processor reads
//               $v0 and $a0 and does the work.
//   Unknown     an instruction that is not on the list changes nothing
//               but the PC, and the illegal output is high.
//
// Everything below is continuous assignments and module instances. The
// only behavioural code is inside pc_reg and reg_file, the state.
//
// The memories sit outside (mips_cpu.v), so that the same processor can
// be simulated with a program in it, put on an FPGA with a ROM, and
// handed to a solver with every possible instruction at its input.

`timescale 1ns/1ps
`default_nettype none

module mips_core (
    input  wire        clk,
    input  wire        rst,          // synchronous, active high

    output wire [31:0] pc,           // address of the instruction
    input  wire [31:0] instr,

    output wire [31:0] mem_addr,     // byte address
    output wire        mem_read,
    output wire [3:0]  mem_byte_en,  // bytes a store writes, 0000 if none
    output wire [31:0] mem_wdata,
    input  wire [31:0] mem_rdata,    // the whole word at mem_addr

    output wire        syscall,
    output wire        illegal
);
    // =================================================================
    // Fetch
    // =================================================================
    wire [31:0] pc_next, pc_plus4;

    pc_reg u_pc (
        .clk    (clk),
        .rst    (rst),
        .pc_next(pc_next),
        .pc     (pc)
    );

    add32 u_pc4 (.a(pc), .b(32'd4), .y(pc_plus4));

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
    wire       alu_src, mem_to_reg, reg_write, mem_write, mem_unsigned;
    wire [1:0] mem_size;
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
        .mem_size   (mem_size),
        .mem_unsigned(mem_unsigned),
        .branch     (branch),
        .branch_type(branch_type),
        .jump       (jump),
        .link       (link),
        .jr         (jr),
        .imm_sign   (imm_sign),
        .shamt_sel  (shamt_sel),
        .syscall    (syscall),
        .illegal    (illegal),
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
    wire [31:0] loaded;

    assign mem_addr = alu_y;

    store_align u_store (
        .write  (mem_write),
        .size   (mem_size),
        .offset (alu_y[1:0]),
        .data   (rt_data),
        .byte_en(mem_byte_en),
        .wdata  (mem_wdata)
    );

    load_align u_load (
        .size     (mem_size),
        .offset   (alu_y[1:0]),
        .zero_fill(mem_unsigned),
        .word     (mem_rdata),
        .y        (loaded)
    );

    // =================================================================
    // Write-back: ALU result, loaded value, or the link address.
    // =================================================================
    assign write_data = link       ? pc_plus4
                      : mem_to_reg ? loaded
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
