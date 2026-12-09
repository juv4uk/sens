# План історизації тестів під час переходу на SENS Contract 13

**Статус: операційний план · не означає виконане переміщення чи cutover.** Contract 12.0 залишається чинною нормативною владою до окремої ратифікації Contract 13.

## Мета

Тести Contract 12 перестають бути нормативною acceptance-владою для Contract 13, але жоден старий тест, fixture, журнал або вимір не знищується. Вони переходять до історії зі збереженням точного походження. Новий контракт має власну незалежну тестову систему, яка перевіряє мову SENS, а не лише bootstrap-механізми Rust/Zig чи фізичний T5M.

## Принципи

1. **Не видаляти доказ.** «Мусорник історії» означає історичне зберігання, а не стирання.
2. **Спочатку знімок, потім переміщення.** Для кожного старого набору зберегти source SHA, точний код, fixtures/corpus, команди, версію середовища/toolchain, результати, логи CI та їх provenance.
3. **Історизація й доказове покриття — різні осі.** Після точного snapshot та класифікації старий тест може отримати HISTORICAL і бути збережений в архіві; це не означає, що його інваріант уже доведений Contract 13. Без нового позитивного/негативного witness coverage залишається NOT_VERIFIED.
4. **Не переносити старе трактування як нову семантику.** T5M packing/round-trip, legacy IDs, Rust/Zig parser behavior та host registries можуть залишитися історичними/mechanism tests, але не автоматично стають C13 language laws.
5. **Невідоме лишається невідомим.** Немає exact SHA, сирого результату чи provenance — статус NOT_VERIFIED, а не PASS.
6. **Один CI workflow.** Зберігаємо один .github/workflows/ci.yml; він оркеструє короткі перевірки. Команди та логіка живуть у перевірюваних scripts/Make targets, а YAML не містить доменної семантики.

## Цільова структура історії

Після затвердження міграційної карти та збереження доказів історичні копії групуються за первісним контрактом:

```text
tests/history/contract-12/
  language/
  domain-tables/
  reader/
  translator/
  compiler/
  transport-t5m/
  security-resource/
  repl-host/
  ci-workflows/
  benchmarks/
```

Нові перевірки Contract 13 зберігаються окремо:

```text
tests/contract-13/
  domain-image/
  self-reader/
  definitions/
  translator-whole-program/
  compiler-executable/
  portability/
  security-resource/
```

Це цільова класифікація, а не команда негайно перемістити файли. Скрипти, workflow і benchmark-и, що зараз лежать поза tests/, відображаються в migration map зі своїм первісним шляхом; оригінальні шляхи фіксуються в архівному manifest.

## Migration map

Один файл tests/history/migration-map.tsv має містити по одному рядку на кожен старий інваріант або окрему групу еквівалентних тестів. Мінімальні колонки:

```text
legacy_path	legacy_kind	contract	invariant_id	source_sha	fixtures	command	environment	ci_run	conclusion	log_digest	provenance	c13_requirement	replacement_path	replacement_sha	migration_state	coverage_state
```

Стани архівації/міграції та покриття фіксуються окремо.

**Архівація:**
- INVENTORIED — тест/гейт знайдений; шлях, тип і ймовірна точка запуску зафіксовані.
- SNAPSHOTTED — збережені точні байти/blob SHA, fixtures, команда, середовище, raw logs та provenance.
- HISTORICAL — snapshot розміщений у tests/history/contract-12/**, має незмінний source path/SHA і більше не видається за Contract 13 acceptance.
- NOT_VERIFIED — походження, виклик або вміст snapshot не вдалося підтвердити.

**Нове C13-покриття:**
- REPLACEMENT_DRAFT — визначено новий незалежний C13 witness.
- REPLACEMENT_VERIFIED — witness пройшов на exact SHA; позитивні й негативні випадки зафіксовані.
- COVERAGE_NOT_VERIFIED — старий тест уже HISTORICAL, але його інваріант ще не доведений новим свідком.
- CUTOVER_DONE — owner-approved production cutover виконаний після повного покриття та ратифікації.

HISTORICAL вимагає щонайменше SNAPSHOTTED, але не вимагає REPLACEMENT_VERIFIED: архівування не повинно блокуватися браком нового доказу. Водночас HISTORICAL ніколи не означає PASS; без replacement witness coverage_state=NOT_VERIFIED. Старий C12 gate, якщо його ще потрібно запускати для перевірки незміненого C12 production маршруту, має бути явно позначений як окремий C12 compatibility/migration run, а не як C13 acceptance і не як прихований крок нового default CI.

## Нові обов'язкові C13-свідки

Для кожного доменного запису: exact (domain, width, bits), унікальність ключа, валідність поверхонь, signature, law/proof, dependency closure, provenance та незалежні стани ratified/resident/callable/implemented/executable/admitted.

Для self-reader: SENS-програма читає реальний канонічний Language Image, перевіряє schema/digest/ключі/залежності, витягає саме definition з таблиці, виконує його та перевіряє позитивні й негативні випадки. Rust test harness може запускати цю перевірку, але не може підміняти SENS reader/parser власним розбором таблиці.

Для Translator: одна повна людська проєкція → один логічний ProgramTritStream або одна структурована помилка; збереження повної S-expression структури та exact domain identity; жодного partial output, byte-per-trit, per-token/per-word carrier або T5M у новому логічному контракті.

Для Compiler: реальна SENS-програма → standalone executable → фактичний запуск → порівняння structured value/error з незалежним SENS semantic oracle. Парсер потоку, IR dump, object file без запуску чи backend request не є проходженням.

Для portability: той самий Language Image digest і спільні fixtures на host та embedded target; фактичний ESP32 proof позначається окремо від емуляції.

## Послідовність виконання

1. Провести повний execution census: окремо test functions/inline modules, workflow jobs/conditions/reusable calls, скрипти, fixtures, golden files і benchmarks. Path inventory сам по собі не доводить, що файл виконується.
2. Зняти незмінні snapshot-и: точний blob SHA/bytes для кожного джерела, fixtures, команду, pinned toolchain/environment, raw logs, run URL та provenance.
3. Копіювати підтверджені C12 джерела в tests/history/contract-12/** без зміни оригінальних байтів; записати source path/SHA і archive path у manifest та migration-map. Не видаляти доказів.
4. Для кожного старого тесту класифікувати інваріанти як semantic, security/resource, portability, transport-only або mixed; невідоме позначити NOT_VERIFIED. Призначити C13 requirement і write-set власнику відповідного lane.
5. У tests/contract-13/** створити незалежні positive/negative/resource witnesses. Після exact-head PASS позначити лише відповідне coverage_state=REPLACEMENT_VERIFIED; інше лишається COVERAGE_NOT_VERIFIED.
6. Позначити архівну копію HISTORICAL після SNAPSHOTTED + provenance/classification, не чекаючи replacement proof. Це прибирає старий тест з C13 acceptance, але не робить його інваріант доведеним.
7. Лише після повного replacement coverage, exact-head CI, owner ratification і явного cutover-рішення змінити production CI/defaults та перемкнути C12/T5M consumers. До того C12 production route зберігається; якщо його старі checks запускаються, вони позначаються як C12 compatibility, а не C13 PASS.

## Заборони до ратифікації та cutover

- Не видаляти й не перейменовувати старі тести/fixtures/workflows так, щоб втрачався їхній історичний шлях.
- Не вимикати Contract 12 gates лише через те, що новий тест має зелене локальне виконання.
- Не називати невиконаний/пропущений крок PASS; SKIPPED, NOT_RUN і NOT_VERIFIED залишаються різними станами.
- Не залишати T5M production default, маскуючи його під ProgramTritStream; але й не ламати поточний Contract 12 route до ратифікованого cutover.
- Не об'єднувати кілька різних старих законів в один новий тест без явної карти відповідності.

## Поточний стан

На main@34dc539 Contract 13 не ратифіковано, C12 production route лишається чинним. PR #6638 — draft path census із 3 782 candidate paths, усі позначені NOT_CLASSIFIED; він не є повним execution census і не означає, що старі тести вже архівовані. PR #6643 фіксує quote/data-role регресію, а C13 witness 7ac4116 демонструє one-expression послідовне завантаження core4.lisp поверх C12 bootstrap; повний self-reader усе ще зупиняється на Latin metadata поза D7; див. docs/contract-13/QUOTE-AND-LATIN.uk.md. Жоден старий тестовий корпус ще не перенесений у завершений tests/history/contract-12/**, жоден C12 gate не позначений replacement-verified.

Наступний крок — не масове blind move: спершу доповнити census до фактичних invocation/inline-test зв'язків і зберегти точні bytes/logs; потім архівувати копії пакетами з migration-map, незалежно від стану C13 coverage. Не вважати NOT_CLASSIFIED path candidate активним тестом або доведеним інваріантом.

Цей документ визначає порядок і вимоги, але не стверджує, що архівація чи заміна вже виконана.

Починаючи з main@34dc539, C13 conformance винесено в окремий `contract13-language` CI job, незалежний від C12 `safety_cost_baseline`. Job має власний exact-SHA checkout/retention guard і запускає чотири C13 Rust targets та `zig test translator.zig`; `cargo test --no-fail-fast` не зупиняє запуск інших цілей після першого RED. Це робить C13 результат видимим, навіть коли C12 compatibility job падає, але не є архівацією старих тестів і не дає автоматичного C13 PASS. Перший exact-head run — [48238806729](https://github.com/juv4uk/sens/actions/runs/48238806729), на момент checkpoint ще IN_PROGRESS.
