#!/usr/bin/env python3
"""Генератор переносного двійкового подання таблиць драбини (формат SDB1).

НАВІЩО
------
Мета власника: «перекидаєм такі таблиці на ESP32 — і вона починає розуміти
все про нашу мову». Для цього таблиці мусять читатися на носії **без файлової
системи, без YAML-бібліотеки й без розпакувальника**.

ЧОМУ НЕ gzip
------------
gzip дає 22,8 КБ для назв, але вимагає inflate на пристрої: кілька кілобайт
коду й буфер у RAM. ESP32 має 4 МБ flash і 320 КБ SRAM — RAM дорожча.

Рішення взяте з історії Ліспів: **вектор у ROM, індексований кодом**. Адреса —
це індекс, пошук за O(1), нуль розбору, читання прямо з flash.

ФОРМАТ SDB1
-----------
    "SDB1"              4 Б  магія
    version             1 Б
    flags               1 Б  біт 0 — є тіла функцій
    domain-count        1 Б
    name-count          2 Б
    pool-size           4 Б
    pool                плоский пул назв (кожна через \0)
    pool-index          N × 4 Б, зсуви назв
    mechanisms          M × 4 Б (2 Б координата | 1 Б домен | 1 Б індекс назви механізму)
    routes              R × 4 Б (те саме для маршрутів)
    domains[count]      width(1) cells(2) table-offset(4)
    масиви доменів      cells × 2 Б, індекс назви; 0xFFFF = порожньо
    [тіла]              лише якщо біт 0 у flags: D × (2 Б координата | 1 Б домен | 4 Б зсув)
                        + самі тіла через \0

ШАРУВАННЯ: НАВІЩО
-----------------
Виміряно на реальних даних:

| шар | що дає | байт |
|---|---|---:|
| лексика (назви + координати) | розпізнати будь-яку людську назву | 161 406 |
| семантика (механізми + маршрути) | знати, що координата робить | **+295** |
| код (725 тіл) | виконувати, а не лише називати | **+246 956** |

Тіла важать у 800 разів більше за механізми. Пристрій, якому треба лише
РОЗПІЗНАТИ мову, не мусить тягнути 247 КБ тіл, які він не виконує.

Тому тіла — окремий шар за прапорцем, а не частина базового формату.

ЧОМУ ПУЛ ПЛОСКИЙ, А НЕ ПРЕФІКСНИЙ
--------------------------------
Перша версія стискала пул префіксами й давала 61 727 Б (−59 %). Але це
ламає головне: щоб дістати N-ну назву, треба розгорнути всі попередні.
Пошук стає O(n).

Пристрій розбирає КОЖЕН токен джерела — тисячі пошуків на програму.
O(n) на токен — це не повільніше, це непридатно.

Тому пул плоский, плюс таблиця зсувів: 148 081 Б, але пошук O(1) за зсувом
і O(log n) за назвою (двійковий пошук по впорядкованій таблиці зсувів).

Різниця — 86 КБ flash. На ESP32 це ніщо (запас 28×), а швидкість — усе.

ВИКОРИСТАННЯ
------------
    python3 scripts/build_device_tables.py
    python3 scripts/build_device_tables.py --verify
"""
from __future__ import annotations

import argparse
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from domain_row import split_row  # noqa: E402

try:
    import yaml
except ImportError:
    print("SDB1: SKIP (немає PyYAML)")
    sys.exit(0)

ROOT = Path(__file__).resolve().parents[1]
# ЄДИНЕ ДЖЕРЕЛО ТАБЛИЦЬ — `lib/domains/dN.yaml` (лінія A, уже на main).
# Раніше тут був `lib/domains/yaml/`, тобто ДРУГА КОПІЯ тих самих даних.
# Дві копії — це та сама вада, через яку 14 тіл із 725 обрізались:
# правиш одну, а читається інша.
YAML_DIR = ROOT / "lib" / "domains"
MAGIC = b"SDB1"
VERSION = 1
EMPTY = 0xFFFF
# Один запис механізму/маршруту: 2 Б координата + 1 Б домен + 2 Б індекс назви.
# `<HBH` без вирівнювання дає рівно 5 байтів — і саме на цій різниці
# (5 проти 4) перша версія збила зсуви на 27 байтів; асерт нижче її спіймав.
ENTRY_SIZE = 5


def load_mechanisms() -> list[tuple[int, str, str]]:
    """Механізми з Rust: координата D3 -> вид.

    Таблиця `lib/domains/dN.yaml` описує ЛИШЕ назви й семантику; що саме
    координата РОБИТЬ — оголошено в `eval/canon.rs`. Тому механізми беруться
    звідти, а не з таблиці: інакше два джерела розійшлися б.
    """
    source = ROOT / "crates" / "sens" / "src" / "eval" / "canon.rs"
    if not source.exists():
        return []
    text = source.read_text(encoding="utf-8")
    found: list[tuple[int, str, str]] = []
    # Групи регулярки: 1 — біти, 2 — номер домену, 3 — вид механізму.
    for bits, domain, kind in re.findall(
            r"0b([01]+)\s*=>\s*Some\(D(\d+)PrimitiveKind::(\w+)\)", text):
        found.append((int(domain), bits, kind))
    return found


def load_routes() -> list[tuple[int, str, str]]:
    """Маршрути D3 з Rust: SpecialForm чи ValueCall."""
    source = ROOT / "crates" / "sens" / "src" / "eval" / "canon.rs"
    if not source.exists():
        return []
    text = source.read_text(encoding="utf-8")
    block = re.search(r"fn route_kind_for_sid.*?\n}", text, re.S)
    if not block:
        return []
    routes: list[tuple[int, str, str]] = []
    for line in block.group(0).split("\n"):
        match = re.search(r"((?:0b[01]+\s*\|?\s*)+)=>\s*Some\(SidRouteKind::(\w+)\)", line)
        if not match:
            continue
        kind = match.group(2)
        for bits in re.findall(r"0b([01]+)", match.group(1)):
            routes.append((3, bits, kind))
    return routes


def parse_domain_table(path: Path) -> tuple[int, dict[str, str]]:
    """Розібрати `lib/domains/dN.yaml` у (домен, {координата: укр. назва}).

    ФОРМАТ ЦИХ ФАЙЛІВ — НЕ YAML, І ЦЕ ВАРТО ЗНАТИ.
    Рядки — це рядки з роздільником `|`:

        0000 | застосувати | застосувати | prayoga | apply | APPLY | "№" | call a... |

    Колонка `semantics` містить `: ` усередині тексту («evaluate a conditional: …»),
    тому `yaml.safe_load` на 4 із 11 файлів падає з `mapping values are not
    allowed here`. Генератор `.sx` цього не бачить, бо ріже по `|`.

    Тут читаємо так само, як генератор: по роздільнику, без YAML-бібліотеки.
    """
    text = path.read_text(encoding="utf-8")
    domain_match = re.search(r"^domain:\s*(\d+)", text, re.M)
    if not domain_match:
        raise ValueError(f"{path.name}: немає рядка `domain:`")
    domain = int(domain_match.group(1))

    width = domain
    names: dict[str, str] = {}
    for line in text.split("\n"):
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "|" not in stripped:
            continue
        cells = [cell.strip() for cell in split_row(stripped)]
        bits = cells[0]
        if not bits or set(bits) - {"0", "1"} or len(bits) != width:
            continue
        # колонки: bits | ук | укр | san | en | lisp | sym | semantics | def
        name = cells[1] if len(cells) > 1 else ""
        if not name and len(cells) > 2:
            name = cells[2]
        if name:
            names[bits] = name
    return domain, names


def load_tables() -> tuple[dict[int, dict[str, str]], list[tuple[int, str, str]],
                           list[tuple[int, str, str]]]:
    """Повертає (домен -> назви, механізми, маршрути).

    Механізми й маршрути беруться з Rust-коду: вони там оголошені, і таблиця
    мусить з ними збігатися.
    """
    tables: dict[int, dict[str, str]] = {}
    for path in sorted(YAML_DIR.glob("d*.yaml")):
        domain, names = parse_domain_table(path)
        tables[domain] = names
    return tables, load_mechanisms(), load_routes()


def _old_load_tables() -> tuple[dict[int, dict[str, str]], list[tuple[int, str, str]],
                                list[tuple[int, str, str]]]:
    """Повертає (домен -> назви, механізми, маршрути).

    Механізм каже, ЩО координата робить; маршрут — ЯК її викликати.
    Обидва — семантика мови, і обидва мусять бути на пристрої: без них він
    знає назви, але не знає, що з ними робити.
    """
    tables: dict[int, dict[str, str]] = {}
    mechanisms: list[tuple[int, str, str]] = []
    routes: list[tuple[int, str, str]] = []
    for path in sorted(YAML_DIR.glob("d*.yaml")):
        document = yaml.safe_load(path.read_text(encoding="utf-8"))
        domain = document["domain"]
        tables[domain] = {
            key: (row.get("uk") or "") for key, row in document["rows"].items()
        }
        for key, entry in (document.get("mechanisms") or {}).items():
            mechanisms.append((domain, key, entry["kind"]))
        for key, entry in (document.get("routes") or {}).items():
            routes.append((domain, key, entry["kind"]))
    return tables, mechanisms, routes


def load_bodies() -> list[tuple[int, str, str]]:
    """Тіла визначень: (домен, координата, тіло).

    ТІЛА БЕРУТЬСЯ З ПЕРШОДЖЕРЕЛА `lib/`, А НЕ З КОЛОНКИ `def`.

    Колонка `def` у `lib/domains/dN.yaml` існує, але заповнена лише в 4 рядках
    із 2 558. Тримати 725 тіл у другій копії таблиці — це та сама вада, через
    яку 14 тіл обрізались. Тому тіла витягуються з `lib/*.lisp` тим самим
    кодом, що й у `migrate_definitions_to_yaml.py`, і прив'язуються до
    координати через таблицю (ім'я -> координата).
    """
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from migrate_definitions_to_yaml import collapse, index_definitions  # noqa: E402

    definitions = index_definitions()
    if not definitions:
        return []

    bodies: list[tuple[int, str, str]] = []
    for path in sorted(YAML_DIR.glob("d*.yaml")):
        domain, names = parse_domain_table(path)
        for bits, name in names.items():
            if name not in definitions:
                continue
            source_file, body = definitions[name]
            collapsed = collapse(body)
            if collapsed:
                bodies.append((domain, bits, collapsed))
    return bodies


def build_pool(names: list[str]) -> tuple[bytes, list[int], dict[str, int]]:
    """Плоский пул + таблиця зсувів. Повертає (байти, зсуви, назва -> зсув).

    Плоский, а не префіксний, навмисно: префіксне стиснення дає −59 %, але
    робить доступ до N-ї назви O(n) — треба розгорнути всі попередні. Пристрій
    розбирає кожен токен джерела, тож O(n) на токен непридатне.
    """
    offsets: dict[str, int] = {}
    index: list[int] = []
    out = bytearray()
    for name in names:
        offsets[name] = len(out)
        index.append(len(out))
        out.extend(name.encode("utf-8"))
        out.append(0)
    return bytes(out), index, offsets


def _build_bodies(definitions: list[tuple[int, str, str]], start: int):
    """Тіла як один блок + зсуви кожного. Окремо — щоб `build` лишався читаним."""
    blob = bytearray()
    offsets: list[int] = []
    for _domain, _key, body in definitions:
        offsets.append(start + len(blob))
        blob.extend(body.encode("utf-8"))
        blob.append(0)
    return bytes(blob), offsets


def _build_arrays(tables: dict[int, dict[str, str]], name_index: dict[str, int],
                  start: int) -> tuple[list[bytes], list[int]]:
    """Масиви доменів + їхні зсуви. Кожна комірка — індекс назви."""
    blobs: list[bytes] = []
    offsets: list[int] = []
    cursor = start
    for domain in sorted(tables):
        table = tables[domain]
        array = [EMPTY] * (1 << domain)
        for key, name in table.items():
            if name:
                array[int(key, 2)] = name_index[name]
        offsets.append(cursor)
        blob = b"".join(struct.pack("<H", value) for value in array)
        blobs.append(blob)
        cursor += len(blob)
    return blobs, offsets


def build(tables: dict[int, dict[str, str]],
          mechanisms: list[tuple[int, str, str]] | None = None,
          routes: list[tuple[int, str, str]] | None = None,
          definitions: list[tuple[int, str, str]] | None = None) -> bytes:
    """Побудувати SDB1.

    ПОРЯДОК СЕКЦІЙ ВАЖЛИВИЙ і зафіксований явно, щоб зсуви не «плавали»:

        [0]  фіксований заголовок  19 Б
        [1]  заголовки доменів     11 × 7 Б
        [2]  пул назв
        [3]  таблиця зсувів        N × 4 Б
        [4]  механізми             M × 5 Б
        [5]  маршрути              R × 5 Б
        [6]  тіла (якщо увімкнені): таблиця D × 7 Б + самі тіла
        [7]  масиви доменів

    Заголовки доменів ідуть ПЕРЕД пулом навмисно: тоді їхня позиція залежить
    лише від фіксованого заголовка, а не від розміру пулу.

    ТІЛА — ОКРЕМИЙ ШАР. Виміряно: лексика 161 КБ, семантика +442 Б,
    тіла +247 КБ. Пристрій, якому треба лише РОЗПІЗНАТИ мову, не тягне
    247 КБ, які він не виконує. Тому тіла — за прапорцем, а не завжди.
    """
    mechanisms = mechanisms or []
    routes = routes or []
    definitions = definitions or []
    with_bodies = bool(definitions)

    names = sorted({name for table in tables.values() for name in table.values() if name}
                   | {kind for _, _, kind in mechanisms}
                   | {kind for _, _, kind in routes})
    pool, index, _offsets = build_pool(names)
    name_index = {name: position for position, name in enumerate(names)}
    domains = sorted(tables)

    fixed = 19   # 15 базових + 4 на зсув даних тіл
    index_start = fixed + len(domains) * 7 + len(pool)
    mech_start = index_start + len(index) * 4
    route_start = mech_start + len(mechanisms) * ENTRY_SIZE
    bodies_table_start = route_start + len(routes) * ENTRY_SIZE
    bodies_data_start = bodies_table_start + (len(definitions) * 7 if with_bodies else 0)

    bodies_blob, body_offsets = _build_bodies(definitions, bodies_data_start)
    arrays_start = bodies_data_start + len(bodies_blob)
    array_blobs, array_offsets = _build_arrays(tables, name_index, arrays_start)
    cursor = arrays_start + sum(len(blob) for blob in array_blobs)

    out = bytearray()
    out.extend(MAGIC)
    out.append(VERSION)
    out.append(0b1 if with_bodies else 0)
    out.append(len(domains))
    out.extend(struct.pack("<H", len(index)))
    out.extend(struct.pack("<I", len(pool)))
    out.append(len(mechanisms))
    out.append(len(routes))
    out.extend(struct.pack("<I", bodies_data_start if with_bodies else 0))

    for domain, offset in zip(domains, array_offsets):
        out.extend(struct.pack("<BHI", domain, 1 << domain, offset))

    out.extend(pool)
    for offset in index:
        out.extend(struct.pack("<I", offset))
    for domain, key, kind in mechanisms:
        out.extend(struct.pack("<HBH", int(key, 2), domain, name_index[kind]))
    for domain, key, kind in routes:
        out.extend(struct.pack("<HBH", int(key, 2), domain, name_index[kind]))

    if with_bodies:
        for (domain, key, _body), offset in zip(definitions, body_offsets):
            out.extend(struct.pack("<HBI", int(key, 2), domain, offset))
        out.extend(bodies_blob)

    for blob in array_blobs:
        out.extend(blob)

    if len(out) != cursor:
        raise AssertionError(f"розрахунок зсувів хибний: {len(out)} != {cursor}")
    return bytes(out)


def read_name(pool: bytes, offset: int) -> str:
    """Прочитати назву з ПЛОСКОГО пулу за зсувом — O(1)."""
    end = pool.index(0, offset)
    return pool[offset:end].decode("utf-8")


def read(blob: bytes) -> dict[int, dict[str, str]]:
    """Прочитати SDB1 назад у таблиці — для перевірки round-trip."""
    if blob[:4] != MAGIC:
        raise ValueError("не SDB1")
    version = blob[4]
    if version != VERSION:
        raise ValueError(f"версія {version}")
    count = blob[6]
    name_count = struct.unpack("<H", blob[7:9])[0]
    pool_size = struct.unpack("<I", blob[9:13])[0]
    mechanism_count = blob[13]
    route_count = blob[14]
    # [15..19] — зсув даних тіл. `read()` читає ЛИШЕ таблиці, тож він тут
    # не потрібен. Тіла перевіряються окремо: verify_bodies_parse у конвеєрі
    # і C-читач sens_core.h на реальних блобах.

    # [1] заголовки доменів — одразу після фіксованого заголовка
    headers = []
    cursor = 19
    for _ in range(count):
        width, cells, offset = struct.unpack("<BHI", blob[cursor:cursor + 7])
        headers.append((width, cells, offset))
        cursor += 7

    # [2] пул, [3] індекс, [4] механізми, [5] маршрути
    pool = blob[cursor:cursor + pool_size]
    cursor += pool_size
    offsets = [struct.unpack("<I", blob[cursor + i * 4:cursor + i * 4 + 4])[0]
               for i in range(name_count)]
    names = [read_name(pool, offset) for offset in offsets]
    cursor += name_count * 4 + (mechanism_count + route_count) * ENTRY_SIZE

    result: dict[int, dict[str, str]] = {}
    for width, cells, offset in headers:
        table: dict[str, str] = {}
        for position in range(cells):
            value = struct.unpack("<H", blob[offset + position * 2:offset + position * 2 + 2])[0]
            if value != EMPTY:
                table[f"{position:0{width}b}"] = names[value]
        result[width] = table
    return result


def main() -> int:
    parser = argparse.ArgumentParser(description="Генератор SDB1 — переносних таблиць")
    parser.add_argument("--out", type=Path, default=ROOT / "lib" / "domains" / "device" / "tables.sdb")
    parser.add_argument("--verify", action="store_true")
    parser.add_argument("--with-bodies", action="store_true",
                        help="включити шар тіл функцій (+247 КБ)")
    args = parser.parse_args()

    tables, mechanisms, routes = load_tables()
    bodies = load_bodies() if args.with_bodies else []
    blob = build(tables, mechanisms, routes, bodies)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(blob)

    names = sum(len(table) for table in tables.values())
    print(f"доменів: {len(tables)}   назв: {names}")
    print(f"механізмів: {len(mechanisms)}   маршрутів: {len(routes)}")
    print(f"тіл: {len(bodies)}" + ("" if bodies else "  (шар вимкнено)"))
    print(f"розмір SDB1: {len(blob):,} Б")
    print(f"  flash ESP32 (4 МБ): запас {4194304/len(blob):.0f}×")
    print(f"  SRAM  ESP32 (320 КБ): запас {327680/len(blob):.1f}×")

    if args.verify:
        restored = read(blob)
        problems = 0
        for domain, table in tables.items():
            got = restored.get(domain, {})
            expected = {key: name for key, name in table.items() if name}
            if got != expected:
                problems += 1
                missing = set(expected) - set(got)
                extra = set(got) - set(expected)
                wrong = [k for k in set(got) & set(expected) if got[k] != expected[k]]
                print(f"  [FAIL] D{domain}: бракує {len(missing)}, зайвих {len(extra)}, "
                      f"розбіжних {len(wrong)}")
                for key in list(wrong)[:2]:
                    print(f"         {key}: чекали {expected[key]!r} отримали {got[key]!r}")
            else:
                print(f"  [OK] D{domain}: {len(expected)} назв відтворено")
        print()
        print(f"SDB1 ROUND-TRIP: {'PASS' if problems == 0 else f'FAIL ({problems})'}")
        return 0 if problems == 0 else 1

    return 0


if __name__ == "__main__":
    sys.exit(main())
