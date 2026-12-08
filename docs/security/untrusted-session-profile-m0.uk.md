# Мінімальний профіль недовіреної сесії · M0

**Статус:** additive implementation proposal; очікує CI та review.
**Обсяг:** політика host capabilities. Contract 12.0, GC-контракт і production-подання значень не змінюються.

## API

Для недовіреного джерела використовуйте `Environment::untrusted()`. За замовчуванням вона забороняє зареєстровані й точні host capabilities, запуск процесів, читання та запис файлів, TCP-з'єднання і TCP-listen.

Це політика на рівні сесії, а не OS sandbox: процес-вбудовувач зберігає права свого користувача. Для ворожого коду додатково потрібна ізоляція ОС та обмеження CPU/RAM.

`Environment::untrusted_tcp(allowed_processes)` зберігається як сумісний профіль із точним allowlist процесів. Бюджети ресурсів активуються окремо, лише після завершення довіреного bootstrap:

    environment.activate_untrusted_runtime_limits();

Бюджети реалізації: +100 000 cons-алокацій, 500 000 evaluator dispatches, 4 096 біт для точних чисел, 256 рядків і 4 МіБ transcript. Це не виміряні верхні межі RSS, часу чи енергії; для ворожого коду потрібні також OS quotas.

## Вартість

Конструктор складає наявні allowlist-поля. Він не додає metadata до кожного Value, роботи GC або перевірок у довірених сесіях. Перевірка відбувається на вже наявній межі host capability dispatch.

У `crates/sens` та `crates/sens-host` увімкнено `deny(unsafe_op_in_unsafe_fn)`: unsafe-операції всередині `unsafe fn` мусять бути в явному `unsafe { ... }` блоці. Це compile-time lint без runtime overhead; він не доводить коректність самих unsafe-блоків.

`Environment::root()` зберігає наявну поведінку. Нові мовні конструкції, семантичні ідентичності та зміни Contract 12.0/GC не додаються.
