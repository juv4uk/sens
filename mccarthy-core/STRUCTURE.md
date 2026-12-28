# Карта ядра Маккарті

Цей документ описує активні машинні модулі, збірку, перевірки та межі відповідальності. Обов'язкові правила роботи зібрані в [AGENTS.md](AGENTS.md).

## Основні файли

| Шлях | Призначення |
|---|---|
| `mccarthy-kernel.s` | Машинні служби: пам'ять, збирання сміття, комірки, читач, друкар, файловий режим, REPL та запуск. |
| `mccarthy-eval-runtime.s` | Повний обчислювач Lisp, який компонують із машинними службами ядра. Експортує `eval`. |
| `mccarthy-list-ops.S` | Єдине місце для `assoc`, `pair`, `append`, `evlis` та композицій доступу `caar`, `cadr`, `caddr`, `cadar`, `caddar`, спільних для насіння й повного ядра. |
| `dim-4.lisp` | Проєкція ідентичностей DIM4: єдине явне призначення `0100 APPLY`; ENV/LIST/TREE лишаються допоміжними функціями без DIM4-координат. |
| `dim-5.lisp` | Повний кодбук DIM5 32/32: сім функцій оточення/підстановки та 25 похідних селекторів, конструкторів списків і перевірки правильного списку. |
| `dim-6.lisp` | Шестибітний простір із 64 позицій; `BYTE-WORD`, `EMIT-32`, `COMPILE-RETURN`, `COMPILE-PLUS`, `COMPILE-EXPR`, `EMIT-ADD-IMM32` (6/64) формують байти та компілюють вузький зріз. |
| `dim-7.lisp` | Одноразово скопійована й перейменована таблиця DIM7: 128 унікальних семибітних координат без Lisp-функцій; runner-тест не читає зовнішніх файлів. |
| `dim-1.lisp` | Два точні однобітні коди DIM1 через `BITS`. |
| `dim-2.lisp` | Чотири точні двобітні коди DIM2 через `BITS`. |
| `dim-3.lisp` | Вісім точних трьохбітних кодів DIM3 та виконувані приклади операцій ядра. |
| `mccarthy-eval.s` | Початкове машинне насіння майбутньої мови: `QUOTE`, `ATOM`, `EQ`, `COND`, доступ до списків і `LAMBDA`; дві історичні траси та внутрішні позитивні/негативні свідки. Активна основа для розвитку, не незмінний архів. |
| `mccarthy-symbols.inc` | Спільні числові ідентичності звичайних Lisp-символів для повного ядра. |
| `mccarthy-seed-symbols.inc` | Окремі ідентичності символів однобітно-тегованого seed; не змішувати з таблицею повного runtime. |
| `startup.lisp` | Автоматично підключувані визначення бібліотечних функцій, зокрема `BITS`. |\n| `compiler/constant-return.lisp` | Кодогенератор 16-бітних констант; `compiler/constant-plus.lisp` — генератор обмеженої форми `(PLUS A B)` у x86-64. |
| `docs/references/hardware/OWNER-HARDWARE-PROFILE.md` | Зафіксований профіль фізичного обладнання власника: CPU, кеші, ISA, RAM, GPU та межі WSL; містить походження й дату останньої живої перевірки. |
| `docs/SKylake-QEMU-AND-BENCHMARK.md` | Точна модель Skylake Client у QEMU, межі емуляції та повторюване вимірювання evaluator на фізичному хості. |
| `linux/build.sh` | Збірка Linux-ядра через TinyCC. |
| `windows/build-tcc.sh` | Збірка повного Windows-ядра через TinyCC, Win64 ABI-перехідники та платформну прокладку. |
| `windows/build-seed-tcc.sh` | Окрема збірка автономного насіння `mccarthy-eval.s` у нативний Windows x64 `.exe`. |
| `windows/seed-thunks.S` | Перехідники між System V ABI насіння та Win64 ABI зовнішніх викликів. |
| `windows/seed-shim.c` | Мінімальна Win64 точка входу, UTF-8-консоль і CRT-вивід; без Lisp-семантики. |
| `build.sh` | Збірка автономного насіння `mccarthy-eval.s` через TinyCC. |
| `tests/seed-machine/` | ABI-проба, вирівнювання стека, межі купи, QEMU-профілі Skylake/Conroe та окремий фізичний evaluator benchmark. |
| `build-kernel.sh` | Збірка й запуск повного ядра. |
| `README.md` | Опис можливостей, збірки та перевірок. |
| `AGENTS.md` | Обов'язкові правила внесення змін. |
| `WIRTH-METHOD.md` | Практичний метод розвитку й спрощення ядра за принципами Вірта. |

Поточне повне компонування використовує `mccarthy-kernel.s`, `mccarthy-eval-runtime.s` та `mccarthy-list-ops.S`. `mccarthy-eval.s` зараз має окремий шлях збирання, але це насіння, з якого має рости evaluator майбутньої мови, а не паралельний продукт або недоторканний приклад. Підтверджену поведінку розвивай і поступово узгоджуй із повним ядром; не допускай двох незалежних канонічних реалізацій спільних операцій. Чотири базові операції над списками та шість чистих композицій `car`/`cdr` мають одну машинну реалізацію.

## Межі відповідальності

- Машинний модуль надає пам'ять, комірки, читання, друк, запуск та платформні межі.
- Обчислювач реалізує Lisp-семантику й використовує машинні служби через явний ABI.
- Основна ціль продуктивності — Intel Core i5-6400 / Skylake; кеші, RAM, ISA й межі WSL2 описано в [OWNER-HARDWARE-PROFILE.md](docs/references/hardware/OWNER-HARDWARE-PROFILE.md). Це snapshot із останньою живою перевіркою 2026-09-02, не поточна телеметрія.
- Skylake-специфічні оптимізації мають спиратися на вимірювання фізичного хоста; WSL2 та CI — окремі середовища перевірки.
- Базовий шлях x86-64 лишається для коректності; AVX/AVX2 та інші додаткові можливості — лише з належною runtime-перевіркою.
- `BITS` зберігає payload у спільній неперервній bit arena: кожне слово займає точно свою ширину, а метадані зберігають ширину й бітове зміщення. Десяткові числа поза цією формою залишаються звичайними числами.
- `linux/rt.c`, `windows/shim.c` та `windows/thunks.S` забезпечують лише системний ввід-вивід і ABI; семантика Lisp не переноситься в цей шар.
- TinyCC збирає код, але не визначає семантику мови.

## Перевірки

Кожен предметний каталог має власний сценарій `run.sh` та, за потреби, вхідні програми, еталони й опис походження.

- **Збірка:** `tests/tcc/`, `tests/windows-tcc/`, `tests/isa-baseline/`.
- **Читач і REPL:** `tests/repl/`, `tests/repl-diagnostics/`, `tests/reader-dotted-pairs/`, `tests/dim-bits/`, `tests/dim-domains/` (повні кодові простори DIM1–DIM3).
- **Lisp-проєкція DIM4:** `tests/dim-4-projection/` перевіряє заголовок `DEFINE` для `APPLY = 0100`, збереження коду у властивості `BITS`, виконання `APPLY` та допоміжні функції.
- **Драбина DIM4+:** `tests/dim-4-projection/` перевіряє одне прямо задане чотирибітне призначення DIM4 та його DEFINE-заголовок; `tests/dim-5-functions/` перевіряє 32 п'ятибітні функції DIM5; `tests/dim-6-functions/` перевіряє шість DIM6-кодів і єдині визначення; `tests/constant-return-compiler/` перевіряє виконання компіляційних функцій та відтворюваність байтів; `tests/dim-7-projection/` перевіряє 128 координат DIM7 лише за вмістом її файла. Набори виконуються на GitHub runners.
- **Історичний обчислювач:** `tests/historical-core/`, `tests/historical-errata-1959/`, `tests/historical-facility-extensions/`, `tests/historical-reclamation/`.
- **Функції LISP 1.5:** `tests/lisp15-library-primitives/`, `tests/lisp15-library-functions/`, `tests/appendix-b-funarg/`, `tests/appendix-b-prog/`, `tests/appendix-b-proplists/`.
- **Можливості runtime:** `tests/array-feature/`, `tests/kernel-boundaries/`, `tests/eval-module/`.
- **Машинне насіння:** `tests/seed-machine/` перевіряє угоду виклику 15 входів seed/спільного шару списків, вирівнювання стека, вичерпання купи, виконання seed під QEMU Skylake Client, окремий Conroe ISA-baseline та Windows x64 виконуваний файл.\n- **Кодогенератор:** `tests/constant-return-compiler/` звіряє BITS-потік і виконує згенеровані функції для 16-бітних констант та виразів `(PLUS A B)` на Linux/Windows.
- **Продуктивність seed:** `tests/seed-machine/benchmark.sh` вимірює повторні виклики `eval` без побудови виразу й друку в часовій ділянці; фізичний Windows i5-6400 і WSL2 фіксуються як різні середовища. Інструкції: `docs/SKylake-QEMU-AND-BENCHMARK.md`.
- **Окремі свідки:** `tests/cml-bridge/`.

`tests/tcc/run.sh` збирає повне ядро двічі, перевіряє детермінізм, для Linux ELF підтверджує відсутність `PT_INTERP`, `DT_NEEDED` і невизначених зовнішніх символів та запускає сумісні набори. `tests/windows-tcc/run.sh` запускає підтримувані набори на готовому Windows-виконуваному файлі. `tests/closeout/run.sh` — окрема перевірка для фізичної машини; не оголошуй її виконаною на CI.

## Збірка та запуск

Linux:

```bash
CC=tcc bash mccarthy-core/linux/build.sh /tmp/mccarthy-kernel
/tmp/mccarthy-kernel mccarthy-core/demo.lisp
```

Windows спочатку збирає `mccarthy-kernel.exe` через `windows/build-tcc.sh`, потім запускає `tests/windows-tcc/run.sh` з `KERNEL`, вказаним на цей файл.

Повний Linux-набір:

```bash
CC=tcc bash mccarthy-core/tests/tcc/run.sh
```

REPL є рядковим: одна повна верхньорівнева форма на один рядок вводу. Визначення через `DEFINE` доступні для наступних рядків того самого сеансу.
