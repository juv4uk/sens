# GODOT × SENS — G0 native registration smoke

Це мінімальний native C++ GDExtension witness для Godot 4.7.2 stable. Він перевіряє завантаження extension та реєстрацію/зняття з реєстрації власного ScriptLanguageExtension.

Це тільки G0. Тут немає ScriptExtension, parser, виконання програм, фізичного T5M decode, SENS runtime embedding чи Node capability. Ніякий GDScript не виконує роль мови SENS; `runner.gd` — лише тестовий harness для завантаження extension.

## Зафіксований toolchain

- Godot: 4.7.2-stable, Linux x86_64.
- Godot binary SHA-256: `cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4`.
- Official C++ binding: `godotengine/godot-cpp` commit `507ed9d840c01a3c5b2a39af8bb4000bfac30bf5` (10.0.0-stable).
- Godot API generation target: 4.7.
- Build target: Linux x86_64, template_debug, single precision.

## Локальне відтворення

```sh
git clone https://github.com/godotengine/godot-cpp.git godot/g0-smoke/godot-cpp
git -C godot/g0-smoke/godot-cpp checkout --detach 507ed9d840c01a3c5b2a39af8bb4000bfac30bf5
python3 -m pip install --user scons
cd godot/g0-smoke
scons platform=linux arch=x86_64 target=template_debug precision=single
godot --headless --verbose --path project --script res://runner.gd
```

CI повторює ці кроки з перевіркою SHA-256 Godot archive та точного commit `godot-cpp`.

Очікувані маркери:

```text
GODOT_G0_LOAD_STATUS=0
GODOT_G0_EXTENSION_LOADED
GODOT_G0_REGISTERED
GODOT_G0_UNREGISTERED
```

## Межа доказу

Smoke доводить лише native C++ extension load + ScriptLanguage registration/unregister на Linux x86_64. Він не доводить повний ScriptLanguage/ScriptExtension lifecycle, створення `.sens` resource, виконання SENS, фізичний T5M, G1, Godot Node mutation або інші платформи.

Наступний G1 шлях має використовувати C ABI `sens-embed`: кандидат ABI v9 у PR #6679 додає raw-byte `sens_embed_eval_t5m`; його залежність від спільного Zig transport — PR #6680, а SENS-owned physical diagnostics — PR #6691. Усі три лишаються незлитими на момент цього README. Після прийняття залежностей C++ bridge має читати фізичний `.sens` та передавати байти через цей C ABI; не лінкувати Rust API напряму й не реалізовувати другий T5M decoder.

Цей smoke не є доказом G1 та не повинен використовуватися як такий.