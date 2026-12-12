# Класифікація UTF-8 semantic-свідків C12

**Охоплення:** 12 шляхів у snapshot #6644 (source commit f112b3e35e26133792530a102b0f85685cde97a1): чотири source-пари закон/мутант, дві фізичні .sens пари та дві пари extensionless bit-view. Це окремий підкаталог класифікації; джерела й migration-map PR #6644 не змінюються.

## Що встановлено

- utf8-boundary-laws.lisp / utf8-boundary-mutant.lisp перевіряють межі байта й continuation range. Runner scripts/execute_changed_lisp_t5m.sh має явний binding-source до lib/utf8.lisp для цієї пари.
- utf8-quotient-laws.lisp / utf8-quotient-mutant.lisp перевіряють точні D24+ quotient/remainder; runner так само підвантажує lib/utf8.lisp.
- utf8-numeric-foundations-law.lisp / utf8-numeric-foundations-mutant.lisp перевіряють іменовані числові основи; runner має для них binding-source lib/utf8.lisp.
- utf8-direct-d1-law.lisp / utf8-direct-d1-mutant.lisp мають same-stem .sens фізичні файли та extensionless 234-байтові перегляди. Зміст blob SHA та розміри зафіксовано, але окремий binding-source case для цих двох .lisp не знайдено в поточному runner. Тому ні pairing, ні виконання цієї пари не зараховано.
- scripts/ci-select-changed-t5m-lisp.sh містить direct-D1, boundary та quotient source names; важкий шлях .github/workflows/ci-heavy.yml доступний лише через ручний workflow_dispatch, а не як звичайний PR/push-gate.
- Автоматичний scripts/prove-repl-semantic-corpus.sh не перелічує жодного з цих UTF-8 source files і прямо позначає extended semantic coverage як NOT_VERIFIED.
- docs/translator/DOMAIN-USAGE.tsv на поточному main має ERROR:UnresolvedCallHead для boundary, quotient та direct-D1 Lisp-файлів; numeric foundations показує доменні залежності, але це саме по собі не доводить execution.

## Межі доказу

tests/semantic/README.md описує повне пряме/парне/автономне проходження boundary/quotient, але без exact-head run ID, job, head SHA, raw output та logs це залишається документаційною заявою, а не перевіреним CI receipt. Поточний runner для boundary/quotient/numeric запускає T5M pair і, коли standalone доступний, порівнює paired та standalone outputs; у ньому не знайдено окремої перевірки очікуваного D1 результату для цих UTF-8 файлів. Парність двох однакових неправильних результатів не є доказом закону.

Отже всі 12 шляхів мають INVENTORIED, а ci_run, conclusion, log_digest, replacement_path, replacement_sha та coverage_state — NOT_VERIFIED. Не встановлено HISTORICAL, REPLACEMENT_VERIFIED чи CUTOVER_DONE. Наявність .sens та bit-view не підтверджує round-trip, самостійне виконання або D1 verdict.

**Наступна технічна перевірка, не виконана тут:** у #6740 перевірити SENS host parity на exact corpus; окремо — зробити runner-route для direct-D1 laws явним, закріпити expected verdicts у SENS-owned laws/negative pairs, та отримати exact-head фізичні CI receipts для всіх чотирьох пар. Не змінювати lib/utf8.lisp, production T5M route, release gates або ратифіковані таблиці у межах цього inventory.
