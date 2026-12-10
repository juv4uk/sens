# Physical SENS → Godot G1 (C++ GDExtension)

Це ізольований G1-прототип. Він не змінює наявний адаптер і не перекладає
.sens у GDScript або текстовий evaluator.

## Реальний шлях

1. tools/fixture-gen створює фізичні T5M bytes через єдиний sens-transport
   Zig encoder (Zig 0.16.0). Файли positive.sens / unknown.sens зберігають
   точні слова, а не UTF-8 projection.
2. Godot FileAccess::get_buffer() читає .sens як PackedByteArray.
3. C++ передає bytes у sens_embed_eval_t5m() (ABI v9).
4. sens-embed використовує shared canonical Zig decoder, після чого
   SENS-owned exact-domain admission, physical reader, evaluator і Session
   виконують програму.
5. SENS викликає одну session-local unary capability, аргументом якої є
   opaque Node handle. Handle не є native pointer і не потрапляє як pointer
   у SENS.
6. Capability callback після перевірок handle/liveness/generation/main-thread
   реально збільшує Target.position.x з 41 до 42 (на 1.0). Це одна атомарна дія Godot;
   арифметику 40 + 2 і фінальне значення 42 обчислює тільки SENS.
7. Standalone runner читає той самий фізичний positive.sens файл через той
   самий ABI і SENS runtime; його host callback теж збільшує node_x з 41 до 42.
   Порівнюються і результат SENS (42), і side effect (node_x=42).

## Важлива межа Text7

C++ передає звичайні ASCII source projections у *_ascii_surface функції ABI.
SENS сам перевіряє та канонізує Text7; bridge не знає і не реалізує wire format.

## Запуск у CI

Workflow: .github/workflows/godot-physical-g1-cpp.yml.

Він закріплює Godot 4.7.2 stable, godot-cpp 10.0.0-stable, Rust 1.99.0 і
Zig 0.16.0. Для кожного push є окремий workflow run; workflow не використовує
concurrency cancellation.

## Локальний запуск

З кореня репозиторію:

```sh
cargo run --manifest-path integrations/godot-sens/g1-cpp/tools/fixture-gen/Cargo.toml --bin generate -- integrations/godot-sens/g1-cpp/project/programs
cargo run --manifest-path integrations/godot-sens/g1-cpp/tools/fixture-gen/Cargo.toml --bin standalone -- integrations/godot-sens/g1-cpp/project/programs/positive.sens
cargo build --locked -p sens-embed --release
cmake -S integrations/godot-sens/g1-cpp -B /tmp/sens-godot-build -DGODOT_CPP_PATH=/path/to/godot-cpp -DGODOTCPP_API_VERSION=4.7 -DSENS_EMBED_STATIC_LIB=$PWD/target/release/libsens_embed.a
cmake --build /tmp/sens-godot-build --parallel
```

Далі скопіюйте libsens_godot_g1.so та godot-sens.gdextension у project/bin/,
імпортуйте проєкт Godot 4.7.2 та запустіть headless scene.

## Негативні свідки

Перевіряються невідома capability, capability без реєстрації, неправильний
kind handle, невідповідна generation, навмисно підмінений opaque handle token
(відхилення всередині типізованого callback без мутації Node) та malformed
T5M bytes. У кожному випадку
SENS/decoder повертає структурований статус і діагностику; Node не змінюється.

## Межі

Це перший фізичний вертикальний зріз G1, а не повний ScriptLanguage, debugger,
editor integration або platform export. Godot 4.7.2 Linux x86_64 — єдина
платформа цього workflow; інші платформи залишаються NOT_VERIFIED.
