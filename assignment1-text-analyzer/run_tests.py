"""Self-checking tests for the MIPS text analyzer.

Runs text_analyzer.asm under MARS for each case below and compares the
five counts against a reference computed here in Python, so a wrong
answer is a failed test rather than something to spot by eye.

    python run_tests.py                    # MARS on PATH or beside this file
    python run_tests.py --mars path/to/Mars4_5.jar

MARS is not redistributed here; download Mars4_5.jar from the course
simulator page and point --mars at it.
"""

import argparse
import pathlib
import re
import subprocess
import sys

HERE = pathlib.Path(__file__).resolve().parent
ASM = HERE / "text_analyzer.asm"

CASES = [
    "Hello World 123",          # the worked example in the brief
    "aeiou",                    # vowels only
    "bcdfg",                    # consonants only
    "12345",                    # digits only
    "   ",                      # spaces only
    "MIPS Assembly 2025!",      # mixed, with punctuation that counts as none
    "AEIOUaeiou",               # case-insensitive vowels
    "a",                        # single character
    "Tab\tand punctuation: ,.;" ,   # tab is not a space; ':' is not a letter
]

VOWELS = set("aeiou")


def reference(line):
    """What the five counts should be."""
    return {
        "Characters": len(line),
        "Vowels": sum(1 for c in line if c.lower() in VOWELS),
        "Consonants": sum(1 for c in line if c.isascii() and c.isalpha()
                          and c.lower() not in VOWELS),
        "Digits": sum(1 for c in line if c.isascii() and c.isdigit()),
        "Spaces": sum(1 for c in line if c == " "),
    }


def find_mars(explicit):
    if explicit:
        p = pathlib.Path(explicit)
        if p.is_file():
            return p
        sys.exit(f"no such file: {p}")
    for c in [HERE / "Mars4_5.jar", HERE.parent / "Mars4_5.jar",
              pathlib.Path("Mars4_5.jar")]:
        if c.is_file():
            return c
    sys.exit("Mars4_5.jar not found; pass --mars path/to/Mars4_5.jar")


def run(mars, line):
    """Feed one line plus an empty one, and parse what comes back."""
    proc = subprocess.run(
        ["java", "-jar", str(mars), "nc", str(ASM)],
        input=line + "\n\n", capture_output=True, text=True, timeout=120)
    out = proc.stdout
    got = {}
    for key in ("Characters", "Vowels", "Consonants", "Digits", "Spaces"):
        m = re.search(rf"{key}: (\d+)", out)
        if m:
            got[key] = int(m.group(1))
    m = re.search(r"Uppercase: (.*)", out)
    got["Uppercase"] = m.group(1).rstrip("\r\n") if m else None
    return got, out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--mars")
    args = ap.parse_args()
    mars = find_mars(args.mars)

    failures = 0
    for line in CASES:
        want = reference(line)
        got, raw = run(mars, line)

        problems = []
        for key, expected in want.items():
            if got.get(key) != expected:
                problems.append(f"{key}: got {got.get(key)}, expected {expected}")

        # The uppercase copy is a bonus, but it is still checked.
        want_upper = "".join(chr(ord(c) - 32) if "a" <= c <= "z" else c
                             for c in line)
        if got.get("Uppercase") != want_upper:
            problems.append(
                f"Uppercase: got {got.get('Uppercase')!r}, expected {want_upper!r}")

        if problems:
            failures += 1
            print(f"FAIL  {line!r}")
            for p in problems:
                print(f"        {p}")
            if not got:
                print("        MARS produced no parsable output:")
                print("       ", raw.strip()[:300].replace("\n", "\n        "))
        else:
            print(f"pass  {line!r}  "
                  + "  ".join(f"{k[:4].lower()}={v}" for k, v in want.items()))

    print()
    if failures:
        print(f"{failures} of {len(CASES)} cases FAILED")
        return 1
    print(f"all {len(CASES)} cases passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
