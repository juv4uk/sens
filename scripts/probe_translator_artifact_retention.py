#!/usr/bin/env python3
"""Reproduce ReleaseSmall retention of raw D1-D11 payloads in translator.zig.

RESEARCH-only probe. It never edits tracked repository files or SENS semantics.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import platform
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

DOMAIN_TABLES = tuple(f"lib/domains/d{number}.lisp" for number in range(1, 12))
PRIVATE_TABLE_DECL = "const domain_tables = [_][]const u8{"
PUBLIC_TABLE_DECL = "pub const domain_tables = [_][]const u8{"

BASELINE_MAIN = r'''const std = @import("std");
const T = @import("translator.zig");

pub fn main() void {
    var output: [64]T.Trit = undefined;
    const length = T.Translator.translate("так", output[0..]) catch @panic("baseline translate failed");
    std.debug.print("BASELINE_TRITS={d}\n", .{length});
}
'''

INDEXED_MAIN = r'''const std = @import("std");
const T = @import("translator.zig");

// Kept out of the caller so ReleaseSmall cannot propagate the selected
// comptime-known table bytes into a constant at the probe callsite.
fn sumTableBytes(bytes: []const u8) usize {
    var value: usize = 0;
    for (bytes) |byte| value += @as(usize, byte);
    return value;
}

pub fn main(init: std.process.Init) !void {
    const allocator = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(allocator);
    if (argv.len != 2) return error.ExpectedDomainIndex;
    const index = try std.fmt.parseInt(usize, argv[1], 10);
    if (index >= T.domain_tables.len) return error.DomainIndexOutOfRange;

    const table = T.domain_tables[index];
    VALUE_EXPRESSION
    std.debug.print("PROBE_VALUE={d}\n", .{value});
}
'''


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def replace_table_visibility(source: str) -> str:
    count = source.count(PRIVATE_TABLE_DECL)
    if count != 1:
        raise ValueError(f"expected one domain_tables declaration, found {count}")
    return source.replace(PRIVATE_TABLE_DECL, PUBLIC_TABLE_DECL, 1)


def find_all(haystack: bytes, needle: bytes) -> list[int]:
    if not needle:
        raise ValueError("empty table payload")
    offsets = []
    start = 0
    while True:
        offset = haystack.find(needle, start)
        if offset < 0:
            return offsets
        offsets.append(offset)
        start = offset + 1


def scan_artifact(artifact_path: Path, table_paths: list[Path]) -> dict[str, Any]:
    image = artifact_path.read_bytes()
    rows = []
    for table_path in table_paths:
        payload = table_path.read_bytes()
        offsets = find_all(image, payload)
        rows.append({
            "table": table_path.name,
            "raw_bytes": len(payload),
            "table_sha256": sha256(payload),
            "present": bool(offsets),
            "occurrences": len(offsets),
            "offsets": offsets,
        })
    return {
        "artifact": str(artifact_path),
        "artifact_bytes": len(image),
        "artifact_sha256": sha256(image),
        "tables": rows,
    }


def run_checked(command: list[str], *, cwd: Path) -> str:
    completed = subprocess.run(
        command, cwd=cwd, capture_output=True, text=True,
        encoding="utf-8", check=False,
    )
    if completed.returncode:
        raise RuntimeError(
            f"command failed ({completed.returncode}): {shlex.join(command)}\n"
            f"stdout:\n{completed.stdout}\nstderr:\n{completed.stderr}"
        )
    return completed.stdout + completed.stderr


def parse_probe_value(output: str) -> int:
    match = re.search(r"PROBE_VALUE=(\d+)", output)
    if not match:
        raise RuntimeError(f"probe did not emit PROBE_VALUE:\n{output}")
    return int(match.group(1))


def runtime_byte_load_witness(disassembly: str) -> dict[str, Any]:
    """Require a memory-source instruction inside the noinline byte-sum helper."""
    headers = list(re.finditer(
        r"(?m)^\s*([0-9a-fA-F]+) <([^>]*sumTableBytes[^>]*)>:\s*$",
        disassembly,
    ))
    if not headers:
        raise RuntimeError("optimized disassembly has no sumTableBytes helper symbol")

    header = headers[0]
    end = re.search(r"(?m)^\s*[0-9a-fA-F]+ <[^>]+>:\s*$", disassembly[header.end():])
    body = disassembly[header.end():header.end() + end.start()] if end else disassembly[header.end():]

    # GNU objdump's default AT&T syntax puts a memory source before the final
    # destination operand. Keep the witness narrow: a read-like instruction
    # must read through a pointer-based memory operand, not merely spill a
    # register to the stack.
    load_mnemonics = {
        "mov", "movabs", "movzbl", "movzbq", "movzwl", "movzwq",
        "movsbl", "movsbq", "movswl", "movswq", "movslq",
        "add", "adc", "sub", "sbb", "and", "or", "xor", "cmp", "test",
    }
    evidence = []
    for line in body.splitlines():
        match = re.match(r"^\s*[0-9a-fA-F]+:\s+([A-Za-z][A-Za-z0-9.]*)\s*(.*?)\s*$", line)
        if not match:
            continue
        mnemonic, operands = match.group(1).lower(), match.group(2)
        if mnemonic not in load_mnemonics:
            continue
        pieces = [piece.strip() for piece in operands.split(",")]
        memory_sources = pieces[:-1] if len(pieces) > 1 else pieces
        if any("(" in piece and "%rsp" not in piece and "%rbp" not in piece
               for piece in memory_sources):
            evidence.append(line.strip())

    if not evidence:
        raise RuntimeError(
            "sumTableBytes exists in ReleaseSmall disassembly, but no pointer-based "
            "memory-source instruction was found in the helper"
        )
    return {
        "symbol": header.group(2),
        "memory_load_instructions": evidence,
        "disassembly_scope": "sumTableBytes only; GNU objdump AT&T syntax",
    }


def find_objdump() -> str:
    executable = shutil.which("objdump")
    if executable is None:
        raise RuntimeError("objdump is required to verify the optimized runtime-load witness")
    return executable


def inspect_runtime_byte_loads(objdump: str, artifact: Path, *, cwd: Path) -> dict[str, Any]:
    output = run_checked(
        [objdump, "-d", "--demangle", "--no-show-raw-insn", str(artifact)],
        cwd=cwd,
    )
    return runtime_byte_load_witness(output)


def make_driver(
    directory: Path,
    translator_source: str,
    main_source: str,
    table_paths: list[Path],
) -> Path:
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "translator.zig").write_text(translator_source, encoding="utf-8")
    (directory / "main.zig").write_text(main_source, encoding="utf-8")
    domains_dir = directory / "lib" / "domains"
    domains_dir.mkdir(parents=True, exist_ok=True)
    for table_path in table_paths:
        (domains_dir / table_path.name).write_bytes(table_path.read_bytes())
    return directory / "main.zig"


def build_artifact(zig: str, source: Path, artifact: Path, *, cwd: Path) -> list[str]:
    command = [zig, "build-exe", str(source), "-O", "ReleaseSmall", "-target", "x86_64-linux-gnu", f"-femit-bin={artifact}"]
    run_checked(command, cwd=cwd)
    if not artifact.is_file():
        raise RuntimeError(f"compiler succeeded but artifact is missing: {artifact}")
    return command


def run_indexed_probe(artifact: Path, payloads: list[bytes], mode: str, *, cwd: Path) -> list[int]:
    observed = []
    for index, payload in enumerate(payloads):
        output = run_checked([str(artifact), str(index)], cwd=cwd)
        value = parse_probe_value(output)
        expected = len(payload) if mode == "length" else sum(payload)
        if value != expected:
            raise RuntimeError(
                f"{mode} mismatch for D{index + 1}: expected {expected}, received {value}"
            )
        observed.append(value)
    return observed


def run_probe(repo_root: Path, zig: str, output_dir: Path | None = None) -> dict[str, Any]:
    repo_root = repo_root.resolve()
    translator_path = repo_root / "translator.zig"
    table_paths = [repo_root / relative for relative in DOMAIN_TABLES]
    missing = [str(path) for path in [translator_path, *table_paths] if not path.is_file()]
    if missing:
        raise FileNotFoundError("missing inputs: " + ", ".join(missing))

    if platform.system() != "Linux" or platform.machine().lower() not in ("x86_64", "amd64"):
        raise RuntimeError("the measured target is pinned to Linux x86_64")
    zig_version = run_checked([zig, "version"], cwd=repo_root).strip()
    if zig_version != "0.16.0":
        raise RuntimeError(f"expected Zig 0.16.0, found {zig_version!r}")
    translator_source = translator_path.read_text(encoding="utf-8")
    exported_source = replace_table_visibility(translator_source)
    payloads = [path.read_bytes() for path in table_paths]

    probe_temp = tempfile.TemporaryDirectory(prefix=".artifact-retention-probe-", dir=repo_root)
    source_root = Path(probe_temp.name)
    artifact_temp = None
    if output_dir is None:
        artifact_temp = tempfile.TemporaryDirectory(prefix="sens-artifact-retention-")
        artifact_root = Path(artifact_temp.name)
    else:
        output_dir.mkdir(parents=True, exist_ok=True)
        artifact_root = output_dir.resolve()

    try:
        results: dict[str, Any] = {
            "zig_version": zig_version,
            "platform": platform.platform(),
            "optimization": "ReleaseSmall",
            "target": "x86_64-linux-gnu",
            "repository_head": run_checked(["git", "rev-parse", "HEAD"], cwd=repo_root).strip(),
            "translator_source_sha256": sha256(translator_source.encode("utf-8")),
            "modes": {},
        }

        baseline_source = make_driver(
            source_root / "baseline", translator_source, BASELINE_MAIN, table_paths
        )
        baseline_artifact = artifact_root / "translator-baseline"
        baseline_command = build_artifact(zig, baseline_source, baseline_artifact, cwd=repo_root)
        baseline_output = run_checked([str(baseline_artifact)], cwd=repo_root)
        if not re.search(r"BASELINE_TRITS=(\d+)", baseline_output):
            raise RuntimeError(f"baseline translation witness failed:\n{baseline_output}")
        results["modes"]["baseline"] = {
            "command": baseline_command,
            "run_output": baseline_output.strip(),
            **scan_artifact(baseline_artifact, table_paths),
        }

        objdump = find_objdump()

        for mode, expression in (
            ("length", "const value: usize = table.len;"),
            ("bytes", "const value: usize = @call(.never_inline, sumTableBytes, .{table});"),
        ):
            source = make_driver(
                source_root / mode,
                exported_source,
                INDEXED_MAIN.replace("VALUE_EXPRESSION", expression),
                table_paths,
            )
            artifact = artifact_root / f"translator-{mode}"
            command = build_artifact(zig, source, artifact, cwd=repo_root)
            observed = run_indexed_probe(artifact, payloads, mode, cwd=repo_root)
            mode_result = {
                "command": command,
                "observed_values_by_domain": observed,
                **scan_artifact(artifact, table_paths),
            }
            if mode == "bytes":
                mode_result["runtime_load_witness"] = inspect_runtime_byte_loads(
                    objdump, artifact, cwd=repo_root
                )
            results["modes"][mode] = mode_result

        for mode, result in results["modes"].items():
            present = [row["table"] for row in result["tables"] if row["present"]]
            absent = [row["table"] for row in result["tables"] if not row["present"]]
            print(
                f"ARTIFACT_RETENTION mode={mode} bytes={result['artifact_bytes']} "
                f"sha256={result['artifact_sha256']} present={','.join(present) or '-'} "
                f"absent={','.join(absent) or '-'}"
            )
            for row in result["tables"]:
                print(
                    f"  {row['table']} raw={row['raw_bytes']} "
                    f"sha256={row['table_sha256']} present={str(row['present']).lower()} "
                    f"occurrences={row['occurrences']} offsets={row['offsets']}"
                )

        if output_dir is not None:
            report = artifact_root / "artifact-retention-report.json"
            report.write_text(
                json.dumps(results, ensure_ascii=False, indent=2) + "\n",
                encoding="utf-8",
            )
            results["report"] = str(report)
        return results
    finally:
        probe_temp.cleanup()
        if artifact_temp is not None:
            artifact_temp.cleanup()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo-root", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--zig", default="zig", help="Zig 0.16.0 executable")
    parser.add_argument("--output-dir", type=Path, help="retain artifacts and JSON report here")
    args = parser.parse_args()
    try:
        result = run_probe(args.repo_root, args.zig, args.output_dir)
    except (OSError, RuntimeError, ValueError) as error:
        print(f"ARTIFACT_RETENTION_ERROR: {error}", file=sys.stderr)
        return 1
    print(
        f"ARTIFACT_RETENTION_PROBE_OK modes={len(result['modes'])} "
        f"artifacts_retained={str(args.output_dir is not None).lower()}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
