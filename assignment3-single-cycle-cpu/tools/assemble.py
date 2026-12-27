"""A small MIPS assembler for the programs this CPU runs.

Covers exactly the instruction set assignment 3 implements, plus labels
and a few pseudo-instructions. Emits one hex word per line, which is
what $readmemh wants.

    python tools/assemble.py programs/arith.asm programs/arith.hex

Writing the hex by hand was the alternative, and a mistyped nibble there
looks exactly like a CPU bug -- the same wrong answer, from the other
side of the fence. An assembler that both sides agree on removes that
whole class of confusion.

NOTE ON BRANCH DELAY SLOTS: this CPU has none, and neither does this
assembler. It never reorders instructions and never inserts a nop after
a branch. Programs written here will not run correctly on real MIPS, and
MARS programs that rely on the delay slot will not run here. The README
says so too.
"""

import pathlib
import re
import sys

REGS = {
    "$zero": 0, "$0": 0, "$at": 1, "$v0": 2, "$v1": 3,
    "$a0": 4, "$a1": 5, "$a2": 6, "$a3": 7,
    "$t0": 8, "$t1": 9, "$t2": 10, "$t3": 11,
    "$t4": 12, "$t5": 13, "$t6": 14, "$t7": 15,
    "$s0": 16, "$s1": 17, "$s2": 18, "$s3": 19,
    "$s4": 20, "$s5": 21, "$s6": 22, "$s7": 23,
    "$t8": 24, "$t9": 25, "$k0": 26, "$k1": 27,
    "$gp": 28, "$sp": 29, "$fp": 30, "$ra": 31,
}
for _n in range(32):
    REGS.setdefault(f"${_n}", _n)

# name -> (kind, opcode, funct)
RTYPE = {
    "add":  0x20, "addu": 0x21, "sub":  0x22, "subu": 0x23,
    "and":  0x24, "or":   0x25, "xor":  0x26, "nor":  0x27,
    "slt":  0x2A, "sltu": 0x2B,
}
SHIFT_IMM = {"sll": 0x00, "srl": 0x02, "sra": 0x03}
SHIFT_VAR = {"sllv": 0x04, "srlv": 0x06, "srav": 0x07}
ITYPE = {
    "addi": 0x08, "addiu": 0x09, "slti": 0x0A, "sltiu": 0x0B,
    "andi": 0x0C, "ori": 0x0D, "xori": 0x0E,
}
MEM = {"lw": 0x23, "lh": 0x21, "lhu": 0x25, "lb": 0x20, "lbu": 0x24,
       "sw": 0x2B, "sh": 0x29, "sb": 0x28}
BRANCH2 = {"beq": 0x04, "bne": 0x05}                 # compare rs with rt
BRANCH1 = {"blez": 0x06, "bgtz": 0x07}               # compare rs with zero
REGIMM = {"bltz": 0x00, "bgez": 0x01}                # opcode 1, rt selects
JUMPS = {"j": 0x02, "jal": 0x03}


class AsmError(Exception):
    pass


def reg(tok):
    t = tok.strip().rstrip(",")
    if t not in REGS:
        raise AsmError(f"unknown register {tok!r}")
    return REGS[t]


def imm(tok, bits=16, signed=True):
    t = tok.strip().rstrip(",")
    try:
        v = int(t, 0)
    except ValueError:
        raise AsmError(f"not a number: {tok!r}")
    lo, hi = (-(1 << (bits - 1)), (1 << (bits - 1)) - 1) if signed else (0, (1 << bits) - 1)
    if not (lo <= v <= hi) and not (0 <= v <= (1 << bits) - 1):
        raise AsmError(f"immediate {v} does not fit in {bits} bits")
    return v & ((1 << bits) - 1)


def split_operands(rest):
    return [p for p in re.split(r"[,\s]+", rest.strip()) if p]


def parse_mem_operand(tok):
    """Parse 8($sp) into (8, 29)."""
    m = re.match(r"^(-?\w+)\(\s*(\$\w+)\s*\)$", tok.strip())
    if not m:
        raise AsmError(f"expected offset($reg), got {tok!r}")
    return imm(m.group(1)), reg(m.group(2))


def encode_r(rs, rt, rd, shamt, funct):
    return (0 << 26) | (rs << 21) | (rt << 16) | (rd << 11) | (shamt << 6) | funct


def encode_i(op, rs, rt, immediate):
    return (op << 26) | (rs << 21) | (rt << 16) | (immediate & 0xFFFF)


def encode_j(op, target_word):
    return (op << 26) | (target_word & 0x03FFFFFF)


def expand_pseudo(mnem, ops):
    """Return a list of (mnemonic, operands) the assembler proper handles."""
    if mnem == "nop":
        return [("sll", ["$0", "$0", "0"])]
    if mnem == "move":
        return [("addu", [ops[0], ops[1], "$0"])]
    if mnem == "la":
        # Address of a label into a register, as lui + ori. The label is
        # not known yet at expansion time, so it is carried through as
        # hi:/lo: markers and resolved during encoding.
        return [("lui", [ops[0], "hi:" + ops[1]]),
                ("ori", [ops[0], ops[0], "lo:" + ops[1]])]
    if mnem == "li":
        value = int(ops[1], 0)
        if -32768 <= value <= 32767:
            return [("addiu", [ops[0], "$0", str(value)])]
        if 0 <= value <= 0xFFFF:
            return [("ori", [ops[0], "$0", str(value)])]
        hi = (value >> 16) & 0xFFFF
        lo = value & 0xFFFF
        return [("lui", [ops[0], str(hi)]), ("ori", [ops[0], ops[0], str(lo)])]
    return [(mnem, ops)]


def assemble(text):
    """Two passes: collect labels, then encode."""
    raw = []
    for lineno, line in enumerate(text.splitlines(), 1):
        line = re.sub(r"#.*$", "", line).strip()
        if not line:
            continue
        while True:
            m = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.*)$", line)
            if not m:
                break
            raw.append((lineno, "label", m.group(1), None))
            line = m.group(2).strip()
            if not line:
                break
        if not line:
            continue
        parts = line.split(None, 1)
        mnem = parts[0].lower()
        ops = split_operands(parts[1]) if len(parts) > 1 else []
        for m2, o2 in expand_pseudo(mnem, ops):
            raw.append((lineno, "insn", m2, o2))

    # pass 1: addresses
    labels = {}
    pc = 0
    for lineno, kind, a, b in raw:
        if kind == "label":
            labels[a] = pc
        else:
            pc += 4

    # pass 2: encode
    words = []
    pc = 0
    for lineno, kind, mnem, ops in raw:
        if kind == "label":
            continue
        try:
            words.append(encode(mnem, ops, pc, labels))
        except AsmError as e:
            raise AsmError(f"line {lineno}: {mnem} {' '.join(ops or [])}: {e}")
        pc += 4
    return words


def branch_offset(label_or_num, pc, labels):
    if label_or_num in labels:
        delta = labels[label_or_num] - (pc + 4)
        if delta % 4:
            raise AsmError("branch target is not word aligned")
        off = delta >> 2
        if not (-32768 <= off <= 32767):
            raise AsmError(f"branch to {label_or_num} is too far ({off} words)")
        return off & 0xFFFF
    return imm(label_or_num)


def resolve_imm(tok, labels, signed=True):
    """Immediate that may be a hi:/lo: half of a label address."""
    t = tok.strip().rstrip(",")
    for prefix, shift in (("hi:", 16), ("lo:", 0)):
        if t.startswith(prefix):
            name = t[len(prefix):]
            if name not in labels:
                raise AsmError(f"unknown label {name!r}")
            return (labels[name] >> shift) & 0xFFFF
    return imm(t, signed=signed)


def encode(mnem, ops, pc, labels):
    if mnem in RTYPE:
        if len(ops) != 3:
            raise AsmError("expected rd, rs, rt")
        return encode_r(reg(ops[1]), reg(ops[2]), reg(ops[0]), 0, RTYPE[mnem])

    if mnem in SHIFT_IMM:
        if len(ops) != 3:
            raise AsmError("expected rd, rt, shamt")
        sh = imm(ops[2], bits=5, signed=False)
        return encode_r(0, reg(ops[1]), reg(ops[0]), sh, SHIFT_IMM[mnem])

    if mnem in SHIFT_VAR:
        if len(ops) != 3:
            raise AsmError("expected rd, rt, rs")
        return encode_r(reg(ops[2]), reg(ops[1]), reg(ops[0]), 0, SHIFT_VAR[mnem])

    if mnem in ITYPE:
        if len(ops) != 3:
            raise AsmError("expected rt, rs, immediate")
        return encode_i(ITYPE[mnem], reg(ops[1]), reg(ops[0]),
                        resolve_imm(ops[2], labels))

    if mnem == "lui":
        if len(ops) != 2:
            raise AsmError("expected rt, immediate")
        return encode_i(0x0F, 0, reg(ops[0]),
                        resolve_imm(ops[1], labels, signed=False))

    if mnem in MEM:
        if len(ops) != 2:
            raise AsmError("expected rt, offset($rs)")
        off, base = parse_mem_operand(ops[1])
        return encode_i(MEM[mnem], base, reg(ops[0]), off)

    if mnem in BRANCH2:
        if len(ops) != 3:
            raise AsmError("expected rs, rt, label")
        return encode_i(BRANCH2[mnem], reg(ops[0]), reg(ops[1]),
                        branch_offset(ops[2], pc, labels))

    if mnem in BRANCH1:
        if len(ops) != 2:
            raise AsmError("expected rs, label")
        return encode_i(BRANCH1[mnem], reg(ops[0]), 0,
                        branch_offset(ops[1], pc, labels))

    if mnem in REGIMM:
        if len(ops) != 2:
            raise AsmError("expected rs, label")
        return encode_i(0x01, reg(ops[0]), REGIMM[mnem],
                        branch_offset(ops[1], pc, labels))

    if mnem in JUMPS:
        if len(ops) != 1:
            raise AsmError("expected a target")
        if ops[0] in labels:
            word = labels[ops[0]] >> 2
        else:
            word = int(ops[0], 0) >> 2
        return encode_j(JUMPS[mnem], word)

    if mnem == "syscall":
        if ops:
            raise AsmError("expected no operands")
        return 0x0000000C

    if mnem == "jr":
        if len(ops) != 1:
            raise AsmError("expected rs")
        return encode_r(reg(ops[0]), 0, 0, 0, 0x08)

    if mnem == "jalr":
        # jalr $rd, $rs   or   jalr $rs  (rd defaults to $ra)
        if len(ops) == 1:
            return encode_r(reg(ops[0]), 0, 31, 0, 0x09)
        if len(ops) == 2:
            return encode_r(reg(ops[1]), 0, reg(ops[0]), 0, 0x09)
        raise AsmError("expected rs, or rd and rs")

    raise AsmError(f"unknown instruction {mnem!r}")


def main():
    if len(sys.argv) != 3:
        sys.exit("usage: assemble.py input.asm output.hex")
    src = pathlib.Path(sys.argv[1])
    dst = pathlib.Path(sys.argv[2])
    try:
        words = assemble(src.read_text(encoding="utf-8"))
    except AsmError as e:
        sys.exit(f"{src}: {e}")
    dst.write_text("".join(f"{w:08x}\n" for w in words), encoding="utf-8")
    print(f"  {src.name} -> {dst.name}  ({len(words)} instructions)")


if __name__ == "__main__":
    main()
