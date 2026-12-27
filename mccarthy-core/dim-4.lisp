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
; Значення — звичайний список бітів від старшого до молодшого:
; (0 0 1 1). Ширина вже визначена доменом і в самому списку не дублюється.
; Код не може бути порожнім: кожен його біт і початковий нуль зберігаються.
;
; Це допоміжні Lisp-визначення, а не вбудовані функції історичного LISP 1.5
; і не окремий реєстр означень SENS.
; ---------------------------------------------------------------------------

(DEFINE BIT?
  (LAMBDA (X)
    (COND
      ((EQ X 0) T)
      ((EQ X 1) T)
      (T NIL))))

(DEFINE BITS-TAIL?
  (LABEL BITS-TAIL?
    (LAMBDA (X)
      (COND
        ((EQ X NIL) T)
        ((ATOM X) NIL)
        ((BIT? (CAR X))
          (BITS-TAIL? (CDR X)))
        (T NIL)))))

(DEFINE BITS?
  (LAMBDA (X)
    (COND
      ((EQ X NIL) NIL)
      (T (BITS-TAIL? X)))))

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
      ((BITS? X) X)
      (T NIL))))

(DEFINE BITS-OF-WIDTH?
  (LAMBDA (X W)
    (COND
      ((BITS? X)
        (EQ (BITS-LENGTH X) W))
      (T NIL))))

(DEFINE BITS-APPEND
  (LAMBDA (X Y)
    (COND
      ((BITS? X)
        (COND
          ((BITS? Y)
            (BITS (APPEND X Y)))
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
      ((BITS? X)
        (COND
          ((BITS? Y)
            (BITS-LIST-EQUAL? X Y))
          (T NIL)))
      (T NIL))))
