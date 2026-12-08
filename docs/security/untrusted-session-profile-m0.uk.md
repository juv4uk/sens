# Мінімальний профіль недовіреної сесії · M0

**Статус:** additive implementation proposal, очікує CI та review.
**Обсяг:** політика host capabilities. Contract 12.0, GC-контракт і production
подання значень не змінюються.

## API

Для недовіреного джерела використовуйте Environment::untrusted(). Вона за
замовчуванням забороняє всі зареєстровані й exact host capabilities, запуск
процесів, читання/запис файлів і TCP connect/listen.

Це політика на рівні сесії, а не OS sandbox: процес-вбудовувач зберігає права
свого користувача. Для ворожого коду додатково потрібна ізоляція ОС та ліміти CPU/RAM.

Environment::untrusted_tcp(allowed_processes) зберігається й дозволяє тільки точні
імена процесів, передані вбудовувачем.

## Ліміти ресурсів

Після завантаження довірених бібліотек Core окремо викликайте:

    environment.activate_untrusted_runtime_limits();

Наявні межі: +100 000 cons-алокацій, 500 000 evaluator dispatches, 4 096 біт
точного числового результату та 256 рядків transcript. Це константи реалізації,
не виміряна верхня межа RSS, часу чи енергії; вони не замінюють OS quotas.

## Вартість

Конструктор складає наявні allowlist-поля. Не додає metadata до кожного Value,
роботи GC або перевірок у довірених сесіях. Перевірка відбувається на вже наявній
межі host capability dispatch.

У crates/sens та crates/sens-host увімкнено deny(unsafe_op_in_unsafe_fn): unsafe-операції всередині unsafe fn мусять бути в явному unsafe-блоці. Це лише compile-time lint, без runtime overhead; він не доводить коректність самих unsafe-блоків.
unsafe fn мусять бути в явному unsafe-блоці. Це лише compile-time lint, без
runtime overhead; він не доводить коректність самих unsafe-блоків.

Environment::root() зберігає наявну поведінку. Нові мовні конструкції, семантичні
ідентичності та зміни Contract 12.0/GC не додаються.
