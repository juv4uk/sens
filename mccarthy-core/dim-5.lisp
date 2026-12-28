; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM5 — похідні функції для побудови списків оточення та виклику форм.
; PAIRLIS спирається на DIM4 PAIR та APPEND.
; EVALQUOTE спирається на DIM4 EVLIS та APPLY.
;
; PAIRLIS: KEYS і VALUES — правильні NIL-завершені списки однакової довжини;
; TAIL — хвіст результуючого списку пар.
; Окреме значення порожнього виразу () не прирівнюється тут до NIL:
; PAIR та APPEND наразі використовують NIL_SYM як термінатор списку.
;
; EVALQUOTE: FN — обчислена функція, EXPRESSIONS — NIL-завершений список
; форм аргументів. EVLIS обчислює аргументи в порожньому оточенні, APPLY
; викликає FN з отриманими значеннями. Самі дані не обчислюються вдруге.

; DIM5 має п'ять бітів і місткість 2⁵ = 32 ідентичності.
; Поки зайнято дві позиції; інші 30 залишаються вільними до появи функцій.
(DEFINE DIM5-PAIRLIS-CODE (BITS 00000))
(DEFINE DIM5-EVALQUOTE-CODE (BITS 00001))

(DEFINE PAIRLIS
  (LAMBDA (KEYS VALUES TAIL)
    (APPEND
      (PAIR KEYS VALUES)
      TAIL)))

(DEFINE EVALQUOTE
  (LAMBDA (FN EXPRESSIONS)
    (APPLY
      FN
      (EVLIS EXPRESSIONS NIL))))
