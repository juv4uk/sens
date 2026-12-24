# Windows host · Фаза 0 — фізичний T5M, точні Win32 факти та grants

Статус: **код реалізовано в гілці #6711; збірка й Windows execution очікують CI**.
База PR: `main@f8a2f87074d1681aae01ed7abdb80c0050da51ec`.

## Що надає перша фаза

Окремий крейт `crates/sens-win-host` реєструє дві read-only можливості:

| SENS surface | Win32 API | Результат |
|---|---|---|
| `система-процесорів` | `GetActiveProcessorCount(ALL_PROCESSOR_GROUPS)` | D48, повний позитивний діапазон DWORD |
| `система-груп-процесорів` | `GetActiveProcessorGroupCount()` | D24, повний позитивний діапазон WORD |
| `система-память-кілобайтів` | `GetPhysicallyInstalledSystemMemory()` | D48, кілобайти; `u64`, бо 16 GiB не вміщується в D24 |

Це реальні запити до Win32, а не дані з фікстур. D48/D24 вибрані з урахуванням того,
що Dn у SENS — signed two's-complement: D12 має 2047 як найбільше додатне значення,
а не 4095. Тому D12 не підходить для загального лічильника процесорів. D48
вміщує кожне додатне значення u32, а D24 — кожне додатне значення u16.

## Три незалежні стани

1. **Реєстрація:** `sens_win_host::install()`.
2. **Підтримка платформи:** тільки `windows + x86_64`; на інших ці capabilities не реєструються.
3. **Дозвіл сесії:** `Environment::with_host_capability_allowlist`; дозволяється тільки точне ім'я.

Чистий `sens program.sens` залишається без host capabilities. Фізичний CLI приймає
один файл та не більше одного явного прапорця:

```powershell
sens program.sens
sens --allow-host=система-процесорів program.sens
```

Прапорець можна подати перед або після шляху. Інші аргументи для фізичного маршруту
відхиляються. Реєстрація сама собою не створює grant; grant невідомого імені не
відкриває зареєстровану capability.

## Фізичний vertical slice

`examples/windows/processor-count.lisp` — мінімальна програма SENS, яка викликає
одну host capability. Windows CI будує її чинним CLI через `--t5m-mint`, запускає
саме створений фізичний T5M `.sens`, порівнює результат з незалежним P/Invoke
викликом Win32 та перевіряє два негативні випадки:

- без прапорця capability не зареєстрована і фізична програма відхиляється;
- із неправильним grant зареєстрована capability відхиляється політикою сесії.

Наявний decoder, `PhysicalT5Program::execute` та єдиний evaluator не змінюються.

## Windows CI

Центральний `.github/workflows/ci.yml` має цільовий `windows-host-pilot`
(runner `windows-2025`). Він запускається для PR-гілки `feat/windows-host-phase0`
або вручну з `suite=windows-host-pilot`. Перевіряє exact checkout SHA, pinned Rust
1.99.0 і Zig 0.16.0, збирає `sens.exe`, запускає unit tests та реальний T5M witness.
Короткоживучий artifact має 3 дні retention. Нового workflow та concurrency
cancellation policy не додається.

## REA evidence pipeline

Заготовка знаходиться в `research/rea/windows-ffi/`. Вона визначає формат доказів
для DLL/driver bindings: SHA256 конкретного PE, архітектура та Windows build,
ABI/calling convention, точні типи параметрів, layout структур,
ownership/thread affinity, джерела доказів і позитивні/негативні перевірки.
Генератор має приймати тільки маніфести зі статусом `VERIFIED`; непідтверджені поля
залишаються `NOT_VERIFIED`.

Ця фаза використовує документовані Win32 API. **REA-аналіз сторонніх/закритих DLL
або драйверів у цьому коміті не заявляється як виконаний**: для нього потрібен
конкретний дозволений артефакт і локально налаштований REA provider.

## Межі

Це user-mode read-only vertical slice. Він не заявляє доступ до фізичних сторінок
RAM, MSR, портів CPU I/O, DMA, PCIe BAR або kernel driver internals. Ці операції
потребують конкретного драйвера/права/підтвердженої API-підтримки. Подальші етапи:
CPU ISA/XGETBV + topology, RAM/volume inventory, DLL loader + Win64 ABI,
SetupAPI/USB/HID/COM, DXGI/Direct3D, WASAPI, Winsock/IOCTL. Жодна із цих
можливостей не позначається як реалізована до окремого тесту.
