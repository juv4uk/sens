(APPEND
  (CONS
    (APPLY (QUOTE CONS) (QUOTE (A B)))
    (CONS
      (APPQ (QUOTE (A B)))
      (CONS
        (EVAL (QUOTE ((LAMBDA (X) (CONS X X)) (QUOTE A))) NIL)
        (CONS
          (EVAL (QUOTE ((LABEL ID (LAMBDA (X) X)) (QUOTE A))) NIL)
          (CONS
            (EVAL
              (QUOTE (ID (QUOTE Z)))
              (QUOTE ((ID . (LAMBDA (X) X)))))
            (CONS
              (EVAL
                (QUOTE (COND ((QUOTE T) (QUOTE YES)) (T (QUOTE NO))))
                NIL)
              (CONS
                (EVCON (QUOTE (((QUOTE T) (QUOTE YES)))) NIL)
                (CONS
                  (EVLIS (QUOTE ((QUOTE A) (QUOTE B))) NIL)
                  (CONS
                    (ASSOC (QUOTE X) (QUOTE ((X . VALUE))))
                    (CONS
                      (PAIR (QUOTE (X Y)) (QUOTE (A B)))
                      (CONS
                        (APPEND (QUOTE (A B)) (QUOTE (C D)))
                        NIL))))))))))))
(LIST
  (BITS 010)
  (BITS 00101)
  (BITS 111)
  (BITS 0)
  (BITS 1)
  (PLUS 010 1)
  (EQ (BITS 010) (BITS 10))
  (EQ (QUOTE BITS) (QUOTE BITS)))

D4-CODE-APPLY
D4-CODE-APPQ
D4-CODE-EVAL
D4-CODE-EVCON
D4-CODE-EVLIS
D4-CODE-ASSOC
D4-CODE-PAIR
D4-CODE-APPEND
D4-CODE-EMPTY
D4-CODE-QUOTE
D4-CODE-ATOM
D4-CODE-REST
D4-CODE-FIRST
D4-CODE-EQ
D4-CODE-COND
D4-CODE-CONS

(LIST
  D4-APPLY-CODE
  D4-APPQ-CODE
  D4-EVAL-CODE
  D4-EVCON-CODE
  D4-EVLIS-CODE
  D4-ASSOC-CODE
  D4-PAIR-CODE
  D4-APPEND-CODE
  D4-QUOTE-CODE
  D4-ATOM-CODE
  D4-CAR-CODE
  D4-CDR-CODE
  D4-CONS-CODE
  D4-EQ-CODE
  D4-COND-CODE
  D4-BITS-CODE)
