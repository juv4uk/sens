; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; D4 / McCarthy 1960 — звичайна Lisp-проєкція механізмів обчислювача.
; Файл лежить поруч із mccarthy-kernel.s: це вихідна Lisp-програма, не таблиця SENS.
; Координати D4: 0000 APPLY, 0001 APPQ, 0010 EVAL, 0011 EVCON,
;               0100 EVLIS, 0101 ASSOC, 0110 PAIR, 0111 APPEND.
;
; Списки оточення використовують dotted pairs (NAME . VALUE), як у ядрі.
; T самовідтворюється; NIL повертається як порожнє значення.
; У звичайному виклику APPQ зберігає вже обчислені аргументи перед повторним EVAL.

(DEFINE APPLY
  (LAMBDA (F ARGS)
    (EVAL (CONS F (APPQ ARGS)) NIL)))

(DEFINE APPQ
  (LABEL APPQ
    (LAMBDA (M)
      (COND
        ((EQ M NIL) NIL)
        (T
          (CONS
            (CONS (QUOTE QUOTE) (CONS (CAR M) NIL))
            (APPQ (CDR M))))))))

(DEFINE EVAL
  (LABEL EVAL
    (LAMBDA (E A)
      (COND
        ((EQ E (QUOTE T)) T)
        ((ATOM E)
          (ASSOC E A))
        ((ATOM (CAR E))
          (COND
            ((EQ (CAR E) (QUOTE QUOTE))
              (CAR (CDR E)))
            ((EQ (CAR E) (QUOTE ATOM))
              (ATOM (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE EQ))
              (EQ
                (EVAL (CAR (CDR E)) A)
                (EVAL (CAR (CDR (CDR E))) A)))
            ((EQ (CAR E) (QUOTE COND))
              (EVCON (CDR E) A))
            ((EQ (CAR E) (QUOTE CAR))
              (CAR (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE CDR))
              (CDR (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE CONS))
              (CONS
                (EVAL (CAR (CDR E)) A)
                (EVAL (CAR (CDR (CDR E))) A)))
            (T
              (EVAL
                (CONS
                  (ASSOC (CAR E) A)
                  (APPQ (EVLIS (CDR E) A)))
                A))))
        ((EQ (CAR (CAR E)) (QUOTE LABEL))
          (EVAL
            (CONS
              (CAR (CDR (CDR (CAR E))))
              (CDR E))
            (CONS
              (CONS
                (CAR (CDR (CAR E)))
                (CAR E))
              A)))
        ((EQ (CAR (CAR E)) (QUOTE LAMBDA))
          (EVAL
            (CAR (CDR (CDR (CAR E))))
            (APPEND
              (PAIR
                (CAR (CDR (CAR E)))
                (EVLIS (CDR E) A))
              A)))))))

(DEFINE EVCON
  (LABEL EVCON
    (LAMBDA (C A)
      (COND
        ((EQ C NIL) NIL)
        ((EVAL (CAR (CAR C)) A)
          (EVAL (CAR (CDR (CAR C))) A))
        (T
          (EVCON (CDR C) A))))))

(DEFINE EVLIS
  (LABEL EVLIS
    (LAMBDA (M A)
      (COND
        ((EQ M NIL) NIL)
        (T
          (CONS
            (EVAL (CAR M) A)
            (EVLIS (CDR M) A)))))))

(DEFINE ASSOC
  (LABEL ASSOC
    (LAMBDA (X A)
      (COND
        ((EQ A NIL) NIL)
        ((EQ X (CAR (CAR A)))
          (CDR (CAR A)))
        (T
          (ASSOC X (CDR A)))))))

(DEFINE PAIR
  (LABEL PAIR
    (LAMBDA (X Y)
      (COND
        ((EQ X NIL) NIL)
        (T
          (CONS
            (CONS (CAR X) (CAR Y))
            (PAIR (CDR X) (CDR Y))))))))

(DEFINE APPEND
  (LABEL APPEND
    (LAMBDA (X Y)
      (COND
        ((EQ X NIL) Y)
        (T
          (CONS
            (CAR X)
            (APPEND (CDR X) Y)))))))


; ---------------------------------------------------------------------------
; Точне бітове подання доменного слова.
;
; Це допоміжна Lisp-бібліотека цієї проєкції, НЕ вбудована функція історичного
; LISP 1.5 і НЕ нове означення домену SENS.
;
; BITS створює запис (ширина біт ...). Порядок бітів — від старшого до
; молодшого. Початкові нулі є частиною слова: (0 0 1 1) не дорівнює (1 1).
; BITS приймає лише список з елементів 0/1. Порожній список зберігається як
; носій нульової ширини; це не означає, що він допущений як доменне слово.
;
; Спискові операції не мають межі 36/64 біти. Перехід FIXNUM<->BITS є лише
; допоміжною числовою проєкцією: він приймає ширину 1..62, невміщене число
; відхиляє через NIL, а не обрізає старші біти.
; ---------------------------------------------------------------------------

(DEFINE BIT?
  (LAMBDA (X)
    (COND
      ((EQ X 0) T)
      ((EQ X 1) T)
      (T NIL))))

(DEFINE BITS?
  (LABEL BITS?
    (LAMBDA (X)
      (COND
        ((EQ X NIL) T)
        ((ATOM X) NIL)
        ((BIT? (CAR X))
          (BITS? (CDR X)))
        (T NIL)))))

(DEFINE BITS-LENGTH
  (LABEL BITS-LENGTH
    (LAMBDA (X)
      (COND
        ((EQ X NIL) 0)
        (T
          (PLUS 1 (BITS-LENGTH (CDR X))))))))

(DEFINE BITS
  (LAMBDA (X)
    (COND
      ((BITS? X)
        (CONS (BITS-LENGTH X) X))
      (T NIL))))

(DEFINE BITS-WORD?
  (LAMBDA (X)
    (COND
      ((ATOM X) NIL)
      ((BITS? (CDR X))
        (EQ (CAR X) (BITS-LENGTH (CDR X))))
      (T NIL))))

(DEFINE BITS-WIDTH
  (LAMBDA (X)
    (COND
      ((BITS-WORD? X) (CAR X))
      (T NIL))))

(DEFINE BITS-DATA
  (LAMBDA (X)
    (COND
      ((BITS-WORD? X) (CDR X))
      (T NIL))))

(DEFINE BITS-APPEND
  (LAMBDA (X Y)
    (COND
      ((BITS-WORD? X)
        (COND
          ((BITS-WORD? Y)
            (BITS (APPEND (CDR X) (CDR Y))))
          (T NIL)))
      (T NIL))))

(DEFINE BITS-LIST-EQUAL?
  (LABEL BITS-LIST-EQUAL?
    (LAMBDA (X Y)
      (COND
        ((EQ X NIL) (EQ Y NIL))
        ((EQ Y NIL) NIL)
        ((EQ (CAR X) (CAR Y))
          (BITS-LIST-EQUAL? (CDR X) (CDR Y)))
        (T NIL)))))

(DEFINE BITS-EQUAL?
  (LAMBDA (X Y)
    (COND
      ((BITS-WORD? X)
        (COND
          ((BITS-WORD? Y)
            (COND
              ((EQ (CAR X) (CAR Y))
                (BITS-LIST-EQUAL? (CDR X) (CDR Y)))
              (T NIL)))
          (T NIL)))
      (T NIL))))

(DEFINE BITS-TO-FIXNUM-STEP
  (LABEL BITS-TO-FIXNUM-STEP
    (LAMBDA (X ACC)
      (COND
        ((EQ X NIL) ACC)
        (T
          (BITS-TO-FIXNUM-STEP
            (CDR X)
            (PLUS (LEFTSHIFT ACC 1) (CAR X))))))))

(DEFINE BITS-TO-FIXNUM
  (LAMBDA (X)
    (COND
      ((BITS-WORD? X)
        (COND
          ((LESSP (CAR X) 63)
            (BITS-TO-FIXNUM-STEP (CDR X) 0))
          (T NIL)))
      (T NIL))))

(DEFINE FIXNUM-TO-BITS-RAW
  (LABEL FIXNUM-TO-BITS-RAW
    (LAMBDA (N W)
      (COND
        ((ZEROP W)
          (CONS N NIL))
        (T
          ((LAMBDA (R)
             (CONS
               (CAR R)
               (APPEND
                 (CDR R)
                 (CONS (REMAINDER N 2) NIL))))
           (FIXNUM-TO-BITS-RAW
             (QUOTIENT N 2)
             (SUB1 W))))))))

(DEFINE FIXNUM-TO-BITS
  (LAMBDA (N W)
    (COND
      ((LESSP N 0) NIL)
      ((LESSP W 1) NIL)
      ((LESSP 62 W) NIL)
      (T
        ((LAMBDA (R)
           (COND
             ((ZEROP (CAR R))
               (BITS (CDR R)))
             (T NIL)))
         (FIXNUM-TO-BITS-RAW N W))))))
