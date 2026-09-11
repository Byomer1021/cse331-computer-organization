# CSE 331 — Computer Organization

Four assignments from the Computer Organization course at Gebze Technical
University: one MIPS assembly program, and three hardware designs in Verilog that
end with a processor capable of running it.

Every testbench is self-checking and every suite runs from one command.

```console
$ python run_all_tests.py --mars Mars4_5.jar --iverilog /path/to/oss-cad-suite/bin
...
  SUMMARY
  PASS  Assignment 1 -- text analyzer (MARS)
  PASS  Assignment 2 -- structural single-cycle datapath
  PASS  Assignment 3 -- CPU, one instruction class at a time
  PASS  Assignment 3 -- the assignment 1 program, on this CPU
  PASS  Assignment 4 -- sequential multiplier
```

**370 checks, all passing.**

| | Assignment | Checks |
|---|---|---|
| 1 | [Text analyzer](assignment1-text-analyzer/) — MIPS assembly, MARS | 9 |
| 2 | [Single-cycle datapath](assignment2-datapath/) — structural Verilog, gates only | 23 |
| 3 | [Single-cycle CPU](assignment3-single-cycle-cpu/) — full MIPS32 integer core | 28 + 30 |
| 4 | [Sequential multiplier](assignment4-sequential-multiplier/) — FSMD, shift-and-add | 280 |

---

## How the four fit together

They are not one codebase that grows. Assignments 2 and 3 build the same kind of
machine at deliberately different levels, and the briefs are explicit about it:

|  | Assignment 2 | Assignment 3 |
|---|---|---|
| Scope | Datapath only — no PC, no memory; the instruction is an input | Whole processor — fetch, memory, branches, jumps |
| Instructions | 6 R-type, 5 I-type, all ALU | Every integer instruction: shifts, `sltu`, `lui`, six branches, `jal`/`jalr`, `lw`/`sw` |
| Style | **`assign` forbidden.** A ripple-carry adder built from 32 gate-level full adders | **`assign` preferred.** The same adder is `assign y = a + b;` |

So assignment 2's gate-level ALU is not reused in assignment 3 — that would be
writing the second one against its own brief. What they share is the
architecture, not the code.

**The one real link runs the other way.** Assignment 1 is a MIPS program;
assignment 3 is a MIPS processor. So the processor runs the program:

```console
=== the assignment 1 algorithm, on the assignment 3 CPU ===

  "Hello World 123"
        characters   15
        vowels       3
        consonants   7
        digits       3
        spaces       2
```

Those are the numbers the assignment 1 brief gives for that input, and the
numbers MARS prints for the assembly version. Not the same source — assignment 1
uses `lb` and `syscall`, and this CPU implements neither — but the same
algorithm, with the string stored one character per word and the counts left in
memory for the testbench. Every expected value in that testbench was produced by
running the MARS version on the same string, not by counting by hand.

---

## Assignment 1 — Text analyzer

MIPS assembly for MARS. Reads a line, counts characters, vowels, consonants,
digits and spaces, and prints the line in upper case. Loops until an empty line.

Each counter is its own function called with `jal`. `countVowels` and
`countConsonants` both call `isVowel`, so they build a stack frame and save
`$ra` — a leaf function may keep the return address in the register, a non-leaf
one may not.

```console
$ java -jar Mars4_5.jar nc text_analyzer.asm
Enter text: Hello World 123
Characters: 15
Vowels: 3
Consonants: 7
Digits: 3
Spaces: 2
Uppercase: HELLO WORLD 123
```

[`run_tests.py`](assignment1-text-analyzer/run_tests.py) drives MARS over nine
inputs and compares every count against a reference computed in Python.

**Where the brief contradicts itself:** it asks for a line "up to 500
characters" and a buffer of `.space 200`. 500 characters do not fit in 200
bytes. The buffer is 501 bytes, because a buffer that cannot hold the input it
is specified to read is a defect rather than a style choice. Noted in the source
at the point of the decision.

---

## Assignment 2 — Single-cycle datapath, structurally

No `assign` for logic, no `+`, no `?:`, no concatenation for sign extension.
A 32-bit adder is 32 full adders chained by their carries; a 32-bit mux is 32
one-bit muxes; sign extension is sixteen buffers fanning out from bit 15.

Signed `slt` is the part worth reading. Subtracting and testing the sign bit is
wrong when the subtraction overflows, so the comparison is
`sign XOR overflow` — [`slt32.v`](assignment2-datapath/slt32.v) builds that from
gates, and the testbench checks the cases where the naive version differs.

**Where the brief cannot be implemented as written:** its ALU-control table
gives `ALUOp=11` to `ANDI`, `ORI` and `XORI` together and says to tell them
apart from `funct`. There is no `funct` in an I-type instruction — those six
bits are the bottom of the immediate, so `andi $1,$2,0xFF` and `ori $1,$2,0xFF`
are identical there. `alu_control` takes the opcode as a third input instead,
which keeps the brief's ALUOp table intact; the alternative was a wider ALUOp
that changes the control unit too. The reasoning is in
[`alu_control.v`](assignment2-datapath/alu_control.v).

---

## Assignment 3 — Single-cycle MIPS32 CPU

Every integer instruction from the course: `add addu sub subu addi addiu`,
`and or xor nor andi ori xori`, `sll srl sra sllv srlv srav`,
`slt sltu slti sltiu`, `lui`, `beq bne bltz bgez blez bgtz`, `j jal jr jalr`,
`lw sw`. One instruction per clock. Behavioural code only where there is state:
PC, register file, instruction memory, data memory.

Documented choices: synchronous active-high reset, little-endian, **no branch
delay slot**, and `add`/`sub` that wrap instead of trapping on overflow because
there is no exception mechanism to trap into.

Test programs are written in assembly and built by
[`tools/assemble.py`](assignment3-single-cycle-cpu/tools/assemble.py), a small
MIPS assembler covering exactly this instruction set. Hand-written hex was the
alternative, and a mistyped nibble there looks exactly like a CPU bug — the same
wrong answer, arriving from the other side of the fence.

### The bug the testbench found

`sra` and `srav` returned `0x08000000` where `0xF8000000` was expected: an
arithmetic right shift behaving as a logical one. The shifter did use
`$signed(a) >>> shamt`, which is the usual advice. It was still wrong, because
signedness in Verilog is a property of the whole expression:

```verilog
// wrong -- the other arms are unsigned, so the result type is unsigned
// and the $signed() is coerced straight back
assign y = (mode == 2'b00) ? (a << shamt)
         : (mode == 2'b01) ? (a >> shamt)
         : (mode == 2'b10) ? ($signed(a) >>> shamt)
         : a;
```

Computing the arithmetic shift in its own continuous assignment gives it a
self-contained signed context. Two tests failed; nothing else in the design
changed.

---

## Assignment 4 — Sequential multiplier

Unsigned N×N → 2N by shift-and-add, parameterised with N defaulting to 32.
Control and datapath are separate modules, and the control unit uses exactly
three `always` blocks — state register, next-state logic, output logic.

The accumulator add is computed to N+1 bits so the carry is shifted in rather
than dropped. `0xFFFFFFFF * 0xFFFFFFFF` is in the directed tests for that
reason: it is the case a dropped carry gets wrong.

280 checks: directed corners, 200 random pairs against Verilog's own multiply, a
small exhaustive sweep, and the two handshake rules — a `start` pulse arriving
while `busy` is high must not disturb the operation in flight, and `done` must be
one cycle wide rather than a level.

---

## Running it

Two tools, neither redistributed here:

- **MARS 4.5** (`Mars4_5.jar`) for assignment 1. Any Java 17 runtime works.
- **Icarus Verilog** (`iverilog`, `vvp`) for assignments 2–4. The
  [OSS CAD Suite](https://github.com/YosysHQ/oss-cad-suite-build) ships both and
  needs no installation — extract it and point `--iverilog` at its `bin`.

Both are found automatically when they are on `PATH`:

```console
$ python run_all_tests.py
```

Or one suite at a time:

```console
$ cd assignment3-single-cycle-cpu
$ python tools/assemble.py programs/arith.asm programs/arith.hex
$ iverilog -g2012 -o tb.vvp rtl/*.v tb/tb_arith.v && vvp tb.vvp
```

`iverilog` warns that `$readmemh` did not fill the whole instruction memory.
That is expected: the programs are shorter than the array, and the rest is
already initialised to zero.

Quartus is the synthesis target named by the briefs for assignments 3 and 4. The
designs are written to be synthesisable, but **no synthesis or timing results
are reported here, because none were measured.** The one place a real FPGA would
force a change is documented in
[`memories.v`](assignment3-single-cycle-cpu/rtl/memories.v): the data memory
reads asynchronously, which is what single-cycle execution needs and what a
block RAM does not do.

## License

MIT — see [LICENSE](LICENSE).
