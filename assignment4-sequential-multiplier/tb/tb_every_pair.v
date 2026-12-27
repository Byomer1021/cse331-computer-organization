`timescale 1ns/1ps
//
// Every pair of 8-bit operands, 65,536 multiplications, against Verilog's
// own multiply.
//
// The operands are there only while start is high and are garbage after it,
// so a design that reads them a cycle late fails at once.
//
//   iverilog -g2012 -o every.vvp rtl/*.v tb/tb_every_pair.v && vvp every.vvp
//
module tb_every_pair;

    localparam N = 8;

    reg            clk = 0;
    reg            rst = 1;
    reg            start = 0;
    reg  [N-1:0]   a, b;
    wire [2*N-1:0] product;
    wire           busy, done;

    seq_multiplier #(.N(N)) dut (
        .clk(clk), .rst(rst), .start(start),
        .multiplicand(a), .multiplier(b),
        .product(product), .busy(busy), .done(done)
    );

    always #5 clk = ~clk;

    integer x, y, cycles, wrong;

    initial begin
        repeat (3) @(negedge clk);
        rst   = 0;
        wrong = 0;
        for (x = 0; x < 256; x = x + 1)
            for (y = 0; y < 256; y = y + 1) begin
                @(negedge clk);
                a = x;
                b = y;
                start = 1;
                @(negedge clk);
                a = 'x;
                b = 'x;
                start = 0;
                // one cycle for LOAD and N for the additions
                for (cycles = 1; !done && cycles < 40; cycles = cycles + 1)
                    @(negedge clk);
                if (product !== x * y || cycles != N + 2) begin
                    if (wrong < 5)
                        $display("FAIL  %0d * %0d = %0d after %0d cycles",
                                 x, y, product, cycles);
                    wrong = wrong + 1;
                end
            end
        $display("  65536 pairs of 8-bit operands, %0d wrong", wrong);
        if (wrong != 0) begin
            $display("  RESULT: FAIL");
            $fatal(1, "testbench failed");
        end
        $display("  RESULT: PASS");
        $finish;
    end

endmodule
