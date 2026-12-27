/* Win64 ↔ System V AMD64 перехідники автономного насіння Маккарті.
 * Семантика evaluator залишається в одному модулі; тут лише межа ABI.
 */
    .text

/* Win64 main calls into the System V seed entry. */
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

/* System V printf(format, ...) -> Win64 w_printf(format, ...).
 * Reserve 32-byte shadow space plus slots for arguments five and six.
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

/* System V exit(code) -> Win64 w_exit(code). */
    .globl k_exit
k_exit:
    sub     $40, %rsp
    mov     %edi, %ecx
    call    w_exit
    ud2

    .section .note.GNU-stack
