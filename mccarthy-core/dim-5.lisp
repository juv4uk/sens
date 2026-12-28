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
