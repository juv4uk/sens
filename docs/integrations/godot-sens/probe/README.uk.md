# Проба мовного API Godot

**Навіщо:** відтворити докази G0 власними руками на будь-якій машині з Godot.

## Команди

```bash
# 1. Зафіксувати версію
godot --headless --version

# 2. Дістати точний GDExtension API цієї збірки
godot --headless --dump-extension-api
# → extension_api.json

# 3. Перевірити мовні класи в живому рушії
godot --headless --path . --script language-api-probe.gd
```

## Що має бути у виводі

```
class ScriptLanguageExtension    exists=true
class ScriptExtension            exists=true
can_instantiate ScriptLanguageExtension: true
virtual methods: 60
has register_script_language: true
```

## Що перевірити в `extension_api.json`

```python
import json
api = json.load(open("extension_api.json"))
classes = {c["name"]: c for c in api["classes"]}
for name in ["ScriptLanguageExtension", "ScriptExtension"]:
    c = classes.get(name)
    print(name, "->", "є" if c else "ВІДСУТНІЙ",
          len([m for m in c["methods"] if m.get("is_virtual")]) if c else "")
```

**Очікування для 4.7.2:** `ScriptLanguageExtension` — 60 віртуальних,
`ScriptExtension` — 37.

## Чому це вирішальна перевірка

`ClassDB.class_exists` показує клас **всередині** рушія. Розширенню доступне лише
те, що потрапило в `extension_api.json`. Якби мовних класів там не було, власну
мову можна було б реалізувати тільки модулем рушія — тобто форком Godot.
