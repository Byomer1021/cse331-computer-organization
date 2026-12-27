# CSE 331, Computer Organization

Four assignments from the Computer Organization course at Gebze Technical
University. One is a program in MIPS assembly. The other three are hardware in
Verilog and end with a processor that runs this program, unchanged.

| | Assignment | How it is checked |
|---|---|---|
| 1 | [Text analyzer](assignment1-text-analyzer/), MIPS assembly | 9 lines of text under MARS |
| 2 | [Datapath](assignment2-datapath/) made of gates, 11 instructions | 49 checks, and a proof |
| 3 | [Single-cycle processor](assignment3-single-cycle-cpu/), 43 instructions | 65 checks, the same programs on MARS, and a proof |
| 4 | [Sequential multiplier](assignment4-sequential-multiplier/), 32 x 32 bits | 282 checks, all pairs of 8-bit numbers, and a proof |

One command runs all of it:

```console
$ python run_all_tests.py --mars Mars4_5.jar --tools path/to/oss-cad-suite/bin
...
  PASS  Assignment 1 -- text analyzer (MARS)                       9 lines of text
  PASS  Assignment 2 -- structural single-cycle datapath           49 checks
  PASS  Assignment 3 -- CPU, one instruction class at a time       35 checks
  PASS  Assignment 3 -- the assignment 1 algorithm, on this CPU    30 checks
  PASS  Assignment 3 -- the same programs here and on MARS         100 random programs
  PASS  Assignment 4 -- sequential multiplier                      282 checks
  PASS  Assignment 4 -- every pair of 8-bit operands               65,536 pairs of operands
  PASS  Assignments 2, 3 and 4 -- proofs                           3 proofs
```

## What was wrong in the first version

The first version of this repository had 370 checks and all of them passed. The
designs still had three defects:

| Where | What happened |
|---|---|
| Datapath | `andi`, `ori` and `xori` extended the sign of the immediate, as the diagram in the brief has it. `ori $1, $0, 0x8001` gave `0xFFFF8001`. MIPS32 fills with zeros. |
| Datapath and processor | An R-type instruction that they do not have still wrote a register. The datapath answered `nor` with `rs & rt`, the processor answered `movz` with `rs + rt`. |
| Multiplier | The operands were read one cycle after `start`. Whoever held them only during the pulse got the product of something else. |

All three are fixed. A test only covers what its author thought of, so the
second version asks in three other ways as well.

## Checked against MARS

MARS is the simulator of the course and was written by other people.
[`against_mars.py`](assignment3-single-cycle-cpu/tb/against_mars.py) gives MARS
and the processor the same machine code and compares the results.

- **The assignment 1 program, word for word.** 165 lines of text go in, among
  them lines that are longer than the buffer. The 27,016 characters on the
  screen are identical. The processor needs 1,317,917 instructions for it. In
  the first version this was not possible, because `lb` and `syscall` were
  missing.
- **Random programs.** Each one mixes all the instructions, with loops, calls
  and branches in both directions. At the end every register, every word of the
  data memory and the number of executed instructions have to agree. That was
  the case for 300 out of 300. The normal test run uses the first 100.

## Proven for every input

[`proofs/`](proofs/) contains a second description of the datapath and of the
processor. It has no control signals and no ALU, just one line per instruction
that says what changes:

```verilog
6'h07: begin dest = rd_n; value = rt_s >>> rs[4:0]; end  // srav
```

Yosys turns the design and this description into logic, and a solver looks for
an instruction word, register values and a PC for which one step of the two
ends differently. There is none. Every 32-bit word is included, also those that
are not instructions.

The multiplier needs 35 cycles for one product, so its proof goes by induction:
what holds in one cycle holds in the next. All three proofs together take about
half a minute on a laptop.

What the proofs do not cover:

- The memories of the processor. They are outside of it, and only the tests and
  the comparison with MARS go through them.
- A misunderstanding of MIPS that is in the design and in the description alike.
  The comparison with MARS is there for that.
- That adding up shifted copies gives `x * y`. The proof says that the
  multiplier computes exactly this sum. The sum itself is compared with
  Verilog's `*` for all pairs of 8-bit numbers.

## Does a check notice a mistake?

A check that never fails says nothing. [`mistakes.py`](proofs/mistakes.py)
plants 32 mistakes into the designs, one at a time, and records who notices.
They are small ones that a person could make, and the three defects from above
are among them.

| | Noticed |
|---|---|
| Tests of the first version | 7 of 32 |
| Tests of today | 18 of 32 |
| 20 random programs, compared with MARS | 16 of the 21 in the processor |
| Proofs | 32 of 32 |

Random programs cannot see everything either. They are short, so the upper four
bits of a jump target are always zero, and they contain no unknown instructions,
because MARS would not assemble them.

The whole list, with who noticed what, is in [`noticed.json`](proofs/noticed.json).
The tests of the first version still run with `--tests-from b154b56`.

## On an FPGA

[`fpga/measure.py`](fpga/measure.py) puts each design on a Lattice ECP5 (25F,
speed grade 6) with Yosys and nextpnr. The clock is what nextpnr calculates from
the delays of the chip, as the median of 9 placements with the slowest and the
fastest behind it. **Nothing here has run on a real board**, and the course uses
Quartus, which was not tried.

| | LUT | Flip-flops | Also | MHz | Slowest to fastest |
|---|---:|---:|---|---:|---|
| 32-bit adder out of 32 full adders | 134 | 0 |  | 83.1 | 80.5 to 86.4 |
| the same written as `a + b` | 34 | 0 |  | 270.1 | 269.6 to 278.2 |
| Assignment 2, the datapath | 2,373 | 992 |  | 45.0 | 43.2 to 47.4 |
| Assignment 3, the processor without memories | 4,284 | 1,026 |  | 47.7 | 46.6 to 49.8 |
| the same with a 1 KB program and 4 KB of data | 6,071 | 1,056 | 512 RAM cells, 1 block RAM | 26.1 | 25.2 to 26.9 |
| Assignment 4, the multiplier | 123 | 106 |  | 203.5 | 196.0 to 210.0 |
| `a * b` in one cycle, in DSP blocks | 106 | 0 | 4 DSP blocks | 83.6 | 77.5 to 85.4 |

- **What "gates only" costs.** The adder made of 32 full adders is 3.9 times
  larger and 3.3 times slower than `a + b`. The FPGA has fast wires for
  carries, and Yosys uses them only if it can see an addition.
- **What one cycle per instruction costs.** The clock has to wait for the slowest
  instruction, which is a load. It goes through the program memory, the
  registers, the ALU, the data memory and back to a register. That was the
  slowest path in 9 of 9 placements, and it is why the memories cost almost half
  of the clock.
- **What a sequential multiplier is for.** It takes 35 cycles at 203.5 MHz, so
  172 ns per product. Four DSP blocks do it in one cycle of 12 ns.
  The sequential one needs no DSP block at all and allows a much faster clock for
  everything around it.

## The four assignments

They are not one project that grows. Assignments 2 and 3 build the same kind of
machine at two different levels, because the briefs ask for it:

| | Assignment 2 | Assignment 3 |
|---|---|---|
| Scope | Datapath only. The instruction is an input | Whole processor with fetch, memory, branches and jumps |
| Style | `assign` is forbidden. An adder is 32 full adders | `assign` is preferred. The same adder is `a + b` |

### 1. Text analyzer

Reads a line, counts characters, vowels, consonants, digits and spaces, and
prints the line in upper case, until an empty line comes. Each counter is a
function of its own. The two that call `isVowel` have to save `$ra` on the stack.

The brief contradicts itself here. It asks for lines of up to 500 characters and
for a buffer of 200 bytes. The buffer has 501, because one that cannot hold its
input is a defect.

### 2. Datapath

Everything but the register file is made of `and`, `or`, `xor`, `not` and `buf`.
A 32-bit multiplexer is 32 small ones, and the upper half of an immediate is
sixteen buffers with the same input.

Signed `slt` is the part worth reading. Subtracting and looking at the sign bit
goes wrong when the subtraction overflows, so
[`slt32.v`](assignment2-datapath/slt32.v) also looks at the overflow.

One part of this brief cannot be built as written. Its table gives `andi`, `ori`
and `xori` the same `ALUOp` and says that `funct` tells them apart, but these
instructions have no `funct`. Those bits belong to the immediate. So
[`alu_control.v`](assignment2-datapath/alu_control.v) gets the opcode as well.

### 3. Processor

43 instructions, one per clock cycle: arithmetic, logic, shifts, comparisons,
six branches, four jumps, loads and stores of words, halfwords and bytes, and
`syscall`. Its own [README](assignment3-single-cycle-cpu/) has the list and the
places where it differs from real MIPS.

The tests of the first version did find one bug that is easy to overlook. `sra`
returned `0x08000000` instead of `0xF8000000`, although the code said
`$signed(a) >>> shamt`:

```verilog
// wrong: the other arms are unsigned, and that makes the whole expression unsigned
assign y = (mode == 2'b00) ? (a << shamt)
         : (mode == 2'b01) ? (a >> shamt)
         : (mode == 2'b10) ? ($signed(a) >>> shamt)
         : a;
```

In an `assign` of its own the shift stays signed.

### 4. Multiplier

Unsigned, with N bits per operand and 32 by default. It looks at one bit of the
multiplier per cycle, adds and shifts. Control and datapath are separate
modules, and the control has exactly three `always` blocks, as the brief asks.

The addition is one bit wider than its operands, so its carry is not lost.
`start` is ignored while a multiplication is going on, and `done` is high for
one cycle.

## Running it

You need Python and two tools that are not part of this repository:

- The [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build), which
  contains Icarus Verilog, Yosys, the solvers and nextpnr. There is nothing to
  install, unpacking is enough. The results here are from the version of
  26 December 2026.
- [MARS 4.5](https://github.com/dpetersanderson/MARS/releases/tag/v.4.5.1) and
  Java 17 or later.

```console
$ python run_all_tests.py --mars Mars4_5.jar --tools path/to/oss-cad-suite/bin
$ python proofs/prove.py processor --tools ...            # one proof
$ python proofs/mistakes.py --mars Mars4_5.jar --tools ...   # planted mistakes
$ python fpga/measure.py --tools ...                      # sizes and clocks
```

If they are on `PATH`, `--tools` is not needed. Without MARS or Yosys the parts
that need them are skipped, and the summary says so.

The same commands run on GitHub for every change, except that the FPGA script
only places two small designs once.

## License

MIT, see [LICENSE](LICENSE).
