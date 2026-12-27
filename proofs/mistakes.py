"""Plant mistakes in the designs and see who notices.

    python proofs/mistakes.py --tools path/to/bin --mars path/to/Mars4_5.jar
    python proofs/mistakes.py --tests-from b154b56      # an older commit's tests

A check that never fails says nothing. Every mistake below is one a person
could make, changes a line or two, and leaves a design that still compiles.
Each is tried against

    tests    the testbenches of its assignment
    random   20 random programs that MARS has executed too (processor only)
    proof    prove.py

The proof has to find all of them, otherwise this script fails. None of the
three may complain about the design as it is, which is tried first.
"""

import argparse
import json
import pathlib
import shutil
import subprocess
import sys
import tempfile

import prove

ROOT = prove.ROOT
A2 = ROOT / "assignment2-datapath"
A3 = ROOT / "assignment3-single-cycle-cpu"
A4 = ROOT / "assignment4-sequential-multiplier"
sys.path.insert(0, str(A3 / "tb"))
import against_mars  # noqa: E402

RANDOM = 20

# design, what is wrong, file, [(text, replacement), ...]
MISTAKES = [
    ("datapath", "slt looks only at the sign of a - b", "slt32.v",
     [("xor u_less (less, diff[31], overflow);", "buf u_less (less, diff[31]);")]),
    ("datapath", "slt misses one of the two overflows", "slt32.v",
     [("or  u_ovf  (overflow, ovf_pos, ovf_neg);", "buf u_ovf  (overflow, ovf_pos);")]),
    ("datapath", "andi, ori and xori extend the sign", "control_unit.v",
     [("not u_immsgn(imm_signed, is_bitwise);", "buf u_immsgn(imm_signed, 1'b1);")]),
    ("datapath", "an unknown R-type instruction writes a register", "mips_single_cycle_datapath.v",
     [("and u_we(write_enable, reg_write, alu_known);", "buf u_we(write_enable, reg_write);")]),
    ("datapath", "the carry stops after bit 23", "adder_32bit.v",
     [(".cin (carry[i]),", ".cin (i == 24 ? 1'b0 : carry[i]),")]),
    ("datapath", "writing $0 changes it", "register_file.v",
     [("(read_reg1 == 5'd0) ? 32'd0 : registers[read_reg1]", "registers[read_reg1]"),
      ("reg_write && write_reg != 5'd0", "reg_write")]),

    ("processor", "slt looks only at the sign of a - b", "alu.v",
     [("($signed(a) < $signed(b))", "diff[31]")]),
    ("processor", "sltu ignores the top bit", "alu.v",
     [("(a < b)", "(a[30:0] < b[30:0])")]),
    ("processor", "sltiu fills with zeros", "control.v",
     [("op == OP_ORI || op == OP_XORI);\n\n    assign shamt_sel",
       "op == OP_ORI || op == OP_XORI || op == OP_SLTIU);\n\n    assign shamt_sel")]),
    ("processor", "xori extends the sign", "control.v",
     [("~(op == OP_ANDI || op == OP_ORI || op == OP_XORI)", "~(op == OP_ANDI || op == OP_ORI)")]),
    ("processor", "sra fills with zeros", "primitives.v",
     [("a_signed >>> shamt;", "a_signed >> shamt;")]),
    ("processor", "sllv, srlv and srav use four bits of the amount", "mips_core.v",
     [("shamt_sel ? rs_data[4:0]", "shamt_sel ? {1'b0, rs_data[3:0]}")]),
    ("processor", "lui leaves the immediate in the lower half", "alu.v",
     [("{b[15:0], 16'b0}", "{b[15:0], b[15:0]}")]),
    ("processor", "blez does not jump on zero", "control.v",
     [("(rs_neg | rs_zero)", "rs_neg")]),
    ("processor", "bgtz jumps on zero", "control.v",
     [("(~rs_neg & ~rs_zero)", "~rs_neg")]),
    ("processor", "bgez does not jump on zero", "control.v",
     [("? ~rs_neg                // bgez", "? (~rs_neg & ~rs_zero)   // bgez")]),
    ("processor", "a branch does not know the way back", "mips_core.v",
     [(".b({imm_ext[29:0], 2'b00})", ".b({14'b0, imm, 2'b00})")]),
    ("processor", "jalr always writes $31", "control.v",
     [("assign reg_dst = (op == OP_JAL) ?", "assign reg_dst = link ?")]),
    ("processor", "a jump forgets the top four bits of the address", "mips_core.v",
     [("{pc_plus4[31:28], target, 2'b00}", "{4'b0000, target, 2'b00}")]),
    ("processor", "a jump takes them from pc instead of pc + 4", "mips_core.v",
     [("{pc_plus4[31:28], target, 2'b00}", "{pc[31:28], target, 2'b00}")]),
    ("processor", "lbu and lhu extend the sign", "primitives.v",
     [("fill  = ~zero_fill & (", "fill  = (")]),
    ("processor", "lb looks at the sign of the halfword", "primitives.v",
     [("(size == 2'b00) ? octet[7] : half[15]", "half[15]")]),
    ("processor", "sh always writes the lower half", "primitives.v",
     [("(offset[1] ? 4'b1100 : 4'b0011)", "4'b0011")]),
    ("processor", "sb puts the byte only in the lowest place", "primitives.v",
     [("{4{data[7:0]}}", "data")]),
    ("processor", "writing $0 changes it", "memories.v",
     [("(ra1 == 5'd0) ? 32'd0 : regs[ra1]", "regs[ra1]"), ("we && wa != 5'd0", "we")]),
    ("processor", "an unknown R-type instruction writes a register", "control.v",
     [("assign reg_write = is_alu_r ||", "assign reg_write = (is_rtype && !is_jr && !syscall) ||")]),
    ("processor", "an unknown branch jumps like beq", "control.v",
     [("(op == OP_REGIMM) && (rt == 5'd0 || rt == 5'd1)", "(op == OP_REGIMM)")]),

    ("multiplier", "the carry of the addition is lost", "mul_datapath.v",
     [("{1'b0, product[2*N-1:N]} +\n                             {1'b0, (add_enable ? addend : {N{1'b0}})};",
       "{1'b0, product[2*N-1:N] +\n                             (add_enable ? addend : {N{1'b0}})};")]),
    ("multiplier", "one round too many", "mul_datapath.v",
     [("N[CW-1:0] - 1'b1", "N[CW-1:0]")]),
    ("multiplier", "the operands are read a cycle late", "mul_control.v",
     [("ld_operands = start;\n                clr_product = start;", ""),
      ("            LOAD: begin\n", "            LOAD: begin\n                ld_operands = 1'b1;\n"
                                     "                clr_product = 1'b1;\n")]),
    ("multiplier", "start is also accepted with done", "mul_control.v",
     [("DONE:            next_state = IDLE;", "DONE: next_state = start ? LOAD : IDLE;")]),
    ("multiplier", "a reset is ignored while it works", "mul_control.v",
     [("if (rst)\n            state <= IDLE;", "if (rst && state != RUN)\n            state <= IDLE;")]),
]


def plant(design, file, changes, folder):
    """A copy of the design with the mistake in it."""
    folder.mkdir()
    for source in prove.PROOFS[design]["design"].glob("*.v"):
        text = source.read_text(encoding="utf-8")
        for old, new in changes if source.name == file else ():
            if text.count(old) != 1:
                sys.exit(f"{file} has {text.count(old)} places like this, expected one:\n{old}")
            text = text.replace(old, new)
        (folder / source.name).write_text(text, encoding="utf-8")


def testbenches(design, commit, folder):
    """[(files, folder to run in)] of the tests of one assignment."""
    names = {"datapath": ["assignment2-datapath/testbench.v"],
             "processor": ["assignment3-single-cycle-cpu/tb/tb_arith.v",
                           "assignment3-single-cycle-cpu/tb/tb_textanalyze.v"],
             "multiplier": ["assignment4-sequential-multiplier/tb/tb_seq_multiplier.v",
                            "assignment4-sequential-multiplier/tb/tb_every_pair.v"]}[design]
    out = []
    for name in names:
        path = ROOT / name
        if commit:
            old = subprocess.run(["git", "show", f"{commit}:{name}"], cwd=ROOT, capture_output=True)
            if old.returncode:
                continue                                    # that commit had no such test
            path = folder / f"{design}_{pathlib.Path(name).name}"
            path.write_bytes(old.stdout)
        out.append(path)
    return out


def tests_notice(design, folder, benches, env):
    """True if a testbench of the assignment fails."""
    skip = {"testbench.v"} if design == "datapath" else set()
    sources = [f for f in sorted(folder.glob("*.v")) if f.name not in skip]
    for bench in benches:
        image = folder / "test.vvp"
        subprocess.run([prove.tool("iverilog", env), "-g2012", "-o", image, *sources, bench], check=True, env=env)
        run = subprocess.run([prove.tool("vvp", env), image], cwd=A3, env=env, capture_output=True, text=True)
        if run.returncode or "RESULT: PASS" not in run.stdout:
            return True
    return False


def random_notice(mars, folder, answers):
    """True if one of the random programs ends in another state."""
    machines = against_mars.Machines(None, mars.env, mars.folder, folder, "planted.vvp")
    for number, want in answers.items():
        try:
            got, _ = against_mars.ask_processor(machines, number, "+limit=100000")
        except RuntimeError:                                # it did not even come to an end
            return True
        if got != want:
            return True
    return False


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--tools", help="folder with yosys, iverilog and the solvers")
    ap.add_argument("--mars", type=pathlib.Path, help="Mars4_5.jar, for the column of random programs")
    ap.add_argument("--tests-from", metavar="COMMIT", help="use the testbenches of this commit")
    ap.add_argument("--only", metavar="TEXT", default="", help="only mistakes with this in their name")
    ap.add_argument("--json", type=pathlib.Path, help="write who noticed what to this file")
    args = ap.parse_args()
    env = prove.tool_env(args.tools)

    for asm in ("arith", "textanalyze"):
        subprocess.run([sys.executable, "tools/assemble.py", f"programs/{asm}.asm", f"programs/{asm}.hex"],
                       cwd=A3, check=True, capture_output=True)

    found = {"tests": [], "random": [], "proof": []}
    rows = []
    with tempfile.TemporaryDirectory(dir=prove.HERE, prefix="planted", ignore_cleanup_errors=True) as tmp:
        tmp = pathlib.Path(tmp)
        answers, mars = {}, None
        if args.mars:
            mars = against_mars.Machines(args.mars.resolve(), env, tmp)
            answers = {n: against_mars.ask_mars(mars, n) for n in range(RANDOM)}
        benches = {d: testbenches(d, args.tests_from, tmp) for d in prove.PROOFS}

        for design in prove.PROOFS:
            folder = tmp / design
            plant(design, None, [], folder)
            if (tests_notice(design, folder, benches[design], env)
                    or mars and design == "processor" and random_notice(mars, folder, answers)
                    or prove.prove(design, env, folder)):
                sys.exit(f"the {design} fails a check without any mistake planted")

        print(f"  {'':<12}{'':<54}{'tests':>7}{'random':>8}{'proof':>7}")
        for number, (design, what, file, changes) in enumerate(MISTAKES):
            if args.only not in what:
                continue
            folder = tmp / f"planted{number}"
            plant(design, file, changes, folder)
            seen = {"tests": tests_notice(design, folder, benches[design], env),
                    "random": random_notice(mars, folder, answers) if mars and design == "processor" else None,
                    "proof": prove.prove(design, env, folder) is not None}
            for how, yes in seen.items():
                if yes is not None:
                    found[how].append(yes)
            rows.append({"design": design, "mistake": what, **seen})
            marks = {True: "yes", False: "NO", None: ""}
            print(f"  {design:<12}{what:<54}{marks[seen['tests']]:>7}{marks[seen['random']]:>8}"
                  f"{marks[seen['proof']]:>7}", flush=True)
            shutil.rmtree(folder, ignore_errors=True)

    print(f"  {'noticed':<66}" + "".join(
        f"{f'{sum(v)}/{len(v)}' if v else '':>{w}}" for v, w in zip(found.values(), (7, 8, 7))))
    if args.json:
        args.json.write_text(json.dumps(rows, indent=1) + "\n", encoding="utf-8")
    return 0 if all(found["proof"]) else 1


if __name__ == "__main__":
    sys.exit(main())
