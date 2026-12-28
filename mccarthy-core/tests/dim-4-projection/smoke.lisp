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

(LIST
  (CAR (QUOTE (A . B)))
  (CDR (QUOTE (A . B)))
  (CONS (QUOTE A) (QUOTE B))
  (QUOTE A))
