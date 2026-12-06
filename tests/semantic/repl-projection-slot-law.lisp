; RED witness for the live projection accessor.
; D3:000 is the canonical structural empty coordinate, but its six
; projection cells are PRESENT with empty payloads: Present(()) = (()).
; The legacy accessor currently returns only (), losing this distinction.
(нехай
  ((таблиця-д3
     (як-є
       (domain-table-1
         ("000" (ук ()) (укр ()) (san ()) (en ()) (LISP ()) (sym ())))))
   (фактична-комірка
     (репл-поле-поверхні ук
       (решта (перше (решта таблиця-д3)))))
   (очікувана-комірка
     (сполучити (як-є ()) (як-є ()))))
  (за-умовою
    ((однакові? фактична-комірка очікувана-комірка) так)
    ні))
