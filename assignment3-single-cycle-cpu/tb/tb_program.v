`timescale 1ns/1ps
//
// Runs a whole program and plays the operating system for it.
//
//   vvp program.vvp +text=p.text.hex +data=p.data.hex
//                   +in=lines.txt +out=screen.txt +state=state.txt
//                   +trace=executed.txt
//
// Takes the words that MARS writes with
//
//   java -jar Mars4_5.jar a mc CompactTextAtZero
//        dump .text HexText p.text.hex dump .data HexText p.data.hex p.asm
//
// so the processor gets exactly what MARS itself executes. In that memory
// layout the code starts at 0, the data at 0x2000 and the stack below
// 0x4000.
//
// The processor raises its syscall output and changes nothing. This file
// then does what MARS does for the number in $v0: print an integer (1),
// print a string (4), read a line (8), stop (10).
//
module tb_program;

    localparam DATA_BASE = 32'h2000;     // where MARS puts .data
    localparam DATA_END  = 32'h3000;
    localparam STACK     = 32'h3FFC;     // $sp and $gp as MARS sets them
    localparam GLOBAL    = 32'h1800;

    reg  clk = 0;
    reg  rst = 1;
    wire [31:0] pc, instr;
    wire syscall, illegal;

    mips_cpu #(.IMEM_WORDS(1024), .DMEM_WORDS(4096)) dut (
        .clk      (clk),
        .rst      (rst),
        .dbg_pc   (pc),
        .dbg_instr(instr),
        .syscall  (syscall),
        .illegal  (illegal)
    );

    always #5 clk = ~clk;

    // ---- memory, one byte at a time ----------------------------------
    function [7:0] get_byte;
        input [31:0] addr;
        get_byte = dut.u_dmem.mem[addr >> 2] >> (8 * addr[1:0]);
    endfunction

    task put_byte;
        input [31:0] addr;
        input [7:0]  value;
        begin
            dut.u_dmem.mem[addr >> 2] =
                (dut.u_dmem.mem[addr >> 2] & ~(32'hFF << (8 * addr[1:0])))
                | ({24'b0, value} << (8 * addr[1:0]));
        end
    endtask

    // ---- the four services -------------------------------------------
    integer in_file, out_file, state_file, trace_file, steps, limit, i;
    integer ch, room;
    reg [31:0] v0, a0, a1, where;
    reg stopped;

    task serve;
        begin
            v0 = dut.u_core.u_rf.regs[2];
            a0 = dut.u_core.u_rf.regs[4];
            a1 = dut.u_core.u_rf.regs[5];
            case (v0)
            1: $fwrite(out_file, "%0d", $signed(a0));
            4: begin
                where = a0;
                while (get_byte(where) != 0) begin
                    $fwrite(out_file, "%c", get_byte(where));
                    where = where + 1;
                end
            end
            8: begin
                // At most $a1 - 1 characters. The newline is stored if it
                // fits, and what is too long is thrown away.
                room  = a1 - 1;
                where = a0;
                ch    = $fgetc(in_file);
                while (ch != -1 && ch != 10) begin
                    if (ch != 13 && room > 0) begin
                        put_byte(where, ch[7:0]);
                        where = where + 1;
                        room  = room - 1;
                    end
                    ch = $fgetc(in_file);
                end
                if (room > 0) begin
                    put_byte(where, 8'd10);
                    where = where + 1;
                end
                put_byte(where, 8'd0);
            end
            10: stopped = 1;
            default: begin
                $display("syscall %0d is not played by this testbench", v0);
                $fatal(1, "unknown syscall");
            end
            endcase
        end
    endtask

    // ---- run ---------------------------------------------------------
    reg [8*200:1] name;

    initial begin
        if (!$value$plusargs("text=%s", name)) $fatal(1, "+text is missing");
        $readmemh(name, dut.u_imem.mem);
        if ($value$plusargs("data=%s", name))
            $readmemh(name, dut.u_dmem.mem, DATA_BASE >> 2);
        in_file = 0;
        if ($value$plusargs("in=%s", name)) in_file = $fopen(name, "rb");
        out_file = 1;                                    // the terminal
        if ($value$plusargs("out=%s", name)) out_file = $fopen(name, "wb");
        trace_file = 0;
        if ($value$plusargs("trace=%s", name)) trace_file = $fopen(name, "wb");
        if (!$value$plusargs("limit=%d", limit)) limit = 10_000_000;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst = 0;
        dut.u_core.u_rf.regs[29] = STACK;
        dut.u_core.u_rf.regs[28] = GLOBAL;

        stopped = 0;
        steps   = 0;
        while (!stopped && steps < limit) begin
            #1;                                          // clk is low here
            if (illegal) begin
                $display("0x%08h at 0x%08h is not an instruction of this CPU",
                         instr, pc);
                $fatal(1, "illegal instruction");
            end
            if (trace_file != 0) $fwrite(trace_file, "%08h\n", instr);
            if (syscall) serve;
            steps = steps + 1;
            if (!stopped) @(negedge clk);
        end
        if (!stopped) begin
            $display("no exit after %0d instructions, pc = 0x%08h", steps, pc);
            $fatal(1, "timeout");
        end

        if ($value$plusargs("state=%s", name)) begin
            state_file = $fopen(name, "wb");
            for (i = 1; i < 32; i = i + 1)
                $fwrite(state_file, "$%0d %08h\n", i, dut.u_core.u_rf.regs[i]);
            for (i = DATA_BASE; i < DATA_END; i = i + 4)
                $fwrite(state_file, "%08h %08h\n", i, dut.u_dmem.mem[i >> 2]);
            $fclose(state_file);
        end
        $display("%0d instructions", steps);
        $finish(0);
    end
endmodule
