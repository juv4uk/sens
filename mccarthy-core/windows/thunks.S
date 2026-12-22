/* Перехідники для TCC: ядро викликає по-лінуксовому (System V: rdi, rsi,
 * rdx, rcx, r8, r9), а C-функції, зібрані TCC, чекають по-віндовому
 * (rcx, rdx, r8, r9, далі стек). Для zig cc вони не потрібні: там це робить
 * __attribute__((sysv_abi)). Макросів асемблер TCC не знає, тому кожен
 * перехідник записано повністю. */
    .text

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

    .globl k_fprintf
k_fprintf:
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
    call    w_fprintf
    leave
    ret

    .globl k_snprintf
k_snprintf:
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
    call    w_snprintf
    leave
    ret

    .globl k_fopen
k_fopen:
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
    call    w_fopen
    leave
    ret

    .globl k_fread
k_fread:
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
    call    w_fread
    leave
    ret

    .globl k_fclose
k_fclose:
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
    call    w_fclose
    leave
    ret

    .globl k_fflush
k_fflush:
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
    call    w_fflush
    leave
    ret

    .globl k_fgets
k_fgets:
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
    call    w_fgets
    leave
    ret

    .globl k_exit
k_exit:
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
    call    w_exit
    leave
    ret

    .globl k_strchr
k_strchr:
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
    call    w_strchr
    leave
    ret

    .globl k_strrchr
k_strrchr:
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
    call    w_strrchr
    leave
    ret

    .globl k_getenv
k_getenv:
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
    call    w_getenv
    leave
    ret

    .globl k_getrlimit
k_getrlimit:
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
    call    w_getrlimit
    leave
    ret

    .globl k_setrlimit
k_setrlimit:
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
    call    w_setrlimit
    leave
    ret

/* Зворотний бік: C кличе ядро. rcx, rdx -> rdi, rsi; rdi та rsi у Windows
 * має зберегти той, кого викликали. */
    .globl call_kernel
call_kernel:
    push    %rbp
    mov     %rsp, %rbp
    push    %rdi
    push    %rsi
    mov     %rcx, %rdi
    mov     %rdx, %rsi
    call    kernel_main
    pop     %rsi
    pop     %rdi
    pop     %rbp
    ret
