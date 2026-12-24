# Проба: власна мова сценаріїв у Godot

**Найменший доказ того, що GDExtension може зареєструвати власну мову** в
Godot 4.7.x.

Готових двійників навмисно немає — запустіть `./build.sh` (потрібен будь-який
C-компілятор; у пісочниці працює `pip install ziglang`).

**Перевірено на** `Godot v4.7.2.stable.official.ed1daf0bf` (Linux x86_64,
headless).

Написано **чистим C** проти C-інтерфейсу GDExtension — без godot-cpp і без Rust.
Це найменший можливий доказ, що йдеться про **можливість рушія**, а не про
властивість конкретної прив'язки.

## Що робить

1. `smoke_library_init` (вхідний символ `.gdextension`) завантажує C-інтерфейс.
2. На `GDEXTENSION_INITIALIZATION_SCENE` реєструє два класи:
   - `SmokeLang` — нащадок `ScriptLanguageExtension`;
   - `SmokeScript` — нащадок `ScriptExtension`.
3. `ci_test.gd` створює `SmokeLang`, кличе прив'язаний метод, викликає
   `Engine.register_script_language(lang)`, перевіряє, що кількість мов зростає
   з 1 до 2, що повторна реєстрація відхиляється з `ERR_ALREADY_EXISTS`, і знімає
   реєстрацію.

## Збірка

```bash
./build.sh                              # через cc
ZIG=/шлях/до/zig ./build.sh             # або через Zig
```

## Прогін

```bash
GODOT=/шлях/до/Godot_v4.7.2-stable_linux.x86_64 ./run_ci.sh
```

**Очікуваний результат:** `RESULT=PASS`.

Повний вивід і розбір кожного рядка — у
[`../g0-compatibility-evidence.uk.md`](../g0-compatibility-evidence.uk.md) §5.

## Оригінал англійською

[`README.en.md`](README.en.md)
