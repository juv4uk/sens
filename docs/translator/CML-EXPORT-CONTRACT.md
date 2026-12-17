# Контракт експорту CML: точна межа producer digest

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Дата перевірки:** 2026-12-07  
**Producer:** `crates/sens-cli/src/bin/cml-export.rs`  
**Артефакт:** `sens-cml-export.contract`  
**Споживач:** `juv4uk/cml`

## Авторитетне правило

Producer обчислює digest безпосередньо над результатом `render_forms_block()`:

```rust
let forms_block = render_forms_block();
let digest = fnv1a_hex(forms_block.as_bytes());
```

Отже вхід FNV-1a 64 — це рядки десяти форм, з'єднані одним `\n`, без завершального переводу рядка. Після цього `render_export()` додає `))\n`, щоб закрити список `forms` і кореневу форму. Ці дві зовнішні дужки **не входять** у digest.

Незалежне обчислення з фактичних рядків артефакту дає:

```
FNV-1a(render_forms_block bytes)                 = 634e301e535641f9
FNV-1a(rows + two outer closing parentheses)     = c016086d58cbd33b
```

Попередній статичний guard включав ці дві зовнішні дужки. Він перевіряв інший byte sequence, ніж producer. Виправлено саме межу входу, а не форми, surface aliases чи ролі.

## Перевірки

CI спочатку запускає живий producer і порівнює весь stdout байт у байт із закоміченим артефактом:

```bash
cargo run --quiet --locked -p sens-cli --bin cml-export \
  > "$RUNNER_TEMP/sens-cml-export.generated"
diff -u sens-cml-export.contract "$RUNNER_TEMP/sens-cml-export.generated"
```

Окремий статичний guard відтворює digest без Rust toolchain: виділяє рівно десять рядків форм, знімає тільки дві зовнішні дужки з останнього рядка та рахує FNV-1a 64. Він також fail-closed, якщо очікувані закривальні дужки відсутні.

Очікуваний результат:

```
CML_EXPORT_CONTRACT_OK digest=634e301e535641f9 forms=10
```

## Межа семантичної відповідальності

`cml-export-1` — допоміжна проєкція surface/role inventory. Вона **не** є Contract 12 `DomainIdentity`, не містить достатнього ланцюга law/proof/authority і не надає права source admission, виклику чи backend dispatch. Typed compiler intake залишається окремим `compiler-semantic-input/1` трактом.

Жоден рядок форм або його кодове слово цим виправленням не змінюється.
