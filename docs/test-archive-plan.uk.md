# План історизації тестів під час переходу на SENS Contract 13

**Статус: операційний план · не означає виконане переміщення чи cutover.** Contract 12.0 залишається чинною нормативною владою до окремої ратифікації Contract 13.

## Мета

Тести Contract 12 перестають бути нормативною acceptance-владою для Contract 13, але жоден старий тест, fixture, журнал або вимір не знищується. Вони переходять до історії зі збереженням точного походження. Новий контракт має власну незалежну тестову систему, яка перевіряє мову SENS, а не лише bootstrap-механізми Rust/Zig чи фізичний T5M.

## Принципи

1. **Не видаляти доказ.** «Мусорник історії» означає історичне зберігання, а не стирання.
2. **Спочатку знімок, потім переміщення.** Для кожного старого набору зберегти source SHA, точний код, fixtures/corpus, команди, версію середовища/toolchain, результати, логи CI та їх provenance.
3. **Кожен інваріант має наступника.** Старий тест не архівується й не вимикається, доки не визначено Contract 13 requirement і не додано незалежний replacement witness.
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
legacy_path	legacy_kind	contract	invariant_id	source_sha	fixtures	command	environment	ci_run	conclusion	log_digest	provenance	c13_requirement	replacement_path	replacement_sha	migration_state
```

Допустимі стани міграції:
- INVENTORIED — тест знайдений і класифікований;
- SNAPSHOTTED — точний код, fixtures, команда й provenance збережені;
- REPLACEMENT_DRAFT — визначено новий C13 witness;
- REPLACEMENT_VERIFIED — новий witness пройшов на exact SHA;
- HISTORICAL — старий тест збережений в історії й більше не є C13 gate;
- NOT_VERIFIED — відсутній доказ, неоднозначність або невідома залежність.

Статус HISTORICAL не може присвоюватися без SNAPSHOTTED і REPLACEMENT_VERIFIED.

## Нові обов'язкові C13-свідки

Для кожного доменного запису: exact (domain, width, bits), унікальність ключа, валідність поверхонь, signature, law/proof, dependency closure, provenance та незалежні стани ratified/resident/callable/implemented/executable/admitted.

Для self-reader: SENS-програма читає реальний канонічний Language Image, перевіряє schema/digest/ключі/залежності, витягає саме definition з таблиці, виконує його та перевіряє позитивні й негативні випадки. Rust test harness може запускати цю перевірку, але не може підміняти SENS reader/parser власним розбором таблиці.

Для Translator: одна повна людська проєкція → один логічний ProgramTritStream або одна структурована помилка; збереження повної S-expression структури та exact domain identity; жодного partial output, byte-per-trit, per-token/per-word carrier або T5M у новому логічному контракті.

Для Compiler: реальна SENS-програма → standalone executable → фактичний запуск → порівняння structured value/error з незалежним SENS semantic oracle. Парсер потоку, IR dump, object file без запуску чи backend request не є проходженням.

Для portability: той самий Language Image digest і спільні fixtures на host та embedded target; фактичний ESP32 proof позначається окремо від емуляції.

## Послідовність виконання

1. Інвентаризувати всі Contract 12 test/workflow/fixture/benchmark входи й прив'язати до exact source SHA.
2. Зняти незмінні snapshot-и з сирими логами, командами, середовищем та digest-ами.
3. Зафіксувати кожен інваріант у migration-map.tsv і призначити його власнику відповідного C13 контуру.
4. Додати C13 replacement witness до нового набору; спершу довести його на поточному production коді або окремому proposal шляху.
5. Після exact-head PASS і перевірки еквівалентного покриття позначити старий набір HISTORICAL та прибрати його з normative C13 acceptance.
6. Лише після ратифікації Contract 13, повної карти й затвердженого cutover змінити production CI gates та перемістити старі копії в tests/history/contract-12/.

## Заборони до ратифікації та cutover

- Не видаляти й не перейменовувати старі тести/fixtures/workflows так, щоб втрачався їхній історичний шлях.
- Не вимикати Contract 12 gates лише через те, що новий тест має зелене локальне виконання.
- Не називати невиконаний/пропущений крок PASS; SKIPPED, NOT_RUN і NOT_VERIFIED залишаються різними станами.
- Не залишати T5M production default, маскуючи його під ProgramTritStream; але й не ламати поточний Contract 12 route до ратифікованого cutover.
- Не об'єднувати кілька різних старих законів в один новий тест без явної карти відповідності.

## Поточний стан

На момент створення плану Contract 13 не ратифіковано; жоден загальний архівний cutover не завершено; C12 production gates активні. Перші D1/D4 .sx файли є прототипами, D2/D3 та повний D1–D11 Language Image ще не доведені. Новий D4 file-read witness і людський lookup проходять перевірку на exact-head CI; старі набори залишаються активними до replacement evidence.

Цей документ визначає порядок і вимоги, але не стверджує, що архівація чи заміна вже виконана.