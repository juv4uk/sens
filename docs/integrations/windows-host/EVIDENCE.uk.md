# SENS × Windows Host × CI/CD — доказовий аудит

**Репозиторій:** `juv4uk/sens`
**Задача:** #6709 · **Батьківська:** #5786
**Зафіксований SHA:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec`
**Дата коміту:** 2026-12-10 08:23:16 +0200
**Дата аудиту:** 2026-12-10
**Режим:** read-only. Жодного файлу репозиторію не змінено, жодної гілки, PR чи issue не створено.

---

## A. Executive summary

### Головний висновок

**SENS сьогодні не може виконати програму на Windows, яка дістається до можливостей ОС.** Це не одне обмеження, а два незалежні блокери, і жоден із них не пов'язаний із компіляцією.

**Блокер 1 — фізичний шлях позбавлений можливостей за задумом.**
`crates/sens-cli/src/main.rs:742` перехоплює фізичний T5M-запит, викликає `eval_physical_t5()`, той створює `Session::bare()` (`main.rs:450`) і **повертається з `main` на рядку 761** — до `sens_host::install()` на рядку 766. Коментар у коді це прямо фіксує: «Не завантажуємо жодного текстового Core або host-можливостей» (`main.rs:452`).

Наслідок: фізична `.sens`-програма не може викликати файлову систему, мережу, процеси чи native-код **на жодній платформі**, Windows включно.

**Блокер 2 — Text7 call-head не доходить до зареєстрованих можливостей.**
`sens_host::install()` реєструє близько 30 назв (`crates/sens-host/src/lib.rs:977-1036`), але виклик із тексту програми до них не диспетчеризується. Це відкрита задача **#6622** (оновлена 2026-12-09), де наведено точне відтворення: `UnknownSymbol: unknown Text7 binding … decoded surface: Some("читати-сирий-текст-файла"); bound: false`.

Тобто навіть текстовий шлях, який `install()` обслуговує, не має підтвердженого шляху «назва в програмі → host-механізм».

### Що реально працює

| Що | Доказ |
| :--- | :--- |
| Збірка `sens.exe` під Windows | run [40645450709](https://github.com/juv4uk/sens/actions/runs/40645450709), job `sens-cli · windows-latest` = success, 2026-10-28 |
| PE-портативність бінарника | крок «Verify Windows binary portability — subsystem 6.0» = success |
| Реєстрація host-можливостей у коді | ~30 назв, `crates/sens-host/src/lib.rs:977-1036` |
| Native-call на Windows x86_64 | `crates/sens-host/src/platform.rs:87` — `VirtualAlloc`/`VirtualProtect`/`FlushInstructionCache` |
| **Виконання SENS на Windows** | run 35254719605, 2026-09-17, SHA `94d00687`, крок «Run native static C consumer» = success |
| **Rust-тести на Windows** | той самий job, крок 5 «Preserve canonical embed tests» (`cargo test -p sens-embed`) = success |
| Дотримання правила «кожен push зберігає свій run» | `scripts/check_push_workflow_retention.py` → `PUSH_WORKFLOW_RETENTION=PASS workflows_checked=499` |

### Виправлення: SENS на Windows виконувався — 2026-09-17

У першій редакції цього звіту я написав, що `embed-staticlib` «ніколи не проходив». **Це було неправильно.** Повний перелік прогонів показує шість успіхів 2026-09-17, зокрема run [35254719605](https://github.com/juv4uk/sens/actions/runs/35254719605) (SHA `94d00687`), job `windows-static-embed`, де крок 11 «Run native static C consumer» = **success**.

Цей consumer викликає `sens_embed_eval(session, "(визначити portable-proof 42)")` і читає значення назад (`crates/sens-embed/tests/static-consumer/main.c:16,23`). Тобто **програма SENS справді виконувалася на Windows** — але на коміті з вересня, не на поточному `main`.

### Чому це припинилося

| Дата | Стан | Пояснення |
| :--- | :--- | :--- |
| 2026-09-17 | 6 × success | збірка `sens-embed` не потребувала Zig |
| 2026-09-26 | 7 × failure | у `crates/sens/build.rs` з'явилася безумовна вимога Zig (`pinned_zig()` на рядку 521) |
| далі | skipped | додано `if: vars.HOSTED_RUNNERS == 'true'` |

`embed-staticlib.yml` **не встановлює Zig** (перевірено: `grep -n 'zig'` → жодної згадки), тому після появи вимоги збірка на чистому `windows-latest` падає ще до тестів.

Структурний дефект **доведений**: файл не має кроку встановлення Zig, а `build.rs:521` його вимагає. Точний текст помилки — `NOT_VERIFIED`: логи прострочені (`BlobNotFound`).

### Окремий Windows-баг у наявному коді

`читати-енергію-у-мікроджоулях` **реєструється на Windows** (`lib.rs:980-981`, під `#[cfg(not(target_arch = "wasm32"))]`), але читає жорстко зашитий Linux-шлях `/sys/class/powercap/intel-rapl:0` (`lib.rs:181`). На Windows можливість оголошена й гарантовано не працює.

### Найбільші блокери, за зростанням вартості

1. **Text7 dispatch (#6622)** — без нього жодна програма не кличе жодної можливості.
2. **Фізичний шлях без можливостей** — або свідоме рішення, або дефект; потребує рішення власника.
3. **Нуль виконання SENS на Windows у CI** — 3 workflow із Windows-job, і жоден не запускає `.sens`-програму на push/PR.
4. **Відсутність GPU/USB/PCIe/audio/sensors** — 0 згадок у `crates/sens-host/src/`.

---

## B. CI/CD census

### B.1 Зафіксований стан

| Показник | Значення | Як перевірено |
| :--- | :--- | :--- |
| `main` SHA | `f8a2f87074d1681aae01ed7abdb80c0050da51ec` | `git rev-parse HEAD` |
| Збіг із відомим базовим commit | **так, точно** | порівняння |
| Файлів у `.github/workflows/` | **499** | `find … -name '*.yml' -o -name '*.yaml'` |
| Локальних actions у `.github/actions/` | **1** (`install-zig/action.yml`) | `find` |
| Сумарний розмір workflows | 2.5 MB | `du -sh` |

Число 499 із початкового знімка **підтверджено**.

### B.2 Розбіжність: 499 файлів проти 946 записів

GitHub Actions зберігає запис workflow навіть після видалення файлу. Фактичний реєстр:

| Стан | Кількість |
| :--- | :--- |
| Усього записів в Actions API | **946** |
| `disabled_manually` | 453 |
| `active` | 493 |
| Записів, що вказують на **наявний** файл | 499 |
| Записів, що вказують на **зниклий** файл | **447** |
| З них позначені `active` | **200** |
| Активних серед наявних 499 | 293 |

**200 записів мають стан `active`, хоча відповідного файлу в репозиторії немає.** Вони не можуть запуститися, але й не позначені вимкненими. Це не помилка аудиту, а стан реєстру.

### B.3 Розподіл за тригерами та розміром

| Тригер | Файлів |
| :--- | :--- |
| `workflow_dispatch` | 495 з 499 |
| `workflow_call` | 6 |
| `push` / `pull_request` | меншість (точний перелік — у CSV) |
| `schedule` / `cron` | **0** |

`cron:` не зустрічається в репозиторії **жодного разу**. Перевірено окремо: `grep -l 'schedule:'` → 0, `grep -rn 'cron:'` → 0.

| Розмір файлу | Кількість |
| :--- | :--- |
| < 500 B | **156** |
| 500 B – 2 KB | 248 |
| 2 – 10 KB | 87 |
| > 10 KB | 8 |

### B.4 Stub-workflow: перевірки, які нічого не перевіряють

Із 156 файлів менших за 500 байтів **78** — це чисті заглушки, які лише друкують маркер політики й завершуються успіхом:

| Маркер | Файлів |
| :--- | :--- |
| `FOREIGN_LANGUAGE_TEST=EXCLUDED_BY_POLICY` | 56 |
| `NOT_VERIFIED` | 94 |
| `NO_PASS_CLAIM=MADE` | 72 |

(перетини між множинами є; 78 — унікальних чистих no-op)

Усі вони `workflow_dispatch`-only, Ubuntu, один job. Вони **не шкодять** — маркери чесні («NO_PASS_CLAIM=MADE» прямо каже, що твердження про проходження немає). Але в реєстрі вони виглядають як перевірки, тому в census їх треба відрізняти від справжніх.

### B.5 Найбільші workflow

| Файл | Розмір |
| :--- | :--- |
| `ci-heavy.yml` | 126 737 B |
| `remint-drifted-pairs.yml` | 87 719 B |
| `ci.yml` | 27 315 B |
| `physical-binary-sens-cli.yml` | 22 232 B |
| `important-file-guard.yml` | 17 169 B |
| `release.yml` | 12 158 B |

### B.6 Повний реєстр

Усі 499 рядків — у файлі `workflow-census.csv` (14 колонок: file, name, triggers, runners, has_windows_job, windows_runner_labels, has_schedule, has_workflow_dispatch, has_workflow_call, has_concurrency, cancel_in_progress, lines, bytes, summary). Розбір YAML: PyYAML 6.0.3, **0 файлів не розібрано**, без вибірки.

---

## C. Windows workflow evidence

### C.1 Головне число

**3 із 499** workflow мають job на Windows-runner. Усі — `windows-latest`.

| Файл | Job | Тригер | Стан доказу |
| :--- | :--- | :--- | :--- |
| `release.yml` | `sens-cli · windows-latest`, `sens-cli · Windows MSI installer` | push, workflow_dispatch | **збірка успішна 2026-10-28**, виконання SENS — ні |
| `embed-staticlib.yml` | `windows-static-embed` | **лише** `workflow_dispatch` | **проходив 2026-09-17**; зламався 2026-09-26; далі skipped |
| `energy-study-matrix.yml` | `replicate` (матриця) | push з `paths`-фільтром | проходить, але **не SENS** |

`release-publish.yml` згадує рядок `"sens-cli · windows-latest"`, але це елемент списку обов'язкових перевірок, а не Windows-runner. Не рахується.

### C.2 `release.yml` — збірка є, виконання немає

Найуспішніший прогін: [40645450709](https://github.com/juv4uk/sens/actions/runs/40645450709), 2026-10-28T06:42Z, event `push`, job `sens-cli · windows-latest` = **success**.

Кроки цього job (номер → назва → результат):

| # | Крок | Результат |
| :--- | :--- | :--- |
| 2 | `actions/checkout@fbc6f39…` | success |
| 3 | `dtolnay/rust-toolchain@1.99.0` | success |
| 4 | `./.github/actions/install-zig` | success |
| 5 | `Swatinem/rust-cache@49a0bdc…` | success |
| 6 | **Build** | success |
| 7 | Перевірити ABI й базовий CPU Linux-артефакту | **skipped** |
| 8 | Rename binary | success |
| 9 | Verify Windows binary portability — subsystem 6.0 | success |
| 10 | Stage CLI asset | success |

**Жодного кроку, який запускає `sens.exe`.** Windows-job компілює бінарник, перевіряє версію PE-subsystem і віддає артефакт. Це `BUILDS_ON_WINDOWS`, і це **не** `TESTED_ON_GITHUB_WINDOWS` у сенсі виконання.

### C.3 `embed-staticlib.yml` — єдиний шлях, що справді виконує SENS

Цей workflow єдиний у репозиторії, який на Windows **реально виконує SENS-програму**. Нативний C-consumer `crates/sens-embed/tests/static-consumer/main.c` містить:

```c
SensEmbedSession *session = sens_embed_session_new();          // :11
char *defined = sens_embed_eval(session, "(визначити portable-proof 42)");  // :16
char *read_back = sens_embed_eval(session, "portable-proof");   // :23
```

Тобто на `windows-latest` він оцінює справжню SENS-форму й читає значення назад.

Перешкоди:

| Перешкода | Доказ |
| :--- | :--- |
| Тригер лише ручний | `on: workflow_dispatch:` (`embed-staticlib.yml:3-4`) |
| Job під умовою | `if: vars.HOSTED_RUNNERS == 'true'` (`:8`) |
| Проходив, але давно | 6 × success **2026-09-17**; 7 × failure **2026-09-26**; далі **skipped** |
| Toolchain не пінований | `dtolnay/rust-toolchain@stable` (`:13`) замість `@1.99.0` |
| **Zig не встановлюється** | у файлі немає жодної згадки `zig`, а `crates/sens/build.rs:521` вимагає його безумовно |
| Логи збоїв недоступні | `gh api …/jobs/$JID/logs` → `BlobNotFound` |

Змінну `HOSTED_RUNNERS` перевірити не вдалося: `gh api …/actions/variables` → **403 Resource not accessible by integration**. Статус — `NOT_VERIFIED`.

### C.4 `energy-study-matrix.yml` — Windows є, SENS немає

Матриця `os: [ubuntu-latest, windows-latest, macos-latest]` (`:26`). Крок на Windows:

```yaml
- name: Реальний Windows peak RSS per-PID (не SENS-паритет)
  if: runner.os == 'Windows'
  shell: bash
  run: python3 -m unittest discover -s benchmarks/language-energy-study -p 'test_windows_peak_rss.py' -v
```

Назва кроку сама каже «не SENS-паритет». Файл `test_windows_peak_rss.py` міряє робочий набір **дочірнього Python-процесу**:

```python
proc = subprocess.Popen([sys.executable, "-c", child_code], …)   # :32
rss = peak_working_set_kib(proc.pid)                             # :39
```

Це перевірка Windows-сенсора PSAPI мовою Python. SENS тут не виконується. У job немає ні Rust-тулчейну, ні збірки — запустити `sens.exe` він фізично не може.

### C.4a `ci-hosted.yml` — названий у місії, але до Windows не стосується

Місія прямо називає `ci-hosted.yml` серед файлів особливої уваги. Файл існує (7 962 байти), і ось що в ньому:

| Властивість | Значення |
| :--- | :--- |
| `name` | `Hosted CI` |
| Тригер | `workflow_dispatch` **лише** |
| `concurrency` | немає |
| Job | один — `critical` |
| Runner | `ubuntu-24.04` |
| Zig | ставиться **власним `curl`**, не через composite-action |

Windows-релевантність: **нульова**. Це ручний Ubuntu-дублікат частини `ci.yml` (компіляція ядра, Core4 FASL, D24/D48-домени) з іншим способом встановлення Zig. У census він має `has_windows_job=no`.

`ci-heavy.yml` (126 737 байт, найбільший у репозиторії) — теж **усі job на `ubuntu-24.04`**. Він ставить Zig через `./.github/actions/install-zig` (`:52`) і містить великий regex відбору змінених файлів (`:301`), але жодного Windows-runner.

Отже, з трьох «центральних» файлів, названих у місії, Windows не торкається жоден: `ci.yml` — Ubuntu-only, `ci-heavy.yml` — Ubuntu-only, `ci-hosted.yml` — Ubuntu-only і ручний.

### C.5 `release-publish.yml` — усі прогони червоні

13 прогонів, останній 2026-10-26 — **failure**. Публікація Windows-артефактів не відбувалася.

### C.5a Прогони `embed-staticlib.yml` — повна картина

| Run ID | Дата | Event | SHA | Результат |
| :--- | :--- | :--- | :--- | :--- |
| [35254719605](https://github.com/juv4uk/sens/actions/runs/35254719605) | 2026-09-17 | pull_request | `94d00687` | **success** |
| 35254643092 | 2026-09-17 | push | `84942293` | **success** |
| 35253163882 | 2026-09-17 | pull_request | `94d00687` | **success** |
| 35250438216 | 2026-09-17 | pull_request | `fe02474f` | **success** |
| 35250404832 | 2026-09-17 | pull_request | `b42e8f19` | **success** |
| 35250234929 | 2026-09-17 | pull_request | `ee74b68d` | **success** |
| 36208816875 | 2026-09-26 | push | `6cdef81c` | failure |
| 36208370627 | 2026-09-26 | pull_request | `6b71682a` | failure |
| 36207529251 | 2026-09-26 | pull_request | `cdeed27a` | failure |
| 36206783820 | 2026-09-26 | pull_request | `b69bc3cc` | failure |
| 36206682921 | 2026-09-26 | pull_request | `d5cc98cd` | failure |
| 36203535745 | 2026-09-26 | pull_request | `92439778` | failure |
| 36274569043 | 2026-09-26 | push | `7a957f50` | **skipped** |
| 36274561943 | 2026-09-26 | pull_request | `cad4c62e` | **skipped** |

Межа між успіхом і збоєм проходить рівно по 2026-09-17 → 2026-09-26. Це збігається з появою безумовної вимоги Zig у `crates/sens/build.rs`.

### C.6 Рівні доказу — зведення

| Рівень | Стан |
| :--- | :--- |
| Workflow існує з Windows-runner | **так** (3 файли) |
| Workflow увімкнений | частково: `embed-staticlib` фактично вимкнений умовою |
| Windows-job запускався | **так** (`release.yml`, `energy-study-matrix.yml`) |
| Команда збірки пройшла | **так**, 2026-10-28 |
| Rust-тести на Windows | **були** 2026-09-17 (`sens-embed`), **немає** з 2026-09-26 і на поточному `main` |
| SENS-програма виконалася на Windows | **ТАК — 2026-09-17**, run 35254719605, SHA `94d00687`, крок «Run native static C consumer» = success |
| Те саме на поточному `main` | **NOT_VERIFIED** — з 2026-09-26 job не проходить, далі вимкнений |
| Перевірка на фізичному ПК власника | **NOT_VERIFIED** — доказів у репозиторії немає |

---

## D. Runtime architecture

### D.1 Точний шлях виконання

```
main()                                   crates/sens-cli/src/main.rs:526
├─ physical_t5_request(&raw_args)        :742
│  └─ eval_physical_t5(&bytes)           :440
│     ├─ Session::bare()                 :450   ← без host-можливостей
│     ├─ install_ratified_d5_macro_mechanism(&pure)  :453
│     └─ program.execute(&mut pure)      :455
│  └─ return                              :761   ← вихід ДО install()
│
└─ sens_host::install()                  :766   ← лише текстовий шлях
   └─ island_invoke::install()           :768
```

Два різні світи:

| Шлях | Сесія | Host-можливості |
| :--- | :--- | :--- |
| Фізичний T5M (`.sens` бінарний) | `Session::bare()` | **жодної** |
| Текстовий (`.sens`/`.lisp`) | `Session::default()` | ~30 зареєстрованих |

Коментар у коді це підтверджує дослівно (`main.rs:446-453`): «Фізично типізований шлях D1–D10/D24+ не має неявного Lisp macro surface… Не завантажуємо жодного текстового Core або host-можливостей».

### D.2 Зареєстровані host-можливості

`sens_host::install()` (`crates/sens-host/src/lib.rs:977-1036`) — **30 назв, але лише 16 різних обробників**: 14 назв є дублями вже наявного механізму під іншим ім'ям (українська та англійська поверхні). Ядро `crates/sens` не реєструє жодної — за задумом.

Механізми:

| Група | Назви в SENS |
| :--- | :--- |
| Час | `clock-mono-raw`, `годинник-моно-сирий` |
| Енергія | `читати-енергію-у-мікроджоулях` (Linux RAPL) |
| Файли | `read-dir`, `читати-каталог`, `read-file-bytes`, `читати-байти-файла`, `читати-сирий-текст-файла`, `записати-байти-файла`, `load`, `завантажити-файл` |
| Процеси | `process-run-raw`, `запустити-процес-сирий`, `процес-запустити-сирий` |
| Мережа | `tcp-connect`, `приєднати-мережу`, `tcp-listen-raw`, `слухати-мережу-сирий`, `tcp-accept`, `прийняти-мережу`, `tcp-read-raw`, `читати-мережу-сирий`, `tcp-write-raw`, `tcp-close`, `закрити-мережу` |
| Native | `native-call-u64-raw` (Linux + Windows, x86_64) |
| Дослідницьке | `модельний-розподіл-вибору-сире` |

### D.3 Windows у коді

`#[cfg(windows)]` у всіх `crates/` — **7 входжень**, з них у `sens-host` лише через спільні cfg-гейти:

| Місце | Що робить |
| :--- | :--- |
| `crates/sens-host/src/lib.rs:69,74,1029` | `cfg(all(any(linux, windows), x86_64))` — вмикає модулі `native_exec`, `platform` і реєструє `native-call-u64-raw` |
| `crates/sens-host/src/platform.rs:87` | Windows-реалізація виділення **виконуваної пам'яті**: `VirtualAlloc` + `VirtualProtect` + `FlushInstructionCache` + `GetCurrentProcess` |
| `crates/sens-cli/build.rs:10` | пошук Zig у `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-<ver>\zig.exe` |
| `crates/sens-cli/src/islands.rs:264` | Windows-гілка |
| `crates/wsm-clips-kernel/src/lib.rs:235,445` | Windows-гілка |
| `crates/sens-wasm/build.rs:7` | Windows-гілка |

Тобто Windows у SENS — це **не набір Windows-можливостей**, а кілька cfg-гейтів навколо спільних механізмів.

**Windows-специфічних можливостей немає жодної.** Єдина платформно-гейтована — `native-call-u64-raw`, до `{linux, windows} × x86_64` (`lib.rs:1028-1031`), і вона має повну Win32-реалізацію (`platform.rs:87-177`: `VirtualAlloc`/`VirtualProtect`/`FlushInstructionCache`/`VirtualFree`) за `#[unsafe(naked)]`-трампліном SysV64, який існує саме для подолання Win64 calling convention. Усе інше — кросплатформний `std`.

Крейтів `windows-sys`, `winapi`, `winreg`, `windows` у воркспейсі — **нуль входжень**.

### D.4 Блокер dispatch (#6622)

`sens_host::install()` реєструє назви, але виклик із тексту програми до них не доходить. Цитата з #6622:

> In `crates/sens/src/eval/mod.rs::evaluate_list`, the Text7 branch checks lexical binding and exact callable identity, then returns `UnknownSymbol`; it does not attempt the host capability dispatch available through `dispatch_call`.

Тобто механізм `dispatch_call` **існує**, але Text7-гілка його не викликає. Це не «не реалізовано», а «не з'єднано» — найдешевший тип дефекту й найважливіший для #6709.

### D.5 Обмеження сесії

`Session`/`Environment` — `Rc<RefCell<…>>`, тому сесія **не `Send`/`Sync`**: один потік на сесію.

`Session::new` **не існує**. `Session::bare()` вживається рівно у двох місцях (`main.rs:450`, `:482`) — обидва фізичні. Ще чотири сесії створюються літералами структури (`main.rs:804`, `:825`, `tcp_repl.rs:185`, `sens-host/lib.rs:971`) — пошук за `Session::bare` їх не знайде.

**Пісочниці немає.** Усі 14 обмежень сесії — opt-in і за замовчуванням `None`; завжди діє лише ліміт рекурсії 1024 кадри (`env.rs:540`). Обмеження застосовуються у двох місцях, обидва TCP (`tcp_repl.rs:184,212`; `swarm.rs:663,703`). Фізичний `.sens`-шлях стримується **відсутністю можливостей**, а не пісочницею: немає ні seccomp, ні Job Object, ні ліміту пам'яті.

### D.6 Оголошено, але не працює

Це найважливіша частина для #6709 — те, що виглядає реалізованим і не є ним.

| Що | Доказ |
| :--- | :--- |
| `--sens-loop` | означує `--sens-loop-стан--` (`repl.rs:105`, `:1750`) і **ніколи не читає**; `репл-крок` не викликається, змінюється лише банер (`:2324`) |
| `island_invoke::install()` | 250 рядків робочих адаптерів CLIPS/Prolog/Datalog під умовою `admitted_core_domain_for_surface("raw-invoke")`; рядка `"raw-invoke"` **немає ніде** поза файлом → не реєструється нічого |
| Arena GC | `arena.rs:38` сам заявляє «not yet connected to the executor»; виділення живе, збирач — ні: `arena_collect`/`arena_garbage_count`/`arena_reachable_count` (`env.rs:667-686`) без викликів |
| `читати-енергію-у-мікроджоулях` на Windows | зареєстрована, але читає `/sys/class/powercap/intel-rapl:0` — на Windows гарантовано падає |
| `write-file-bytes` / `read-file` | названі як поверхня в `main.rs:867` та `environment.rs:444-445`, але **не зареєстровані**; зареєстрована лише `записати-байти-файла` без англійського відповідника |
| `license_acceptance_required` | `islands.rs:38` розбирає поле й **ніколи не читає** — `sens install` ігнорує прийняття ліцензії |

---

## E. Hardware capability matrix

Пошук у `crates/sens-host/src/` за `gpu|vulkan|dxgi|usb|hid|pci|audio|sensor|bluetooth` дав **0 збігів**. Це не «не перевірено» — коду немає.

| Група | У коді | На Windows | Збірка | Тест | Runtime evidence | Що потрібно |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Windows OS (версія, процеси, служби) | частково (`process-run-raw`) | так | так | Linux | ні | окремі WMI/SCM можливості |
| CPU (модель, topology, ISA) | **ні** | — | — | — | — | `GetSystemInfo`, `__cpuid` |
| RAM (обсяг, доступна) | **ні** | — | — | — | — | `GlobalMemoryStatusEx` |
| Storage (диски, томи, health) | лише файли | так | так | Linux | ні | `GetDiskFreeSpaceEx`, `IOCTL_STORAGE_*` |
| GPU (адаптери, VRAM, DXGI) | **ні** | — | — | — | — | DXGI/Vulkan SDK |
| PCI/PCIe | **ні** | — | — | — | — | SetupAPI |
| USB/HID | **ні** | — | — | — | — | WinUSB/HID API, іноді драйвер |
| Bluetooth | **ні** | — | — | — | — | WinRT Bluetooth |
| Audio | **ні** | — | — | — | — | WASAPI |
| Network (TCP) | **так** | так | так | Linux | ні | — |
| Input (клавіатура, миша) | **ні** | — | — | — | — | `GetAsyncKeyState`/Raw Input |
| Sensors (температура, живлення) | енергія RAPL — **лише Linux-шлях** | **ні** | — | — | — | WMI/LibreHardwareMonitor; часто адмін |
| Енергія на Windows | **зареєстрована, але зламана** — `/sys/class/powercap` (`lib.rs:181`) | ні | — | — | — | переписати під WMI/PDH |
| Process/native | **так** | так | так | Linux | ні | — |

Статуси, застосовні до рядків «так»:

- `IMPLEMENTED_IN_CODE` — файли, мережа, процеси, native, час
- `BUILDS_ON_WINDOWS` — підтверджено прогоном `release.yml` 2026-10-28
- `TESTED_ON_GITHUB_WINDOWS` — застосовний **лише історично** (2026-09-17) і лише до ядра `sens-embed`: на Windows виконувалась одна SENS-форма `(визначити portable-proof 42)`. Жодна **host-можливість** на Windows не тестована — усі вони живуть у `sens-host`, який цей шлях не завантажує
- `RUNTIME_VERIFIED_ON_OWNER_PC` — **немає жодної**
- `REQUIRES_ADMIN` — sensors, частина storage health
- `REQUIRES_DRIVER` — USB/HID для нестандартних пристроїв
- `NOT_VERIFIED` — усе, де доказу виконання немає

**Не виводити підтримку з назви залежності.** `windows-sys` у залежностях не означає GPU чи USB.

---

## F. Toolchain readiness

| Компонент | Пінована версія | Файл |
| :--- | :--- | :--- |
| Rust | **1.99.0**, profile `minimal`, `clippy` + `rustfmt`, без `targets` | `rust-toolchain.toml:2-4` |
| Zig | **0.16.0** | `.zig-version:1` |
| Crate-джерела | **vendored**: 122 крейти, 5 512 файлів | `.cargo/config.toml` + `vendor/` |

`rust-version` не оголошений ніде; фактична нижня межа задана `edition = "2024"` у 4 крейтах (≈ Rust ≥ 1.85).

### F.1 Zig на Windows

`.github/actions/install-zig/action.yml` — composite, `shell: bash`, з **перевіркою SHA-256** для кожної платформи, включно з `Windows-X64` (`sha=68659eb5f1e4eb1437a722f1dd889c5a322c9954607f5edcf337bc3684a75a7e`, `ext=zip`).

`crates/sens-cli/build.rs:6-21` вимагає Zig для збірки CLI: спершу `$ZIG`, далі `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-<версія>\zig.exe`, далі `zig` з `PATH`. Тобто **без Zig 0.16.0 збірка `sens-cli` на Windows неможлива**.

### F.2 Що потрібно на машині власника

| Потреба | Обов'язково | Джерело |
| :--- | :--- | :--- |
| Rust 1.99.0 + MSVC-профіль | так | `rustup` |
| MSVC Build Tools + Windows SDK | так (лінкер `link.exe`) | Visual Studio Build Tools |
| Zig 0.16.0 | так (для `sens-cli`) | ziglang.org, або composite-action |
| MSVC Build Tools **2022** + Windows SDK | так — `link.exe`, LTO, і Zig лінкує `-target x86_64-windows-msvc -lc` | Visual Studio Build Tools |
| CMake ≥ 3.21 | лише для `embed-staticlib` consumer | cmake.org |
| .NET / WiX **6.0.2** | лише для MSI-вітки `release.yml` | dotnet / WiX |
| Vendored crates | так, офлайн-збірка | `vendor/` у репозиторії |

Другий, суворіший шлях встановлення Zig існує в `scripts/with-pinned-zig.ps1`: він кешує у `%LOCALAPPDATA%\SENS\zig\zig-x86_64-windows-0.16.0\zig.exe` — саме туди, куди пробують три `build.rs`.

Нічого з цього не встановлювалося — це перелік вимог, не результат.

---

## G. CI gaps

| Прогалина | Доказ | Наслідок |
| :--- | :--- | :--- |
| **Нуль виконання SENS на Windows** | 3 Windows-job: build-only, gated, і Python-проба | Windows-регресія виявляється аж на релізі |
| **Rust-тести на Windows вимкнені** | `cargo test -p sens-embed` на Windows проходив 2026-09-17, з 2026-09-26 job не запускається; інших `cargo test` на `windows-*` немає | платформні дефекти не ловляться з вересня |
| **`ci.yml` без Windows** | усі job — `ubuntu-24.04`; `cross-platform-parity` — матриця `[ubuntu-24.04, macos-14]` **і лише `workflow_dispatch`** | центральний гейт не бачить Windows |
| **`embed-staticlib` фактично вимкнений** | `if: vars.HOSTED_RUNNERS == 'true'` + `workflow_dispatch` only | єдиний шлях виконання SENS на Windows не запускається |
| **`embed-staticlib` не пінований** | `dtolnay/rust-toolchain@stable` | невідтворюваність |
| **78 no-op workflow** | лише `echo` маркера | реєстр виглядає повнішим, ніж перевірки |
| **447 зомбі-записів** | 200 з них `active` | шум у реєстрі, ризик хибних висновків |
| **0 `schedule`** | жодного `cron` | немає періодичного виявлення дрейфу |

### G.1 Concurrency — правило власника дотримане

| Показник | Значення |
| :--- | :--- |
| Workflow із `concurrency` | 35 |
| Із `cancel-in-progress: true` | **0** |
| Перевірка репозиторію | `python3 scripts/check_push_workflow_retention.py` → **`PUSH_WORKFLOW_RETENTION=PASS workflows_checked=499`** |

Правило «кожен push зберігає власний run» **виконується**, і в репозиторії є власний гейт, який це стереже (`ci.yml`, крок «Заборонити скасування або заміну попередніх push workflow»).

**Залишковий ризик, який варто знати:** GitHub зберігає лише один *очікуючий* run на групу `concurrency`. Жоден із 35 файлів із `concurrency` не є push-тригерним, тому сьогодні правило тримається. Але п'ять груп є **статичними** й зіштовхуються між гілками та комітами:

| Файл | Група |
| :--- | :--- |
| `audit-all-branches-main.yml:8` | `sens-all-history-branch-audit` |
| `compiler-nucleus-t5-triplet.yml:9` | статична |
| `main-branch-source-reconciliation.yml:8` | статична |
| `machine-effect-d3-false.yml:12` | статична |
| `red-cause-router.yml:14` | статична |

Скрипт-гейт цього не ловить: він перевіряє лише наявність `concurrency` у push-тригерних файлах. **Нічого не змінювати** — це фіксація ризику, не вимога правки.

### G.1a П'ятнадцять дефектів Windows-портативності

Найсерйозніші п'ять:

| # | Файл:рядок | Дефект |
| :--- | :--- | :--- |
| 1 | `embed-staticlib.yml:10-24` | **Zig не встановлюється**, а `crates/sens/build.rs:521` вимагає його безумовно → паніка на чистому runner-і |
| 2 | `embed-staticlib.yml:13` | `@stable` перекриває пін `1.99.0` (у `release.yml:77,180` пін є) |
| 3 | `energy-study-matrix.yml:43,49-68` | `python3` на Windows без `actions/setup-python` — ім'я й версія не гарантовані |
| 4 | `embed-staticlib.yml:8` | умова `vars.HOSTED_RUNNERS` + dispatch-only: єдиний Windows-свідок не запускається сам ні на push, ні за розписом |
| 5 | `energy-study-matrix.yml:70-77` | проба `/sys/class/powercap/…` на Windows структурно не може впасти — порожній зелений |

Решта: неідемпотентний WiX (`release.yml:188`), відсутній `shell:` у матричному `Build` (`release.yml:85`), припущення про CMake-генератор (`embed-staticlib.yml:103,109`), ризик `-D` з бекслешами, відсутній `--locked` (`embed-staticlib.yml:24`), `|| true` (`energy-study-matrix.yml:68`), PE-перевірка без полів Machine/Subsystem, припущення кодування `Out-File`/`>>`, `2>&1` + `$matches`.

**Перевірено й чисто:** bash-ізмів у `pwsh`-кроках немає; нелегальних для Windows або конфліктних за регістром шляхів у 16 856 файлах немає; CRLF обробляється коректно.

### G.2 Windows-shell спостереження

| Місце | Фрагмент | Ризик |
| :--- | :--- | :--- |
| `energy-study-matrix.yml:42` | `shell: bash` на Windows | працює (Git Bash), але `python3` має бути в PATH |
| `embed-staticlib.yml:24` | крок без `shell:` | на Windows це `pwsh`; `cargo test` працює, але поведінка відрізняється від bash-кроків поруч |
| `embed-staticlib.yml:109` | `& .\target\static-consumer\Release\sens-embed-static-consumer.exe` | коректно для pwsh; лапки відсутні — шлях без пробілів, тому проходить |
| `install-zig/action.yml:15` | `shell: bash`, `case "${RUNNER_OS}-${RUNNER_ARCH}"` | коректно; Windows-X64 покритий |
| `release.yml:197` | `$sensExe = Join-Path $binDir "sens.exe"` | коректний pwsh |

Грубих shell-дефектів у трьох Windows-workflow не знайдено — але й покриття мале, тож відсутність дефектів тут не означає сумісності.

---

## H. Implementation roadmap для #6709

Етапи впорядковані за спадною віддачею на одиницю роботи. Кожен має власний write-set; жоден не перетинається з іншим.

### W0 — Довести, що SENS узагалі виконується на Windows (найдешевше, найбільша віддача)

**Мета:** відновити зелений доказ виконання `.sens` на Windows, який **уже існував** 2026-09-17.

Це не нова робота, а регресія: workflow працював, поки `crates/sens/build.rs` не почав вимагати Zig.

| Що | Файл / межа |
| :--- | :--- |
| Зняти `if: vars.HOSTED_RUNNERS == 'true'` **або** задокументувати змінну й увімкнути | `.github/workflows/embed-staticlib.yml:8` |
| **Встановити Zig** (без нього збірка падає) | додати `./.github/actions/install-zig` перед збіркою |
| Пінований toolchain | `:13` → `dtolnay/rust-toolchain@1.99.0` |
| Додати тригер `push` з `paths` на `crates/sens-embed/**` | `:3-4` |
| Причина 20 невдалих прогонів | найімовірніше — відсутній Zig; підтвердити одним прогоном |

**Acceptance:** job `windows-static-embed` зелений на push; у лозі видно `sens-embed-static-consumer.exe` з кодом 0; артефакт логу збережений.

**Чому першим:** це єдиний наявний шлях, який справді оцінює SENS-форму на Windows. Він уже написаний.

### W1 — Text7 dispatch (#6622)

**Мета:** назва в програмі доходить до зареєстрованої host-можливості.

| Що | Межа |
| :--- | :--- |
| Text7-гілка `evaluate_list` має спробувати `dispatch_call` перед `UnknownSymbol` | `crates/sens/src/eval/mod.rs` |
| Тест: `читати-сирий-текст-файла` знаходить зареєстровану можливість | `crates/sens/src/eval/` tests |
| Негативний тест: незареєстрована назва дає структурований `UnknownSymbol` | там же |

**Acceptance:** тест `sens_file_reader_loads_domain_table_and_executes_its_definition` зелений; незареєстрована назва не панікує.

**Залежність:** W0 не потрібен. Це блокер для всього іншого.

### W2 — Рішення про фізичний шлях

**Мета:** визначити, чи фізичний T5M отримує host-можливості.

| Варіант | Наслідок |
| :--- | :--- |
| Лишити `Session::bare()` | фізичні `.sens` назавжди без ОС; треба задокументувати як контракт |
| Додати явний профіль | `Session::bare()` + opt-in набір можливостей, оголошений у програмі |

**Це рішення власника**, не інженерне: воно змінює семантичну обіцянку. Аудит його не приймає.

**Acceptance:** задокументований контракт у `docs/` + тест, що фіксує обрану поведінку.

### W3 — Перші Windows-можливості (лише читання, без прав)

| Можливість | API | Права |
| :--- | :--- | :--- |
| `система-інфо` | `GetSystemInfo`, `GlobalMemoryStatusEx` | без |
| `диск-вільний-простір` | `GetDiskFreeSpaceExW` | без |
| `процесор-лічильники` | `GetSystemTimes` | без |

**Межа:** `crates/sens-host/src/platform.rs` (новий Windows-блок) + реєстрація в `lib.rs:975+`.

**Acceptance:** три можливості зареєстровані, мають тест на Windows-runner, і жодна не потребує адміністратора.

### W4 — GPU/USB/PCIe/audio/sensors

Не починати, доки W0–W3 не зелені. Кожна група — окрема задача, окремий SDK, окремий профіль дозволів. Для sensors і частини storage health знадобиться `REQUIRES_ADMIN`.

**Правило:** жодна можливість не входить у типовий профіль. Усе — явний opt-in.

---

## I. Issue map

| Issue | Стан | Роль у #6709 | Ризик |
| :--- | :--- | :--- | :--- |
| **#6709** | open, 0 коментарів, 2026-12-10 | ця задача | — |
| **#5786** | open, 5 коментарів, EPIC | батьківська архітектура | — |
| **#6622** | open, 4 коментарі, 2026-12-09 | **блокує W1**, має точне відтворення | дублювання, якщо відкрити нову «dispatch» задачу |
| **#5607** | open, 3 коментарі | відділення старих механізмів хоста від доменних викликів | перетин із W1 |
| **#6604** | open, 246 коментарів | координація Contract 13 | координаційний шум |
| **#5041** | open, 1028 коментарів | інтеграційна черга | — |

**Рекомендація координатору:** не відкривати нових issues. W0 і W3 не мають наявної задачі — їх варто оформити як підзадачі #6709 після рішення власника. W1 уже належить #6622 і дублювати його не можна.

---

## Обмеження цього аудиту

| Що | Чому |
| :--- | :--- |
| `vars.HOSTED_RUNNERS` | `gh api …/actions/variables` → 403 |
| Логи невдалих прогонів `embed-staticlib` | `gh api …/jobs/$JID/logs` → `BlobNotFound` (прострочені); покрокові результати також недоступні. Тому причинний зв'язок із 20 прогонами — `NOT_VERIFIED` |
| Виконання на фізичному ПК власника | жодних доказів у репозиторії |
| Rust-компіляція під Windows | у середовищі аудиту немає `cargo`/MSVC |
| Поведінка `dispatch_call` у рантаймі | статичний аналіз + #6622, не прогін |

Усе, чого немає в таблицях вище, — `NOT_VERIFIED`, а не «працює».

---

## Додатки (окремі файли)

| Файл | Що містить |
| :--- | :--- |
| `workflow-census.csv` | **усі 499** workflow, 14 колонок, без вибірки; розбір PyYAML 6.0.3, 0 невдалих |
| `windows-workflows.md` | детально 3 Windows-workflow: тригери, job-и, `if:`, shell-и, команди дослівно |
| `windows-runtime-audit.md` | повний трас виконання, таблиця host-можливостей, 7 `cfg(windows)`, оголошене-але-не-робоче |
| `windows-toolchain-audit.md` | піни, встановлення Zig, 15 дефектів портативності, кеші, артефакти |

---

## Відповіді на 8 питань критерію завершення

1. **Точний шлях виконання `.sens` у Windows:** `main()` → `physical_t5_request` → `eval_physical_t5` → `Session::bare()` → `execute()`. Для текстового — `main()` → `sens_host::install()` → `Session::default()`. Розділ D.1.
2. **Які Windows host-можливості реально викликаються:** жодна підтверджено. `native-call-u64-raw` має Windows-реалізацію (`platform.rs:87`), але виклик із програми заблокований #6622.
3. **Які системні й апаратні можливості SENS уже має:** час, файли, процеси, TCP, native-call, енергія (Linux). GPU/USB/PCIe/audio/sensors/input — **нуль коду**. Розділ E.
4. **Що перевіряється на Windows у CI:** збірка `sens.exe` + PE-subsystem; Python-проба RSS; і один вимкнений шлях із реальним SENS. Розділ C.
5. **Які з 499 активні та впливають на Windows:** 293 активних серед наявних; на Windows впливають **3**. Розділ B.
6. **Які проблеми видно лише на Windows:** поки що жодної — бо на Windows не виконувалося нічого, крім збірки. Це і є проблема.
7. **Чого не вистачає для запуску на ПК власника:** Rust 1.99.0 + MSVC + Windows SDK + Zig 0.16.0; і, головне, W1 (dispatch), без якого програма не дістанеться ОС.
8. **Мінімальні зміни для першого корисного застосунку:** W0 (увімкнути наявний Windows-шлях) + W1 (dispatch) + W3 (три read-only можливості без прав). Розділ H.
