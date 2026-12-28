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
  DIM4-APPLY-CODE
  DIM4-EVAL-CODE
  DIM4-LAMBDA-CODE
  DIM4-DEFINE-CODE
  DIM4-NOT-CODE
  DIM4-NULL-CODE
  DIM4-CDAR-CODE
  DIM4-CDDR-CODE
  DIM4-CAAR-CODE
  DIM4-CADR-CODE
  DIM4-LOOKUP-CODE
  DIM4-BIND-CODE
  DIM4-EVCON-CODE
  DIM4-EVLIS-CODE
  DIM4-LIST-CODE
  DIM4-APPEND-CODE)
