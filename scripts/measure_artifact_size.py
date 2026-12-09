#!/usr/bin/env python3
"""Міряє, наскільки стиснення таблиць зменшує РЕАЛЬНИЙ бінарник.

`DOMAIN-STAGE-MEASUREMENTS.tsv` дає розміри даних (662 233 → 97 310 Б). Це не
те саме, що розмір артефакту: до нього входить код, і частка даних у ньому
залежить від режиму оптимізації.

Скрипт збирає два однакові бінарники — один вбудовує сирі таблиці, другий
стиснуті — і порівнює розмір файлу.

Запуск:  python3 scripts/measure_artifact_size.py
Потрібен `zig` 0.16.0 у PATH (або `pip install ziglang==0.16.0`).
"""
import gzip
import shutil
import subprocess
import tempfile
from pathlib import Path

DOMAINS = Path("lib/domains")
MODES = ("ReleaseSmall", "ReleaseFast", "ReleaseSafe")

RAW_MAIN = """const std = @import("std");
const t = [_][]const u8{
__FILES__
};
pub fn main() !void {
    var sum: usize = 0;
    for (t) |x| {
        for (x) |b| sum +%= b;
    }
    std.debug.print("{d}\\n", .{sum});
}
"""


def zig() -> str:
    found = shutil.which("zig")
    if found:
        return found
    try:
        import os

        import ziglang  # noqa: F401

        return os.path.join(os.path.dirname(ziglang.__file__), "zig")
    except ImportError:
        raise SystemExit("Немає zig: встановіть `pip install ziglang==0.16.0`")


def main() -> None:
    toolchain = zig()
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        raw_files = []
        packed_files = []
        for number in range(1, 12):
            source = DOMAINS / f"d{number}.lisp"
            data = source.read_bytes()
            (work / f"d{number}.lisp").write_bytes(data)
            (work / f"d{number}.gz").write_bytes(
                gzip.compress(data, compresslevel=9, mtime=0)
            )
            raw_files.append(f'    @embedFile("d{number}.lisp"),')
            packed_files.append(f'    @embedFile("d{number}.gz"),')

        (work / "raw.zig").write_text(RAW_MAIN.replace("__FILES__", "\n".join(raw_files)), encoding="utf-8")
        (work / "packed.zig").write_text(RAW_MAIN.replace("__FILES__", "\n".join(packed_files)), encoding="utf-8")

        print(f"{'mode':<14}{'raw':>12}{'packed':>12}{'saved':>12}{'percent':>10}")
        for mode in MODES:
            sizes = {}
            for name in ("raw", "packed"):
                binary = work / name
                result = subprocess.run(
                    [toolchain, "build-exe", "-O", mode, f"{name}.zig"],
                    cwd=work,
                    capture_output=True,
                    text=True,
                )
                if result.returncode != 0:
                    raise SystemExit(f"zig не зібрав {name} {mode}:\n{result.stderr}")
                sizes[name] = binary.stat().st_size
            saved = sizes["raw"] - sizes["packed"]
            percent = saved * 100 // sizes["raw"]
            print(
                f"{mode:<14}{sizes['raw']:>12}{sizes['packed']:>12}"
                f"{saved:>12}{str(percent) + '%':>10}"
            )


if __name__ == "__main__":
    main()
