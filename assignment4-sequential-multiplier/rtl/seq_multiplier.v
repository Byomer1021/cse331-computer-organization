// Sequential unsigned multiplier: N x N -> 2N, in N iterations.
//
// Control and datapath are separate modules; this level is wiring.
//
// Handshake
//   start        one-cycle pulse, looked at only while busy is low. The
//                operands are read in that same cycle and may change after
//   busy         high from the cycle after start until done
//   done         one-cycle pulse; product is valid in that cycle and
//                stays valid until the next operation starts
//
// Reset is synchronous and ACTIVE HIGH.
//
// Latency is N + 3 cycles: one to leave IDLE and take the operands, one
// for LOAD, N for the iterations, one for DONE.

`timescale 1ns/1ps
`default_nettype none

module seq_multiplier #(
    parameter N = 32
)(
    input  wire              clk,
    input  wire              rst,
    input  wire              start,
    input  wire [N-1:0]      multiplicand,
    input  wire [N-1:0]      multiplier,
    output wire [2*N-1:0]    product,
    output wire              busy,
    output wire              done
);
    wire ld_operands, clr_product, add_enable, shift_enable;
    wire cnt_load, cnt_dec, sel_add_src;
    wire cnt_zero, lsb_is_one;

    mul_control u_ctrl (
        .clk         (clk),
        .rst         (rst),
        .start       (start),
        .cnt_zero    (cnt_zero),
        .lsb_is_one  (lsb_is_one),
        .ld_operands (ld_operands),
        .clr_product (clr_product),
        .add_enable  (add_enable),
        .shift_enable(shift_enable),
        .cnt_load    (cnt_load),
        .cnt_dec     (cnt_dec),
        .sel_add_src (sel_add_src),
        .busy        (busy),
        .done        (done)
    );

    mul_datapath #(.N(N)) u_dp (
        .clk            (clk),
        .rst            (rst),
        .ld_operands    (ld_operands),
        .clr_product    (clr_product),
        .add_enable     (add_enable),
        .shift_enable   (shift_enable),
        .cnt_load       (cnt_load),
        .cnt_dec        (cnt_dec),
        .sel_add_src    (sel_add_src),
        .cnt_zero       (cnt_zero),
        .lsb_is_one     (lsb_is_one),
        .multiplicand_in(multiplicand),
        .multiplier_in  (multiplier),
        .product_out    (product)
    );

endmodule

`default_nettype wire
