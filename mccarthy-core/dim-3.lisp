; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM3 / D3 — повний набір восьми точних трьохбітних ідентичностей.
; 000 — порожня структура; решта сім кодів належать примітивам Маккарті.
; Тут зберігаються саме коди. DIM-слово 000 не перетворюється на NIL,
; а однакова послідовність бітів не створює диспетчеризації між доменами.

; D3:000 — порожня структура.
(DEFINE D3-EMPTY-CODE (BITS 000))

; D3:001 — як-є / QUOTE.
(DEFINE D3-QUOTE-CODE (BITS 001))

; D3:010 — атом? / ATOM.
(DEFINE D3-ATOM-CODE (BITS 010))

; D3:011 — решта / CDR.
(DEFINE D3-REST-CODE (BITS 011))

; D3:100 — перше / CAR.
(DEFINE D3-FIRST-CODE (BITS 100))

; D3:101 — тотожне? / EQ.
(DEFINE D3-EQ-CODE (BITS 101))

; D3:110 — за-умовою / COND.
(DEFINE D3-COND-CODE (BITS 110))

; D3:111 — сполучити / CONS.
(DEFINE D3-CONS-CODE (BITS 111))

; Точні коди в порядку D3:000…111.
D3-EMPTY-CODE
D3-QUOTE-CODE
D3-ATOM-CODE
D3-REST-CODE
D3-FIRST-CODE
D3-EQ-CODE
D3-COND-CODE
D3-CONS-CODE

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
