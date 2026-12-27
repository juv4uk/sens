# Провенанс тесту Lisp-проєкції D4

- Історичні формули APPLY, APPQ, EVAL, EVCON і EVLIS: John McCarthy, “Recursive Functions of Symbolic Expressions and Their Computation by Machine, Part I” (1960), с. 16–18; локальна транскрипція й посилання: docs/correspondence/mccarthy-1960-eval-apply-primary-source-2026-08-28.md.
- ASSOC, PAIR і APPEND подано звичайними Lisp-визначеннями. Пари оточення — dotted pairs (NAME . VALUE), як у чинному mccarthy-kernel.s (гілки LABEL/LAMBDA та внутрішня ASSOC).
- EVAL явно повертає T для атома T, відповідно до фактичного ядра. У гілці звичайного виклику EVLIS обгортається в APPQ: це зберігає вже обчислені значення під час повторного EVAL, як у робочій реалізації ядра.
- EVCON повертає NIL для порожнього списку умов, щоб визначення мало явний базовий випадок.
- smoke.lisp виконується разом із самим dim-4.lisp; тест не копіює визначення, тож перевіряється саме файл-проєкція.
