# Самодостатні таблиці драбини доменів: проєкт формату

**Репозиторій:** `juv4uk/sens`, гілка `main`, коміт `41a1a287d19aa375e20eb21140c15d7df6f48b58`
(«feat(domains): визначення функцій живуть у таблиці й ВИКОНУЮТЬСЯ»), 2026-12-09.
**Режим роботи:** лише читання репозиторію. Нічого не змінено, не закомічено.
**`cargo` у пісочниці немає** — жодна перевірка тут не є результатом компіляції чи виконання
тестів; усі твердження про поведінку коду отримані читанням тексту.

Позначки: `NOT_VERIFIED` — твердження, яке я не зміг підтвердити читанням репозиторію.

## Уточнення власника · 2026-12-26 · правило розміщення визначень

Цільова модель: **один окремий файл-таблиця на кожен домен D1–D11, а визначення кожної функції лежить безпосередньо в рядку її координати у власній таблиці.**

- D4 визначається в D4-таблиці; D5 — у D5-таблиці; так само для всіх інших доменів.
- Поле `def` / `definition` є частиною того самого запису, що містить точну координату й поверхні.
- Не створювати спільний реєстр тіл, окрему капсулу визначень або runtime overlay. Маніфест містить лише перелік доменних таблиць, версії та digest.
- Залежності — точні посилання на координати інших доменів; тіло функції залишається у таблиці-власниці.
- Ядро читає потрібну таблицю відкладено й кешує її; невикористані домени не вантажаться.

**Межа стану:** наведений нижче інвентар описує історичні артефакти й попередні прототипи. Він не означає, що всі D1–D11 уже переведені на цю модель або що їхні визначення повністю доведені. Міграція й перевірка лишаються роботою #6602, #6603, #6610 та #6607.

---

## 0. Резюме

1. **Самодостатній формат уже почали робити — тричі, трьома різними способами, і всі три
   неповні.** `lib/domains/dN.lisp` несе лише координату й шість поверхонь
   (`lib/domains/d1.lisp:8-11`); паралельно існують `lib/domains/dN.yaml` + `dN.sx`
   з колонками `semantics` і `def` (готові тільки Д1 і Д4, `lib/domains/d1.yaml:1-10`,
   `lib/domains/d4.sx:12`) і плоский експорт `sens-exact-domain-export-v1.tsv` із 14
   колонками влади й походження (`sens-exact-domain-export-v1.tsv:1`, генератор
   `scripts/export_exact_domains.py:139-154`).
2. **Опис того, «що функція робить», уже існує для 1888 із 2558 координат**, але в п'яти
   різних місцях і різними полями: `knowledge/d5-historical-full-map.json` (`behavior`),
   `knowledge/d6-historical-full-map.json` (`behavior`),
   `knowledge/d8-ratified.json` (`semantic_behavior`), `knowledge/d9-ratified.json`
   (`semantic_behavior`), `knowledge/d10-v18-semantic-inventory.json` (`behavior`).
   Для Д1–Д4 і Д7 опису немає взагалі — лише 140 рядків `lib/surface/uk-docs.lisp`.
3. **Дрейф уже стався і він вимірюваний.** Плоский реєстр
   `lib/surface/semantic-registry.flat.lisp` розходиться з таблицями у **227 поверхнях**
   і має **19 назв без жодної координати** в таблицях. `knowledge/d5-historical-full-map.json`
   збігається з `lib/domains/d5.lisp` за координатою лише у **16 із 32** рядків (решта — за
   назвою), `knowledge/d6-historical-full-map.json` — лише у **8 із 64**, причому 11 назв
   взагалі відсутні в чинній таблиці Д6. 27 із 57 імен у
   `crates/sens/src/function_signatures_generated.rs` не існують у жодній таблиці.
4. **Головний висновок для переносу:** зливати описи з Д5/Д6 у таблицю **за координатою
   не можна** — це вкладе специфікацію чужої функції у 16 і 56 рядків відповідно. Зливати
   треба **за назвою** (`LISP`/`en`). Для Д8/Д9/Д10 координатний збіг повний (256/256,
   512/512, 1024/1024) — там злиття за координатою безпечне.
5. **Рекомендований формат:** один файл на домен, той самий S-вираз, що SENS уже читає
   нативно, але з **новою версією схеми `domain-table-2`**: перший нащадок — `(meta …)`
   з доменною владою, далі — рядки, у яких після шести проєкцій ідуть **іменовані**
   клітинки `(kind …) (arity …) (spec "…") (def …) (authority …) (provenance …)`.
   Читач SENS у `lib/repl-core.lisp` до зайвих клітинок **уже толерантний** і його
   змінювати не треба; змінити треба лише строгі Rust/Python-читачі (4 файли, ~90 рядків).
6. **Ціна:** таблиці виростуть приблизно з 647 КіБ до ~1,4 МБ; видаляються ~48 500 рядків
   рукописних дублікатів. Обов'язкові побічні кроки: перегенерація
   `knowledge/domain-width-authority.generated.json` (пінить `git_blob_sha1` кожного
   `dN.lisp`), `lib/domains/packed/*.gz` і `knowledge/migration-nonprogram-domain-tables-2026-10-08.json`.

---

## 1. Інвентар: де зараз лежить інформація про координати та їхні функції

### 1.1 Таблиця джерел

Позначка «генерується» = файл створюється скриптом і перевіряється на свіжість (`--check`).
Позначка «так (вручну)» = файл написаний людиною/агентом і є **другим джерелом істини**.

| № | Джерело | Що містить | Хто споживач | Генерується |
|---|---|---|---|---|
| 1 | `lib/domains/d1.lisp` … `d11.lisp` (11 файлів, 2558 рядків, 662 233 Б) | координата + 6 поверхонь (`ук укр san en LISP sym`). Нічого більше | `crates/sens/build.rs:145-241` (через Zig-транспорт); `crates/sens-cli/src/repl/surface_catalog.rs:64-127`; `lib/repl-core.lisp:277-410` (сам SENS); `scripts/domain_tables.py:174-210` → далі 8 скриптів; `scripts/export_exact_domains.py:76-93`; `translator.zig:14-24`; `scripts/check-domain-table-readable.lisp:64-73` | ні (джерело істини) |
| 2 | `lib/domains/d1.yaml`, `d4.yaml` | колонки `bits │ ук │ укр │ san │ en │ lisp │ sym │ semantics │ def` — **семантика й визначення** (`lib/domains/d1.yaml:3-4`, `d4.yaml:3-4`) | `scripts/domains_yaml_to_sens.py:28-44` | ні (форма авторства людини) |
| 3 | `lib/domains/d1.sx`, `d4.sx` | те саме у вигляді S-виразу: `(semantics "…") (def (…))`; `(domain-table-{N} …)` (`lib/domains/d4.sx:5`, `d4.sx:12`) | `crates/sens/tests/safety_cost_baseline.rs:413-470` (тести самодостатності) | **так**, `scripts/domains_yaml_to_sens.py:52-72` |
| 4 | `lib/domains/packed/d2.gz, d7.gz, d10.gz, d11.gz` + `SHA256SUMS` | gzip-копії чотирьох великих таблиць для `translator.zig` | `domain_packed.zig:1-30` (comptime-індекс транслятора пропускає саме D2/D7/D10/D11) | **так**, `scripts/pack_domains.py:1-25` |
| 5 | `lib/domains/archive/d11-rejected-43.lisp` | відхилений власником 22.10.2026 словник 43 слів | ніхто (архів); згадано в `lib/domains/d11.lisp:3-4` | ні |
| 6 | `lib/surface/uk-docs.lisp` (155 рядків, **140 записів**) | `(doc <група> D<w>:<bits> <укр-назва> <kind> "<підпис>" "<опис>")` — **специфікація + арність + тип** | `crates/sens-cli/src/repl/surface_catalog.rs:23-30` (`SurfaceDoc`, лише в тестах) | ні (вручну) |
| 7 | `lib/surface/function-signatures.lisp` (9 рядків) | перелік 10 імен для сигнатур | `scripts/generate-rust-function-signatures.lisp` | ні (вручну, майже порожній) |
| 8 | `crates/sens/src/function_signatures_generated.rs` (57 записів) | `semantic_id: u8`, `kind`, `arity: Arity`, `admitted_surfaces`, `signature`, `documentation` | `crates/sens/src/language_items.rs`, CLI | **так**, `scripts/generate-rust-function-signatures.lisp` |
| 9 | `lib/surface/semantic-registry.lisp` (11 рядків) | лише виклик `(прочитати-семантичний-реєстр)` — **не дублює** | `scripts/check_semantic_registry.py:115-117` | ні |
| 10 | `lib/surface/semantic-registry-api.lisp` (204) | SENS-читач таблиць: `(домен шлях)` × 10 (`:9-20`) | `lib/surface/semantic-registry.lisp:11` | ні |
| 11 | `lib/surface/semantic-registry.flat.lisp` (194) | плоскі 8-бітні id + поверхні; **сам себе називає проєкцією** (`:1-10`) | `crates/sens/src/semantic_registry_generated.rs` → зовнішні споживачі | **так**, `scripts/generate-flat-semantic-registry.py` |
| 12 | `crates/sens/src/semantic_registry_generated.rs` (277) | `semantic_id: u8` + `SemanticSurface[]`; `semantic_id` — **порядковий номер, не доменні біти** (`:3-6`, `:22`) | `crates/sens/src/semantic_registry.rs` | **так**, `scripts/generate-rust-semantic-registry.lisp` |
| 13 | `lib/surface/uk-sa-coverage.lisp` (242, 155 `entry`) | `(entry (category EN UK SA uk-status sa-status notes))` — третя таблиця поверхонь; сама себе називає «ІСТОРИЧНИЙ АУДИТ» (`:1`) | ніхто в коді | ні (вручну) |
| 14 | `lib/surface/uk-name-audit.lisp` (54, 42 `rename`) | `(rename <стара> <нова> <альтернатива> "<обґрунтування>")` | ніхто в коді | ні (вручну) |
| 15 | `lib/surface/uk.lisp` (4), `ukr.lisp` (7) | **лише коментарі**, даних немає | — | ні |
| 16 | `lib/surface/sa.lisp` (248) | санскритські псевдоніми поза Каноном 0+7 | `lib/surface/sa.sens` | ні (вручну) |
| 17 | `lib/surface/d5-definition-bindings.lisp` (18) | `(рядок "<ім'я>" "<5 біт>")` × 6 — прив'язка визначень Д5 до координат | `scripts/check-d5-definition-bindings.py` → `crates/sens/src/d5_definition_bindings_generated.rs` (18) | ні (вручну) |
| 18 | `crates/sens/src/d6_definition_bindings_generated.rs` (77) | `bits + names[5]`; джерело — **сама таблиця** `lib/domains/d6.lisp` (`:2`) | `crates/sens/src/...` | **так**, `scripts/check-d6-definition-bindings.py` |
| 19 | `crates/sens/src/d9_definition_bindings_generated.rs` (525) | `bits + names[4]` | — | **так**, `scripts/check-d9-definition-bindings.py` |
| 20 | `crates/sens/src/d10_definition_bindings_generated.rs` (325) | `bits + names[5]` | — | **так**, `scripts/check-d10-definition-bindings.py` |
| 21 | `crates/sens/src/d7_display_registry_generated.rs` (144) | 128 гліфів Д7 | CLI | **так**, `scripts/check-d7-runtime-projection.py` |
| 22 | `crates/sens/src/domain_surface_registry_generated.rs` (146) | `width, bits, source_routable, surfaces[]` для Д1–Д6 | `crates/sens/src/domain_surface_registry.rs` | **так**, `scripts/check-domain-surfaces-d1-d4.py:9` |
| 23 | `crates/sens/src/domain_owner_generated.rs` (1277) | `width, bits, source` — лише зайнятість, без назв (`:3-5`) | `crates/sens/src/domain_owner.rs` | **так**, `scripts/generate-domain-owner-registry.py:1-11` |
| 24 | `crates/sens/src/domain_symbol_surfaces_d8_d10_generated.rs` (7) | 2 непорожні `sym`-клітинки Д8–Д10 | CLI | **так** |
| 25 | `crates/sens/src/numeric_domains_generated.rs` (14) | ширини D12+ `[12,24,48,96,192]` | `crates/sens/src/domain_numeric.rs` | **так**, `scripts/generate-numeric-domain-constants.py` |
| 26 | `contracts/d5-ratification.lisp` … `d9-ratification.lisp`, `d1-d5..d1-d9-foundation-ratification.lisp`, `bija3-l1-l5-ratification.lisp`, `d4-bootstrap-ratification.lisp`, `numeric-domains-ratification.lisp` | **влада**: `status, owner-ratification (#issue), date, domain, width, capacity, occupancy, residents[], normative-map` (`contracts/d5-ratification.lisp:7-13`, `contracts/d9-ratification.lisp:9-17`) | `scripts/export_exact_domains.py:96-126`; `scripts/domain_tables.py:114-149`; `crates/sens/build.rs` (rerun-if-changed) | ні (акт власника) |
| 27 | `knowledge/d1-d11-foundation.json` (2275) | **доменний рівень**: `width, authority, capacity, occupancy, distinct_residents, residents{}, sanskrit_name, name_gloss` (`:26-40`) | `scripts/check-domain-tables.py:12,146`; `scripts/generate-domain-width-certificate.py:17` | ні (акт власника) |
| 28 | `knowledge/d5-historical-full-map.json` (276) | 32 рядки: `coordinate, parent_d4, name, category, behavior, provenance` | `scripts/generate-domain-owner-registry.py:25` | ні (вручну) |
| 29 | `knowledge/d6-historical-full-map.json` (88) | 64 рядки: те саме з `parent_d5` | `scripts/generate-domain-owner-registry.py:26` | ні (вручну) |
| 30 | `knowledge/d7-keyboard-v2-ratified.json` (924) | 128 гліфів `uk/ascii/iast` + закони | `scripts/check-domain-tables.py:104-143`; `scripts/check-d7-runtime-projection.py` | ні (акт власника) |
| 31 | `knowledge/d8-ratified.json` (5413) | 256 рядків: `coordinate, resident, stable_id, status, coordinate_basis, prior_status, law_status, source_class, relation_class, semantic_behavior, evidence[]` (`:1173`) | `scripts/check-domain-tables.py:160-172`; `scripts/generate-domain-owner-registry.py` | ні (акт власника) |
| 32 | `knowledge/d9-ratified.json` (11291) | 512 рядків, та сама схема (`:549`) | `scripts/check-domain-tables.py:175-187` | ні (акт власника) |
| 33 | `knowledge/d10-v18-semantic-inventory.json` (27423) | 1024 рядки: `stable_id, semantic_name, status, source_class, coordinate, coordinate_basis, relation_class, behavior, provenance[], ratified_resident` (`:71`) | `scripts/migrate-three-pass.py:972-1034` | ні (акт власника) |
| 34 | `knowledge/d10-owner-whole-domain-ratification-20261012.json` (41) | атомарна ратифікація всього Д10 (`:3-13`) | — | ні (акт власника) |
| 35 | `knowledge/d11-selector-seed.json` (2158) | 512 пар `[координата, назва]` + закон `selector-suffix-extension` | `scripts/check_d11_selector_seed.py` | ні |
| 36 | `knowledge/exact-width-admitted-corpus.json` (648) | `word, width, role, status, family, authority_ref` — для Д1–Д4 | `scripts/generate-domain-owner-registry.py:24,44-52` | ні |
| 37 | `knowledge/current-exact-domain-corpus.tsv` (255) | `domain, width, word, status, role, authority_ref, normative_source, mechanism_status` | ніхто в коді (звіт) | ні |
| 38 | `knowledge/d1-d11-surface-verdicts-20261024.json` (33095) | присуд на кожну з 2558 поверхонь: `name-match / selector / deferred / true absence / undetermined` | ніхто в коді (звіт) | ні (аналітичний звіт) |
| 39 | `sens-exact-domain-export-v1.tsv` (1023) | 1022 рядки Д1–Д10, **14 колонок**: `domain, bits, width, surface_uk, surface_ukr, surface_san, surface_en, lisp, sym, authority_status, authority_file, ratification_issue, ratified_date, provenance` | зовнішній споживач CML (`scripts/export_exact_domains.py:2-8`) | **так**, `scripts/export_exact_domains.py:129-197` |
| 40 | `knowledge/drabyna-index.json` (35779) + `drabyna.md` (149) | індекс усіх визначень `lib/**.lisp`: домен, файл, рядок, уживань, **арність** | CI `ohoronets-drabyny.yml:43-50` | **так**, `scripts/drabyna-index.py:1-30` |
| 41 | `scripts/migrate-three-pass.py` (2006) | **фактична влада прив'язки**: `core4_d9_callable_rows()` `:909`, `core4_d10_defined_rows()` `:972`, `core4_d1_d8_defined_rows()` `:1036` — правила «координата виклична, якщо в `lib/core4.lisp`/`lib/reason.lisp`/`lib/epistemic.lisp` є конкретне замикання» | `scripts/check-d10-definition-bindings.py:25-33` | ні (код-джерело правил) |
| 42 | `knowledge/domain-width-authority.generated.json` | сертифікат ширини; **пінить `git_blob_sha1` кожного `dN.lisp`** | CI `domain-tables.yml:14-15` | **так**, `scripts/generate-domain-width-certificate.py:105-140` |
| 43 | `knowledge/migration-nonprogram-domain-tables-2026-10-08.json` | `total_rows: 2558` + `git_blob_sha1` на кожен із 11 файлів | CI `migration-nonprogram-domain-tables.yml:14-15` | ні (маніфест) |
| 44 | `tests/semantic/repl-uk-loop-law.lisp:180`, `repl-uk-loop-mutant.lisp:180` | закони, що читають `(domain-table-1)` з усіх 11 файлів | SENS-тести | ні |

### 1.2 Виміряний дрейф (це і є проблема власника)

| Що з чим порівняно | Розбіжність |
|---|---|
| `lib/surface/semantic-registry.flat.lisp` ↔ `lib/domains/d1..d10.lisp` | **227** розбіжних поверхонь у 181 спільному рядку; приклади: `D3:110` san `anukrama` проти `krama` (`d3.lisp:15`); `D8:00101100` ук `остача` проти `модульна-остача` (`d8.lisp`); `D9:110011110` ук `зчепити` проти `рядок-додати` |
| те саме, назви без координати | **19** назв у плоскому реєстрі відсутні в таблицях: `defmacro`, `def`, `largest-chunk`, `equalp?`, `not-greaterp?`, `not-lessp?`, `nondecreasing-from?`, `nonincreasing-from?`, `string?`, `numeric-buffer?`, … |
| `crates/sens/src/function_signatures_generated.rs` ↔ таблиці | **27 із 57** голів підписів не існують у жодній таблиці: `зчепити`, `довжина-тексту`, `рівне?`, `визначити-макрос`, `відрізати`, `кодова-точка-у-текст`, … |
| `knowledge/d5-historical-full-map.json` ↔ `d5.lisp` **за координатою** | збіг лише **16/32**. `10110` у карті — `CADAR` (`behavior: "car(cdr(car(x)))"`), у чинній таблиці — `помножити/TIMES` (`d5.lisp:31`) |
| `knowledge/d6-historical-full-map.json` ↔ `d6.lisp` **за координатою** | збіг лише **8/64**; **11** назв карти взагалі відсутні в таблиці (`REPL`, `LOAD`, `CLOSURE`, `LEXPR`, `SETF`, `DEFVAR`, `TAGBODY`, `NCONC`, `NREVERSE`, `MAPCAR`, `COPY-TREE`) |
| `knowledge/d8-ratified.json` / `d9-ratified.json` / `d10-v18-…json` ↔ таблиці **за координатою** | **256/256**, **512/512**, **1024/1024** — повний збіг |
| `lib/surface/uk-docs.lisp` ↔ таблиці | **0** розбіжностей: 140 записів, 0 хибних координат, 0 хибних назв |
| `lib/surface/uk-sa-coverage.lisp` ↔ таблиці | **~22** зі 155 EN-назв відсутні в таблицях (частина — синоніми: `atom` проти `atom?`) |
| `knowledge/d1-d11-foundation.json` ↔ `lib/domains/d11.lisp` | JSON каже `residents: 43, ratified: false, fixture_only: true, authority: d11-testing-vocabulary-ratified.json`; таблиця має **512** похідних рядків і прямо каже, що словник 43 слів відхилено й заархівовано (`d11.lisp:3-4`) |
| `lib/domains/dN.lisp` ↔ `dN.sx` | різні імена кореня: `domain-table-1` (`d4.lisp:8`) проти `domain-table-4` (`d4.sx:5`); `d4.sx` — це **окрема копія** тих самих 16 рядків |

---

## 2. Що саме має бути в самодостатній таблиці

### 2.1 Правило відбору полів

Поле потрапляє в таблицю, якщо виконується **хоч одна** умова:

- **A.** Воно не виводиться механічно з інших полів тієї самої таблиці.
- **B.** Воно є актом влади (ратифікація), і без нього таблиця не самодостатня.

Поле **не** потрапляє, якщо воно виводиться (тоді воно обчислюється, а не зберігається —
це і є захист від дублювання). Уже сьогодні так поводиться `role`
(`scripts/domain_tables.py:45-51`: `display` для Д2 і `D3:000`, `predicate` за `?` в `en`,
інакше `surface`) — його зберігати не треба.

### 2.2 Повний перелік полів

#### Доменний рівень (один раз на файл)

| Поле | Навіщо | Звідки зараз | Умова |
|---|---|---|---|
| `domain` | ім'я домену | `knowledge/d1-d11-foundation.json:32`; `contracts/*-ratification.lisp` `(domain . D5)` `:10` | A |
| `width` | ширина ключа | `contracts/d5-ratification.lisp:11`; `foundation.json` | A |
| `capacity` | `1 << width` | `contracts/d5-ratification.lisp:12`; `foundation.json` | вивідна з `width` → зберігати **не обов'язково**, але вона є в контрактах |
| `occupancy` | скільки зайнято | `contracts/d5-ratification.lisp:13`; `d9-ratification.lisp:15` | вивідна з кількості рядків → **не зберігати** |
| `distinct-residents` | різних назв | `d9-ratification.lisp:16` | вивідна → **не зберігати** |
| `sanskrit-name` | `uttara1`, `racanā2`, `bīja3`, `daśa10`, `parīkṣā11` | `knowledge/d1-d11-foundation.json:40` (`sanskrit_name`) | A |
| `name-gloss` | «answer / exact yes-no predicate result» | `knowledge/d1-d11-foundation.json:41` (`name_gloss`) | A |
| `authority.status` | `owner-ratified` / `owner-ratified-active` / `UNRATIFIED_REVIEW` | `contracts/d5-ratification.lisp:7`; `d1-d11-foundation.json` `authority_status` | B |
| `authority.issue` | `#3305`, `#3960`, `#4008` | `contracts/d5-ratification.lisp:8` | B |
| `authority.date` | `"2026-10-04"` | `contracts/d5-ratification.lisp:9` | B |
| `authority.file` | `contracts/d5-ratification.lisp` | `sens-exact-domain-export-v1.tsv` колонка `authority_file` | B |
| `normative-map` | шлях до нормативної карти | `contracts/d9-ratification.lisp:17`, `d8-ratification.lisp:17`, `d7-ratification.lisp:13` | B (після переносу вказує на саму таблицю) |
| `laws` | закони домену (`coordinate`, `english`, `ukrainian`, `sanskrit`, `no-phonetic-equivalence` для Д7; `selector-suffix-extension` для Д11) | `contracts/d7-ratification.lisp:16-24`; `lib/domains/d11.lisp:6-14` | A |
| `schema` | версія схеми | кореневий символ `domain-table-1` (`d1.lisp:8`) | A |

#### Рівень рядка (на кожну координату)

| № | Поле | Навіщо | Звідки зараз (де саме) | Умова |
|---|---|---|---|---|
| 1 | `bits` | координата | `lib/domains/dN.lisp` (перший елемент рядка) | A |
| 2 | `ук` | людська поверхня | там же | A |
| 3 | `укр` | людська поверхня | там же | A |
| 4 | `san` | санскритська проєкція | там же | A |
| 5 | `en` | англійська проєкція | там же | A |
| 6 | `LISP` | історичне ім'я | там же | A |
| 7 | `sym` | символічна поверхня | там же | A |
| 8 | `kind` | `function / macro / form / predicate / mutation / value / data` | `lib/surface/uk-docs.lisp:11` `(kinds (form macro function predicate mutation value))`; `crates/sens/src/language_items.rs` `LanguageItemKind`; `crates/sens/src/function_signatures_generated.rs:16` | A (з `en` виводиться лише грубо: `?`→predicate, `!`→mutation) |
| 9 | `arity` | `Exact(n) / AtLeast(n) / Between{min,max}` | `lib/surface/uk-docs.lisp` — з рядка підпису (140 записів); `crates/sens/src/language_items.rs:26-30` (enum `Arity`); `crates/sens/src/function_signatures_generated.rs:17` | A (виводиться з `def`, лише коли `def` є) |
| 10 | `spec` | **що функція робить** (специфікація) | `uk-docs.lisp` опис (140); `knowledge/d5-historical-full-map.json` `behavior` (32); `d6-historical-full-map.json` `behavior` (64); `knowledge/d8-ratified.json` `semantic_behavior` (256); `d9-ratified.json` `semantic_behavior` (512); `d10-v18-semantic-inventory.json` `behavior` (1024); `lib/domains/d4.sx:12` `semantics` (16) | A |
| 11 | `def` | **виконуване визначення** SENS | `lib/domains/d4.sx:12-15` (4 реальні); `lib/surface/d5-definition-bindings.lisp:12-17`; правило — `scripts/migrate-three-pass.py:972-1034` | A |
| 12 | `binding` | чи є конкретне замикання (не «резидентність») | `crates/sens/src/d5..d10_definition_bindings_generated.rs`; `scripts/migrate-three-pass.py:909,972,1036` | вивідна з `def` → **не зберігати**, якщо `def` є; зберігати лише як явний `(binding none)` |
| 13 | `provenance` | звідки взято | `d5/d6-historical-full-map.json` `provenance` («McCarthy 1960 / Lisp 1.5»); `d8/d9-ratified.json` `evidence[]`; `d10-v18-…json` `provenance[]`; `sens-exact-domain-export-v1.tsv` `provenance` (`lib/domains/dN.lisp:рядок`) | A |
| 14 | `stable-id` | стабільний id координати | `d8/d9-ratified.json` `stable_id` (`d9.api.01f2519991001e25`); `d10-v18-…json` `stable_id` (`d10.bridge.6898d14e7d0fafc5`) | A |
| 15 | `status` | `OWNER-RATIFIED / RETIRED-RESERVED / SELECTED-RESEARCH-CANDIDATE` | `d8/d9-ratified.json` `status`; `d10-v18-…json` `status`; `d10-owner-…-20261012.json:5` | B (для Д1–Д7 успадковується з доменного рівня) |
| 16 | `basis` | `coordinate_basis`, `law_status` | `d8/d9-ratified.json` (`owner-ratified-s4-gauge-choice`, `S4-CANONICAL-GAUGE`); `d10` (`OWNER-DIRECTED-ORDERED-FREE-CODE-GAUGE`) | A |
| 17 | `class` | `source_class`, `relation_class` | `d8/d9-ratified.json` (`HISTORICAL-DONOR`, `GUARD-DECISION-ALGEBRA`); `d10` | A |
| 18 | `parent` | звідки похідна | `d5-historical-full-map.json` `parent_d4`; `d6` `parent_d5`; закон Д11 (`d11.lisp:9-12`) | A |
| 19 | `group` | тематична група документації | `lib/surface/uk-docs.lisp` перше поле `(doc <група> …)` — `canon`, `forms`, `arithmetic`, `comparison`, `list`, `io`, `predicate` | A |

**Разом: 7 поверхонь + 12 нових полів рядка + 8 полів доменного рівня.** Кожне поле має
конкретне місце в репозиторії; жодного вигаданого немає.

### 2.3 Покриття полів, яке є сьогодні (не прикрашати)

| Домен | Рядків | `spec` є | `kind`+`arity` є | `def` є | `provenance` є |
|---|---:|---:|---:|---:|---:|
| Д1 | 2 | 0 | 0 | 0 | 0 |
| Д2 | 4 | 0 | 0 | 0 | 0 |
| Д3 | 8 | 7 (`uk-docs`) | 7 | 0 | 0 |
| Д4 | 16 | 16 (`d4.sx`) + 7 (`uk-docs`) | 7 | 4 | 0 |
| Д5 | 32 | 32 | 11 | 6 (`d5-definition-bindings`) | 32 |
| Д6 | 64 | 64 | 15 | ? (`d6_definition_bindings_generated.rs`, 77 рядків) | 64 |
| Д7 | 128 | 0 (гліфи — дані) | 0 | 0 (заборонено, `check-domain-tables.py:104`) | 0 |
| Д8 | 256 | 256 | 22 | ? | 256 (`evidence[]`) |
| Д9 | 512 | 512 | 76 | ? | 512 |
| Д10 | 1024 | 1024 | 2 | ? | 1024 |
| Д11 | 512 | 0 | 0 | 0 | 0 (закон замість цього) |

`spec` є для **1888 із 2558** рядків (73,8 %); `uk-docs` покриває лише **140** (5,5 %).
Після переносу **670 рядків (26 %)** матимуть порожній `spec` — це треба сказати прямо,
а не вдавати повноту.

Окремо: `d6` має **49 унікальних** `behavior` на 64 рядки, `d8` — 246/256, `d9` — 511/512,
`d10` — 1023/1024. Дублікати `spec` — реальність, поле не може бути унікальним ключем.

---

## 3. Формат

### 3.1 Вибір

**Один файл на домен, S-вираз, схема `domain-table-2`.** Не YAML, не TSV, не JSON.

Чому саме так:

| Вимога | Як виконано |
|---|---|
| **SENS читає сам, без сторонніх бібліотек** | S-вираз розбирає наявний `sens::parse` — саме ним уже користується `crates/sens/tests/safety_cost_baseline.rs:425`. SENS-читач `lib/repl-core.lisp:277-410` уже ходить по клітинках рядка пошуком пари `(ім'я значення)` і **до зайвих клітинок толерантний** (`репл-поле-поверхні` повертає `()` на будь-якій парі, чий car не є назвою поверхні) |
| **Людина читає очима** | один рядок = одна координата; перші шість клітинок — у звичному порядку `ук → укр → san → en → LISP → sym`; нові клітинки — після них, кожна з іменем |
| **git показує змістовний diff** | один файл на домен → зміна Д9 не чіпає Д8; зміна однієї клітинки = один змінений рядок; зміна `spec` не переставляє сусідів (рядки впорядковані за `bits`, `check-domain-tables.py:48-50`) |
| **Немає дублювання між файлами** | доменна влада — **один раз** у `(meta …)`, а не в кожному рядку; похідні поля (`role`, `occupancy`, `capacity`, `binding`, `arity` при наявному `def`) не зберігаються взагалі; решта файлів — **генеровані проєкції** з `--check`, а не рукописні копії |

Чому **не** `domain-table-1`: цей символ уже зайнятий строгими читачами
(`crates/sens/build.rs:168-184` — рівно 7 полів; `scripts/check_semantic_registry.py:94` —
`len(row) != 7`; `scripts/domain_tables.py:22-30` — регулярка з `))` у кінці;
`crates/sens-cli/src/repl/surface_catalog.rs:122` — «невідома проєкція»).
Розширити схему мовчки неможливо — її треба версіонувати.

### 3.2 Правила схеми `domain-table-2`

1. Корінь — **рівно один** S-вираз: `(domain-table-2 …)`.
2. **Перший нащадок** — `(meta …)`. Усі інші нащадки — рядки.
3. **Рядок** = `(bits (ук …) (укр …) (san …) (en …) (LISP …) (sym …) <нові клітинки…>)`.
   Перші сім елементів — незмінні за змістом і порядком. Нові клітинки — **іменовані**,
   порядок вільний, кожна не більше одного разу.
4. Правило читання: **нащадок, перший елемент якого не є двійковим словом рівно `width`
   біт, — не рядок.** Це єдине правило, яке треба додати в кожен читач.
5. Відсутня клітинка = «не встановлено», **не** «порожньо». Порожній список `()` вживається
   лише там, де він уже вживається сьогодні (поверхня, `D3:000`, `def`).
6. Кожна клітинка, крім шести проєкцій, має **ім'я-символ**. Безіменних клітинок немає —
   саме безіменність робить поточний формат крихким.
7. Рядки впорядковані за `bits` (0…2^width−1). Дубль координати — помилка.
8. `(meta …)` несе `schema`, `domain`, `width`, `sanskrit-name`, `name-gloss`,
   `authority`, `normative-map`, `laws`. **Несе лише те, що не виводиться.**
9. Ті самі 6 проєкцій у тому самому порядку — щоб `lib/repl-core.lisp` і
   `crates/sens-cli/src/repl/surface_catalog.rs` продовжували працювати без переписування
   логіки пошуку.

### 3.3 Приклад: `lib/domains/d5.lisp` (фрагмент)

Дані взяті дослівно з репозиторію.

```lisp
; lib/domains/d5.lisp — драбина доменів · домен Д5.
; Читають: SENS (lib/surface/semantic-registry-api.lisp), crates/sens/build.rs,
;          crates/sens-cli/src/repl/surface_catalog.rs, scripts/domain_tables.py.
; Рядок = одна координата. Перші шість клітинок — ук → укр → san → en → LISP → sym.
; Решта клітинок іменовані; порядок вільний; кожна не більше одного разу.
; Відсутня клітинка = «не встановлено». () = порожня проєкція.

(domain-table-2
  (meta
    (schema domain-table-2)
    (domain D5)
    (width 5)
    (sanskrit-name vistāra5)
    (name-gloss "expansion / extended language")
    (authority (status owner-ratified) (issue #3305) (date "2026-10-04")
               (file contracts/d5-ratification.lisp))
    (normative-map "lib/domains/d5.lisp")
    (laws ((coordinate . "5-bit exact, capacity 32")
           (identity . "width is part of identity; equal payload across domains does not merge"))))

  (01010 (ук додати) (укр додати) (san yoga) (en plus) (LISP PLUS) (sym +)
    (kind function)
    (group arithmetic)
    (arity (at-least 0))
    (spec "Додає числа без прихованого переходу від точних математичних значень D24+ до неточних.")
    (spec-en "exact rational addition (+)")
    (parent 0101)
    (provenance "McCarthy 1960 / Lisp 1.5"))

  (01011 (ук відняти) (укр відняти) (san viyoga) (en difference) (LISP DIFFERENCE) (sym -)
    (kind function)
    (group arithmetic)
    (arity (at-least 1))
    (spec "Віднімає наступні числа від першого.")
    (spec-en "exact rational subtraction (-)")
    (parent 0101)
    (provenance "McCarthy 1960 / Lisp 1.5"))

  (10110 (ук помножити) (укр помножити) (san guṇana) (en times) (LISP TIMES) (sym *)
    (kind function)
    (group arithmetic)
    (arity (at-least 0))
    (spec "Множить числа.")
    (spec-en "exact rational multiplication (*)")
    (parent 1001)
    (provenance "McCarthy 1960 / Lisp 1.5")))
```

Джерела цього фрагмента:
`d5.lisp:19` (`01010`), `d5.lisp:20` (`01011`), `d5.lisp:31` (`10110`);
`lib/surface/uk-docs.lisp:24-26` (`spec`, `kind`, `group`, `arity`);
`knowledge/d5-historical-full-map.json:100` і сусідні (`spec-en`, `parent`, `provenance`) — для `10110` рядок узято **за назвою `TIMES`** (у карті він стоїть під координатою `10010`);
`contracts/d5-ratification.lisp:7-13` (`authority`);
`knowledge/d1-d11-foundation.json:40-41` (`sanskrit-name`, `name-gloss`).

Зауважте: `10110` у `d5-historical-full-map.json` — це `CADAR`, а в чинній таблиці —
`помножити/TIMES`. Тому `spec-en` для `10110` тут **не** взято з карти за координатою;
його треба взяти за назвою `TIMES` — у карті цей рядок стоїть під координатою `10010` і має `parent_d4: "1001"`.
Це саме та пастка, через яку наївне злиття за координатою неприпустиме.

### 3.4 Приклад: `lib/domains/d4.lisp` — рядок із виконуваним `def`

```lisp
  (0110 (ук решта-першого) (укр решта-першого) (san śeṣa-ādi) (en cdar) (LISP CDAR) (sym ":рп")
    (kind function)
    (arity (exact 1))
    (spec "хвіст голови пари")
    (def (функція (x) (решта (перше x))))
    (provenance "lib/domains/d4.sx:12"))
```

Джерело: `lib/domains/d4.lisp:15` (поверхні), `lib/domains/d4.sx:12` (`semantics`,
`def (решта (перше x))`), `lib/domains/d4.yaml:15`. `spec` тут — **мій переклад**
англійського `semantics` («tail of the head of a cons») з `d4.sx`; дослівного
українського опису для `D4:0110` у репозиторії **немає** (`uk-docs.lisp` його не містить).

**Важливо:** у `d4.sx` `def` записано як `(def (решта (перше x)))` — це **скелет без
параметрів**, `x` вільна. Виконати його як визначення не можна. Тому в прикладі вище
`def` загорнуто в `(функція (x) …)`, щоб арність була вивідною, а вираз — виконуваним.
Тест `safety_cost_baseline.rs:511-520` («a_definition_taken_from_the_table_actually_runs»)
насправді **не** виконує вираз із таблиці: він виконує рядок
`"(визначити x (список 10 20 30)) (перше (решта x))"`, зашитий у код. Тобто властивість
«визначення з таблиці виконуються» сьогодні **не доведена**.

### 3.5 Приклад: `lib/domains/d9.lisp` — рядок із владою й походженням

```lisp
  (000000000 (ук захист-доказ-стан?) (укр захист-доказ-стан?) (san rakṣā-pramāṇa-avasthā)
             (en guard-evidence-status?) (LISP GUARD-EVIDENCE-STATUS?) (sym ())
    (kind predicate)
    (arity (exact 1))
    (spec "test whether guard evidence status is confirmed/partial/unresolved/broken")
    (stable-id "d9.api.01f2519991001e25")
    (status owner-ratified)
    (basis (coordinate owner-ratified-s4-gauge-choice) (law S4-CANONICAL-GAUGE))
    (class (source CANONICAL-SEMANTIC-LAYER-HARVEST) (relation GUARD-DECISION-ALGEBRA))
    (provenance (#3964 #3997 #4002 #4004 #4007 99913a3645576ce0a2035832b549bed574a1591e #4008)))
```

Джерело: `lib/domains/d9.lisp:11` (поверхні); `knowledge/d9-ratified.json:549` і далі
(`stable_id`, `status`, `coordinate_basis`, `law_status`, `source_class`,
`relation_class`, `semantic_behavior`, `evidence`); `contracts/d9-ratification.lisp:9-17`
(доменна влада `#4008`, `normative-map`).

`kind` тут **не** виводиться з `?`: `san` за законом не має `?`
(`check-domain-tables.py:76-79`), а `en` має — тож `kind` усе ж вивідний із `en`.
Для рядків, де `en` порожній (`D3:000`, Д2, Д7), `kind` треба зберігати явно.

### 3.6 Що робити з трьома наявними спробами

| Наявне | Рішення |
|---|---|
| `lib/domains/dN.yaml` (2 файли) | **видалити** після переносу Д1 і Д4. YAML вимагає власного парсера (`scripts/domains_yaml_to_sens.py:28-44`) — друга мова в циклі, чого доктрина забороняє (`scripts/domains_yaml_to_sens.py:4-6`) |
| `lib/domains/dN.sx` (2 файли) | **видалити**. Це копія тих самих рядків; корінь `domain-table-{N}` суперечить схемі; окреме розширення існує лише щоб не потрапити в T5M-скан (`scripts/domains_yaml_to_sens.py:14-17`), а `dN.lisp` і так не сканується |
| `sens-exact-domain-export-v1.tsv` | **залишити, але зробити чистою проєкцією**: `scripts/export_exact_domains.py` має читати владу з `(meta …)` таблиці, а не з `contracts/` (сьогодні він сканує 127 файлів `contracts/*.lisp`, `:106-125`) |

---

## 4. План переносу

Порядок — від малого до великого, по одному домену на PR. Кожен крок самодостатній:
після нього репозиторій консистентний, дублювання для цього домену немає.

### Крок 0. Толерантні читачі (передумова, без зміни даних)

| Файл | Що змінити | Рядків |
|---|---|---|
| `crates/sens/build.rs` | `:181-228` — замінити `fields.len() == 7` і `columns.len() == 6` на «6 проєкцій присутні за іменами; решта клітинок ігнорується»; `:145-165` — приймати `domain-table-2`; `:145` — цикл уже обмежений `1..=10` | ~35 |
| `scripts/domain_tables.py` | `:22-30` — регулярка → розбір за іменами; `:174-210` — пропускати `(meta …)`; додати поля `kind/arity/spec/def/…` у `DomainTableRow` | ~50 |
| `crates/sens-cli/src/repl/surface_catalog.rs` | `:7` `FIXED_SURFACES` залишити; `:112-125` — невідому клітинку **ігнорувати**, а не падати; `:83` — приймати обидва корені | ~12 |
| `scripts/export_exact_domains.py` | `:76-93` — розбір за іменами; `:96-126` — влада з `(meta …)` | ~15 |

Разом ≈ **110 рядків у 4 файлах**. Цей крок нічого не ламає: стара схема читається далі.

### Крок 1. Д1 + Д2 (6 рядків)

- Переноситься: 6 рядків; `spec` порожній (його немає ніде), `kind` = `value` для Д1
  (`d1.sx:6-7` уже має `semantics`), `kind` = `data` для Д2.
- Джерела: `lib/domains/d1.yaml:9-10`, `lib/domains/d1.sx:6-7`; `d2.lisp:9-12`.
- Видаляється: `lib/domains/d1.yaml` (10), `lib/domains/d1.sx` (8).
- Оновлюється: `knowledge/domain-width-authority.generated.json` (blob `d1`, `d2`),
  `lib/domains/packed/SHA256SUMS` + `d2.gz`,
  `knowledge/migration-nonprogram-domain-tables-2026-10-08.json` (blob `d1`, `d2`).
- Розмір: **6 рядків переписано, 18 рядків видалено, 3 артефакти перегенеровано.**

### Крок 2. Д3 + Д4 (24 рядки)

- Переноситься: `spec`, `kind`, `group`, `arity` — 7 записів `uk-docs.lisp:14-20` для Д3 і
  `:21-81` для Д4; `spec`+`def` для всіх 16 рядків Д4 з `lib/domains/d4.sx:9-24`.
- Увага: `D3:000` — усі шість поверхонь мусять бути буквально `()` (`check-domain-tables.py:49-55`).
- Видаляється: `lib/domains/d4.yaml` (24), `lib/domains/d4.sx` (22),
  `scripts/domains_yaml_to_sens.py` (88), `lib/surface/uk-docs.lisp` — **частина** про Д3/Д4
  (14 рядків із 155); повністю файл видаляється на кроці 6.
- Розмір: **24 рядки переписано, 134 рядки видалено.**

### Крок 3. Д5 (32 рядки)

- Переноситься: `spec-en`, `parent`, `provenance` — **за назвою**, не за координатою
  (`knowledge/d5-historical-full-map.json`, 32 записи); `def` — 6 записів
  `lib/surface/d5-definition-bindings.lisp:12-17`; `spec`, `group`, `arity` —
  11 записів `uk-docs.lisp:23-54`.
- **Критично:** лише 16 із 32 координат збігаються; решта 16 мапиться за `LISP`/`en`.
  Після злиття — контрольний скрипт, що `en`/`LISP` у рядку не змінилися.
- Видаляється: `knowledge/d5-historical-full-map.json` (276),
  `lib/surface/d5-definition-bindings.lisp` (18).
- Переприв'язується: `scripts/generate-domain-owner-registry.py:25,53` (читав карту Д5 —
  має читати таблицю).
- Розмір: **32 рядки переписано, 294 рядки видалено, 1 скрипт правлено.**

### Крок 4. Д6 (64 рядки)

- Переноситься: `spec-en`, `parent`, `provenance` — `knowledge/d6-historical-full-map.json`,
  **лише 8 із 64 за координатою**, 45 за назвою, **11 назв не мають відповідника**
  (`REPL`, `LOAD`, `CLOSURE`, `LEXPR`, `SETF`, `DEFVAR`, `TAGBODY`, `NCONC`, `NREVERSE`,
  `MAPCAR`, `COPY-TREE`) — ці 11 лишаються як `(provenance "historical D6 vocabulary, no current coordinate")`
  у звіті, а не в таблиці.
- `def` — з `crates/sens/src/d6_definition_bindings_generated.rs` (77 рядків), який уже
  генерується **з таблиці** (`:2`), тож це не нове джерело.
- Видаляється: `knowledge/d6-historical-full-map.json` (88).
- Розмір: **64 рядки переписано, 88 рядків видалено.**

### Крок 5. Д7 (128 рядків) — найдорожчий за рішенням, найдешевший за обсягом

- Переноситься: `kind` = `data`, `spec` порожній, `(laws …)` з `contracts/d7-ratification.lisp:16-24`.
- **Рішення власника потрібне:** сьогодні нормативна карта Д7 — це
  `knowledge/d7-keyboard-v2-ratified.json` (924 рядки), і контракт вказує на неї
  (`contracts/d7-ratification.lisp:13`). Перенести гліфи в таблицю = **переписати акт
  власника**. Без цього кроку таблиця Д7 не самодостатня, а з ним — змінюється
  нормативне джерело. Пропоную: гліфи в таблицю, JSON → `historical-v1-map` лише.
- Видаляється: `knowledge/d7-keyboard-v2-ratified.json` (924) після перепису контракту.
- Правки: `scripts/check-domain-tables.py:104-143` (читає JSON), `scripts/check-d7-runtime-projection.py`,
  `scripts/d7_source_projection.py`, `contracts/d7-ratification.lisp:13`.
- Розмір: **128 рядків переписано, 924 рядки видалено, 4 файли правлено.**

### Крок 6. Д8 + Д9 (768 рядків) — найбільша економія

- Переноситься **за координатою** (збіг 256/256 і 512/512):
  `stable-id`, `status`, `basis`, `class`, `spec`, `provenance` — з
  `knowledge/d8-ratified.json` (5413) і `knowledge/d9-ratified.json` (11291).
- `spec` із `uk-docs.lisp` (22 записи для Д8, 76 для Д9) **замінює** англійський
  `semantic_behavior` як людський `spec`, а `semantic_behavior` зберігається як `spec-en`.
  Після цього `lib/surface/uk-docs.lisp` (155) видаляється повністю.
- Видаляється: `knowledge/d8-ratified.json` (5413), `knowledge/d9-ratified.json` (11291),
  `lib/surface/uk-docs.lisp` (155).
- **Блокер:** `contracts/d8-ratification.lisp:14` і `d9-ratification.lisp:17` вказують
  `normative-map` на ці JSON. Видалити JSON можна лише переписавши `normative-map` на
  `lib/domains/d8.lisp` / `d9.lisp`. Це **рішення власника** (перевидання акта).
- Правки: `scripts/check-domain-tables.py:12-14,160-185`, `scripts/generate-domain-owner-registry.py:28-29,53-59`,
  `scripts/migrate-three-pass.py:909,1036` (перевіряти, що правило callable не читає JSON).
- Розмір: **768 рядків переписано, 16 859 рядків видалено, 3 скрипти + 2 контракти правлено.**

### Крок 7. Д10 (1024 рядки) — найбільший файл

- Переноситься за координатою (1024/1024): `stable-id`, `status`, `basis`, `class`, `spec`,
  `provenance` з `knowledge/d10-v18-semantic-inventory.json` (27423).
- `status` у рядках — `SELECTED-RESEARCH-CANDIDATE` (1003) і
  `…-REVIEW-PENDING` (21), **`ratified_resident` = false у всіх 1024**; при цьому власник
  ратифікував увесь Д10 атомарно (`knowledge/d10-owner-whole-domain-ratification-20261012.json:5-13`).
  Ці два факти не суперечать, але в таблиці їх треба розвести: доменний
  `(authority (status owner-ratified) …)` + рядковий `(status selected-research-candidate)`.
- `def` — з `crates/sens/src/d10_definition_bindings_generated.rs` (325), який уже
  генерується з інвентаря через `scripts/migrate-three-pass.py:972-1034`.
- Видаляється: `knowledge/d10-v18-semantic-inventory.json` (27423). **Блокер:**
  `lib/domains/d10.lisp:3` посилається на нього як на «канонічну відповідність», а
  `knowledge/d1-d11-foundation.json` дає Д10 `authority: "lib/domains/d10.lisp"` —
  самореференція, яку треба розв'язати.
- Розмір: **1024 рядки переписано, 27 423 рядки видалено, 3 файли правлено.**

### Крок 8. Д11 (512 рядків) + прибирання залишків

- Д11: `(laws (selector-suffix-extension …))`, `(parent <10 біт>)`, `(suffix 0|1)`,
  `(status working-extension-unratified)`. `spec` = композиція з батька.
- Видаляється: `knowledge/d11-selector-seed.json` (2158),
  `lib/domains/archive/d11-rejected-43.lisp` (архів — залишити).
- Окремо: **виправити** `knowledge/d1-d11-foundation.json` — він досі каже про Д11
  `residents: 43, ratified: false, fixture_only: true`, хоча таблиця має 512 рядків
  (`d11.lisp:3-4`). Це вже наявна помилка, не спричинена переносом.
- Видаляється далі (другі джерела поверхонь):
  `lib/surface/semantic-registry.flat.lisp` (194) — після того, як
  `scripts/generate-flat-semantic-registry.py` читатиме таблиці напряму;
  `lib/surface/function-signatures.lisp` (9) — дані переїхали в `kind`/`arity`/`spec`;
  `lib/surface/uk-sa-coverage.lisp` (242) і `lib/surface/uk-name-audit.lisp` (54) —
  перенести `notes`/обґрунтування в `spec`, інакше це третє джерело поверхонь;
  `knowledge/current-exact-domain-corpus.tsv` (255) — замінюється проєкцією таблиць.
- Розмір: **512 рядків переписано, ~2800 рядків видалено, 5 файлів правлено.**

### Зведення

| Крок | Рядків переписано | Рядків видалено | Файлів правлено | Ризик |
|---|---:|---:|---:|---|
| 0 | — | — | 4 (~110 рядків) | низький |
| 1 Д1+Д2 | 6 | 18 | 3 | низький |
| 2 Д3+Д4 | 24 | 134 | 4 | низький |
| 3 Д5 | 32 | 294 | 3 | **середній** (злиття за назвою) |
| 4 Д6 | 64 | 88 | 3 | **високий** (11 назв без координати) |
| 5 Д7 | 128 | 924 | 4 | **високий** (перепис акта) |
| 6 Д8+Д9 | 768 | 16 859 | 6 | **високий** (перепис 2 актів) |
| 7 Д10 | 1024 | 27 423 | 4 | **високий** (самореференція) |
| 8 Д11+залишки | 512 | ~2 800 | 6 | середній |
| **Разом** | **2558** | **~48 500** | — | |

Плюс обов'язкові перегенерації після **кожного** кроку (див. §5.4): 3 артефакти.

### Що НЕ видаляється і чому

Генеровані проєкції **не** є дублюванням, якщо вони відтворювані з таблиці й перевіряються
на свіжість: `crates/sens/src/*_generated.rs` (усі 12), `knowledge/domain-width-authority.generated.json`,
`knowledge/drabyna-index.json`, `lib/domains/packed/*.gz`,
`sens-exact-domain-export-v1.tsv`. Їхнє призначення — швидкість і міжмовний транспорт,
а не друга влада. Правило: **генерована проєкція дозволена; рукописна копія — ні.**

---

## 5. Ризики

### 5.1 Хто читає старі файли і що зламається

| Читач | Що зламається | Рядок |
|---|---|---|
| `crates/sens/build.rs` | `assert_eq!(fields.len(), 7, "row must contain bits and six projections")` → паніка на кожному рядку з новою клітинкою | `:181-184` |
| там же | `assert_eq!(columns.len(), 6)` → паніка | `:225-227` |
| там же | `assert_eq!(symbol(root_form[0]), "domain-table-1")` → «unsupported table schema» | `:168-172` |
| `scripts/check_semantic_registry.py` | `len(row) != 7` → «очікується слово і шість проєкцій» | `:94` |
| там же | `len(rows) != expected` → зламається від `(meta …)` якщо його рахувати рядком | `:89-90` |
| `scripts/domain_tables.py` | регулярка `ROW` вимагає `(sym …))` у кінці рядка → `ValueError: malformed canonical domain-table row` на **кожному** рядку | `:22-30` |
| там же | `len(rows) != 1 << width` → зламається від `(meta …)` | `:207-209` |
| 8 скриптів через `domain_tables.py` | `check-domain-tables.py`, `check-domain-surfaces-d1-d4.py`, `generate-domain-width-certificate.py`, `migrate-three-pass.py`, `export_exact_domains.py`, `check-d5/d6/d9/d10-definition-bindings.py`, `generate-domain-owner-registry.py` | — |
| `crates/sens-cli/src/repl/surface_catalog.rs` | `:122` «невідома проєкція {surface}» → REPL перестає резолвити імена; `:83` вимагає корінь `domain-table-1` | `:83`, `:112-125` |
| `scripts/check-domain-tables.py` | `:201` `total != 1022` → «expected D1-D9 current residents total 1022» | `:201` |
| `translator.zig` | `@embedFile` 11 таблиць у comptime-індекс; ріст файлів = ріст бінарника транслятора | `:14-24` |

### 5.2 Які тести впадуть

| Тест / свідок | Чому |
|---|---|
| `scripts/check-domain-table-readable.lisp:77` | вимагає `(перше форма) == domain-table-1` для Д1–Д10 |
| `scripts/check-domain-table-readable.lisp:84-100` | рахує `(довжина (рядки-домену дN))` == 2, 4, 8, 16, 32, 64, 256 → `(meta …)` додає 1 |
| `crates/sens/tests/safety_cost_baseline.rs:446` | `domain_table_rows(1) == 2` |
| `crates/sens/tests/safety_cost_baseline.rs:451` | `domain_table_rows(4) == 16` |
| `crates/sens/tests/safety_cost_baseline.rs:413-421,459-463` | читає `d{domain}.sx`, а не `dN.lisp` — після видалення `.sx` тест падає з «не читається» |
| `crates/sens/tests/safety_cost_baseline.rs:511-520` | тест «визначення з таблиці виконується» насправді виконує зашитий рядок; після переносу його треба переписати, щоб він **читав `def` із таблиці** |
| `scripts/check-trilingual-surface.lisp:26` | звіряє `(перше форма)` з `domain-table-1` |
| `scripts/check-domain-logic-laws.lisp:80` | `(тотожне? (перше (читати-всі …)) (як-є domain-table-1))` |
| `tests/semantic/repl-uk-loop-law.lisp:180` і `repl-uk-loop-mutant.lisp:180` | закон очікує `(д1 (domain-table-1))` … `(д10 (domain-table-1))` |
| `scripts/check-domain-tables.py:189-201` | унікальність `ук/укр/san` по Д1–Д9 — нові поля не впливають, але `(meta …)` зламає обхід |
| `scripts/check_semantic_registry.py:134` | `total != 2046` |
| CI `domain-tables.yml:14-15` | `generate-domain-width-certificate.py --check` — пінить `git_blob_sha1` **кожного** `dN.lisp` |
| CI `migration-nonprogram-domain-tables.yml:14-15` | пінить `git_blob_sha1` + `expected_rows` на файл; `total_rows: 2558` |
| CI `domain-tables.yml:17` | `cargo test -p sens --test domain_width_authority_test` — **NOT_VERIFIED**, чи є такий тест-файл (я не знайшов у `crates/sens/tests/`) |
| CI `migration-nonprogram-domain-tables.yml` | запускає `tests/test_migration_nonprogram_domain_tables.py` — **файлу в репозиторії немає** (`find` не знайшов); тобто цей workflow або падає, або вимкнений — **NOT_VERIFIED** |

### 5.3 Де буде дублювання під час перехідного періоду

1. **Вікно на домен.** Якщо перенести дані в таблицю, а `knowledge/dN-*.json` не видалити в
   тому самому PR — та сама інформація живе двічі. Для Д5/Д6/Д8/Д9/Д10 це означає, що
   наступна правка специфікації в одному місці тихо розійдеться з іншим. **Правило: перенос
   і видалення — один коміт на домен, без винятків.**
2. **`(meta …)` проти `knowledge/d1-d11-foundation.json`.** Після кроку 1 доменна влада
   буде і в таблиці, і в foundation.json (його читають `check-domain-tables.py:146` і
   `generate-domain-width-certificate.py:17`). Тримати доведеться обидва, доки не
   переписано ці два скрипти — і саме тут найдовше житиме дублювання.
3. **`uk-docs.lisp` проти таблиці.** 140 записів переїжджають частинами (кроки 2, 3, 6).
   До кроку 6 файл існує, і кожен перенесений запис — тимчасовий дубль.
4. **`semantic-registry.flat.lisp`.** Уже сьогодні дублює поверхні й **уже розійшовся на
   227 місцях**. Поки він генерується з `semantic_registry_generated.rs`, який, у свою
   чергу, походить із `semantic-registry.flat.lisp`, — це замкнене коло, не проєкція.
   Після кроку 0 треба перевести генератор на таблиці, інакше дрейф просто переїде.
5. **`dN.sx` проти `dN.lisp`.** Уже дубль (16 рядків Д4 у двох місцях). Видалити на кроці 2,
   не пізніше.
6. **`lib/domains/packed/*.gz`.** Поки не перегенеровані — транслятор працює зі старою
   таблицею (`domain_packed.zig:8-26` це прямо попереджає). Дубль на весь час між
   комітом таблиці й комітом `.gz`.

### 5.4 Обов'язкові перегенерації після кожного кроку

1. `python3 scripts/generate-domain-width-certificate.py` → `knowledge/domain-width-authority.generated.json`
   (`git_blob_sha1` на домен).
2. `python3 scripts/pack_domains.py` → `lib/domains/packed/` + `SHA256SUMS` (для Д2, Д7, Д10, Д11).
3. Оновити `knowledge/migration-nonprogram-domain-tables-2026-10-08.json`
   (`git_blob_sha1`, `previous_pinned_git_blob_sha1`, `expected_rows`, `total_rows`).
   Прецедент такого оновлення в репо вже є — поле `previous_pinned_git_blob_sha1`.
4. `python3 scripts/drabyna-index.py` → `knowledge/drabyna-index.json`, `knowledge/drabyna.md`
   (CI `ohoronets-drabyny.yml:49-50` падає, якщо індекс не збігається).
5. `python3 scripts/export_exact_domains.py` → `sens-exact-domain-export-v1.tsv`.

### 5.5 Ризики змісту, не механіки

1. **Неправильне злиття за координатою для Д5/Д6.** 16 із 32 та 56 із 64 рядків отримають
   специфікацію чужої функції. Це найнебезпечніша помилка всього переносу: вона не падає
   ні в одному тесті, бо `spec` не перевіряється проти чогось. **Обов'язково:** злиття
   лише за `LISP`/`en`, з окремим контрольним скриптом.
2. **Неповнота.** Після переносу 670 рядків (26 %) матимуть порожній `spec`, і майже всі —
   порожній `def`. Не можна подавати таблицю як «повну семантику». У `README.md:92` уже
   зафіксовано: «Ратифікація домену не доводить повноти його виконання».
3. **`def` як скелет.** `(def (решта (перше x)))` у `d4.sx` не виконується (вільна `x`).
   Якщо перенести це дослівно, поле `def` стане декоративним. Треба або загортати в
   `(функція (x) …)`, або ввести `(body …)` + `(params …)` окремо.
4. **`spec` не унікальний.** 15 дублікатів у Д6, 10 у Д8, по 1 в Д9/Д10. Не робити з нього
   ключ і не будувати на ньому перевірку унікальності.
5. **Д11 уже суперечить сам собі** (`foundation.json` — 43 resident, `d11.lisp` — 512).
   Переносити Д11, не виправивши це, означає закріпити суперечність у таблиці.
6. **`authority` для Д1–Д7 — лише доменний.** У `contracts/` влада записана на домен
   (`(domain . D5)`), а не на координату. Рядковий `(authority …)` для цих доменів буде
   або порожнім, або копією доменного — копіювати не треба, успадковувати.
7. **`(meta …)` ламає всі лічби нащадків.** 6 місць рахують дітей кореня. Альтернатива,
   яка цього уникає: `(meta …)` як **окремий** файл `lib/domains/dN.meta.lisp` — але тоді
   таблиця не самодостатня за визначенням власника. Я рекомендую `(meta …)` у таблиці й
   свідоме оновлення 6 лічб, а не 11 додаткових файлів.

### 5.6 Чого я не перевірив

- **NOT_VERIFIED:** чи справді `lib/repl-core.lisp` коректно пропускає `(meta …)` на всіх
  шляхах читання. Я прочитав `репл-поле-поверхні` (`:307-320`) і
  `репл-біти-збігаються?` (`:156-172`) і **за текстом** вони толерантні до нащадка, чий
  перший елемент — не двійкове слово. Але без `cargo`/`sens` я не виконав жодного свідка.
- **NOT_VERIFIED:** чи є `crates/sens/tests/domain_width_authority_test.rs`
  (CI `domain-tables.yml:17` на нього посилається).
- **NOT_VERIFIED:** чи є `tests/test_migration_nonprogram_domain_tables.py`
  (CI `migration-nonprogram-domain-tables.yml:14-15` на нього посилається; `find` не знайшов).
- **NOT_VERIFIED:** фактичний вплив росту таблиць на розмір бінарника `translator.zig` —
  я не компілював. Оцінка «647 КіБ → ~1,4 МБ» — арифметика на основі середньої довжини
  рядка (90–455 Б) і очікуваного приросту ~200–250 Б на рядок для Д8–Д10.
- **NOT_VERIFIED:** чи `scripts/migrate-three-pass.py:1036` (`core4_d1_d8_defined_rows`)
  покриває Д7 — за назвою «D1..D8», але я не простежив, чи Д7 потрапляє у вибірку.

---

## 6. Відкриті питання

1. **Перепис актів влади.** Кроки 5, 6, 7 вимагають змінити `normative-map` у
   `contracts/d7-ratification.lisp:13`, `d8-ratification.lisp:17`, `d9-ratification.lisp:17`
   з `knowledge/*.json` на `lib/domains/dN.lisp`. Це перевидання акта власника — без вашого
   рішення кроки 5–7 неможливі, і таблиці Д7–Д10 самодостатніми не стануть.
2. **`spec` однією мовою чи двома?** У репозиторії є українські описи (`uk-docs`) і
   англійські (`behavior`/`semantic_behavior`), і вони не переклади один одного
   (напр. Д8 `mod`: укр `модульна-остача`, англ. «remainder of integer division»).
   Пропоную `(spec "…")` = укр, `(spec-en "…")` = англ. Чи це прийнятно?
3. **`def` — повне визначення чи тіло?** `(def (функція (x) (решта (перше x))))` дає
   арність, але дублює `(arity …)`. `(body …)` + `(params …)` не дублює, але додає два поля.
   Що обираєте?
4. **`(meta …)` у таблиці чи окремий `dN.meta.lisp`?** Я рекомендую в таблиці (ціна —
   оновити 6 місць, що рахують нащадків кореня). Окремий файл не ламає нічого, але
   порушує «самодостатність одного файлу».
5. **Що робити з 11 назвами Д6 без координати** (`REPL`, `LOAD`, `SETF`, `MAPCAR`, …)?
   Викинути як історію, чи завести для них окремий `knowledge/d6-retired-names.json`?
6. **Чи переносити `sym`-клітинки Д7** (клавіатурні гліфи) — вони вже в таблиці, але
   нормативний JSON окремо. Чи можна вважати таблицю нормативною для Д7?
7. **Чи потрібен перехідний `domain-table-1`-читач назавжди** (для зовнішніх споживачів
   CML, які читають `sens-exact-domain-export-v1.tsv`), чи TSV і так їх покриває?


## Поточний placement audit · 2026-12-26

Попередній нижчеописаний інвентар фіксує кілька історичних прототипів. Поточна фактична картина уточнена окремим [аудитом розміщення визначень](contract-13/DOMAIN-DEFINITION-PLACEMENT-AUDIT.uk.md):

- 1 008 legacy тіл функцій D4–D11 у `mccarthy-core/domains/dN.lisp`, exact-key зіставлених з власними domain surface rows.
- 73 непорожніх `def` у generated `lib/domains/dN.yaml`: D4 5, D5 8, D9 30, D10 30. Вони прив'язані до відповідних ключів, але не є підтвердженим same-row canonical SENS definition: YAML прямо позначає себе як generated view, а `dN.lisp` — джерелом істини; тексти `def` не збігаються дослівно з legacy function bodies.
- 8 записів глобального `lib/domains/definitions.sens` (D4/D5). Це shared registry, який треба рознести по власних таблицях; 6 координат мають legacy body іншого тексту, 2 не мають відповідного legacy function body.
- `lib/repl-core.lisp` — чинний SENS v1 reader для `domain-table-1`; `lib/domains/read-domain-table.lisp` — незапущений draft.
- Історичні шляхи `lib/domain-table-v2-reader.lisp`, `lib/domains/d11-v2.lisp`, `crates/sens/src/domain_table_v2.rs`, v2 law/mutant tests та generator, згадані в старому transition doc, відсутні в поточному main.

Отже, generated `def`-поля та central registry не можна рахувати як завершене перенесення. Канонічне тіло повинно жити в тому самому записі власної Dn-таблиці, а читач має довести його через SENS REPL.
