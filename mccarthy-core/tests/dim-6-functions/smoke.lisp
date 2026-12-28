(LIST
  (ACONS
    (QUOTE Y)
    (QUOTE B)
    (QUOTE ((X . A))))
  (RASSOC
    (QUOTE B)
    (QUOTE ((X . A) (Y . B) (Z . C))))
  (RASSOC
    (QUOTE Q)
    (QUOTE ((X . A) (Y . B))))
  (SUBLIS
    (QUOTE ((X . A) (Y . B)))
    (QUOTE (X Y (X . Y) Z)))
  (SUBLIS
    (QUOTE ((X . NIL)))
    (QUOTE (X Y)))
  (SUBLIS
    (QUOTE ((X . (P Q)) (P . R)))
    (QUOTE (X))))
