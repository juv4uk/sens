# G0 · Аудит embedding-поверхні SENS для Godot

*10 грудня 2026 р. · знімок `main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`*

Це результат аудиту, а не пропозиція архітектури. Кожне твердження має шлях і
рядок у коді. Те, що не перевірено виконанням, позначено `NOT_VERIFIED`.

## 1. Головний висновок

**Міст до Godot не повинен звертатися до Rust-API крейта `sens` напряму.**
У репозиторії вже є готова межа вбудовування — крейт `sens-embed` із власним
**C ABI**, і вона дає рівно те, чого Godot потребує:

| Потреба моста | Що дає `sens-embed` |
| :--- | :--- |
| Окрема сесія на кожен скрипт | `sens_embed_session_new()` → непрозорий `*mut SensEmbedSession` |
| Своя capability на кожну сесію | `sens_embed_register_nullary/unary(session, …)` |
| Контекст екземпляра (який Node) | параметр `context: *mut c_void` |
| SENS не бачить сирих вказівників | `sens_embed_bind_host_handle(session, surface, kind, token: u64)` |
| Виклик з C/C++/Rust/Zig | `extern "C"`, `cdylib`/`staticlib` |
| Той самий потік | «Calls using one session must remain on its owning host thread» |

Це відповідає вимозі місії: **інтерфейс може бути будь-якою мовою, семантика
лишається SENS**. `sens-embed` не містить другого інтерпретатора — його
документація це прямо фіксує:

> «This crate is deliberately a transport boundary only. Parsing, bootstrap,
> evaluation, output, error rendering, and session state all come from `sens`;
> no second evaluator lives here.»
> — `crates/sens-embed/src/lib.rs:1-5`

## 2. Точна C ABI-поверхня

| Функція | Рядок | Призначення |
| :--- | ---: | :--- |
| `sens_embed_abi_version() -> u32` | `lib.rs:173` | версія контракту, `SENS_EMBED_ABI_VERSION = 6` (`lib.rs:22`) |
| `sens_embed_session_new() -> *mut SensEmbedSession` | `lib.rs:313` | нова сесія з `load_core_library` |
| `sens_embed_eval(session, source) -> *mut c_char` | `lib.rs:332` | виконати UTF-8 джерело |
| `sens_embed_free_string(ptr)` | `lib.rs:357` | звільнити результат |
| `sens_embed_session_free(session)` | `lib.rs:371` | звільнити сесію |
| `sens_embed_bind_host_handle(session, surface, kind, token)` | `lib.rs:186` | прив'язати назву до непрозорого handle |
| `sens_embed_register_nullary(session, surface, callback, context)` | `lib.rs:225` | capability з 0 аргументів |
| `sens_embed_register_unary(session, surface, kind, callback, context)` | `lib.rs:269` | capability з 1 handle-аргументом |
| `sens_embed_eval_binary(...)` | `lib.rs:424` | виконання фізичної T5M-програми |
| `sens_embed_free_bits(bytes, len)` | `lib.rs:505` | звільнити буфер бітів |

Типи колбеків:

```c
typedef int32_t (*SensEmbedNullaryFn)(void *context, uint32_t *out_result);
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);
```

## 3. Три обмеження, які визначають дизайн моста

### 3.1 Оцінка повертає рядок, а не структурований статус

`sens_embed_eval` повертає `output + "\n" + value.to_string()`, а на помилку —
`format!("error: {}", error.render(source))` (`lib.rs:58-77`).

Отже **міст не має структурного способу відрізнити успіх від помилки**, крім
перевірки префікса `"error: "`. Це крихко: програма, що легітимно друкує
рядок, який починається з `error: `, буде прочитана як збій.

**Пропозиція мінімального розширення** (не входить у цей PR):

```c
int32_t sens_embed_eval_status(
    SensEmbedSession *session,
    const char *source,
    int32_t *out_kind,      /* 0 = ok, інакше ErrorKind */
    char **out_text);       /* caller-owned, звільняти sens_embed_free_string */
```

Доти міст зобов'язаний використовувати префікс і **позначати це як
`BOOTSTRAP / TEMPORARY_INTEROP`**.

### 3.2 Capability може повернути лише nil або true

`invoke_nullary` приймає `SENS_EMBED_NIL = 0` або `SENS_EMBED_TRUE = 1`
(`lib.rs:27-29`, перевірка `lib.rs:107-118`). Будь-який інший тег — помилка
`InvalidForm`.

Для G1 цього **достатньо**: дія виконується як побічний ефект, а `true`
підтверджує її. Для G2 (читання позиції, ввід, фізичні запити) потрібні
числа й рядки — це окреме розширення простору результатів.

### 3.3 Сесія не є `Send` і не є `Sync`

```rust
pub struct Environment(Rc<RefCell<Frame>>, (), Rc<RefCell<SessionState>>);
```
— `crates/sens/src/environment.rs:108`

`Rc` і `RefCell` не реалізують `Send`/`Sync`. Документація `sens-embed`
повторює це вимогою: «Calls using one session must remain on its owning host
thread» (`lib.rs:182`, `:327`, `:261`).

**Наслідок для Godot:** усі виклики SENS мусять відбуватися в головному потоці
рушія. Міст не має права викликати `sens_embed_eval` з `WorkerThreadPool`,
з `_process` іншого потоку або з сигнального колбека, що прийшов з іншого
потока. Це треба перевіряти явно (`Thread::get_caller_id() == main_thread_id`).

## 4. Чому не Rust-API напряму

`HostFn` — це **простий вказівник на функцію без контексту**:

```rust
pub type HostFn = fn(&[Expr], &Environment, Span) -> Result<Value, LanguageError>;
```
— `crates/sens/src/eval/capabilities.rs:24`

`fn`-вказівник не може захопити `*mut Node`. А `register_capability` пише в
**глобальний** реєстр процесу (`capabilities.rs:75-80`), тобто набір
capabilities спільний для всіх сесій.

`sens-embed` обходить обидва обмеження: реєструє capability **на сесію** через
`environment.define(surface, Value::host_function(Rc::new(closure)))`
(`lib.rs:246-250`) і передає `context` у колбек.

**Це і є причина вибрати C ABI.**

## 5. Що це означає для G0/G1

| Питання G0 | Відповідь | Статус |
| :--- | :--- | :--- |
| Публічний entrypoint для вбудови | `sens-embed` C ABI v6 | **VERIFIED** (код) |
| Чи є контекст екземпляра | так, `*mut c_void` | **VERIFIED** (код) |
| Чи можна per-session capabilities | так | **VERIFIED** (код) |
| Чи безпечні сирі вказівники | ні, лише `u64` token + перевірка `kind` | **VERIFIED** (код) |
| Структурований статус оцінки | **немає** | **GAP** |
| Повернення чисел/рядків з capability | **немає** | **GAP** (для G2) |
| Багатопотоковість | заборонена, головний потік | **VERIFIED** (код) |
| Компіляція й завантаження в Godot | не перевірено | **NOT_VERIFIED** |
| Версія Godot і binding | не підтверджено цим аудитом | **NOT_VERIFIED** |

## 6. Чого цей аудит НЕ доводить

- Що `sens-embed` збирається в цьому середовищі — **Rust-тулчейну немає**
  (`cargo`, `rustc` відсутні).
- Що Godot завантажує GDExtension із цим ABI — **Godot у середовищі немає**.
- Що `.sens` виконується всередині Godot — жодного прогону не було.
- Версію Godot, `api-4-x` і наявність `ScriptLanguageExtension` у
  godot-rust — це окреме дослідження (Агент A), не цей документ.

Усе перелічене вище — `NOT_VERIFIED`, і жодне з цього не можна подавати як
працюючу інтеграцію.
