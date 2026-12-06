#!/usr/bin/env python3
"""Генерує копію translator.zig зі скороченим набором таблиць.

Критерій 3 з #6383: програма, що вкладається в набір доменів, мусить дати
**той самий** потік тритів, що й з повним набором.

Використання:

    python3 scripts/translator_subset_check.py 2,3
    zig build-exe --dep translator -Mroot=scripts/translator_golden_tool.zig \
        -Mtranslator=translator_subset.zig -femit-bin=/tmp/tg_subset

Далі порівняти хеші з тими, що дає повний набір, на файлах із
docs/translator/DOMAIN-USAGE.tsv, чий доменний набір збігається з заданим.

На місці вилучених доменів лишається порожній рядок, а не зсув масиву:
D2 і D7 мають фіксовані індекси 1 і 6 у коді. Порожні таблиці пропускаються
доданою перевіркою `if (table.len == 0) continue;`.
"""
import sys
from pathlib import Path

keep = [int(x) for x in sys.argv[1].split(',')]
src = Path('translator.zig').read_text(encoding='utf-8')

start = src.index('const domain_tables = [_][]const u8{')
end = src.index('};', start) + 2

# Таблиці D2 і D7 мають фіксовані індекси 1 і 6 у коді, тому зберігаємо
# позиції: на місці вилучених доменів лишаємо порожній рядок.
lines = []
for d in range(1, 12):
    if d in keep:
        lines.append(f'    @embedFile("lib/domains/d{d}.lisp"),')
    else:
        lines.append('    "",')
new_array = 'const domain_tables = [_][]const u8{\n' + '\n'.join(lines) + '\n};'

# domainSurface пропускає порожні таблиці: додаємо перевірку.
patched = src[:start] + new_array + src[end:]
patched = patched.replace(
    "    for (domain_tables, 0..) |table, domain_index| {\n        if (domain_index == 1 or domain_index == 6) continue;",
    "    for (domain_tables, 0..) |table, domain_index| {\n        if (domain_index == 1 or domain_index == 6) continue;\n        if (table.len == 0) continue;",
    1,
)
Path('translator_subset.zig').write_text(patched, encoding='utf-8')
print('згенеровано з доменами:', keep)
