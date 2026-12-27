// What the datapath of assignment 2 has to do: eleven instructions, one
// line each, from the MIPS32 instruction descriptions.
//
// The design is made of gates and full adders. This is written with + and
// <, the operators that the assignment forbids there, so the two have
// nothing in common but the answers.

`timescale 1ns/1ps
`default_nettype none

module datapath_spec (
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] instruction,
    output wire [31:0] result            // 0 for an unknown instruction
);
    generate
        if (1) begin : core
            if (1) begin : u_rf
                reg [31:0] registers [0:31];
            end
        end
    endgenerate

    wire [4:0]  rs_n = instruction[25:21];
    wire [4:0]  rt_n = instruction[20:16];
    wire [4:0]  rd_n = instruction[15:11];
    wire [31:0] simm = {{16{instruction[15]}}, instruction[15:0]};
    wire [31:0] zimm = {16'b0, instruction[15:0]};

    wire [31:0] rs = (rs_n == 0) ? 32'd0 : core.u_rf.registers[rs_n];
    wire [31:0] rt = (rt_n == 0) ? 32'd0 : core.u_rf.registers[rt_n];

    wire signed [31:0] rs_s   = rs;
    wire signed [31:0] rt_s   = rt;
    wire signed [31:0] simm_s = simm;

    reg  [4:0]  dest;                    // 0: no register changes
    reg  [31:0] value;

    always @* begin
        dest  = 5'd0;
        value = 32'd0;
        case (instruction[31:26])
        6'h00:
            case (instruction[5:0])
            6'h20: begin dest = rd_n; value = rs + rt;                 end  // add
            6'h22: begin dest = rd_n; value = rs - rt;                 end  // sub
            6'h24: begin dest = rd_n; value = rs & rt;                 end  // and
            6'h25: begin dest = rd_n; value = rs | rt;                 end  // or
            6'h26: begin dest = rd_n; value = rs ^ rt;                 end  // xor
            6'h2A: begin dest = rd_n; value = (rs_s < rt_s) ? 1 : 0;   end  // slt
            default: ;
            endcase
        6'h08: begin dest = rt_n; value = rs + simm;                   end  // addi
        6'h0A: begin dest = rt_n; value = (rs_s < simm_s) ? 1 : 0;     end  // slti
        6'h0C: begin dest = rt_n; value = rs & zimm;                   end  // andi
        6'h0D: begin dest = rt_n; value = rs | zimm;                   end  // ori
        6'h0E: begin dest = rt_n; value = rs ^ zimm;                   end  // xori
        default: ;
        endcase
    end

    assign result = value;

    integer i;
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1)
                core.u_rf.registers[i] <= 32'd0;
        end else if (dest != 5'd0) begin
            core.u_rf.registers[dest] <= value;
        end
    end
endmodule


// ---------------------------------------------------------------------
// The design, seen from outside. Its result port always carries whatever
// the ALU is doing, so it counts only for the eleven instructions.
// ---------------------------------------------------------------------
module datapath_seen (
    input  wire        clk,
    input  wire        reset,
    input  wire [31:0] instruction,
    output wire [31:0] result
);
    wire [31:0] alu_result, write_data;

    mips_single_cycle_datapath core (
        .clk        (clk),
        .reset      (reset),
        .instruction(instruction),
        .alu_result (alu_result),
        .write_data (write_data)
    );

    wire [5:0] op = instruction[31:26];
    wire [5:0] fn = instruction[5:0];
    wire known = (op == 6'h00) ? (fn == 6'h20 || fn == 6'h22 || fn == 6'h24 ||
                                  fn == 6'h25 || fn == 6'h26 || fn == 6'h2A)
                               : (op == 6'h08 || op == 6'h0A || op == 6'h0C ||
                                  op == 6'h0D || op == 6'h0E);

    assign result = known ? alu_result : 32'd0;
endmodule

`default_nettype wire
