# Контракт експорту CML: підтягнуто до чинного стану

<!-- SPDX-License-Identifier: SEE LICENSE IN LICENSE -->

**Дата:** 2026-12-07 · **Файл:** `sens-cml-export.contract` · **Споживач:** CML

---

## Що було не так

`crates/sens-cli/src/bin/cml-export.rs` рахує digest так:

```rust
let forms_block = render_forms_block();
let digest = fnv1a_hex(forms_block.as_bytes());
```

`render_forms_block` з'єднує рядки через `\n`, `fnv1a_hex` — FNV-1a 64 у
16-шістнадцятковому вигляді.

Початкова перевірка після #6502 показала розходження, але причиною був
**сам перевіряльник**, а не продюсер. Він включав у хеш два завершальні
`)`, якими `render_export()` закриває `(forms …)` і кореневу форму. Ці
байти додаються після `render_forms_block()` і не входять до producer digest.

Точна перевірка двох меж дала:

```
FNV-1a(render_forms_block bytes)                 = 634e301e535641f9
FNV-1a(rows + the two outer closing parentheses) = c016086d58cbd33b
```

Отже `c016086d58cbd33b` був digest із зайвими байтами закриття, а
`634e301e535641f9` — digest, який реально рахує `cml-export`.

## Що перевірено, перш ніж правити

Перш ніж перерахувати digest, звірив **вміст** кожного з 10 записів із
`crates/sens/src/semantic_registry_generated.rs` — тим самим джерелом, яке читає
продюсер:

| Біти | Роль | Набір поверхонь |
| :--- | :--- | :--- |
| `001` | syntax | збігається з рядком 1 |
| `010` | primitive | збігається з рядком 2 |
| `101` | primitive | збігається з рядком 3 |
| `111` | primitive | збігається з рядком 4 |
| `100` | primitive | збігається з рядком 5 |
| `011` | primitive | збігається з рядком 6 |
| `110` | syntax | збігається з рядком 7 |
| `0010` | syntax | збігається з рядком 8 |
| `0011` | syntax | збігається з рядком 9 |
| `01011` | library | збігається з рядком 13 |

**Усі 10 наборів поверхонь збігаються точно**, і порядок усередині кожного
запису — відсортований за простором імен, як це робить
`admitted_surfaces_with_namespace_for_semantic_id` (`surfaces.sort_unstable()`).

Тому семантика файлу правильна; застарів лише digest.

## Виправлення

`(digest "c016086d58cbd33b")` → `(digest "634e301e535641f9")`.

```
$ bash scripts/check-cml-export-contract.sh
CML_EXPORT_CONTRACT_OK digest=634e301e535641f9 forms=10
```

## Захист від повтору

`scripts/check-cml-export-contract.sh` тепер відновлює саме ті рядки, які
повертає `render_forms_block()`: без двох дужок, доданих зовнішнім
`render_export()`. Додатковий CI-крок запускає живий
`cargo run --quiet --locked -p sens-cli --bin cml-export` і порівнює його
повний stdout із `sens-cml-export.contract` через `diff -u`.

Тепер перевіряються дві незалежні властивості: digest відповідає точному
producer input, а закомічений артефакт байт-у-байт дорівнює фактичному виводу
продюсера. `cml-export-1` лишається лише projection поверхонь/ролей, не
Contract 12.0 typed semantic input.
