"""Show that a design does what its description says, for every input.

    python proofs/prove.py                 # datapath, processor, multiplier
    python proofs/prove.py processor
    python proofs/prove.py --tools path/to/oss-cad-suite/bin

A testbench tries some cases. This covers all of them at once.

Next to the datapath and the processor there is a description of the same
machine, written in a different way (datapath_spec.v, cpu_spec.v). Yosys opens
up the registers of both: the current value of a register becomes an input,
its next value an output. What is left has no clock. If equal inputs always
give equal outputs, then one step from any state leads both machines to the
same state, and so does every step after that.

The question whether there is an input where they differ goes to ABC, the
solver that comes with Yosys. It either finds such an input, which is then
printed, or shows that none exists.

The multiplier needs many steps for one answer, so its proof goes by
induction: what multiplier_spec.v says holds after a reset, and if it holds in
one cycle it holds in the next. That question goes to Bitwuzla.
"""

import argparse
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent

PROOFS = {
    "datapath": {
        "label": "Assignment 2, the datapath made of gates",
        "design": ROOT / "assignment2-datapath",
        "skip": {"testbench.v"},
        "spec": HERE / "datapath_spec.v",
        "tops": ("datapath_spec", "datapath_seen"),
        "word": "instruction",
    },
    "processor": {
        "label": "Assignment 3, the processor",
        "design": ROOT / "assignment3-single-cycle-cpu" / "rtl",
        "skip": {"mips_cpu.v"},          # the memories are not part of it
        "spec": HERE / "cpu_spec.v",
        "tops": ("cpu_spec", "cpu_seen"),
        "word": "instr",
    },
    "multiplier": {
        "label": "Assignment 4, the multiplier",
        "design": ROOT / "assignment4-sequential-multiplier" / "rtl",
        "skip": set(),
        "spec": HERE / "multiplier_spec.v",
    },
}

SCRIPT = """
read_verilog -sv {files}
hierarchy -check
proc
flatten {gold} {gate}
memory_collect
memory_map
opt -full {gold} {gate}
dffunmap {gold} {gate}
clean
expose -evert-dff -shared {gold} {gate}
clean
setundef -anyseq {gold} {gate}
miter -equiv -flatten {gold} {gate} miter
hierarchy -top miter
opt -full
techmap
opt
aigmap
clean
write_aiger -symbols miter.aig
"""

SOLVE = "read_aiger miter.aig; strash; iprove; write_cex -n case.txt"

INDUCTION = """
read_verilog {files}
hierarchy -top seq_multiplier -chparam N 32
proc
flatten
expose w:u_ctrl.state w:u_dp.multiplicand w:u_dp.u_cnt.count
read_verilog -formal {spec}
prep -flatten -top multiplier_spec
async2sync
dffunmap
write_smt2 -wires multiplier.smt2
"""


def tool_env(tools):
    """PATH with the tools in it. On Windows the lib folder is needed too."""
    env = dict(os.environ)
    if tools:
        bindir = pathlib.Path(tools).resolve()
        parts = [str(p) for p in (bindir, bindir.parent / "lib") if p.exists()]
        env["PATH"] = os.pathsep.join(parts + [env.get("PATH", "")])
    return env


def tool(name, env):
    found = shutil.which(name, path=env["PATH"])
    if not found:
        sys.exit(f"{name} not found, pass --tools path/to/oss-cad-suite/bin")
    return found


def quoted(files):
    return " ".join(f'"{pathlib.Path(f).as_posix()}"' for f in files)


def yosys(script, folder, env):
    run = subprocess.run([tool("yosys", env), "-q", "-p", script.strip().replace("\n", "; ")],
                         cwd=folder, env=env, capture_output=True, text=True)
    if run.returncode != 0:
        raise RuntimeError(run.stderr[-2000:])


def prove(name, env, design=None):
    """Return None if the promise always holds, or a sentence about where not.

    `design` replaces the folder with the design, which is how planted
    mistakes are tried (see mistakes.py).
    """
    p = PROOFS[name]
    folder = pathlib.Path(design or p["design"])
    files = [f for f in sorted(folder.glob("*.v")) if f.name not in p["skip"]]
    with tempfile.TemporaryDirectory() as tmp:
        if "tops" in p:
            return compare(name, files, tmp, env)
        return induction(p, files, tmp, env)


def compare(name, files, tmp, env):
    """One step of the design against one step of its description."""
    p = PROOFS[name]
    gold, gate = p["tops"]
    yosys(SCRIPT.format(files=quoted([*files, p["spec"]]), gold=gold, gate=gate), tmp, env)
    run = subprocess.run([tool("yosys-abc", env), "-c", SOLVE], cwd=tmp, env=env,
                         capture_output=True, text=True)
    if "UNSATISFIABLE" in run.stdout:
        return None
    if "SATISFIABLE" in run.stdout:
        return describe(name, decode((pathlib.Path(tmp) / "case.txt").read_text()))
    raise RuntimeError(run.stdout[-2000:])


def induction(p, files, tmp, env):
    """The first cycles after a reset, then from any cycle to the next."""
    yosys(INDUCTION.format(files=quoted(files), spec=quoted([p["spec"]])), tmp, env)
    for first, options in ((True, ["-t", "3"]), (False, ["-i", "-t", "1"])):
        run = subprocess.run([tool("yosys-smtbmc", env), "-s", "bitwuzla", "--presat", *options,
                              "multiplier.smt2"], cwd=tmp, env=env, capture_output=True, text=True)
        if run.returncode != 0:
            line = re.search(r"Assert failed in .*?(\w+\.v:\d+)", run.stdout)
            if not line:
                raise RuntimeError((run.stdout + run.stderr)[-2000:])
            return (f"{line.group(1)} fails right after a reset" if first else
                    f"{line.group(1)} does not follow from the cycle before")
    return None


def decode(text):
    """Collect name[bit]@0=value lines into whole numbers."""
    values = {}
    for name, bit, value in re.findall(r"in_(\S+)\[(\d+)\]@0=([01])", text):
        values[name] = values.get(name, 0) | int(value) << int(bit)
    return values


def describe(name, case):
    """The instruction where the two differ, and the registers it reads."""
    word = case.get(PROOFS[name]["word"], 0)
    lines = [f"instruction 0x{word:08x}"]
    for field, number in (("rs", word >> 21 & 31), ("rt", word >> 16 & 31)):
        for key, value in case.items():
            if re.search(rf"u_rf\.\w+\[{number}\]\.q$", key) and number:
                lines.append(f"{field} is ${number} = 0x{value:08x}")
    return ", ".join(lines)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("which", nargs="*", metavar="design",
                    help=", ".join(PROOFS) + ", all if not given")
    ap.add_argument("--tools", help="folder with yosys, yosys-abc and bitwuzla")
    args = ap.parse_args()
    env = tool_env(args.tools)

    failed = 0
    for name in args.which or PROOFS:
        p = PROOFS[name]
        case = prove(name, env)
        if case is None:
            print(f"  proven  {p['label']}: " +
                  ("same as its description for every instruction word, in every state"
                   if "tops" in p else "the product is right for every pair of 32-bit operands"))
        else:
            failed += 1
            print(f"  DIFFERS {p['label']}: {case}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
