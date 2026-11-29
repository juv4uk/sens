# sens-wasi

`sens-wasi` — окремий адаптер процесу для WASI. Той самий пакет збирається
як core-модуль WASI Preview 1 (`wasm32-wasip1`) і як Component Model-компонент
WASI Preview 2 (`wasm32-wasip2`). Він залежить лише від `sens`, а не від
`sens-wasm`, `wasm-bindgen`, `js-sys` чи `web-sys`.

Бібліотечний API надає `WasiSession::evaluate` і
`WasiSession::reset_session` для керування станом сесії в межах процесу.
Команда читає одну програму SENS зі стандартного вводу WASI та записує її
вивід і канонічне подання значення у стандартний вивід. Preview 1 лишається
сумісним процесним ABI. Preview 2 збирає команду у Component Model; Wasmtime
запускає CLI-компонент через `wasi:cli/run`. Окремого WIT API для вбудованих
викликів цей перший крок не вводить. Автономна команда не отримує годинник
за замовчуванням; для явного надання WASI монотонного годинника передай
`--grant-wasi-clock` після шляху до модуля.

Джерело монотонного часу вже належить наявній поверхні SENS
`монотонний-наносекунди` (D10); мілісекунди, минулий час і дедлайни є
похідними визначеннями SENS. `WasiSession::new` навмисно не надає годинник.
Вбудований хост може явно викликати `install_wasi_monotonic_clock` для
WASI-годинника або `install_clock` із контрольованим джерелом для
відтворюваних запусків. Автономна команда не встановлює сесії capability
годинника без прапорця; реальний годинник за своєю природою недетермінований.
Відкликання можливості
або скидання сесії її прибирає.

## Зібрати й запустити

Збирай Preview 1 модуль і передай йому одну програму через stdin:

```sh
./guix/run dev -- cargo build --locked --target wasm32-wasip1 -p sens-wasi
printf '(як-є ())\n' | wasmtime run target/wasm32-wasip1/debug/sens-wasi.wasm
```

Очікуваний вивід прикладу — `()`. За замовчуванням команда має стандартні
потоки WASI, але не надає SENS-сесії capability годинника. Запити часу тоді
завершуються відмовою механізму; час можна надати явним прапорцем
`--grant-wasi-clock`, якщо недетерміноване значення прийнятне.

Щоб надати годинник явно, передай прапорець після шляху до WASM:

```sh
printf '(монотонний-наносекунди)\n' | wasmtime run target/wasm32-wasip1/debug/sens-wasi.wasm --grant-wasi-clock
```

На release-артефактах `sens-wasi` для P1 і P2, зібраних із
`34752c3255c84a744108ab67dbbdbc19ca426e88`, запит часу без прапорця
завершився відмовою SENS `монотонний годинник недоступний: host capability
не надано` з кодом `1`; із `--grant-wasi-clock` обидва targets завершилися
успішно. Фактичне значення реального годинника недетерміноване й не є
очікуваним сталим результатом. Це підтверджує, що наявність WASI clock import
у модулі не означає автоматичного надання clock capability сесії SENS.

Приклад вбудованого Preview 1 запуску з фіксованим годинником не залежить від
годинника хоста:

```sh
./guix/run dev -- cargo build --locked --target wasm32-wasip1 -p sens-wasi --example controlled-clock
wasmtime run target/wasm32-wasip1/debug/examples/controlled-clock.wasm
```

Він друкує `1`: приклад передає SENS годинник зі значенням рівно
`1_000_000` наносекунд і виконує наявний закон перетворення у мілісекунди.

Той самий вбудований приклад збирається також як Preview 2-компонент:

```sh
./guix/run dev -- cargo build --locked --target wasm32-wasip2 -p sens-wasi --example controlled-clock
wasmtime run target/wasm32-wasip2/debug/examples/controlled-clock.wasm
```

`wasm32-wasip2` видає Component Model-компонент. Wasmtime запускає його
через експорт `wasi:cli/run`; приклад друкує те саме `1` для фіксованих
`1_000_000` наносекунд. Перший крок спирається на стандартні CLI streams і
не вводить власних WIT-інтерфейсів чи імпортів.

Для запуску SENS-свідка CONS у цьому компоненті:

```sh
./guix/run dev -- cargo build --locked --target wasm32-wasip2 -p sens-wasi
printf '(сполучити (як-є A) (як-є B))\n' | wasmtime run target/wasm32-wasip2/debug/sens-wasi.wasm
```

У Wasmtime `51.0.0` вивід — `(A . B)`, як у наявному SENS-свідку
`tests/semantic/core-d3-car-cdr-cons-law.lisp`. Цей вираз не читає годинник.
Для програми, якій потрібен годинник, передай `--grant-wasi-clock` після
шляху до компонента; без прапорця запит часу завершується відмовою механізму.

## Preview 1 CLI з Zig/T5M

Окремий `sens-trit` можна зібрати як Preview 1 CLI, щоб явно відкрити або
виконати наявний фізичний `.sens` файл. На відміну від `sens-wasi`, ця команда
читає файл із доступної WASI файлової системи; Wasmtime має надати корінь
каталогу через `--dir`. Фізичне читання та виконання `.sens` проходять через
Zig/T5M і SENS, без Rust-кодека як запасного шляху:

```sh
./guix/run dev -- cargo build --release --locked --target wasm32-wasip1 -p sens-cli --bin sens-trit --features zig-transport
mkdir -p /tmp/sens-wasi-witness
cp tests/semantic/core-d3-car-cdr-cons-law.sens tests/semantic/core-d3-car-cdr-cons-mutant.sens /tmp/sens-wasi-witness/
wasmtime run target/wasm32-wasip1/release/sens-trit.wasm backend
wasmtime run --dir /tmp/sens-wasi-witness::/witness -S cwd=/witness target/wasm32-wasip1/release/sens-trit.wasm eval /witness/core-d3-car-cdr-cons-law.sens
wasmtime run --dir /tmp/sens-wasi-witness::/witness -S cwd=/witness target/wasm32-wasip1/release/sens-trit.wasm eval /witness/core-d3-car-cdr-cons-mutant.sens
```

На Wasmtime `51.0.0` команда `backend` повідомляє `transport=zig codec=T5M
abi=2 semantic_authority=SENS`; позитивний свідок повертає `1`. Парний
`core-d3-car-cdr-cons-mutant.sens` завершується помилкою SENS evaluator, як і
належить відхиленому мутанту. WASI-збірка Zig не лінкує власний libc: `-lc`
вибирає в Zig 0.16 POSIX seed із недоступним у Preview 1 `env::getpid`;
натомість фінальне Rust WASI-лінкування надає libc для потрібних C ABI.
Файловий Zig-адаптер guard-reference лишається недоступним у WASI; тут файли
відкриває сам CLI через попередньо надану файлову систему.

Не відкривай весь checkout через `--dir .`: зібраний `sens-trit.wasm`
імпортує також файлові операції зі зміною стану, зокрема
`path_create_directory`, `path_link`, `path_rename`, `path_symlink`,
`path_unlink_file`, `path_remove_directory`, `fd_pwrite` та
`fd_filestat_set_size`. Імпорт означає, що модуль запитує цей host ABI, але
сам по собі не доводить, що конкретний виклик відбудеться. Звичайний
Wasmtime `--dir` надає файловий доступ до вказаного каталогу; тому приклад
вище відкриває лише тимчасову теку зі свідками як `/witness`, а не репозиторій.

Повний import inventory локального `sens-trit.wasm` Preview 1 можна повторно
переглянути так:

```sh
wasm-tools print target/wasm32-wasip1/release/sens-trit.wasm | grep -E '^[[:space:]]*\(import '
```

У перевіреному артефакті було 32 імпорти з `wasi_snapshot_preview1`:
`args_get`, `args_sizes_get`, `clock_res_get`, `clock_time_get`,
`environ_get`, `environ_sizes_get`, `fd_close`, `fd_fdstat_get`,
`fd_filestat_get`, `fd_filestat_set_size`, `fd_filestat_set_times`,
`fd_pread`, `fd_prestat_dir_name`, `fd_prestat_get`, `fd_pwrite`,
`fd_read`, `fd_readdir`, `fd_seek`, `fd_sync`, `fd_write`,
`path_create_directory`, `path_filestat_get`, `path_link`, `path_open`,
`path_readlink`, `path_remove_directory`, `path_rename`, `path_symlink`,
`path_unlink_file`, `poll_oneoff`, `proc_exit`, `random_get`. Це перелік
запитаного модулем ABI, не перелік доведених runtime-викликів.
На перевіреному source SHA `9e598b9f3d4991eab61832b576c90497ad859348`
оптимізований артефакт займав 4,247,244 байти проти 20,694,134 байтів у
debug-збірки; обидві збірки мали ті самі 32 імпорти. Це порівняння розміру
артефакту, не вимірювання швидкості або енергії. У Wasmtime `51.0.0`
release-збірка пройшла той самий позитивний свідок і відхилила мутант.

Імпорти фактично зібраного Preview 2-компонента, отримані через
`wasm-tools 1.263.0 component wit target/wasm32-wasip2/release/sens-wasi.wasm`:

- `wasi:io/{poll,error,streams}@0.2.12`
- `wasi:clocks/{monotonic-clock,wall-clock}@0.2.12`
- `wasi:cli/{stdout,stderr,stdin,environment,exit}@0.2.12`
- `wasi:cli/{terminal-input,terminal-output,terminal-stdin,terminal-stdout,terminal-stderr}@0.2.12`
- `wasi:random/insecure-seed@0.2.12`

Компонент експортує `wasi:cli/run@0.2.0`. Отже це не лише stdin/stdout:
WASI-хост має зв'язати весь перелік імпортованих інтерфейсів. У цьому
артефакті немає filesystem імпортів або власного SENS WIT-інтерфейсу.

Для окремого Preview 1 stdin/stdout адаптера `sens-wasi` import section можна
переглянути так:

```sh
wasm-tools print target/wasm32-wasip1/release/sens-wasi.wasm | grep -E '^[[:space:]]*\(import '
```

У release-артефакті, зібраному з `c2bd673b618ef7115c6e6cff7b4f65de7f76e919`,
було 9 імпортів `wasi_snapshot_preview1`: `args_get`, `args_sizes_get`,
`clock_time_get`, `environ_get`, `environ_sizes_get`, `fd_read`, `fd_write`,
`proc_exit`, `random_get`. P1-артефакт не має файлових імпортів. У тому самому
Wasmtime `51.0.0` запуску P1 та P2 адаптери отримали
`(сполучити (як-є A) (як-є B))` через stdin і вивели `(A . B)`. Це runtime
smoke для двох різних targets, не окреме доведення мовного закону чи пари
закон/мутант.

Довідка, звірена 2026-11-29: [Rust `wasm32-wasip2` target](https://doc.rust-lang.org/stable/rustc/platform-support/wasm32-wasip2.html)
визначає компонентний вихід; [Wasmtime CLI](https://docs.wasmtime.dev/cli-options.html#run)
запускає CLI-компоненти через `wasi:cli/run`.
