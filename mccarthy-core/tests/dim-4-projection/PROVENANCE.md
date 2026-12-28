# Ідентичності DIM4

DIM4 має чотири біти та 16 реальних резидентних функцій. Кожна
ідентичність зберігається у заголовку DEFINE як властивість BITS.

| Код | Функція |
|---|---|
| `0000` | `ENV-ENTRY` |
| `0001` | `ENV-LOOKUP` |
| `0010` | `ENV-DEFAULT` |
| `0011` | `ENV-BIND` |
| `0100` | `APPLY` |
| `0101` | `ENV-VALUES` |
| `0110` | `LIST-MAP` |
| `0111` | `LIST-MAP-CAR` |
| `1000` | `LIST-MAP-CDR` |
| `1001` | `LIST-REVERSE` |
| `1010` | `LIST-COPY` |
| `1011` | `LIST-MEMBER` |
| `1100` | `LIST-APPEND` |
| `1101` | `LIST-PAIR` |
| `1110` | `TREE-COPY` |
| `1111` | `TREE-MEMBER` |

ENV-KEYS, LIST-REVERSE-ONTO та APPQ/EVAL/EVCON/EVLIS/ASSOC/PAIR/APPEND
залишаються допоміжними визначеннями без координат. 0100 належить
APPLY; код не дублюється для ENV-KEYS.

Форма заголовка:

```lisp
(DEFINE (APPLY (BITS 0100))
  (LAMBDA (F ARGS)
    (EVAL (CONS F (APPQ ARGS)) NIL)))
```

Runner перевіряє всі 16 кодів, їхні DEFINE-заголовки, значення GET і
поведінкові результати. Вкладений DECLARE усередині LAMBDA не використовується.
