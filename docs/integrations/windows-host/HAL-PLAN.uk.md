# Сенс × Windows: нативний бекенд і хост-рантайм — план

**База:** `f8a2f87074d1681aae01ed7abdb80c0050da51ec` (2026-12-10)
**Задачі:** #6709 · #5786 · #5041
**Статус:** план. Код не написано, нічого не скомпільовано.

## 1. Дві різні речі, які не можна змішувати

У репозиторії вже є архітектурна позиція щодо машинного доступу — `docs/DIRECT-MACHINE-ACCESS-AS-DATA.md`. Вона описує шлях:

```
SENS semantics → machine effect → target projection → admission → encoding → machine
```

Це шлях для **інструкцій**: SIMD/AVX, інтринсики, кодування опкодів. Кожен етап — дані, якими володіє SENS.

Цей документ описує **інший** шлях — виклики ОС і пристроїв:

```
SENS semantics → host capability → sens-win-host → Win32 / ntdll / IOCTL
```

Два шляхи не замінюють один одного:

| Що потрібно | Куди йти |
| :--- | :--- |
| AVX-обчислення, інтринсики, керування інструкціями | `DIRECT-MACHINE-ACCESS-AS-DATA.md` |
| Викликати `GetSystemInfo`, відкрити пристрій, IOCTL, DLL | цей документ |

Пропонувати generic FFI для інтринсиків означало б створити паралельний механізм там, де архітектура вже є. Тому — ні.

## 2. Що вже є в коді

| Компонент | Файл |
| :--- | :--- |
| Реєстр можливостей | `crates/sens/src/eval/capabilities.rs:75,86` |
| Dispatch із перевіркою | `capabilities.rs:156`, гейт `:164` |
| Deny-by-default профіль + тести | `environment.rs:201,427,432`; тести `:1150,1160` |
| Корені й ліміти запису | `environment.rs:466,473` |
| 16 хост-обробників | `crates/sens-host/src/lib.rs:977-1036` |
| Виконувана пам'ять на Windows | `crates/sens-host/src/platform.rs:87` |
| T5M кодек | `crates/sens-cli/src/zig_transport.rs:137,202` |

**Чого немає:** мовного FFI. Увесь `extern "C"` живе в Rust.

**Блокер:** фізичний `.sens` виконується в `Session::bare()` і виходить із `main` на `:761` до `sens_host::install()` на `:766` (`crates/sens-cli/src/main.rs`).

## 3. Прецедент: `wsm-kernel-*`

`crates/wsm-kernel-host/src/lib.rs`:

> This crate deliberately owns **no shared semantic value model**. A kernel receives and returns opaque bytes. […] Common authority here is limited to mechanism.

`crates/wsm-kernel-c-abi/src/lib.rs`:

> Semantic-neutral C ABI contract […] Kernel payloads remain opaque bytes.

У репозиторії вже є перевірений патерн: механічний шар + непрозорі байти + нуль спільної семантики. `sens-win-host` наслідує його.

Уточнення: `wsm-kernel-*` — не Windows kernel mode. «Kernel» тут означає рушій міркування.

## 4. Модель значень і чому `#[repr(C)]` чужий

`Value` (`crates/sens/src/value.rs:546-600`):

| Варіант | Роль у FFI |
| :--- | :--- |
| `HostHandle { kind, token, resource }` | **готовий примітив для HANDLE, вказівників, буферів** |
| `NumericBuffer` | суміжний, однорідний, незмінний |
| `Text7` | канонічний текст, **не UTF-8** |
| `String(Rc<str>)` | рядок на межі з хостом |
| `Vector` | персистентний, O(1) |

Доккоментар `value.rs:582-587`:

> Source syntax cannot construct this variant, so a Lisp program may retain and pass a handle but cannot forge a host token.

Непідробний хендл уже є. Структур `#[repr(C)]` у мові немає й вигадувати не треба: Win32-структура описується або як host resource із layout-дескриптором, або як `Vector` фіксованої довжини.

Наслідки:

- **Рядки.** `Text7` — не UTF-8 і не UTF-16, а Win32 `...W` хоче UTF-16. Потрібна явна конверсія з тестом на кирилицю.
- **Потоки.** `Value` тримає `Rc<…>`, тому не `Send`. Lock-free черга не може передавати `Value` між потоками — живе на боці хоста, мова обмінюється токенами.
- **Вказівники.** `Vector` навмисно без `RefCell`, щоб унеможливити цикл. Тому `(адреса значення)` не вводимо: сирі вказівники живуть лише в `HostHandle`-буферах.

## 5. Примітиви

### Рівень A — без зміни мови

```lisp
(система-інфо)                       ; → HostHandle
(система-поле інфо "ядра")           ; → Number
(модуль-відкрити "kernel32.dll")     ; → HostHandle
(функція-адреса модуль "Sleep")      ; → HostHandle
(виклик-адреса fn (список 0))        ; → Number
(буфер-виділити 4096)                ; → HostHandle
```

Усе — `HostHandle` плюс числа. Жодного нового синтаксису.

### Рівень B — потребує ратифікації власника

| Примітив | Чому це мовна зміна |
| :--- | :--- |
| `(зовнішня "dll" "імʼя" сигнатура)` | з'являється поняття «зовнішній символ» |
| `(структура Імʼя (поле ширина) …)` | з'являється поняття «структура пам'яті» |
| `(буфер N)` | з'являється мутабельність у моделі значень |

## 6. Жорсткі факти Windows

| Що | User mode |
| :--- | :--- |
| Порт I/O (`in`/`out`) | **неможливо** — привілейована інструкція, IOPL |
| Фізична RAM | **неможливо** без драйвера |
| Raw sockets | працює, але **тільки з адміністратором** |
| MSR / PCI config | потрібен драйвер |
| IOCTL, USB/HID, zero-copy, `ntdll` | **працює** |

## 7. REA — на наявному шаблоні

Репозиторій уже має спосіб тримати декларації: `lib/domains/d4.yaml` → згенерований `d4.sx` → CI `--check` (`ci.yml:105`).

Повторюємо його:

```
lib/winapi/kernel32.yaml        ← джерело істини, evidence на кожен рядок
lib/winapi/kernel32.sx          ← ЗГЕНЕРОВАНО, не редагувати вручну
scripts/generate-winapi-bindings.py --check
```

```yaml
dll: kernel32.dll
version: 10.0.26100.1882
rows:
  GetTickCount | () -> u32 | u32 | rva:0x1a2b0, export-table | yes
```

Генератор відмовляється писати рядок без `evidence` і `verified: yes`.

REA (`morluto/rea`, MIT, локальний MCP+CLI) потрібен **не для документованих** Win32-функцій, а для хвоста: закриті вендорські DLL, недокументовані IOCTL, бінарні протоколи пристроїв.

## 8. Етапи

| Етап | Що | Acceptance |
| :--- | :--- | :--- |
| **W0** | `--host-profile`, крейт `sens-win-host`, `система-інфо` | `sens repo.sens --host-profile p` друкує реальні ядра й RAM; без прапорця — `MechanismUnavailable` |
| **W1** | `ffi.rs`: `LoadLibrary`/`GetProcAddress` + перевірка профілю | виклик `kernel32!GetTickCount` повертає число; незаявлена функція — відмова |
| **W2** | `memory.rs`: `VirtualAlloc`, zero-copy буфери | SENS пише в буфер, передає у Win32, читає назад без копій |
| **W3** | `device.rs`: `CreateFileW` + `DeviceIoControl` | читання HID-пристрою; недозволений IOCTL — відмова |
| **W4** | мовний FFI (рівень B) | після ратифікації |
| **W5** | GPU (D3D12), аудіо (WASAPI) | COM-механізм, окремо |

## 9. Приклади

```lisp
; опитування заліза
(визначити інфо (система-інфо))
(вивести "ядер: " (система-поле інфо "логічних-ядер"))
(записати-байти-файла "reports\\залізо.txt" (список "ядер=" (система-поле інфо "логічних-ядер")))

; прямий виклик Win32
(визначити k32 (модуль-відкрити "kernel32.dll"))
(виклик-адреса (функція-адреса k32 "Sleep") (список 250))
```

## 10. Чого цей план не доводить

Нічого не скомпільовано й не запущено: у середовищі немає `cargo`, MSVC і Windows. Усі твердження про код — з читання файлів на `f8a2f870`. Перший реальний доказ дасть прогін W0 на машині власника.
