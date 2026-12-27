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
                        NIL)))))))))))
(CONS
  (BITS 3 4)
  (CONS
  (BITS 3 2)
  (CONS
  (BITS 0 4)
  (CONS
  (BITS 15 4)
  (CONS
  (BITS 1 4)
  (CONS
  (BITS 1 1)
  (CONS
  (BITS 1023 10)
  (CONS
  (BITS 16 4)
  (CONS
  (BITS -1 4)
  (CONS
  (BITS 3 0)
  (CONS
  (BITS (QUOTE A) 4)
  (CONS
  (BITS 3 (QUOTE A))
  NIL))))))))))))
)
