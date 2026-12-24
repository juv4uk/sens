#!/usr/bin/env python3
"""Перевірка походження згенерованих REA-прив'язок.

НАВІЩО
------
Генератор (`gen-bindings.py`) відмовляє прив'язці без доказу. Але згенерований
файл лежить у репозиторії й може розійтися зі своїм доказом: хтось відредагував
його вручну, або evidence.json змінився після генерації.

Цей чекер ловить саме це: для кожного файлу, позначеного як згенерований,
він перевіряє, що заголовок збігається з чинним доказом.

ПРАВИЛО
-------
Файл, що містить «ЗГЕНЕРОВАНО tools/rea», мусить мати в заголовку sha256 і
rea-прогін, які збігаються з одним із файлів у tools/rea/evidence/.

ВИКОРИСТАННЯ
------------
    python3 tools/rea/check-provenance.py
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE_DIR = Path(__file__).resolve().parent / "evidence"
SEARCH_ROOTS = [ROOT / "crates"]

MARKER = "ЗГЕНЕРОВАНО tools/rea/gen-bindings.py"
SHA_RE = re.compile(r"^//\s*sha256:\s*([0-9a-f]{64})\s*$", re.MULTILINE)
RUN_RE = re.compile(r"^//\s*REA-прогін:\s*(\S+)", re.MULTILINE)


def evidence_index() -> dict[str, dict]:
    """sha256 → запис доказу."""
    index: dict[str, dict] = {}
    if not EVIDENCE_DIR.is_dir():
        return index
    for path in sorted(EVIDENCE_DIR.glob("*.json")):
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            continue
        sha = (data.get("binary") or {}).get("sha256")
        if sha:
            index[sha] = {"path": path, "data": data}
    return index


def main() -> int:
    index = evidence_index()
    generated = [
        path
        for root in SEARCH_ROOTS
        if root.is_dir()
        for path in root.rglob("*.rs")
        if MARKER in path.read_text(encoding="utf-8", errors="replace")
    ]

    if not generated:
        print("REA-PROVENANCE: OK — згенерованих файлів немає, перевіряти нічого")
        return 0

    failures = 0
    for path in generated:
        rel = path.relative_to(ROOT)
        text = path.read_text(encoding="utf-8", errors="replace")

        sha_match = SHA_RE.search(text)
        run_match = RUN_RE.search(text)
        if not sha_match:
            print(f"REA-PROVENANCE: FAIL — {rel}: немає рядка sha256 у заголовку")
            failures += 1
            continue
        if not run_match:
            print(f"REA-PROVENANCE: FAIL — {rel}: немає ідентифікатора REA-прогону")
            failures += 1
            continue

        sha = sha_match.group(1)
        run_id = run_match.group(1)
        entry = index.get(sha)
        if entry is None:
            print(
                f"REA-PROVENANCE: FAIL — {rel}: sha256 {sha[:12]}… не має "
                f"доказу в tools/rea/evidence/"
            )
            failures += 1
            continue

        declared_run = (entry["data"].get("rea_run") or {}).get("id")
        if declared_run != run_id:
            print(
                f"REA-PROVENANCE: FAIL — {rel}: прогін {run_id!r} не збігається "
                f"з доказом {declared_run!r}"
            )
            failures += 1
            continue

        print(f"REA-PROVENANCE: OK — {rel} (sha {sha[:12]}…, прогін {run_id})")

    if failures:
        print(f"REA-PROVENANCE: FAIL — {failures} проблем")
        return 1
    print(f"REA-PROVENANCE: OK — {len(generated)} згенерованих файлів підтверджено")
    return 0


if __name__ == "__main__":
    sys.exit(main())
