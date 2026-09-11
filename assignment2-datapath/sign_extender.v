// 16 -> 32 bit sign extension.
//
// Bits [15:0] pass through; bits [31:16] are all driven from bit 15.
// Done with buffers rather than a replication literal, because the brief
// rules out
//     assign immediate_out = {{16{immediate_in[15]}}, immediate_in};
// and the point of the exercise is that replication is wiring, not
// arithmetic: one source bit fanning out to sixteen destinations.
module sign_extender(
    input  wire [15:0] immediate_in,
    output wire [31:0] immediate_out
);
    genvar i;
    generate
        for (i = 0; i < 16; i = i + 1) begin : low_half
            buf u_pass(immediate_out[i], immediate_in[i]);
        end
        for (i = 16; i < 32; i = i + 1) begin : high_half
            buf u_signfill(immediate_out[i], immediate_in[15]);
        end
    endgenerate
endmodule
