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
; Двійкове подання доменних значень.
;
; (BITS N W) створює точний список W бітів від старшого до молодшого.
; W — ширина, уже задана доменом; у результаті зберігаються лише біти.
; Наприклад: (BITS 3 4) => (0 0 1 1), (BITS 3 2) => (1 1).
; Від'ємне число, непозитивна ширина або число, яке не вміщується у W,
; відхиляються через NIL. Код не обрізається.
;
; BITS-FITS, BITS-LOW та BITS-REVERSE — внутрішні кроки побудови.
; BITS не є вбудованою функцією історичного LISP 1.5 і не є реєстром SENS.
; ---------------------------------------------------------------------------

(DEFINE BITS-FITS
  (LABEL BITS-FITS
    (LAMBDA (N W)
      (COND
        ((EQ W 0)
          (EQ N 0))
        (T
          (BITS-FITS
            (QUOTIENT N 2)
            (SUB1 W)))))))

(DEFINE BITS-LOW
  (LABEL BITS-LOW
    (LAMBDA (N W)
      (COND
        ((EQ W 0) NIL)
        (T
          (CONS
            (REMAINDER N 2)
            (BITS-LOW
              (QUOTIENT N 2)
              (SUB1 W))))))))

(DEFINE BITS-REVERSE
  (LABEL BITS-REVERSE
    (LAMBDA (X A)
      (COND
        ((EQ X NIL) A)
        (T
          (BITS-REVERSE
            (CDR X)
            (CONS (CAR X) A)))))))

(DEFINE BITS
  (LAMBDA (N W)
    (COND
      ((FIXP N)
        (COND
          ((FIXP W)
            (COND
              ((MINUSP N) NIL)
              ((MINUSP W) NIL)
              ((EQ W 0) NIL)
              ((BITS-FITS N W)
                (BITS-REVERSE
                  (BITS-LOW N W)
                  NIL))
              (T NIL)))
          (T NIL)))
      (T NIL))))
