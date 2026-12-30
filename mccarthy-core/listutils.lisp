(DEFINE PAIRUP
  (LABEL PAIRUP
    (LAMBDA (X) (CONS X X))))

(DEFINE MYMAP
  (LABEL MYMAP
    (LAMBDA (F X)
      (COND ((EQ X NIL) NIL)
            (T (CONS (F (CAR X)) (MYMAP F (CDR X))))))))

(приєднати (QUOTE (A B)) (QUOTE (C D)))
(зворот (QUOTE (A B C)))
(MYMAP PAIRUP (QUOTE (A B C)))
