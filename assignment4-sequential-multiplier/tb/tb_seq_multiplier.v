`timescale 1ns/1ps
//
// Self-checking testbench for the sequential multiplier.
//
// Every case is compared against Verilog's own multiply, so the check is
// against a reference rather than against numbers typed in by hand.
// Directed corners first, then random vectors, then the handshake rules:
// start is ignored while busy (also in the last cycle, with done), done is
// one cycle and not a level, and a reset stops the work.
//
//   iverilog -g2012 -o tb.vvp rtl/*.v tb/tb_seq_multiplier.v
//   vvp tb.vvp
//
module tb_seq_multiplier;

    localparam N = 32;

    reg              clk = 0;
    reg              rst = 1;
    reg              start = 0;
    reg  [N-1:0]     a, b;
    wire [2*N-1:0]   product;
    wire             busy, done;

    integer passes = 0;
    integer fails  = 0;
    integer i;

    seq_multiplier #(.N(N)) dut (
        .clk         (clk),
        .rst         (rst),
        .start       (start),
        .multiplicand(a),
        .multiplier  (b),
        .product     (product),
        .busy        (busy),
        .done        (done)
    );

    always #5 clk = ~clk;

    // ---- one multiplication, checked against a*b ---------------------
    task multiply;
        input [N-1:0] x;
        input [N-1:0] y;
        reg [2*N-1:0] expected;
        integer guard;
        begin
            expected = x * y;

            // start is only meaningful when the unit is idle
            wait (busy == 1'b0);
            @(negedge clk);
            a = x;
            b = y;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            a = 'x;                      // only valid together with start
            b = 'x;

            guard = 0;
            while (done !== 1'b1 && guard < 4*N + 40) begin
                @(posedge clk);
                #1;
                guard = guard + 1;
            end

            if (done !== 1'b1) begin
                $display("FAIL  %0d * %0d : done never asserted (%0d cycles)",
                         x, y, guard);
                fails = fails + 1;
            end else if (product !== expected) begin
                $display("FAIL  %0d * %0d", x, y);
                $display("        got      0x%016h", product);
                $display("        expected 0x%016h", expected);
                fails = fails + 1;
            end else begin
                passes = passes + 1;
            end
            @(negedge clk);
        end
    endtask

    task report;
        input [255:0] label;
        begin
            $display("  %-38s %0d passed, %0d failed so far", label, passes, fails);
        end
    endtask

    initial begin
        rst = 1;
        repeat (3) @(posedge clk);
        @(negedge clk);
        rst = 0;

        $display("");
        $display("=== directed: zero, one, powers of two, maxima ===");
        multiply(32'd0,          32'd0);
        multiply(32'd0,          32'd12345);
        multiply(32'd12345,      32'd0);
        multiply(32'd1,          32'd1);
        multiply(32'd1,          32'hFFFFFFFF);
        multiply(32'hFFFFFFFF,   32'd1);
        multiply(32'd3,          32'd5);
        multiply(32'd7,          32'd35);
        multiply(32'd256,        32'd256);
        multiply(32'h0000FFFF,   32'h0000FFFF);
        multiply(32'h80000000,   32'd2);
        multiply(32'd2,          32'h80000000);
        multiply(32'h80000000,   32'h80000000);
        // The case that finds a dropped carry out of the accumulator.
        multiply(32'hFFFFFFFF,   32'hFFFFFFFF);
        report("directed");

        $display("");
        $display("=== random ===");
        for (i = 0; i < 200; i = i + 1) begin
            multiply($random, $random);
        end
        report("200 random pairs");

        $display("");
        $display("=== small exhaustive sweep ===");
        for (i = 0; i < 64; i = i + 1) begin
            multiply(i[31:0], 32'd37);
        end
        report("0..63 times 37");

        $display("");
        $display("=== handshake ===");
        check_start_ignored_while_busy();
        check_done_is_a_pulse();
        check_start_ignored_with_done();
        check_reset_while_busy();

        $display("");
        $display("========================================");
        $display("  %0d passed, %0d failed", passes, fails);
        if (fails == 0) $display("  RESULT: PASS");
        else            $display("  RESULT: FAIL");
        $display("========================================");
        $display("");

        if (fails != 0) $fatal(1, "testbench failed");
        $finish;
    end

    // A start pulse in the middle of an operation must not disturb it.
    task check_start_ignored_while_busy;
        reg [2*N-1:0] expected;
        integer guard;
        begin
            wait (busy == 1'b0);
            @(negedge clk);
            a = 32'd123456;
            b = 32'd654321;
            expected = a * b;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            // Interrupt with operands that would give a different answer.
            repeat (4) @(negedge clk);
            a = 32'd1;
            b = 32'd1;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            guard = 0;
            while (done !== 1'b1 && guard < 4*N + 40) begin
                @(posedge clk);
                #1;
                guard = guard + 1;
            end

            if (product === expected) begin
                $display("  start during busy is ignored             ok");
                passes = passes + 1;
            end else begin
                $display("FAIL  a start pulse while busy changed the result");
                $display("        got      0x%016h", product);
                $display("        expected 0x%016h", expected);
                fails = fails + 1;
            end
            @(negedge clk);
        end
    endtask

    // done must be one cycle wide, not a level that stays high.
    task check_done_is_a_pulse;
        integer high_cycles;
        integer guard;
        begin
            wait (busy == 1'b0);
            @(negedge clk);
            a = 32'd99;
            b = 32'd101;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;

            high_cycles = 0;
            guard = 0;
            while (guard < 4*N + 40) begin
                @(posedge clk);
                #1;
                if (done === 1'b1) high_cycles = high_cycles + 1;
                guard = guard + 1;
            end

            if (high_cycles == 1) begin
                $display("  done is a one-cycle pulse               ok");
                passes = passes + 1;
            end else begin
                $display("FAIL  done was high for %0d cycles, expected 1", high_cycles);
                fails = fails + 1;
            end
        end
    endtask

    // busy is still high in the cycle that shows done.
    task check_start_ignored_with_done;
        begin
            wait (busy == 1'b0);
            @(negedge clk);
            a = 32'd12;
            b = 32'd34;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            while (done !== 1'b1) @(negedge clk);
            a = 32'd1;
            b = 32'd1;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            if (busy === 1'b0 && product === 64'd408) begin
                $display("  start together with done is ignored     ok");
                passes = passes + 1;
            end else begin
                $display("FAIL  a start pulse with done was accepted");
                fails = fails + 1;
            end
            wait (busy == 1'b0);
        end
    endtask

    task check_reset_while_busy;
        begin
            @(negedge clk);
            a = 32'd55;
            b = 32'd66;
            start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            repeat (10) @(negedge clk);
            rst = 1'b1;
            @(negedge clk);
            rst = 1'b0;
            if (busy === 1'b0 && done === 1'b0) begin
                $display("  a reset stops the work                  ok");
                passes = passes + 1;
            end else begin
                $display("FAIL  still busy after a reset");
                fails = fails + 1;
            end
        end
    endtask

    initial begin
        #5000000;
        $display("TIMEOUT: testbench did not finish");
        $fatal(1, "timeout");
    end

endmodule
