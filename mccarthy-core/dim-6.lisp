; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM6 — похідні функції для роботи з асоціативними списками та підстановкою.
; Тут немає арифметичних операцій: математичні функції належать DIM12+.
; Використовуються лише функції, уже визначені в DIM4 та DIM5.

; Додати одну асоціацію на початок оточення.
(DEFINE ACONS
  (LAMBDA (KEY VALUE ALIST)
    (CONS
      (CONS KEY VALUE)
      ALIST)))

; Знайти першу пару за її значенням.
(DEFINE RASSOC
  (LABEL RASSOC
    (LAMBDA (VALUE ALIST)
      (COND
        ((EQ ALIST NIL) NIL)
        ((EQ VALUE (CDR (CAR ALIST)))
          (CAR ALIST))
        (T
          (RASSOC VALUE (CDR ALIST)))))))

; Рекурсивно підставити атоми згідно з асоціативним списком.
; Знайдене значення повертається як є й повторно не розгортається.
(DEFINE SUBLIS
  (LABEL SUBLIS
    (LAMBDA (ALIST EXPRESSION)
      (COND
        ((ATOM EXPRESSION)
          (COND
            ((ASSOC EXPRESSION ALIST)
              (CDR (ASSOC EXPRESSION ALIST)))
            (T EXPRESSION)))
        (T
          (CONS
            (SUBLIS ALIST (CAR EXPRESSION))
            (SUBLIS ALIST (CDR EXPRESSION)))))))
