# Недорога базова огорожа unsafe-операцій · 09.12.2026

## Зміна

У коренях п'яти крейтів SENS runtime та host/embedding меж увімкнено:

```rust
#![deny(unsafe_op_in_unsafe_fn)]
```

Охоплені крейти:

- `sens` — ядро evaluator/runtime;
- `sens-host` — файлові, процесні та мережеві capabilities;
- `sens-cli` — CLI та REPL;
- `sens-embed` — C ABI embedding boundary;
- `sens-wasm` — WASM boundary.

## Яку гарантію додає lint

Rust-компілятор вимагає, щоб кожна unsafe-операція всередині `unsafe fn` була локально позначена окремим `unsafe { ... }` блоком. Сам факт, що функція оголошена `unsafe`, більше не робить усі її операції неявно unsafe.

Це compile-time правило. Воно не додає runtime-перевірок, metadata, алокацій, refcount, GC або інструкцій у production runtime. Runtime overhead цієї зміни — нуль за конструкцією; compile-time/CI вплив не вимірювався.

## Чого lint НЕ доводить

- Не забороняє unsafe-код і не доводить коректність наявних unsafe-блоків.
- Не виключає use-after-free, out-of-bounds чи aliasing баги всередині невірно обґрунтованого unsafe-блоку.
- Не встановлює ownership/borrowing/lifetime семантику для програм SENS.
- Не змінює `Rc`, `RefCell`, Arena, GC, HostHandle, capability чи concurrency contracts.
- Не є формальним доказом memory safety.

## Перевірка

Звичайний центральний CI виконує `cargo check --locked --workspace`, який компілює ці workspace members. Саме PR CI на новому head SHA має засвідчити сумісність lint із усіма target configurations, які реально покриває workflow.

## Наступні дешеві кроки — окремими атомарними змінами

1. Увімкнути Clippy `undocumented_unsafe_blocks` після точкового аудиту та документування наявних unsafe-блоків.
2. Додати Miri-тести для конкретних Rust-шляхів, починаючи з ітеративного `Value::Drop`.
3. Додати негативні host-resource lifecycle тести: повторне закриття, помилковий тип handle, використання після close.
4. Перевірити capability path boundary на symlink/TOCTOU окремими тестами, не оголошуючи наявну реалізацію захищеною від гонок без доказу.

Цей документ не змінює Contract 12.0, GC reachability contract, production runtime semantics або release criteria.
