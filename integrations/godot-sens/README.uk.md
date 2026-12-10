# Godot ↔ SENS · інтеграція

*Статус: **G0 — дослідження й фіксація меж**. Жодного виконання `.sens`
усередині Godot ще не доведено.*

## Що тут

| Шлях | Що це |
| :--- | :--- |
| `docs/integrations/godot-sens/G0-EMBEDDING-AUDIT.uk.md` | аудит embedding-поверхні SENS: `sens-embed` C ABI v6, три обмеження |
| `docs/integrations/godot-sens/G0-VERSIONS.uk.md` | зафіксовані версії Godot/godot-rust, вибір механізму, межа транслятора |
| `docs/integrations/godot-sens/CAPABILITY-CONTRACT.uk.md` | контракт capabilities, fail-closed, життєвий цикл |
| `include/sens_embed.h` | C ABI крейта `sens-embed`, з рядками-джерелами |
| `parity/parity.c` | свідок поза Godot: та сама програма, той самий ABI |
| `src/lib.rs` | GDExtension-адаптер (скелет, `NOT_VERIFIED`) |
| `project/` | тестовий проєкт Godot для G1: сцена, `.sens`, маніфест, `run-g1.sh` |
| `project/check-project.py` | структурна перевірка проєкту без Godot |
| `project/selftest-run-g1.sh` | самотест сценарію приймання на підставних інструментах |
| `capabilities.contract.json` | оголошення capabilities: 1 реалізована (G1) + 6 запланованих (G2) |
| `check-capability-contract.py` | звірка контракт ↔ міст ↔ скрипти |
| `check-abi-header.py` | звірка `sens_embed.h` ↔ Rust-код `sens-embed` |
| `error-mapping.json` | відображення 10 `ErrorKind` у діагностику Godot |
| `check-error-mapping.py` | звірка таблиці помилок ↔ `error.rs` |
| `check-lifecycle.py` | статична перевірка витоків і подвійного звільнення |
| `check-parity-source.py` | свідок виконує той самий файл, що й Godot |
| `check-harness-contract.py` | токени друкуються, стан обох сторін порівнюється |
| `check-sample-program.py` | `node.sens` прогнано через транслятор SENS |

## Програма-зразок

`examples/godot-sens/g1-move-node.sens` — одна дія над одним дозволеним
об'єктом. Використовує лише ратифіковані поверхні драбини
(`визначити`, `функція`, `так`, `як-є`).

## Принцип

```
Godot (рушій)                    SENS (мова)
  сцена, фізика, рендер   ←──   програма .sens
        │                              │
        │   явні capabilities          │  семантика, розбір,
        └──────────┬───────────────────┘  виконання — у SENS
                   │
          sens-embed C ABI v6
          (без другого evaluator)
```

Адаптер не містить evaluator, не транслює в GDScript і не визначає нових
мовних законів. Він лише реєструє явні capabilities та викликає
`sens_embed_eval`.

## Чому C ABI, а не Rust-API

Rust-API крейта `sens` не підходить для моста з двох причин, обидві видно в
коді:

1. `HostFn` — це `fn`-вказівник **без контексту**
   (`crates/sens/src/eval/capabilities.rs:24`), тож не може захопити «який
   саме Node».
2. `register_capability` пише в **глобальний** реєстр процесу
   (`capabilities.rs:75-80`) — набір capabilities спільний для всіх сесій.

`sens-embed` дає per-session реєстрацію з `*mut c_void` контекстом і
непрозорими handle (лише `u64`-токен + перевірка `kind`).

## Збірка

```sh
# 1. SENS runtime як бібліотека
cargo build -p sens-embed --release

# 2. Свідок паритету (без Godot)
cc -std=c11 -Iintegrations/godot-sens/include \
   integrations/godot-sens/parity/parity.c \
   -Ltarget/release -lsens_embed -o parity
./parity    # очікується PARITY-OK

# 3. GDExtension (після підтвердження API)
cd integrations/godot-sens && cargo build --release
```

Сценарій приймання G1 (виконує все перелічене й падає голосно):

```sh
bash integrations/godot-sens/project/run-g1.sh
```

**Жодна з цих команд не виконувалась** у середовищі, де писався цей документ:
там немає `cargo`, `rustc` і Godot. Статус — `NOT_VERIFIED`.

## Що вже перевірено

| Твердження | Статус |
| :--- | :--- |
| C ABI `sens-embed` має per-session capabilities з контекстом | VERIFIED (код) |
| Fail-closed на невірному `kind`/арності/невідомій назві | VERIFIED (код) |
| Сесія не `Send`/`Sync` — лише головний потік | VERIFIED (код) |
| `parity.c` компілюється з `-Wall -Wextra` | VERIFIED (компіляція) |
| Назви capabilities невидимі транслятору | VERIFIED (прогін) |
| Godot 4.7.2 + godot-rust 0.5.6 підтримують `ScriptLanguageExtension` | VERIFIED (документація) |
| `.sens` виконується всередині Godot | **NOT_VERIFIED** |
| Адаптер компілюється | **NOT_VERIFIED** |
| Android/Web/macOS/Windows | **NOT_VERIFIED** |

## Далі

G1 потребує середовища з Rust-тулчейном і Godot. Порядок:

1. зібрати `sens-embed`, прогнати `parity.c` → `PARITY-OK`;
2. зібрати адаптер, завантажити в Godot 4.7.2, переконатися, що
   `position.x` тестового вузла змінюється;
3. лише після цього — `ScriptLanguageExtension` (G3).
