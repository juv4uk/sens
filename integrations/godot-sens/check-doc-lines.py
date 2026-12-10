#!/usr/bin/env python3
"""Перевірка посилань file:line у документах Godot-інтеграції.

Навіщо: документи цього напряму спираються на конкретні рядки коду. Коли
код рухається, посилання тихо гниють, і документ починає стверджувати те,
чого вже немає. Цей скрипт ловить таке одразу.

    python3 integrations/godot-sens/check-doc-lines.py
"""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

# (файл, рядок, підрядок, який мусить бути в цьому рядку)
REFERENCES: list[tuple[str, int, str]] = [
    # G0-EMBEDDING-AUDIT.uk.md
    ("crates/sens-embed/src/lib.rs", 21, "SENS_EMBED_ABI_VERSION"),
    ("crates/sens-embed/src/lib.rs", 173, "sens_embed_abi_version"),
    ("crates/sens-embed/src/lib.rs", 186, "sens_embed_bind_host_handle"),
    ("crates/sens-embed/src/lib.rs", 225, "sens_embed_register_nullary"),
    ("crates/sens-embed/src/lib.rs", 269, "sens_embed_register_unary"),
    ("crates/sens-embed/src/lib.rs", 313, "sens_embed_session_new"),
    ("crates/sens-embed/src/lib.rs", 332, "sens_embed_eval"),
    ("crates/sens-embed/src/lib.rs", 357, "sens_embed_free_string"),
    ("crates/sens-embed/src/lib.rs", 371, "sens_embed_session_free"),
    ("crates/sens-embed/src/lib.rs", 424, "sens_embed_eval_binary"),
    ("crates/sens-embed/src/lib.rs", 505, "sens_embed_free_bits"),
    ("crates/sens/src/eval/capabilities.rs", 24, "pub type HostFn"),
    ("crates/sens/src/environment.rs", 108, "pub struct Environment"),
    ("crates/sens/src/environment.rs", 427, "with_host_capability_allowlist"),
    ("crates/sens/src/environment.rs", 540, "MAX_EVAL_DEPTH"),
    ("crates/sens-embed/src/lib.rs", 248, "define(surface"),
    # G3-DEVELOPER-EXPERIENCE.uk.md
    ("crates/sens-lsp/src/server.rs", 7, "publishDiagnostics"),
    ("crates/sens-lsp/src/server.rs", 70, "didOpen"),
    ("crates/sens-lsp/src/server.rs", 75, "completion"),
    ("crates/sens-lsp/src/server.rs", 400, "fn completion"),
    ("crates/sens-lsp/src/lib.rs", 3, "pub mod analysis"),
    ("crates/sens-lsp/src/analysis.rs", 40, "pub fn analyze"),
    ("crates/sens-lsp/src/analysis.rs", 124, "arity_diagnostics"),
    ("crates/sens-lsp/src/analysis.rs", 213, "symbol_occurrences"),
    ("crates/sens-lsp/src/analysis.rs", 315, "offset_to_position"),
    ("crates/sens/src/language_items.rs", 112, "pub fn language_items"),
    ("crates/sens-cli/src/main.rs", 904, "LSP mode"),
    ("crates/sens/src/eval/mod.rs", 151, "EvalResult"),
    ("crates/sens/src/error.rs", 112, "LanguageError"),
]


def main() -> int:
    failures = 0
    for path, line, needle in REFERENCES:
        full = ROOT / path
        if not full.exists():
            print(f"MISSING FILE {path}")
            failures += 1
            continue
        lines = full.read_text(encoding="utf-8").splitlines()
        if line > len(lines):
            print(f"OUT OF RANGE {path}:{line} (файл має {len(lines)} рядків)")
            failures += 1
            continue
        if needle not in lines[line - 1]:
            print(f"STALE {path}:{line} — очікували «{needle}», маємо «{lines[line-1].strip()[:60]}»")
            failures += 1

    if failures:
        print(f"\nDOC-LINES-STALE: {failures} з {len(REFERENCES)} посилань застаріли")
        return 1

    print(f"DOC-LINES-OK: {len(REFERENCES)} посилань вказують на очікувані рядки")
    return 0


if __name__ == "__main__":
    sys.exit(main())
