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
D2 і D7 мають фіксовані індекси 1 і 6 у коді.

**Про `if (table.len == 0) continue;` — чесно.** Ця перевірка додається як
запобіжник, але вона **не є тим, що пропускає порожні таблиці**: у
`translator.zig` внутрішній цикл має вигляд `while (line_start < table.len)`,
тож для порожньої таблиці він і так не виконується жодного разу.

Виміряно: збірка без цього рядка дає **той самий** вивід на тих самих файлах.
Тобто раніше, коли `str.replace` тихо не вставляв перевірку, хеші не різнилися —
реальна шкода була не в неправильному потоці тритів, а в тому, що інструмент
**вдавав успіх**, і наступна справжня розбіжність пройшла б непоміченою.
Тепер замість тиші — голосна відмова.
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

# Вставляємо пропуск порожніх таблиць ПІСЛЯ того continue, який уже є в циклі.
# Раніше тут був str.replace із захардкодженою умовою
# `if (domain_index == 1 or domain_index == 6) continue;`. Коли translator.zig
# отримав `or domain_index >= 9`, шаблон перестав збігатися — і replace тихо
# нічого не зробив: згенерований subset індексував порожні таблиці, а скрипт
# друкував «згенеровано». Тепер шукаємо цикл структурно й падаємо голосно.
loop_marker = '    for (domain_tables, 0..) |table, domain_index| {'
guard = '        if (table.len == 0) continue;'

loop_at = patched.find(loop_marker)
if loop_at < 0:
    sys.exit(
        'ПОМИЛКА: не знайдено цикл `for (domain_tables, 0..)` у translator.zig. '
        'Шаблон застарів — оновіть scripts/translator_subset_check.py, '
        'а не покладайтеся на мовчазний no-op.'
    )
continue_at = patched.find('continue;', loop_at)
if continue_at < 0:
    sys.exit(
        'ПОМИЛКА: у циклі `for (domain_tables, 0..)` немає жодного `continue;` — '
        'нема після чого вставити пропуск порожніх таблиць.'
    )
insert_at = continue_at + len('continue;')
patched = patched[:insert_at] + '\n' + guard + patched[insert_at:]

if patched.count(guard) != 1:
    sys.exit(
        f'ПОМИЛКА: пропуск порожніх таблиць вставлено {patched.count(guard)} разів, '
        'очікували рівно один.'
    )
Path('translator_subset.zig').write_text(patched, encoding='utf-8')
print('згенеровано з доменами:', keep)
