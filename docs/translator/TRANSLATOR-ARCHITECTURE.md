# Мінімальна архітектура SENS Translator

**Статус:** пропозиція для рев’ю; не ратифіковано  
**База:** SENS Contract 12.0, HEAD f0951a1ea8aa3ae8058e137a47683863d1447770  
**Відповідальний:** архітектор SENS; перевірка — Zig-інженер і незалежний критик

## 1. Призначення

**SENS Translator** — детермінований механізм структурної трансляції повної людської програми SENS у послідовність точних доменних слів і D2 структурних маркерів, визначених чинним SENS Contract.

Він читає людську проєкцію, перевіряє синтаксичну структуру й контекст ролі, зіставляє дозволені написання з точними доменними координатами та випускає canonical exact words. Для фізичного файла окремий T5M writer перетворює цю послідовність на .sens.

Translator не компілює, не виконує, не обчислює, не оптимізує, не переписує алгоритм, не призначає доменну семантику та не вирішує runtime-callability. Успішна трансляція identity не надає дозволу виконувати її.

## 2. Межі

~~~
Людський .lisp / UTF-8 source
          |
          v
+---------------------------------------+
| SENS Translator                       |
| scanner + structural frames          |
| exact surface lookup                  |
| source-value projection                |
| exact word emitter                    |
+---------------------------------------+
          |
          v
CanonicalProgram = ordered exact words
                   + D2 structural words
          |
          +----------------------------+
          |                            |
          v                            v
Independent canonical reader       T5M physical writer
AST / structural parity            5 trits per byte
                                       |
                                       v
                                 physical .sens
~~~

Translator і T5M writer — різні модулі та різні критерії приймання. T5M не розбирає source і не встановлює семантику; Translator не реалізує physical byte packing удруге.

## 3. Вхід

Початковий профіль:
- повний UTF-8 source buffer однієї програми;
- явно вибраний projection profile;
- чинні domain tables та source grammar;
- явні resource limits.

Перший прототип приймає одну програму цілком як одну транзакцію. Внутрішнє читання chunks допустиме, але результат не публікується частково.

Без окремого доказу не включати:
- історичні SID8/Sens8/Function8 і неявне підняття W8 у D8;
- виведення домену з довжини, ASCII або байтового значення;
- довільні aliases, не допущені активною поверхнею;
- неперевірені D10/D12+ форми;
- автоматичний fallback в інше фізичне сімейство.

## 4. Вихід та ідентичність

Логічний вихід — упорядкована послідовність exact words. Кожне слово зберігає:
1. точний домен;
2. точну ширину;
3. точний бітовий payload із провідними нулями;
4. source span як діагностичні метадані, не частину мовної ідентичності.

Голий u8/u16 не є повною ідентичністю. Однаковий payload у різних доменах не ототожнюється.

Фізичний T5M — окремий крок:
- T5M — default .sens carrier;
- 5 тритів групуються в байт base-3, оскільки 3^5 = 243;
- трит 2 є міжсловним роздільником;
- хвіст і фізичні межі перевіряються без вгадування;
- поточний Zig T5M writer має cap фізичного файла 4 MiB.

Це опис чинного транспортного механізму, не новий wire law.

## 5. Мінімальна внутрішня модель

Пропонована механічна модель, не новий мовний формат:

~~~
CanonicalWord:
    domain
    width
    exact_bits
    source_span

CanonicalProgram:
    ordered_words
    source_digest
    projection_profile_id

Frame:
    kind
    element_count
    pending_head_role
    pending_dot
~~~

Модель не створює нового реєстру доменів, opcode table або codec plugins. Lookup бере чинні authority tables. Callability не кешується як властивість слова.

Повний AST не є обов’язковим. Перевірити, чи вистачить explicit frame stack і прямого emit у bounded output buffer. AST вводити лише за доведеної потреби для коректності або кращої пам’яттєвої поведінки.

## 6. D2 структура

Чинна D2 карта:
- 00 — separator;
- 01 — close;
- 10 — open;
- 11 — dotted-pair marker.

D3 000 — канонічний порожній список; це не D1 false і не D2 separator.

Reader мусить зберігати порядок і кількість елементів, різницю між proper list і dotted pair, quote/data context та source spans. Неправильні open/close, separator, відсутній tail, зайвий tail і неправильна крапка відхиляються.

Quote sugar, рядки, коментарі й літерали мусять зберігати поведінку, яку дозволяє чинний reader. Її не змінюють під зручність Zig. Джерела тестів: parser.rs, canonical_reader.rs і lib/codec-d2.lisp.

## 7. Точне зв’язування surface names

- Написання береться лише з активних domain tables і в дозволеній ролі.
- Lookup повертає domain + width + bits, а не лише числове значення.
- Quoted/data позиції залишаються даними за законом reader.
- D7 — текст/дані, не загальна callable поверхня.
- Історичний W8 token не стає D8 за довжиною.
- D8/D9 та ширші координати допускаються лише через чинний source projection і concrete admission path.
- Невідомі, неоднозначні або заборонені голови відхиляються; fallback не копіює їх мовчки як нові функції.

Translator встановлює exact identity, але не runtime-callability.

## 8. Числові source values

Математичні значення належать D12+ і залишаються точними. ProgramTranslator повторно використовує чинний source_projection.rs (blob 625f24daf78b8fc584ec021b8b716fb8810ad692); host float не може замінити exact values.

Поточна поведінка source projection, яку Zig implementation має відтворити:
- signed decimal integers, зокрема 12 та -1, проєктуються від D12 до найменшої потрібної exact width;
- українські decimal values із комою та exponent, зокрема 1,25, нормалізуються як exact rational без host float;
- чисельник і знаменник проєктуються у спільну потрібну D12+ ширину, а числова композиція використовує admitted D5 частка;
- переповнення понад signed D192 не обрізається, не звужується і повертає named error;
- raw machine/tagged forms #d/#b/#q2 не є звичайними human numeric literals і відхиляються;
- пряме slash spelling 3/4 не оголошувати admitted без окремого reader witness.

Це фіксація вже чинної source projection, а не новий numeric law. Positive/negative vectors мають відповідати current parser/source_projection golden tests.

## 9. Детермінованість і канонічність

Для однакового source byte sequence та profile ID exact words і T5M bytes мають бути однаковими незалежно від ОС, архітектури, endianess, locale, allocator address чи hash iteration order.

Whitespace/comments, несемантичні за чинним Reader, не змінюють exact words. Unicode не нормалізується довільно: використовуються точно допущені написання.

Канонізація не означає reordering, constant folding, оптимізацію, alpha-renaming або переписування програми.

## 10. Мінімальний API

~~~
translate_program(source_bytes, profile, limits, allocator)
    -> CanonicalProgram | TranslationError

encode_t5m(canonical_words, output_allocator)
    -> PhysicalSensBytes | TransportError

verify_round_trip(physical_bytes, canonical_words)
    -> ParityResult
~~~

Перший API не приймає execution context чи evaluator callback. Другий не приймає source parser. Третій — переважно перевірочна операція, не обов’язковий runtime pass.

Публічний контракт не фіксує Zig-specific типи чи allocator ABI.

## 11. Проходи, пам’ять і помилки

Ціль, яку треба довести:
- один логічний scanner/parser/emitter pass;
- explicit stack O(max nesting);
- output storage O(number of exact words);
- scratch обмежено найдовшим токеном або numeric conversion;
- не зберігати паралельно дубль AST і byte stream без доказової потреби;
- checked arithmetic для size/offset/count;
- нуль partial output при помилці.

T5M writer окремо може мати preflight + encode pass; це не робить source Translator побайтовим кодеком.

Bounds — механічні quotas, не мовні закони: source bytes, token bytes, nesting, output words, physical file bytes. Перевищення дає named error, не обрізає програму.

Мінімальні error categories:
- invalid UTF-8 / invalid escape;
- invalid token;
- unexpected close / unclosed structure;
- invalid separator/dot;
- unknown/ambiguous surface;
- unadmitted domain/role;
- unsupported numeric form / exact overflow;
- depth/source/output limit;
- allocation failure;
- T5M invalid word/capacity/tail;
- IO/atomic publish failure.

Кожна помилка має stable category ID і source byte span. Повідомлення може змінюватися, category contract — ні.

## 12. Відкриті питання перед ратифікацією

1. Canonical framing для кількох top-level forms.
2. Початковий surface profile: лише укр чи кілька явно обраних aliases.
3. Точне reader conformance для signed integers, comma-decimal/exponent та D12+ rational composition; direct slash form 3/4 потребує окремого reader witness.
4. D10/D12+ physical admission у кожному активному consumer.
5. Stable error IDs та ресурсні квоти.
6. Direct word emitter проти bounded AST.
7. Чи переносити T5M writer у SENS, чи лишити окремим мінімальним physical adapter.

**Відповідальний:** архітектор SENS; питання семантичної влади вирішує лише власник Contract.

## Сумісність зі специфікацією розширення (D11)

Translator **не вводить нових доменів і нових примітивів Core**.

| Потреба | Домен | У замиканні виконавця |
| --- | --- | --- |
| списки | D3 | так |
| арифметика, порівняння | D5 | так |
| текст і символи | D8 | так, але через спадок |
| запис виходу | D9 (`фс-записати`) | **ні** — розширити замикання |

Функції Translator — звичайні визначення програми; кожне мусить кликати поверхню драбини або
нести маркер `; D11-пропозиція: <причина>`.

Межа 4 (формування представлення) пише вихід через **ратифіковану D9-поверхню**, а не через
новий примітив. Деталі — `SENS-SELF-HOSTING-MIGRATION.md` §7.


## 12. Whole-program context і ролі — уточнення за #6359

Це уточнення має пріоритет над попередніми спрощеними формулюваннями, де token → bits виглядав достатнім.

ProgramTranslator є одним зовнішнім викликом для цілої програми. Його accepted pipeline включає source read, global DEFINE/import prepass, lexical scope та binder/reference resolution, quote/data classification, exact domain identity and callability checks, typed whole-program representation, повну валідацію, lowering, physical T5M encode/decode parity та visible exact-bit view.

Typed whole-program representation розрізняє щонайменше:
- ExactDomainCallable;
- BoundNameReference;
- UnresolvedCallHead;
- LexicalBinding і LexicalReference;
- QuotedDatum;
- Text7Datum;
- Numeric/Data composition;
- Structure.

Це ролі й типи проміжного представлення, не нові доменні identity. Невідомий executable head не може пройти як Text7Datum. Параметр lambda та його посилання мають лишитися binding/reference навіть коли написання збігається з доменною surface. QuotedDatum не резолвиться як executable call.

D10/D11 residency саме по собі не доводить callable permission. Translator застосовує тільки чинну SENS authority і concrete admitted mechanism.

### Виправлення source numeric profile

Чинний owner block CURRENT.md `OWNER-UKR-DECIMAL-T5M-20261018` скасовує нижчі історичні формулювання про заборону десяткового людського вводу. Активна source projection (`crates/sens/src/source_projection.rs`, blob `625f24daf78b8fc584ec021b8b716fb8810ad692`) допускає знакові десяткові цілі з D12-first exact width та exact decimal/rational forms із українською комою й експонентою. `exact_source_rational` нормалізує кому/експоненту; `project_rational` переводить чисельник і знаменник у спільний exact D12+ width і формує admitted D5 `частка`, без host float. Сирі machine literals `#d/#b/#q2` та tagged wire forms не є людськими числами. Окреме slash-літерал написання `3/4` не слід вважати admitted без reader witness. ProgramTranslator має повторно використовувати цю source projection, а не окремий спрощений numeric parser. До Zig prototype належить перенести integer, comma-decimal/exponent і rational composition з однаковими boundary/error cases; direct slash-form не додавати без reader witness.

### T5M та один transaction

Typed IR зберігає domain + width + bits до завершення всієї валідації. Лише після цього exact words адаптуються до механічного T5M Word(width,bits), чинний research/zig-codecs/t5m.zig формує фізичний .sens, а результат перевіряється decode round-trip. Видимий extensionless exact-bit view входить до того самого зовнішнього transaction. Часткова публікація заборонена.

Read-only behavioral donor: crates/sens-cli/src/repl.rs blob 8c99dde8dd830045f00421bb640d6db7588f65ec. Файл не редагувати через активний CLAIM #5029.


## 13. Numeric projection handoff — corrected by owner clarification

Чинний owner block CURRENT.md `OWNER-UKR-DECIMAL-T5M-20261018` скасовує нижчі історичні формулювання про заборону десяткового людського вводу. Активна source projection (`crates/sens/src/source_projection.rs`, blob `625f24daf78b8fc584ec021b8b716fb8810ad692`) допускає знакові десяткові цілі з D12-first exact width та exact decimal/rational forms із українською комою й експонентою. `exact_source_rational` нормалізує кому/експоненту; `project_rational` переводить чисельник і знаменник у спільний exact D12+ width і формує admitted D5 `частка`, без host float. Сирі machine literals `#d/#b/#q2` та tagged wire forms не є людськими числами. Окреме slash-літерал написання `3/4` не слід вважати admitted без reader witness.

Current Zig frontend candidate contains an integer-only decimalWord conversion. It must not treat decimal integers as forbidden, and it must not silently accept/approximate comma-decimal or exponent forms as integers. Port the exact SENS source_projection behavior, preserve exact domain/width in typed IR, keep numerator/denominator in a shared numeric domain within one connected D5 expression tree, and test overflow beyond signed D192. Slash-form 3/4 remains unadmitted unless a dedicated reader witness establishes it.
