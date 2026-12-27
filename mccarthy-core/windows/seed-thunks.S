/* Win64 межа для автономного насіння Маккарті.
 * Усередині seed лишається System V AMD64; тут лише точки входу та CRT-виклики.
 */
    .text

    .globl main
main:
    push    %rbp
    push    %rdi
    push    %rsi
    and     $-16, %rsp
    sub     $32, %rsp
    mov     $65001, %ecx
    call    SetConsoleOutputCP
    call    seed_sysv_main
    add     $32, %rsp
    pop     %rsi
    pop     %rdi
    pop     %rbp
    ret

/* System V printf(format, a, b, ...) -> Win64 printf. */
    .globl k_printf
k_printf:
    push    %rbp
    mov     %rsp, %rbp
    and     $-16, %rsp
    sub     $48, %rsp
    mov     %r8,  32(%rsp)
    mov     %r9,  40(%rsp)
    mov     %rcx, %r9
    mov     %rdx, %r8
    mov     %rsi, %rdx
    mov     %rdi, %rcx
    call    w_printf
    leave
    ret

/* Win64 CRT entry already receives arguments in the required registers. */
    .globl w_printf
w_printf:
    jmp     printf

/* System V exit(code) -> Win64 exit(code). */
    .globl k_exit
k_exit:
    push    %rbp
    mov     %rsp, %rbp
    and     $-16, %rsp
    sub     $32, %rsp
    mov     %edi, %ecx
    call    w_exit
    ud2

    .globl w_exit
w_exit:
    jmp     exit
