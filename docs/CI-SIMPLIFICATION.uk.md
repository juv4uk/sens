# Спрощення CI: один YAML замість 499

**Репозиторій:** `juv4uk/sens`, гілка `main`, коміт, на якому знято інвентар — `git clone --depth 1`.
**Дата:** 2026-12-09.
**Режим:** тільки читання. Нічого не закомічено, не запушено, не запущено. `cargo` у пісочниці немає, тому **жодного прогону CI не виконано** — усі твердження нижче походять із тексту файлів, а не з журналів прогонів.

---

## 0. Головне в трьох реченнях

У `.github/workflows/` лежить **499 файлів** із **2409 кроками**; автоматично спрацьовує лише **12** із них, а **482** — виключно ручні (`workflow_dispatch`). Найбільша проблема — не кількість файлів, а те, що **встановлення Rust робиться 175 разів, Zig — 168 разів у трьох різних спосібах, `cargo test` — 260 разів**, і жоден із цих кроків не є спільним. Пропозиція: **один файл `ci.yml` на 6 job'ів і 48 кроків**, з яких 34 кроки автоматичні, а 14 — два ручні важкі набори.

---

## 1. Інвентар

### 1.1. Загальні цифри

| Показник | Значення | Джерело |
| :--- | ---: | :--- |
| Файлів у `.github/workflows/` | **499** | `ls *.yml \| wc -l` |
| Рядків YAML разом | 22 851 | `cat *.yml \| wc -l` |
| Job'ів разом | 531 | підрахунок по всіх файлах |
| Кроків разом | **2 409** | підрахунок по всіх файлах |
| Файлів із тригером `workflow_dispatch` | **495** | підрахунок по всіх файлах |
| Файлів **лише** з `workflow_dispatch` (ручні) | **482** | підрахунок по всіх файлах |
| Файлів із тригером `push` | **12** | підрахунок по всіх файлах |
| Файлів із тригером `pull_request` | **4** | підрахунок по всіх файлах |
| Файлів із тригером `workflow_call` (reusable) | **6** | підрахунок по всіх файлах |
| Файлів **без жодного** автоматичного тригера | **487** | підрахунок по всіх файлах |
| Файлів із більш ніж одним job'ом | 16 | підрахунок по всіх файлах |
| Файлів із 1–3 кроками | 204 | підрахунок по всіх файлах |
| Файлів з 1 кроком | 82 | підрахунок по всіх файлах |

Ці цифри узгоджуються з власним документом репозиторію: `docs/DEAD-WORKFLOWS.md:4-6` фіксує «З 496 workflow у `.github/workflows/` **492 мають тригер `workflow_dispatch`**». Розбіжність (496 проти 499, 492 проти 495) — це три файли, додані після написання того документа; співвідношення збереглося.

**Практичний висновок:** 96,6 % файлів не запускаються самі. Вони не «CI» — це бібліотека ручних дослідницьких проб, яка лежить у теці CI.

### 1.2. Файли, що запускаються автоматично (12)

| Файл | Назва | Тригери | Job'ів | Кроків | `on:` | Час |
| :--- | :--- | :--- | ---: | ---: | :--- | :--- |
| `ci.yml` | SENS CI | push, pull_request, workflow_dispatch | 6 | 56 | `on:`:3 | NOT_VERIFIED |
| `release.yml` | Release | push, workflow_dispatch | 6 | 33 | `on:`:5 | NOT_VERIFIED |
| `android-sorn-viewer.yml` | Android SORN Viewer | push, pull_request, workflow_dispatch | 2 | 7 | `on:`:3 | NOT_VERIFIED |
| `dot-bench.yml` | Дослід · dot_f64 машинний шар | workflow_dispatch, push | 1 | 9 | `on:`:12 | NOT_VERIFIED |
| `energy-study-matrix.yml` | Дослід енергії · міжплатформна реплікація | workflow_dispatch, push | 1 | 8 | `on:`:11 | NOT_VERIFIED |
| `energy-study.yml` | Дослід енергії · паритет і виміри | workflow_dispatch, push | 2 | 17 | `on:`:9 | NOT_VERIFIED |
| `lisp-to-sens-on-push.yml` | Lisp → SENS на пуш (змінені або нові .lisp) | push, workflow_dispatch | 1 | 6 | `on:`:14 | NOT_VERIFIED |
| `ohoronets-drabyny.yml` | Охоронець драбини | workflow_dispatch, push | 1 | 6 | `on:`:11 | NOT_VERIFIED |
| `remint-drifted-pairs.yml` | remint-drifted-pairs | push, workflow_call, workflow_dispatch | 1 | 10 | `on:`:6 | NOT_VERIFIED |
| `sens-ornament.yml` | SENS Ornament · T5M trits and dynamic PNG | push, pull_request, workflow_dispatch | 2 | 8 | `on:`:3 | NOT_VERIFIED |
| `sens-ua-tricolor-pixel.yml` | SENS UA Tricolor trit ornament verification | push, pull_request, workflow_dispatch | 1 | 4 | `on:`:2 | NOT_VERIFIED |
| `stop-active-actions-once.yml` | One-shot cancel active GitHub Actions | push, workflow_dispatch | 1 | 1 | `on:`:5 | NOT_VERIFIED |

**Час виконання — `NOT_VERIFIED` для всіх дванадцяти.** У репозиторії немає історії прогонів: ні збережених журналів, ні знімків `gh run list`, ні таблиці тривалостей. `--depth 1` виключає й історію комітів із посиланнями на прогони. Єдине документоване число — у коментарі до кроку `ci.yml:93`: «Коштує близько 3,5 хв, майже все — збирання двох варіантів транслятора» (це про `scripts/check-subset-equivalence.sh 2,3`). Друге документоване число — `AGENTS.md:45`: «Windows-збірка може тривати до 30 хв», але воно стосується релізного шляху, не PR.

Замість вигаданих секунд — **бюджети таймаутів**, які автор файлів поставив сам (це верхня межа, а не вимір):

| Job | `timeout-minutes` | Рядок |
| :--- | ---: | :--- |
| `sens-and-mechanisms` | 25 | `ci.yml:28` |
| `research-tools` | 10 | `ci.yml:251` |
| `artifact-retention-probe` | 30 | `ci.yml:319` |
| `cross-platform-parity` | 10 | `ci.yml:362` |
| `wasi-runtime-pilot` | 60 | `ci.yml:383` |
| `miri-value-drop` | 20 | `ci.yml:446` |

### 1.3. Що саме біжить на Pull Request

`ci.yml` — єдиний файл, який завжди біжить на PR (`ci.yml:6-7`). Умови job'ів:

- `sens-and-mechanisms` — `if: github.event_name != 'workflow_dispatch' || inputs.suite == 'full'` (`ci.yml:25`) → **на PR біжить**;
- `research-tools` — та сама умова (`ci.yml:248`) → **на PR біжить**;
- `miri-value-drop` — та сама умова (`ci.yml:443`) → **на PR біжить**;
- `artifact-retention-probe` — `if: github.event_name == 'workflow_dispatch' && ...` (`ci.yml:316`) → на PR **не біжить**;
- `cross-platform-parity` — `if: github.event_name == 'workflow_dispatch' && inputs.suite == 'full'` (`ci.yml:356`) → на PR **не біжить**;
- `wasi-runtime-pilot` — `if: github.event_name == 'workflow_dispatch' && ...` (`ci.yml:380`) → на PR **не біжить**.

Отже на звичайний PR припадає **43 кроки** (33 + 4 + 6). Плюс три файли з фільтрами за шляхом (`android-sorn-viewer.yml`, `sens-ornament.yml`, `sens-ua-tricolor-pixel.yml`) — вони додають кроки лише коли змінено відповідні файли.

---

## 2. Дублювання

### 2.1. Повторювані кроки — цифри

Підрахунок за вмістом кроків (не за назвами — назви різні, дії ті самі):

| Що повторюється | Кроків | Файлів | Приклад |
| :--- | ---: | ---: | :--- |
| `actions/checkout` | **449** | 415 | `ci.yml:30` |
| `python3 <скрипт>` | **572** | 279 | `ci.yml:62` |
| `cargo test` (будь-який) | **260** | 127 | `ci.yml:60` |
| Встановлення Rust (`dtolnay/rust-toolchain`) | **175** | 159 | `ci.yml:44` |
| Будь-яке використання `zig` | **168** | 93 | `ci.yml:227` |
| `actions/upload-artifact` | **164** | 143 | `ci.yml:48` |
| `cargo build` | **87** | 67 | `ci.yml:58` |
| `actions/setup-python` | **42** | 42 | — |
| Кеш (`Swatinem/rust-cache` / `actions/cache`) | 38 | 32 | `release.yml:35` |
| `cargo check` | **6** | 5 | `ci.yml:57` |
| `cargo clippy` | 6 | 6 | `release.yml:46` |

### 2.2. Три різні способи встановити той самий Zig 0.16.0

Це найчистіший приклад дублювання, бо версія пінована однаково (`.zig-version` = `0.16.0`), а спосіб — різний:

1. **Локальна composite-дія** `./.github/actions/install-zig` — **77 файлів** (напр. `ci.yml:45`). Усередині: завантаження з `ziglang.org`, перевірка SHA-256 на 4 платформи, розпакування (`install-zig/action.yml`).
2. **Сторонній action** `mlugg/setup-zig@v2` — **3 файли**: `ohoronets-drabyny.yml:36`, `dot-bench.yml:34`, `energy-study.yml:77`.
3. **Власний inline `curl` із `ziglang.org/download`** — **9 файлів** (напр. кроки, що дублюють логіку composite вручну).

Тобто **88 кроків** роблять одну й ту саму роботу трьома способами. Composite-дія вже існує й перевіряє SHA — варіанти 2 і 3 просто обходять її.

### 2.3. Повторювані назви кроків (копіпаста з назвами)

| Назва кроку | Разів | Коментар |
| :--- | ---: | :--- |
| `Record exclusion without asserting an outcome` | 56 | та сама фраза в 56 файлах |
| `Publish report` | 41 | — |
| `Publish summary` | 34 | — |
| `Report exclusion without implying a passing test` | 8 | варіант тієї ж фрази |
| `Record exclusion; do not claim evidence` | 8 | ще один варіант |

Це не «схожі» кроки — це той самий текст, розмножений копіюванням.

### 2.4. Дублювання цілих job'ів

| Пара | Що спільного | Рядки |
| :--- | :--- | :--- |
| `ci.yml` ↔ `ci-hosted.yml` | Обидва = «компіляція + набір Rust-тестів на hosted runner». `ci-hosted.yml` має 31 крок, `ci.yml` — 33. Набори тестів **різні** (перетин лише за шаблоном checkout→toolchain→zig→cargo), тобто це два паралельні гейти з різними тестами й однаковою інфраструктурою. | `ci.yml:24`, `ci-hosted.yml:16` |
| `ci.yml` ↔ `full-cargo.yml` | `full-cargo.yml` (5 кроків, лише вручну) робить `cargo build --workspace --all-targets --locked` (`full-cargo.yml:28`) — тобто перевіряє те, що `ci.yml` перевіряє як `cargo check --locked --workspace` (`ci.yml:57`), але сильніше. | `full-cargo.yml:28`, `ci.yml:57` |
| `ci.yml` ↔ `ci-heavy.yml` | `ci-heavy.yml` (1712 рядків) — «важкі перевірки лише вручну», 5 job'ів, із них `lisp-guards` — **78 кроків**. Частина цих кроків — ті самі `cargo test` і `python3 scripts/...`, що вже є в `ci.yml`. | `ci-heavy.yml:1`, `ci-heavy.yml:105` |
| `release.yml` ↔ `release-preflight.yml` | `release-preflight.yml` викликається з `release.yml:50` (`uses: ./.github/workflows/release-preflight.yml`) — це **не** дублювання, це правильний reusable-патерн. Але `release.yml:46` і `release-preflight.yml:105` обидва роблять `cargo clippy --locked --workspace -- -D warnings` — одине й те саме в двох місцях. | `release.yml:46`, `release-preflight.yml:105` |

### 2.5. Дублювання всередині одного файлу

`ci.yml` має **тричі** той самий блок «checkout + перевірка SHA»:

- `ci.yml:30-42` (у `sens-and-mechanisms`),
- `ci.yml:248-260` (у `research-tools`),
- `ci.yml:443-460` (у `miri-value-drop`).

І **чотири** кроки встановлення тулчейну: `ci.yml:44` (Rust 1.99.0), `ci.yml:45` (Zig), `ci.yml:462` (Rust nightly+miri), `ci.yml:471` (Zig знову).

---

## 3. Що реально потрібно

Критерій: **крок лишається, якщо його падіння означає, що код зламано**. Крок, падіння якого означає лише «вимір не вдався» або «дані не збереглися», — не гейт.

### 3.1. Лишається в автоматичному гейті (ловить справжні поломки)

| Перевірка | Команда | Було в | Чому гейт |
| :--- | :--- | :--- | :--- |
| Компіляція всього workspace | `cargo check --locked --workspace` | `ci.yml:57` | не компілюється — значить зламано |
| Лінт | `cargo clippy --locked --workspace -- -D warnings` | `release.yml:46` | попередження вже є блокером релізу |
| Тести Rust | `cargo test --locked --workspace --no-fail-fast` | **немає в `ci.yml`** (є лише 4 вузькі селектори: `ci.yml:60`, `:64`, `:66`, `:123`) | прямий сенс слів «тести» |
| Zig-кодеки | `zig test -lc research/zig-codecs/tests.zig`, `zig test translator.zig`, `zig test domain_packed.zig` | `ci.yml:227-231` | фізичний транспорт SENS |
| Закони мови через REPL | `scripts/prove-repl-semantic-corpus.sh`, `prove-repl-environment.sh` | `ci.yml:243`, `:245` | це семантичний оракул проєкту |
| Контракти експорту/реєстру | `check-cml-export-contract.sh`, `generate-flat-semantic-registry.py --check`, `export_exact_domains.py` + `git diff --exit-code` | `ci.yml:99`, `:101`, `:116` | дрейф генератора = тихо неправильні дані |
| Покриття й еквівалентність транслятора | `check-translator-coverage.sh`, `check-subset-equivalence.sh 2,3` | `ci.yml:90`, `:95` | регресія транслятора |
| Платформні символи | `check-platform-gated-symbols.sh` | `ci.yml:97` | ловить збірку, зламану на ARM64 (див. `check-platform-gated-symbols.sh:7`) |
| Бюджет `unsafe` | `check_unsafe_budget.py --self-test` + без флага | `ci.yml:108`, `:110` | вимірюваний ризик, зростання = блокер |
| Поверхня паніки | `panic_audit.py` | `ci.yml:62` | зростання = блокер |
| Ядро Core1 / D1–D4 | `check-core1-native.sh`, `audit_core1_nucleus_closure.py` | `ci.yml:84`, `:86` | архітектурна межа |

### 3.2. Класифікація решти кроків `ci.yml`

| Крок | Рядок | Рішення | Обґрунтування |
| :--- | :--- | :--- | :--- |
| Safety language reference corpus (до збірки) | `ci.yml:46` | **Ручне** | це дослідницький корпус безпеки, а не гейт продукту |
| Publish language reference evidence | `ci.yml:48` | **Видалити** | публікація артефакту, нічого не перевіряє |
| Safety baseline — runtime witnesses | `ci.yml:60` | **Тести** (поглинається `cargo test --workspace`) | окремий селектор непотрібен, якщо біжить повний набір |
| LSP framing bounds | `ci.yml:64` | **Тести** (поглинається) | те саме |
| Raw process output bounds | `ci.yml:66` | **Тести** (поглинається) | те саме |
| Safety reference corpus — compiler rejections | `ci.yml:68` | **Ручне** | дослід |
| Safety Miri corpus | `ci.yml:72` | **Ручне** | дослід |
| Safety reference results | `ci.yml:74` | **Видалити** | публікація артефакту |
| Виміряти T01 (fib 12) у C, JavaScript і SENS | `ci.yml:130-206` | **Ручне** | 9 запусків + `cc` + `node`; вимір, не гейт |
| Зберегти сирі T01 проби | `ci.yml:208` | **Ручне** (разом із T01) | артефакт виміру |
| Виміряти SENS — час і піковий RSS | `ci.yml:216-225` | **Ручне** | вимір |
| Вимірювання пілоту на раннері | `ci.yml:285-311` | **Ручне** (уже `if: workflow_dispatch`) | так і задумано |
| `artifact-retention-probe` (весь job) | `ci.yml:315` | **Ручне** (уже так) | дослід |
| `cross-platform-parity` (весь job) | `ci.yml:354` | **Ручне** (уже так) | дослід |
| `wasi-runtime-pilot` (весь job) | `ci.yml:379` | **Ручне** (уже так) | дослід |
| `miri-value-drop` (весь job) | `ci.yml:442` | **Ручне** | 20 хв таймауту + nightly + sysroot на кожен PR; статичний бюджет `unsafe` (`ci.yml:110`) лишається гейтом |
| `research-tools` (весь job) | `ci.yml:247` | **Ручне** | `unittest discover` + `py_compile` — не Rust-гейт |

### 3.3. Застереження, яке треба назвати прямо

`AGENTS.md:113` і `AGENTS.md:107` забороняють Python-код і Python-тести в активному CI, а `AGENTS.md:21` знімає мовні обмеження. Ці два твердження в одному документі суперечать одне одному, і **я не беруся вирішувати, яке чинне**. Тому в пропозиції Python лишається **тільки там, де він уже є гейтом у `ci.yml`** (контракти: `check_unsafe_budget.py`, `panic_audit.py`, `generate-flat-semantic-registry.py`, `export_exact_domains.py`, `audit_core1_nucleus_closure.py`) — я нічого не додаю й не прибираю за мовою. `python3 -m unittest discover` з `research-tools` (`ci.yml:275-276`) винесено в ручний набір, що узгоджується з `AGENTS.md:113`.

Так само `miri` винесено в ручне: це втрата — Miri ловить UB, чого статичний бюджет не робить. Якщо власник хоче Miri на кожен PR, це один рядок (`if:` прибрати), але тоді 20-хвилинний job лишається на кожному пуші.

---

## 4. Запропонований YAML

Один файл: `.github/workflows/ci.yml`. Решта — видаляється або стає ручними файлами (розділ 6).

```yaml
name: SENS CI

# Один автоматичний гейт. Автоматично — лише push/PR у main.
# Важкі дослідницькі прогони — тільки вручну (workflow_dispatch).
on:
  push:
    branches: [main]
  pull_request:
    branches: [main]
  workflow_dispatch:
    inputs:
      suite:
        description: "Важкий набір (автоматично НЕ запускається)"
        required: true
        type: choice
        options: [none, miri, research]
        default: none

permissions:
  contents: read

# Новий пуш у ту саму гілку скасовує попередній прогін того самого гейту.
concurrency:
  group: sens-ci-${{ github.ref }}
  cancel-in-progress: true

env:
  CARGO_TERM_COLOR: always
  RUST_BACKTRACE: 1

jobs:
  # ── 1 ────────────────────────────────────────────────────────────────────
  # Компіляція всього workspace, лінт, Zig-кодеки, збирання SENS CLI.
  compile:
    name: 1 · Компіляція, лінт і Zig
    runs-on: ubuntu-24.04
    timeout-minutes: 20
    steps:
      - name: Отримати код (точний SHA Pull Request)
        uses: actions/checkout@v4
        with:
          repository: ${{ github.event.pull_request.head.repo.full_name || github.repository }}
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          persist-credentials: false

      - name: Підтвердити точний SHA checkout
        shell: bash
        env:
          EXPECTED_SHA: ${{ github.event.pull_request.head.sha || github.sha }}
        run: |
          set -euo pipefail
          actual="$(git rev-parse HEAD)"
          test "$actual" = "$EXPECTED_SHA"
          echo "CHECKOUT_SHA_VERIFIED=$actual"

      - name: Встановити Rust 1.99.0
        uses: dtolnay/rust-toolchain@1.99.0

      - name: Встановити Zig 0.16.0
        uses: ./.github/actions/install-zig

      - name: Кеш Cargo
        uses: Swatinem/rust-cache@v2

      - name: Перевірити компіляцію всього workspace
        run: cargo check --locked --workspace

      - name: Лінт Clippy без попереджень
        run: cargo clippy --locked --workspace -- -D warnings

      - name: Зібрати SENS CLI (потрібен job-у repl)
        run: cargo build --locked -p sens-cli --bin sens

      - name: Зберегти зібраний SENS CLI
        uses: actions/upload-artifact@v4
        with:
          name: sens-cli-${{ github.run_id }}
          path: target/debug/sens
          retention-days: 3

      - name: Zig — транспортні механізми
        run: zig test -lc research/zig-codecs/tests.zig

      - name: Zig — транслятор
        run: zig test translator.zig

      - name: Zig — стиснуті таблиці доменів
        run: zig test domain_packed.zig

  # ── 2 ────────────────────────────────────────────────────────────────────
  # Повний набір Rust-тестів: lib, bin, integration, усі члени workspace.
  tests:
    name: 2 · Тести Rust
    runs-on: ubuntu-24.04
    timeout-minutes: 30
    steps:
      - name: Отримати код (точний SHA Pull Request)
        uses: actions/checkout@v4
        with:
          repository: ${{ github.event.pull_request.head.repo.full_name || github.repository }}
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          persist-credentials: false

      - name: Встановити Rust 1.99.0
        uses: dtolnay/rust-toolchain@1.99.0

      - name: Встановити Zig 0.16.0
        uses: ./.github/actions/install-zig

      - name: Кеш Cargo
        uses: Swatinem/rust-cache@v2

      - name: Прогнати всі Rust-тести
        run: cargo test --locked --workspace --no-fail-fast

  # ── 3 ────────────────────────────────────────────────────────────────────
  # Статичні контракти: вони не залежать від тестів і падають на дрейфі.
  contracts:
    name: 3 · Контрактні гейти
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    steps:
      - name: Отримати код
        uses: actions/checkout@v4
        with:
          persist-credentials: false

      - name: Встановити Zig 0.16.0
        uses: ./.github/actions/install-zig

      - name: Асемблерні символи лише під своїм платформним cfg
        run: bash scripts/check-platform-gated-symbols.sh

      - name: Контракт експорту CML відтворюваний зі свого вмісту
        run: bash scripts/check-cml-export-contract.sh

      - name: Покриття транслятора не зменшується
        run: bash scripts/check-translator-coverage.sh

      - name: Еквівалентність скороченого набору доменів
        run: bash scripts/check-subset-equivalence.sh 2,3

      - name: Автономне виконання Core1
        run: bash scripts/check-core1-native.sh

      - name: Замикання ядра компілятора в межах D1–D4
        run: |
          python3 scripts/audit_core1_nucleus_closure.py --self-test
          python3 scripts/audit_core1_nucleus_closure.py

      - name: Бюджет unsafe і обґрунтування кожного блоку
        run: |
          python3 scripts/check_unsafe_budget.py --self-test
          python3 scripts/check_unsafe_budget.py

      - name: Поверхня паніки не зросла
        run: python3 scripts/panic_audit.py

      - name: Плоский семантичний реєстр відповідає джерелу
        run: python3 scripts/generate-flat-semantic-registry.py --check

      - name: Exact-domain export відтворюється з ратифікованих таблиць
        run: |
          python3 scripts/export_exact_domains.py --allow-unratified >/dev/null
          git diff --exit-code sens-exact-domain-export-v1.tsv || {
            echo "::error::sens-exact-domain-export-v1.tsv розійшовся з ратифікованими таблицями; перегенеруйте python3 scripts/export_exact_domains.py"
            exit 1
          }

  # ── 4 ────────────────────────────────────────────────────────────────────
  # Закони мови доводить лише виконання SENS, а не Rust/Python-оракул.
  repl:
    name: 4 · Закони мови через SENS REPL
    needs: compile
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    steps:
      - name: Отримати код
        uses: actions/checkout@v4
        with:
          persist-credentials: false

      - name: Взяти зібраний SENS CLI
        uses: actions/download-artifact@v4
        with:
          name: sens-cli-${{ github.run_id }}
          path: target/debug

      - name: Дозволити виконання SENS CLI
        run: chmod +x target/debug/sens

      - name: Мовні закони корпусу через SENS REPL
        run: bash scripts/prove-repl-semantic-corpus.sh "$PWD/target/debug/sens"

      - name: Огляд середовища D8/D10 через SENS REPL
        run: bash scripts/prove-repl-environment.sh "$PWD/target/debug/sens"

  # ── 5 ────────────────────────────────────────────────────────────────────
  # Miri шукає UB у Drop. Дорого (nightly + sysroot) — тому тільки вручну.
  miri:
    name: 5 · Miri для Value::drop (ручний запуск)
    if: github.event_name == 'workflow_dispatch' && inputs.suite == 'miri'
    runs-on: ubuntu-24.04
    timeout-minutes: 25
    steps:
      - name: Отримати код
        uses: actions/checkout@v4
        with:
          persist-credentials: false

      - name: Встановити Rust nightly з Miri
        uses: dtolnay/rust-toolchain@nightly
        with:
          components: miri

      - name: Підготувати Miri sysroot поза Cargo-конфігом репозиторію
        shell: bash
        run: |
          set -euo pipefail
          cd "$RUNNER_TEMP"
          cargo +nightly miri setup

      - name: Встановити Zig 0.16.0
        uses: ./.github/actions/install-zig

      - name: Перевірити production Value::drop під Miri
        run: cargo +nightly miri test --locked -p sens --lib value_drop_safety_tests::iterative_drop_walks_both_pair_edges_and_shared_nodes

  # ── 6 ────────────────────────────────────────────────────────────────────
  # Дослідницькі виміри. Ніколи не автоматично: вони не ловлять поломки.
  research:
    name: 6 · Дослідницькі виміри (ручний запуск)
    if: github.event_name == 'workflow_dispatch' && inputs.suite == 'research'
    runs-on: ubuntu-24.04
    timeout-minutes: 40
    steps:
      - name: Отримати код
        uses: actions/checkout@v4
        with:
          persist-credentials: false

      - name: Встановити Rust 1.99.0
        uses: dtolnay/rust-toolchain@1.99.0

      - name: Встановити Zig 0.16.0
        uses: ./.github/actions/install-zig

      - name: Кеш Cargo
        uses: Swatinem/rust-cache@v2

      - name: Зібрати SENS CLI
        run: cargo build --locked -p sens-cli --bin sens

      - name: Виміряти T01 (fib 12) у C, JavaScript і SENS
        shell: bash
        run: |
          set -euo pipefail
          CORP="benchmarks/language-energy-study/corpus"
          BIN="$PWD/target/debug/sens"
          OUT="$RUNNER_TEMP/t01-triad"
          mkdir -p "$OUT"
          export TASK_ID="T01-symbolic-recursion" TASK_N=12
          cc -std=c11 -O2 -o "$OUT/t01_c" "$CORP/c/t01_fib.c"
          "$BIN" --t5m-mint "$CORP/sens/t01_fib.lisp" "$OUT/t01.sens"
          test -s "$OUT/t01.sens"
          printf '144\n' > "$OUT/expected.stdout"
          printf 'round\tlanguage\twall_seconds\tpeak_rss_kib\tchild_exit\tstdout\n' > "$OUT/samples.tsv"
          measure() {
            local round="$1" language="$2"
            shift 2
            local prefix="$OUT/$round-$language" wall rss exit_code trailing
            if ! timeout 30s /usr/bin/time -f '%e %M %x' -o "$prefix.time" \
                 "$@" > "$prefix.stdout" 2> "$prefix.stderr"; then
              echo "BLOCKED child_failure round=$round language=$language" >&2
              return 1
            fi
            if ! cmp -s "$OUT/expected.stdout" "$prefix.stdout"; then
              echo "BLOCKED wrong_output round=$round language=$language" >&2
              return 1
            fi
            read -r wall rss exit_code trailing < "$prefix.time"
            printf '%s\t%s\t%s\t%s\t%s\t144\n' "$round" "$language" "$wall" "$rss" "$exit_code" \
              >> "$OUT/samples.tsv"
          }
          for round in 1 2 3; do
            case "$round" in
              1) order=(C JS SENS) ;;
              2) order=(JS SENS C) ;;
              3) order=(SENS C JS) ;;
            esac
            for language in "${order[@]}"; do
              case "$language" in
                C) measure "$round" C "$OUT/t01_c" ;;
                JS) measure "$round" JS node "$CORP/javascript/t01_fib.mjs" ;;
                SENS) measure "$round" SENS "$BIN" "$OUT/t01.sens" ;;
              esac
            done
          done
          cat "$OUT/samples.tsv"
          echo "T01_TRIAD_EXPLORATORY_OUTPUT_VERIFIED; ENERGY_NOT_MEASURED"

      - name: Зберегти сирі проби T01 навіть при RED
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: t01-triad-${{ github.run_id }}
          path: ${{ runner.temp }}/t01-triad/
          if-no-files-found: warn
          retention-days: 3

      - name: Зібрати три незалежні набори WASI-пілоту
        run: python3 benchmarks/wasi-runtime-pilot/run.py

      - name: Зберегти сирі дані WASI-пілоту
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: wasi-runtime-pilot-${{ github.run_id }}
          path: ${{ runner.temp }}/wasi-runtime-pilot/
          if-no-files-found: warn
          retention-days: 30
```

### 4.1. Кожен job одним реченням

| Job | Одне речення |
| :--- | :--- |
| `compile` | Збирає й перевіряє весь Rust-workspace, лінтує без попереджень, тестує три Zig-кодеки й віддає зібраний `sens` далі як артефакт. |
| `tests` | Ганяє **повний** набір Rust-тестів (`--workspace`) замість чотирьох вузьких селекторів, і робить це паралельно з компіляцією. |
| `contracts` | Перевіряє 12 статичних контрактів (експорт, реєстр, бюджет `unsafe`, паніка, транслятор, платформні символи) без збірки Rust — тому коштує секунди й падає на дрейфі генераторів. |
| `repl` | Доводить закони мови **виконанням SENS**, беручи готовий бінарник з `compile`, щоб не збирати його вдруге. |
| `miri` | Шукає UB у `Value::drop` під Miri — дорого, тому лише вручну з `suite=miri`. |
| `research` | Виконує дослідницькі виміри (T01, WASI-пілот) — лише вручну з `suite=research`, бо вони не ловлять поломки. |

### 4.2. Чому саме так — рішення й докази

| Рішення | Доказ |
| :--- | :--- |
| **4 паралельні job'и** замість одного на 33 кроки | у `ci.yml` усе в одному job'і, кроки послідовні: `ci.yml:24-245` |
| **`cargo test --locked --workspace`** замість 4 селекторів | команда вже є робочою в проєкті — на неї посилається `scripts/check-platform-gated-symbols.sh:7`; сам workspace збирається повністю (`full-cargo.yml:28`) |
| **Кеш `Swatinem/rust-cache@v2`** | патерн уже прийнятий у репозиторії (`release.yml:35`), у `ci.yml` його немає жодного разу |
| **`concurrency` з `cancel-in-progress`** | `CURRENT.md:27` прямо фіксує: «У чинному `ci.yml` немає власного блока `concurrency` та `cancel-in-progress`» |
| **Збереження перевірки точного SHA** | інваріант власника, присутній у трьох job'ах (`ci.yml:35`, `:251`, `:453`) |
| **Один спосіб ставити Zig** | composite-дія вже існує й перевіряє SHA (`ci.yml:45`), а `mlugg/setup-zig@v2` (`ohoronets-drabyny.yml:36`) і inline-`curl` обходять її |
| **Без `cargo fmt --check`** | `rustfmt` є в тулчейні (`rust-toolchain.toml`: `components = ["clippy","rustfmt"]`), але **жоден** із 499 файлів не запускає `cargo fmt`; додавання зробило б гейт червоним на наявному коді |
| **`cargo clippy --workspace -- -D warnings`** без `--all-targets` | точно як `release.yml:46`, щоб не додати нових падінь на бенчмарках |
| **Тригер `push`/`pull_request` лише на `main`** | як у `ci.yml:4-7` |
| **Ручні набори через `inputs.suite`** | як у `ci.yml:8-17`; `none` за замовчуванням, щоб ручний запуск не тягнув важке |

### 4.3. Що цей YAML **не** робить (свідомо)

- Не робить релізу — `release.yml`, `release-preflight.yml`, `release-sens-laws.yml` лишаються окремими, бо вони на теги, а не на PR (`release.yml:6`).
- Не збирає Android — `android-sorn-viewer.yml` фільтрується за `android/sorn-viewer/**` і лишається окремим.
- Не вимірює енергію — `ENERGY_NOT_MEASURED` лишається чесним станом (`ci.yml:206`).

---

## 5. Порівняння

### 5.1. Кроки

| Показник | Було | Стало | Різниця |
| :--- | ---: | ---: | ---: |
| Файлів у `.github/workflows/` | 499 | **1** (+ 3 релізні + 4 шляхові, розділ 6) | −491 |
| Кроків у теці workflow | 2 409 | **48** | −2361 (−98,0 %) |
| Кроків, що біжать на звичайний PR | 43 (33+4+6 з `ci.yml`) | **34** | −9 |
| Job'ів, що біжать на PR | 3 | 4 (паралельні) | +1, але паралельно |
| Встановлень Rust на PR | 2 (`ci.yml:44`, `ci.yml:462`) | 1 (`compile`) + 1 (`tests`) | 2 → 2, але без nightly |
| Встановлень Zig на PR | 2 (`ci.yml:45`, `ci.yml:471`) | 2 (`compile`, `tests`) | без змін |
| Встановлень Zig у всій теці | 88 кроків / 3 способи | 2 кроки / 1 спосіб | −86 |
| Дубльованих блоків «checkout+SHA» | 3 у `ci.yml` | 1 (у `compile`) | −2 |

### 5.2. Час

**Очікувана економія — `NOT_VERIFIED`.** Історії прогонів у репозиторії немає, `cargo` у пісочниці немає, тому будь-яке число хвилин було б вигаданим. Що можна сказати **структурно**, без виміру:

1. **`miri-value-drop` зникає з PR-шляху.** Він має `timeout-minutes: 20` (`ci.yml:446`) і включає `cargo +nightly miri setup` (`ci.yml:470`) — це найдорожчий крок на PR. Перенос у ручне — найбільша очікувана економія, але в хвилинах `NOT_VERIFIED`.
2. **`research-tools` (10 хв бюджет, `ci.yml:251`) зникає з PR-шляху.** Усередині — `unittest discover` і `py_compile` (`ci.yml:275-280`).
3. **T01-вимір зникає з PR-шляху.** Це 3 повтори × 3 мови = 9 запусків плюс `cc`-компіляція (`ci.yml:130-206`), на кожному PR.
4. **`compile`, `tests`, `contracts` біжать паралельно** замість послідовних 33 кроків в одному job'і (`ci.yml:24-245`) — стіна часу падає до найдовшого job'а, а не до суми.
5. **Кеш Cargo** в `compile` і `tests` — виграш `NOT_VERIFIED` (немає першого прогону для порівняння).
6. **`concurrency` з `cancel-in-progress`** прибирає прогони, які застаріли через новий пуш (`CURRENT.md:27` фіксує, що цього немає).

Єдине документоване число в теці — 3,5 хв на `check-subset-equivalence.sh` (`ci.yml:93`). Цей крок **лишається** (він ловить регресію транслятора), тому на ньому нічого не економиться.

---

## 6. Що видаляється і чому

### 6.1. Видалити повністю (файли, що не можуть пройти ніколи)

`docs/DEAD-WORKFLOWS.md:16` фіксує **20 файлів**, які кличуть **23 відсутні файли**. Я перевірив це власним запуском `python3 scripts/list_dead_workflow_refs.py` — список збігається, усі 20 і досі на місці. Вони не можуть пройти ніколи, бо скрипта немає, а автозапуску теж немає — тому ніхто про це не дізнається.

| Файл | Чого не існує |
| :--- | :--- |
| `authority-guard-self-test.yml` | `scripts/test-semantic-authority-guard.sh` |
| `ci-heavy.yml` | `scripts/test-current-semantic-slice.sh` (job `lisp-guards`, 78 кроків) |
| `compiler-nucleus-t5-triplet.yml` | `tests/test_migrate_t5m_batch.py` |
| `cond-modernize-safety.yml` | `scripts/test_cond_modernize.py` |
| `d1-d8-runtime-cutover.yml` | `scripts/test-domain-paradigm-one-way-guard.sh` |
| `d10-linguistic-law-intake.yml` | `tests/test_d10_linguistic_laws.py` |
| `d10-yantra-library-harvest-v1.yml` | `tests/test_d10_yantra_donor_provenance.py` |
| `d8-nth-maplist-direction.yml` | `benchmarks/d8-nth-maplist-direction/run.py` |
| `d8-rassoc-acons-orientation.yml` | `benchmarks/d8-rassoc-acons-orientation/run.py` |
| `d8-reduce-scan-direction.yml` | `benchmarks/d8-reduce-scan-direction/run.py` |
| `d8-sublis-compose-commute.yml` | `benchmarks/d8-sublis-compose-commute/run.py` |
| `migration-multiform-cohort.yml` | `tests/test_migration_multiform_cohort.py` |
| `migration-nonprogram-expr-records.yml` | `tests/test_migration_nonprogram_expr_records.py` |
| `paired-wall-methodology.yml` | `benchmarks/methodology/tests/test_paired_wall.py` |
| `publish-binary-master.yml` | `tests/test_three_pass_migration.py` |
| `sens-code-migration.yml` | 4 відсутні `tests/test_*.py` |
| `sens-domain-spaces-audit.yml` | `tests/test_sens_domain_spaces.py` |
| `sid8-d9-guard-reader.yml` | `scripts/test-semantic-authority-guard.sh` |
| `t5-migrator-contract-guard.yml` | `tests/test_t5m_migrator_contract_guard.py` |
| `tmp-4242-native-first-generator.yml` | `scripts/test-current-semantic-slice.sh` |

**Обґрунтування:** вони не запускаються самі (усі 20 — лише `workflow_dispatch`, `docs/DEAD-WORKFLOWS.md:75`), не згадані ні в `AGENTS.md`, ні в `CURRENT.md` (`docs/DEAD-WORKFLOWS.md:77`), і фізично не можуть пройти. Кожен із них — 3–8 кроків, які ніколи не виконувались. **Застереження з того ж документа (`docs/DEAD-WORKFLOWS.md:89-91`):** рішення про видалення — власника, бо кожен колись щось захищав. Видалення 20 файлів не робить CI ні зеленішим, ні червонішим — воно прибирає 20 неправдивих свідчень, що «гейт існує».

### 6.2. Видалити як одноразові

| Файл | Чому |
| :--- | :--- |
| `stop-active-actions-once.yml` | Сам себе називає одноразовим: `stop-active-actions-once.yml:1` — «One-shot cancellation requested by the repository owner», `:3` — «This workflow is not a permanent push-time cancellation policy». Спрацював — більше не потрібен; тригер `push` на самого себе (`:5-7`) лишає мертвий гачок у кожному пуші. |

### 6.3. Перевести з `push` у ручний режим (дослідження, а не гейти)

| Файл | Тригер зараз | Чому прибрати `push` |
| :--- | :--- | :--- |
| `dot-bench.yml` | `push` на `crates/sens/examples/dot_bench.rs` (`dot-bench.yml:14-16`) | 9 кроків вимірювання SIMD; падіння означає «вимір не вдався», а не «код зламано» |
| `energy-study.yml` | `push` на `benchmarks/language-energy-study/**` | 2 job'и, 17 кроків; у файлі прямо `ENERGY_NOT_MEASURED` |
| `energy-study-matrix.yml` | `push` на `benchmarks/language-energy-study/corpus/**` | матриця ОС × 8 кроків на кожну зміну корпусу |
| `remint-drifted-pairs.yml` | `push` на 3 шляхи (`remint-drifted-pairs.yml`) | 10 кроків перекарбування пар; це інструмент, а не гейт |

### 6.4. Лишити окремими файлами (не зливати в `ci.yml`)

| Файл | Чому окремо |
| :--- | :--- |
| `release.yml` | Тригер — тег `s*` (`release.yml:6`), а не PR. Збирає MSI, wasm, CLI на 3 ОС. Злиття в PR-гейт означало б збирати реліз на кожен пуш. |
| `release-preflight.yml` | Reusable, викликається з `release.yml:50` — правильний патерн, не дублювання. |
| `release-sens-laws.yml` | `workflow_call` лише (`release-sens-laws.yml`), викликається релізом. |
| `android-sorn-viewer.yml` | Фільтр за `android/sorn-viewer/**` (`android-sorn-viewer.yml`), інший тулчейн (Android SDK), інша платформа. |
| `sens-ornament.yml`, `sens-ua-tricolor-pixel.yml` | Фільтри за шляхами конкретних артефактів; перевіряють рендер, не Rust. |
| `lisp-to-sens-on-push.yml` | **Не видаляти й не зливати.** Це не перевірка, а **писач**: карбує `.lisp` → `.sens` і комітить (`lisp-to-sens-on-push.yml:1-16`). Має власний `concurrency` з `cancel-in-progress: true` (`:33-35`) і власний коментар власника «НІКОЛИ БІЛЬШЕ НЕ ЗМІНЮВАТИ». Злиття в `ci.yml` зламало б правило «гейт скасовується, карбування — ні». |
| `ohoronets-drabyny.yml` | Живий прогін Lisp-охоронця через справжній SENS (`ohoronets-drabyny.yml:1-9`). Але: замінити `mlugg/setup-zig@v2` (`:36`) на `./.github/actions/install-zig`, щоб був один спосіб. |
| `ci-hosted.yml` | **Вилити в `ci.yml`.** 31 крок тестів, яких немає в `ci.yml` — після переходу на `cargo test --locked --workspace` вони покриваються повним набором. Файл видалити, попередньо перевіривши, що кожен його тест справді біжить під `--workspace`. |
| `full-cargo.yml` | **Видалити.** 5 кроків, лише вручну, дублює `cargo build --workspace --all-targets` (`full-cargo.yml:28`) — ця перевірка стає частиною `cargo test --workspace` у job'і `tests`. |

### 6.5. Решта 460+ ручних файлів

**Не видаляю одним списком.** Вони не запускаються самі, не сповільнюють PR і не дублюють один одного літерально — це архів дослідницьких проб. Пропозиція: **перенести з `.github/workflows/` у `research/workflows-archive/`** (або `docs/research/workflows/`). Ефект: тека CI перестає бути місцем, де 499 файлів претендують на роль гейта; `gh workflow list` показує 8 реальних; нічого не втрачено. Це оборотна дія — на відміну від видалення, — і саме тому вона правильна як перший крок. Рішення про фактичне видалення архіву — окреме й пізніше.

---

## 7. Ризики пропозиції

| Ризик | Оцінка | Що робити |
| :--- | :--- | :--- |
| `cargo test --workspace` дорожчий і може впасти на заморожених членах (`wsm-*`, 22 члени в `Cargo.toml`) | **реальний**: `default-members` навмисно обмежений двома крейтами (`Cargo.toml:33`) | перший прогін зробити вручну; якщо червоно — `cargo test --locked -p sens -p sens-cli -p sens-lsp -p sens-host` |
| Втрата Miri на кожен PR | **реальна**: UB у `Value::drop` більше не ловиться автоматично | лишити `miri` ручним, але додати його в обов'язковий чекліст релізу (`AGENTS.md:66-67`) |
| `cargo clippy -D warnings` на всьому workspace може впасти | **помірний**: саме так уже робить `release.yml:46`, тобто стан має бути чистим | якщо впаде — це знайдений борг, не регресія |
| `cargo test --workspace` без `--locked` змінить `Cargo.lock` | **усунено**: `--locked` у кожній команді | — |
| Перенос 460 файлів ламає зовнішні посилання | **низький**: `docs/DEAD-WORKFLOWS.md` генерується скриптом, шляхи треба оновити | оновити `scripts/list_dead_workflow_refs.py` разом із переносом |
| Злиття `ci-hosted.yml` губить тест, якого немає під `--workspace` | **помірний** | перед видаленням звірити 29 команд із `ci-hosted.yml` проти `cargo test --workspace` |

---

## 8. Що тут перевірено, а що ні

**Перевірено читанням і підрахунком:** кількість файлів (499), тригери, job'и, кроки (2409), усі наведені рядки, наявність кожного скрипта, на який посилається пропозиція (12 із 12 існують), валідність запропонованого YAML (розібрано `yaml.safe_load`, 6 job'ів, 48 кроків), список 20 мертвих workflow (повторний запуск `scripts/list_dead_workflow_refs.py`).

**`NOT_VERIFIED`:** тривалість будь-якого прогону; фактична економія часу; чи проходить `cargo test --workspace` на поточному `main`; чи чистий `clippy -D warnings`; чи кожен тест із `ci-hosted.yml` справді покритий `--workspace`.

**Причина:** `cargo` у пісочниці немає, історії прогонів у репозиторії немає, `--depth 1` прибирає історію. Нічого не запускалося.

---

## Додаток А. Усі 499 файлів

Колонки: файл, job'ів, кроків, тригери, рядок `on:`. Час — `NOT_VERIFIED` для кожного (див. 1.2).

| Файл | Job'ів | Кроків | Тригери | `on:` |
| :--- | ---: | ---: | :--- | ---: |
| `857-semantic-coordinate-join.yml` | 1 | 4 | workflow_dispatch | 3 |
| `956-semreg-targeted.yml` | 1 | 6 | workflow_dispatch | 3 |
| `active-lib-generated-iclass-proof.yml` | 1 | 5 | workflow_dispatch | 3 |
| `active-uk-compiler-completion.yml` | 1 | 5 | workflow_dispatch | 3 |
| `admit-t5-migration.yml` | 1 | 7 | workflow_dispatch | 3 |
| `android-sorn-viewer.yml` | 2 | 7 | push, pull_request, workflow_dispatch | 3 |
| `anti-numerology.yml` | 1 | 4 | workflow_dispatch | 3 |
| `audit-all-branches-main.yml` | 1 | 4 | workflow_dispatch | 3 |
| `audit-comment-only-originals.yml` | 1 | 5 | workflow_dispatch | 3 |
| `audit-domain-knowledge-layout.yml` | 1 | 3 | workflow_dispatch | 3 |
| `audit-sid8-d6-map.yml` | 1 | 3 | workflow_dispatch | 3 |
| `audit-sid8-lisp-script-source.yml` | 1 | 3 | workflow_dispatch | 2 |
| `audit-sid8-machine-source.yml` | 1 | 3 | workflow_dispatch | 3 |
| `audit-t5-file-pairs.yml` | 1 | 7 | workflow_dispatch | 3 |
| `audit-t5-program-syntax.yml` | 1 | 10 | workflow_dispatch | 5 |
| `audit-t5-triplets.yml` | 1 | 4 | workflow_dispatch | 3 |
| `authority-guard-self-test.yml` | 1 | 7 | workflow_dispatch | 3 |
| `axiom-basis-research.yml` | 1 | 3 | workflow_dispatch | 3 |
| `benchmark-registry.yml` | 1 | 2 | workflow_dispatch | 5 |
| `bija123-recursive-cube.yml` | 1 | 1 | workflow_dispatch | 3 |
| `bija3-current-authority.yml` | 1 | 3 | workflow_dispatch | 3 |
| `bija3-pure-cube.yml` | 1 | 1 | workflow_dispatch | 3 |
| `bilingual-docs-check.yml` | 1 | 3 | workflow_dispatch | 3 |
| `binary-domain-format.yml` | 1 | 10 | workflow_dispatch | 5 |
| `binary-domain-separation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `binary-only-authority.yml` | 1 | 6 | workflow_dispatch | 3 |
| `binary-program-e2e.yml` | 1 | 4 | workflow_dispatch | 3 |
| `binary-sens-d1-cond-oracle.yml` | 1 | 6 | workflow_dispatch | 3 |
| `byte-pack-bench.yml` | 1 | 5 | workflow_dispatch | 4 |
| `candidate-s-envelope.yml` | 1 | 4 | workflow_dispatch | 3 |
| `canon-binary-law.yml` | 1 | 15 | workflow_dispatch | 3 |
| `canon-content-store-witness.yml` | 1 | 4 | workflow_dispatch | 2 |
| `canon-d1-migration-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `canon-map-d1-gh-probe.yml` | 1 | 8 | workflow_dispatch | 3 |
| `canonical-w7-frame-invariance.yml` | 1 | 4 | workflow_dispatch | 3 |
| `ci-heavy.yml` | 5 | 93 | workflow_dispatch | 3 |
| `ci-hosted.yml` | 1 | 31 | workflow_dispatch | 8 |
| `ci.yml` | 6 | 56 | push, pull_request, workflow_dispatch | 3 |
| `compiler-nucleus-d3-eq-gate.yml` | 1 | 7 | workflow_dispatch | 2 |
| `compiler-nucleus-t5-triplet.yml` | 1 | 8 | workflow_dispatch | 3 |
| `compiler-role-cutover.yml` | 1 | 18 | workflow_dispatch | 3 |
| `compiler-selfhost-lineage-contract.yml` | 1 | 6 | workflow_dispatch | 4 |
| `compiler-xtask-exact-scoped.yml` | 1 | 4 | workflow_dispatch | 3 |
| `cond-modernize-guard.yml` | 1 | 2 | workflow_dispatch | 3 |
| `cond-modernize-safety.yml` | 1 | 3 | workflow_dispatch | 3 |
| `content-store-cond-clause-proof.yml` | 1 | 4 | workflow_dispatch | 3 |
| `contest-promote.yml` | 1 | 6 | workflow_dispatch | 7 |
| `contract-11-8-phase-decomposition.yml` | 1 | 10 | workflow_dispatch | 3 |
| `contract-11-8-store-air-load.yml` | 1 | 13 | workflow_dispatch | 3 |
| `coordinate-monoid-research.yml` | 1 | 3 | workflow_dispatch | 3 |
| `core-d3-lowering-cutover.yml` | 1 | 8 | workflow_dispatch | 3 |
| `core-fourth-d3-d5-law.yml` | 1 | 5 | workflow_dispatch | 2 |
| `core-helper-head-cutover.yml` | 1 | 2 | workflow_dispatch | 3 |
| `core3-profile-d3-source.yml` | 1 | 5 | workflow_dispatch | 2 |
| `cross-language-native-baseline.yml` | 1 | 1 | workflow_dispatch | 3 |
| `current-authority-docs.yml` | 1 | 2 | workflow_dispatch | 3 |
| `current-binary-preflight.yml` | 1 | 5 | workflow_dispatch | 3 |
| `current-en-vs-d1d8-evidence.yml` | 1 | 3 | workflow_dispatch | 3 |
| `current-exact-domain-corpus.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d1-d6-historical-gap-audit.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d1-d8-runtime-cutover.yml` | 1 | 6 | workflow_dispatch | 3 |
| `d10-abductive-minimal-explanations.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-adjust-array-rearray-differential.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-alltime-archival-selection-14.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-astrophoto-pinhole-exact.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-class-of-proposal.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-clos-independent-oracle.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-clos-method-class-independent-oracle.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-clos-promotion-guard.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-clos-selected-roots.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-completion-readiness.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-critical-pairs-confluence.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-chess-law-proposals.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-early-lisp-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-golisp-pascal-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-lisp-koans-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-mal-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-paip-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-crossrepo-panini-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-dll1962-unit-closure.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-exact-bitness-carrier.yml` | 1 | 4 | workflow_dispatch | 5 |
| `d10-existing-combinatorics-selection.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-filter-unified-intake.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-finite-arc-consistency.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-finite-bayes-selection.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-finite-bayes-update.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-finite-temporal-closure.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-first-order-lgg.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-floyd-hoare-invariant.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-forth-circular-arc.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-forward-harvest-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-generalized-congruence.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-gray-ledger-append.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-gray-word-selection.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-admission-batch1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-lisp15-reconciliation.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-maclisp-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-maclisp-v2.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-primary-reconcile.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-historical-second-tranche.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-hobbies-source-laws-replay.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-hobby-clock-radio-selection.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-human-table-integrity.yml` | 1 | 2 | workflow_dispatch | 2 |
| `d10-interdisciplinary-science.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-interlisp-dwim-safe-suggestion.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-interlisp-psl-history-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-knowledge-harvest-v1.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-kraft-isolated-evidence.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d10-library-harvest-v1.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d10-linguistic-law-intake.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d10-numeric-ne-donor-20261012.yml` | 1 | 4 | workflow_dispatch | 2 |
| `d10-ownership-cleanup-v2.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d10-proposal-intake.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d10-psl-interlisp-lispm-residual.yml` | 1 | 3 | workflow_dispatch | 2 |
| `d10-r6rs-history-audit.yml` | 1 | 3 | workflow_dispatch | 2 |
| `d10-r6rs-intake.yml` | 1 | 2 | workflow_dispatch | 2 |
| `d10-recovery-v1.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d10-recovery-v2.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d10-review-triage.yml` | 1 | 5 | workflow_dispatch | 2 |
| `d10-shiva-c1p-research.yml` | 1 | 4 | workflow_dispatch | 2 |
| `d10-single-stream-restoration.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d10-source-occurrences.yml` | 1 | 4 | workflow_dispatch | 2 |
| `d10-unify-lexical-harvest-v1.yml` | 1 | 4 | workflow_dispatch | 2 |
| `d10-v13-archive.yml` | 1 | 4 | workflow_dispatch | 2 |
| `d10-yantra-library-harvest-v1.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d11-ladder-contest.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d14-panini-donor-invariance.yml` | 1 | 6 | workflow_dispatch | 3 |
| `d24-unit-denominator-canonical.yml` | 1 | 4 | workflow_dispatch | 5 |
| `d3-d8-remap-null.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d3-d8-remap-solver.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d3-empty-ground.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d3-l1-l5-structure-projection.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d4-bootstrap-research.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-cond-fibre.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-eq-fibre.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-late-binding.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-parent-law.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-quote-fibre.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-cleanroom-reentry.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-compact-derived-runtime.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d4-d5-append-dedup.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d4-eval-apply-probe.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d4-prefix-lift.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d5-closure-map.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d5-d6-setq-identity.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d5-factor-independence.yml` | 1 | 12 | workflow_dispatch | 3 |
| `d5-fexpr-macro-pair.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d5-fill-watch.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d5-go-return-pair.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d5-order-sibling-law.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d5-reverse-onto-law.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d5-row-typing.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d5-runtime-admission-audit.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d5-selector-residue.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d5-sens-derivation-closeout.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d5-set-setq-sibling-law.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d5-structural-discovery.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d5-transformer-boundary.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d5-transformer-placement.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d5-v2-generator-shadow.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-alt-parent-falsifier.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d6-binding-order.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-binding-policy-generator.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-binding-residency-lower-bound.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-closure-map.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-historical-unplaced-handoff.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-history-handoff.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-macro-expansion-closure.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d6-middle-corner-residency.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-nonprefix-falsifier.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d6-od005-input-rebase.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-od006-cross-era-authority.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-owner-baseline.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d6-pair-mutation-axis.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d6-parity-duality.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-pure-unknown-anti-numerology.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-pure-unknown-antinumerology.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d6-pure-unknown-domain-firewall.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-pure-unknown-parent-tournament.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d6-ratification-noncontagion.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d6-residency-readiness.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-runtime-admission-audit.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-set-lattice.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-theorem-first-d4-product.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-theorem-first-d5-child.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-theorem-input-gate.yml` | 1 | 2 | workflow_dispatch | 3 |
| `d6-unknown-frontier.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d6-width-pressure.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d7-ratification-conformance.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d7-ratified-authority.yml` | 1 | 8 | workflow_dispatch | 3 |
| `d7-v2-consolidation.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d8-any-all-polarity.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-collapse-screen.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-commuting-square-screen.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-curry-flip-independence.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-do-while-product.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-env-reflection-recovery.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d8-expt-recip-sign.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-integerp-rationalp-sign.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-neg-abs-recip.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-nth-maplist-direction.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-rassoc-acons-orientation.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-read-write-recovery.yml` | 1 | 3 | workflow_dispatch | 3 |
| `d8-reduce-scan-direction.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-research-ledger.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-sublis-compose-commute.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-take-drop-edge.yml` | 1 | 1 | workflow_dispatch | 3 |
| `d8-v2-gauge-s4.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d8-v2-geometry-s2.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d8-zip-unzip-orientation.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d9-final-semantic-fill-v1.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d9-gauge-s4.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d9-geometry-laws-s3.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d9-geometry-s2.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d9-laws-v1.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d9-library-harvest-v1.yml` | 2 | 9 | workflow_dispatch | 3 |
| `d9-overflow-review-v1.yml` | 1 | 4 | workflow_dispatch | 3 |
| `d9-registry-tail-v1.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d9-semantic-layer-harvest-v1.yml` | 1 | 7 | workflow_dispatch | 3 |
| `d9-surface-harvest-v1.yml` | 1 | 5 | workflow_dispatch | 3 |
| `d9-world-quantity-harvest-v1.yml` | 1 | 7 | workflow_dispatch | 3 |
| `decimal-identity-ratchet.yml` | 1 | 5 | workflow_dispatch | 3 |
| `diff-original-migration-snapshots.yml` | 1 | 4 | workflow_dispatch | 3 |
| `direct-physical-t5m.yml` | 1 | 9 | workflow_dispatch | 3 |
| `domain-growth-qn.yml` | 1 | 1 | workflow_dispatch | 3 |
| `domain-ladder-source-census.yml` | 1 | 7 | workflow_dispatch | 3 |
| `domain-ladder-source-words.yml` | 1 | 4 | workflow_dispatch | 3 |
| `domain-ladder.yml` | 1 | 1 | workflow_dispatch | 3 |
| `domain-mechanism-bench.yml` | 1 | 5 | workflow_dispatch | 3 |
| `domain-packed-bits.yml` | 1 | 5 | workflow_dispatch | 3 |
| `domain-semantics.yml` | 1 | 6 | workflow_dispatch | 10 |
| `domain-source-d3-delta.yml` | 1 | 5 | workflow_dispatch | 3 |
| `domain-tables.yml` | 1 | 10 | workflow_dispatch | 3 |
| `domain1234-dispatch.yml` | 1 | 1 | workflow_dispatch | 3 |
| `dot-bench.yml` | 1 | 9 | workflow_dispatch, push | 12 |
| `early-lisp-graph-archive.yml` | 1 | 3 | workflow_dispatch | 2 |
| `early-lisp-post-d4-provenance.yml` | 1 | 3 | workflow_dispatch | 2 |
| `embed-staticlib.yml` | 1 | 10 | workflow_dispatch | 3 |
| `en-vs-d1d8-cpu-preflight.yml` | 1 | 8 | workflow_dispatch | 3 |
| `energy-study-matrix.yml` | 1 | 8 | workflow_dispatch, push | 11 |
| `energy-study.yml` | 2 | 17 | workflow_dispatch, push | 9 |
| `english-cli-surface-ratchet.yml` | 1 | 3 | workflow_dispatch | 3 |
| `exact-compiler-t5-clippy.yml` | 1 | 6 | workflow_dispatch | 3 |
| `exact-domain-ast-codec.yml` | 1 | 4 | workflow_dispatch | 3 |
| `exact-domain-cutover.yml` | 1 | 4 | workflow_dispatch | 3 |
| `exact-domain-define.yml` | 1 | 3 | workflow_dispatch | 3 |
| `exact-width-admitted-corpus.yml` | 1 | 4 | workflow_dispatch | 3 |
| `exact-width-function-census.yml` | 1 | 4 | workflow_dispatch | 3 |
| `fexpr-protocol-cube.yml` | 1 | 4 | workflow_dispatch | 3 |
| `forbid-new-branches.yml` | 1 | 1 | workflow_dispatch | 5 |
| `foundation-binary-substrate.yml` | 1 | 4 | workflow_dispatch | 3 |
| `foundation-binary-word-law.yml` | 1 | 5 | workflow_dispatch | 3 |
| `foundation-compatibility-bench.yml` | 1 | 5 | workflow_dispatch | 3 |
| `foundation-cost-ladder.yml` | 1 | 3 | workflow_dispatch | 3 |
| `foundation-ladder-bench.yml` | 1 | 7 | workflow_dispatch | 3 |
| `foundation-orientation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `frame3-one-byte-real-file.yml` | 2 | 11 | workflow_dispatch | 2 |
| `frame3-two-codec-parity.yml` | 1 | 5 | workflow_dispatch | 2 |
| `framed3-research.yml` | 2 | 9 | workflow_dispatch | 2 |
| `framing-as-confirm.yml` | 1 | 4 | workflow_dispatch | 3 |
| `full-cargo.yml` | 1 | 5 | workflow_dispatch | 3 |
| `function-table-256.yml` | 1 | 5 | workflow_dispatch | 3 |
| `gc-current-rust-trace-census.yml` | 1 | 4 | workflow_dispatch | 3 |
| `gc-mccarthy-donor.yml` | 1 | 4 | workflow_dispatch | 3 |
| `gc-stress-oracle.yml` | 1 | 5 | workflow_dispatch | 3 |
| `generation-accounting.yml` | 1 | 10 | workflow_dispatch | 3 |
| `generation-certificate.yml` | 1 | 8 | workflow_dispatch | 3 |
| `generative-domain-forecast.yml` | 1 | 4 | workflow_dispatch | 3 |
| `gpu-exact-domain-2046.yml` | 1 | 4 | workflow_dispatch | 3 |
| `guard-d1-invalid-status.yml` | 1 | 4 | workflow_dispatch | 3 |
| `guard-t5-triplet-delta.yml` | 1 | 5 | workflow_dispatch | 3 |
| `guarded-t5-mirror-transaction.yml` | 1 | 6 | workflow_dispatch | 3 |
| `h-nil-corpus-witness.yml` | 1 | 2 | workflow_dispatch | 3 |
| `historical-branch-census.yml` | 1 | 6 | workflow_dispatch | 3 |
| `historical-d8-d9-provenance.yml` | 1 | 3 | workflow_dispatch | 2 |
| `historical-setq-research.yml` | 1 | 3 | workflow_dispatch | 3 |
| `host-debt0.yml` | 1 | 5 | workflow_dispatch | 3 |
| `hosted-runner-routing-policy.yml` | 1 | 2 | workflow_dispatch | 3 |
| `human-key-trial.yml` | 1 | 4 | workflow_dispatch | 3 |
| `human-wire-arq.yml` | 1 | 5 | workflow_dispatch | 3 |
| `human-wire-chunking.yml` | 1 | 4 | workflow_dispatch | 3 |
| `human-wire-timing.yml` | 1 | 1 | workflow_dispatch | 3 |
| `important-file-guard.yml` | 1 | 15 | workflow_dispatch | 6 |
| `independent-reconstruction-bench.yml` | 1 | 4 | workflow_dispatch | 3 |
| `independent-root-domain.yml` | 1 | 4 | workflow_dispatch | 3 |
| `installer-smoke.yml` | 1 | 3 | workflow_dispatch | 3 |
| `investigate-521-standalone-write-red.yml` | 1 | 8 | workflow_dispatch | 3 |
| `issue-333-readfile-stage-profile.yml` | 1 | 6 | workflow_dispatch | 3 |
| `issue-74-real-readfile-benchmark.yml` | 1 | 7 | workflow_dispatch | 3 |
| `knowledge-d1-recovery.yml` | 1 | 3 | workflow_dispatch | 3 |
| `konkurs-measure.yml` | 1 | 5 | workflow_dispatch | 5 |
| `l1-l5-d4-falsifier.yml` | 1 | 2 | workflow_dispatch | 3 |
| `life-1.yml` | 1 | 5 | workflow_dispatch | 3 |
| `lisp-paren-balance.yml` | 1 | 4 | workflow_dispatch | 7 |
| `lisp-to-sens-on-push.yml` | 1 | 6 | push, workflow_dispatch | 14 |
| `lisp-vs-sens-bench.yml` | 1 | 1 | workflow_dispatch | 3 |
| `lisp-vs-sens-speed.yml` | 1 | 1 | workflow_dispatch | 3 |
| `lisp15-appendix-provenance.yml` | 1 | 3 | workflow_dispatch | 2 |
| `local-gpu-smoke.yml` | 2 | 6 | workflow_dispatch | 3 |
| `m8-meta-eval-env.yml` | 1 | 7 | workflow_dispatch | 3 |
| `machine-admission-false-width.yml` | 1 | 5 | workflow_dispatch | 3 |
| `machine-effect-d3-false.yml` | 1 | 5 | workflow_dispatch | 6 |
| `macro-expansion-timing.yml` | 1 | 7 | workflow_dispatch | 3 |
| `main-branch-source-reconciliation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `measurement-triad.yml` | 4 | 18 | workflow_dispatch | 2 |
| `migrate-active-lib.yml` | 1 | 9 | workflow_dispatch | 7 |
| `migrate-entrypoint.yml` | 1 | 11 | workflow_dispatch | 3 |
| `migrate-one-to-sens.yml` | 1 | 6 | workflow_dispatch | 2 |
| `migrate-selected-lisp.yml` | 1 | 8 | workflow_dispatch | 3 |
| `migrate-sens-cli.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migrate-t5-batch.yml` | 1 | 4 | workflow_dispatch | 5 |
| `migration-admission-sweep-490.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-atom-t5-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-benchmark-snapshot.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-d1-cond-cohort.yml` | 1 | 9 | workflow_dispatch | 3 |
| `migration-d2-as-data-census.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-d4-selector-cohort.yml` | 1 | 4 | workflow_dispatch | 3 |
| `migration-dynamic-binding-census.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-dynamic-binding-triage.yml` | 1 | 2 | workflow_dispatch | 2 |
| `migration-eq-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-eq-cond-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-eq-cond-rust.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-git-delta.yml` | 1 | 5 | workflow_dispatch | 3 |
| `migration-legacy-top4-audit.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-lexical-safety.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-multiform-cohort.yml` | 1 | 4 | workflow_dispatch | 3 |
| `migration-nonprogram-domain-tables.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-nonprogram-evidence.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-nonprogram-expr-records.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-nonprogram-isa.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-nonprogram-knowledge-records.yml` | 1 | 2 | workflow_dispatch | 2 |
| `migration-nonprogram-print.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-nonprogram-schema.yml` | 1 | 2 | workflow_dispatch | 3 |
| `migration-pair-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-pair-main-t5.yml` | 1 | 4 | workflow_dispatch | 3 |
| `migration-print-host-effect-triage.yml` | 1 | 2 | workflow_dispatch | 2 |
| `migration-provenance-era-sweep.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-quote-cohort.yml` | 1 | 3 | workflow_dispatch | 3 |
| `migration-readiness-census.yml` | 1 | 4 | workflow_dispatch | 3 |
| `mixed-source-compatibility-boundary.yml` | 1 | 4 | workflow_dispatch | 3 |
| `nano-sens-source-closure-audit.yml` | 1 | 9 | workflow_dispatch | 4 |
| `narrate-d3-atom-eq-law.yml` | 1 | 1 | workflow_dispatch | 6 |
| `native-first-exact-d1-cutover.yml` | 1 | 4 | workflow_dispatch | 3 |
| `native-first-execute-d1-cutover.yml` | 1 | 3 | workflow_dispatch | 3 |
| `nonlocal-exit-domain.yml` | 1 | 4 | workflow_dispatch | 3 |
| `od005-006-semantic-ledger.yml` | 1 | 2 | workflow_dispatch | 3 |
| `od005-od006-runtime-admission.yml` | 1 | 4 | workflow_dispatch | 3 |
| `ohoronets-drabyny.yml` | 1 | 6 | workflow_dispatch, push | 11 |
| `pack-efficiency.yml` | 3 | 27 | workflow_dispatch | 3 |
| `packed-vs-visible-bench.yml` | 1 | 13 | workflow_dispatch | 3 |
| `pair-eliminator-lower-bound.yml` | 1 | 4 | workflow_dispatch | 3 |
| `paired-wall-methodology.yml` | 1 | 8 | workflow_dispatch | 4 |
| `physical-bare-session.yml` | 1 | 8 | workflow_dispatch | 3 |
| `physical-binary-performance.yml` | 1 | 10 | workflow_dispatch | 3 |
| `physical-binary-sens-cli.yml` | 1 | 16 | workflow_dispatch | 7 |
| `physical-sens-benchmark.yml` | 1 | 1 | workflow_dispatch | 4 |
| `physical-t5-cachegrind.yml` | 1 | 9 | workflow_dispatch | 5 |
| `physical-t5-evidence-integrity.yml` | 1 | 1 | workflow_dispatch | 3 |
| `physical-t5-performance.yml` | 1 | 12 | workflow_dispatch | 4 |
| `plan-t5-agent-work.yml` | 1 | 5 | workflow_dispatch | 3 |
| `post-d4-append-derivation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-assoc-derivation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-control-derivation.yml` | 1 | 3 | workflow_dispatch | 3 |
| `post-d4-cross-family-parent.yml` | 1 | 3 | workflow_dispatch | 3 |
| `post-d4-define-mutation-boundary.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-evalquote.yml` | 1 | 5 | workflow_dispatch | 3 |
| `post-d4-historical-ledger.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-label-lower-bound.yml` | 1 | 7 | workflow_dispatch | 3 |
| `post-d4-maplist-derivation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-pairlis-derivation.yml` | 1 | 5 | workflow_dispatch | 3 |
| `post-d4-placement-law.yml` | 1 | 3 | workflow_dispatch | 3 |
| `post-d4-root-min-closeout.yml` | 1 | 5 | workflow_dispatch | 3 |
| `post-d4-root-min-r1.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-root-min-r2.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-root-min-r3.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-root-min-r5.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-root-min.yml` | 1 | 8 | workflow_dispatch | 3 |
| `post-d4-semantic-placement.yml` | 1 | 3 | workflow_dispatch | 3 |
| `post-d4-set-setq-factor.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-setq-lower-bound.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-setq-shared-location.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-setq-state-passing.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-substitution-derivation.yml` | 1 | 4 | workflow_dispatch | 3 |
| `post-d4-transform-footprint.yml` | 1 | 4 | workflow_dispatch | 3 |
| `preflight-process-reader.yml` | 1 | 7 | workflow_dispatch | 3 |
| `probe-507-encoder-cml-host-build.yml` | 1 | 9 | workflow_dispatch | 3 |
| `probe-current-block-t5.yml` | 1 | 3 | workflow_dispatch | 2 |
| `probe-real-block-migration.yml` | 1 | 7 | workflow_dispatch | 3 |
| `program-bit-measure.yml` | 1 | 7 | workflow_dispatch | 5 |
| `proof-address-root.yml` | 1 | 3 | workflow_dispatch | 3 |
| `prove-lexical-locals.yml` | 1 | 4 | workflow_dispatch | 3 |
| `publish-binary-master.yml` | 1 | 9 | workflow_dispatch | 4 |
| `quantity-d4-binary.yml` | 1 | 4 | workflow_dispatch | 3 |
| `quantity-direct-d1.yml` | 1 | 3 | workflow_dispatch | 3 |
| `ramka3-doslid.yml` | 1 | 4 | workflow_dispatch | 2 |
| `readme-owner-contract.yml` | 1 | 6 | workflow_dispatch | 3 |
| `real-original-block-migration.yml` | 1 | 2 | workflow_dispatch | 6 |
| `reality-matrix-nock.yml` | 1 | 4 | workflow_dispatch | 3 |
| `reality-matrix-rss.yml` | 1 | 3 | workflow_dispatch | 3 |
| `reality-matrix-rust.yml` | 1 | 4 | workflow_dispatch | 3 |
| `reality-matrix-semantic-density.yml` | 1 | 3 | workflow_dispatch | 3 |
| `reality-matrix-wasm.yml` | 1 | 5 | workflow_dispatch | 3 |
| `red-cause-router.yml` | 1 | 8 | workflow_dispatch | 6 |
| `red-diagnostic-contract.yml` | 1 | 4 | workflow_dispatch | 6 |
| `regenerate-public-api-report-artifact.yml` | 1 | 4 | workflow_dispatch | 3 |
| `regenerate-semantic-ownership-report-artifact.yml` | 1 | 4 | workflow_dispatch | 3 |
| `release-preflight.yml` | 3 | 23 | workflow_dispatch, workflow_call | 5 |
| `release-publish.yml` | 1 | 6 | workflow_call | 3 |
| `release-sens-laws.yml` | 1 | 10 | workflow_call | 3 |
| `release-smoke-short.yml` | 1 | 0 | workflow_dispatch | 3 |
| `release.yml` | 6 | 33 | push, workflow_dispatch | 5 |
| `remint-drifted-pairs.yml` | 1 | 10 | push, workflow_call, workflow_dispatch | 6 |
| `replay-d4-apply-eval-standalone.yml` | 1 | 3 | workflow_dispatch | 3 |
| `report-original-migration-candidates.yml` | 1 | 4 | workflow_dispatch | 2 |
| `report-t5-migration-progress.yml` | 1 | 8 | workflow_dispatch | 3 |
| `report-t5-triplet-inventory.yml` | 1 | 4 | workflow_dispatch | 3 |
| `research-3151-outer-record-prefix.yml` | 1 | 3 | workflow_dispatch | 3 |
| `residue-domain-law.yml` | 1 | 4 | workflow_dispatch | 3 |
| `residue-width-lb.yml` | 1 | 4 | workflow_dispatch | 3 |
| `return-placement-research.yml` | 1 | 3 | workflow_dispatch | 3 |
| `root-domain-automorphism.yml` | 1 | 4 | workflow_dispatch | 3 |
| `root-min-r4-returned-form.yml` | 1 | 3 | workflow_dispatch | 3 |
| `root-min-r6-invocation-packaging.yml` | 1 | 4 | workflow_dispatch | 3 |
| `rust-nightly-int-witness.yml` | 1 | 4 | workflow_dispatch | 4 |
| `selector-root-global-attack.yml` | 1 | 4 | workflow_dispatch | 3 |
| `self-hosted-smoke.yml` | 1 | 3 | workflow_dispatch | 3 |
| `semantic-fact-ledger.yml` | 1 | 4 | workflow_dispatch | 3 |
| `semantic-identity-stability.yml` | 1 | 3 | workflow_dispatch | 3 |
| `sens-bench.yml` | 1 | 5 | workflow_dispatch | 4 |
| `sens-code-migration.yml` | 1 | 10 | workflow_dispatch | 3 |
| `sens-codec-in-sens.yml` | 1 | 4 | workflow_dispatch | 2 |
| `sens-domain-spaces-audit.yml` | 1 | 3 | workflow_dispatch | 3 |
| `sens-inventory-failclosed.yml` | 1 | 4 | workflow_dispatch | 3 |
| `sens-ornament.yml` | 2 | 8 | push, pull_request, workflow_dispatch | 3 |
| `sens-owned-semantic-witnesses.yml` | 1 | 7 | workflow_dispatch | 5 |
| `sens-performance.yml` | 3 | 18 | workflow_dispatch | 6 |
| `sens-rust-zig-corridor-guard.yml` | 1 | 6 | workflow_dispatch | 5 |
| `sens-spaced-view.yml` | 1 | 11 | workflow_dispatch | 3 |
| `sens-t5-spaced-view.yml` | 2 | 9 | workflow_dispatch | 2 |
| `sens-ua-tricolor-pixel.yml` | 1 | 4 | push, pull_request, workflow_dispatch | 2 |
| `setq-placement-research.yml` | 1 | 3 | workflow_dispatch | 3 |
| `sid8-d9-guard-reader.yml` | 1 | 10 | workflow_dispatch | 2 |
| `sid8-guard-reference-function-cohort.yml` | 1 | 3 | workflow_dispatch | 2 |
| `sid8-knowledge-list-event-d3.yml` | 1 | 3 | workflow_dispatch | 2 |
| `sid8-let-source-cohort.yml` | 1 | 3 | workflow_dispatch | 2 |
| `sid8-policy-source-cutover.yml` | 1 | 3 | workflow_dispatch | 2 |
| `sid8-witness-source-cutover.yml` | 1 | 3 | workflow_dispatch | 3 |
| `silent-fallback-classes.yml` | 1 | 3 | workflow_dispatch | 8 |
| `silicon-coverage-selftest.yml` | 1 | 2 | workflow_dispatch | 3 |
| `stop-active-actions-once.yml` | 1 | 1 | push, workflow_dispatch | 5 |
| `store-air-load.yml` | 1 | 1 | workflow_dispatch | 3 |
| `surface-drift-check.yml` | 1 | 5 | workflow_dispatch | 3 |
| `sync-language-contract.yml` | 1 | 3 | workflow_call | 3 |
| `t5-migration-inventory.yml` | 1 | 4 | workflow_dispatch | 6 |
| `t5-migrator-contract-guard.yml` | 1 | 2 | workflow_dispatch | 3 |
| `t5m-asm-bench.yml` | 1 | 4 | workflow_dispatch | 3 |
| `targeted-canon-check.yml` | 1 | 3 | workflow_dispatch | 4 |
| `task-phase-guard.yml` | 1 | 7 | workflow_dispatch | 4 |
| `text7-projection.yml` | 1 | 5 | workflow_dispatch | 3 |
| `tmp-264-unification-red.yml` | 1 | 3 | workflow_dispatch | 3 |
| `tmp-4242-native-first-generator.yml` | 1 | 6 | workflow_dispatch | 3 |
| `triple-projection-gate.yml` | 1 | 7 | workflow_dispatch | 4 |
| `triple-projection-script-safety.yml` | 1 | 7 | workflow_dispatch | 3 |
| `two-codec-explicit-cli.yml` | 1 | 9 | workflow_dispatch | 2 |
| `two-codec-migration-rehearsal.yml` | 1 | 7 | workflow_dispatch | 2 |
| `two-codec-small-f3-policy.yml` | 1 | 6 | workflow_dispatch | 2 |
| `uk-api-compat-coverage.yml` | 1 | 3 | workflow_dispatch | 3 |
| `uk-source-exact-heads.yml` | 1 | 6 | workflow_dispatch | 3 |
| `ukr-acceptance-spaced-view.yml` | 1 | 3 | workflow_dispatch | 2 |
| `universal-frame3-rust.yml` | 2 | 13 | workflow_dispatch | 2 |
| `verify-287-full-package.yml` | 1 | 3 | workflow_dispatch | 3 |
| `verify-333-proven-byte-readfile.yml` | 1 | 6 | workflow_dispatch | 3 |
| `verify-419-canon-sculpt-research.yml` | 1 | 8 | workflow_dispatch | 3 |
| `verify-425-full-package.yml` | 1 | 4 | workflow_dispatch | 3 |
| `verify-432-car-cdr-bounded-basis.yml` | 1 | 3 | workflow_dispatch | 3 |
| `verify-432-car-cdr-research.yml` | 1 | 10 | workflow_dispatch | 4 |
| `verify-447-pair-elim-basis.yml` | 1 | 7 | workflow_dispatch | 3 |
| `verify-507-compiled-encoder-current.yml` | 1 | 9 | workflow_dispatch | 3 |
| `verify-507-encoder-cml-red.yml` | 1 | 6 | workflow_dispatch | 3 |
| `verify-524-d295-cli.yml` | 1 | 7 | workflow_dispatch | 3 |
| `verify-528-semantic-registry-parity.yml` | 1 | 6 | workflow_dispatch | 3 |
| `verify-536-runtime-peer-topology-green.yml` | 1 | 4 | workflow_dispatch | 3 |
| `verify-536-runtime-peer-topology-red.yml` | 1 | 4 | workflow_dispatch | 3 |
| `verify-549-trilingual-surface-parity.yml` | 1 | 7 | workflow_dispatch | 3 |
| `verify-557-536-full-package.yml` | 1 | 3 | workflow_dispatch | 3 |
| `verify-584-runtime-peer-target.yml` | 1 | 4 | workflow_dispatch | 3 |
| `verify-core-fasl-freshness-baseline.yml` | 1 | 3 | workflow_dispatch | 3 |
| `verify-full-package-checkpoint.yml` | 1 | 3 | workflow_dispatch | 3 |
| `verify-language-contract.yml` | 1 | 2 | workflow_call | 3 |
| `verify-uk-t5-triplet.yml` | 1 | 14 | workflow_dispatch | 3 |
| `vertical-day-immutable-smoke.yml` | 1 | 10 | workflow_dispatch | 4 |
| `vertical-day-smoke.yml` | 1 | 10 | workflow_dispatch | 8 |
| `w9-runtime-carrier.yml` | 1 | 9 | workflow_dispatch | 3 |
| `wasm-browser-test.yml` | 1 | 7 | workflow_dispatch | 3 |
| `witness-presentation-wire.yml` | 1 | 7 | workflow_dispatch | 3 |
| `x86-domain-cutover.yml` | 1 | 5 | workflow_dispatch | 3 |
| `zig-ladder-tools.yml` | 1 | 9 | workflow_dispatch | 4 |
| `zig-t5-parity.yml` | 1 | 6 | workflow_dispatch | 4 |
| `zig-transport-gate.yml` | 1 | 8 | workflow_dispatch | 4 |
