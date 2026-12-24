# Мінімальний профіль недовіреної сесії · M0

**Статус:** реалізація на окремій гілці; очікує CI та review.

Для недовіреного джерела використовуйте `Environment::untrusted()`. За замовчуванням вона забороняє зареєстровані й точні host capabilities, запуск процесів, читання й запис файлів, TCP-з'єднання і TCP-listen.

Це політика на рівні сесії, а не OS sandbox: процес-вбудовувач зберігає права свого користувача. Для ворожого коду додатково потрібні ізоляція ОС та обмеження CPU/RAM.

`Environment::untrusted_tcp(allowed_processes)` зберігається як сумісний профіль із точним allowlist процесів. Бюджети ресурсів активуються окремо, лише після завершення довіреного bootstrap:

    environment.activate_untrusted_runtime_limits();

Бюджети реалізації: +100 000 cons-алокацій, 500 000 evaluator dispatches, 4 096 біт для точних чисел, 256 рядків і 4 МіБ transcript. Це не виміряні верхні межі RSS, часу чи енергії; вони не замінюють OS quotas.

`process-run-raw` заряджає stdout, stderr і зовнішній process-result через `Environment::cons_list`. Це закриває облік SENS cons-комірок під час перетворення. `std::process::Output` і далі буферизує сирий вивід у пам'яті хоста до перетворення: цей патч не задає OS-ліміту RSS або часу процесу.

У `crates/sens` та `crates/sens-host` увімкнено `deny(unsafe_op_in_unsafe_fn)`: unsafe-операції всередині `unsafe fn` мусять бути в явному `unsafe { ... }` блоці. Це compile-time lint без runtime overhead; він не доводить коректність самих unsafe-блоків.

`Environment::root()` зберігає наявну поведінку. Contract 12.0, GC-контракт і production Value representation не змінюються.
