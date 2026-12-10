# G0 smoke evidence — Godot 4.7.2

**Дата:** 2026-12-10  
**Parent:** #6655 · напрям A / PR #6684  
**Цей документ:** свідчення прогону, не друга архітектура.

## Середовище

| Компонент | Версія |
|---|---|
| Godot | `4.7.2.stable.official.ed1daf0bf` |
| Джерело бінарника | `github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip` |
| Host | Linux x86_64 sandbox |
| Скрипт | `integrations/godot-sens/smoke/run-smoke.sh` @ `feat/godot-g0-smoke-verified` (`49a99d3e`) |
| cc | system gcc/cc |

## Команда

```sh
curl -sL -o /tmp/godot472.zip \
  https://github.com/godotengine/godot/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip
unzip -o /tmp/godot472.zip -d /tmp
chmod +x /tmp/Godot_v4.7.2-stable_linux.x86_64

# sparse fetch smoke tree from PR branch
bash integrations/godot-sens/smoke/run-smoke.sh /tmp/Godot_v4.7.2-stable_linux.x86_64
```

## Результат (дослівний хвіст)

```
  [OK] Godot: 4.7.2.stable.official.ed1daf0bf
  [OK] заголовок GDExtension згенеровано (142425 Б)
  [OK] розширення скомпільовано (16664 Б)
  [OK] editor import завершився чисто (код 0)
  [OK] рушій знайшов розширення (extension_list.cfg)
  [OK] проєкт містить .sens (1245 Б)
  [INFO] probe.sens — UTF-8 projection fixture; this G0 smoke does not lint or execute physical T5M
  [OK] рушій викликав create_instance_func і створив живий SensSmokeNode
  [OK] процес завершився чисто (код 0)

SMOKE: PASS — механізм GDExtension працює (мова SENS тут не виконується)
```

## Що це доводить

| Твердження | Статус |
|---|---|
| Godot 4.7.2 stable запускається в цьому середовищі | **PASS** |
| GDExtension header генерується рушієм | **PASS** |
| Raw C extension компілюється і завантажується | **PASS** |
| Клас реєструється, instance створюється | **PASS** |
| SENS runtime виконує програму | **NOT_VERIFIED** (і не обіцяється цим smoke) |
| Physical T5M `.sens` | **NOT_VERIFIED** |
| Capability / Node property mutation | **NOT_VERIFIED** |

## Координація

- Не змінює `crates/`, CI, Contract 12.
- Не дублює реалізацію smoke з #6684 — лише фіксує **незалежний повторний прогін**.
- Наступний блокер G1: зібрати `libsens_embed` і отримати `PARITY-OK` / physical ingress (див. `COORDINATOR-STATUS.uk.md`).
