# Godot × SENS — координаторський статус

**Дата:** 2026-12-10  
**Батьківська задача:** #6655  
**Архітектурний draft:** #6656  
**Знімок main (створення гілки):** `fd2e05f767d1882a5d905c3a03d7e65bdc902cf6`  
**Роль цього документа:** єдина карта потоків і прогалин; **не** друга архітектура.

## 1. Принцип (без змін)

| Так | Ні |
|---|---|
| Логіка в справжніх програмах SENS | transpile → GDScript |
| Виконує `crates/sens` / `sens-embed` | другий evaluator у bridge |
| Godot = рушій, SENS = семантика | API Godot як «нові примітиви» мови |
| `exact bits + domain + admitted law` | identity з назви або ширини |
| Contract 12.0 + CURRENT.md | Contract 13 / Domain Table 2 як чинна влада |

## 2. Карта відкритих потоків (не дублювати write-set)

| Потік | Issue | Типові PR / артефакти | Власник write-set |
|---|---|---|---|
| Parent | #6655 | координація | координатор |
| Arch docs | #6656 | `docs/integrations/godot-sens/*` | draft PR |
| A · G0 API | #6657 | research / smoke | не перетинати |
| B · embedding | #6658 | `G0-EMBEDDING-AUDIT`, `sens-embed` | не дублювати evaluator |
| C · capability | #6659 | `CAPABILITY-CONTRACT`, тести без Godot | не чіпати чужі tests |
| D · editor DX | #6660 | lint / UX docs | G3 не стартувати до G1 |

**Правило:** один файл — один власник. Координатор **не** редагує `integrations/godot-sens/src/` паралельно з відкритими PR на той самий шлях.

## 3. Що вже є на main (інспекція коду)

| Компонент | Стан |
|---|---|
| `crates/sens-embed` C ABI v6 | `session_new`, `register_unary/nullary`, `bind_host_handle`, `eval` (UTF-8 text) |
| Opaque handle | `kind` + `u64` token; raw pointer у SENS **не** передається |
| `integrations/godot-sens/parity/parity.c` | позитив + 3 негативи; **PARITY-OK** = ціль |
| Docs G0/G1/G3/capability | на main під `docs/integrations/godot-sens/` |
| Session thread model | `Rc`/`RefCell` → **main thread only** |

## 4. Критична прогалина (блокує «справжній .sens»)

Коментар на #6658 фіксує:

- поточний ingress читає **UTF-8 текст** і кличе `sens_embed_eval`;
- фізичний `.sens` = **T5M bytes** → Zig decode → `ExactDomainWord` → `PhysicalT5Program::execute`;
- `sens_embed_eval_binary` **серіалізує результат**, а не декодує фізичний носій.

Отже:

| Шлях | Статус |
|---|---|
| Text Lisp projection через embed ABI | scaffold EXISTS (код) |
| Physical T5M `.sens` через embed ABI | **NOT_VERIFIED / MISSING** |
| Godot load + Node mutation | **NOT_VERIFIED** |
| Platform matrix beyond Linux desktop docs | **NOT_VERIFIED** |

### Мінімальний additive proposal (B/C handoff)

Новий C ABI (наступний ABI bump, не ламати v6 без версії):

```text
sens_embed_eval_physical(
  session,
  bytes, byte_len,           // raw T5M
  out_text or structured err
) -> int
```

Внутрішньо **лише**:

1. існуючий Zig transport decode (той самий, що `sens-cli`);
2. `PhysicalT5Program::from_exact_*`;
3. `program.execute(&mut session)`;
4. структурована помилка SENS, не «bridge failed».

**Заборонено:** другий decoder, другий evaluator, нові domain coordinates «для Godot».

## 5. Capability naming (вже виявлений ризик)

Не можна брати ратифіковані поверхні драбини як host names (приклад: `встановити-властивість` = D8 PUTPROP).  
Host names мусять бути **вільні** і явно grant-нуті (`вузол-пересунути-на-одиницю` у parity — кандидат, перевіряти колізію з `lib/domains/*` перед merge).

## 6. Черга координатора (порядок доказів)

1. **Зібрати** `cargo build -p sens-embed` на exact SHA.  
2. **Прогнати** `parity.c` → очікується `PARITY-OK` (G1 сторона SENS без Godot).  
3. **Додати** physical ingress (proposal вище) + свідок на реальному T5M файлі.  
4. **Лише потім** Godot load + одна property mutation + той самий program parity.  
5. G3 ScriptLanguage — **після** зеленого G1; врахувати Godot issues про init order / hot reload.

## 7. Версії (з docs на main; підтвердити smoke окремо)

| Компонент | Заявлено в docs | Smoke |
|---|---|---|
| Godot | 4.7.2 stable (також згадки 4.6.x у інших PR) | **NOT_VERIFIED** у цьому документі |
| godot-rust/gdext | 0.5.6 `api-4-7` | **NOT_VERIFIED** |
| godot-cpp | кандидат A | **NOT_VERIFIED** |
| sens-embed ABI | 6 | код існує |

**Конфлікт docs:** різні PR фіксують Godot 4.6.3 vs 4.7.2. Координатор вимагає **один** рядок у G0-VERSIONS після реального `godot --version` smoke, не злиття суперечливих оцінок.

## 8. Що цей координаторський крок **не** робить

- не змінює Contract 12 / CURRENT.md / CI concurrency;
- не займає `integrations/godot-sens/src/`;
- не оголошує G1 PASS;
- не запускає фіктивні агентські CLAIM без роботи.

## 9. Наступний конкретний PR після цього документа

| PR | Зміст |
|---|---|
| physical-embed | ABI `eval_physical` + тест на mint-нутому `.sens` |
| parity-run evidence | log `PARITY-OK` + SHA + tool versions |
| g0-version-unify | один Godot version після smoke |

---

**Підсумок одним рядком:** інфраструктура мосту (sens-embed + parity + docs) уже на main; **не доведено** ні physical `.sens`, ні виконання всередині Godot. Наступний реальний крок — зелений `parity.c` і physical ingress, не редакторний plugin.
