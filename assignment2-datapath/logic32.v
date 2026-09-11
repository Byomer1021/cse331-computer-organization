// Bitwise units: 32 gates each, one per bit position.

module and32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] y
);
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : bit_slice
            and u_and(y[i], a[i], b[i]);
        end
    endgenerate
endmodule


module or32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] y
);
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : bit_slice
            or u_or(y[i], a[i], b[i]);
        end
    endgenerate
endmodule


module xor32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    output wire [31:0] y
);
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : bit_slice
            xor u_xor(y[i], a[i], b[i]);
        end
    endgenerate
endmodule
