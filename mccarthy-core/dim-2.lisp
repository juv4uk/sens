; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM2 — чотири точні двобітні структурні знаки.
; Коди є DIM-словами; BITS зберігає обидва біти, зокрема початковий нуль.
; Це позначення структури, а не викличні функції.

; DIM2:00 — пропуск / роздільник.
(DEFINE DIM2-SEPARATOR-CODE (BITS 00))

; DIM2:01 — закрити.
(DEFINE DIM2-CLOSE-CODE (BITS 01))

; DIM2:10 — відкрити.
(DEFINE DIM2-OPEN-CODE (BITS 10))

; DIM2:11 — крапка.
(DEFINE DIM2-DOT-CODE (BITS 11))

DIM2-SEPARATOR-CODE
DIM2-CLOSE-CODE
DIM2-OPEN-CODE
DIM2-DOT-CODE
