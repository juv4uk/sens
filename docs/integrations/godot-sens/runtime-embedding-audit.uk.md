# SENS Runtime Embedding — аудит публічної межі

**Потік:** B · [#6658](https://github.com/juv4uk/sens/issues/6658)
**База:** `main` @ `d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`
**Статус:** аудит. Це не реалізація й не доказ виконання.

---

## 1. Що вже є публічно

Уся поверхня нижче — з `crates/sens/src/lib.rs`, тобто доступна ззовні крейта без
звертання до приватних модулів.

### 1.1 Життєвий цикл сесії

| Елемент | Місце | Примітка |
| :--- | :--- | :--- |
| `Session { pub environment: Environment }` | `environment.rs:1035` | рівно одне публічне поле |
| `Session::bare() -> Session` | `environment.rs:1048` | `Environment::root()` — **без обмежень** |
| `load_core_library(&mut Session)` | `lib.rs:769` | вантажить ядро мови з T5M-образу |
| `load_fs_library(&mut Session)` | `lib.rs:1073` | текст файлів; **потребує** `load_core_library` першим |

### 1.2 Розбір і виконання

| Функція | Сигнатура |
| :--- | :--- |
| `parse` | `&str -> Result<Vec<Expr>, LanguageError>` |
| `parse_exact_domain_source` | те саме, з точним доменом |
| `eval_program` | `(&str, &mut Session) -> Result<EvalResult, LanguageError>` |
| `eval_exact_domain_program` | те саме, точнодоменний шлях |
| `eval_parsed_expressions` | `(&[Expr], &mut Session) -> Result<EvalResult, LanguageError>` |

`EvalResult { value: Value, output: Vec<String> }` (`eval/mod.rs:151`).

### 1.3 Помилки

`LanguageError { kind: ErrorKind, message: String, span: Span }` (`error.rs:112`),
реалізує `Display` і `std::error::Error`.

Варіанти `ErrorKind` (`error.rs:5`): `Parse`, `UnknownSymbol`, `Arity`, `Type`,
`InvalidForm`, `UnsatisfiedConditional`, `MechanismUnavailable`, `OutOfMemory`
(+ варіант для числового переповнення).

**Це достатньо для мапінгу в діагностику Godot:** `kind` дає категорію,
`message` — текст, `span` — зсуви в джерелі.

### 1.4 Обмеження ресурсів (усе публічне)

`Environment` має явні `with_*`: `with_cons_limit`, `with_numeric_bit_limit`,
`with_eval_step_budget`, `with_transcript_cap`, `with_transcript_byte_cap`,
`with_fs_read_byte_limit`, `with_tcp_connect_allowlist`,
`with_process_allowlist`, `with_host_capability_allowlist`.
Профіль `untrusted_tcp(processes)` ставить п'ять меж одразу.

### 1.5 ДВА реєстри здатностей — і це головне відкриття аудиту

У крейті **дві** незалежні системи здатностей. Вони не еквівалентні, і вибір між
ними визначає архітектуру моста.

| | Реєстр за **іменем** | Реєстр за **тотожністю** |
| :--- | :--- | :--- |
| Сховище | `BTreeMap<String, HostHandler>` (`capabilities.rs:62`) | `HashMap<CoreDomainIdentity, SensHostFn>` (`:67`) |
| Реєстрація | `register_capability(name, handler)` | `register_sens_capability(identity, handler)` |
| Обробник | `HostHandler::Raw` або `Evaluated { arity, .. }` | `fn(CoreDomainIdentity, &[Value], &Environment, Span) -> Result<Value, LanguageError>` |
| **Гейт політики** | **за іменем** — `is_host_capability_allowed(name)` | **усе-або-нічого** — `are_exact_host_capabilities_allowed()` (bool) |
| Помилка при відмові | `MechanismUnavailable`: «host capability forbidden by session policy: {name}» | `MechanismUnavailable`: «exact host capability forbidden by session policy: {sens}» |

**Гейт підтверджено в джерелі** (`capabilities.rs:164`):

```rust
CapabilityLookup::Present(_) if !environment.is_host_capability_allowed(name) => {
    Some(Err(LanguageError::new(
        ErrorKind::MechanismUnavailable,
        format!("host capability forbidden by session policy: {name}"),
        span,
    )))
}
```

**Наслідок для моста:** Godot-здатності треба реєструвати в **іменовому**
реєстрі, бо лише він дає те, що вимагає G1:

- явний список дозволених імен через `with_host_capability_allowlist`;
- відмову недозволеного — **справжньою помилкою SENS** з `span`, а не помилкою
  моста.

Реєстр за тотожністю призначений для іншого: прив'язати механізм до **вже
наявної** точної функції SENS, не створюючи нової семантики.

**Уточнення (перевірено в джерелі, `capabilities.rs:229`):** гейт реєстру за
тотожністю — це **один булів** `are_exact_host_capabilities_allowed()`, тобто
«усе або нічого», а не перевірка за іменем. Для ігрового рушія, де треба
дозволити рівно одну здатність із багатьох, це непридатний інструмент.

### 1.6 Що повертає `installed_capabilities()`

`installed_capabilities() -> Vec<String>` (`capabilities.rs:149`) повертає
`registry().keys()` — тобто **зареєстровані імена**, а не **використані**
програмою.

**Це підтверджує пункт 3.1:** публічного способу дізнатися, які здатності
програма **викликала**, немає.

---

## 2. Три обмеження, які визначають архітектуру моста

### 2.1 `SensHostFn` — це покажчик на функцію, не замикання

```rust
fn(CoreDomainIdentity, &[Value], &Environment, Span) -> Result<Value, LanguageError>
```

**Замикання не приймається.** Обробник **не може захопити** ні `Node`, ні
`SceneTree`, ні будь-який стан сесії Godot.

**Наслідок для моста:** щоб дістатися до стану Godot, обробник мусить іти через
**бічний канал** — thread-local, `static`-слот або непрозорий handle всередині
`Value`. Це не зручність, це вимога, і її треба спроєктувати явно
(див. потік C, [#6659](https://github.com/juv4uk/sens/issues/6659)).

### 2.2 `Value` і `Environment` — не `Send`

Підтверджено негативними тестами, які **мусять** не компілюватися:
`research/safety-lab-2026-12-09/rust/sens-value-not-send.rs` і
`sens-environment-not-send.rs`.

**Наслідок для моста:** сесія SENS живе в **одному** потоці. Godot кличе
`_process` у головному потоці, тож сесія мусить жити там само. Виконувати SENS у
робочому потоці й повертати `Value` — неможливо без зміни SENS.

### 2.3 `Session::bare()` відкритий за замовчуванням

`Environment::root()` не має жодної межі: мережа, процеси й файли дозволені.

**Наслідок для моста:** ігрова сесія **не має** будуватися на `bare()`. Потрібен
профіль із явними межами й явним списком здатностей. Інакше SENS-скрипт у грі
отримує доступ до процесів і мережі хоста.

---

## 3. Чого бракує для повноцінного вбудовування

| # | Чого немає | Чому потрібно | Статус |
| :--- | :--- | :--- | :--- |
| 1 | Публічного способу дізнатися, які здатності програма **викликала** | щоб показати гравцеві/розробнику, що скрипт торкався | **підтверджено відсутнім**: `installed_capabilities()` дає зареєстровані імена, не використані |
| 2 | Обробника, що захоплює стан | міст до Godot без бічного каналу | **підтверджено відсутнім** |
| 3 | Виконання на не-головному потоці | фонова логіка, завантаження | **підтверджено неможливим** |
| 4 | Перезапуску/скидання сесії без перестворення | гаряче перезавантаження скрипта в редакторі | `NOT_VERIFIED` |
| 5 | Публічного `Environment::with_*` для «дозволених здатностей за іменем» | декларація можливостей у скрипті | частково: `with_host_capability_allowlist` |

**Пункт 2 — головний.** Він визначає форму всього моста.

---

## 4. Що це означає для G1

Вертикальний зріз G1 вимагає: `.sens` виконується SENS runtime і через **одну**
явно дозволену здатність змінює властивість вузла Godot.

**Мінімальний шлях, який не порушує жодного з трьох обмежень:**

1. Сесія створюється на головному потоці Godot.
2. Профіль — не `bare()`, а явний: `with_host_capability_allowlist(["godot/node/set-property"])`
   плюс межі ресурсів.
3. `register_sens_capability(D<N>:<bits>, handler)` реєструє **плоску** функцію,
   яка дістає вузол через thread-local handle-таблицю.
4. Скрипт `.sens` викликає рівно цю одну поверхню.
5. Результат повертається як `EvalResult`, помилки — як `LanguageError` зі `span`.

**Ніщо з цього не потребує нових мовних примітивів.** Усі п'ять кроків — наявний
публічний API.

---

## 5. NOT_VERIFIED

Усе нижче **не перевірено прогоном** і не може вважатися фактом:

- що `load_core_library` не має прихованої залежності від робочої директорії;
- що сесію можна перестворити дешево (для гарячого перезавантаження);
- що реєстру за тотожністю достатньо для вибіркових дозволів: його гейт —
  єдиний булів, не перелік імен.

**Жоден із цих пунктів не можна переносити в `PASS` без прогону.**

---

## 6. Висновок

**Публічної поверхні SENS достатньо для вбудовування.** Не потрібно ні
другого інтерпретатора, ні змін у семантиці.

**Два обмеження — `fn`-покажчик і відсутність `Send` — не дефекти, а межі, які
треба поважати.** Міст проєктується навколо них, а не всупереч їм.

**Одна вимога безпеки:** ігрова сесія не будується на `Session::bare()`.
