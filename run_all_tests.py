"""Run every test and every proof in this repository.

    python run_all_tests.py
    python run_all_tests.py --mars path/to/Mars4_5.jar --tools path/to/bin

None of the tools is redistributed here:

  * Icarus Verilog (iverilog and vvp) for the testbenches of assignments 2,
    3 and 4. The OSS CAD Suite ships both and needs no installation; point
    --tools at its bin directory.
  * Yosys, ABC and Bitwuzla for the proofs. They are in the OSS CAD Suite
    too. Without them the proofs are skipped.
  * MARS 4.5 (Mars4_5.jar) for assignment 1 and for the comparison of the
    processor with MARS. Any Java 17 runtime works. Without it both are
    skipped.

Tools on PATH are found without the options.

Exit status is 0 only when nothing failed. With --all, a skipped part counts
as a failure.
"""

import argparse
import os
import pathlib
import re
import shutil
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent

A1 = ROOT / "assignment1-text-analyzer"
A2 = ROOT / "assignment2-datapath"
A3 = ROOT / "assignment3-single-cycle-cpu"
A4 = ROOT / "assignment4-sequential-multiplier"


def find_tool(name, explicit_dir, extra_names=()):
    """Locate an executable, preferring an explicitly given directory."""
    candidates = []
    if explicit_dir:
        d = pathlib.Path(explicit_dir)
        candidates += [d / name, d / (name + ".exe")]
    found = shutil.which(name)
    if found:
        candidates.append(pathlib.Path(found))
    for extra in extra_names:
        found = shutil.which(extra)
        if found:
            candidates.append(pathlib.Path(found))
    for c in candidates:
        if c.exists():
            return c
    return None


def find_mars(explicit):
    if explicit:
        p = pathlib.Path(explicit)
        if p.is_file():
            return p
        sys.exit(f"no such file: {p}")
    for c in [ROOT / "Mars4_5.jar", A1 / "Mars4_5.jar",
              pathlib.Path("Mars4_5.jar")]:
        if c.is_file():
            return c
    return None


# How each part says what it looked at. The summary repeats these numbers, so
# that nobody has to count by hand.
AMOUNTS = [
    (r"^\s*(\d+) passed, \d+ failed$", "checks"),
    (r"^all (\d+) cases passed", "lines of text"),
    (r"^\s*(\d+) pairs of 8-bit operands", "pairs of operands"),
    (r"random programs: (\d+) of", "random programs"),
]


def amount(text):
    for pattern, unit in AMOUNTS:
        found = re.findall(pattern, text, re.M)
        if found:
            return f"{int(found[-1]):,} {unit}"
    proofs = len(re.findall(r"^\s*proven ", text, re.M))
    return f"{proofs} proofs" if proofs else ""


class Runner:
    def __init__(self, iverilog, vvp, env):
        self.iverilog = iverilog
        self.vvp = vvp
        self.env = env
        self.results = []

    def verilog(self, label, cwd, sources, out):
        """Compile `sources` and run the result; PASS on exit status 0."""
        print(f"\n{'=' * 66}\n  {label}\n{'=' * 66}")
        comp = subprocess.run(
            [str(self.iverilog), "-g2012", "-o", out] + sources,
            cwd=cwd, capture_output=True, text=True, env=self.env)
        if comp.returncode != 0:
            print(comp.stdout)
            print(comp.stderr, file=sys.stderr)
            self.results.append((label, False, "compile failed"))
            return
        if comp.stderr.strip():
            # iverilog warns about $readmemh not filling the whole array,
            # which is expected: the programs are shorter than the memory.
            for line in comp.stderr.strip().splitlines():
                print(f"  (compiler) {line}")

        run = subprocess.run([str(self.vvp), out], cwd=cwd,
                             capture_output=True, text=True, env=self.env)
        text = run.stdout
        for line in text.splitlines():
            if "Not enough words in the file" in line:
                continue
            print(line)
        if run.stderr.strip():
            for line in run.stderr.strip().splitlines():
                if "Not enough words in the file" in line:
                    continue
                print(line, file=sys.stderr)
        ok = run.returncode == 0 and "RESULT: PASS" in text
        self.results.append((label, ok, amount(text) if ok else "testbench failed"))

    def command(self, label, cwd, argv):
        print(f"\n{'=' * 66}\n  {label}\n{'=' * 66}")
        r = subprocess.run(argv, cwd=cwd, env=self.env, stdout=subprocess.PIPE,
                           text=True, encoding="utf-8", errors="replace")
        print(r.stdout, end="", flush=True)
        ok = r.returncode == 0
        self.results.append((label, ok, amount(r.stdout) if ok else "failed"))

    def skip(self, label, missing):
        print(f"\n  SKIPPED {label}: {missing} not found")
        self.results.append((label, None, f"skipped, {missing} not found"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mars", help="path to Mars4_5.jar")
    ap.add_argument("--tools", "--iverilog", metavar="BIN",
                    help="directory holding iverilog, vvp and yosys")
    ap.add_argument("--all", action="store_true", help="fail if a part has to be skipped")
    args = ap.parse_args()

    iverilog = find_tool("iverilog", args.tools)
    vvp = find_tool("vvp", args.tools)
    yosys = find_tool("yosys", args.tools)
    mars = find_mars(args.mars)

    env = dict(os.environ)
    if args.tools:
        # On Windows, vvp and its VPI modules load their DLLs through
        # PATH. Both the bin directory and the lib directory beside it
        # have to be there: missing lib shows up as
        #   "Failed to open .../system.vpi ... module could not be found"
        # which reads like a missing file rather than a missing DLL.
        bindir = pathlib.Path(args.tools).resolve()
        libdir = bindir.parent / "lib"
        prefix = os.pathsep.join(str(p) for p in (bindir, libdir) if p.exists())
        env["PATH"] = prefix + os.pathsep + env.get("PATH", "")

    if not iverilog or not vvp:
        sys.exit("iverilog/vvp not found; pass --tools path/to/bin")

    r = Runner(iverilog, vvp, env)

    # ---- assignment 1: MIPS assembly under MARS ----------------------
    label = "Assignment 1 -- text analyzer (MARS)"
    if mars:
        mars = mars.resolve()
        r.command(label, A1, [sys.executable, "run_tests.py", "--mars", str(mars)])
    else:
        r.skip(label, "Mars4_5.jar")

    # ---- assignment 2: structural datapath ---------------------------
    a2_sources = sorted(p.name for p in A2.glob("*.v"))
    r.verilog("Assignment 2 -- structural single-cycle datapath",
              A2, a2_sources, "tb_datapath.vvp")

    # ---- assignment 3: full CPU --------------------------------------
    for asm in ("arith", "textanalyze"):
        subprocess.run([sys.executable, "tools/assemble.py",
                        f"programs/{asm}.asm", f"programs/{asm}.hex"],
                       cwd=A3, check=True, env=env)

    a3_rtl = sorted(str(pathlib.Path("rtl") / p.name) for p in (A3 / "rtl").glob("*.v"))
    r.verilog("Assignment 3 -- CPU, one instruction class at a time",
              A3, a3_rtl + ["tb/tb_arith.v"], "tb_arith.vvp")
    r.verilog("Assignment 3 -- the assignment 1 algorithm, on this CPU",
              A3, a3_rtl + ["tb/tb_textanalyze.v"], "tb_text.vvp")
    label = "Assignment 3 -- the same programs here and on MARS"
    if mars:
        r.command(label, A3, [sys.executable, "tb/against_mars.py", "--mars", str(mars)])
    else:
        r.skip(label, "Mars4_5.jar")

    # ---- assignment 4: sequential multiplier --------------------------
    a4_rtl = sorted(str(pathlib.Path("rtl") / p.name) for p in (A4 / "rtl").glob("*.v"))
    r.verilog("Assignment 4 -- sequential multiplier",
              A4, a4_rtl + ["tb/tb_seq_multiplier.v"], "tb_mul.vvp")
    r.verilog("Assignment 4 -- every pair of 8-bit operands",
              A4, a4_rtl + ["tb/tb_every_pair.v"], "tb_every.vvp")

    # ---- proofs ---------------------------------------------------------
    label = "Assignments 2, 3 and 4 -- proofs"
    if yosys:
        r.command(label, ROOT, [sys.executable, "proofs/prove.py"])
    else:
        r.skip(label, "yosys")

    # ---- summary --------------------------------------------------------
    print(f"\n{'=' * 66}\n  SUMMARY\n{'=' * 66}")
    failed = 0
    for label, ok, note in r.results:
        mark = "PASS" if ok else ("SKIP" if ok is None else "FAIL")
        if ok is False or (ok is None and args.all):
            failed += 1
        print(f"  {mark}  {label:<57}  {note}".rstrip())
    print()
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
