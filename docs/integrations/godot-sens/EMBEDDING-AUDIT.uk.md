# Аудит вбудовування SENS runtime

Що саме дає публічна поверхня `crates/sens` і `crates/sens-embed` для
вбудовування в чужий рушій — і де її **недостатньо**.

База: `main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`

---

## 1. Дві поверхні, а не одна

| Поверхня | Що це | Коли брати |
|---|---|---|
| `crates/sens` (Rust API) | `Session`, `eval_program`, `parse`, ліміти, профілі | коли міст написаний на Rust |
| `crates/sens-embed` (C ABI v6) | вузька C-межа: сесія, eval, калбеки | коли міст на будь-якій іншій мові |

Для G1 обрано **C ABI**. Причина в розділі 5.

---

## 2. Публічний Rust API `crates/sens`

Знайдено в `crates/sens/src/lib.rs` (рядки вказані для точності):

| Елемент | Рядок | Призначення |
|---|---|---|
| `pub use parser::{parse, parse_exact_domain_source}` | 320 | розбір джерела |
| `pub fn eval_program(source, session)` | `eval/mod.rs:219` | розбір + обчислення |
| `pub fn eval_exact_domain_program(..)` | `eval/mod.rs:289` | обчислення з точною доменною перевіркою |
| `pub use environment::{.., Session}` | 280 | сесія |
| `pub use error::{Classification, ErrorKind, LanguageError}` | 281 | тип помилки |
| `pub struct EvalResult { value, output }` | `eval/mod.rs:151` | результат: значення + вивід |

### Конструктори сесії

- `Session::bare()` — лише кореневе середовище, без Core4. Для програм із
  готових доменних слів.
- `Session::root()` — повне кореневе середовище.

### Ліміти й профілі (публічні)

Усе це — методи `Session`, ланцюжком:

```
with_eval_step_budget(steps)
with_cons_limit(limit)
with_numeric_bit_limit(limit)
with_transcript_cap(limit) / with_transcript_byte_cap(limit)
with_fs_read_roots(roots) / with_fs_read_byte_limit(limit)
with_fs_write_roots(roots) / with_fs_write_byte_limit(limit)
with_process_allowlist(programs)
with_tcp_connect_allowlist(entries) / with_tcp_listen_allowlist(entries)
with_host_capability_allowlist(names)
activate_untrusted_runtime_limits()
```

Це багатий і придатний набір. Він і є причина, чому `sens-embed` виглядає
надто вузьким — див. розділ 5.

---

## 3. C ABI `sens-embed` v6

З `crates/sens-embed/include/sens_embed.h`:

```c
uint32_t sens_embed_abi_version(void);
SensEmbedSession *sens_embed_session_new(void);
int32_t sens_embed_bind_host_handle(session, utf8_surface, utf8_kind, uint64_t token);
int32_t sens_embed_register_nullary(session, utf8_surface, callback, context);
int32_t sens_embed_register_unary(session, utf8_surface, utf8_kind, callback, context);
char *sens_embed_eval(session, utf8_source);
int32_t sens_embed_eval_binary(session, source, &bytes, &len, &bit_len, &error);
void sens_embed_free_bits(bytes, len);
void sens_embed_free_string(value);
void sens_embed_session_free(session);
```

Калбеки:

```c
typedef int32_t (*SensEmbedNullaryFn)(void *context, uint32_t *out_result);
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);
enum { SENS_EMBED_NIL = 0u, SENS_EMBED_TRUE = 1u };
```

`crates/sens-embed/Cargo.toml` збирає `cdylib`, `staticlib` і `rlib`, тобто
**статичне лінкування в GDExtension підтримується** — це і є шлях G1.

---

## 4. Три факти, які визначають архітектуру

### 4.1. Сесія НЕ `Send`

`crates/sens/src/environment.rs:108`:

```rust
pub struct Environment(Rc<RefCell<Frame>>, (), Rc<RefCell<SessionState>>);
```

`Rc` і `RefCell` не є `Send`. Отже `Session` (і `SensEmbedSession` разом із
нею) мусить жити в **одному потоці**.

**Наслідок для Godot:** уся робота з Runtime — у головному потоці. Godot
викликає `_ready()`/`_process()` саме там, тому це сумісно, але переносити
сесію у фоновий потік **не можна**. Міст цього й не робить.

### 4.2. Сесія `sens-embed` вантажить ЛИШЕ ядро

`crates/sens-embed/src/lib.rs:50`:

```rust
fn new_session() -> Result<SensEmbedSession, String> {
    let mut session = Session { environment: Environment::root() };
    load_core_library(&mut session)...;
    Ok(SensEmbedSession { session })
}
```

`load_core_library` (lib.rs:769) зв'язує Core4 і доменні механізми. Він **не**
викликає `load_fs_library`, `load_process_library`, `load_tcp_library`.

**Наслідок:** скрипт `.sens` у грі **не має** доступу до файлів, процесів і
мережі — не тому, що заборонено політикою, а тому що ці поверхні просто не
зв'язані. Це fail-closed за побудовою.

Окремо: `is_host_capability_allowed` при `allowlist == None` повертає `true`
(`environment.rs:431`). Тобто заборона тут тримається на **відсутності
зв'язування**, а не на списку дозволів. Це важливо знати: якщо хтось колись
додасть `load_fs_library` у `new_session`, доступ відкриється мовчки.

### 4.3. Ресурсних лімітів у ABI немає

`Session` має `with_eval_step_budget` і `with_cons_limit`, але **C ABI їх не
виставляє**: `sens_embed_session_new()` не приймає параметрів.

**Наслідок для рушія:** програма `.sens` із нескінченною рекурсією
**повісить головний потік Godot**. Для гри це неприйнятно: один поганий
скрипт зупиняє кадр, і рушій не має способу це перервати.

Це найсерйозніша прогалина для G1, і вона не косметична.

---

## 5. Чому C ABI, а не Rust API

Спокуса взяти `crates/sens` напряму велика: там є ліміти, профілі, точні
помилки. Але:

1. `sens-embed` — **оголошена** межа вбудовування. Її існування і є рішенням
   «ось як вбудовувати SENS».
2. Прямий `rlib` дає мосту доступ до внутрішніх типів. Міст, який бачить
   `Environment` і `Frame`, рано чи пізно почне їх використовувати — і тоді
   семантика потроху перетече в міст. C ABI цього не дозволяє **структурно**.

Тому G1 бере C ABI, а прогалини закриваються **мінімальним розширенням ABI**,
а не обходом межі.

---

## 6. Мінімальна пропозиція розширення ABI

Не новий мовний примітив і не другий обчислювач — лише виставити те, що в
`Session` уже є.

### 6.1. Сесія з лімітами (пріоритет 1)

```c
/* Нова, адитивна. Стара sens_embed_session_new() лишається як є. */
SensEmbedSession *sens_embed_session_new_limited(
    uint64_t eval_step_budget,   /* 0 — без ліміту (поведінка v6) */
    uint64_t cons_limit);        /* 0 — без ліміту */
```

Реалізація — три рядки поверх наявних `with_eval_step_budget` /
`with_cons_limit`. Сумісність: стара функція поводиться точно як раніше,
тому це не ламає жодного наявного хоста.

**Навіщо саме це:** без бюджету кроків рушій не може гарантувати кадр.
Це вимога не зручності, а безпеки експлуатації.

### 6.2. Виклик із числовими аргументами (пріоритет 2, для G2)

Поточна unary-капабіліть приймає **один** handle і повертає лише NIL/TRUE.
Для `(перемістити гравець 10 20)` цього не досить.

Мінімальний варіант — не новий тип, а **фіксована арка** з чисел:

```c
typedef int32_t (*SensEmbedHandleTripleFn)(
    void *context, uint64_t token, int64_t a, int64_t b, uint32_t *out_result);

int32_t sens_embed_register_handle_triple(
    SensEmbedSession *session, const char *utf8_surface, const char *utf8_kind,
    SensEmbedHandleTripleFn callback, void *context);
```

Це покриває позицію, розмір, колір (три компоненти) без відкриття
довільних типів і без другого обчислювача.

**Статус:** пропозиція. Не реалізована. Потребує окремого рішення власника,
бо змінює публічний ABI `sens-embed`.

---

## 7. Чого аудит НЕ перевірив

- Реальне виконання `sens_embed_eval` — `NOT_VERIFIED` (немає Rust у пісочниці).
- Вартість `sens_embed_session_new` (завантаження Core4) — `NOT_VERIFIED`.
- Поведінка під навантаженням у кадрі — `NOT_VERIFIED`.
- Сумісність `libsens_embed.a`, зібраної rustc, із C++-компілятором
  GDExtension (ABI C++ ↔ Rust) — `NOT_VERIFIED`. Потребує реальної збірки.
