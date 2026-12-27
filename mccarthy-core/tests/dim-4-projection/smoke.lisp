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
    (BITS? (QUOTE (0 1 0 1)))
    (CONS
      (BITS? (QUOTE (0 2 1)))
      (CONS
        (BITS (QUOTE (0 0 1 1)))
        (CONS
          (BITS-WORD? (BITS (QUOTE (0 0 1 1))))
          (CONS
            (BITS-WIDTH (BITS (QUOTE (0 0 1 1))))
            (CONS
              (BITS-DATA (BITS (QUOTE (0 0 1 1))))
              (CONS
                (BITS-EQUAL?
                  (BITS (QUOTE (0 0 1 1)))
                  (BITS (QUOTE (1 1))))
                (CONS
                  (BITS-EQUAL?
                    (BITS (QUOTE (0 0 1 1)))
                    (BITS (QUOTE (0 0 1 1))))
                  (CONS
                    (BITS-APPEND
                      (BITS (QUOTE (0 1)))
                      (BITS (QUOTE (1 0))))
                    (CONS
                      (BITS-TO-FIXNUM
                        (BITS (QUOTE (0 0 1 1))))
                      (CONS
                        (FIXNUM-TO-BITS 3 4)
                        (CONS
                          (FIXNUM-TO-BITS 4 2)
                          (CONS
                            (FIXNUM-TO-BITS -1 4)
                            (CONS
                              (BITS-WIDTH (BITS (QUOTE (0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0))))
                              (CONS
                                (BITS-TO-FIXNUM (BITS (QUOTE (0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0))))
                                NIL))))))))))))))))
