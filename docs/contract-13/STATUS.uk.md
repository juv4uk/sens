# Contract 13 — стан, координація, наступні кроки

*9 грудня 2026 р. · PROPOSAL · не ратифіковано · Contract 12.0 лишається чинною production-владою*

## 1. Ціль

**Одна самодостатня драбина доменів + мале SENS-ядро = мова SENS.** Ядро не містить переліку операцій і не має власного host-language registry. Воно читає перевірений Language Image, знаходить точний запис, перевіряє закон/допуск/залежності та виконує SENS-native визначення. Той самий образ і той самий семантичний контракт мають працювати на host та ESP32; відрізняються лише платформні capability adapters.

Ціль Translator: ціла людська проєкція → один логічний ProgramTritStream або одна помилка. Внутрішній масив чи фізичний носій не є семантикою. T5M має перейти до історії лише після ратифікації, повного компіляторного parity та cutover.

## 2. Що вже є на main

| Артефакт | Поточний стан | Межа доказу |
|---|---|---|
| `lib/domains/d1.sx` … `d11.sx` | Усі 11 файлів присутні; 2558 рядків (D1–D10 повні, D11 512/2048) | Це повний набір серіалізованих координат, але не повний semantic/proof image |
| `lib/domains/core.sx` | SENS-визначення пошуку за ключем/назвою та витягання `def` | Працює в тестовому evaluator harness; public file-reader closure ще не доведено |
| `lib/domains/semantics/dN.yaml` | Overlay значень/описів для частини D1–D6; 126 описаних операцій | Опис `semantics` не є законом/доказом і не є виконавчим `def` |
| D4 definition overlay | Чотири композиційні тіла повернуто в `semantics/d4.yaml`, потім у `d4.yaml` і `d4.sx` | Після повернення треба отримати exact-head CI PASS; до нього — NOT_VERIFIED |
| `scripts/check_domain_tables_selfsufficient.py` | Структурний gate: ключ, проєкція, явне `def`, без доменних ключів у core, кількість рядків | Перевіряє форму, не повноту законів/доказів/допусків і не виконання кожного `def` |
| `docs/test-archive-plan.uk.md` | План evidence-preserving історизації додано та пов’язано з пропозицією | Жоден старий тест ще не архівовано і жоден C12 gate не вимкнено |
| `crates/sens/tests/contract13_domain_tables.rs` | Окремий C13 integration suite: виконання двох різних D4 definitions, інертність клітинки та parser-compatibility всіх 11 `.sx` | Ще не має exact-head CI receipt; Rust harness надає fixtures/Session, виконання тіла робить SENS |

Поточні кількості: D1=2, D2=4, D3=8, D4=16, D5=32, D6=64, D7=128, D8=256, D9=512, D10=1024, D11=512. D11 навмисно неповний; це не помилка генерації, але його не можна називати повним кубом.

## 3. Самочитання таблиць — що доведено, а що ні

Тест `the_whole_ladder_is_readable_by_sens_alone` зараз викликає `sens::parse(&source)` з Rust test harness для кожного `.sx`. Це доводить, що чинний SENS parser може розібрати синтаксис кожного файла. Це **не** доводить, що виконувана SENS-програма сама відкриває 11 файлів, перевіряє schema/digest/dependency closure і завантажує їх як Language Image.

Тест `sens_file_reader_loads_domain_table_and_executes_its_definition` на попередньому mainline SHA падав з `read-all expects a source string`. Новий D4 definition overlay знову містить чотири тіла, але exact-head CI після цього виправлення ще має підтвердити їх виконання й файлове читання. Не підміняти SENS reader розбором `std::fs` у Rust тесті.

Для справжнього self-reader acceptance потрібні: SENS читає реальний файл; валідовує версію схеми, digest, exact `(domain,width,bits)`, дублікати, проєкції, закони, докази, залежності й ресурси; знаходить definition; перевіряє її статуси; виконує позитивний випадок і відмовляє на негативному/не допущеному.

## 4. Авторитет таблиць і визначення функцій

Поточний перехідний шлях генерації: `dN.lisp` → `domains_lisp_to_yaml.py` (+ тимчасові migration overlays) → `dN.yaml` → `domains_yaml_to_sens.py` → `dN.sx`. Тому сьогодні `.sx` є SENS-readable похідним образом, але ще не є єдиним нормативним source of truth Contract 13.

**Нормативна ціль за рішенням власника:** один канонічний SENS-readable `.sx` Language Image. YAML дозволений для короткої CI/build-конфігурації (шляхи, команди, залежності, ліміти, digests), а не як семантична таблиця чи паралельне авторське джерело. Поточні `dN.yaml` та `semantics/*.yaml` — лише тимчасові migration inputs/provenance; вони не мають бути runtime/compiler dependencies і не стають Contract 13 authority. До ратифікації потрібно перенести перевірені дані в канонічні `.sx`, перевірити відтворюваність і чітко позначити YAML snapshots як історичні/похідні.

D4 продемонстрував конкретний regression: повний прогін генерації втратив чотири `def`, бо вони були в migration overlay, але не в початкових `d4.lisp`. Чотири тіла тимчасово повернуто через `lib/domains/semantics/d4.yaml` → `d4.yaml` → `d4.sx`. Це **тимчасовий migration repair**, не схвалення YAML як семантичного source of truth і не ратифікація доменної семантики.

**Уточнення після перевірки main@7c4f4ab:** `d4.lisp` і зараз містить лише проєкції та не містить жодного `def`; твердження коміту `7c4f4ab` про повернення означень у `d4.lisp` не підтверджується diff. Фактичне джерело чотирьох тіл — `lib/domains/semantics/d4.yaml`; `d4.yaml` і `d4.sx` генеруються з нього. Коміт `7c4f4ab` лише підняв regression floor `with_def` з 0 до 4. Це корисний захист від повторної втрати, але не завершена міграція authority. YAML-оверлей залишається тимчасовим боргом, який треба перенести в один канонічний SENS-readable `.sx` Language Image; не називати `.lisp` або YAML кінцевим C13 семантичним джерелом.

До ратифікації Domain Table 2 кожне визначення мусить мати: точний domain/width/bits, kind/role, signature, SENS body або explicit kernel primitive, law/proof ref, повні exact dependencies, окремі ratified/resident/callable/implemented/executable/admitted states, capability/resource requirements і provenance digest. Порожній `def ()` означає «визначення не перенесено», а не «операція автоматично primitive» чи «дозволена».

## 5. Translator і тритовий потік

На main є Zig `Translator.translateAtomic`: одна повна source string обробляється як одна транзакція й повертає цілісний `[]Trit` або помилку. Це корисний прототип; він ще не став канонічним SENS Translator, бо `translator.zig` досі вбудовує `lib/domains/d1.lisp` … `d11.lisp` через Zig `@embedFile` та будує host-side compile-time index. Він не завантажує таблиці через SENS public reader і не використовує затверджений Language Image.

У SENS core додано першу окрему стадію `(координата-за-назвою таблиця назва)`: вона переводить людську проєкцію в координату рядка таблиці. Пошук координати оптимізовано до одного обходу (commit `33628088`), а C13 test suite перевіряє `друге`/`cadr`/`CADR` → одна D4:1001 координата та відмову для невідомої назви (commit `bcf5f0b9`). Це поки лише address-resolution stage: результат `"1001"` сам по собі ще не є повною `(domain,width,bits)` identity або TritStream.

PR #6630 додав `packTrits`/`unpackTrits` із п’ятьма тритами в байті, один виклик на весь потік. Це можна тримати як експериментальний physical carrier/benchmark, але **не** робити логічним ProgramTritStream або новим обов’язковим форматом Contract 13. Спершу треба зафіксувати логічний потік, точну тотожність домену, межі цілої програми, Trit-2, EOF та atomic error semantics; фізичне кодування окремо ратифікувати.

Поточний translator також використовує separator Trit-2 між словами. Значення Trit-2 і правила межі/EOF не вважати нормативними, доки їх не затвердить закон Contract 13. Уникаємо byte-per-token/per-word, T5M 5-trits packing, implicit padding та часткового output.

## 6. Компілятор і T5M

Компілятор Contract 13 ще не компілює повну SENS-програму. `crates/xtask/src/compiler_compile.rs` зберігає `encode_t5m_exact_words`/`decode_t5m_exact_words`; `COMPILER_CONTRACT_VERSION` лишається `12.0`. T5M присутній у production/CI bootstrap-маршрутах.

Не ламати C12 production path до ратифікації. Паралельно готувати C13 vertical slice за погодженим producer API:

```text
повна українська SENS-програма
  → SENS public reader + SENS Language Image
  → whole-program Translator → один logical ProgramTritStream
  → SENS verifier + compiler nucleus
  → target backend + link
  → standalone executable
  → фактичний запуск
  → structured value/error parity з незалежним SENS oracle
```

CML може тимчасово виконувати target lowering/backend лише після producer handoff. CML не має парсити SENS source як власну мову, володіти драбинною таблицею чи визначати семантику. DONE — тільки реальний standalone artifact, який запущено, і exact parity; IR dump або backend request не є compiler PASS.

## 7. CI, безпека і тести

Один `.github/workflows/ci.yml`. YAML описує тригери, checkout SHA, jobs, `needs`, timeout і артефакти. Команди та логіка — у невеликих versioned scripts. Короткі обов’язкові jobs: table schema, public self-reader, whole-program translator, compiler executable parity, safety/resource limits. Дорогі bench/ESP32/друга платформа — ручні/нічні перевірки зі станами SKIPPED/NOT_RUN, не приховані PASS.

Ключові exact-head результати:
- CI на main@`b4e4fedb` (run `48213566141`): `cargo check`/build пройшли, 35/40 у `safety_cost_baseline` пройшли; 5 провалів. Чотири були наслідком порожніх D4 `def` після генерації; п’ятий — `read-all expects a source string` у file-reader witness.
- D4 definitions повернуті комітами `8955febc` (migration overlay), `c9935b43` (generated authoring view), `d2cc043c` (SENS-readable SX). Exact-head run [48214439009](https://github.com/juv4uk/sens/actions/runs/48214439009) на `d2cc043c`: workspace check і REPL build PASS; safety baseline — **39/40 PASS**, file-reader впав з `read-all expects a source string`.
- Preflight `48210762804` на старішому SHA: Linux ABI job PASS, SENS laws PASS, але focused preflight впав на Clippy. У відповідь внесено механічні правки `96cb9af1`, `1052a2b1`, `ece7ebf1`, `c024eef4`, `096163cc`: іменований `ConsAllocationError`, `?` замість `if let Err`, прибрані redundant locals і оновлено `map_err`. Вони ще не мають підтвердженого exact-head Clippy receipt.
- Коміти `150e039` і `e65f13f` повернули чотири domain-table witnesses в окремий `crates/sens/tests/contract13_domain_tables.rs`: два виконують D4 definitions через SENS evaluator і перевіряють результати 20/7; один перевіряє, що визначення лишається інертними даними до явного обчислення; четвертий перевіряє лише parser compatibility всіх 11 .sx і прямо не претендує на public SENS self-reader proof. Exact-head CI [48215489252](https://github.com/juv4uk/sens/actions/runs/48215489252) на `e65f13f` queued на момент цього запису.

Останній file-reader діагноз на run `48216469633` (main@dd2978c8): `тотожне?` отримав пару замість атома під час порівняння `decoded`, тому функція `читати-файл-із-декодованого` не завершувала розгортку. На main це виправлено поверненням до вже використовуваного `однакові?` закону з `lib/process.lisp` (commit `da2f84ec`). Remint `lib/fs.sens` та exact-head CI для цього виправлення ще в процесі: runs `48216921297` і `48216921343`.

Окремий C13 suite у `crates/sens/tests/contract13_domain_tables.rs` тепер містить п’ять груп свідків: виконання всіх чотирьох D4 `def`; координата за трьома проєкціями й негативний unknown; читабельність кожного з 11 `.sx` як одного S-expression; інертність definition cell; SENS file-read → D4 definition execution. Exact-head run `48217031695` перевіряє suite після останньої coordinate зміни; результат ще не завершений.

Clippy preflight на старішому SHA впав на deprecated `AtomicUsize::fetch_update`; замінено на `try_update` у `crates/sens-host/src/process_raw.rs` (commit `b4b627ce`). Exact-head release-preflight після цього виправлення ще не отримано. Попередній Linux ABI та native law PASS на `48215858252` були для pre-`try_update` SHA і не доводять Clippy.

Старі Contract 12 тести не видаляти й не вимикати. Використовувати `docs/test-archive-plan.uk.md`: snapshot → migration-map.tsv → C13 replacement positive/negative witness → exact-head PASS → лише тоді HISTORICAL. Зараз архівний cutover не проводився.

PR #6633 прибрав кілька C13 table witnesses із `safety_cost_baseline.rs`; їх відновлено окремим `crates/sens/tests/contract13_domain_tables.rs`, а `ci.yml` має окремий крок `cargo test --locked -p sens --test contract13_domain_tables`. Цей крок додано після запусків 48215155056/48215177423, тому вони його не покривають. Новий exact-head CI для `487454b4`/`e65f13f1` ще не підтверджено. Це C13 witnesses, не архівні C12 tests.

## 8. Координація і ownership

| Контур | Власник/issue | Обов’язковий вихід |
|---|---|---|
| Єдина координація | SENS #6604 + інтегратор #5041 | exact SHA, write-set, conflict map, CI receipts, handoff |
| Domain Table 2 + self-reader | SENS #6602 / #6610 | канонічна schema, public SENS reader, D1–D3 executable witnesses |
| Function definitions | SENS #6603 | source inventory, exact definitions, proofs/dependencies/admission |
| Whole-program Translator | SENS #6605 | source-role parser + atomic logical ProgramTritStream, no host registry |
| Compiler | SENS #6606 | standalone executable + run + oracle parity; keep C12 route until cutover |
| Tests/history/CI | SENS #6607 | C13 replacement suite, migration-map, one small workflow |
| Backend consumer | CML #735 | consume only approved SENS artifact; no SENS semantic registry |
| Portable image/ESP32 | SENS #6620 / #3756 | identical image digest + small kernel + physical target proof |

Немає підтверджених активних субагентів. Copilot assignment раніше повертав 403; Linear workspace показує тільки owner user (offline), а Remote Desktop Commander пристрої offline. Отже всі заяви про паралельні агентні виконання були б неправдивими. Поки один інтегратор; паралельні робочі claims лише коли з’явиться реальний runner/agent claim і окремий write-set.

## 9. Найближчі дії

1. Отримати exact-head CI на `d2cc043c`; довести всі 4 D4 table definitions і відокремлено діагностувати file-reader return type.
2. Підняти file-read test у стабільний SENS conformance command, який виконує справжню SENS-програму, а не тільки Rust `sens::parse`.
3. Зафіксувати schema v2 та міграційний crosswalk для всіх D1–D11; позначити неповну семантику/докази `NOT_VERIFIED`.
4. Узгодити logical ProgramTritStream (identity, Trit-2, boundaries/EOF, errors, atomic publish); `packTrits` лишити окремим physical research carrier до ratification.
5. Почати C13 compiler slice лише після producer API; зберігати T5M у C12 legacy path до реального standalone parity.
6. Створити replacement witnesses і migration-map; не архівувати C12 тести до еквівалентної перевірки.

## 10. Заборони до ратифікації/cutover

- Не оголошувати Contract 13 чинним і не змінювати `CURRENT.md`/production compiler defaults.
- Не видаляти T5M, не міняти `COMPILER_CONTRACT_VERSION`, не змінювати продакшн routing до окремої ратифікації та parity evidence.
- Не видавати `.sx` як канонічний authority, доки D4 та інші overlays/generators не мають точного provenance contract.
- Не робити `packTrits` фізичним стандартом або логічною мовною семантикою.
- Не видаляти Contract 12 tests; не називати parser-only або harness-only test public SENS self-reader proof.
- Не вгадувати закони, dependencies, T2/EOF, callability чи admission; невідоме — `NOT_VERIFIED`.