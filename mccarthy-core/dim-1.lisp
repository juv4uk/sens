; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM1 — дві точні однобітні ідентичності.
; BITS повертає DIM-слово як текст: це не десяткове число, NIL або T.
; Ширина тут дорівнює одному біту й є частиною коду.

; DIM1:0 — ні.
(DEFINE DIM1-NO-CODE (BITS 0))

; DIM1:1 — так.
(DEFINE DIM1-YES-CODE (BITS 1))

DIM1-NO-CODE
DIM1-YES-CODE
