/* Перевірка System V AMD64 ABI кожної відкритої точки входу насіння. */
    .text
    .globl main

main:
    push    %rbp
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp

    /* Основний запуск зберігає дві траси та внутрішні перевірки ATOM/EQ. */
    lea     mccarthy_program_main(%rip), %r11
    xor     %edi, %edi
    xor     %esi, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    test    %eax, %eax
    jnz     .Labi_fail

    /* Створити одну справжню комірку для окремих перевірок CAR/CDR. */
    lea     cons(%rip), %r11
    mov     $3, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    test    $15, %rax
    jnz     .Labi_fail
    mov     %rax, .Lprobe_cell(%rip)

    lea     car(%rip), %r11
    mov     .Lprobe_cell(%rip), %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $3, %rax
    jne     .Labi_fail

    lea     cdr(%rip), %r11
    mov     .Lprobe_cell(%rip), %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    /* Побудувати список A B C для незалежних перевірок композицій car/cdr. */
    lea     cons(%rip), %r11
    mov     $7, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    test    $15, %rax
    jnz     .Labi_fail
    mov     %rax, %r12

    lea     cons(%rip), %r11
    mov     $5, %edi
    mov     %r12, %rsi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    mov     %rax, %r13

    lea     cons(%rip), %r11
    mov     $3, %edi
    mov     %r13, %rsi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    mov     %rax, %r14

    lea     cadr(%rip), %r11
    mov     %r14, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $5, %rax
    jne     .Labi_fail

    lea     caddr(%rip), %r11
    mov     %r14, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $7, %rax
    jne     .Labi_fail

    lea     cdr(%rip), %r11
    mov     %r14, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    mov     %rax, %rdi
    lea     cdr(%rip), %r11
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     %r12, %rax
    jne     .Labi_fail

    /* Зовнішня пара має car=(A B C); перевіряємо CAAR/CADAR/CADDAR. */
    lea     cons(%rip), %r11
    mov     %r14, %rdi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    mov     %rax, %r15

    lea     caar(%rip), %r11
    mov     %r15, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $3, %rax
    jne     .Labi_fail

    lea     cadar(%rip), %r11
    mov     %r15, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $5, %rax
    jne     .Labi_fail

    lea     caddar(%rip), %r11
    mov     %r15, %rdi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $7, %rax
    jne     .Labi_fail

    /* Атом без прив'язки повертає NIL: перевірка ABI окремого evaluator. */
    lea     eval(%rip), %r11
    mov     $3, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    /* ASSOC і рекурсивні операції списків: порожні базові випадки. */
    lea     assoc(%rip), %r11
    mov     $3, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    lea     pair(%rip), %r11
    mov     $1, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    lea     append(%rip), %r11
    mov     $1, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    lea     evlis(%rip), %r11
    mov     $1, %edi
    mov     $1, %esi
    call    .Labi_call
    test    %edx, %edx
    jnz     .Labi_fail
    cmp     $1, %rax
    jne     .Labi_fail

    xor     %eax, %eax
    jmp     .Labi_done

.Labi_fail:
    mov     $1, %eax

.Labi_done:
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    pop     %rbp
    ret

/*
 * Вхід: r11 = адреса функції, rdi/rsi = її аргументи.
 * Вихід: rax = результат функції, edx = 0/1 (ABI PASS/FAIL).
 * Збережені регістри засіваються після збереження кадру самої проби.
 */
.Labi_call:
    push    %rbp
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp

    mov     $0x55667788, %ebp
    mov     $0x11223344, %ebx
    mov     $0x22334455, %r12d
    mov     $0x33445566, %r13d
    mov     $0x44556677, %r14d
    mov     $0x66778899, %r15d
    call    *%r11
    mov     %rax, (%rsp)

    mov     $0x55667788, %eax
    cmp     %rax, %rbp
    jne     .Labi_call_fail
    mov     $0x11223344, %eax
    cmp     %rax, %rbx
    jne     .Labi_call_fail
    mov     $0x22334455, %eax
    cmp     %rax, %r12
    jne     .Labi_call_fail
    mov     $0x33445566, %eax
    cmp     %rax, %r13
    jne     .Labi_call_fail
    mov     $0x44556677, %eax
    cmp     %rax, %r14
    jne     .Labi_call_fail
    mov     $0x66778899, %eax
    cmp     %rax, %r15
    jne     .Labi_call_fail

    xor     %edx, %edx
    jmp     .Labi_call_done

.Labi_call_fail:
    mov     $1, %edx

.Labi_call_done:
    mov     (%rsp), %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    pop     %rbp
    ret

    .section .bss
    .align 8
.Lprobe_cell:
    .skip 8

    .section .note.GNU-stack,"",@progbits
