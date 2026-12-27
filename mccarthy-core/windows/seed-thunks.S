/* Перехідники ABI Win64 ↔ System V AMD64 для автономного насіння Маккарті.
 * Семантика обчислювача залишається в одному модулі; тут лише межа ABI.
 */
    .text

/* Точка входу Win64 переходить до System V точки входу насіння. */
    .globl call_seed_sysv
call_seed_sysv:
    push    %rdi
    push    %rsi
    sub     $40, %rsp
    call    seed_sysv_main
    add     $40, %rsp
    pop     %rsi
    pop     %rdi
    ret

/* System V printf(format, ...) → Win64 w_printf(format, ...).
 * Резервуємо 32 байти shadow space і місце для п'ятого та шостого аргументів.
 */
    .globl k_printf
k_printf:
    sub     $56, %rsp
    mov     %r8,  32(%rsp)
    mov     %r9,  40(%rsp)
    mov     %rcx, %r9
    mov     %rdx, %r8
    mov     %rsi, %rdx
    mov     %rdi, %rcx
    call    w_printf
    add     $56, %rsp
    ret

/* System V exit(code) → Win64 w_exit(code). */
    .globl k_exit
k_exit:
    sub     $40, %rsp
    mov     %edi, %ecx
    call    w_exit
    ud2

    .section .note.GNU-stack
