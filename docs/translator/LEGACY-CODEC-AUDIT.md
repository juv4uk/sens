# Аудит старих кодеків, конвертерів і механізмів трансформації SENS

**Статус:** дослідницький аудит на 2026-12-06; не дає дозволу видаляти код  
**База:** juv4uk/sens@f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** археолог репозиторію; перевіряє незалежний критик

## 1. Резюме

У репозиторії немає одного чинного компонента, який уже виконує весь задуманий маршрут «людська програма → структурне представлення → канонічні тритові слова». Є кілька часткових механізмів:
- людські перекладачі написань;
- Rust source reader і mixed exact-domain bridge;
- SENS-композиція D2;
- Zig фізичні T5/T5M/F3 механізми;
- Python міграційні й parity-помічники;
- Rust AST snapshot/wire механізми.

Новий Translator має замінювати повну source-трансформацію як одну логічну операцію, але не видаляти T5M фізичний носій, canonical reader або архівний мігратор без окремого доказу.

## 2. Інвентар

| Компонент | Мова / шлях | Алгоритм і проходи | Пам’ять / залежності | Тести / статус | Рішення |
|---|---|---|---|---|---|
| Переклад людських імен між поверхнями | Python: scripts/translate-domain-program.py | Лексичний прохід; замінює відомі D1–D5 surface імена у позиціях голів; зберігає коментарі, рядки й форматування | Буфер фрагментів і фінальний рядок; stdlib та domain tables | docs/program-surface-translator.md; не будує AST чи .sens | Тимчасово зберегти для сумісності; не є Translator |
| Переклад написань повної програми | Python: scripts/translate-program.py | Token/frame scan з обробкою quote/literal contexts; переписує тільки дозволені голови | Вихідні фрагменти та frame stack; stdlib | Немає повного canonical parser/output | Поглинути лише доведені lexical rules або лишити migration helper |
| Історична триетапна міграція | Python: scripts/migrate-three-pass.py | Історична токенізація, структурний розбір і точне зіставлення; physical mint відділено | Проміжні токени/вузли; Python stdlib, domain tables, transport tools | tests/test_three_pass_migration.py і migration workflow | Migration-only; не runtime і не семантичний авторитет |
| Структурна композиція D2 у SENS | SENS: lib/codec-d2.lisp | Рекурсивно відображає D2-вузли у маркери й назад; D3/D4 композиції | SENS list values; allocation/copy counts не виміряні | Старий Rust test target crates/sens/tests/codec_in_sens.rs видалено комітом 1c404da5; manual workflow sens-codec-in-sens.yml лишився stale | KEEP AS STRUCTURAL DONOR; current execution witness відсутній |
| Core4 helper block | SENS: lib/core4-parts/core4-codec.lisp | Похідний Core4-фрагмент зі структурними селекторами та T5M/T5M3 пов’язаними функціями | SENS runtime/list структура; повний call graph не зібраний | Фізична пара .sens існує; це не доводить кожного шляху | Не видаляти; окремо аудитувати callers |
| Mixed human source bridge | Rust: crates/sens/src/mixed_source.rs | Звичайний parser, потім traversal/lifting викличних голів у DomainIdentity | AST Expr, Vec/Rc, обмеження вкладеності; Rust parser та registry | Path restrictions для D8/D9; модуль названо migration bridge | Замінити після повного differential corpus |
| Source parser | Rust: crates/sens/src/parser.rs | Читає форми, рядки, quote, dotted lists; режими compatibility/exact-domain/canonical wire | AST із Span; stack/depth safeguards | Поточна поведінкова база; compatibility не є новою нормою | Зберегти як differential oracle на період Zig parity |
| Canonical binary reader | Rust: crates/sens/src/canonical_reader.rs | Точні words → D2 structure → AST | Токени, explicit stack та AST; bounded depth | Незалежний structural decoder, вхід уже binary | Зберегти як незалежний reader/oracle |
| AST cache/snapshot wire | Rust: crates/sens/src/syntax.rs (FASL/wire/exact_domain_codec) | Version/hash і width-preserving AST snapshot | Payload/arrays/decoded AST; окрема мета від .sens | Використовується внутрішніми wire/FASL шляхами | Поза scope Translator |
| T5M physical codec | Zig: research/zig-codecs/t5m.zig | Перевіряє exact words, вставляє separator trit, групує по 5 тритів, пакує base-3 у byte | Encode preflight + output buffer; decoder має проміжні trit/word/bit buffers; cap 4 MiB | research/zig-codecs/tests.zig, paired mechanical benchmark | Залишити фізичним default .sens transport |
| T5M file transport | Zig: research/zig-codecs/transport.zig | CLI, file IO, staging і atomic publish | Файлові buffers; Zig 0.16.0, libc IO | transport README і CLI checks | Залишити окремим IO layer |
| T5/T5M Python reference | Python: scripts/sens_t5_t5m_codec.py | Reference physical packing/unpacking і перевірки ширини/хвоста | Повні Python word/trit/byte objects | parity/migration tests | Залишити як test oracle |
| Zig bridge | Python + Zig: scripts/zig_codec_bridge.py | Запускає pinned Zig transport executable; Python не є semantic converter | Subprocess і buffers | Pin/bridge checks | Залишити як transport harness |
| Legacy T5 | Zig: research/zig-codecs/t5/t5.zig | Старе фізичне сімейство T5 | Окремий T5 wire contract | Історичні regression/migration evidence | Лише explicit migration/compatibility |
| F3C/F3M/E1/E2/E3 | Zig/Rust дослідні сімейства | Окремі carrier/envelope механізми | Власні framing, counts, metadata, CRC або length profile | Незалежні proof gates | Поза Translator; без sniff/fallback |
| FPC T5M/D2 | Pascal: wsm-lazarus/src/wsm.t5m.pas, wsm.d2source.pas | T5M physical encoder/decoder, потім окремий D2 AST reader | RawByteString і dynamic arrays; явні квоти | README та test scripts | Незалежний механічний reference |

## 3. Межі, які не можна об’єднувати

### 3.1. Translator і transport codec

research/zig-codecs/t5m.zig не читає українські імена й не вирішує, що є функцією. Він приймає вже сформовані слова з їхньою шириною та упаковує в байти. Його не можна використовувати як доказ коректності source Translator.

T5M лишається default physical .sens carrier; T5 — explicit legacy route. F3C/F3M/E1–E3 є різними сімействами й не є синонімами T5M.

### 3.2. Codec-D2 уже має SENS-реалізацію

lib/codec-d2.lisp — важлива композиція, не кандидат на механічне видалення. Вона оперує структурними значеннями SENS і повертає D2-маркери/структури. Вона не реалізує самостійно людський UTF-8 reader і фізичний T5M writer. Потрібно перевірити її окремими positive/negative witnesses.

### 3.3. Core4 fragment

lib/core4-parts/core4-codec.lisp названо похідним Core4-фрагментом із селекторами та T5M/T5M3 helpers. Не можна робити висновок, що весь файл — застарілий байтовий кодек. Потрібні call graph і перевірка кожного caller.

## 4. Єдиний доступний числовий baseline — лише фізичний T5M

Датований механічний Zig ↔ ASM benchmark від 2026-10-20 перевіряв byte-exact parity перед таймінгом і порівнював word→byte/byte→word. Це не source parsing, domain binding або SENS semantics.

| Слів | Операція | Zig p50 ns/op | ASM p50 ns/op |
|---:|---|---:|---:|
| 1 | encode | 52.5 | 35.6 |
| 1 | decode | 203.8 | 35.5 |
| 16 | encode | 507.6 | 588.1 |
| 16 | decode | 1559.7 | 570.5 |
| 128 | encode | 4005.7 | 3060.9 |
| 128 | decode | 10952.0 | 4174.1 |
| 1024 | encode | 27806.2 | 24181.6 |
| 1024 | decode | 72740.4 | 38365.0 |

Джерело: research/zig-codecs/t5m/RESULTS-2026-10-20.uk.md (blob 72208039fa4564bb2542cb2d1e98cc50daa1c005). Було 3 зовнішні пари й 15 сирих вимірів на клітинку. Rust-стовпець відсутній. Пам’ять, allocations, cachegrind, startup та bootstrap CI були NOT_MEASURED. Ці числа не є показником швидкості Translator.

## 5. Відкриті питання

| Питання | Статус |
|---|---|
| Чи існує повний Zig source Translator? | У поточному активному дереві знайдені T5/T5M physical і transport механізми, окремого source→canonical Translator не знайдено |
| Повний legacy source-to-T5 маршрут | Є кілька migration scripts/workflows; callers і production scope не зведені в повний граф |
| Число проходів/копій у всіх source routes | Не виміряно |
| Peak memory/allocations для source translator | Не виміряно |
| Актуальний full CI для SENS D2 codec | Workflow містить цільові команди; свіжий окремий job результат у цьому аудиті не перевірявся |
| Усі .lisp/.sens pairs byte/semantic equivalent? | Ні; сама наявність пари не є доказом |

## 6. Умови заміни

1. Знайти всіх callers/workflows і віднести до production, test oracle, migration-only або archive.
2. Зафіксувати golden corpus із source/output SHA та positive/negative fixtures.
3. Довести exact word parity та T5M byte parity незалежним reader.
4. Перемкнути один caller, залишивши старий шлях differential oracle.
5. Дочекатися центрального CI success.
6. Лише після цього виводити migration-only caller; provenance та архівні дані зберегти.

**Наступний відповідальний:** археолог — caller inventory; критик — перевірка, що transport/cache не названо source codec без доказу.


## 7. Уточнення стану ProgramTranslator після PR #6364

На branch head f7ba70e640d8718dbc01524ac876a4b49d74e3b8 файл translator.zig (blob 565dda2e1332acf4143365796610cac83a527e34) — частковий frontend prototype, не повний ProgramTranslator. Його exact-head run 47678904247 успішний у вузькому scope; це не whole-program semantic/physical acceptance.

Static review конкретного blob виявив:
- Parser.list / expression не передають role/context; binder/reference/quoted datum розбираються як звичайні токени;
- quote рекурсивно викликає звичайний expression parser без data mode;
- unresolved token має fallback до Text7, навіть у позиції виклику;
- numericCandidate / decimalWord наразі мають лише integer-oriented lowering: signed decimal integers частково підтримані, але українська comma-decimal/exponent та rational composition із source_projection.rs ще не перенесені; перевірити exact D12+ width/overflow і не губити domain identity;
- domainSurface повертає лише біти, а не typed (domain,width,bits);
- код поки не викликає T5M physical writer, не виконує decode parity і не створює visible exact-bit view.

Отже, цей prototype не можна подавати як default або повний .lisp → typed program → .sens → view шлях. Повний перелік доказів і falsifiers зафіксований у https://github.com/juv4uk/sens/issues/6359#issuecomment-7462071906.
