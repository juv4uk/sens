; Похідний кодогенератор для рівно двооперандної форми (PLUS A B).
; EMIT-32 надає dim-6.lisp; цей файл містить COMPILE-PLUS і COMPILE-EXPR.
; Обидва аргументи — беззнакові 16-бітні сталі.
; Вихід: B8 <A:imm32 little-endian> 05 <B:imm32 little-endian> C3.

; Перевірки йдуть послідовно: помилкова форма не передає відсутній
; або нечисловий операнд до LESSP/REMAINDER/QUOTIENT.
(DEFINE COMPILE-PLUS
  (LABEL COMPILE-PLUS
    (LAMBDA (EXPR)
      (COND
        ((ATOM EXPR) NIL)
        ((NOT (EQ (CAR EXPR) (QUOTE PLUS))) NIL)
        ((NULL (CDR EXPR)) NIL)
        ((NULL (CDR (CDR EXPR))) NIL)
        ((NOT (NULL (CDR (CDR (CDR EXPR))))) NIL)
        ((NOT (NUMBERP (CAR (CDR EXPR)))) NIL)
        ((NOT (NUMBERP (CAR (CDR (CDR EXPR))))) NIL)
        ((LESSP (CAR (CDR EXPR)) 0) NIL)
        ((NOT (LESSP (CAR (CDR EXPR)) 65536)) NIL)
        ((LESSP (CAR (CDR (CDR EXPR))) 0) NIL)
        ((NOT (LESSP (CAR (CDR (CDR EXPR))) 65536)) NIL)
        (T
          (WRITE-BYTES
            (CONS
              (BITS 10111000)
              (APPEND
                (EMIT-32 (CAR (CDR EXPR)))
                (CONS
                  (BITS 00000101)
                  (APPEND
                    (EMIT-32 (CAR (CDR (CDR EXPR))))
                    (CONS (BITS 11000011) NIL)))))))))))

(DEFINE COMPILE-EXPR
  (LABEL COMPILE-EXPR
    (LAMBDA (EXPR)
      (COND
        ((NOT (ATOM EXPR))
          (COMPILE-PLUS EXPR))
        ((NUMBERP EXPR)
          (COMPILE-RETURN EXPR))
        (T NIL)))))
