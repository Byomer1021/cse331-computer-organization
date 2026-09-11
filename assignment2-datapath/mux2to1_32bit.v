// 32-bit 2-to-1 multiplexer: the ALUSrc mux (register vs sign-extended
// immediate).
module mux2to1_32bit(
    input  wire [31:0] input0,      // read_data2
    input  wire [31:0] input1,      // sign-extended immediate
    input  wire        select,      // ALUSrc
    output wire [31:0] out
);
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : bit_slice
            mux2to1_1bit u_mux(
                .input0(input0[i]),
                .input1(input1[i]),
                .select(select),
                .out   (out[i])
            );
        end
    endgenerate
endmodule
