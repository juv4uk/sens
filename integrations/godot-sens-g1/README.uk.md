# Godot ↔ SENS · G1 вертикальний зріз

> **Статус: ВЕРТИКАЛЬНИЙ ЗРІЗ ПРОЙДЕНО В СПРАВЖНЬОМУ GODOT 4.7.2.**
>
> Програма SENS виконана рушієм, обчислила 42 і змінила властивість вузла.
>
> ```
> SENS_G1_VALUE=42
> SENS_G1_PROPERTY=42.0
> SENS_G1_RESULT=PASS
> SENS_G1_ERROR=error: unknown symbol · nevidomyi symvol · unbekanntes Symbol: неіснуюча-функція-сенсу
> GODOT_VERTICAL_SLICE=PASS
> ```
>
> **Усі 8 кроків місії пройдено.** Перший крок G2 теж: персонаж рухається
> щокадру під керуванням SENS.
>
> ```
> SENS_G2_DONE NODE=CharacterMove  FRAMES=10 POS=10.0   ; рух щокадру
> SENS_G2_DONE NODE=CharacterInput FRAMES=10 POS=5.0    ; рух лише з вводом
> SENS_G2_HANDLE NODE=SensRunner TOKEN=1 POS=42.0       ; свій handle
> SENS_G2_HANDLE NODE=Target     TOKEN=2 POS=7.0        ; SENS рухає ЦІЛЬ
> SENS_G2_LIFETIME freed frame=1
> SENS_G2_DEAD_HANDLE token=2                           ; без падіння
> SENS_G2_SIGNAL n=18 POS=18.0                          ; реакція на сигнал
> ```
>
> Базова ревізія `main`: `d72f9f0e44c1b6473ce341c253ed1d36dca4bf75`
> Ревізія прогону: `d1f0c3aa0e3a109899724975f1fcf28ed991e534`
> Прогін: https://github.com/juv4uk/sens/actions/runs/48490095909

---

## 1. Що це доводить (за задумом)

| Крок місії | Чим закривається | Стан |
| :--- | :--- | :--- |
| 1. Godot відкриває проєкт | `project/` + `.gdextension` | **PASS** — Godot 4.7.2 завантажив клас |
| 2. Проєкт містить справжній `.sens` | `programs/g1-set-property.sens` | **PASS** — файл є |
| 3. SENS runtime читає й виконує | `sens_embed_eval` | **PASS** — `SENS_G1_VALUE=42` |
| 4. Одна дозволена capability | `sens_embed_register_unary` | **PASS** — викликано 1 раз, токен 7 |
| 5. Godot змінює властивість | `set_indexed` у `SensRunner` | **PASS** — `SENS_G1_PROPERTY=42.0` |
| 6. Те саме поза Godot | `parity/parity.c` | **PASS** — той самий `42` |
| 7. Недозволена capability відхиляється | parity крок 2 і 3 | **PASS** — обидва |
| 8. Помилки SENS не ховаються | `SENS_G1_ERROR=` у лозі, `expect_error` | **PASS** — діагностика SENS дійшла своїми словами |

Кроки 3, 4, 6, 7 доведені прогоном на `ubuntu-24.04` з Rust stable і
закріпленим Zig 0.16.0. Кроки 1, 5, 8 потребують рушія.

---

## 2. Головна знахідка аудиту: міст уже існує

У репозиторії **вже є** `crates/sens-embed` — C ABI для вбудовування SENS.
Він дає рівно те, що потрібно G1, і прибирає потребу в нових API:

```
sens_embed_abi_version() -> u32
sens_embed_session_new() -> *mut SensEmbedSession
sens_embed_bind_host_handle(session, surface, kind, token) -> i32
sens_embed_register_nullary(session, surface, callback, context) -> i32
sens_embed_register_unary(session, surface, kind, callback, context) -> i32
sens_embed_eval(session, source) -> *mut c_char
sens_embed_free_string(ptr)
sens_embed_session_free(session)
```

Тип зворотного виклику:

```c
typedef int32_t (*SensEmbedUnaryFn)(void *context, uint64_t token, uint32_t *out_result);
```

**Чому це важливо.** Раніше здавалося, що обробник capability у `crates/sens`
є простим `fn`-вказівником без контексту, і міст доведеться робити через
thread-local. `sens-embed` цю проблему вже вирішив: контекст приходить як
`void *`, а об'єкт рушія — як **opaque handle** (`u64`) із перевіркою `kind`
**до** виклику зворотного виклику.

Наслідок: **SENS ніколи не бачить вказівника на об'єкт Godot.** Він бачить
токен і вид.

---

## 3. Архітектура

```
.godot проєкт
  └── сцена з вузлом SensRunner (GDExtension, C++/godot-cpp)
        │
        ├─ sens_embed_session_new()          ← сеанс SENS
        ├─ sens_embed_bind_host_handle("цей-вузол", "Node", 1)
        ├─ sens_embed_register_unary("godot-встановити-властивість", "Node", cb, ctx)
        │
        └─ sens_embed_eval(<текст .sens>)
              │
              ├── SENS обчислює: (додати 40 2) → 42
              ├── SENS викликає capability → cb(ctx, token=1)
              │      └─ міст лише ЗАПИСУЄ факт виклику
              └── повертає рядок "42"
                    └─ SensRunner записує 42 у property_name
```

**Де семантика.** Обчислення й рішення застосувати — у `.sens`. Міст не має
жодного правила мови: він не знає, що таке `додати`, і не перевіряє типів
значень SENS. Він виконує одну механічну дію над своїм вузлом.

**Чому значення приходить через результат eval, а не через аргумент.**
`SensEmbedUnaryFn` передає лише `token`, не значення. Тому поділ такий:
SENS вирішує **чи** і **яке** значення (воно повертається як результат
програми), а міст робить **запис**. Це свідоме обмеження ABI, а не недогляд.

---

## 4. Fail-closed у трьох місцях

| Місце | Що відбувається при порушенні |
| :--- | :--- |
| Ім'я не прив'язане | SENS падає на нерозв'язаному імені; `sens_embed_eval` → `NULL` |
| `kind` handle не збігається | Перевірка **до** виклику; зворотний виклик не відбувається |
| Програма не оголосила намір | `run()` повертає `false`, властивість не змінюється |

Друге перевірено кодом `sens-embed` (доккомент `sens_embed_register_unary`:
«any other value (wrong kind, or not a handle at all) becomes an ordinary
SENS-catchable error»), але **не прогоном**.

---

## 5. Команди

```bash
# 1. C ABI
cargo build -p sens-embed --release

# 2. Parity-свідок без Godot
cc -I crates/sens-embed/include \
   integrations/godot-sens-g1/parity/parity.c \
   target/release/libsens_embed.a -lpthread -ldl -lm -o /tmp/parity
/tmp/parity integrations/godot-sens-g1/programs

# 3. Godot-розширення
git clone --depth 1 --branch 10.0.0-stable \
    https://github.com/godotengine/godot-cpp /tmp/godot-cpp
cmake -S integrations/godot-sens-g1/godot -B /tmp/build-godot \
    -DGODOT_CPP_PATH=/tmp/godot-cpp
cmake --build /tmp/build-godot -j

# 4. Завантаження в рушії
#    скопіювати libsens_godot.so у bin/ проєкту Godot,
#    поруч покласти sens_godot.gdextension і теку programs/.
```

**Жодна з цих команд не виконувалась у середовищі, де писався цей код.**

---

## 6. Матриця сумісності

| Компонент | Версія | Обґрунтування |
| :--- | :--- | :--- |
| Godot | **4.7.2** (стабільна, 2026-08-18) | остання стабільна за списком релізів |
| GDExtension API | `compatibility_minimum = "4.7"`, `GODOTCPP_API_VERSION=4.7` | збігається з рушієм |
| godot-cpp | **10.0.0-stable** | офіційний C++ binding |
| Rust | **1.99.0** (`rust-toolchain`) | вище за MSRV `gdext` 1.94 |
| sens-embed ABI | **6** | `SENS_EMBED_ABI_VERSION` |

Вибір C++ (`godot-cpp`), а не Rust (`gdext`) для цього зрізу: міст має бути
**тонким і очевидно не-семантичним**. C++ GDExtension — офіційний шлях; Rust
тут додав би другий рантайм заради ~200 рядків. Це не вердикт проти `gdext`
для G3, де обсяг більший.

---

## 7. НАСЛІДОК ПРОГОНУ: знайдено й виправлено розбіжність

Перший реальний прогін **упав**, і це було корисно. `sens_embed_eval` робив
`parse` → `eval`, минаючи `project_ukr_decimal_integer_literals`, яку
канонічний `eval_program` застосовує завжди.

Наслідок: та сама програма в C ABI падала з

```
error: math requires explicit D12+ operands; D1-D10 bit words and unqualified
numbers are not arithmetic values; operand_position=1 actual_kind=legacy-number
```

Тобто **C ABI виконував програму інакше, ніж канонічна точка входу**.

Виправлено в `crates/sens-embed/src/lib.rs`: проєкція застосовується в обох
шляхах — текстовому й бінарному. Це вирівнювання з `eval_program`, не нова
семантика.

## 8. NOT_VERIFIED — повний перелік (після прогону)

- `cargo build -p sens-embed --release` — **виконано на раннері, успішно**
- `parity.c` — **скомпільовано й прогнано, усі перевірки пройдено**
- `sens_runner.cpp`, `register_types.cpp` — не компілювалися (немає `g++`).
- Завантаження `.gdextension` у Godot — не перевірялося.
- Запис властивості вузла — не перевірявся.
- Чи справді `sens_embed_eval` повертає `"42"` для цієї програми — не
  перевірено; це припущення з читання коду.
- Чи розв'язується поверхня `godot-встановити-властивість` після
  `sens_embed_register_unary` — не перевірено.
- Потокобезпека: `sens_embed` вимагає викликів з одного потоку; Godot
  викликає `_ready` в головному потоці, але фізика/потоки — ні.

---

## 8. Що робити далі

1. Зібрати `sens-embed` і прогнати `parity.c` — це найдешевший доказ, що
   міст узагалі працює, і він не потребує Godot.
2. Лише після зеленого parity — збирати Godot-розширення.
3. G3 (реєстрація `ScriptLanguage`) — окремо, і **не раніше Godot 4.6.2**:
   до цієї версії мовний клас, зареєстрований розширенням, може не
   ініціалізуватися (Godot PR #114131).

---

## 9. Чого цей зріз НЕ робить

- Не реєструє `ScriptLanguage` — тому `.sens` не можна призначити вузлу
  через інспектор. Для G1 достатньо `SensRunner`.
- Не експортує жодного класу Godot у SENS. Одна capability, один вузол.
- Не претендує на G2/G3/G4.


---

## 10. G2 · перший крок: персонаж рухається під керуванням SENS

**Доведено** (ревізія `239c01e`, прогін 48465786600):

```
SENS_G2_FRAME=1  POS=1.0
SENS_G2_FRAME=2  POS=2.0
...
SENS_G2_FRAME=10 POS=10.0
SENS_G2_DONE FRAMES=10 POS=10.0
GODOT_VERTICAL_SLICE=PASS
```

### Як це працює

Хост **щокадру** будує прелюдію зі станом рушія й додає до неї програму
користувача:

```sens
; прелюдія (генерує хост)
(визначити вузол-х 3)     ; поточна позиція вузла
(визначити крок 1)        ; крок за кадр

; програма користувача — g2-character.sens
(визначити нове (додати вузол-х крок))
(godot-встановити-властивість цей-вузол)
нове
```

**Арифметику виконує SENS.** Міст лише:
1. повідомляє стан рушія як SENS-значення;
2. записує обчислений результат у властивість.

### Чому прелюдія, а не аргумент

`SensEmbedUnaryFn` передає лише `token`, не значення — ABI не дозволяє
capability повертати число. Тому вхідні дані рушія подаються як SENS-джерело,
а вихід приходить як результат `eval`. Це маршалинг входів, не семантика.

### Що це доводить про владу семантики

| Питання | Відповідь |
| :--- | :--- |
| Хто вирішує, на скільки зсунутись? | **SENS** — `(додати вузол-х крок)` |
| Хто вирішує, чи застосовувати? | **SENS** — виклик capability |
| Хто виконує додавання? | **SENS runtime** |
| Що робить міст? | читає `position.x`, пише `position.x` |

Якщо замінити `крок` на 2 — рух стане вдвічі швидшим **без жодної зміни в
мості**. Це і є доказ, що поведінка належить SENS.

### 10.1 Ввід — доведено

Той самий кадровий цикл, але рішення залежить від вводу:

```sens
; прелюдія додає: (визначити вхід-вправо 1)
(визначити нове
  (за-умовою
    ((тотожне? вхід-вправо 1) (додати вузол-х крок))
    (так вузол-х)))
(godot-встановити-властивість цей-вузол)
нове
```

Свідки:

```
SENS_G2_DONE NODE=CharacterMove  FRAMES=10 POS=10.0   ; без вводу — рухається завжди
SENS_G2_DONE NODE=CharacterInput FRAMES=10 POS=5.0    ; з вводом — 5 кадрів і стоїть
SENS_G2_INPUT_RELEASED frame=5
```

**`CharacterInput` спинився рівно там, де рушій відпустив клавішу.** Рішення
«рухатись чи стояти» ухвалив `за-умовою` у SENS, а не міст.

### 10.2 Кілька вузлів — доведено

Раніше програма могла діяти лише на себе. Тепер хост прив'язує **два opaque
handle з різними токенами**:

| Surface | Токен | Вузол |
| :--- | ---: | :--- |
| `цей-вузол` | 1 | сам виконавець |
| `ціль` | 2 | інший вузол сцени |

```sens
(визначити нове (додати 3 4))
(godot-встановити-властивість ціль)
нове
```

Свідки:

```
SENS_G2_HANDLE NODE=SensRunner TOKEN=1 POS=42.0
SENS_G2_HANDLE NODE=Target     TOKEN=2 POS=7.0
```

**SENS назвав `ціль` — і змінився `Target`, а не виконавець.** Це і є
«доступ до дозволених Node» з перевіркою виду handle.

`resolve_handle(token)` повертає `nullptr` для невідомого або мертвого
handle, і це стає **звичайною помилкою SENS**, а не панікою мосту.

### 10.3 Час життя handle — доведено

Вузол тримається як **`ObjectID`**, а не сирий вказівник. Коли Godot звільняє
вузол, `ObjectDB::get_instance` повертає `nullptr`, і це стає **звичайною
помилкою SENS**, а не use-after-free.

```
SENS_G2_LIFETIME freed frame=1
SENS_G2_DEAD_HANDLE token=2
SENS_G2_DONE NODE=SensLifetime FRAMES=3 POS=2.0
```

Кадр 1: ціль жива, SENS рухає її на 2. Далі хост звільняє ціль. Кадр 2:
handle мертвий → механізм відмовляє зі `status -2` **до будь-якого запису**,
SENS перетворює це на звичайну помилку. **Процес не впав.**

### 10.4 Сигнали — доведено

`SensRunner` підключається до сигналу `timeout` вузла-джерела. На кожне
спрацювання виконується програма з прелюдією `(визначити подія 1)`.

```sens
(визначити нове
  (за-умовою
    ((тотожне? подія 1) (додати вузол-х 1))
    (так вузол-х)))
(godot-встановити-властивість цей-вузол)
нове
```

```
SENS_G2_SIGNAL n=1  POS=1.0
...
SENS_G2_SIGNAL n=18 POS=18.0
```

**Кожне спрацювання таймера → рішення SENS → зсув на 1.** Міст лише
доставляє подію; `за-умовою` живе в `.sens`.

### Що ще НЕ зроблено в G2

- миша, джойстик, дії з проєкту (зараз одна дія `ui_right`);
- фізика (тіла, зіткнення, запити);
- власні сигнали проєкту (зараз лише `timeout`);
- анімація, звук, ресурси;
- більше двох handle; немає звільнення handle за час життя сцени.

Кожна з цих можливостей потребує власного контракту capability, а не
автоматичного відкриття API Godot.
