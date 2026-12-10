# SENS × Godot — G1 вертикальний прототип

Ігрова логіка зберігається у справжніх програмах SENS (`.sens`) і виконується
справжнім SENS runtime. Godot лишається рушієм; SENS лишає мовою.

База: `main@d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`
Issue: [#6655](https://github.com/juv4uk/sens/issues/6655) ·
Draft: [#6656](https://github.com/juv4uk/sens/pull/6656)

---

## Статус — читати першим

| Частина | Статус | Чим доведено |
|---|---|---|
| Контракт капабіліті | **PASS** | 15 перевірок, скомпільовано й виконано |
| Згода моста з ABI v6 | **PASS** | компіляція + негативний контроль |
| Обгортка runtime | **скомпільовано** | `zig c++ -c` |
| Свідок parity | **скомпільовано** | `zig c++ -c` |
| Збірка під Godot | `NOT_VERIFIED` | немає `scons`/`godot` у пісочниці |
| Виконання `.sens` у Godot | `NOT_VERIFIED` | немає Godot |
| Виконання `.sens` поза Godot | `NOT_VERIFIED` | немає `cargo` для `libsens_embed` |

**Це прототип, а не готовий продукт.** Те, що компілюється, доводить згоду з
контрактом. Воно **не** доводить, що SENS виконав програму в рушії.

Причина обмеження: у пісочниці недоступні `cargo`, `rustc`, `godot`, `scons`,
а домени `static.rust-lang.org` і `godotengine.org` не в allowlist.

---

## Що тут є

```
integrations/godot-sens/
├── src/
│   ├── capability_contract.h/.cpp   межа SENS↔Godot, БЕЗ Godot
│   ├── sens_runtime.h/.cpp          обгортка sens-embed, БЕЗ Godot
│   ├── sens_node.h/.cpp             вузол Godot, який виконує .sens
│   └── register_types.cpp           точка входу GDExtension
├── harness/
│   ├── capability_contract_test.cpp тест межі (виконується тут)
│   ├── abi_contract_test.c          згода з sens_embed.h (компілюється тут)
│   └── parity_harness.cpp           та сама .sens поза Godot
├── demo/
│   ├── player.sens                  справжня програма SENS
│   ├── forbidden.sens               негативний свідок: неоголошена поверхня
│   ├── undeclared_kind.sens         негативний свідок: чужий тип handle
│   ├── project.godot, main.tscn
│   └── sens_godot.gdextension
└── SConstruct
```

---

## Програма SENS

`demo/player.sens` — звичайний SENS. Він не містить GDScript і не кличе
Godot API:

```lisp
(визначити вище-межі?
  (функція (рівень)
    (тотожне? рівень (як-є високий))))

(визначити стан-гри (як-є високий))

(за-умовою
  ((вище-межі? стан-гри) (підсвітити гравець))
  (так (погасити гравець)))
```

Що вирішує **саме SENS**: чи виконувати дію, яку саме, у якому порядку.
Міст не має власної логіки вибору — він виконує оголошену дію над
прив'язаним вузлом.

Усі використані поверхні (`визначити`, `функція`, `тотожне?`, `як-є`,
`за-умовою`) є в ратифікованих таблицях D3–D4. `підсвітити` і `погасити` —
не мовні примітиви, а host-капабіліті з `capability_contract.h`.

---

## Контракт капабіліті

Єдине джерело дозволених дій — `src/capability_contract.h`:

```cpp
inline constexpr DeclaredCapability kDeclaredCapabilities[] = {
    {"підсвітити", "вузол", kActionHighlight},
    {"погасити",   "вузол", kActionClear},
};
```

Правило відмови, в порядку перевірок:

1. поверхні немає в переліку → `kUnknownSurface`, до цілі не доходимо взагалі;
2. дія не оголошена → `kUnknownAction`;
3. handle не відповідає живій цілі → `kTargetMissing`;
4. інакше → `kApplied`.

Поверхні **не** виводяться з назв Godot API. `SensNode` не експортує
`set_modulate`, `queue_free` чи будь-що інше — лише ці дві дії.

---

## Збірка й запуск

### Крок 1 — SENS C ABI

```bash
cargo build --locked --release -p sens-embed
# → target/release/libsens_embed.a
```

### Крок 2 — godot-cpp

```bash
git clone --depth 1 -b godot-4.7.2-stable https://github.com/godotengine/godot-cpp
cd godot-cpp && scons platform=linux target=template_debug -j$(nproc)
```

### Крок 3 — міст

```bash
cd integrations/godot-sens
scons platform=linux target=template_debug -j$(nproc)
# → demo/bin/libsens_godot.linux.template_debug.x86_64.so
```

### Крок 4 — запуск

```bash
godot --path demo
```

Очікування: вузол `Player` стає червоним — це і є «Godot змінив властивість
Node за результатом виконання SENS».

---

## Перевірки

### Те, що виконується без Rust і без Godot

```bash
cd integrations/godot-sens

# 1. Межа капабіліті — 15 перевірок
zig c++ -std=c++17 -I src harness/capability_contract_test.cpp \
        src/capability_contract.cpp -o /tmp/cap && /tmp/cap
# КОНТРАКТ КАПАБІЛІТІ: PASS

# 2. Згода з реальним sens_embed.h
zig cc -std=c11 -I ../../crates/sens-embed/include \
        -c harness/abi_contract_test.c -o /tmp/abi.o

# 3. Негативний контроль: підміна версії ABI мусить зламати компіляцію
sed 's/SENS_GODOT_EXPECTED_ABI 6u/SENS_GODOT_EXPECTED_ABI 5u/' \
    harness/abi_contract_test.c > /tmp/neg.c
zig cc -std=c11 -I ../../crates/sens-embed/include -c /tmp/neg.c -o /tmp/neg.o
# очікується помилка static assertion

# 4. Компіляція обгортки й свідка
zig c++ -std=c++17 -I src -I ../../crates/sens-embed/include -c src/sens_runtime.cpp
zig c++ -std=c++17 -I src -I ../../crates/sens-embed/include -c harness/parity_harness.cpp
```

### Свідок parity (потрібен `libsens_embed`)

```bash
zig c++ -std=c++17 -O2 -I src -I ../../crates/sens-embed/include \
  harness/parity_harness.cpp src/capability_contract.cpp \
  ../../target/release/libsens_embed.a -lpthread -ldl -lm -o parity
./parity demo/player.sens demo/forbidden.sens
```

Що мусить показати:

| Свідок | Очікування |
|---|---|
| `player.sens` | SENS попросив рівно одну дію — `highlight` |
| `forbidden.sens` | `error:` від SENS, жодної дії |
| `player.sens` + kind `число` | `error:` на перевірці типу, жодної дії |

---

## Відомі обмеження

1. **Немає бюджету кроків.** `sens-embed` v6 не виставляє
   `with_eval_step_budget`. Програма `.sens` із нескінченною рекурсією
   **повісить головний потік Godot**. Це головна прогалина G1; пропозиція
   розширення ABI — у
   [`docs/integrations/godot-sens/EMBEDDING-AUDIT.uk.md`](../../docs/integrations/godot-sens/EMBEDDING-AUDIT.uk.md), розділ 6.
2. **Капабіліть без значень.** ABI v6: unary-капабіліть приймає один handle
   і повертає лише NIL/TRUE. Тому дія визначається назвою поверхні, а не
   аргументом. Для G1 цього досить; для G2 — ні.
3. **Один потік.** `Session` на `Rc<RefCell<..>>`, тому не `Send`. Сесія
   живе в головному потоці.
4. **Немає `ScriptLanguageExtension`.** G1 — вузол `SensNode`, який виконує
   `.sens`. Призначення `.sens` як ресурсу сценарію — етап G3.
5. **Немає експорту.** Linux x86_64 лише як ціль збірки; Android, Web,
   Windows, macOS — `NOT_VERIFIED`.

---

## Чого тут свідомо немає

- Перекладу `.sens` у GDScript.
- Другого обчислювача в мості.
- Таблиць семантики в адаптері.
- Назв Godot API як поверхонь SENS.
- Автоматичного експорту всього API рушія.
- Змін у `CURRENT.md`, Contract 12.0, Contract 13 draft, `crates/sens` чи CI.

Міст містить **нуль** рядків семантики мови: він не розбирає SENS, не
обчислює його й не інтерпретує результат. Рішення ухвалює програма SENS.
