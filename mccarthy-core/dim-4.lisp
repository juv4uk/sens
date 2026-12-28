; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM4 — чотирибітний простір із 16 можливих позицій; 15 наразі призначені.
; DIM3 уже визначає вісім трьохбітних основ; DIM4 не дублює їх як резиденти.
; Розпорядження власника від 2026-12-28 відкликає призначення CDDR у 0111;
; 000 EMPTY  -> 0000 APPLY  / 0001 EVAL
; 001 QUOTE  -> 0010 LAMBDA / 0011 DEFINE
; 010 ATOM   -> 0100 NOT    / 0101 NULL
; цей припис уточнює #3272 лише для цієї позиції. 0111 залишається незайнятою.
; 011 CDR    -> 0110 CDAR   / 0111 НЕ ПРИЗНАЧЕНО
; 100 CAR    -> 1000 CAAR   / 1001 CADR
; 101 EQ     -> 1010 LOOKUP / 1011 BIND
; 110 COND   -> 1100 EVCON  / 1101 EVLIS
; 111 CONS   -> 1110 LIST   / 1111 APPEND
; APPQ, ASSOC, PAIR і BITS нижче — допоміжні визначення проєкції, не позиції DIM4.
; Кодбук фіксує ідентичності, але сам не створює окремого runtime-диспетчера.
; Арифметичні й математичні функції належать DIM12+.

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
; У DIM4 призначено 15 із 16 можливих чотирибітних позицій.
; 0111 залишається незайнятою; нову ідентичність визначає лише власник.
; ---------------------------------------------------------------------------

(DEFINE DIM4-APPLY-CODE (BITS 0000))
(DEFINE DIM4-EVAL-CODE (BITS 0001))
(DEFINE DIM4-LAMBDA-CODE (BITS 0010))
(DEFINE DIM4-DEFINE-CODE (BITS 0011))
(DEFINE DIM4-NOT-CODE (BITS 0100))
(DEFINE DIM4-NULL-CODE (BITS 0101))
(DEFINE DIM4-CDAR-CODE (BITS 0110))
(DEFINE DIM4-CAAR-CODE (BITS 1000))
(DEFINE DIM4-CADR-CODE (BITS 1001))
(DEFINE DIM4-LOOKUP-CODE (BITS 1010))
(DEFINE DIM4-BIND-CODE (BITS 1011))
(DEFINE DIM4-EVCON-CODE (BITS 1100))
(DEFINE DIM4-EVLIS-CODE (BITS 1101))
(DEFINE DIM4-LIST-CODE (BITS 1110))
(DEFINE DIM4-APPEND-CODE (BITS 1111))
