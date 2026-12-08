# Недорога базова огорожа unsafe-операцій · 09.12.2026

## Зміна

У коренях п'яти крейтів, що утворюють SENS runtime та його host/embedding межі, увімкнено:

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

Це compile-time правило. Воно не додає перевірок, metadata, алокацій, refcount, GC або інструкцій у production runtime. Тому runtime overhead цієї зміни — нуль за конструкцією; compile-time/CI вплив окремо не вимірювався.

## Чого lint НЕ доводить

- Не забороняє unsafe-код і не доводить коректність наявних unsafe-блоків.
- Не виключає use-after-free, out-of-bounds чи aliasing баги всередині невірно обґрунтованого unsafe-блоку.
- Не встановлює ownership/borrowing/lifetime семантику для програм SENS.
- Не змінює `Rc`, `RefCell`, Arena, GC, HostHandle, capability чи concurrency contracts.
- Не є формальним доказом memory safety.

## Перевірка

Це вузький compile-time hardening. Основний CI уже виконує `cargo check --locked --workspace`, тому lint застосовується до всіх п'яти крейтів у звичайній перевірці workspace. Pull request CI — остаточний доказ, що нове правило сумісне з усіма target configurations, які реально покриває цей workflow.

## Наступні дешеві кроки — окремими атомарними змінами

1. Увімкнути Clippy `undocumented_unsafe_blocks` після точкового аудиту та документування наявних unsafe-блоків.
2. Додати Miri-тести лише для конкретних безпечних Rust-шляхів, почавши з ітеративного `Value::Drop`.
3. Додати негативні host-resource lifecycle тести: повторне закриття, помилковий тип handle, використання після close.
4. Перевірити capability path boundary на symlink/TOCTOU окремими тестами, не оголошуючи наявну реалізацію захищеною від гонок без доказу.

Цей документ не змінює Contract 12.0, GC reachability contract, production runtime semantics або release criteria.
