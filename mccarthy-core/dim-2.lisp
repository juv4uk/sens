; SPDX-License-Identifier: SEE LICENSE IN LICENSE
; DIM2 / D2 — чотири точні двобітні структурні знаки.
; Коди є DIM-словами; BITS зберігає обидва біти, зокрема початковий нуль.
; Це позначення структури, а не викличні функції.

; D2:00 — пропуск / роздільник.
(DEFINE D2-SEPARATOR-CODE (BITS 00))

; D2:01 — закрити.
(DEFINE D2-CLOSE-CODE (BITS 01))

; D2:10 — відкрити.
(DEFINE D2-OPEN-CODE (BITS 10))

; D2:11 — крапка.
(DEFINE D2-DOT-CODE (BITS 11))

D2-SEPARATOR-CODE
D2-CLOSE-CODE
D2-OPEN-CODE
D2-DOT-CODE
