; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM4 — повний локальний простір шістнадцяти чотирибітних ідентичностей.
; Місткість DIM4: 2^4 = 16; кожен код має точну ширину чотири біти.
; 0000..0111 охоплюють функції обчислювача та спискові помічники.
; 1000..1111 охоплюють базові операції ядра й точне слово BITS.
; Це кодове розміщення Lisp-проєкції, а не додатковий runtime-диспетчер.
; Арифметичні та інші математичні функції тут не вводяться: їхній рівень — DIM12+.

; Списки оточення використовують dotted pairs (NAME . VALUE), як у ядрі.
; T самовідтворюється; NIL повертається як порожнє значення.
; У звичайному виклику APPQ зберігає вже обчислені аргументи перед повторним EVAL.

(DEFINE APPLY
  (LAMBDA (F ARGS)
    (EVAL (CONS F (APPQ ARGS)) NIL)))

(DEFINE APPQ
  (LABEL APPQ
    (LAMBDA (M)
      (COND
        ((EQ M NIL) NIL)
        (T
          (CONS
            (CONS (QUOTE QUOTE) (CONS (CAR M) NIL))
            (APPQ (CDR M))))))))

(DEFINE EVAL
  (LABEL EVAL
    (LAMBDA (E A)
      (COND
        ((EQ E (QUOTE T)) T)
        ((ATOM E)
          (ASSOC E A))
        ((ATOM (CAR E))
          (COND
            ((EQ (CAR E) (QUOTE QUOTE))
              (CAR (CDR E)))
            ((EQ (CAR E) (QUOTE ATOM))
              (ATOM (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE EQ))
              (EQ
                (EVAL (CAR (CDR E)) A)
                (EVAL (CAR (CDR (CDR E))) A)))
            ((EQ (CAR E) (QUOTE COND))
              (EVCON (CDR E) A))
            ((EQ (CAR E) (QUOTE CAR))
              (CAR (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE CDR))
              (CDR (EVAL (CAR (CDR E)) A)))
            ((EQ (CAR E) (QUOTE CONS))
              (CONS
                (EVAL (CAR (CDR E)) A)
                (EVAL (CAR (CDR (CDR E))) A)))
            (T
              (EVAL
                (CONS
                  (ASSOC (CAR E) A)
                  (APPQ (EVLIS (CDR E) A)))
                A))))
        ((EQ (CAR (CAR E)) (QUOTE LABEL))
          (EVAL
            (CONS
              (CAR (CDR (CDR (CAR E))))
              (CDR E))
            (CONS
              (CONS
                (CAR (CDR (CAR E)))
                (CAR E))
              A)))
        ((EQ (CAR (CAR E)) (QUOTE LAMBDA))
          (EVAL
            (CAR (CDR (CDR (CAR E))))
            (APPEND
              (PAIR
                (CAR (CDR (CAR E)))
                (EVLIS (CDR E) A))
              A)))))))

(DEFINE EVCON
  (LABEL EVCON
    (LAMBDA (C A)
      (COND
        ((EQ C NIL) NIL)
        ((EVAL (CAR (CAR C)) A)
          (EVAL (CAR (CDR (CAR C))) A))
        (T
          (EVCON (CDR C) A))))))

(DEFINE EVLIS
  (LABEL EVLIS
    (LAMBDA (M A)
      (COND
        ((EQ M NIL) NIL)
        (T
          (CONS
            (EVAL (CAR M) A)
            (EVLIS (CDR M) A)))))))

(DEFINE ASSOC
  (LABEL ASSOC
    (LAMBDA (X A)
      (COND
        ((EQ A NIL) NIL)
        ((EQ X (CAR (CAR A)))
          (CDR (CAR A)))
        (T
          (ASSOC X (CDR A)))))))

(DEFINE PAIR
  (LABEL PAIR
    (LAMBDA (X Y)
      (COND
        ((EQ X NIL) NIL)
        (T
          (CONS
            (CONS (CAR X) (CAR Y))
            (PAIR (CDR X) (CDR Y))))))))

(DEFINE APPEND
  (LABEL APPEND
    (LAMBDA (X Y)
      (COND
        ((EQ X NIL) Y)
        (T
          (CONS
            (CAR X)
            (APPEND (CDR X) Y)))))))

; ---------------------------------------------------------------------------
; DIM — точне двійкове слово.
;
; Читач ядра розпізнає форму (BITS <слово>) до десяткового parse_int:
; аргумент читається як суцільна послідовність [01]+ і зберігається як
; атом DIM. BITS — звичайна Lisp-функція тотожності над таким словом.
; Початкові нулі й точна ширина зберігаються; список бітів не створюється.
; ---------------------------------------------------------------------------

(DEFINE BITS
  (LAMBDA (WORD)
    WORD))

; ---------------------------------------------------------------------------
; Повний кодбук DIM4: 16 різних чотирибітних ідентичностей.
; Послідовність упорядкована від 0000 до 1111 для прямої перевірки місткості.
; ---------------------------------------------------------------------------

(DEFINE DIM4-APPLY-CODE (BITS 0000))
(DEFINE DIM4-APPQ-CODE (BITS 0001))
(DEFINE DIM4-EVAL-CODE (BITS 0010))
(DEFINE DIM4-EVCON-CODE (BITS 0011))
(DEFINE DIM4-EVLIS-CODE (BITS 0100))
(DEFINE DIM4-ASSOC-CODE (BITS 0101))
(DEFINE DIM4-PAIR-CODE (BITS 0110))
(DEFINE DIM4-APPEND-CODE (BITS 0111))
(DEFINE DIM4-QUOTE-CODE (BITS 1000))
(DEFINE DIM4-ATOM-CODE (BITS 1001))
(DEFINE DIM4-CAR-CODE (BITS 1010))
(DEFINE DIM4-CDR-CODE (BITS 1011))
(DEFINE DIM4-CONS-CODE (BITS 1100))
(DEFINE DIM4-EQ-CODE (BITS 1101))
(DEFINE DIM4-COND-CODE (BITS 1110))
(DEFINE DIM4-BITS-CODE (BITS 1111))
