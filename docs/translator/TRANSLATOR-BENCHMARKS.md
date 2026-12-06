# Методологія й результати бенчмарків SENS Translator

**Статус:** baseline та план; повний Translator benchmark ще не запускався  
**База:** juv4uk/sens@f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** інженер продуктивності; перевіряє незалежний критик

## 1. Висновок

Достовірного порівняння Zig Translator проти старої повної source-трансформації наразі немає. На HEAD f0951a1 окремий повний Zig source Translator не знайдений. Є Zig T5/T5M фізичні пакувальники, transport drivers та інші carrier експерименти. Вони не виконують ту саму роботу.

Статус source Translator A/B: **NOT_RUN: BLOCKED_TRANSLATOR_NOT_IMPLEMENTED**. Жоден speedup не заявляється.

## 2. Що вимірювали раніше

Наявний baseline від 2026-10-20 — механічний T5M Zig ↔ ASM тест. Перед таймінгом перевірено byte-exact parity. Мета — лише фізичний word→byte/byte→word шлях, не source parse, domain binding або SENS semantics.

| Слова | Операція | Zig p50 ns/op | ASM p50 ns/op |
|---:|---|---:|---:|
| 1 | encode | 52.5 | 35.6 |
| 1 | decode | 203.8 | 35.5 |
| 16 | encode | 507.6 | 588.1 |
| 16 | decode | 1559.7 | 570.5 |
| 128 | encode | 4005.7 | 3060.9 |
| 128 | decode | 10952.0 | 4174.1 |
| 1024 | encode | 27806.2 | 24181.6 |
| 1024 | decode | 72740.4 | 38365.0 |

Джерело: research/zig-codecs/t5m/RESULTS-2026-10-20.uk.md (blob 72208039fa4564bb2542cb2d1e98cc50daa1c005); runner research/zig-codecs/t5m/run_paired_bench.py (blob 92d37ed345a45f7fdd6185754729daae5edabd1a). Було 3 зовнішні пари, 15 сирих проб на клітинку. Rust-стовпець у цьому зрізі відсутній. RSS, allocations, cachegrind, startup і bootstrap CI — NOT_MEASURED.

Ці числа — лише transport baseline, не source Translator benchmark.

## 2.1 Пастка, без якої всі числа марні: алокатор

Виміряно на тому самому корпусі, той самий код:

| Алокатор | 3× alloc/free | `t5m.decode` |
| --- | ---: | ---: |
| `page_allocator` (mmap/munmap на кожен виклик) | **611 777 ns** | **642 µs** |
| `c_allocator` | **96 ns** | **9.6 µs** |

Різниця — **~90×**. Безалокаторний T5-BE3 на тих самих 205 байтах: 7 285 ns.

**Числа з різних документів репозиторію не порівнювані:** `t5m_bench.zig` і `t5/bench.zig`
міряні на `c_allocator`, а `bench_t5m.zig` і весь ABI — на `page_allocator`. Обидва підписані
«T5M Zig».

Тому в протоколі (§5) алокатор фіксується **в кожному рядку результату**. Порівняння без цього
безглузде, навіть якщо числа красиві.

Окремо: `bench_t5m_test.zig` — 7-рядкова заглушка з 0 тестів, а CI вважає її тестами. Ворота
перевіряють лише форму виводу, тож регресія в 10× пройде зеленим.

## 3. Реальний початковий корпус

Git tree SENS на HEAD f0951a1 містить 2339 .lisp файлів і 1621 .sens файлів; виявлено 1497 same-stem pairs та 842 .lisp без однойменного .sens. Це інвентар шляхів, не доказ валідності чи semantic parity.

Кандидати для першого corpus manifest:

| Клас | Source | SHA / bytes | .sens SHA / bytes | Призначення |
|---|---|---|---|---|
| Коротка | benchmarks/closures.lisp | fd10e23a0542f3f425abaf3f355688cdf712532d / 443 | ad88ddbf0865f9e2b425782f185d3afc460f3de6 / 158 | короткий source із замиканнями |
| Середня | benchmarks/arithmetic.lisp | 9e1c9f81df8c52c86118c7219813a2b588cb94ac / 2234 | 18aa6203f2c0f81ab770ccd5cae110908dc94d20 / 145 | реальні числові форми |
| Велика | lib/compiler-nucleus.lisp | 1beb73e7bce4543cffeb047e79552a169be77a10 / 54795 | b8692707b6a0950db0ff6301844120e24008ce5f / 37186 | вкладений compiler source |
| Дуже велика | lib/meta-eval.lisp | f25ab1cde63e43c694ed9e38e3de3170d04545d6 / 94970 | b6c9cf4956e958eb7b7df78f20192cddb9a42dc8 / 44670 | великий evaluator source |

Це кандидати, не certified goldens. Кожна пара має пройти чинний source→T5M маршрут, byte-exact comparison, незалежний canonical reader та semantic witness там, де він існує.

Додаткові cohorts: deep nesting, quoted data, dotted pairs, repeated heads, D7 text, exact numeric boundaries, maximum accepted source, malformed UTF-8/token/close/dot, unknown/ambiguous names. Negative cases вимірювати окремо.

## 4. Що порівнювати

| Варіант | Повна робота |
|---|---|
| Поточний Rust/SENS route | source bytes → parser/mixed exact-domain lowering → exact words → Zig T5M .sens |
| Новий Zig Translator | ті самі source bytes → exact words → той самий T5M writer → .sens |
| Legacy migration route | окремий migration-only baseline, лише якщо caller досі виконує ту саму роботу |
| Physical transport only | допоміжний baseline, ніколи не зараховувати як source Translator |

У ci-heavy.yml є адресна команда для D2 source pair:
~~~
cargo run --locked -p sens-cli --bin sens -- --t5m-pair lib/codec-d2.lisp lib/codec-d2.sens
~~~
Це один конкретний шлях, не загальна benchmark-команда.

T5M-only benchmark:
~~~
python3 research/zig-codecs/t5m/run_paired_bench.py --out-dir /tmp/sens-zig-asm-rust-t5m --pairs 3
~~~
Вимагає Linux x86_64, Zig 0.16.0, Rust/Cargo, assembler і libc. Це не source-translator speed test.

## 5. Протокол A/B

1. Зафіксувати manifest: source path/hash/bytes, очікуваний .sens hash/bytes, category, forms, max depth і expected reject category.
2. Обидва варіанти отримують однакові source bytes на одному runner/hardware profile.
3. До таймінгу довести exact word equality, physical byte equality та independent decode parity; RED означає BLOCKED_NO_TIMING.
4. Окремо вимірювати cold process startup, in-process transform, T5M pack, disk read/write і full end-to-end.
5. Виконати щонайменше 11 незалежних paired launches у збалансованому наперед визначеному AB/BA порядку.
6. Публікувати raw samples, environment, compiler flags/version, CPU/OS, source/result SHA, p50/p90 та bootstrap confidence interval.
7. Окремо виміряти allocations, bytes allocated, growth/reallocations і peak RSS.
8. Окремо виміряти invalid-input latency та error category.
9. Не порівнювати абсолютні секунди між різними CPU.
10. Не оцінювати енергію за TDP або використовувати CPU-package energy як процесну енергію.

Це відповідає AGENTS.md SENS: randomized balanced AB/BA, raw data, p50/p90, confidence intervals, block count і negative outcomes. benchmarks/measurement-triad/verdict.py використовує hierarchical paired bootstrap; це не точний Kalibera–Jones estimator.

## 6. Метрики

- Full end-to-end time програми.
- Власне source parsing/structural translation CPU time.
- T5M pack time.
- Startup/process init та build/JIT окремо.
- Throughput source bytes/s і exact words/s.
- Peak RSS та allocator high-water.
- Кількість allocations, bytes allocated, reallocations.
- Число проходів, source bytes scanned і bytes copied.
- Розмір exact word sequence та фізичного .sens.
- Повторюваність output SHA.
- Invalid-input time/error category.
- Scaling на великих програмах і граничній вкладеності.

## 7. Критерій приймання продуктивності

Не вводити довільний поріг на кшталт «30% швидше». Спочатку потрібна достовірна базова лінія.

Translator можна назвати суттєво швидшим лише коли:
- exact semantic/structural parity пройшов;
- paired confidence interval aggregate end-to-end speed ratio показує практично значуще покращення;
- ефект є на короткому, середньому й великому корпусі, не лише на мікрофрагменті;
- peak memory, failure behavior і cold startup не погіршилися неприйнятно;
- raw results відтворюються на тому самому hardware profile.

Після базового прогону критик пропонує поріг practical significance з даних і фіксує його до фінального A/B.

## 8. Поточний статус

| Пункт | Статус |
|---|---|
| Zig T5M physical benchmark | Є, датований результат 2026-10-20 |
| Zig whole-program Translator | Не знайдений у цьому HEAD |
| Source Translator A/B | NOT_RUN |
| Translator peak memory/allocations | NOT_MEASURED |
| Корпус | Кандидати знайдені; затвердженого manifest ще немає |
| Hardware-confirmed ranking | Не встановлений |

**Наступний відповідальний:** Zig-інженер створює executable Translator; інженер продуктивності фіксує manifest і raw runner. Жоден speedup не заявляється до цього.
