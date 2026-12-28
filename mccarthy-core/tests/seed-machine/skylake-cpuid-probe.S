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
    jb      .fail_leaf
    cmp     $0x756e6547, %ebx       /* "Genu" */
    jne     .fail_vendor_ebx
    cmp     $0x49656e69, %edx       /* "ineI" */
    jne     .fail_vendor_edx
    cmp     $0x6c65746e, %ecx       /* "ntel" */
    jne     .fail_vendor_ecx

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
    jne     .fail_stepping

    mov     %r8d, %eax
    shr     $8, %eax
    and     $15, %eax
    cmp     $6, %eax
    jne     .fail_family

    mov     %r8d, %eax
    shr     $4, %eax
    and     $15, %eax
    mov     %r8d, %edx
    shr     $16, %edx
    and     $15, %edx
    shl     $4, %edx
    or      %edx, %eax
    cmp     $94, %eax
    jne     .fail_model

    /* Обов'язковий базовий x86-64 набір: x87, MMX, SSE/SSE2. */
    mov     %r10d, %eax
    and     $0x06800001, %eax
    cmp     $0x06800001, %eax
    jne     .fail_base_edx

    /* SSE3, SSSE3, SSE4.1 та SSE4.2. */
    mov     %r9d, %eax
    and     $0x00180201, %eax
    cmp     $0x00180201, %eax
    jne     .fail_base_ecx

    /* Можливості з профілю власника. OSXSAVE навмисно не примушуємо:
     * це ознака стану ОС, не лише апаратної підтримки CPU. */
    mov     %r9d, %eax
    and     $0x76001002, %eax
    cmp     $0x76001002, %eax
    jne     .fail_gated_ecx

    mov     $7, %eax
    xor     %ecx, %ecx
    cpuid
    mov     %ebx, %r11d
    mov     %edx, %r8d

    /* Перевіряємо кожну ознаку окремо, щоб відрізнити обмеження QEMU TCG. */
    test    $0x00000008, %r11d       /* BMI1 */
    jz      .fail_bmi1
    test    $0x00000020, %r11d       /* AVX2 */
    jz      .fail_avx2
    test    $0x00000100, %r11d       /* BMI2 */
    jz      .fail_bmi2
    test    $0x00040000, %r11d      /* RDSEED */
    jz      .fail_rdseed
    test    $0x00080000, %r11d      /* ADX */
    jz      .fail_adx
    test    $0x00800000, %r11d      /* CLFLUSHOPT */
    jz      .fail_clflushopt

    /* У i5-6400 немає TSX/HLE/RTM, AVX-512F та AMX. */
    test    $0x00010810, %r11d
    jnz     .fail_tsx_avx512
    test    $0x03400000, %r8d
    jnz     .fail_amx

    lea     profile_ok(%rip), %rdi
    xor     %eax, %eax
    call    printf
    xor     %eax, %eax
    pop     %rbx
    ret

.fail_leaf:
    mov     $10, %eax
    jmp     .profile_done
.fail_vendor_ebx:
    mov     $11, %eax
    jmp     .profile_done
.fail_vendor_edx:
    mov     $12, %eax
    jmp     .profile_done
.fail_vendor_ecx:
    mov     $13, %eax
    jmp     .profile_done
.fail_stepping:
    mov     $20, %eax
    jmp     .profile_done
.fail_family:
    mov     $21, %eax
    jmp     .profile_done
.fail_model:
    mov     $22, %eax
    jmp     .profile_done
.fail_base_edx:
    mov     $30, %eax
    jmp     .profile_done
.fail_base_ecx:
    mov     $31, %eax
    jmp     .profile_done
.fail_gated_ecx:
    mov     $32, %eax
    jmp     .profile_done
.fail_bmi1:
    mov     $40, %eax
    jmp     .profile_done
.fail_avx2:
    mov     $41, %eax
    jmp     .profile_done
.fail_bmi2:
    mov     $42, %eax
    jmp     .profile_done
.fail_rdseed:
    mov     $43, %eax
    jmp     .profile_done
.fail_adx:
    mov     $44, %eax
    jmp     .profile_done
.fail_clflushopt:
    mov     $45, %eax
    jmp     .profile_done
.fail_tsx_avx512:
    mov     $46, %eax
    jmp     .profile_done
.fail_amx:
    mov     $47, %eax
.profile_done:
    pop     %rbx
    ret

    .section .note.GNU-stack,"",@progbits
