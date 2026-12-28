; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM4 — чотирибітний простір: усі 16 координат мають реальні функції.
; Кожна кодова ідентичність записана у заголовку DEFINE як BITS.
; DIM4: 0000 ENV-ENTRY
; DIM4: 0001 ENV-LOOKUP
; DIM4: 0010 ENV-DEFAULT
; DIM4: 0011 ENV-BIND
; DIM4: 0100 APPLY
; DIM4: 0101 ENV-VALUES
; DIM4: 0110 LIST-MAP
; DIM4: 0111 LIST-MAP-CAR
; DIM4: 1000 LIST-MAP-CDR
; DIM4: 1001 LIST-REVERSE
; DIM4: 1010 LIST-COPY
; DIM4: 1011 LIST-MEMBER
; DIM4: 1100 LIST-APPEND
; DIM4: 1101 LIST-PAIR
; DIM4: 1110 TREE-COPY
; DIM4: 1111 TREE-MEMBER
; ENV-KEYS, LIST-REVERSE-ONTO та базові процедури обчислювача — допоміжні.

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
(DEFINE (ENV-ENTRY (BITS 0000))
  (LABEL ENV-ENTRY
    (LAMBDA (KEY ENV)
      (COND
        ((EQ ENV NIL) NIL)
        ((EQ KEY (CAR (CAR ENV)))
          (CAR ENV))
        (T
          (ENV-ENTRY KEY (CDR ENV)))))))

(DEFINE (ENV-LOOKUP (BITS 0001))
  (LAMBDA (KEY ENV)
    (COND
      ((ENV-ENTRY KEY ENV)
        (CDR (ENV-ENTRY KEY ENV)))
      (T NIL))))

(DEFINE (ENV-DEFAULT (BITS 0010))
  (LABEL ENV-DEFAULT
    (LAMBDA (KEY ENV DEFAULT)
      (COND
        ((EQ ENV NIL) DEFAULT)
        ((EQ KEY (CAR (CAR ENV)))
          (CDR (CAR ENV)))
        (T
          (ENV-DEFAULT KEY (CDR ENV) DEFAULT))))))

(DEFINE (ENV-BIND (BITS 0011))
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

(DEFINE (ENV-VALUES (BITS 0101))
  (LABEL ENV-VALUES
    (LAMBDA (ENV)
      (COND
        ((EQ ENV NIL) NIL)
        (T
          (CONS
            (CDR (CAR ENV))
            (ENV-VALUES (CDR ENV))))))))

; Допоміжні функції для обходу списків; без координат DIM4.
(DEFINE (LIST-MAP (BITS 0110))
  (LABEL LIST-MAP
    (LAMBDA (FN VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        (T
          (CONS
            (APPLY FN (CONS (CAR VALUES) NIL))
            (LIST-MAP FN (CDR VALUES))))))))

(DEFINE (LIST-MAP-CAR (BITS 0111))
  (LAMBDA (PAIRS)
    (LIST-MAP (QUOTE CAR) PAIRS)))

(DEFINE (LIST-MAP-CDR (BITS 1000))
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

(DEFINE (LIST-REVERSE (BITS 1001))
  (LAMBDA (VALUES)
    (LIST-REVERSE-ONTO VALUES NIL)))

(DEFINE (LIST-COPY (BITS 1010))
  (LABEL LIST-COPY
    (LAMBDA (VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        (T
          (CONS
            (CAR VALUES)
            (LIST-COPY (CDR VALUES))))))))

(DEFINE (LIST-MEMBER (BITS 1011))
  (LABEL LIST-MEMBER
    (LAMBDA (ITEM VALUES)
      (COND
        ((EQ VALUES NIL) NIL)
        ((EQ ITEM (CAR VALUES)) VALUES)
        (T
          (LIST-MEMBER ITEM (CDR VALUES)))))))

(DEFINE (LIST-APPEND (BITS 1100))
  (LABEL LIST-APPEND
    (LAMBDA (LEFT RIGHT)
      (COND
        ((EQ LEFT NIL) RIGHT)
        (T
          (CONS
            (CAR LEFT)
            (LIST-APPEND (CDR LEFT) RIGHT)))))))

(DEFINE (LIST-PAIR (BITS 1101))
  (LABEL LIST-PAIR
    (LAMBDA (KEYS VALUES)
      (COND
        ((EQ KEYS NIL) NIL)
        (T
          (CONS
            (CONS (CAR KEYS) (CAR VALUES))
            (LIST-PAIR (CDR KEYS) (CDR VALUES))))))))

; Допоміжні функції для дерев; без координат DIM4.
(DEFINE (TREE-COPY (BITS 1110))
  (LABEL TREE-COPY
    (LAMBDA (TREE)
      (COND
        ((ATOM TREE) TREE)
        (T
          (CONS
            (TREE-COPY (CAR TREE))
            (TREE-COPY (CDR TREE))))))))

(DEFINE (TREE-MEMBER (BITS 1111))
  (LABEL TREE-MEMBER
    (LAMBDA (ITEM TREE)
      (COND
        ((ATOM TREE)
          (EQ ITEM TREE))
        ((TREE-MEMBER ITEM (CAR TREE))
          T)
        (T
          (TREE-MEMBER ITEM (CDR TREE)))))))
