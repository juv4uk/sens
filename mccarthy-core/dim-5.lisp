; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM5 — похідні функції для оточень, пошуку та підстановки.
; DIM5 має п'ять бітів і місткість 2^5 = 32 ідентичності.
; Призначено сім власних позицій; 25 залишаються вільними до появи функцій.
; Усі визначення тут побудовані над завершеним набором DIM4.
; Арифметичні й математичні функції не входять до DIM5; їхній вимір — DIM12+.
;
; PAIRLIS: KEYS і VALUES — NIL-завершені списки однакової довжини;
; TAIL — хвіст результуючого списку пар.
; EVALQUOTE: обчислює форми аргументів у порожньому оточенні й застосовує
; їхні значення до FN.
; ASSOC-ENTRY повертає саму пару оточення, щоб відрізнити відсутній ключ
; від наявного ключа зі значенням NIL.
; SUBLIS рекурсивно замінює атоми дерева за власним ALIST.

(DEFINE DIM5-PAIRLIS-CODE (BITS 00000))
(DEFINE DIM5-EVALQUOTE-CODE (BITS 00001))
(DEFINE DIM5-ACONS-CODE (BITS 00010))
(DEFINE DIM5-ASSOC-ENTRY-CODE (BITS 00011))
(DEFINE DIM5-RASSOC-CODE (BITS 00100))
(DEFINE DIM5-SUBLIS-ATOM-CODE (BITS 00101))
(DEFINE DIM5-SUBLIS-CODE (BITS 00110))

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

(DEFINE ACONS
  (LAMBDA (KEY VALUE ALIST)
    (CONS
      (CONS KEY VALUE)
      ALIST)))

(DEFINE ASSOC-ENTRY
  (LABEL ASSOC-ENTRY
    (LAMBDA (KEY ALIST)
      (COND
        ((EQ ALIST NIL) NIL)
        ((EQ KEY (CAR (CAR ALIST)))
          (CAR ALIST))
        (T
          (ASSOC-ENTRY KEY (CDR ALIST)))))))

(DEFINE RASSOC
  (LABEL RASSOC
    (LAMBDA (VALUE ALIST)
      (COND
        ((EQ ALIST NIL) NIL)
        ((EQ VALUE (CDR (CAR ALIST)))
          (CAR ALIST))
        (T
          (RASSOC VALUE (CDR ALIST)))))))

(DEFINE SUBLIS-ATOM
  (LAMBDA (ALIST ITEM)
    (COND
      ((ATOM ITEM)
        (COND
          ((ASSOC-ENTRY ITEM ALIST)
            (CDR (ASSOC-ENTRY ITEM ALIST)))
          (T ITEM)))
      (T ITEM))))

(DEFINE SUBLIS
  (LABEL SUBLIS
    (LAMBDA (ALIST TREE)
      (COND
        ((ATOM TREE)
          (SUBLIS-ATOM ALIST TREE))
        (T
          (CONS
            (SUBLIS ALIST (CAR TREE))
            (SUBLIS ALIST (CDR TREE))))))))
