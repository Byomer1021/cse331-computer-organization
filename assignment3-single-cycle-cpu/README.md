# Assignment 3 — Single-cycle MIPS32 processor

A single-cycle processor covering the integer instruction set from the course,
with two self-checking testbenches and a small assembler for writing their
programs.

## Instruction set

| Class | Instructions |
|---|---|
| Arithmetic | `add` `addu` `sub` `subu` `addi` `addiu` |
| Logical | `and` `or` `xor` `nor` `andi` `ori` `xori` |
| Shifts | `sll` `srl` `sra` `sllv` `srlv` `srav` |
| Compare | `slt` `sltu` `slti` `sltiu` |
| Upper | `lui` |
| Branch | `beq` `bne` `bltz` `bgez` `blez` `bgtz` |
| Jump | `j` `jal` `jr` `jalr` |
| Memory | `lw` `sw` |

## Documented choices

- **Reset** — synchronous, **active high**. The PC returns to `0x00000000`.
- **Endianness** — little-endian. Only word accesses exist, so it is visible
  only in how the testbench packs characters into words.
- **Branch delay slot** — **none**. A taken branch or jump redirects the next
  fetch immediately. Real MIPS executes the following instruction first;
  programs written for this CPU must not rely on that, and the assembler never
  inserts or reorders anything.
- **Overflow** — `add`, `addi` and `sub` do **not** trap. MIPS32 specifies they
  should, but there is no exception mechanism here, so they wrap like their
  unsigned forms.
- **Data memory** — asynchronous read, which is what single-cycle execution
  requires. An FPGA block RAM reads synchronously and would force either a second
  cycle or a registered path; that is the one compromise a real BRAM mapping
  would impose. See [`rtl/memories.v`](rtl/memories.v).

Behavioural Verilog appears only where there is state: `pc_reg`, `reg_file`,
`imem` and `dmem`. Everything else is continuous assignments and module
instances.

## Files

| Path | Contents |
|---|---|
| `rtl/mips_cpu.v` | Top level: fetch, decode, execute, memory, write-back, next-PC |
| `rtl/control.v` | Main control and the branch decision |
| `rtl/alu.v` | ALU and ALU control |
| `rtl/primitives.v` | Adder, immediate extender, shifter, PC register |
| `rtl/memories.v` | Register file, instruction memory, data memory |
| `tools/assemble.py` | MIPS assembler for exactly this instruction set |
| `programs/arith.asm` | Directed test, one instruction class at a time |
| `programs/textanalyze.asm` | The assignment 1 algorithm, for this CPU |
| `tb/tb_arith.v` | Checks 28 stored results |
| `tb/tb_textanalyze.v` | Checks 30 counts over six strings |

## Running the tests

```console
$ python tools/assemble.py programs/arith.asm programs/arith.hex
$ python tools/assemble.py programs/textanalyze.asm programs/textanalyze.hex
$ iverilog -g2012 -o tb_arith.vvp rtl/*.v tb/tb_arith.v && vvp tb_arith.vvp
$ iverilog -g2012 -o tb_text.vvp  rtl/*.v tb/tb_textanalyze.v && vvp tb_text.vvp
```

Or from the repository root, `python run_all_tests.py`.

`iverilog` warns that `$readmemh` did not fill the whole instruction memory.
Expected: the programs are shorter than the array, and the rest is already zero.

## Expected outcome

Both testbenches print a per-check line and end with a summary. A passing run
ends:

```
  28 passed, 0 failed
  RESULT: PASS
```

and

```
  30 passed, 0 failed
  RESULT: PASS
```

A failing check prints the address, the value found and the value expected, and
the testbench exits non-zero through `$fatal`, so a failure cannot be mistaken
for a pass by a script.

Each program ends in `halt: j halt`. The testbenches detect that self-loop by
watching the PC stop changing, then read the results out of data memory; if the
loop is never reached within the cycle budget, they report a timeout rather than
checking stale memory.

## How the programs are checked

`arith.asm` stores every result to data memory from `0x100` upwards, and the
expected values are in the comments beside each instruction that produces them.
Branch tests are arranged so a wrong decision is loud: each branch that should be
taken skips an `addi $s4, $s4, 100`, so a score anywhere near 6 means every
branch went the right way and a score in the hundreds names the failure.

`textanalyze.asm` is checked against the MARS version of the same algorithm.
Every expected count in `tb/tb_textanalyze.v` came from running
`assignment1-text-analyzer/text_analyzer.asm` on the same string — including one
row where the two implementations agreed and the number written by hand in the
testbench was the thing that was wrong.
