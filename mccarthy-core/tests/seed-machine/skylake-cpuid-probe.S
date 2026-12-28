/* Перевірка CPUID-моделі Intel Core i5-6400 / Skylake у QEMU user mode. */
    .section .rodata
profile_ok:
    .asciz "CPU_PROFILE_OK family=6 model=94 stepping=3 vendor=GenuineIntel\n"

    .text
    .globl main
main:
    push    %rbx

    /* Виробник Intel і наявність CPUID leaf 7. */
    xor     %eax, %eax
    cpuid
    cmp     $7, %eax
    jb      .profile_fail
    cmp     $0x756e6547, %ebx       /* "Genu" */
    jne     .profile_fail
    cmp     $0x49656e69, %edx       /* "ineI" */
    jne     .profile_fail
    cmp     $0x6c65746e, %ecx       /* "ntel" */
    jne     .profile_fail

    /* Зберігаємо leaf 1 для перевірки family/model/stepping та ISA. */
    mov     $1, %eax
    xor     %ecx, %ecx
    cpuid
    mov     %eax, %r8d
    mov     %ecx, %r9d
    mov     %edx, %r10d

    mov     %r8d, %eax
    and     $15, %eax
    cmp     $3, %eax
    jne     .profile_fail

    mov     %r8d, %eax
    shr     $8, %eax
    and     $15, %eax
    cmp     $6, %eax
    jne     .profile_fail

    mov     %r8d, %eax
    shr     $4, %eax
    and     $15, %eax
    mov     %r8d, %edx
    shr     $16, %edx
    and     $15, %edx
    shl     $4, %edx
    or      %edx, %eax
    cmp     $94, %eax
    jne     .profile_fail

    /* Обов'язковий базовий x86-64 набір: x87, MMX, SSE/SSE2. */
    mov     %r10d, %eax
    and     $0x06800001, %eax
    cmp     $0x06800001, %eax
    jne     .profile_fail

    /* SSE3, SSSE3, SSE4.1 та SSE4.2. */
    mov     %r9d, %eax
    and     $0x00180201, %eax
    cmp     $0x00180201, %eax
    jne     .profile_fail

    /* Можливості з профілю власника. OSXSAVE навмисно не примушуємо:
     * це ознака стану ОС, не лише апаратної підтримки CPU. */
    mov     %r9d, %eax
    and     $0x76001002, %eax
    cmp     $0x76001002, %eax
    jne     .profile_fail

    mov     $7, %eax
    xor     %ecx, %ecx
    cpuid
    mov     %ebx, %r11d
    mov     %edx, %r8d

    /* BMI1, AVX2, BMI2, RDSEED, ADX та CLFLUSHOPT. */
    mov     %r11d, %eax
    and     $0x008c0128, %eax
    cmp     $0x008c0128, %eax
    jne     .profile_fail

    /* У i5-6400 немає TSX/HLE/RTM, AVX-512F та AMX. */
    test    $0x00010810, %r11d
    jnz     .profile_fail
    test    $0x03400000, %r8d
    jnz     .profile_fail

    lea     profile_ok(%rip), %rdi
    xor     %eax, %eax
    call    printf
    xor     %eax, %eax
    pop     %rbx
    ret

.profile_fail:
    mov     $1, %eax
    pop     %rbx
    ret

    .section .note.GNU-stack,"",@progbits
