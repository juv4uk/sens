; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM4 — чотирибітний простір ідентичностей: 16 можливих координат.
; Єдине прямо задане призначення в цій проєкції:
; DIM4: 0100 APPLY
; ENV/LIST/TREE нижче — допоміжні функції, не координати DIM4.
; Базові процедури обчислювача визначені окремо від кодових ідентичностей.

(DEFINE (APPLY (BITS 0100))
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


; Допоміжні функції для середовищ; без координат DIM4.
(DEFINE ENV-ENTRY
  (LABEL ENV-ENTRY
    (LAMBDA (KEY ENV)
      (COND
        ((EQ ENV NIL) NIL)
        ((EQ KEY (CAR (CAR ENV)))
          (CAR ENV))
        (T
          (ENV-ENTRY KEY (CDR ENV)))))))

(DEFINE ENV-LOOKUP
  (LAMBDA (KEY ENV)
    (COND
      ((ENV-ENTRY KEY ENV)
        (CDR (ENV-ENTRY KEY ENV)))
      (T NIL))))

(DEFINE ENV-DEFAULT
  (LABEL ENV-DEFAULT
    (LAMBDA (KEY ENV DEFAULT)
      (COND
        ((EQ ENV NIL) DEFAULT)
        ((EQ KEY (CAR (CAR ENV)))
          (CDR (CAR ENV)))
        (T
          (ENV-DEFAULT KEY (CDR ENV) DEFAULT))))))

(DEFINE ENV-BIND
  (LAMBDA (KEY VALUE ENV)
    (CONS
      (CONS KEY VALUE)
      ENV)))

(DEFINE ENV-KEYS
  (LABEL ENV-KEYS
    (LAMBDA (ENV)
      (COND
        ((EQ ENV NIL) NIL)
        (T
          (CONS
            (CAR (CAR ENV))
            (ENV-KEYS (CDR ENV))))))))

(DEFINE ENV-VALUES
  (LABEL ENV-VALUES
    (LAMBDA (ENV)
      (COND
        ((EQ ENV NIL) NIL)
        (T
          (CONS
            (CDR (CAR ENV))
            (ENV-VALUES (CDR ENV))))))))

; Допоміжні функції для обходу списків; без координат DIM4.
(DEFINE LIST-MAP
  (LABEL LIST-MAP
    (LAMBDA (FN VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        (T
          (CONS
            (APPLY FN (CONS (CAR VALUES) NIL))
            (LIST-MAP FN (CDR VALUES))))))))

(DEFINE LIST-MAP-CAR
  (LAMBDA (PAIRS)
    (LIST-MAP (QUOTE CAR) PAIRS)))

(DEFINE LIST-MAP-CDR
  (LAMBDA (PAIRS)
    (LIST-MAP (QUOTE CDR) PAIRS)))

(DEFINE LIST-REVERSE-ONTO
  (LABEL LIST-REVERSE-ONTO
    (LAMBDA (VALUES RESULT)
      (COND
        ((EQ VALUES NIL) RESULT)
        (T
          (LIST-REVERSE-ONTO
            (CDR VALUES)
            (CONS (CAR VALUES) RESULT)))))))

(DEFINE LIST-REVERSE
  (LAMBDA (VALUES)
    (LIST-REVERSE-ONTO VALUES NIL)))

(DEFINE LIST-COPY
  (LABEL LIST-COPY
    (LAMBDA (VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        (T
          (CONS
            (CAR VALUES)
            (LIST-COPY (CDR VALUES))))))))

(DEFINE LIST-MEMBER
  (LABEL LIST-MEMBER
    (LAMBDA (ITEM VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        ((EQ ITEM (CAR VALUES)) VALUES)
        (T
          (LIST-MEMBER ITEM (CDR VALUES)))))))

(DEFINE LIST-APPEND
  (LABEL LIST-APPEND
    (LAMBDA (LEFT RIGHT)
      (COND
        ((EQ LEFT NIL) RIGHT)
        (T
          (CONS
            (CAR LEFT)
            (LIST-APPEND (CDR LEFT) RIGHT)))))))

(DEFINE LIST-PAIR
  (LABEL LIST-PAIR
    (LAMBDA (KEYS VALUES)
      (COND
        ((EQ KEYS NIL) NIL)
        (T
          (CONS
            (CONS (CAR KEYS) (CAR VALUES))
            (LIST-PAIR (CDR KEYS) (CDR VALUES))))))))

; Допоміжні функції для дерев; без координат DIM4.
(DEFINE TREE-COPY
  (LABEL TREE-COPY
    (LAMBDA (TREE)
      (COND
        ((ATOM TREE) TREE)
        (T
          (CONS
            (TREE-COPY (CAR TREE))
            (TREE-COPY (CDR TREE))))))))

(DEFINE TREE-MEMBER
  (LABEL TREE-MEMBER
    (LAMBDA (ITEM TREE)
      (COND
        ((ATOM TREE)
          (EQ ITEM TREE))
        ((TREE-MEMBER ITEM (CAR TREE))
          T)
        (T
          (TREE-MEMBER ITEM (CDR TREE)))))))
