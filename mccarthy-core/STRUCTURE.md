# Карта ядра Маккарті

Цей документ описує активні машинні модулі, збірку, перевірки та межі відповідальності. Обов'язкові правила роботи зібрані в [AGENTS.md](AGENTS.md).

## Основні файли

| Шлях | Призначення |
|---|---|
| `mccarthy-kernel.s` | Машинні служби: пам'ять, збирання сміття, комірки, читач, друкар, файловий режим, REPL та запуск. |
| `mccarthy-eval-runtime.s` | Повний обчислювач Lisp, який компонують із машинними службами ядра. Експортує `eval`. |
| `dim-4.lisp` | Окрема історична Lisp-проєкція механізмів Маккарті 1960 року; не є канонічною таблицею SENS D4. |
| `dim-1.lisp` | Виконуваний свідок точного DIM1-слова через `BITS`; не є канонічною таблицею D1. |
| `dim-2.lisp` | Виконуваний свідок точних DIM2-слів через `BITS`; не є канонічною таблицею D2. |
| `dim-3.lisp` | Виконуваний свідок точних DIM3-слів і примітивів ядра; не є канонічною таблицею D3. |
| `mccarthy-eval.s` | Автономна мінімальна машинна реалізація `eval` Маккарті 1960 року з двома контрольними трасами та власною точкою входу. Не входить до повного ядра. Змінювати лише в межах прямого дозволу власника. |
| `mccarthy-symbols.inc` | Спільні числові ідентичності звичайних Lisp-символів для повного ядра. |
| `startup.lisp` | Автоматично підключувані визначення бібліотечних функцій, зокрема `BITS`. |
| `linux/build.sh` | Збірка Linux-ядра через TinyCC. |
| `windows/build-tcc.sh` | Збірка Windows-ядра через TinyCC, Win64 ABI-перехідники та платформну прокладку. |
| `build.sh` | Окрема збірка автономного прикладу `mccarthy-eval.s`. |
| `build-kernel.sh` | Збірка й запуск повного ядра. |
| `README.md` | Опис можливостей, збірки та перевірок. |
| `AGENTS.md` | Обов'язкові правила внесення змін. |

Повне ядро компонують із `mccarthy-kernel.s` та `mccarthy-eval-runtime.s`. Автономна мінімальна реалізація `eval` у `mccarthy-eval.s` не дублюється в цьому компонуванні; її дві контрольні траси мають окрему точку входу.

## Межі відповідальності

- Машинний модуль надає пам'ять, комірки, читання, друк, запуск та платформні межі.
- Обчислювач реалізує Lisp-семантику й використовує машинні служби через явний ABI.
- `BITS` зберігає довільно довгі двійкові слова як точний текст. Десяткові числа поза цією формою залишаються звичайними числами.
- `linux/rt.c`, `windows/shim.c` та `windows/thunks.S` забезпечують лише системний ввід-вивід і ABI; семантика Lisp не переноситься в цей шар.
- TinyCC збирає код, але не визначає семантику мови.

## Перевірки

Кожен предметний каталог має власний сценарій `run.sh` та, за потреби, вхідні програми, еталони й опис походження.

- **Збірка:** `tests/tcc/`, `tests/windows-tcc/`, `tests/isa-baseline/`.
- **Читач і REPL:** `tests/repl/`, `tests/repl-diagnostics/`, `tests/reader-dotted-pairs/`, `tests/dim-bits/`, `tests/dim-domains/` (виконувані свідки DIM1–DIM3).
- **Історична Lisp-проєкція:** `tests/dim-4-projection/` перевіряє функції з `dim-4.lisp` і точне читання DIM через `BITS`.
- **Історичний обчислювач:** `tests/historical-core/`, `tests/historical-errata-1959/`, `tests/historical-facility-extensions/`, `tests/historical-reclamation/`.
- **Функції LISP 1.5:** `tests/lisp15-library-primitives/`, `tests/lisp15-library-functions/`, `tests/appendix-b-funarg/`, `tests/appendix-b-prog/`, `tests/appendix-b-proplists/`.
- **Можливості runtime:** `tests/array-feature/`, `tests/kernel-boundaries/`, `tests/eval-module/`.
- **Окремі свідки:** `tests/cml-bridge/`.

`tests/tcc/run.sh` збирає повне ядро двічі, перевіряє детермінізм і запускає сумісні набори. `tests/windows-tcc/run.sh` запускає підтримувані набори на готовому Windows-виконуваному файлі. `tests/closeout/run.sh` — окрема перевірка для фізичної машини; не оголошуй її виконаною на CI.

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
