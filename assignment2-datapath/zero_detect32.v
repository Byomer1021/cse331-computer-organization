// Zero flag: 1 when every bit of the input is 0.
//
// A 32-input NOR, built as a chain of 2-input ORs followed by one
// inverter, because a real 32-input gate does not exist.
module zero_detect32(
    input  wire [31:0] a,
    output wire        is_zero
);
    wire [31:0] chain;

    buf u_first(chain[0], a[0]);

    genvar i;
    generate
        for (i = 1; i < 32; i = i + 1) begin : reduce
            or u_or(chain[i], chain[i-1], a[i]);
        end
    endgenerate

    not u_not(is_zero, chain[31]);
endmodule
