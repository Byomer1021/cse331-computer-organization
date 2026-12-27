// What the processor of assignment 3 has to do, one instruction at a time.
//
// This is written from the MIPS32 instruction descriptions and shares
// nothing with the design: no control signals, no ALU operations, no
// multiplexers. Each instruction has its own line that says what changes.
// It would make a poor processor, but every line can be checked by eye.
//
// prove.py shows that mips_core does the same as this file for every
// instruction word and in every state. The registers and the PC carry the
// names that they have in the design, so that Yosys can pair them up.

`timescale 1ns/1ps
`default_nettype none

module cpu_spec (
    input  wire        clk,
    input  wire        rst,

    output wire [31:0] pc,
    input  wire [31:0] instr,

    output reg         mem_read,
    output reg  [29:0] word_addr,        // 0 unless memory is used
    output reg  [3:0]  byte_en,
    output reg  [31:0] wdata,            // bytes that are not written are 0
    input  wire [31:0] rdata,

    output reg         syscall,
    output reg         illegal
);
    // ---- the state ---------------------------------------------------
    generate
        if (1) begin : core
            if (1) begin : u_pc
                reg [31:0] pc;
            end
            if (1) begin : u_rf
                reg [31:0] regs [0:31];
            end
        end
    endgenerate

    assign pc = core.u_pc.pc;

    // ---- the fields --------------------------------------------------
    wire [4:0]  rs_n = instr[25:21];
    wire [4:0]  rt_n = instr[20:16];
    wire [4:0]  rd_n = instr[15:11];
    wire [4:0]  sa   = instr[10:6];
    wire [31:0] simm = {{16{instr[15]}}, instr[15:0]};
    wire [31:0] zimm = {16'b0, instr[15:0]};

    wire [31:0] rs = (rs_n == 0) ? 32'd0 : core.u_rf.regs[rs_n];
    wire [31:0] rt = (rt_n == 0) ? 32'd0 : core.u_rf.regs[rt_n];

    wire signed [31:0] rs_s   = rs;
    wire signed [31:0] rt_s   = rt;
    wire signed [31:0] simm_s = simm;

    wire [31:0] after = pc + 32'd4;
    wire [31:0] near  = after + (simm << 2);                    // branches
    wire [31:0] far   = {after[31:28], instr[25:0], 2'b00};     // j, jal

    wire [31:0] addr    = rs + simm;
    wire [4:0]  at_byte = {addr[1:0], 3'b000};      // bit position in the word
    wire [4:0]  at_half = {addr[1], 4'b0000};
    wire [31:0] octet   = (rdata >> at_byte) & 32'h000000FF;
    wire [31:0] half    = (rdata >> at_half) & 32'h0000FFFF;

    // ---- one instruction ---------------------------------------------
    reg  [31:0] next;
    reg  [4:0]  dest;                    // 0: no register changes
    reg  [31:0] value;
    reg         writes;

    always @* begin
        next     = after;
        dest     = 5'd0;
        value    = 32'd0;
        mem_read = 1'b0;
        writes   = 1'b0;
        byte_en  = 4'b0000;
        wdata    = 32'd0;
        syscall  = 1'b0;
        illegal  = 1'b0;

        case (instr[31:26])
        6'h00:
            case (instr[5:0])
            6'h00: begin dest = rd_n; value = rt << sa;               end  // sll
            6'h02: begin dest = rd_n; value = rt >> sa;               end  // srl
            6'h03: begin dest = rd_n; value = rt_s >>> sa;            end  // sra
            6'h04: begin dest = rd_n; value = rt << rs[4:0];          end  // sllv
            6'h06: begin dest = rd_n; value = rt >> rs[4:0];          end  // srlv
            6'h07: begin dest = rd_n; value = rt_s >>> rs[4:0];       end  // srav
            6'h08: next = rs;                                              // jr
            6'h09: begin dest = rd_n; value = after; next = rs;       end  // jalr
            6'h0C: syscall = 1'b1;                                         // syscall
            6'h20: begin dest = rd_n; value = rs + rt;                end  // add
            6'h21: begin dest = rd_n; value = rs + rt;                end  // addu
            6'h22: begin dest = rd_n; value = rs - rt;                end  // sub
            6'h23: begin dest = rd_n; value = rs - rt;                end  // subu
            6'h24: begin dest = rd_n; value = rs & rt;                end  // and
            6'h25: begin dest = rd_n; value = rs | rt;                end  // or
            6'h26: begin dest = rd_n; value = rs ^ rt;                end  // xor
            6'h27: begin dest = rd_n; value = ~(rs | rt);             end  // nor
            6'h2A: begin dest = rd_n; value = (rs_s < rt_s) ? 1 : 0;  end  // slt
            6'h2B: begin dest = rd_n; value = (rs < rt) ? 1 : 0;      end  // sltu
            default: illegal = 1'b1;
            endcase
        6'h01:
            case (rt_n)
            5'd0: if (rs_s <  0) next = near;                              // bltz
            5'd1: if (rs_s >= 0) next = near;                              // bgez
            default: illegal = 1'b1;
            endcase
        6'h02: next = far;                                                 // j
        6'h03: begin dest = 5'd31; value = after; next = far;         end  // jal
        6'h04: if (rs == rt)  next = near;                                 // beq
        6'h05: if (rs != rt)  next = near;                                 // bne
        6'h06: if (rs_s <= 0) next = near;                                 // blez
        6'h07: if (rs_s >  0) next = near;                                 // bgtz
        6'h08: begin dest = rt_n; value = rs + simm;                  end  // addi
        6'h09: begin dest = rt_n; value = rs + simm;                  end  // addiu
        6'h0A: begin dest = rt_n; value = (rs_s < simm_s) ? 1 : 0;    end  // slti
        6'h0B: begin dest = rt_n; value = (rs < simm) ? 1 : 0;        end  // sltiu
        6'h0C: begin dest = rt_n; value = rs & zimm;                  end  // andi
        6'h0D: begin dest = rt_n; value = rs | zimm;                  end  // ori
        6'h0E: begin dest = rt_n; value = rs ^ zimm;                  end  // xori
        6'h0F: begin dest = rt_n; value = zimm << 16;                 end  // lui

        6'h20: begin mem_read = 1'b1; dest = rt_n;                         // lb
                     value = octet[7]  ? (octet | 32'hFFFFFF00) : octet; end
        6'h21: begin mem_read = 1'b1; dest = rt_n;                         // lh
                     value = half[15]  ? (half  | 32'hFFFF0000) : half;  end
        6'h23: begin mem_read = 1'b1; dest = rt_n; value = rdata;     end  // lw
        6'h24: begin mem_read = 1'b1; dest = rt_n; value = octet;     end  // lbu
        6'h25: begin mem_read = 1'b1; dest = rt_n; value = half;      end  // lhu

        6'h28: begin writes = 1'b1; byte_en = 4'b0001 << addr[1:0];        // sb
                     wdata = (rt & 32'h000000FF) << at_byte;          end
        6'h29: begin writes = 1'b1; byte_en = 4'b0011 << {addr[1], 1'b0};  // sh
                     wdata = (rt & 32'h0000FFFF) << at_half;          end
        6'h2B: begin writes = 1'b1; byte_en = 4'b1111; wdata = rt;    end  // sw

        default: illegal = 1'b1;
        endcase

        word_addr = (mem_read | writes) ? addr[31:2] : 30'd0;
    end

    // ---- and the step ------------------------------------------------
    integer i;
    always @(posedge clk) begin
        if (rst) begin
            core.u_pc.pc <= 32'd0;
            for (i = 0; i < 32; i = i + 1)
                core.u_rf.regs[i] <= 32'd0;
        end else begin
            core.u_pc.pc <= next;
            if (dest != 5'd0)
                core.u_rf.regs[dest] <= value;
        end
    end
endmodule


// ---------------------------------------------------------------------
// The design, seen from outside: what it puts on the memory bus counts
// only when it uses the bus.
// ---------------------------------------------------------------------
module cpu_seen (
    input  wire        clk,
    input  wire        rst,

    output wire [31:0] pc,
    input  wire [31:0] instr,

    output wire        mem_read,
    output wire [29:0] word_addr,
    output wire [3:0]  byte_en,
    output wire [31:0] wdata,
    input  wire [31:0] rdata,

    output wire        syscall,
    output wire        illegal
);
    wire [31:0] mem_addr, mem_wdata;

    mips_core core (
        .clk        (clk),
        .rst        (rst),
        .pc         (pc),
        .instr      (instr),
        .mem_addr   (mem_addr),
        .mem_read   (mem_read),
        .mem_byte_en(byte_en),
        .mem_wdata  (mem_wdata),
        .mem_rdata  (rdata),
        .syscall    (syscall),
        .illegal    (illegal)
    );

    assign word_addr = (mem_read | (|byte_en)) ? mem_addr[31:2] : 30'd0;
    assign wdata = mem_wdata & {{8{byte_en[3]}}, {8{byte_en[2]}},
                                {8{byte_en[1]}}, {8{byte_en[0]}}};
endmodule

`default_nettype wire
