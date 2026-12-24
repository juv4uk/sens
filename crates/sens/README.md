# SENS core · Ядро SENS · SENS-Kern

> **A small language that grows itself. · Маленька мова, що вирощує себе. · Eine kleine Sprache, die sich selbst wachsen lässt.**

An independent, capability-free Rust library for **SENS**. It provides the Rust implementation of the language runtime without a host-application dependency.

Незалежна Rust-бібліотека без доступу до системних можливостей для **SENS**. Вона надає реалізацію мовного середовища виконання без залежності від хост-застосунку.

Eine unabhängige Rust-Bibliothek ohne Host-Fähigkeiten für **SENS**. Sie stellt die Rust-Implementierung der Laufzeit ohne Abhängigkeit von einer Host-Anwendung bereit.

Human-readable language projections use `.lisp`; encoded SENS streams use `.sens`. · Людські мовні проекції мають розширення `.lisp`, закодовані потоки SENS — `.sens`. · Menschenlesbare Sprachprojektionen verwenden `.lisp`, kodierte SENS-Ströme `.sens`.

## Contract · Контракт · Vertrag

- `quote`, `atom`, `eq`, `car`, `cdr`, `cons`, `cond`
- UTF-8 symbols, comments, strings, numbers, lists, and `(quote ...)` syntax
- UTF-8-символи, коментарі, рядки, числа, списки та синтаксис `(quote ...)`
- UTF-8-Symbole, Kommentare, Zeichenketten, Zahlen, Listen und `(quote ...)`-Syntax
- structured errors with source spans · структуровані помилки з діапазонами коду · strukturierte Fehler mit Quellbereichen
- no Tauri, filesystem, network, or UI dependency · без залежності від Tauri, файлів, мережі чи UI · keine Abhängigkeit von Tauri, Dateisystem, Netzwerk oder UI

Rust contains the minimal semantic machinery, including lexical `lambda`. Derived forms and library functions will be bootstrapped in the language itself.

Rust містить мінімальну семантичну механіку, включно з лексичною `lambda`. Похідні форми та бібліотечні функції розгортатимуться самою мовою.

Rust enthält die minimale semantische Mechanik einschließlich lexikalischem `lambda`. Abgeleitete Formen und Bibliotheksfunktionen werden in der Sprache selbst gebootstrappt.

## Експериментальний WebAssembly backend

`sens-wasm-compiler <програма.sens> <модуль.wat>` бере **фізичну двійкову** програму
T5M: Zig відновлює точні слова, SENS читає їхні домени й D2-структуру, а
компілятор будує WebAssembly Core module без Unicode-проєкції на цьому шляху.
Для наявних дослідних `.lisp` свідків збережено окремий вхід
`sens-wasm-compiler <проєкція.lisp> <модуль.wat>`; це конвертація людиночитаного
джерела, не канонічна тотожність SENS.

Початковий зріз приймає D3 `QUOTE`, `CONS`, `CAR`, `CDR`, `ATOM`, `EQ`,
`COND`, D1-значення та quoted-D7 текст/структури. Невідомі форми
відхиляються під час компіляції. Модуль виконує операції сам, без Rust
evaluator import; він експортує `sens_result` та `_start`.

Це **не** браузерний `sens-wasm` binding і поки що **не** повний WASI порт.
Target першого зрізу — Core WebAssembly module з ABI WASI Preview 1. Він має
один імпорт `wasi_snapshot_preview1.proc_exit`, потрібний лише для передачі
D1:так/ні як exit status `0`/`1`; filesystem, clock, stdin і stdout не
імпортуються. Preview 2 додавав би Component Model/WIT межу, непотрібну для
цього чистого обчислення; браузерний WASM залишається окремим шляхом.
Для бінарного маршруту збирай CLI з типовим Zig transport feature. Згенерований
`_start` передає D1:так як exit status `0`:

```sh
cargo run --locked -p sens-cli --bin sens-wasm-compiler -- \
  tests/semantic/core-d3-car-cdr-cons-law.sens /tmp/sens-binary-law.wat
wasmtime run /tmp/sens-binary-law.wat
echo $?

cargo run --locked -p sens-cli --bin sens-wasm-compiler -- \
  tests/semantic/core-d3-car-cdr-cons-mutant.sens /tmp/sens-binary-mutant.wat
wasmtime run /tmp/sens-binary-mutant.wat
```

Для цього негативного свідка компілятор читає фізичний `.sens` так само, як
закон; під час запуску Wasmtime має відхилити мутант trap-ом на гілці з
невикличним виразом. Це механічна відмова backend-а, а не окреме D1-значення.
У локальному Windows-запуску з Wasmtime 51.0.0 фізичний закон завершився зі
статусом `0`, а мутант зупинився на trap зі статусом `3`.

Той самий CLI можна зібрати як WASI Preview 1: у цьому запуску всередині
WASM працюють і читання `.sens`, і Zig/T5M-декодер. Wasmtime відкриває лише
каталоги зі свідками та вихідними WAT-файлами:

```sh
./guix/run dev -- cargo build --locked --target wasm32-wasip1 \
  -p sens-cli --bin sens-wasm-compiler --features zig-transport
mkdir -p /tmp/sens-wasm-witness /tmp/sens-wasm-output
cp tests/semantic/core-d3-car-cdr-cons-law.sens \
  tests/semantic/core-d3-car-cdr-cons-mutant.sens /tmp/sens-wasm-witness/
wasmtime run \
  --dir /tmp/sens-wasm-witness::/witness \
  --dir /tmp/sens-wasm-output::/out \
  target/wasm32-wasip1/debug/sens-wasm-compiler.wasm \
  /witness/core-d3-car-cdr-cons-law.sens /out/law.wat
wasmtime run /tmp/sens-wasm-output/law.wat
wasmtime run \
  --dir /tmp/sens-wasm-witness::/witness \
  --dir /tmp/sens-wasm-output::/out \
  target/wasm32-wasip1/debug/sens-wasm-compiler.wasm \
  /witness/core-d3-car-cdr-cons-mutant.sens /out/mutant.wat
wasmtime run /tmp/sens-wasm-output/mutant.wat
```

Обидва запуски `sens-wasm-compiler.wasm` мають успішно створити модулі. Виконання
`law.wat` повертає статус `0`; `mutant.wat` trap-иться з ненульовим статусом.
Число для trap залежить від хоста: з Wasmtime 51.0.0 тут спостерігали `3` на
Windows і `134` на Linux x86-64. Це WASI CLI з явно наданими файловими
каталогами, не браузерний binding і не автономний модуль без WASI.

Людиночитаний `.lisp` маршрут лишається явною проєкційною перевіркою:

```sh
cargo run --locked -p sens-cli --no-default-features --bin sens-wasm-compiler -- \
  tests/semantic/d3-first-of-singleton-law.lisp /tmp/sens-projection-law.wat
wasmtime run /tmp/sens-projection-law.wat
echo $?
```

Окремий експорт `sens_result` повертає D1-проєкцію `1`/`0`; `_start` лише
адаптує її до звичайного процесного статусу `0`/`1`. Це host-проєкція для
smoke-запуску, не нове правило SENS. Негативна пара лишається D1:ні, тому
WASI-процес завершується статусом `1`:

```sh
cargo run --locked -p sens-cli --no-default-features --bin sens-wasm-compiler -- \
  tests/semantic/d3-first-of-singleton-mutant.lisp /tmp/sens-mutant.wat
wasmtime run /tmp/sens-mutant.wat
echo $?
```

Перевірено на Wasmtime 51.0.0: `d3-first-of-singleton-law` завершується зі
статусом `0`, його мутант — зі статусом `1`. Два додаткові D7 uk-свідки
(`d3-ukr-nonatomic-nested-tail-law` і `d3-ukr-second-via-cdr-car-law`)
завершилися зі статусом `0`; їхній фізичний `.sens` маршрут через `sens-trit`
повернув `1`. Окремий експорт `sens_result` зберігає спостереження D1 як
`1`/`0`. Це підтверджує лише ці наявні свідки у вузькому зрізі, не загальну
parity мови чи підтримку всіх доменів SENS.

Внутрішні i32 теги та адреси heap — лише backend representation. Це не
доменні коди й не нова SENS семантика. У фізичному маршруті quoted-D7 текст
береться з точних D7-комірок у двійковому `.sens`; для проєкційного `.lisp`
входу quoted ASCII-клітинки кодуються ASCII identity-проєкцією D7, а
не-ASCII написання мають належати українській D7-проєкції. Це лише межа
перетворення джерела, не текстова машинна тотожність і не викличність.
Змішане написання без єдиної вибраної проєкції відхиляється, без fallback.
Фізичний декодер наявної `core-d3-car-cdr-cons` пари показує `a` та `b` як
D7-слова `1100001` і `1100010`. Операційний зріз обмежений однією сторінкою
Wasm-пам'яті й наведеними D3-формами; інші домени, числа, closures, ріст
пам'яті та додаткові WASI imports не реалізовані.

## Test · Тестування · Test

```sh
cargo test -p sens
```

The crate is versioned with the SENS workspace. The language contract is maintained in [`language-contract.lisp`](../../language-contract.lisp).

Версія крейта керується разом із робочим простором SENS. Контракт мови ведеться у [`language-contract.lisp`](../../language-contract.lisp).

Die Version des Crates wird gemeinsam mit dem SENS-Workspace verwaltet. Der Sprachvertrag liegt in [`language-contract.lisp`](../../language-contract.lisp).
