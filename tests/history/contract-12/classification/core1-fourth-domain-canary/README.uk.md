# Класифікація C12 fixture-підкаталогу core1-fourth-domain-canary

## Межа роботи

Цей зріз класифікує лише три fixture-шляхи з незмінного source snapshot PR #6644:

- `tests/fixtures/core1-fourth-domain-canary/fourth.lisp`
- `tests/fixtures/core1-fourth-domain-canary/fourth`
- `tests/fixtures/core1-fourth-domain-canary/fourth.sens`

Source commit: `f112b3e35e26133792530a102b0f85685cde97a1`.
Архівні копії зараз доступні у відкритій draft-гілці PR #6644, а не в `main`.
Класифікація не змінює вихідні fixture, workflow, runtime, таблиці чи CI.

## Що підтверджено

- У `fourth.lisp` збережене людське SENS/Lisp-джерело; його blob SHA та байтовий розмір звіряються з `migration-map.tsv`.
- Extensionless `fourth` — ASCII-представлення бітових/доменних слів. Його blob відрізняється від `.lisp` та `.sens`; це не незалежний тест.
- `fourth.sens` — фізичний T5 fixture. Snapshot Git tree та migration map фіксують його як 47 байтів. Історичні вимірювальні документи від 12.10.2026 наводять для нього 71 слово, 163 логічні біти та 376 T5-бітів. Це лише вимір запису, не квитанція виконання або доказ семантичної еквівалентності.
- `fourth.lisp` згадується в `docs/translator/DOMAIN-USAGE.tsv` як використання D2/D3 та в `tests/translator/coverage-baseline.txt`. Ці записи не встановлюють invocation або результат тесту.

## Історичний harness та межа виконання

З source tree відомий `research/paused-actions/20261011/core1-fourth-domain-canary.yml`. Він не лежить у `.github/workflows`, тому це paused research action, а не доказ активного CI gate. У ньому описані два кроки:

- `python3 -m unittest discover -s tests -p 'test_core1_fourth_domain_canary.py' -v`
- `cargo test -p sens --test core1_fourth_domain_canary`

Однак `tests/test_core1_fourth_domain_canary.py` та `crates/sens/tests/core1_fourth_domain_canary.rs` відсутні в повному незмінному source tree `f112b3e35e26133792530a102b0f85685cde97a1`. Тому ці команди є лише записаним наміром harness; їх фактичний запуск на цьому source snapshot, test names, assertions, runner/toolchain, run id, job, conclusion та raw logs — **НЕ_ПЕРЕВІРЕНО**.

Ім'я canary і вкладені форми джерела не дають підстави вигадувати expected value, приписувати точну D4 identity чи оголошувати закон доведеним. Потрібне відновлення відсутнього harness/provenance або незалежний SENS positive/negative witness.

## Статуси

- Source provenance та три fixture blobs: збережені в draft snapshot PR #6644; не вважати snapshot інтегрованим у `main`, доки #6644 не буде злито.
- Fixture role: класифіковано за наявною структурою файлів і згадками в історичних джерелах.
- Історичне виконання: **NOT_VERIFIED**.
- C13 replacement witness і exact-head CI: **NOT_VERIFIED**.
- Архівний стан: snapshot-only; не `HISTORICAL`.
- Coverage: **NOT_VERIFIED**; це не дозвіл вимикати C12 gates.

## Перевірки класифікації

Структурно звірено три source paths, blob SHA та bytes у source tree та `migration-map.tsv` PR #6644. Порівняно посилання з translator coverage/domain usage і paused research workflow. Жоден тест не запускався цим документаційним зрізом.

## Handoff

SENS capability: окремо збережене джерело/фізичний fixture для історичного Core1 fourth-canary.
Implementation substrate: SENS/Lisp projection + physical T5 carrier; harness-референси — Python та Rust у paused action, їхня наявність як тестових source files не підтверджена.
Strategic status: MIGRATION / historical evidence only.
Semantic authority: Contract 12.0 та ратифіковані domain sources; Contract 13 лишається proposal.
Host dependency: старий описаний harness потребував Python unittest та Rust Cargo, але його source files не знайдено у snapshot.
Migration path: встановити первинний invariant, точні очікувані значення/відмови та source-level harness; потім створити незалежні C13 SENS свідки.
Exit criteria: точний positive/negative SENS execution, exact-head CI receipts, доведена фізична парність; жодного cutover цим PR.
