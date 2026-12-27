// 16 -> 32 bit extension of the immediate.
//
// Bits [15:0] pass through. Bits [31:16] are all driven from one wire:
// bit 15 for addi and slti, zero for andi, ori and xori.
//
// The first version drove them from bit 15 for every instruction, as the
// diagram in the brief does. That makes ori $1,$2,0x8000 set the whole
// upper half, where MIPS32 leaves it alone.
//
// Done with buffers rather than a replication literal, because the brief
// rules out
//     assign immediate_out = {{16{immediate_in[15]}}, immediate_in};
// and the point of the exercise is that replication is wiring, not
// arithmetic: one source bit fanning out to sixteen destinations.
module sign_extender(
    input  wire [15:0] immediate_in,
    input  wire        is_signed,
    output wire [31:0] immediate_out
);
    wire fill;
    and u_fill(fill, immediate_in[15], is_signed);

    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : low_half
            buf u_pass(immediate_out[i], immediate_in[i]);
        end
        for (i = 16; i < 32; i = i + 1) begin : high_half
            buf u_highfill(immediate_out[i], fill);
        end
    endgenerate
endmodule
