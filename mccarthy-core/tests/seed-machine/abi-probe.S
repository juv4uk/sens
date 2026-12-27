/* Перевірка збереження регістрів System V AMD64 навколо точки входу насіння. */
    .text
    .globl main
main:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp

    movabs  $0x1122334455667788, %rbx
    movabs  $0x2233445566778899, %r12
    movabs  $0x33445566778899aa, %r13
    movabs  $0x445566778899aabb, %r14
    call    mccarthy_program_main

    movabs  $0x1122334455667788, %rax
    cmp     %rax, %rbx
    jne     .abi_fail
    movabs  $0x2233445566778899, %rax
    cmp     %rax, %r12
    jne     .abi_fail
    movabs  $0x33445566778899aa, %rax
    cmp     %rax, %r13
    jne     .abi_fail
    movabs  $0x445566778899aabb, %rax
    cmp     %rax, %r14
    jne     .abi_fail

    xor     %eax, %eax
    jmp     .abi_done
.abi_fail:
    mov     $1, %eax
.abi_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

    .section .note.GNU-stack,"",@progbits
