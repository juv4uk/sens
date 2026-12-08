# Мінімальний профіль недовіреної сесії · M0

**Статус:** реалізація additive; очікує повного CI та review.
**Обсяг:** сесійна політика host capabilities та compile-time контроль unsafe-операцій.
Contract 12.0, мовна семантика, GC-контракт і подання Value не змінюються.

## Закритий профіль

Для недовіреного джерела створюйте Environment::untrusted(). Він за замовчуванням
забороняє всі зареєстровані й exact host capabilities, запуск процесів, читання та
запис файлів, TCP connect і listen. Доступ відкривається лише явним allowlist builder.
Порожній allowlist означає заборону всього.

Environment::root() зберігає довірену поведінку без змін.
Environment::untrusted_tcp(allowed_processes) зберігає сумісний режим з точним
списком дозволених процесів, але не надає мережевих або файлових прав.

Це політика можливостей сесії, НЕ OS sandbox: процес-вбудовувач зберігає
права свого користувача. Для ворожого коду потрібна також ізоляція ОС.

## Ресурсні бюджети

Після завершення довіреного Core bootstrap хост окремо викликає
environment.activate_untrusted_runtime_limits(). Конструктор профілю не вмикає
бюджети передчасно.

Поточні константи реалізації: +100 000 cons-алокацій, 500 000 evaluator dispatches,
4 096 біт для точних чисел, 256 рядків і 4 MiB transcript. Це не виміряні межі RSS,
wall-time або енергії й не заміна OS quotas.

## Compile-time захист Rust

crates/sens і crates/sens-host вмикають
deny(unsafe_op_in_unsafe_fn): кожна unsafe-операція всередині unsafe-функції
має бути в явному unsafe-блоці. Це compile-time lint без runtime overhead.
Він не доводить soundness наявних unsafe-блоків і не замінює Miri.

## Перевірки

Unit-тести доводять, що заборонений raw/evaluated host handler не викликається
до перевірки арності або обчислення аргументів. Integration-тести перевіряють
deny-by-default для host-меж, точний process allowlist, untrusted_tcp та
ресурсні межі сесії.
