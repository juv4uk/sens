; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM5 — похідні функції для побудови списків оточення.
; DIM4 уже надає PAIR (паралельне спарування) та APPEND (додавання хвоста).
; PAIRLIS поєднує їх: спаровує імена зі значеннями та додає наявне оточення.
;
; Контракт: KEYS і VALUES — правильні списки однакової довжини;
; TAIL — хвіст результуючого списку пар.
; Функція не змінює вхідні списки й зберігає порядок пар та хвоста.

(DEFINE PAIRLIS
  (LAMBDA (KEYS VALUES TAIL)
    (APPEND
      (PAIR KEYS VALUES)
      TAIL)))
