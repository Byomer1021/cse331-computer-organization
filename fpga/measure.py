"""How large and how fast are the designs on an FPGA?

    python fpga/measure.py --tools path/to/oss-cad-suite/bin
    python fpga/measure.py --seeds 5 processor

Yosys turns each design into the cells of a Lattice ECP5 (LFE5U-25F, speed
grade 6) and nextpnr places and routes them. The clock is what nextpnr
calculates from the delays of the chip. Nothing here ran on a board.

nextpnr starts from a random placement, so one run says little. Each design
is placed several times and the table shows the middle one, with the slowest
and the fastest behind it.

Every input of a design comes straight from a register and every output goes
into one, so the clock is that of the design and not of the pins.
"""

import argparse
import concurrent.futures
import json
import os
import pathlib
import statistics
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "proofs"))
import prove  # noqa: E402

A2 = ROOT / "assignment2-datapath"
A3 = ROOT / "assignment3-single-cycle-cpu"
A4 = ROOT / "assignment4-sequential-multiplier"
GATES = [f for f in sorted(A2.glob("*.v")) if f.name != "testbench.v"]
CPU = sorted((A3 / "rtl").glob("*.v"))
OWN = HERE / "measured.v"

# name: (label, module, files, inputs, outputs)
DESIGNS = {
    "adder": ("32-bit adder out of full adders", "adder_32bit", GATES,
              {"a": 32, "b": 32}, {"sum": 32, "carry_out": 1}),
    "adder+": ("the same written as a + b", "adder_operator", [OWN],
               {"a": 32, "b": 32}, {"sum": 32, "carry_out": 1}),
    "datapath": ("assignment 2, the datapath", "mips_single_cycle_datapath", GATES,
                 {"reset": 1, "instruction": 32}, {"alu_result": 32, "write_data": 32}),
    "core": ("assignment 3, the processor alone", "mips_core", CPU,
             {"rst": 1, "instr": 32, "mem_rdata": 32},
             {"pc": 32, "mem_addr": 32, "mem_read": 1, "mem_byte_en": 4, "mem_wdata": 32,
              "syscall": 1, "illegal": 1}),
    "processor": ("with program and data memory", "processor", [OWN, *CPU],
                  {"rst": 1}, {"pc": 32, "syscall": 1, "illegal": 1}),
    "multiplier": ("assignment 4, the multiplier", "seq_multiplier", sorted((A4 / "rtl").glob("*.v")),
                   {"rst": 1, "start": 1, "multiplicand": 32, "multiplier": 32},
                   {"product": 64, "busy": 1, "done": 1}),
    "multiplier*": ("a * b in one cycle, in DSP blocks", "multiplier_operator", [OWN],
                    {"multiplicand": 32, "multiplier": 32}, {"product": 64}),
}


def frame(module, inputs, outputs, clocked):
    """Registers around the design, filled and read one bit at a time."""
    wide_in, wide_out = sum(inputs.values()), sum(outputs.values())
    ports, at = ([".clk(clk)"] if clocked else []), 0
    for name, width in inputs.items():
        ports.append(f".{name}(in[{at + width - 1}:{at}])")
        at += width
    at = 0
    for name, width in outputs.items():
        ports.append(f".{name}(out[{at + width - 1}:{at}])")
        at += width
    return f"""
module frame (input wire clk, input wire sin, output reg sout);
    reg  [{wide_in}:0]    in;
    wire [{wide_out - 1}:0] out;
    reg  [{wide_out - 1}:0] seen, line;
    reg  take;
    always @(posedge clk) begin
        in   <= {{in[{wide_in - 1}:0], sin}};
        take <= in[{wide_in}];
        seen <= out;
        line <= take ? seen : line << 1;
        sout <= line[{wide_out - 1}];
    end
    {module} design_under_test ({", ".join(ports)});
endmodule
"""


def synthesize(name, folder, env):
    """Count the cells of the design alone, and write design plus frame for nextpnr."""
    _, module, files, inputs, outputs = DESIGNS[name]
    clocked = not module.endswith(("_operator", "adder_32bit"))
    (folder / "frame.v").write_text(frame(module, inputs, outputs, clocked))
    read = "read_verilog " + prove.quoted(files)
    prove.yosys(f"{read}\nsynth_ecp5 -noiopad -top {module}\ntee -q -o cells.json stat -json", folder, env)
    prove.yosys(f"{read} frame.v\nsynth_ecp5 -top frame -json frame.json", folder, env)
    cells = json.loads((folder / "cells.json").read_text())["design"]["num_cells_by_type"]
    return {
        "LUT": cells.get("LUT4", 0) + 2 * cells.get("CCU2C", 0),   # a carry cell takes the place of two
        "FF": cells.get("TRELLIS_FF", 0),
        "RAM": cells.get("TRELLIS_DPR16X4", 0),                    # 16 x 4 bits each, made of LUTs
        "block": cells.get("DP16KD", 0),                           # 18 kbit each
        "DSP": cells.get("MULT18X18D", 0),
    }


def clock(folder, seed, env):
    """Place and route once. Returns MHz and the slowest path."""
    run = subprocess.run(
        [prove.tool("nextpnr-ecp5", env), "--25k", "--package", "CABGA256", "--speed", "6",
         "--json", "frame.json", "--report", f"report{seed}.json", "--seed", str(seed), "--freq", "400",
         "--timing-allow-fail", "--lpf-allow-unconstrained", "-q"],
        cwd=folder, env=env, capture_output=True, text=True)
    if run.returncode:
        raise RuntimeError(run.stderr[-2000:])
    report = json.loads((folder / f"report{seed}.json").read_text())
    (only,) = report["fmax"].values()
    slowest = max((p for p in report["critical_paths"] if "async" not in p["from"] + p["to"]),
                  key=lambda p: sum(step["delay"] for step in p["path"]))
    return only["achieved"], slowest


def is_load(path):
    """Does this path read the data memory and end somewhere else, in a register?"""
    through = any("u_dmem" in step.get("net", "") for step in path["path"])
    return through and "u_dmem" not in path["path"][-1]["to"]["cell"]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("which", nargs="*", metavar="design", help=", ".join(DESIGNS) + ", all if not given")
    ap.add_argument("--tools", help="folder with yosys and nextpnr-ecp5")
    ap.add_argument("--seeds", type=int, default=9, help="how often each design is placed")
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 3))
    ap.add_argument("--json", type=pathlib.Path, help="write the numbers to this file")
    args = ap.parse_args()
    env = prove.tool_env(args.tools)
    subprocess.run([sys.executable, "tools/assemble.py", "programs/textanalyze.asm", "programs/textanalyze.hex"],
                   cwd=A3, check=True, capture_output=True)

    results = {}
    print(f"  {'':<40}{'LUT':>6}{'FF':>6}{'RAM':>5}{'block':>7}{'DSP':>5}{'MHz':>8}")
    for name in args.which or DESIGNS:
        with tempfile.TemporaryDirectory() as folder:
            folder = pathlib.Path(folder)
            (folder / "textanalyze.hex").write_text((A3 / "programs" / "textanalyze.hex").read_text())
            size = synthesize(name, folder, env)
            with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
                speeds, paths = zip(*pool.map(lambda seed: clock(folder, seed, env), range(1, args.seeds + 1)))
        middle = statistics.median(speeds)
        results[name] = {**size, "MHz": round(middle, 1), "slowest": round(min(speeds), 1),
                         "fastest": round(max(speeds), 1)}
        print(f"  {DESIGNS[name][0]:<40}{size['LUT']:>6}{size['FF']:>6}{size['RAM'] or '':>5}"
              f"{size['block'] or '':>7}{size['DSP'] or '':>5}"
              f"{middle:>8.1f}   ({min(speeds):.1f} to {max(speeds):.1f})", flush=True)
        if name == "processor":
            results[name]["load is slowest"] = sum(map(is_load, paths))
            print(f"  {'':<4}a load is the slowest instruction in "
                  f"{results[name]['load is slowest']} of {args.seeds} placements", flush=True)
    if args.json:
        args.json.write_text(json.dumps({"seeds": args.seeds, "designs": results}, indent=1) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
