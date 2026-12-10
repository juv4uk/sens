#!/usr/bin/env python3
"""Статична перевірка життєвого циклу ресурсів у мості `sens-godot`.

Місія вимагає «підтверджені error mapping, lifecycle і звільнення ресурсів».
Компілятора в середовищі немає, тому замість прогону — перевірка тексту на
чотири класичні дефекти FFI-моста:

1. **витік**: `Box::into_raw` без парного `Box::from_raw`;
2. **витік сесії**: `sens_embed_session_new` без `sens_embed_session_free`;
3. **подвійне звільнення**: після звільнення покажчик не обнулено;
4. **повторний вхід**: `self.session` переприсвоюється без перевірки, що
   попередня сесія вже звільнена.

Четвертий пункт — не теорія: `.gdextension` має `reloadable = true`, тож
`_ready` може виконатися вдруге без `_exit_tree`. Без охорони стара сесія
тече.

    python3 integrations/godot-sens/check-lifecycle.py
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "src" / "lib.rs"


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.DOTALL)
    return re.sub(r"//[^\n]*", "", text)


def main() -> int:
    if not SOURCE.exists():
        print(f"немає {SOURCE.relative_to(HERE.parents[1])}")
        return 1

    text = strip_comments(SOURCE.read_text(encoding="utf-8"))
    problems: list[str] = []

    allocations = len(re.findall(r"Box::into_raw", text))
    releases = len(re.findall(r"Box::from_raw", text))
    if allocations != releases:
        problems.append(
            f"Box::into_raw {allocations} раз(ів), Box::from_raw {releases} — "
            f"кожне виділення мусить мати парне звільнення"
        )

    news = len(re.findall(r"sens_embed_session_new\s*\(", text))
    frees = len(re.findall(r"sens_embed_session_free\s*\(", text))
    if news != frees:
        problems.append(
            f"sens_embed_session_new {news}, sens_embed_session_free {frees} — сесія тече"
        )

    # Після звільнення покажчик мусить стати null, інакше подвійне звільнення.
    for field in ("session", "context"):
        pattern = rf"self\.{field}\s*=\s*(?:std::ptr::)?null_mut\s*\(\s*\)"
        if not re.search(pattern, text):
            problems.append(
                f"після звільнення `{field}` не обнулюється — можливе подвійне звільнення"
            )

    # Повторний вхід: присвоєння сесії мусить бути захищене перевіркою.
    assign = re.search(r"self\.session\s*=\s*sens_embed_session_new", text)
    if assign:
        window = text[max(0, assign.start() - 700):assign.start()]
        # Охорона буває двох форм: вбудована перевірка на null або виклик
        # допоміжної функції звільнення, яка обнулює покажчики.
        guarded = (
            re.search(r"self\.session\.is_null\s*\(\s*\)", window)
            or re.search(r"if\s+!\s*self\.session\.is_null", window)
            or re.search(r"self\.release_\w+\s*\(\s*\)", window)
            or re.search(r"self\.free_\w+\s*\(\s*\)", window)
        )
        if not guarded:
            problems.append(
                "`self.session` переприсвоюється без перевірки, що попередня сесія "
                "вже звільнена — при повторному `_ready` (reloadable) стара сесія тече"
            )

    print(f"Box::into_raw / from_raw:      {allocations} / {releases}")
    print(f"session_new / session_free:    {news} / {frees}")

    if problems:
        print()
        for problem in problems:
            print(f"FAIL {problem}")
        print(f"\nLIFECYCLE-REJECTED: {len(problems)} проблем")
        return 1

    print("\nLIFECYCLE-OK: виділення парні, звільнення обнулюють, повторний вхід захищено")
    return 0


if __name__ == "__main__":
    sys.exit(main())
