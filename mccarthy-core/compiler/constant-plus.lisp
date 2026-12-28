; Похідний кодогенератор для рівно двооперандної форми (PLUS A B).
; Обидва аргументи — беззнакові 16-бітні сталі.
; Вихід: B8 <A:imm32 little-endian> 05 <B:imm32 little-endian> C3.

(DEFINE EMIT-32
  (LABEL EMIT-32
    (LAMBDA (N)
      (LIST
        (BYTE-WORD (REMAINDER N 256))
        (BYTE-WORD (QUOTIENT N 256))
        (BITS 00000000)
        (BITS 00000000)))))

(DEFINE COMPILE-PLUS
  (LABEL COMPILE-PLUS
    (LAMBDA (EXPR)
      (COND
        ((AND
           (NOT (ATOM EXPR))
           (EQ (CAR EXPR) (QUOTE PLUS))
           (NUMBERP (CAR (CDR EXPR)))
           (NUMBERP (CAR (CDR (CDR EXPR))))
           (NOT (LESSP (CAR (CDR EXPR)) 0))
           (LESSP (CAR (CDR EXPR)) 65536)
           (NOT (LESSP (CAR (CDR (CDR EXPR))) 0))
           (LESSP (CAR (CDR (CDR EXPR))) 65536)
           (EQ (CDR (CDR (CDR EXPR))) NIL))
         (WRITE-BYTES
           (CONS
             (BITS 10111000)
             (APPEND
               (EMIT-32 (CAR (CDR EXPR)))
               (CONS
                 (BITS 00000101)
                 (APPEND
                   (EMIT-32 (CAR (CDR (CDR EXPR))))
                   (CONS (BITS 11000011) NIL)))))))
        (T NIL)))))

(DEFINE COMPILE-EXPR
  (LABEL COMPILE-EXPR
    (LAMBDA (EXPR)
      (COND
        ((NUMBERP EXPR)
          (COMPILE-RETURN EXPR))
        ((NOT (ATOM EXPR))
          (COMPILE-PLUS EXPR))
        (T NIL)))))
