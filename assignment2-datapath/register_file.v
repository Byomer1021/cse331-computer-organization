// 32 x 32-bit register file: two asynchronous read ports, one
// synchronous write port.
//
// This is the one module the brief allows to be behavioural, because it
// is the only piece of state in the design. Everything else is gates.
//
// $0 is hardwired to zero in both directions: reads of register 0 return
// zero whatever the array holds, and writes to register 0 are dropped.
// Enforcing it on the read side alone would leave the array and the
// architecture disagreeing about what register 0 contains.
module register_file(
    input  wire        clk,
    input  wire        reset,
    input  wire        reg_write,
    input  wire [4:0]  read_reg1,      // rs
    input  wire [4:0]  read_reg2,      // rt
    input  wire [4:0]  write_reg,      // rd (R-type) or rt (I-type)
    input  wire [31:0] write_data,
    output wire [31:0] read_data1,
    output wire [31:0] read_data2
);
    reg [31:0] registers [0:31];
    integer    i;

    // ---- reads: combinational, and register 0 always reads zero ------
    assign read_data1 = (read_reg1 == 5'd0) ? 32'd0 : registers[read_reg1];
    assign read_data2 = (read_reg2 == 5'd0) ? 32'd0 : registers[read_reg2];

    // ---- write: on the rising edge, never to register 0 --------------
    always @(posedge clk) begin
        if (reset) begin
            for (i = 0; i < 32; i = i + 1) begin
                registers[i] <= 32'd0;
            end
        end else if (reg_write && write_reg != 5'd0) begin
            registers[write_reg] <= write_data;
        end
    end
endmodule
