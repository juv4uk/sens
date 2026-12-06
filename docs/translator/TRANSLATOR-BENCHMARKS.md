# Методологія й результати бенчмарків SENS Translator

- **Статус:** baseline та план; повний Translator benchmark ще не запускався
- **База:** juv4uk/sens@cbd699f58a88d81042ca2c5a4958a8ddbe174785
- **Відповідальний:** інженер продуктивності; перевіряє незалежний критик

## 1. Висновок

Достовірного Rust/Zig source Translator benchmark наразі немає. На поточному `HEAD` існує root `translator.zig`: він читає людську українську проєкцію та видає логічні трити, але лишається frontend prototype, а не повний typed ProgramTranslator чи фізичний `.sens` writer. Окремий `research/zig-codecs/translator.zig` усе ще лише перетворює готовий BitView у T5M; це інша робота.

Статус source Translator A/B: **NOT_RUN: Rust/Zig parity не підтверджено**. Жоден speedup не заявляється; доданий у `benchmarks/translator-rust/` кандидат ще потребує фактичної збірки та corpus parity.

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
| Поточний людський baseline | `sens --t5m-mint-pair <source.lisp> <output.sens> [--binding-source <bindings.lisp> ...]`: цілий human source + binding sources → SENS reader/resolver/Core session → typed exact words → Zig T5M encode/decode → `.sens` + extensionless exact-bit view |
| Root Zig frontend prototype | human source bytes → logical trits; не формує typed program чи `.sens` |
| Незалежний Rust frontend candidate | той самий підтримуваний source зріз → logical trits; ще не перевірений порівняльним запуском |
| Historical Python migration route | окремий migration-only comparand; не підміняє current human-source baseline і не є production dependency |
| Physical transport only | допоміжний baseline, ніколи не зараховувати як source Translator |

### Поточний human-source baseline

~~~sh
target/debug/sens --t5m-mint-pair SOURCE.lisp OUTPUT.sens [--binding-source BINDING.lisp ...]
~~~

Це реальна команда поточного `.lisp → .sens + visible view` шляху в `crates/sens-cli/src/main.rs` blob `c2a01d6ccdc02348a8db3e64f2a5d3cba16ce0fd`. Вона викликає `repl::mint_t5m_source_pair_with_bindings_profile` у `crates/sens-cli/src/repl.rs` blob `8c99dde8dd830045f00421bb640d6db7588f65ec`, створює Core4-backed SENS session, попередньо завантажує всі передані `--binding-source`, а далі робить source parse/resolution/lowering і чинний Zig T5M round-trip. `write_new_t5m_pair()` створює `.sens` та extensionless view через `create_new`; для кожного повтору потрібний окремий свіжий output path, без видалення або перезапису tracked artifacts.

Це baseline поточного людського source route, а не майбутня Zig-only реалізація: Rust наразі бере участь у reader/resolver/evaluator path. Для чесного A/B потрібно pin-ити source SHA, кожний binding-source SHA, SENS CLI build/toolchain SHA і profile/session. Якщо файл використовує зовнішні визначення, їхні джерела мають бути однаковими для old/new; інакше вимір буде різних програм.

`sens-trit encode` не є цим baseline: його input — уже видимі exact binary words (`parse_binary_source_words`), тобто BitView→T5M. Він придатний лише для окремого transport microbenchmark. Не подавати його як human `.lisp` source translator.

Не використовувати `lib/domains/*.lisp` як executable benchmark input: це domain-table data, не програма. У corpus мають входити лише перевірені executable `.lisp` програми з повним переліком bindings.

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
5. Виконати 21 незалежний paired run у наперед зафіксованому збалансованому ABBA порядку.
6. Публікувати raw samples, environment, compiler flags/version, CPU/OS, source/binding/output SHA, p50/p95 та bootstrap confidence interval.
7. Окремо виміряти allocations, bytes allocated, growth/reallocations і peak RSS.
8. Окремо виміряти invalid-input latency та error category.
9. Не порівнювати абсолютні секунди між різними CPU.
10. Не оцінювати енергію за TDP або використовувати CPU-package energy як процесну енергію.

Це відповідає #6359: 21 paired run у balanced ABBA, raw data, p50/p95, confidence intervals, block count і negative outcomes. benchmarks/measurement-triad/verdict.py використовує hierarchical paired bootstrap; це не точний Kalibera–Jones estimator.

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

Чинна вимога #6359 для default cutover: мінімум 2× median throughput gain, ціль — 4×. Це ще не доведений результат; спочатку потрібна достовірна baseline та parity.

Translator можна назвати суттєво швидшим лише коли:
- exact semantic/structural parity пройшов;
- 21 paired ABBA runs підтверджують щонайменше 2× median end-to-end throughput gain на pinned representative corpus; 4× залишається ціллю;
- ефект є на короткому, середньому й великому корпусі, не лише на мікрофрагменті;
- peak memory, failure behavior і cold startup не погіршилися неприйнятно;
- raw results відтворюються на тому самому hardware profile.

Після базового прогону критик пропонує поріг practical significance з даних і фіксує його до фінального A/B.

## 8. Поточний статус

| Пункт | Статус |
|---|---|
| Zig T5M physical benchmark | Є, датований результат 2026-10-20 |
| Root Zig source frontend | Є; logical-trits prototype, не whole-program physical translator |
| Незалежний Rust frontend | Реалізацію додано; збірка та parity не виконані |
| Source Translator A/B | NOT_RUN |
| Translator peak memory/allocations | NOT_MEASURED |
| Корпус | Кандидати знайдені; затвердженого manifest ще немає |
| Hardware-confirmed ranking | Не встановлений |

**Наступний крок:** перевірити Rust-кандидат у pinned середовищі проти root Zig frontend на спільному позитивному/негативному corpus; лише після exact parity планувати окремий benchmark. Жоден speedup не заявляється до цього.


## 9. Додатковий вимірювальний аудит на 2026-12-06

Джерело: docs/research/translator-speed-2026-12-06.uk.md, blob 624265b7b3a607a98ff999bfac9474ba5e70bc23. Нових прогонів у цьому аудиті не запускали.

- Process-per-call source-команда на фікстурах 17–166 bytes показує приблизно 2.5 ms median; час майже не залежить від розміру. Це переважно fork + exec + I/O + stdout, а не ціна самої трансляції.
- sens-trit encode median 2.55 ms, sens-trit open 2.43 ms та sens-exec 2.93 ms — process-level measurements, не throughput source Translator.
- Warm execution ~10.7 μs/op та cold decode+parse+execute ~205 μs/op у physical-sens — runtime/physical path, не source→.sens translator.
- 2.2× cold / 1.9× warm проти Python µCPU вимірює bytes→words→parse→execute на мікрофікстурах, не translator speedup.
- Найбільша фікстура старої translator source-команди — лише 166 bytes; це приблизно у 3000 разів менше за lib/core4.lisp (527893 bytes). Продуктивність на реальних великих програмах лишається невідомою.
- Старе 1.56× співвідношення з translator_bench.zig відкликано: вимір нового шляху помилково включав попередній old-path run. До виправлення окремих timer start/end, logical trit counter, resize/remap allocator counters та raw paired results не публікувати навіть негативний speed ratio.

### Реальні кандидати для pinned corpus на поточному main

| Source | SHA | Bytes | Наявний same-stem physical file | SHA / bytes |
|---|---|---:|---|---|
| lib/compiler-nucleus.lisp | 1beb73e7bce4543cffeb047e79552a169be77a10 | 54795 | lib/compiler-nucleus.sens | b8692707b6a0950db0ff6301844120e24008ce5f / 37186 |
| lib/core4.lisp | 1c1c2e396b384676e643e14997bf52c7e9bec619 | 527893 | lib/core4.sens | 4f0a39c61e5738cb37485e8e44a74c4d4e78e353 / 285258 |
| lib/meta-eval.lisp | f25ab1cde63e43c694ed9e38e3de3170d04545d6 | 94970 | lib/meta-eval.sens | b6c9cf4956e958eb7b7df78f20192cddb9a42dc8 / 44670 |
| tests/fixtures/semantic/core-universal-v1.lisp | c8ad32521515e8e2098e6023c796fde4da4a21bc | 3426 | same-stem .sens | absent |

Це corpus candidates, не accepted goldens: класифікувати кожну source program як виконувану чи data/metadata, потім перевірити exact output та independent reader. Не зараховувати наявність same-stem .sens як parity evidence.

### Default cutover criterion з #6359

- 21 незалежний paired run у balanced ABBA order;
- exact semantic + physical parity перед будь-яким таймінгом;
- мінімум 2× median throughput gain для default cutover; ціль 4×;
- окремо cold/warm, startup/transform/T5M/full end-to-end;
- p50/p95, programs/s, source-bytes/s, CPU time, peak RSS, physical bytes, raw samples та source/typed/physical SHA;
- не переносити speed ratio між різними CPU.

### Поточний prototype receipt

PR #6364 exact head f7ba70e640d8718dbc01524ac876a4b49d74e3b8; hosted run 47678904247 SUCCESS для вузького frontend prototype (issue receipt: T5M tests 2/2 та Translator tests 12/12). Це не повний typed whole-program / physical .sens acceptance і не benchmark result.


## Numeric source corpus correction

Use positive input vectors for signed decimal integers such as 12 and -1, and exact comma-decimal/exponent vectors such as 1,25. Expected numeric projection is D12-first exact width, with decimal/rational values lowered through exact D12+ numerator/denominator components and the admitted D5 частка composition. Do not classify these decimal forms as malformed. Negative vectors: malformed decimal/exponent syntax, signed D192 overflow, invalid tagged machine literals #d/#b/#q2, and unsupported syntax. Do not add direct 3/4 slash literal as a positive vector without a reader witness. Source authority: source_projection.rs blob 625f24daf78b8fc584ec021b8b716fb8810ad692 and CURRENT.md owner block OWNER-UKR-DECIMAL-T5M-20261018.


## 10. Нові benchmark-lane findings (#6374–#6376)

- У #6374 були опубліковані 15.06–23.48 ms виміри на 16 BitView inputs; власник позначив їх INVALIDATED через накопичувальний timer у translator_bench.zig: new timer включав old run. Не використовувати 1.56×, 43.0/27.6 MB/s чи похідне пояснення pipeline як evidence.
- #6375 повторно використовував той самий помилковий timer; таблицю класів не злили в production. Його 15–17 ms / 22–27 ms таблиця також INVALIDATED; висновок, що structure/fusion повільніша, не доведений.
- #6376 поки не виміряв масштабування: exact CI упав під час компіляції stale виклику translator.translate, а запропонований shell runner передавав human .lisp до sens-trit encode, який очікує canonical binary words. Після виправлення build це лишається окремим input-contract mismatch.
- Правильний human-source comparator — sens CLI --t5m-mint-pair, перелічений вище. BitView→T5M benchmark і human .lisp→typed program→.sens benchmark — різні вимірювані роботи й не можуть мати спільний speed ratio.
