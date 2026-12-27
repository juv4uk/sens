; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM1 / D1 — дві точні однобітні ідентичності.
; BITS повертає DIM-слово як текст: це не десяткове число, NIL або T.
; Ширина тут дорівнює одному біту й є частиною коду.

; D1:0 — ні.
(DEFINE D1-NO-CODE (BITS 0))

; D1:1 — так.
(DEFINE D1-YES-CODE (BITS 1))

D1-NO-CODE
D1-YES-CODE
