# Критичний шлях SENS ↔ CML — Contract 12.0

**Дата знімка:** 2026-12-07 ≈ 04:15 EET  
**Роль:** операційна черга злиття / виправлення червоного; не релізний claim.

## Межі влади (не змішувати)

| Шар | Хто власник | Статус на знімку |
|---|---|---|
| Семантика мови, домени, Contract 12.0 | **SENS** | чинний на `main` |
| Inventory `cml-export-1` (поверхні/ролі) | SENS producer → CML vendor | byte-sync був; перевіряти digest guard |
| Typed `compiler-semantic-input/1` | окремий контракт | не дорівнює export inventory |
| Root AST/IR/backend compiler path | **CML** | ще **не** повний Contract-12 consumer |
| Build pin `external/sens` | CML | історично 11.8 (`d0787a40…`) до порту root |

**Заборонено:** підняти `supported-pin` / `build-source` на 12.0 і оголосити «CML supports Contract 12», поки root pipeline не приймає exact `DomainIdentity` + proof/law і не пройде exact-head CI.

## Що вже є на SENS `main` (важливо для CML)

1. `lib/surface/semantic-registry.flat.lisp` — плоска статична проєкція для `build.rs` (після merge flat-registry).
2. Канонічні `lib/domains/d1.lisp`…`d11.lisp`.
3. Contract 12.0 / `contracts/language-contract-12.lisp`.
4. Координаційний `knowledge/agent-discoveries.lisp` — **не** виконуване джерело mint.

## Червоне / відкрите (пріоритет)

### SENS

| PR | Тема | Дія |
|---|---|---|
| [#6509](https://github.com/juv4uk/sens/pull/6509) | digest `render_forms_block` vs зовнішні `)` | Дочекатись **exact-head** green; не зливати draft із нестабільним mergeable |
| [#6513](https://github.com/juv4uk/sens/pull/6513) | TSV exact-domain export для compiler consumers | Inventory only; зелений CI → merge як transport helper |
| [#6511](https://github.com/juv4uk/sens/pull/6511) | SHA-pinned skip non-program mint | Знімає RED mint на `agent-discoveries.lisp` |

### CML

| PR | Тема | Дія |
|---|---|---|
| [#710](https://github.com/juv4uk/cml/pull/710) | `build.rs` читає `semantic-registry.flat.lisp` | **Розблоковано наявністю flat на SENS main** → оновити gitlink pin → CI |
| [#711](https://github.com/juv4uk/cml/pull/711) | `Cargo.lock` ↔ pin 11.8 | C2 був RED (run `47732729337`); виправити failure, не лише lock |
| [#714](https://github.com/juv4uk/cml/pull/714) | `sens::sid!` → compat shim | Branch-create policy **failed**; потрібен дозволений канал гілки |
| [#709](https://github.com/juv4uk/cml/pull/709) | rustfmt `sens_legacy_identity` | Вузький fmt fix |

## Рекомендована черга (один writer на шар)

1. **SENS mint CI:** злити/довести #6511 (або еквівалент на main), щоб координаційний `.lisp` не ламав Lisp→SENS mint.  
2. **SENS export integrity:** #6509 тільки після exact-head PASS (live producer = artifact + FNV).  
3. **SENS domain inventory (опційно паралельно):** #6513.  
4. **CML build unlock:** #710 + pin `external/sens` на SHA, де є `semantic-registry.flat.lisp`.  
5. **CML lock/toolchain:** #711 до зелених **обох** `c2-executable` jobs.  
6. **CML sid callsites:** #714 після зняття branch-create failure.  
7. **Лише потім:** вертикальні зрізи DomainIdentity / backend; підняття `supported-pin` на 12.0.

## Субагенти

У цьому середовищі **немає** інструмента spawn субагентів / WSM bus. Координація — через:

- цей документ;
- `knowledge/agent-discoveries.lisp` (поле `agent` обов’язкове);
- exact Git SHA + CI run id.

Не стверджувати «субагенти запущено», якщо процес не стартував.

## Критерій «синхронізація готова» (вузький)

- [ ] SENS mint не падає на coordination files  
- [ ] `sens-cml-export.contract` ≡ CML vendor artifact (guard script PASS)  
- [ ] CML `build.rs` читає flat registry з pinned SENS без panic  
- [ ] C2 dual clean-run green на тому ж SHA, що merge  

## Критерій «Contract 12 compiler support» (широкий — ще НІ)

- Root path: reader → AST → IR → backend на exact DomainIdentity  
- Немає silent SID8 identity projection у production path  
- `compatibility.lisp`: status ≠ `upgrade-required` лише після доказів  
- Позитивні й негативні свідки (stale proof, unsupported identity, mechanism blocked)

---

*Знімок для агентів. Оновлювати SHA/PR після кожного exact-head результату.*
