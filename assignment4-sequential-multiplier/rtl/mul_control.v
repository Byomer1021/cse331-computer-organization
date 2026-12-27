// Control unit for the sequential multiplier.
//
// Classic FSMD control: exactly three always blocks, as the brief
// requires.
//
//   1. state register     sequential, posedge clk
//   2. next-state logic   combinational
//   3. output logic       combinational
//
// No arithmetic happens here. The control only sequences signals; the
// shifting and adding belong to the datapath, and the only thing this
// module knows about the data is two status bits coming back from it.
//
//   IDLE -> LOAD -> RUN (N times) -> DONE -> IDLE
//
// A start pulse arriving while busy is high is ignored: the FSM only
// looks at start in IDLE.

`timescale 1ns/1ps
`default_nettype none

module mul_control (
    input  wire clk,
    input  wire rst,            // synchronous, ACTIVE HIGH
    input  wire start,
    input  wire cnt_zero,
    input  wire lsb_is_one,

    output reg  ld_operands,
    output reg  clr_product,
    output reg  add_enable,
    output reg  shift_enable,
    output reg  cnt_load,
    output reg  cnt_dec,
    output reg  sel_add_src,
    output reg  busy,
    output reg  done
);
    localparam [1:0] IDLE = 2'd0,
                     LOAD = 2'd1,
                     RUN  = 2'd2,
                     DONE = 2'd3;

    reg [1:0] state, next_state;

    // ---- 1. state register -------------------------------------------
    always @(posedge clk) begin
        if (rst)
            state <= IDLE;
        else
            state <= next_state;
    end

    // ---- 2. next-state logic -----------------------------------------
    always @* begin
        next_state = state;
        case (state)
            IDLE: if (start) next_state = LOAD;
            LOAD:            next_state = RUN;
            // The counter is loaded with N-1, so the cycle in which it
            // reads zero is the Nth and last iteration. The shift for
            // that iteration still happens in this cycle; the state
            // change takes effect at the end of it.
            RUN:  if (cnt_zero) next_state = DONE;
            DONE:            next_state = IDLE;
            default:         next_state = IDLE;
        endcase
    end

    // ---- 3. output logic ---------------------------------------------
    always @* begin
        ld_operands  = 1'b0;
        clr_product  = 1'b0;
        add_enable   = 1'b0;
        shift_enable = 1'b0;
        cnt_load     = 1'b0;
        cnt_dec      = 1'b0;
        sel_add_src  = 1'b0;
        busy         = 1'b0;
        done         = 1'b0;

        case (state)
            IDLE: begin
                // busy stays low here, which is what makes a new start
                // acceptable only between operations.
                //
                // The operands are taken together with start. They used
                // to be taken one cycle later, in LOAD, so a caller that
                // held them only for the length of the pulse got the
                // product of something else.
                ld_operands = start;
                clr_product = start;
            end

            LOAD: begin
                cnt_load    = 1'b1;
                busy        = 1'b1;
            end

            RUN: begin
                // The multiplicand is added only when the bit of the
                // multiplier currently at the bottom of the product
                // register is 1.
                add_enable   = lsb_is_one;
                sel_add_src  = lsb_is_one;
                shift_enable = 1'b1;
                cnt_dec      = 1'b1;
                busy         = 1'b1;
            end

            DONE: begin
                // One cycle, so done is a pulse rather than a level.
                done = 1'b1;
                busy = 1'b1;
            end
        endcase
    end

endmodule

`default_nettype wire
