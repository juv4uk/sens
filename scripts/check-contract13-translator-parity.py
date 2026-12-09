#!/usr/bin/env python3
"""Parity-harness контракту 13: packed-транслятор проти чинного mint.

Порівнює побайтово вихід `sens --t5m-mint` і CLI `translator.zig`
(обидва бінарники задаються аргументами) на Tier-корпусі B2:

- Tier A: має бути побайтово ідентичним (інакше exit 1);
- Tier B: відомі framing-дефекти — лише звіт, не фейл;
- Tier C: очікується fail-closed транслятора (звіт, не фейл).

Скрипт є хостовою обслугою вимірювання, не семантичним оракулом:
еталон — свіжий mint того самого HEAD у тій самій конфігурації.

Використання:
  python3 scripts/check-contract13-translator-parity.py \
      --sens target/debug/sens --translator /path/to/translator13
"""

import argparse
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent

TIER_A = [
    "tests/semantic/d1-empty-identity-law.lisp",
    "tests/semantic/d1-empty-identity-mutant.lisp",
    "tests/semantic/d1-d3-nil-distinction-mutant.lisp",
    "tests/semantic/d3-car-empty-list-type-negative.lisp",
    "tests/semantic/d3-cond-nil-condition-type-negative.lisp",
    "tests/semantic/d3-cdr-of-singleton-law.lisp",
    "tests/semantic/d1-not-law.lisp",
    "tests/semantic/d3-cond-first-match-nil-law.lisp",
    "tests/semantic/d5-d12-zerop-law.lisp",
    "tests/semantic/d6-d12-integer-rational-law.lisp",
]
TIER_B = [
    "tests/semantic/core-d3-car-cdr-cons-law.lisp",
    "tests/semantic/d3-cons-pair-roundtrip-law.lisp",
    "tests/semantic/d6-zip-unzip-laws.lisp",
    "tests/semantic/d8-string-greater-mutant.lisp",
]
TIER_C = [
    "tests/semantic/d10-core1-if-law.lisp",
    "tests/semantic/d4-late-definition-binding-law.lisp",
    "tests/semantic/assertion-library-bad-tail-negative.lisp",
    "tests/semantic/d8-character-and-string-equality-laws.lisp",
]


def classify(rel, sens, translator, tmp):
    src = ROOT / rel
    if not src.exists():
        return "missing"
    mint_out = tmp / (src.stem + ".mint.sens")
    m = subprocess.run([str(sens), "--t5m-mint", str(src), str(mint_out)],
                       capture_output=True, timeout=120)
    mint_bytes = mint_out.read_bytes() if mint_out.exists() and m.returncode == 0 else None
    t = subprocess.run([str(translator), str(src)], capture_output=True, timeout=120)
    if mint_bytes is None and t.returncode != 0:
        return "both_error"
    if mint_bytes is None:
        return "mint_error"
    if t.returncode != 0:
        err = t.stderr.decode("utf-8", errors="replace").strip().splitlines()
        return "translator_error:" + (err[-1] if err else "exit%d" % t.returncode)
    return "identical" if t.stdout == mint_bytes else "differ"


def main(argv):
    ap = argparse.ArgumentParser()
    ap.add_argument("--sens", default=str(ROOT / "target/debug/sens.exe"))
    ap.add_argument("--translator", required=True)
    args = ap.parse_args(argv)
    sens = pathlib.Path(args.sens)
    translator = pathlib.Path(args.translator)
    if not sens.exists() or not translator.exists():
        print("PARITY_BLOCKED missing binary sens=%s translator=%s" % (sens, translator))
        return 2
    failures = 0
    with tempfile.TemporaryDirectory() as td:
        tmp = pathlib.Path(td)
        for tier, files, must in (("A", TIER_A, "identical"), ("B", TIER_B, None), ("C", TIER_C, None)):
            for rel in files:
                result = classify(rel, sens, translator, tmp)
                status = "OK" if must is None or result == must else "FAIL"
                if status == "FAIL":
                    failures += 1
                print("TIER_%s %s %s %s" % (tier, status, result, rel))
    print("PARITY_TIER_A_FAILURES=%d" % failures)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
