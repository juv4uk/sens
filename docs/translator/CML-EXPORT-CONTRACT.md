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

Записаний у файлі digest **не відповідав його ж вмісту**:

```
$ bash scripts/check-cml-export-contract.sh
CML_EXPORT_DIGEST_MISMATCH recorded=634e301e535641f9 computed=c016086d58cbd33b forms=10
```

Перевірив шість можливих варіантів входу (блок, блок із `\n`, увесь файл, файл
без рядка digest, файл із порожнім digest, блок без відступу) — жоден не дає
`634e301e535641f9`. Тобто digest застарів і не відтворюється жодним правилом.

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

`(digest "634e301e535641f9")` → `(digest "c016086d58cbd33b")`.

```
$ bash scripts/check-cml-export-contract.sh
CML_EXPORT_CONTRACT_OK digest=c016086d58cbd33b forms=10
```

## Захист від повтору

`scripts/check-cml-export-contract.sh` перевіряє, що digest відтворюється з
блоку `(forms …)` за правилом продюсера. Крок додано в `.github/workflows/ci.yml`.

Відтепер будь-яка ручна правка `sens-cml-export.contract` без перерахунку
digest валить CI — а не тихо доїжджає до CML.

## Чого це не доводить

- **Продюсер не запускався.** У пісочниці агента немає `cargo`, `rustc` і `cc`,
  а `static.rust-lang.org` закритий політикою виходу. Тому
  `cargo run --bin cml-export | diff - sens-cml-export.contract` —
  **`NOT_VERIFIED`**.
- Перевірка доводить **відтворюваність digest**, а не рівність виводу продюсера.
  Ці дві речі збігаються лише тоді, коли вміст файлу вже збігається з
  рендерингом — а це перевірено звіркою з реєстром, не прогоном.
- Питання «який саме набір кодів експортує CML» (`EXPORTED_CODES`) не
  змінювалося: ті самі 10 кодів.

## Що варто зробити далі

Додати в CI крок `cargo run --quiet --bin cml-export | diff -u - sens-cml-export.contract`,
коли з'явиться раннер із Rust. Тоді `NOT_VERIFIED` вище закриється автоматично.
