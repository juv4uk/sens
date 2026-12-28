(LIST
  (PAIRLIS
    (QUOTE (X Y))
    (QUOTE (A B))
    (QUOTE ((Z . C))))
  (PAIRLIS NIL NIL (QUOTE ((Z . C))))
  (PAIRLIS
    (QUOTE (P))
    (QUOTE (Q))
    NIL)
  (PAIRLIS
    (QUOTE (A B C))
    (QUOTE (X Y Z))
    (QUOTE ((D . W)))))

(LIST
  (EVALQUOTE
    (QUOTE CONS)
    (QUOTE ((QUOTE A) (QUOTE B))))
  (EVALQUOTE
    (QUOTE CAR)
    (QUOTE ((QUOTE (A . B)))))
  (EVALQUOTE
    (QUOTE ATOM)
    (QUOTE ((QUOTE A)))))

(LIST DIM5-PAIRLIS-CODE DIM5-EVALQUOTE-CODE)
