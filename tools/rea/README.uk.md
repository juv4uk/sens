# REA → SENS: генератор прив'язок

Виконувана частина конвеєра, описаного в
[`research/rea/windows-ffi/README.uk.md`](../../research/rea/windows-ffi/README.uk.md).
Той документ — **контракт дослідження**; цей каталог — **генератор**, який
контракт виконує.

Власного формату тут немає. Вхід — `binding-manifest.schema.json` власника.

## Головне правило

> Генератор не повинен виводити executable binding з маніфесту `NOT_VERIFIED`.

Це пункт 5 процедури власника, і він реалізований першим:

```
$ python3 tools/rea/gen-bindings.py tools/rea/template.json
REA-BINDINGS: FAIL — status = NOT_VERIFIED: виконувана прив'язка не генерується
                       (research/rea/windows-ffi/README.uk.md, пункт 5)
```

Генератор відмовляє, доки маніфест не має **всіх** умов:

| Умова | Поле |
|---|---|
| Дослідження завершене | `status == "VERIFIED"` |
| Перевірка пройдена | `validation.status == "PASS"` |
| Доказ є | `evidence` непорожній, кожен елемент має `locator` |
| ABI відомий | `abi` не `unknown` |
| Типи відображені | кожен тип має рядок у таблиці Rust |
| Поверхня SENS названа | `target.symbol` є в `sens-surfaces.json` |

## Використання

```sh
# 1. REA досліджує бінарник і заповнює маніфест за схемою власника.

# 2. Згенерувати прив'язку
python3 tools/rea/gen-bindings.py manifest.json \
    --out crates/sens-win-host/src/rea_generated.rs \
    --manifest-out crates/sens-win-host/rea-capabilities.json \
    --verify-hash

# 3. Перевірити походження
python3 tools/rea/check-provenance.py

# 4. Тести
python3 tools/rea/test_gen_bindings.py
```

`--verify-hash` звіряє `artifact.sha256` із файлом у репозиторії. Для CI
обов'язково: прив'язка стосується конкретного бінарника, а не «якоїсь версії».

## Чому поверхні SENS — окремий файл

`binding-manifest.schema.json` має `additionalProperties: false` на верхньому
рівні, тому додати туди `sens_name` неможливо — і не потрібно. Назва Win32 API
не стає поверхнею мови автоматично; це рішення власника мови, не вивід із
назви функції.

Тому відображення живе в `sens-surfaces.json`:

```json
{
  "surfaces": {
    "GetActiveProcessorCount": "система-процесорів"
  }
}
```

Порожнє `surfaces` — нормальний стан. Кожен рядок тут є рішенням.

## Що генерується

```rust
// ЗГЕНЕРОВАНО tools/rea/gen-bindings.py — НЕ РЕДАГУВАТИ ВРУЧНУ.
//
// Артефакт: vendor/foo.dll
// sha256:   <64 hex>
// ABI:      win64 -> extern "system"
// Статус:   VERIFIED, validation PASS
//
// Докази:
//   [rea-disassembly] RVA 0x1234 — return type u32

#[link(name = "foo")]
extern "system" {
    /// SENS: `фу-бар`
    fn Foo_GetBar(handle: usize) -> u32;
}
```

## Відображення типів

Замкнена таблиця `RUST_TYPES` у генераторі. Приймаються канонічні імена
(`u32`, `ptr`, `cstr`) і поширені Win32 typedef-и:

| Win32 | Rust |
|---|---|
| `DWORD`, `UINT` | `u32` |
| `WORD`, `USHORT` | `u16` |
| `BYTE`, `UCHAR` | `u8` |
| `LPVOID` | `*mut core::ffi::c_void` |
| `LPCSTR` | `*const u8` |
| `HANDLE`, `SIZE_T` | `usize` |
| `HRESULT`, `LONG` | `i32` |

Тип поза таблицею — відмова. Довільний тип зробив би прив'язку неоднозначною.

## Перевірка походження

`check-provenance.py` сканує `crates/**/*.rs`, знаходить файли з маркером
«ЗГЕНЕРОВАНО tools/rea» і для кожного перевіряє, що `sha256` у заголовку
збігається з доказом у `tools/rea/evidence/`.

Ловить дві реальні ситуації: хтось відредагував згенерований файл вручну, або
доказ змінився після генерації.

## Тести

```
python3 tools/rea/test_gen_bindings.py
```

Покриває: `NOT_VERIFIED` відхиляється; `validation` не `PASS` відхиляється;
порожній доказ відхиляється; поганий хеш відхиляється; невідомий ABI
відхиляється; тип поза таблицею відхиляється; символ без поверхні SENS
відхиляється; валідний маніфест генерує Rust із маркером, хешем, статусом,
`#[link]`, `extern`, сигнатурою, поверхнею й доказом; Win32 typedef-и
відображаються; CLI віддає код 1.

## Межі

- Генератор **не аналізує бінарники** — це робить REA під керуванням агента.
- Згенерований код **не перевіряється компілятором тут** — це робить CI.
- Прив'язка дає *можливість викликати*, не *дозвіл*. Дозвіл видається сесії
  окремо через `--allow-host=`.
- Драйверні IOCTL потребують наявного драйвера; конвеєр його не створює.
