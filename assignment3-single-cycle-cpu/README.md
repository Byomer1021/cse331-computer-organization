# Assignment 3, single-cycle MIPS32 processor

A processor that finishes one instruction in every clock cycle, two testbenches
for it, a comparison with MARS, and a small assembler for the test programs.

## Instructions

| Class | Instructions |
|---|---|
| Arithmetic | `add` `addu` `sub` `subu` `addi` `addiu` |
| Logic | `and` `or` `xor` `nor` `andi` `ori` `xori` |
| Shifts | `sll` `srl` `sra` `sllv` `srlv` `srav` |
| Comparison | `slt` `sltu` `slti` `sltiu` |
| Upper half | `lui` |
| Branches | `beq` `bne` `bltz` `bgez` `blez` `bgtz` |
| Jumps | `j` `jal` `jr` `jalr` |
| Loads and stores | `lw` `lh` `lhu` `lb` `lbu` `sw` `sh` `sb` |
| System | `syscall` |

`mult`, `div` and the instructions around them are missing, and so are
exceptions and everything that belongs to an operating system.

## Decisions

- **Reset** is synchronous and active high. The PC goes back to `0x00000000`.
- **Little-endian**, as in MARS.
- **No branch delay slot.** A taken branch goes to its target at once. Real MIPS
  executes the instruction behind the branch first. MARS has no delay slot either,
  unless it is switched on.
- **No trap on overflow.** `add`, `addi` and `sub` wrap around like their unsigned
  versions, because there is no exception to raise.
- **Alignment.** `lw` and `sw` ignore the lower two bits of the address, `lh`, `lhu`
  and `sh` the lowest one. Real MIPS raises an address error.
- **`syscall`** changes nothing inside the processor. It raises an output, and
  whatever is around the processor does the work. In the tests that is
  [`tb_program.v`](tb/tb_program.v).
- **Unknown instructions** change nothing but the PC, and the `illegal` output goes
  high.
- **The data memory answers within the cycle.** One instruction per cycle is not
  possible without that. The block RAM of an FPGA answers one cycle later, so the
  data memory has to be made of LUTs there.

Only the PC, the register file and the memories are behavioural. The rest consists
of `assign` statements and module instances.

## Files

| Path | Contents |
|---|---|
| `rtl/mips_core.v` | The processor without its memories |
| `rtl/mips_cpu.v` | The processor with its memories |
| `rtl/control.v` | Control signals and the branch decision |
| `rtl/alu.v` | ALU and its control |
| `rtl/primitives.v` | Adder, extension of immediates, shifter, PC, bytes and halfwords |
| `rtl/memories.v` | Register file, instruction memory, data memory |
| `tools/assemble.py` | Assembler for these 43 instructions |
| `programs/arith.asm` | One instruction class after the other |
| `programs/textanalyze.asm` | The assignment 1 algorithm on words instead of bytes |
| `tb/tb_arith.v` | 35 checks |
| `tb/tb_textanalyze.v` | 30 checks, five counts for each of six lines |
| `tb/tb_program.v` | Runs any program that MARS has translated |
| `tb/against_mars.py` | Same programs on MARS and on this processor |

The proof is in [`../proofs`](../proofs/), with `cpu_spec.v` as the description of
what every instruction has to do.

## Running the tests

`python run_all_tests.py` in the root of the repository runs everything. By hand:

```console
$ python tools/assemble.py programs/arith.asm programs/arith.hex
$ iverilog -g2012 -o tb_arith.vvp rtl/*.v tb/tb_arith.v && vvp tb_arith.vvp

$ python tools/assemble.py programs/textanalyze.asm programs/textanalyze.hex
$ iverilog -g2012 -o tb_text.vvp rtl/*.v tb/tb_textanalyze.v && vvp tb_text.vvp

$ python tb/against_mars.py --mars path/to/Mars4_5.jar --programs 300
```

`iverilog` warns that `$readmemh` did not fill the whole instruction memory. The
programs are shorter than the memory, and the rest is already zero.

A failing check prints the address, the value and the expected value, and the
testbench ends with an error code.

## How the programs are checked

`arith.asm` stores every result in memory, and the comment beside each store says
what it has to be. The branch tests are built so that a wrong decision cannot hide.
A branch that should be taken jumps over an instruction that adds 100, so the
right score is 6 and a wrong one is in the hundreds.

The expected counts for `textanalyze.asm` come from running the assignment 1
program under MARS with the same lines.
