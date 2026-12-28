; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM3 — повний набір восьми точних трьохбітних ідентичностей.
; 000 — порожня структура; решта сім кодів належать примітивам Маккарті.
; Тут зберігаються саме коди. DIM-слово 000 не перетворюється на NIL,
; а однакова послідовність бітів не створює диспетчеризації між доменами.

; DIM3:000 — порожня структура.
(DEFINE DIM3-EMPTY-CODE (BITS 000))

; DIM3:001 — як-є / QUOTE.
(DEFINE DIM3-QUOTE-CODE (BITS 001))

; DIM3:010 — атом? / ATOM.
(DEFINE DIM3-ATOM-CODE (BITS 010))

; DIM3:011 — решта / CDR.
(DEFINE DIM3-REST-CODE (BITS 011))

; DIM3:100 — перше / CAR.
(DEFINE DIM3-FIRST-CODE (BITS 100))

; DIM3:101 — тотожне? / EQ.
(DEFINE DIM3-EQ-CODE (BITS 101))

; DIM3:110 — за-умовою / COND.
(DEFINE DIM3-COND-CODE (BITS 110))

; DIM3:111 — сполучити / CONS.
(DEFINE DIM3-CONS-CODE (BITS 111))

; Точні коди в порядку DIM3:000…111.
DIM3-EMPTY-CODE
DIM3-QUOTE-CODE
DIM3-ATOM-CODE
DIM3-REST-CODE
DIM3-FIRST-CODE
DIM3-EQ-CODE
DIM3-COND-CODE
DIM3-CONS-CODE

; Виконувані свідки семи наявних примітивів ядра.
; Вони викликаються своїми історичними Lisp-формами: DIM-коди вище
; не є новими opcode, таблицею викликів або додатковим runtime-шаром.
(QUOTE A)
(ATOM (QUOTE A))
(CDR (QUOTE (A . B)))
(CAR (QUOTE (A . B)))
(EQ (QUOTE A) (QUOTE A))
(COND
  ((EQ (QUOTE A) (QUOTE A)) (QUOTE YES))
  (T (QUOTE NO)))
(CONS (QUOTE A) (QUOTE B))
