// What the sequential multiplier promises, for every pair of operands.
//
// The other two proofs compare one step of a machine with one step of its
// description. A multiplication takes N + 3 cycles, so here the description
// keeps its own notes while the design works:
//
//   x, y    the operands as they were when start was accepted
//   age     how many cycles ago that was, 0 when nothing is going on
//   sum     multiplication as it is done on paper: x shifted by i, added for
//           every bit i of y that is 1 and has been looked at so far
//
// The three promises are at the top. The lines below them say how the
// registers of the design relate to these notes in the middle of the work.
// They are there for the solver: it shows that they hold after a reset, and
// that if they hold in one cycle they hold in the next. Together that covers
// every cycle of every multiplication.
//
// That the sum on paper is what Verilog calls x * y is not proven here. It is
// checked by tb_every_pair.v, for all pairs of 8-bit operands.

`default_nettype none

module multiplier_spec #(
    parameter N = 32
)(
    input wire         clk,
    input wire         rst,
    input wire         start,
    input wire [N-1:0] a,
    input wire [N-1:0] b
);
    wire [2*N-1:0] product;
    wire           busy, done;

    // Registers inside the design, made visible by prove.py.
    wire [1:0]     state;
    wire [N-1:0]   multiplicand;
    wire [5:0]     count;

    seq_multiplier dut (
        .clk         (clk),
        .rst         (rst),
        .start       (start),
        .multiplicand(a),
        .multiplier  (b),
        .product     (product),
        .busy        (busy),
        .done        (done),
        .\u_ctrl.state       (state),
        .\u_dp.multiplicand  (multiplicand),
        .\u_dp.u_cnt.count   (count)
    );

    // ---- the notes ----------------------------------------------------
    reg  [N-1:0]   x, y;
    reg  [2*N-1:0] sum;
    reg  [6:0]     age;
    reg            finished;              // sum is complete

    localparam LAST = N + 2;              // the cycle that shows done
    wire [6:0] used = age - 7'd2;         // bits of y looked at so far

    always @(posedge clk) begin
        if (rst) begin
            age      <= 0;
            finished <= 0;
        end else if (age == 0) begin
            if (start) begin
                x        <= a;
                y        <= b;
                sum      <= 0;
                age      <= 1;
                finished <= 0;
            end
        end else begin
            age <= (age == LAST) ? 7'd0 : age + 7'd1;
            if (age >= 2 && age < LAST && y[used])
                sum <= sum + ({{N{1'b0}}, x} << used);
            if (age == LAST - 1)
                finished <= 1;
        end
    end

    // ---- a reset first ------------------------------------------------
    reg running = 0;
    always @(posedge clk) running <= 1;

    always @* begin
        if (!running)
            assume (rst);
        else begin
            // The promises.
            assert (busy == (age != 0));
            assert (done == (age == LAST));
            if (finished)
                assert (product == sum);

            // How the design keeps them.
            assert (age <= LAST);
            assert (state == (age == 0 ? 0 : age == 1 ? 1 : age == LAST ? 3 : 2));
            if (age == LAST)
                assert (finished);
            else if (age != 0)
                assert (!finished && multiplicand == x);
            if (age == 1)
                assert (sum == 0 && product == {{N{1'b0}}, y});
            if (age >= 2 && age < LAST) begin
                assert (count == LAST - 1 - age);
                assert (sum >> (N + used) == 0);
                assert (product == ((sum << (N - used)) | ({{N{1'b0}}, y} >> used)));
            end
        end
    end
endmodule

`default_nettype wire
