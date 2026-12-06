# Еквівалентність скороченого набору таблиць

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Критерій 3 з #6383:** для вибраного профілю й прийнятих ним джерел потік тритів зі скороченим набором таблиць побайтно збігається з потоком повного поточного Translator.

Це build-time subset experiment. Він перевіряє збереження спостережуваного виходу конкретного Translator snapshot, а не правильність семантики цього виходу й не runtime demand-loading.

**Дата:** 2026-12-07

## Зафіксовані входи виміру

| Вхід | Commit/blob SHA |
| :--- | :--- |
| База Translator | `main@8d25f384510b8fd1f29e82dc2761b80c10015b8f` |
| `translator.zig` | `e81739de3b63f120ecbedb2840ffe1df60f0ba47` |
| `scripts/translator_golden_tool.zig` | `339ec0f5374b1eb8ca57c496d76045685ff3f443` |
| `scripts/translator_subset_check.py` | `3ce34fbecacc2f44239226745ec81548db11e890` |
| `docs/translator/DOMAIN-USAGE.tsv` | `316e67962d624f0092668a9a2ea95ba940c06e0e` |

`DOMAIN-USAGE.tsv` містить 1 740 записів: **788** прийнятих виходів із доменним набором і **952** явні помилки трансляції. Для 952 відхилених джерел доменна потреба невідома (`UNKNOWN`), а не порожня.

Важлива межа: `translator.zig::buildDomainIndex()` навмисно пропускає D10 і D11. Тому жоден профіль, отриманий із ширин слів цього Translator, не може довести, що джерело не потребує D10/D11. Нуль цих доменів у TSV — властивість поточного resolver, не доказ непотрібності canonical tables.

## Метод

1. Для кожного прийнятого джерела береться спостережений доменний набір з pinned `DOMAIN-USAGE.tsv`.
2. `scripts/translator_subset_check.py <домени>` генерує тимчасову копію `translator.zig`, де payload таблиць поза профілем замінений на порожні рядки. Фіксовані індекси не зсуваються: зокрема D2 і D7 лишаються на позиціях 1 і 6.
3. Збираються full і subset golden runners; для файлів вибраного профілю порівнюються повні результати, включно з вихідними trit-stream hashes.

Порожні таблиці пропускаються під час побудови compile-time surface index через `if (table.len == 0) continue;`. Це експеримент зі скороченим **build-time набором**. Він не підключає `domain_stage.zig` або gzip decoder і не моделює runtime підвантаження.

## Результат

Перевірено **60 із 90 різних профілів**; для них:

| Показник | Значення |
| :--- | ---: |
| Прийняті файли в зафіксованому TSV | 788 |
| Профілі з порівнянням | **60 / 90** |
| Файли у перевірених профілях | **756 / 788 (95,9 %)** |
| Розбіжності вихідних hash | **0** |

У TSV є 62 профілі, що трапляються більш ніж в одному файлі, і 28 singleton-профілів. Отже формулювання «перевірено всі профілі з більш ніж одним файлом» було б неправильним: серед 30 неперевірених профілів залишилися два повторювані профілі — `2,7,8,9` (2 файли) і `2,8` (2 файли) — та 28 singleton-профілів (28 файлів). Разом це **32 прийняті джерела**, не охоплені цим виміром.

Найбільші перевірені профілі:

| Профіль | Файлів | Raw payload таблиць | Хеші |
| :--- | ---: | ---: | :--- |
| D1+D2+D3+D4+D7 | 164 | 16 923 Б | збігаються |
| D2+D3+D4+D7 | 82 | 16 238 Б | збігаються |
| **D2+D3** | 63 | **2 208 Б** | **збігаються** |
| D2+D3+D4 | 53 | 4 644 Б | збігаються |
| D1+D2+D3+D4 | 38 | 5 329 Б | збігаються |
| D2+D3+D4+D7+D8 | 36 | 61 554 Б | збігаються |

Для профілю D2+D3 ці 63 файли дали однаковий trit stream у full і subset build. Порівняння 2 208 Б та 662 233 Б стосується лише сумарного raw payload таблиць; це **не** вимір зменшення executable або RSS.

## Що це доводить — і чого не доводить

Для 756 прийнятих джерел, що належать до 60 перевірених профілів, вилучення невикористаних у цьому профілі table payloads на етапі збірки не змінило вихідний trit-stream hash у порівнянні з pinned full build. Це корисна передумова для подальшої роботи над loader, але не твердження про загальну семантичну правильність кожного виходу.

Цей результат **не доводить**:

- runtime demand-loading, gzip inflate, фізичне утримання таблиць в оптимізованому executable, скорочення bytes-read або peak RSS;
- еквівалентність усіх 788 прийнятих джерел: 32 файли з 30 профілів не ввійшли до вимірювання;
- будь-яку доменну потребу для 952 відхилених джерел;
- відсутність потреби в D10/D11: поточний compile-time resolver виключає їх із lookup;
- правильність порівнюваних trit streams відносно canonical laws або ратифікованої семантики.

Нуль розбіжностей означає тотожність двох збірок у цьому обмеженому експерименті, а не доказ того, що сама базова збірка семантично правильна.

## Відтворення одного профілю

```sh
ZIG=$(python3 -c 'import ziglang,os;print(os.path.join(os.path.dirname(ziglang.__file__),"zig"))')

# Full runner на зафіксованому Translator snapshot
$ZIG build-exe --dep translator -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator.zig -femit-bin=/tmp/tg_full

# Subset runner для профілю D2+D3
python3 scripts/translator_subset_check.py 2,3
$ZIG build-exe --dep translator -Mroot=scripts/translator_golden_tool.zig \
  -Mtranslator=translator_subset.zig -femit-bin=/tmp/tg_sub

# Передати шляхи як масив argv, без shell splitting/globbing
awk -F '\t' '$1 == "2,3" { print $2 }' docs/translator/DOMAIN-USAGE.tsv > /tmp/profile-paths.txt
mapfile -t corpus < /tmp/profile-paths.txt
bash scripts/compare-translator-builds.sh /tmp/tg_full /tmp/tg_sub "${corpus[@]}"
```

Для повного відтворення всіх 60 груп треба прогнати той самий цикл над кожним обраним профілем із pinned TSV. `compare-translator-builds.sh` відхиляє неповні/дубльовані записи та non-zero runner exits; звичайний `diff` без перевірки статусу процесів не є достатнім parity gate.

## Наступний окремий критерій

Після цього build-time experiment необхідно інтегрувати реальний runtime stage + inflate path у root Translator, зберегти canonical domain identity та довести full-vs-lazy byte-exact parity на кожному прийнятому джерелі. Це окремий критерій #6383; цей документ його не закриває.