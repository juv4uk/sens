; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM4 — щільний чотирибітний простір: 16 унікальних ідентичностей, 16/16.
; Кожна позиція згрупована під батьківською семантичною основою DIM3.
; 000 EMPTY  -> APPLY / EVAL
; 001 QUOTE  -> LAMBDA / DEFINE
; 010 ATOM   -> NOT / NULL
; 011 CDR    -> CDAR / CDDR
; 100 CAR    -> CAAR / CADR
; 101 EQ     -> LOOKUP / BIND
; 110 COND   -> EVCON / EVLIS
; 111 CONS   -> LIST / APPEND
; Точні DIM4 координати:
; DIM4 0000 APPLY
; DIM4 0001 EVAL
; DIM4 0010 LAMBDA
; DIM4 0011 DEFINE
; DIM4 0100 NOT
; DIM4 0101 NULL
; DIM4 0110 CDAR
; DIM4 0111 CDDR
; DIM4 1000 CAAR
; DIM4 1001 CADR
; DIM4 1010 LOOKUP
; DIM4 1011 BIND
; DIM4 1100 EVCON
; DIM4 1101 EVLIS
; DIM4 1110 LIST
; DIM4 1111 APPEND
; APPQ, ASSOC, PAIR і BITS — допоміжні визначення Lisp-проєкції, не позиції DIM4.
; DIM4 — кодова проєкція, а не окремий runtime-диспетчер.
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
; Похідні селектори пар доповнюють гілку CDR у кодбуку DIM4.
(DEFINE CDAR
  (LAMBDA (X)
    (CDR (CAR X))))

(DEFINE CDDR
  (LAMBDA (X)
    (CDR (CDR X))))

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
