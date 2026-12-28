; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM6 — похідні функції для роботи з асоціативними списками та підстановкою.
; Тут немає арифметичних операцій: математичні функції належать DIM12+.
; Використовуються функції DIM4/DIM5 і бібліотечні визначення startup.lisp.
; Усі координати нижче мають точну ширину шість бітів.

; Точні координати функцій DIM6 (усі слова мають ширину шість бітів).
(DEFINE DIM6-SUBLIS-CODE (BITS 001010))
(DEFINE DIM6-RASSOC-CODE (BITS 001100))
(DEFINE DIM6-ACONS-CODE (BITS 001101))
(DEFINE DIM6-MAP-CODE (BITS 101000))
(DEFINE DIM6-FILTER-CODE (BITS 101001))
(DEFINE DIM6-MAP-ONTO-CODE (BITS 101010))
(DEFINE DIM6-FILTER-ONTO-CODE (BITS 101011))
(DEFINE DIM6-ZIP-CODE (BITS 111000))
(DEFINE DIM6-UNZIP-CODE (BITS 111001))
(DEFINE DIM6-ANY-CODE (BITS 111100))
(DEFINE DIM6-ALL-CODE (BITS 111101))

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

; Відобразити функцію над кожним елементом NIL-завершеного списку.
(DEFINE MAP
  (LABEL MAP
    (LAMBDA (FN VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        (T
          (CONS
            (FN (CAR VALUES))
            (MAP FN (CDR VALUES))))))))

; Залишити елементи, для яких предикат повертає істину.
(DEFINE FILTER
  (LABEL FILTER
    (LAMBDA (PREDICATE VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        ((PREDICATE (CAR VALUES))
          (CONS
            (CAR VALUES)
            (FILTER PREDICATE (CDR VALUES))))
        (T
          (FILTER PREDICATE (CDR VALUES)))))))

; Акумуляторна форма MAP із збереженням початкового порядку.
(DEFINE MAP-ONTO
  (LABEL MAP-ONTO
    (LAMBDA (FN VALUES ACC)
      (COND
        ((EQ VALUES NIL) (REVERSE ACC))
        (T
          (MAP-ONTO
            FN
            (CDR VALUES)
            (CONS (FN (CAR VALUES)) ACC)))))))

; Акумуляторна форма FILTER із збереженням початкового порядку.
(DEFINE FILTER-ONTO
  (LABEL FILTER-ONTO
    (LAMBDA (PREDICATE VALUES ACC)
      (COND
        ((EQ VALUES NIL) (REVERSE ACC))
        ((PREDICATE (CAR VALUES))
          (FILTER-ONTO
            PREDICATE
            (CDR VALUES)
            (CONS (CAR VALUES) ACC)))
        (T
          (FILTER-ONTO PREDICATE (CDR VALUES) ACC))))))

; Спарувати два правильні списки однакової довжини.
(DEFINE ZIP
  (LAMBDA (LEFT RIGHT)
    (PAIR LEFT RIGHT)))

; Розкласти NIL-завершений список пар на список ключів і значень.
(DEFINE UNZIP
  (LAMBDA (PAIRS)
    (LIST
      (MAP (QUOTE CAR) PAIRS)
      (MAP (QUOTE CDR) PAIRS))))

; Чи існує елемент, для якого предикат істинний.
(DEFINE ANY
  (LABEL ANY
    (LAMBDA (PREDICATE VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        ((PREDICATE (CAR VALUES)) T)
        (T
          (ANY PREDICATE (CDR VALUES)))))))

; Чи істинний предикат для кожного елемента; для порожнього списку — T.
(DEFINE ALL
  (LABEL ALL
    (LAMBDA (PREDICATE VALUES)
      (COND
        ((EQ VALUES NIL) T)
        ((PREDICATE (CAR VALUES))
          (ALL PREDICATE (CDR VALUES)))
        (T NIL)))))
