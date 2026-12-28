/* Win64-виклик із C-драйвера до System V AMD64 evaluator. */
    .text
    .globl seed_eval_call
seed_eval_call:
    push    %rdi
    push    %rsi
    sub     $40, %rsp
    mov     %rcx, %rdi
    mov     %rdx, %rsi
    call    eval
    add     $40, %rsp
    pop     %rsi
    pop     %rdi
    ret

    .section .note.GNU-stack
