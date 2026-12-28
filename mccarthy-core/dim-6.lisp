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

; Знайти значення атома без перевірки його істинності:
; наявна асоціація може законно містити NIL.
(DEFINE SUBLIS-ATOM
  (LABEL SUBLIS-ATOM
    (LAMBDA (VALUE ALIST)
      (COND
        ((EQ ALIST NIL) VALUE)
        ((EQ VALUE (CAR (CAR ALIST)))
          (CDR (CAR ALIST)))
        (T
          (SUBLIS-ATOM VALUE (CDR ALIST)))))))

; Рекурсивно підставити атоми; значення, що вставляються, не розгортаються.
(DEFINE SUBLIS
  (LABEL SUBLIS
    (LAMBDA (ALIST EXPRESSION)
      (COND
        ((ATOM EXPRESSION)
          (SUBLIS-ATOM EXPRESSION ALIST))
        (T
          (CONS
            (SUBLIS ALIST (CAR EXPRESSION))
            (SUBLIS ALIST (CDR EXPRESSION))))))))
