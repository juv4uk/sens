# Карта повторного використання авторських напрацювань для SENS Translator

**Статус:** дослідницький документ, не нормативний контракт  
**Зріз HEAD:** SENS f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** археолог авторських репозиторіїв  
**Рев’ю:** архітектор SENS та незалежний критик

## 1. Висновок

Translator не потрібно починати з чистого аркуша. У SENS уже наявні окремі частини майбутнього шляху: людський парсер, точне зв’язування доменних ідентичностей, D2-структурний reader, проєкція чисел у D12+, SENS-рівнева структурна композиція та фізичний T5M-транспорт. Їх не можна механічно злити в один «кодек»: кожна частина відповідає за різний рівень.

Найцінніше повторне використання:
1. Закони й людські таблиці доменів — лише з Contract 12.0, CURRENT та ратифікованих файлів.
2. Сучасні source/parser механізми SENS — як поведінкова база та джерело позитивних/негативних випадків.
3. lib/codec-d2.lisp — як уже наявна SENS-композиція для структурної трансформації D2, а не як байтовий формат.
4. Zig T5M — залишити фізичним пакувальником .sens, не наділяти його мовною семантикою.
5. Free Pascal T5M/D2 — використати як незалежну механічну перевірку алгоритмів, не копіювати без паритетних тестів.

## 2. Знімок репозиторіїв

| Репозиторій | Перевірений HEAD | Рішення щодо Translator |
|---|---|---|
| juv4uk/sens | f0951a1ea8aa3ae8058e137a47683863d1447770 | Єдина семантична влада; місце контракту, тестів і майбутньої реалізації |
| juv4uk/wsm-os-lisp | 2a3532f2d5984ee968033f1d2cbda4c560286f4c | Окремий runtime/OS; брати інфраструктурні уроки, не визначати мовну трансляцію |
| juv4uk/wsm-lazarus | 39c2943b4ccde48aa0ff8af493871a63d33fe732 | Корисні FPC-механізми T5M, D2 AST та фізичних позицій; SENS pin тут старіший за поточний HEAD |
| juv4uk/wsm-os | 19995f5cec894429bf348ab9fd9d4c49a7ff24b4 | Не переносити код із wsm-os-lisp; це окрема лабораторія іншої системи |

Першоджерела SENS: AGENTS.md (blob bb723e61379cbb6bc71a2b620abe9835f2909e2b), CURRENT.md (blob 626771d71643880f153881f1c47757aa83aa5e8a), contracts/language-contract-12.lisp (blob c0732b6403dfaf653415d3b13de94ad35a11202c). За суперечності зі старими документами перемагають ці джерела.

## 3. Компоненти SENS для повторного використання

| Джерело | Алгоритм / роль | Доказ і межа | Рішення |
|---|---|---|---|
| lib/domains/d1.lisp … d10.lisp | Людські поверхні й точні координати доменів | Влада належить ратифікованим джерелам; ширина сама не доводить закон чи викличність | Повторно використовувати таблиці; не створювати локальний реєстр |
| crates/sens/src/parser.rs | Читання людського Lisp-подібного джерела; compatibility/exact-domain режими | blob 386605a36885f2190dc5ba0766c406191473e2dc; AST Expr, span, list і dotted pair; обмеження вкладеності — механічний захист | Поведінковий еталон і джерело негативних випадків |
| crates/sens/src/mixed_source.rs | Source bridge: exact-domain lifting викличних голів | blob 9e8b92f4900b473c0a84805f6d070b4a6ea69b93; сам модуль називає себе migration bridge, не canonical wire syntax; D7/W8/D8/D9 мають окремі обмеження | Основний кандидат на заміну єдиним Translator після differential corpus |
| crates/sens/src/canonical_reader.rs | Читає вже сформовані точні binary source words і D2 структуру в AST | blob 3ff5d96a0f26dc4222308986c12d008b9f9b2cd8; не приймає людські імена та не надає викличності | Залишити незалежним reader-оракулом |
| crates/sens/src/source_projection.rs | Точна проєкція людських числових записів у числові домени | blob 625f24daf78b8fc584ec021b8b716fb8810ad692; не допускає host float як заміну точному значенню | Використати як основу; перелічити лише доведені source forms |
| crates/sens/src/source_words.rs | Типізовані width-preserving адаптери W1–W9 | blob cc35e7e17394ff132907f80efa686c5938ebe531; не є доменною драбиною або межею T5M | Повторно використати інваріанти; D10/D12+ перевіряти окремо |
| lib/codec-d2.lisp | SENS-функції структурного кодування/декодування D2 через D3/D4 | blob 9511a0a986775c59efd253bd38aedf273c59f4a8; старий Rust test target crates/sens/tests/codec_in_sens.rs видалено комітом 1c404da5 як неавторизований semantic oracle; manual workflow лишився stale | Зберегти як SENS structural donor; не заявляти current execution witness до нового SENS-owned positive/negative proof |
| lib/compiler-nucleus.lisp | Компіляторний алгоритм, написаний SENS | blob 1beb73e7bce4543cffeb047e79552a169be77a10; словниковий аудит статичний | Потенційне місце self-host частини, але не доведений Translator |
| research/zig-codecs/t5m.zig | Фізичне пакування вже сформованих exact words у T5M-байти | blob 94c91cf63951a5b4d320348138814acc6c0981f6; 5 тритів/байт; окремий фізичний буфер | Залишити physical adapter |
| research/zig-codecs/transport.zig | Файловий CLI/транспорт, staging та atomic publish | blob 52045fe420444755d911f92e98807f16f3222526 | Залишити окремою IO-обгорткою |
| scripts/sens_t5_t5m_codec.py | Python reference фізичної T5/T5M механіки | blob e8b92ced6fb1b8d7c18ab397ed2a1a00432e923e | Залишити для parity/міграційних тестів |

### 3.1. Важливий SENS-попередник

lib/codec-d2.lisp уже визначає структурні функції кодування вузла/послідовності та декодування вузла/послідовності. Коментарі відділяють D2-маркери від фізичного пакування байтів. Це реальна SENS-композиція, а не ще один побайтовий пакувальник.

Однак вона не доводить повний Translator:
- працює зі значеннями SENS, а не самостійно читає UTF-8 людську проєкцію;
- не є фізичним T5M writer;
- її повний round-trip і великі/глибокі структури ще потрібно перевірити.

## 4. Інші авторські репозиторії

### juv4uk/wsm-lazarus

- src/wsm.t5m.pas — blob 450255056924aba382fa222ed7337e0134b392ac. Прямий фізичний T5M: спочатку повна перевірка exact-слів і фізичного бюджету, потім один Result; проміжного масиву Trits немає. Межа файлу 4 MiB. Код прямо забороняє виводити домен, семантику, викличність або D2-синтаксис із ширини.
- src/wsm.d2source.pas — blob b23dce8e4914454652c6f84111c3273dc23c2f43. Будує механічний D2 AST із декодованих exact T5M слів; ліміти 256 рівнів, 100000 слів і 192 біти для широкого слова є квотами реалізації, не мовними законами.
- src/wsm.physloc.pas — blob d588ada9a9faf18641c6a716d0d0d4cfd0fa3f76. Обчислює фізичні межі слова/тритів/байтів; не є другим декодером чи семантичним oracle.
- AGENTS.md посилається на pinned external/sens commit 2c498b35af53c085450eac6f51b87facf7f9aa47. Це старіший snapshot, не заміна поточного Contract 12.0.

Висновок: FPC реалізації — незалежні алгоритмічні референси та потенційний третій backend parity. Не переносити механічно: відрізняються типи, ownership, алокації та межі.

### juv4uk/wsm-os-lisp

README (blob e21be5ac0b775c03e0e0393f9622712c2e4ae1c2) визначає репозиторій як Lisp-owned OS/kernel/runtime. AGENTS (blob 2f0e5c0ed5764d6a8ee24706fd583252353302e3) вимагає Contract 12.0 і забороняє нові гілки. Останній Reader commit 2a3532f прибирає фіксовану межу списку 16 елементів, але це runtime Reader, не source Translator. Повторно використати можна підхід до bounded arena та доказову дисципліну, не переносити runtime-код без окремої потреби.

### juv4uk/wsm-os

README (blob 08a6a03ec089893848ab66dbea4e95fb0514fc18) визначає його як окрему апаратну лабораторію, не продовження wsm-os-lisp. Для Translator не знайдено доведеного компонента повторного використання.

## 5. Self-hosting: готове й недоведене

docs/research/nucleus-vocabulary-2026-12-06.uk.md (blob d429a1ab72da68f0201705ade1cf84f979dede70) описує compiler-nucleus як 788 рядків SENS: 51 власне визначення, 54 параметри, 5 D3-примітивів, 4 форми. Це статичний аудит словника, а не доказ запуску.

docs/core1-seed-closure-minimal-2026-12-06.uk.md (blob 3550e893b59be84b79361731e6ceda5c16d49693) дає 10 зовнішніх символів як нижню синтаксичну межу, але повнота замикання потребує прогону в Session::bare().

docs/research/core1-selfhost-audit-2026-12-06.uk.md (blob 61abbbccf85945c80b61d94e3538101e26b40a94) фіксує окремі host dependencies:
- Rust виконує source parser/evaluator і запускає compiler-nucleus;
- Zig декодує T5M у runtime;
- Zig також використовується під час build-time bootstrap для генерації binary_bootstrap_words.rs.

Це точний план робіт для self-hosting, але не доказ, що Translator уже існує мовою SENS.

## 6. Відповідальні ролі й обмеження

| Роль | Відповідальність | Критерій |
|---|---|---|
| Археолог | Caller inventory та джерела повторного використання | Шлях, SHA, тест і межа кожного компонента |
| Архітектор SENS | Межі source/domain/D2/T5M | Жодної нової семантики |
| Zig-інженер | Мінімальний прототип | Parity і негативні тести до benchmark |
| Інженер продуктивності | Корпус і raw benchmark | Однакова повна робота, сирі повтори |
| Self-hosting інженер | SENS реалізація | Доведений bootstrap |
| Критик | Незалежне рев’ю | Відхилити твердження без конкретного доказу |

Фактичні паралельні агенти або агентські CLAIM-и не запускалися; таблиця є розподілом відповідальності, а не удаваним звітом субагентів.

## 7. Джерела

- SENS Contract 12.0: https://github.com/juv4uk/sens/blob/main/contracts/language-contract-12.lisp
- SENS CURRENT: https://github.com/juv4uk/sens/blob/main/CURRENT.md
- SENS AGENTS: https://github.com/juv4uk/sens/blob/main/AGENTS.md
- Core1 self-host audit: https://github.com/juv4uk/sens/blob/main/docs/research/core1-selfhost-audit-2026-12-06.uk.md
- compiler-nucleus vocabulary: https://github.com/juv4uk/sens/blob/main/docs/research/nucleus-vocabulary-2026-12-06.uk.md
- T5M benchmark: https://github.com/juv4uk/sens/blob/main/research/zig-codecs/t5m/RESULTS-2026-10-20.uk.md

**Загальний статус:** карта придатна для архітектурного рев’ю; не доводить завершеного Translator або self-hosted реалізації.


## 8. Уточнення whole-program донорів за #6359

Два джерела є важливішими за попередньо перелічені часткові механізми:

| Джерело | Що воно дає | Межа |
|---|---|---|
| scripts/migrate-three-pass.py | Найповніший історичний behavioral donor: tokenizer/parser AST, Atom/String/Quote/ListNode, global binding collection, Resolver, quote/data context, exact-domain lowering та fail-closed fixtures | Python не лишається production dependency й не стає семантичною владою; кожну поведінку звіряти з Contract 12.0 |
| crates/sens-cli/src/repl.rs, blob 8c99dde8dd830045f00421bb640d6db7588f65ec | Read-only whole-source reference: full-source parse, global DEFINE prepass, imported bindings, lexical shadowing, lambda binder/reference, quote, D2, Text7, numeric/data composition, T5M roundtrip та visible view | Не редагувати через file-level CLAIM #5029; не переносити Rust parser/evaluator у production Zig route |

У repl.rs виявлено Unicode-scalar/D8 CODE-CHAR шлях у string_value_expression; його не можна прийняти як доведений D7 string route. Це окремий falsifier до повної рядкової parity.

### Canonical source-profile correction

Чинний owner block CURRENT.md `OWNER-UKR-DECIMAL-T5M-20261018` скасовує нижчі історичні формулювання про заборону десяткового людського вводу. Активна source projection (`crates/sens/src/source_projection.rs`, blob `625f24daf78b8fc584ec021b8b716fb8810ad692`) допускає знакові десяткові цілі з D12-first exact width та exact decimal/rational forms із українською комою й експонентою. `exact_source_rational` нормалізує кому/експоненту; `project_rational` переводить чисельник і знаменник у спільний exact D12+ width і формує admitted D5 `частка`, без host float. Сирі machine literals `#d/#b/#q2` та tagged wire forms не є людськими числами. Окреме slash-літерал написання `3/4` не слід вважати admitted без reader witness.
