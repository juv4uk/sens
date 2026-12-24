# Domain Tables v1 — пропозиція самодостатньої SENS-readable драбини

**Статус:** DRAFT / NOT RATIFIED. Пов'язано з Contract 13 proposal та issue #6383.  
**Поточна база:** `lib/domains/d1.lisp` … `d11.lisp`.

## Проблема поточного формату

`domain-table-1` містить бітовий ключ і проєкційні колонки, але саме визначення функцій рознесене між `lib/core*.lisp`, `lib/surface/*definition*`, binding tables і механізмними каталогами. Host tooling окремо читає текстовий синтаксис таблиці. Отже, таблиця наразі не є самодостатнім executable knowledge object, який можна прочитати самим SENS.

## Цільовий запис

Ескіз нижче показує поля, а не ратифікований синтаксис:

```lisp
(domain-table-2
  (domain D3)
  (width 3)
  (entries
    (entry
      (key "100")
      (surface
        (укр "перше")
        (ук "перше")
        (san "ādi")
        (en "car")
        (lisp "CAR")
        (sym ":п"))
      (kind primitive)
      (law (ratified "D3:100" "law-id"))
      (definition ())
      (dependencies ())
      (admission
        (resident ratified)
        (callable ratified)
        (implemented verified)
        (executable verified)))))
```

### Поля та правила

| Поле | Обов'язковість | Правило |
|---|---|---|
| `domain`, `width` | кожна таблиця | сталі для всього файлу; width перевіряється за кожним ключем |
| `key` | кожен entry | тільки `0`/`1`, довжина рівно width; leading zeroes зберігаються |
| `surface` | кожен entry | повні затверджені колонки; порожня поверхня явна, не пропускається |
| `kind` | кожен entry | primitive/derived/structural/text-data/numeric-data |
| `law` | кожен entry | конкретний ratified law/evidence ID або NOT_VERIFIED |
| `definition` | кожен entry | SENS-native тіло або явне `()`; тіло саме собою не надає callability |
| `dependencies` | кожен entry | список exact domain-qualified dependencies без name-only links |
| `admission` | кожен entry | окремі resident/callable/implemented/executable стани |

Ніяка відсутня surface не стає автоматично alias. Жодна пара однакових рядків з різними domain/width не зливається.

## Перенесення визначень

Джерела-кандидати, які треба інвентаризувати й зіставляти, а не сліпо копіювати:

- `lib/core1.lisp`, `lib/core4.lisp` та інші активні Core профілі;
- `lib/surface/d5-definition-bindings.lisp`;
- `lib/surface/function-signatures.lisp`;
- definition/reuse registries, generated binding tables і domain-function discovery reports.

Для кожного тіла:
1. встановити точний ratified (domain,width,bits);
2. перевірити, що surface head відповідає тому самому запису;
3. зафіксувати dependencies у exact координатах;
4. перевірити відсутність host-only operation;
5. перенести SENS-native definition у entry;
6. зберегти початковий файл як migration input до завершення cutover;
7. запускати позитивний і негативний witness до/після переносу.

Якщо тіло не має доведеного exact identity або залежності не доступні — `definition ()` і статус `NOT_VERIFIED`, без fallback.

## Наявна основа self-reader

У `lib/repl-core.lisp` вже є SENS-native функції для обходу назв/кодів із переданої `domain-table-1`, вибору таблиці з каталогу і перевірки структури/полів. `scripts/check-trilingual-surface.lisp` також читає файли таблиць як дані SENS і перевіряє їх самим SENS. Формат v1 має розвинути ці механізми, а не створювати другу реалізацію.

## Self-reader

Сам SENS повинен:
- прочитати одну таблицю як звичайне структуроване значення;
- перевірити domain ID, ширину, повноту ключового простору де це вимагає ratification, duplicate keys та duplicate/ambiguous surfaces;
- витягнути поля без host JSON/YAML/Lisp parser як джерела семантики;
- повернути deterministic error з file/entry/span;
- працювати в обмежених ресурсах та відхиляти надмірний файл до необмеженої алокації.

Python/Rust/Zig/C scripts можуть генерувати, звіряти або тестувати, але не можуть бути єдиним читачем таблиці та не мають authority над значеннями.

## Migration and proof

- Старий `domain-table-1` лишається read-only migration input.
- Новий schema додається паралельно; спершу D1–D3, потім D4–D6, потім D7–D11.
- Для кожного домену будується machine-readable diff: rows, exact keys, surface cells, law refs, definitions, dependency edges.
- Acceptance: self-reader SENS прочитав таблицю; domain identity census незмінний; всі перенесені визначення мають свідків; нератифіковані/невизначені рядки не стали callable.
- Лише після повного coverage main profile перемикає читання на нові таблиці. Ніяких часткових silent fallbacks.

## CI manifest

YAML workflow/manifest лишається малим і декларативним: перелік доменів, paths, expected widths, commands і артефакти перевірки. Він не дублює самі записи і не містить law/definition payload. Основний CI має один job для self-reader та integrity, не окремий workflow на кожен домен.