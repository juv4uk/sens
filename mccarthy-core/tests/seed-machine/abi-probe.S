/* Перевірка збереження регістрів System V AMD64 навколо точки входу насіння. */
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

    mov     $0x55667788, %ebp
    mov     $0x11223344, %ebx
    mov     $0x22334455, %r12d
    mov     $0x33445566, %r13d
    mov     $0x44556677, %r14d
    mov     $0x66778899, %r15d
    call    mccarthy_program_main

    mov     $0x55667788, %eax
    cmp     %rax, %rbp
    jne     .abi_fail
    mov     $0x11223344, %eax
    cmp     %rax, %rbx
    jne     .abi_fail
    mov     $0x22334455, %eax
    cmp     %rax, %r12
    jne     .abi_fail
    mov     $0x33445566, %eax
    cmp     %rax, %r13
    jne     .abi_fail
    mov     $0x44556677, %eax
    cmp     %rax, %r14
    jne     .abi_fail
    mov     $0x66778899, %eax
    cmp     %rax, %r15
    jne     .abi_fail

    xor     %eax, %eax
    jmp     .abi_done
.abi_fail:
    mov     $1, %eax
.abi_done:
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    pop     %rbp
    ret

    .section .note.GNU-stack,"",@progbits
