#!/usr/bin/env python3
"""Fail-closed validation for full/subset translator golden streams."""
import os, re, subprocess, sys

SHA = re.compile(r"[0-9a-fA-F]{64}\Z")
ERR = re.compile(r"ERROR:[A-Za-z][A-Za-z0-9_]*\Z")

def fail(message):
    raise ValueError(message)

def main():
    domains, corpus_file, full_bin, sub_bin = sys.argv[1:5]
    raw = open(corpus_file, "rb").read()
    if not raw or not raw.endswith(b"\0"):
        fail("corpus must be non-empty and NUL-terminated")
    paths = [os.fsdecode(x) for x in raw[:-1].split(b"\0")]
    if not paths or any(not x for x in paths) or len(set(paths)) != len(paths):
        fail("corpus has empty or duplicate paths")
    if any(any(c in x for c in "\t\r\n") for x in paths):
        fail("TSV cannot represent TAB/CR/LF paths")
    expected = set(paths)

    def read(binary, side):
        p = subprocess.run([binary, *paths], capture_output=True, check=False)
        if p.returncode:
            fail(f"{side}: runner exit={p.returncode}; partial stdout is not evidence")
        if not p.stdout or not p.stdout.endswith(b"\n"):
            fail(f"{side}: empty or truncated output")
        rows = {}
        for number, line in enumerate(p.stdout[:-1].split(b"\n"), 1):
            if line.count(b"\t") != 1:
                fail(f"{side}: malformed record {number}")
            vb, pb = line.split(b"\t")
            value, path = vb.decode("ascii"), os.fsdecode(pb)
            if value == "ERROR:Read" or (not SHA.fullmatch(value) and not ERR.fullmatch(value)):
                fail(f"{side}: invalid result for {path}")
            if path not in expected or path in rows:
                fail(f"{side}: unexpected or duplicate output path {path}")
            rows[path] = value
        if set(rows) != expected:
            fail(f"{side}: incomplete output; expected {len(expected)}, got {len(rows)}")
        return rows

    full = read(full_bin, "full")
    sub = read(sub_bin, "subset")
    good = lambda x: SHA.fullmatch(x) is not None
    both = [p for p in paths if good(full[p]) and good(sub[p])]
    mismatch = [p for p in both if full[p] != sub[p]]
    only_full = [p for p in paths if good(full[p]) and not good(sub[p])]
    only_sub = [p for p in paths if good(sub[p]) and not good(full[p])]
    print(f"SUBSET_EQUIVALENCE_EVIDENCE domains={domains} corpus={len(paths)} both={len(both)} mismatch={len(mismatch)} negative_control={len(only_full)} subset_only={len(only_sub)}")
    if mismatch or only_sub:
        for path in (mismatch + only_sub)[:20]:
            print(f"MISMATCH {path}", file=sys.stderr)
        return 1
    if not both:
        fail("no shared successful translations")
    if not only_full:
        fail("negative control did not fire")
    print(f"SUBSET_EQUIVALENCE_OK domains={domains} both={len(both)} mismatch=0 negative_control={len(only_full)}")
    return 0

if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, OSError, UnicodeError) as exc:
        print(f"SUBSET_EQUIVALENCE_INVALID_EVIDENCE: {exc}", file=sys.stderr)
        raise SystemExit(2)
