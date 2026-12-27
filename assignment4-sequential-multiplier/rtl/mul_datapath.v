// Datapath for the sequential multiplier: registers, adder, shifter and
// counter. No FSM here -- every move is commanded by the control unit.
//
// Shift-and-add, the textbook arrangement that needs only one N-bit
// adder and no separate multiplier register:
//
//   product[2N-1:0] starts as { 0, multiplier }
//
//   each iteration
//       if product[0]:  upper half += multiplicand
//       product >>= 1
//
// The multiplier is consumed from the bottom of the product register as
// the result grows into the top, so the two never need separate storage.
//
// The carry out of the N-bit add must not be lost: the sum is computed
// to N+1 bits and the whole thing is shifted in, which is what makes
// 0xFFFFFFFF * 0xFFFFFFFF come out right instead of dropping a bit every
// time the accumulator overflows.

`timescale 1ns/1ps
`default_nettype none

module mul_datapath #(
    parameter N = 32
)(
    input  wire              clk,
    input  wire              rst,

    input  wire              ld_operands,
    input  wire              clr_product,
    input  wire              add_enable,
    input  wire              shift_enable,
    input  wire              cnt_load,
    input  wire              cnt_dec,
    input  wire              sel_add_src,

    output wire              cnt_zero,
    output wire              lsb_is_one,

    input  wire [N-1:0]      multiplicand_in,
    input  wire [N-1:0]      multiplier_in,
    output wire [2*N-1:0]    product_out
);
    localparam CW = 6;                       // counter width

    reg [N-1:0]   multiplicand;
    reg [2*N-1:0] product;

    assign product_out = product;
    assign lsb_is_one  = product[0];

    // ---- the add, to N+1 bits so the carry survives ------------------
    wire [N-1:0] addend    = sel_add_src ? multiplicand : {N{1'b0}};
    wire [N:0]   upper_sum = {1'b0, product[2*N-1:N]} +
                             {1'b0, (add_enable ? addend : {N{1'b0}})};

    // Shifting the (N+1)-bit sum in on the left and dropping product[0]
    // on the right is one right shift of the whole register.
    wire [2*N-1:0] shifted = {upper_sum, product[N-1:1]};

    // ---- registers ----------------------------------------------------
    always @(posedge clk) begin
        if (rst) begin
            multiplicand <= {N{1'b0}};
            product      <= {(2*N){1'b0}};
        end else begin
            if (ld_operands)
                multiplicand <= multiplicand_in;

            // clr_product and ld_operands both fire with an accepted
            // start: the product register is seeded with the multiplier in
            // its lower half, which is the clear and the load in one move.
            if (clr_product)
                product <= {{N{1'b0}}, multiplier_in};
            else if (shift_enable)
                product <= shifted;
        end
    end

    // ---- iteration counter ---------------------------------------------
    down_counter #(.W(CW)) u_cnt (
        .clk     (clk),
        .rst     (rst),
        .load    (cnt_load),
        .dec     (cnt_dec),
        .init_val(N[CW-1:0] - 1'b1),     // N-1: see mul_control
        .is_zero (cnt_zero),
        .value   ()
    );

endmodule


// ---------------------------------------------------------------------
// Down counter: loads, decrements, reports zero combinationally.
// ---------------------------------------------------------------------
module down_counter #(
    parameter W = 6
)(
    input  wire         clk,
    input  wire         rst,
    input  wire         load,
    input  wire         dec,
    input  wire [W-1:0] init_val,
    output wire         is_zero,
    output wire [W-1:0] value
);
    reg [W-1:0] count;

    assign value   = count;
    assign is_zero = (count == {W{1'b0}});

    always @(posedge clk) begin
        if (rst)
            count <= {W{1'b0}};
        else if (load)
            count <= init_val;
        else if (dec && count != {W{1'b0}})
            count <= count - 1'b1;
    end
endmodule


// ---------------------------------------------------------------------
// 2N-bit adder, kept as its own module because the brief asks for one.
// ---------------------------------------------------------------------
module add2N #(
    parameter N = 32
)(
    input  wire [2*N-1:0] a,
    input  wire [2*N-1:0] b,
    output wire [2*N-1:0] y
);
    assign y = a + b;
endmodule

`default_nettype wire
