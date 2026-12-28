; Вузький виконуваний зріз генератора коду повного evaluator SENS.
; BYTE-WORD надає dim-6.lisp; цей файл містить лише COMPILE-RETURN.
; COMPILE-RETURN приймає беззнакове 16-бітне ціле й видає B8 <imm32> C3.
; Безпосереднє значення формується з двох згенерованих байтів у порядку little-endian.
; Результат — сирий фрагмент x86-64-функції, а не ELF/PE-файл чи повний компілятор.

(DEFINE COMPILE-RETURN
  (LABEL COMPILE-RETURN
    (LAMBDA (N)
      (COND
        ((AND (NUMBERP N)
              (NOT (LESSP N 0))
              (LESSP N 65536))
         (WRITE-BYTES
           (LIST
             (BITS 10111000)
             (BYTE-WORD (REMAINDER N 256))
             (BYTE-WORD (QUOTIENT N 256))
             (BITS 00000000)
             (BITS 00000000)
             (BITS 11000011))))
        (T NIL)))))
