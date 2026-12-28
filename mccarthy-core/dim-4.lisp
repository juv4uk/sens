; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; Історична Lisp-проєкція механізмів обчислювача Маккарті 1960 року.
; Координати нижче — локальні архівні позначки цієї проєкції, не SENS Core.D4.
; Канонічна таблиця SENS D4 залишається в ../lib/domains/d4.lisp.
; Файл лежить поруч із mccarthy-kernel.s: це вихідна Lisp-програма, не таблиця SENS.
; Локальні координати DIM4 (4 біти, 16 значень):
; 0000 APPLY, 0001 APPQ, 0010 EVAL, 0011 EVCON, 0100 EVLIS, 0101 ASSOC,
; 0110 PAIR, 0111 APPEND, 1000 EMPTY, 1001 QUOTE, 1010 ATOM, 1011 REST,
; 1100 FIRST, 1101 EQ, 1110 COND, 1111 CONS.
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
; DIM — точне двійкове слово.
;
; Читач ядра розпізнає форму (BITS <слово>) до десяткового parse_int:
; аргумент читається як суцільна послідовність [01]+ і зберігається як
; атом DIM. BITS — звичайна Lisp-функція тотожності над таким словом.
; Початкові нулі й точна ширина зберігаються; список бітів не створюється.
; ---------------------------------------------------------------------------

(DEFINE BITS
  (LAMBDA (WORD)
    WORD))

; ---------------------------------------------------------------------------
; DIM4 — повний локальний простір: рівно 16 чотирибітних ідентичностей.
; 0000..0111 позначають допоміжні функції Маккарті, визначені вище.
; 1000..1111 позначають базові структури й форми, засвідчені в DIM3.
; Це локальна проєкція McCarthy Core, не диспетчер і не таблиця Core.D4.
; ---------------------------------------------------------------------------

(DEFINE D4-CODE-APPLY (BITS 0000))
(DEFINE D4-CODE-APPQ (BITS 0001))
(DEFINE D4-CODE-EVAL (BITS 0010))
(DEFINE D4-CODE-EVCON (BITS 0011))
(DEFINE D4-CODE-EVLIS (BITS 0100))
(DEFINE D4-CODE-ASSOC (BITS 0101))
(DEFINE D4-CODE-PAIR (BITS 0110))
(DEFINE D4-CODE-APPEND (BITS 0111))
(DEFINE D4-CODE-EMPTY (BITS 1000))
(DEFINE D4-CODE-QUOTE (BITS 1001))
(DEFINE D4-CODE-ATOM (BITS 1010))
(DEFINE D4-CODE-REST (BITS 1011))
(DEFINE D4-CODE-FIRST (BITS 1100))
(DEFINE D4-CODE-EQ (BITS 1101))
(DEFINE D4-CODE-COND (BITS 1110))
(DEFINE D4-CODE-CONS (BITS 1111))

