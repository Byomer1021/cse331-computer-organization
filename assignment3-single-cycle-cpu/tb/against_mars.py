"""Run the same programs on this processor and on MARS, compare everything.

    python tb/against_mars.py --mars path/to/Mars4_5.jar --tools path/to/bin
    python tb/against_mars.py --programs 1000

MARS is the simulator the course uses. It was written by other people, so it
is a second opinion on what each instruction is supposed to do. Two parts:

  1. The assignment 1 program, word for word as MARS assembles it. Both get
     the same lines of text, including ones that are longer than its buffer,
     and what appears on the screen has to be identical.

  2. Random programs. Each one starts with random registers and random data,
     then mixes every instruction this processor has, with loops, calls and
     branches both taken and not taken. At the end all 31 registers, the
     whole data memory and the number of executed instructions have to agree.

One difference is avoided on purpose: MARS stops when add, addi or sub
overflows, this processor does not. The operands of those three are halved
first.
"""

import argparse
import concurrent.futures
import os
import pathlib
import random
import re
import shutil
import string
import subprocess
import sys
import tempfile
from collections import Counter

HERE = pathlib.Path(__file__).resolve().parent
A3 = HERE.parent
TEXT_ANALYZER = A3.parent / "assignment1-text-analyzer" / "text_analyzer.asm"

DATA = 0x2000                       # .data in MARS's compact layout
WORDS = 1024
ROOM = 1024                         # instructions that fit before the data


# ---------------------------------------------------------------------
#  Random programs
# ---------------------------------------------------------------------

R_TYPE = ["add", "addu", "sub", "subu", "and", "or", "xor", "nor", "slt", "sltu"]
SHIFT = ["sll", "srl", "sra"]
SHIFT_V = ["sllv", "srlv", "srav"]
IMMEDIATE = ["addi", "addiu", "slti", "sltiu", "andi", "ori", "xori"]
LOAD = {"lw": 4, "lh": 2, "lhu": 2, "lb": 1, "lbu": 1}
STORE = {"sw": 4, "sh": 2, "sb": 1}
BRANCH_2 = ["beq", "bne"]
BRANCH_1 = ["blez", "bgtz", "bltz", "bgez"]

# $26 holds addresses, $27 jump targets and $30 loop counters, so the random
# part must not write them. $31 belongs to jal and jalr.
FREE = list(range(1, 26))


class Program:
    """A list of instructions, one word each. Labels are already numbers."""

    def __init__(self, seed):
        self.rnd = random.Random(seed)
        self.code = []              # strings, or functions of the final layout
        self.calls = []             # places that need the address of a subroutine
        self.data = [self.rnd.getrandbits(32) for _ in range(WORDS)]

        for r in FREE:
            self.load_constant(r, self.interesting())
        while len(self.code) < 640:
            self.rnd.choice([self.alu, self.alu, self.memory, self.memory, self.skip, self.skip,
                             self.loop, self.call, self.jump])()
        self.emit("addi $2, $0, 10")
        self.emit("syscall")
        self.subroutines()

    # -- small helpers -------------------------------------------------
    def emit(self, line):
        self.code.append(line)

    def interesting(self):
        """Random bits, but the values where things go wrong come up often."""
        return self.rnd.choice([
            self.rnd.getrandbits(32), self.rnd.getrandbits(32), self.rnd.getrandbits(5),
            0, 1, 0xFFFFFFFF, 0x7FFFFFFF, 0x80000000, 0x80000001, 0x0000FFFF, 0xFFFF8000])

    def load_constant(self, r, value):
        self.emit(f"lui ${r}, {value >> 16}")
        self.emit(f"ori ${r}, ${r}, {value & 0xFFFF}")

    def src(self):
        return self.rnd.choice(FREE + [0, 28, 29, 31])

    def dst(self):
        return self.rnd.choice(FREE + [0])          # writing $0 has to change nothing

    def halve(self, *regs):
        for r in regs:
            if r in FREE:
                self.emit(f"sra ${r}, ${r}, 1")

    # -- one step of straight code -------------------------------------
    def alu(self):
        kind = self.rnd.randrange(4)
        if kind == 0:
            op, d, s, t = self.rnd.choice(R_TYPE), self.dst(), self.src(), self.src()
            if op in ("add", "sub"):
                self.halve(s, t)
            self.emit(f"{op} ${d}, ${s}, ${t}")
        elif kind == 1:
            op, d, s = self.rnd.choice(IMMEDIATE), self.dst(), self.src()
            signed = op in ("addi", "addiu", "slti", "sltiu")
            value = self.rnd.choice([self.rnd.getrandbits(16), 0, 1, 0x7FFF, 0x8000, 0xFFFF])
            if op == "addi":
                self.halve(s)
            self.emit(f"{op} ${d}, ${s}, {value - 0x10000 if signed and value > 0x7FFF else value}")
        elif kind == 2:
            self.emit(f"{self.rnd.choice(SHIFT)} ${self.dst()}, ${self.src()}, {self.rnd.randrange(32)}")
        else:
            self.emit(f"{self.rnd.choice(SHIFT_V)} ${self.dst()}, ${self.src()}, ${self.src()}")
            if self.rnd.random() < 0.2:
                self.emit(f"lui ${self.dst()}, {self.rnd.getrandbits(16)}")

    def memory(self):
        op = self.rnd.choice([*LOAD, *STORE])
        size = {**LOAD, **STORE}[op]
        self.emit(f"andi $26, ${self.src()}, {0x7FF & -size}")
        self.emit(f"addi $26, $26, {DATA + 0x400}")
        offset = self.rnd.randrange(-0x400, 0x400, size)
        self.emit(f"{op} ${self.dst() if op in LOAD else self.src()}, {offset}($26)")

    def body(self, least, most):
        for _ in range(self.rnd.randint(least, most)):
            self.rnd.choice([self.alu, self.memory])()

    # -- control -------------------------------------------------------
    def around(self, make):
        """A jump or branch over a few instructions. `make` gets the target."""
        here = len(self.code)
        self.emit(None)
        self.body(1, 3)
        self.code[here] = make(len(self.code))

    def skip(self):
        if self.rnd.random() < 0.5:
            op, s = self.rnd.choice(BRANCH_2), self.src()
            t = s if self.rnd.random() < 0.4 else self.src()        # equal often enough
            self.around(lambda target: f"{op} ${s}, ${t}, L{target}")
        else:
            op, s = self.rnd.choice(BRANCH_1), self.src()
            self.around(lambda target: f"{op} ${s}, L{target}")

    def jump(self):
        self.around(lambda target: f"j L{target}")

    def loop(self):
        times, op = self.rnd.randint(2, 8), self.rnd.choice(["bgtz", "bne", "bgez", "blez", "bltz"])
        start = -times if op in ("blez", "bltz") else times         # up to zero or down to it
        self.emit(f"addi $30, $0, {start}")
        top = len(self.code)
        self.body(1, 5)
        self.emit(f"addi $30, $30, {1 if start < 0 else -1}")
        self.emit(f"bne $30, $0, L{top}" if op == "bne" else f"{op} $30, L{top}")

    def call(self):
        which = self.rnd.randrange(4)
        if self.rnd.random() < 0.5:
            self.calls.append((len(self.code), which, "jal"))
            self.emit(None)
        else:
            self.calls.append((len(self.code), which, "address"))
            self.emit(None)
            self.emit(f"jalr ${self.rnd.choice([31, 31, 25])}, $27")
            if self.code[-1].startswith("jalr $25"):                # returns through $31
                self.code[-1] = "jalr $31, $27"

    def subroutines(self):
        start = {}
        for which in range(4):
            start[which] = len(self.code)
            self.body(2, 6)
            self.emit("jr $31")
        for place, which, how in self.calls:
            self.code[place] = (f"jal L{start[which]}" if how == "jal"
                                else f"addi $27, $0, {4 * start[which]}")

    def text(self):
        lines = [".data"]
        for i in range(0, WORDS, 8):
            lines.append(".word " + ", ".join(f"0x{w:08x}" for w in self.data[i:i + 8]))
        lines += [".text"] + [f"L{i}: {line}" for i, line in enumerate(self.code)]
        return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------
#  Which instruction is a word? Only for counting what was executed.
# ---------------------------------------------------------------------

FUNCT = {0x20: "add", 0x21: "addu", 0x22: "sub", 0x23: "subu", 0x24: "and", 0x25: "or",
         0x26: "xor", 0x27: "nor", 0x2A: "slt", 0x2B: "sltu", 0x00: "sll", 0x02: "srl",
         0x03: "sra", 0x04: "sllv", 0x06: "srlv", 0x07: "srav", 0x08: "jr", 0x09: "jalr",
         0x0C: "syscall"}
OPCODE = {0x02: "j", 0x03: "jal", 0x04: "beq", 0x05: "bne", 0x06: "blez", 0x07: "bgtz",
          0x08: "addi", 0x09: "addiu", 0x0A: "slti", 0x0B: "sltiu", 0x0C: "andi", 0x0D: "ori",
          0x0E: "xori", 0x0F: "lui", 0x20: "lb", 0x21: "lh", 0x23: "lw", 0x24: "lbu",
          0x25: "lhu", 0x28: "sb", 0x29: "sh", 0x2B: "sw"}
ALL = sorted({*FUNCT.values(), *OPCODE.values(), "bltz", "bgez"})


def name_of(word):
    if word >> 26 == 0:
        return FUNCT[word & 0x3F]
    if word >> 26 == 1:
        return {0: "bltz", 1: "bgez"}[word >> 16 & 0x1F]
    return OPCODE[word >> 26]


# ---------------------------------------------------------------------
#  The two machines
# ---------------------------------------------------------------------

# The first time Java runs for a user on Linux it reports on stderr that it
# made a folder for settings. That is not an error of MARS.
JAVA_NOTE = re.compile(r"^.* java\.util\.prefs\..*\r?\n(INFO|WARNING): .*$", re.M)


class Machines:
    """MARS on one side, the processor in `rtl` on the other."""

    def __init__(self, mars, env, folder, rtl=A3 / "rtl", image="program.vvp"):
        self.mars, self.env, self.folder = mars, env, pathlib.Path(folder)
        self.vvp = shutil.which("vvp", path=env["PATH"])
        compiler = shutil.which("iverilog", path=env["PATH"])
        if not self.vvp or not compiler:
            sys.exit("iverilog and vvp not found, pass --tools path/to/bin")
        self.image = self.folder / image
        sources = [*sorted(pathlib.Path(rtl).glob("*.v")), HERE / "tb_program.v"]
        subprocess.run([compiler, "-g2012", "-o", self.image, *sources], check=True, env=env)

    def on_mars(self, asm, *options, feed=""):
        """Run under MARS. Returns the bytes it printed."""
        run = subprocess.run(
            ["java", "-jar", str(self.mars), "nc", "mc", "CompactTextAtZero", *options],
            cwd=self.folder, input=feed.encode("ascii"), capture_output=True, timeout=300)
        errors = JAVA_NOTE.sub("", run.stderr.decode(errors="replace")).strip()
        if b"Processing terminated due to errors." in run.stdout:   # it does not use stderr for these
            errors = run.stdout.decode(errors="replace").strip()
        if errors:
            raise RuntimeError(f"MARS on {asm}: {errors[:500]}")
        return run.stdout

    def on_cpu(self, name, *extra):
        """Run on the processor. Returns the number of instructions."""
        run = subprocess.run(
            [self.vvp, str(self.image), f"+text={name}.text.hex", f"+data={name}.data.hex", *extra],
            cwd=self.folder, env=self.env, capture_output=True, text=True, timeout=300)
        count = re.search(r"^(\d+) instructions", run.stdout, re.M)
        if run.returncode or not count:
            raise RuntimeError(f"{name} on the processor: {run.stdout[-500:]}{run.stderr[-500:]}")
        return int(count.group(1))


def compare_text_analyzer(machines):
    """The assignment 1 program on both, one long session."""
    rnd = random.Random(331)
    visible = string.ascii_letters + string.digits + string.punctuation + "    \t"
    lines = ["Hello World 123", "aeiou", "bcdfg", "12345", "   ", "MIPS Assembly 2025!", "a",
             "Tab\tand punctuation: ,.;", "@[`{ edges of the alphabet AZaz /:"]
    lines += ["".join(rnd.choice(visible) for _ in range(rnd.randint(1, 120))) for _ in range(150)]
    lines += ["".join(rnd.choice(visible) for _ in range(n)) for n in (498, 499, 500, 501, 502, 900)]
    feed = "\n".join(lines) + "\n\n"

    shutil.copy(TEXT_ANALYZER, machines.folder / "text.asm")
    machines.on_mars("text", "a", "dump", ".text", "HexText", "text.text.hex",
                     "dump", ".data", "HexText", "text.data.hex", "text.asm")
    # MARS ends its output with an empty line of its own.
    want = machines.on_mars("text", "text.asm", feed=feed).removesuffix(os.linesep.encode())
    (machines.folder / "text.in").write_bytes(feed.encode("ascii"))
    steps = machines.on_cpu("text", "+in=text.in", "+out=text.out")
    got = (machines.folder / "text.out").read_bytes()
    return want == got, len(lines), len(got), steps


def ask_mars(machines, number):
    """Random program `number` under MARS: what every register and word ends up as."""
    name, program = f"r{number}", Program(number)
    folder = machines.folder
    if len(program.code) > ROOM:
        raise RuntimeError(f"program {number} has {len(program.code)} instructions")
    (folder / f"{name}.asm").write_text(program.text(), encoding="ascii")
    (folder / f"{name}.data.hex").write_text("".join(f"{w:08x}\n" for w in program.data), encoding="ascii")
    out = machines.on_mars(
        name, "np", "ic", "dump", ".text", "HexText", f"{name}.text.hex", f"{name}.asm",
        *(f"${r}" for r in range(1, 32)), f"0x{DATA:x}-0x{DATA + 4 * WORDS - 4:x}").decode("ascii")
    if len((folder / f"{name}.text.hex").read_text().split()) != len(program.code):
        raise RuntimeError(f"MARS did not translate program {number} one to one")

    want = {f"${r}": int(v, 16) for r, v in re.findall(r"^\$(\d+)\t0x([0-9a-f]{8})", out, re.M)}
    for start, row in re.findall(r"^Mem\[0x([0-9a-f]+)\]\t(.*)$", out, re.M):
        for i, value in enumerate(row.split()):
            want[f"{int(start, 16) + 4 * i:08x}"] = int(value, 16)
    if len(want) != 31 + WORDS:
        raise RuntimeError(f"program {number}: MARS printed {len(want)} values\n{out[:300]}")
    # MARS prints the count alone on a line, before the registers. It leaves
    # out the syscall that ends the program.
    want["instructions"] = int(re.search(r"^(\d+)\s*$", out, re.M).group(1)) + 1
    return want


def ask_processor(machines, number, *extra):
    """The same program on the processor, and which instructions it executed."""
    name = f"r{number}"
    state, trace = (machines.folder / f"{machines.image.stem}_{name}.{kind}" for kind in ("state", "trace"))
    steps = machines.on_cpu(name, f"+state={state.name}", f"+trace={trace.name}", *extra)
    got = {k: int(v, 16) for k, v in (line.split() for line in state.read_text().splitlines())}
    got["instructions"] = steps
    kinds = Counter(name_of(int(w, 16)) for w in trace.read_text().split())
    state.unlink()
    trace.unlink()
    return got, kinds


def compare_random(machines, number):
    """One random program on both. Returns (differences, steps, executed kinds)."""
    want = ask_mars(machines, number)
    got, kinds = ask_processor(machines, number)
    different = [f"{k}: MARS {want[k]:08x}, processor {got[k]:08x}" for k in want if want[k] != got[k]]
    for left in machines.folder.glob(f"r{number}.*"):
        left.unlink()
    return different, got["instructions"], kinds


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--mars", type=pathlib.Path, default=A3.parent / "Mars4_5.jar")
    ap.add_argument("--tools", help="folder with iverilog and vvp")
    ap.add_argument("--programs", type=int, default=100)
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2))
    args = ap.parse_args()
    if not args.mars.is_file():
        sys.exit("Mars4_5.jar not found, pass --mars path/to/Mars4_5.jar")

    env = dict(os.environ)
    if args.tools:                                  # on Windows the DLLs are in lib
        bindir = pathlib.Path(args.tools).resolve()
        env["PATH"] = os.pathsep.join([str(bindir), str(bindir.parent / "lib"), env.get("PATH", "")])

    failed = 0
    with tempfile.TemporaryDirectory() as folder:
        machines = Machines(args.mars.resolve(), env, folder)

        same, lines, size, steps = compare_text_analyzer(machines)
        print(f"  {'pass' if same else 'FAIL'}  the assignment 1 program: {lines} lines of text, "
              f"{size} characters on the screen, {steps} instructions")
        failed += not same

        total, kinds, wrong = 0, Counter(), 0
        with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
            jobs = [pool.submit(compare_random, machines, n) for n in range(args.programs)]
            for number, job in enumerate(jobs):
                different, steps, mine = job.result()
                total, kinds = total + steps, kinds + mine
                if different:
                    wrong += 1
                    if wrong <= 5:
                        print(f"  FAIL  random program {number}: " + ", ".join(different[:4]))
        rare = min(set(ALL) - {"syscall"}, key=lambda k: (kinds[k], k))        # that one is in part 1
        print(f"  {'FAIL' if wrong else 'pass'}  random programs: {args.programs - wrong} of {args.programs} "
              f"agree in every register and every word of memory, {total} instructions executed")
        print(f"        least used instruction: {rare}, {kinds[rare]} times")
        failed += bool(wrong) + (args.programs >= 100 and kinds[rare] == 0)

    print("RESULT: " + ("FAIL" if failed else "PASS"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
