# S-RS-00 — Resource capability profile absent

**Статус:** NOT_VERIFIED / NOT_APPLICABLE на чинному Contract 12 surface

P2 (resource capabilities: open/use/close, no ambient authority) **ще не
ратифікований** як admitted API. Тому виконувані `S-RS-0x.lisp` навмисно
**не** додані: вони або вимагали б вигаданого API, або тестували б host
побічні ефекти поза семантикою SENS.

Коли P2 API з’явиться в `lib/domains` + admission, додати:

- S-RS-01 positive open-use-close
- S-RS-02 negative use-after-close
- S-RS-03 negative double-close
- S-RS-04 negative capability not passed to thunk
