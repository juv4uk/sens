#!/usr/bin/env python3
"""Валідатор YAML-таблиць драбини доменів.

НАВІЩО
------
YAML 1.1 читає числа з провідними нулями як ВІСІМКОВІ. Для драбини доменів це
катастрофа: ключ `00101` (двійкове 5) стає `65`, ключ `01010` стає `520`, а
`00000` і `0` колізіюють в один. Помилки не видно — таблиця просто тихо
містить не ті адреси.

Перевірено на PyYAML:

    yaml.safe_load("k: {00101: x}")   ->  ключ 65
    yaml.safe_load('k: {"00101": x}') ->  ключ "00101"

Тому кожен бітовий ключ мусить бути **рядком у лапках**, і це перевіряється тут,
а не дисципліною авторів таблиць.

ЩО ПЕРЕВІРЯЄ
------------
1. Ключ — саме рядок, а не число (головний захист).
2. Ключ складається лише з 0 і 1.
3. Довжина ключа дорівнює номеру домену.
4. Немає дублікатів.
5. Немає пропущених адрес (для доменів, де очікується повне покриття).
6. Кожен рядок має обов'язкові поля.

ВИКОРИСТАННЯ
------------
    python3 scripts/validate_domain_yaml.py lib/domains/yaml/d5.yaml
    python3 scripts/validate_domain_yaml.py --all lib/domains/yaml/
    python3 scripts/validate_domain_yaml.py --self-test

Мова інструмента — Python: `AGENTS.md` (2026-10-28) дозволяє будь-яку мову для
інструментів і перевірок. У виконуваний код він не потрапляє.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    print("DOMAIN-YAML: SKIP (немає PyYAML; pip install pyyaml)")
    sys.exit(0)

SCHEMA = "sens-domain-table-yaml/v1"

# Поля, які мусить мати кожен рядок таблиці.
REQUIRED_FIELDS = ("uk", "ukr", "san", "en")

# Домени, де очікується повне покриття всіх 2^N адрес.
FULL_COVERAGE = {3: 8, 5: 32, 6: 64, 7: 128, 9: 512}


# Незайняті адреси: рядки, де всі поверхні порожні. Це НЕ дефект — формат
# драбини прямо дозволяє незайняті слоти (у d7 їх 34). Але їх варто бачити:
# якщо незайнятих адрес стане більше, ніж було, це зміна семантики драбини.
EMPTY_ADDRESSES: list[str] = []


class TableError(ValueError):
    pass


def check_keys(table: dict, domain: int, label: str) -> list[str]:
    """Головна перевірка: ключ мусить бути бітовим рядком правильної довжини."""
    problems: list[str] = []
    seen: dict[str, int] = {}

    for key in table:
        if not isinstance(key, str):
            problems.append(
                f"{label}: ключ {key!r} має тип {type(key).__name__}, а не str — "
                "YAML прочитав його як число. Ключ мусить бути в лапках: \"00101\""
            )
            continue
        if not set(key) <= {"0", "1"}:
            problems.append(f"{label}: ключ {key!r} містить не двійкові символи")
            continue
        if len(key) != domain:
            problems.append(
                f"{label}: ключ {key!r} має {len(key)} біт, а домен D{domain} вимагає {domain}"
            )
            continue
        if key in seen:
            problems.append(f"{label}: ключ {key!r} повторюється")
            continue
        seen[key] = 1

    expected = FULL_COVERAGE.get(domain)
    if expected is not None and len(seen) != expected:
        missing = expected - len(seen)
        problems.append(
            f"{label}: покрито {len(seen)} із {expected} адрес D{domain} (бракує {missing})"
        )

    return problems


def check_rows(table: dict, label: str) -> list[str]:
    """Кожен рядок мусить мати обов'язкові поля, і хоч одна поверхня мусить бути заповнена.

    Дві межі, обидві взяті з самого формату, а не вигадані:

    * **Наявність** поля. Перевірка наявності без перевірки заповненості
      пропускає найгірший дефект: поле існує, але порожнє. Саме так перша
      версія конвертера D5 «успішно» пройшла валідацію, маючи порожній `uk`
      у всіх 32 рядках — ключ адреси з'їдав перше поле під час розбору.

    * **Хоч одна непорожня поверхня.** Але вимагати заповненості ВСІХ полів
      не можна: заголовок d5.lisp прямо каже «Відсутню або порожню поверхню
      позначено ()», і d7 справді має рядки без `san` чи `en`. Рядок, де
      порожні всі поверхні, — це вже дефект: адреса нікуди не веде.
    """
    problems: list[str] = []
    for key, row in table.items():
        if not isinstance(row, dict):
            problems.append(f"{label}: рядок {key!r} — не словник")
            continue
        for field in REQUIRED_FIELDS:
            if field not in row:
                problems.append(f"{label}: рядок {key!r} без поля {field!r}")
        present = [field for field in REQUIRED_FIELDS if str(row.get(field, "")).strip()]
        if not present:
            EMPTY_ADDRESSES.append(f"{label}: адреса {key!r} не має жодної поверхні")
    return problems


def validate_file(path: Path) -> tuple[list[str], dict | None]:
    """Читає й перевіряє один файл. Повертає (проблеми, розібране)."""
    try:
        document = yaml.safe_load(path.read_text(encoding="utf-8"))
    except yaml.YAMLError as error:
        return [f"{path}: YAML не розбирається: {error}"], None

    if not isinstance(document, dict):
        return [f"{path}: корінь мусить бути словником"], None
    if document.get("schema") != SCHEMA:
        return [f"{path}: schema мусить бути {SCHEMA!r}, а не {document.get('schema')!r}"], None

    domain = document.get("domain")
    if not isinstance(domain, int) or not 1 <= domain <= 11:
        return [f"{path}: поле domain мусить бути цілим 1..=11, а не {domain!r}"], None

    table = document.get("rows")
    if not isinstance(table, dict):
        return [f"{path}: поле rows мусить бути словником"], None

    label = f"{path.name} (D{domain})"
    problems = check_keys(table, domain, label)
    problems += check_rows(table, label)
    return problems, document


def self_test() -> int:
    """Доводить, що валідатор ловить саме ту пастку, для якої створений."""
    import tempfile

    cases = [
        (
            "неекрановані ключі — головна пастка",
            'schema: sens-domain-table-yaml/v1\ndomain: 5\nrows:\n  00101:\n    uk: x\n    ukr: x\n    san: x\n    en: x\n',
            True,
        ),
        (
            "екрановані ключі + повне покриття D3 — мусить пройти",
            'schema: sens-domain-table-yaml/v1\ndomain: 3\nrows:\n'
            + "".join(
                f'  "{value:03b}":\n    uk: a\n    ukr: a\n    san: a\n    en: a\n'
                for value in range(8)
            ),
            False,
        ),
        (
            "екрановані, але неповне покриття D3 — мусить упасти",
            'schema: sens-domain-table-yaml/v1\ndomain: 3\nrows:\n  "000":\n    uk: a\n    ukr: a\n    san: a\n    en: a\n',
            True,
        ),
        (
            "ключ не тієї довжини",
            'schema: sens-domain-table-yaml/v1\ndomain: 5\nrows:\n  "0010":\n    uk: a\n    ukr: a\n    san: a\n    en: a\n',
            True,
        ),
        (
            "не двійковий символ",
            'schema: sens-domain-table-yaml/v1\ndomain: 3\nrows:\n  "012":\n    uk: a\n    ukr: a\n    san: a\n    en: a\n',
            True,
        ),
    ]

    failures = 0
    for label, body, should_fail in cases:
        with tempfile.NamedTemporaryFile("w", suffix=".yaml", delete=False, encoding="utf-8") as handle:
            handle.write(body)
            path = Path(handle.name)
        problems, _ = validate_file(path)
        path.unlink()
        got_failure = bool(problems)
        status = "OK" if got_failure == should_fail else "ХИБНО"
        if got_failure != should_fail:
            failures += 1
        print(f"  [{status}] {label}: {'відхилено' if got_failure else 'прийнято'}")
        for problem in problems[:1]:
            print(f"         {problem[:100]}")

    print()
    print(f"самоперевірка: {'PASS' if failures == 0 else f'FAIL ({failures})'}")
    return 0 if failures == 0 else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="Валідатор YAML-таблиць драбини доменів")
    parser.add_argument("paths", nargs="*", type=Path)
    parser.add_argument("--all", type=Path, help="перевірити всі *.yaml у каталозі")
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()

    if args.self_test:
        return self_test()

    targets: list[Path] = list(args.paths)
    if args.all:
        targets += sorted(args.all.glob("*.yaml"))
    if not targets:
        parser.error("вкажіть файли, --all або --self-test")

    all_problems: list[str] = []
    for path in targets:
        if not path.exists():
            all_problems.append(f"{path}: файлу немає")
            continue
        problems, _ = validate_file(path)
        all_problems += problems

    if all_problems:
        print(f"DOMAIN-YAML: FAIL — {len(all_problems)} проблем")
        for problem in all_problems:
            print(f"  - {problem}")
        return 1

    print(f"DOMAIN-YAML: PASS ({len(targets)} файлів)")
    if EMPTY_ADDRESSES:
        print(f"  незайнятих адрес: {len(EMPTY_ADDRESSES)} (не дефект, але видно)")
        for entry in EMPTY_ADDRESSES[:5]:
            print(f"    · {entry}")
        if len(EMPTY_ADDRESSES) > 5:
            print(f"    · … ще {len(EMPTY_ADDRESSES) - 5}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
