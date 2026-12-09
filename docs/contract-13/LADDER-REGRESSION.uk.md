# Регресія драбини: від нуля означень до 988

*9 грудня 2026 р. · історія проблеми та поточний стан · Contract 13 не ратифіковано*

## Початкова регресія

Під час генерації всіх `.sx` з попередніх джерел було втрачено чотири виконувані D4 `def`. Виявилося, що вони були лише в тодішньому `d4.sx`; у `d4.lisp` їх не було. Коміт повної генерації `b4e4fedb` відтворив порожні `(def ())` без помилки генератора — помилковим був сам ланцюг походження даних.

Цей випадок показав важливий принцип: перевіряти лише кількість рядків або `semantics` недостатньо. Якщо визначення зникає, таблиця перестає бути виконуваним образом мови.

## Відновлення D4

Чотири композиційні визначення повернуто через явний тимчасовий overlay:

| Ідентичність | SENS-native тіло |
|---|---|
| D4:0110 | `(решта (перше x))` |
| D4:0111 | `(решта (решта x))` |
| D4:1000 | `(перше (перше x))` |
| D4:1001 | `(перше (решта x))` |

Міграційний ланцюг: `lib/domains/semantics/d4.yaml` → `lib/domains/d4.yaml` → `lib/domains/d4.sx` (коміти `8955febc`, `c9935b43`, `d2cc043c`). Це не було перенесенням у `d4.lisp`: файл і зараз не містить цих `def`. Overlay зберігається як тимчасовий migration/provenance input, не як Contract 13 semantic authority.

## Розширення родини Lisp-композицій

PR #6634 (`13222799`) додав 984 похідні визначення родини `c[ad]+r` у D5, D6, D8, D9, D10 і D11. Формула механічна й композиційна:

```text
a → перше
d → решта
caddr → (перше (решта (решта x)))
```

| Домен | Кількість нових визначень |
|---|---:|
| D5 | 8 |
| D6 | 16 |
| D8 | 64 |
| D9 | 128 |
| D10 | 256 |
| D11 | 512 |
| **Разом** | **984** |

Разом із чотирма D4 композиціями маємо **988 непорожніх `def`** у 2,558 серіалізованих рядках. D7 не входить до цієї родини, бо є окремим Text7-доменом. D11 залишається частковим доменом: 512 із 2,048 координат.

`scripts/derive_ladder_definitions.py` витягує англійську projection `c[ad]+r` і механічно будує вкладені SENS `перше`/`решта`. Це генератор міграційних даних, не частина runtime. `scripts/domains_yaml_to_sens.py` зберігає вже наявні `.sx` definitions, якщо відповідне YAML-поле порожнє; отже нинішній source/provenance ланцюг ще має приховану залежність від попереднього `.sx` стану. Потрібен детермінований canonical authoring flow для одного SENS-readable Language Image.

## Regression gate

PR #6636 (`15cba2a5`) додав у єдиний `.github/workflows/ci.yml` крок:

```sh
python3 scripts/derive_ladder_definitions.py --check
```

Поточна квитанція цього скрипта зафіксована в PR #6636:

```text
заповнено: 0, уже мали визначення: 988
LADDER-DEFINITIONS-OK
```

Цей gate ловить зникнення вже наявних похідних означень. Він **не** доводить, що кожен `def` має закон, proof, exact dependencies або admission; це окремі вимоги Domain Table 2.

## Виконувані свідки Contract 13

У `crates/sens/tests/contract13_domain_tables.rs` є незалежна перевірка, що:

- чотири D4 bodies виконуються з рядків таблиці;
- три поверхні `друге` / `cadr` / `CADR` ведуть до однієї D4:1001 операції;
- невідомі ключ і назва не створюють операцію, а повертають точний D1 результат «ні»;
- усі 11 `.sx` є одним parseable S-expression;
- публічний SENS file-read шлях читає D4 `.sx`, дістає `def` і виконує його;
- тест `c13_all_984_derived_cadr_family_definitions_match_their_projection_paths` виконує 984 реальні SENS `def` та порівнює результат із незалежним oracle шляху `a=left`, `d=right`.

Перший oracle для 984 тіл неправильно очікував листок і для коротших селекторів. Коміт `c1aaea1c` виправив його: якщо selector має меншу глибину за fixture tree, очікується повне вибране піддерево. Exact-head run `48218205781` на цьому тесті завершився RED раніше на FS bootstrap, тож 984 runtime свідок ще не має PASS.

## Поточний FS/file-reader стан

`sens-host` тепер повертає transport status як звичайний `Value::String` (`decoded`/`rejected`), а `lib/fs.lisp` перевіряє прямий рядковий літерал `"decoded"` без зайвого `(як-є ...)`. Це усуває конфлікт між host `Symbol` і D2/W7 quoted-name frame. Фізичну бібліотеку `lib/fs.sens` перекарбовано commit `81e505b6` після source fix `3e121e05`.

Звичайний CI на старішому SHA `c1aaea1c` ще показав `eq expects two atoms` на попередній парній/quoted редакції; тому він не доводить новий FS протокол. Exact-head workflow `48218445390` також checkout-нув SHA до нового mint. Потрібен наступний CI запуск на SHA з `lib/fs.sens` від `81e505b6`, який включить і dedicated C13 test target.

## Межі висновку

988 — це структурна кількість тіл, не кількість ратифікованих, доведених чи callable операцій. Для кожного запису все ще потрібні exact `(domain,width,bits)`, signature, law/proof, dependency closure, primitive-vs-derived kind, незалежні стани ratified/resident/callable/implemented/executable/admitted, resource/capability bounds і provenance digest. Невідоме лишається `NOT_VERIFIED`.

Contract 12.0 залишається production authority. T5M не видаляється й не перемикається до історії раніше ратифікації Contract 13, повного standalone compiler parity та явного cutover. Старі тести не видаляються; їхня історизація керується `docs/test-archive-plan.uk.md`.