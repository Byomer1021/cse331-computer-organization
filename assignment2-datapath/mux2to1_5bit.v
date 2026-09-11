// 5-bit 2-to-1 multiplexer: the RegDst mux (rt for I-type, rd for R-type).
module mux2to1_5bit(
    input  wire [4:0] input0,       // rt  (I-type destination)
    input  wire [4:0] input1,       // rd  (R-type destination)
    input  wire       select,       // RegDst
    output wire [4:0] out
);
    genvar i;
    generate
        for (i = 0; i < 5; i = i + 1) begin : bit_slice
            mux2to1_1bit u_mux(
                .input0(input0[i]),
                .input1(input1[i]),
                .select(select),
                .out   (out[i])
            );
        end
    endgenerate
endmodule
