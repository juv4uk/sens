/* os-linux.s -- ядро без libc: власний вхід _start і ті 16 функцій, яких
 * ядро (mccarthy-kernel.s) потребує від libc, лише через системні виклики
 * Linux x86-64. Задача #6804 (САМОЗБІРКА 2, епік #6802).
 *
 * Збирання: bash cc-kernel.sh ВИХІД -- gcc -nostdlib -static, без glibc.
 * Асемблер ядра не змінюється: він і далі кличе printf, fopen тощо, а тут
 * лежать їхні власні реалізації під тими самими іменами. Windows цим файлом
 * не користується -- там ці імена закриває windows/shim.c.
 *
 * Що вміє рівно стільки, скільки треба ядру (перевірено nm -u):
 *   printf / fprintf / snprintf -- формати %ld %d %s %c %.*s %%;
 *   fopen лише для читання ("r"); fread; fclose; fgets; fflush;
 *   exit; strchr; strrchr; getenv; getrlimit; setrlimit; stdin; stderr.
 *
 * Поведінка навмисно як у glibc там, де її видно ззовні:
 *   - stdout буферизований (4096 байт), а якщо це термінал -- порядково;
 *     stderr без буфера; exit і fflush(NULL) скидають stdout;
 *   - fread(NULL) падає з SIGSEGV, як і glibc (ядро в одному місці не
 *     перевіряє fopen);
 *   - %s з NULL друкує "(null)".
 */

        .equ SYS_READ,        0
        .equ SYS_WRITE,       1
        .equ SYS_OPEN,        2
        .equ SYS_CLOSE,       3
        .equ SYS_IOCTL,       16
        .equ SYS_GETRLIMIT,   97
        .equ SYS_SETRLIMIT,   160
        .equ SYS_EXIT_GROUP,  231
        .equ EINTR,           4
        .equ TCGETS,          0x5401
        .equ O_RDONLY,        0
        .equ O_CLOEXEC,       0x80000
        .equ OUTBUF_SIZE,     4096
        .equ FILE_SLOTS,      8

/* ---------------------------------------------------------------------
 * Дані. FILE -- одне 8-байтове слово з номером дескриптора.
 * --------------------------------------------------------------------- */
        .data
        .balign 8
        .globl  stdin, stderr
stdin:          .quad os_file_stdin
stderr:         .quad os_file_stderr
os_file_stdin:  .quad 0
os_file_stdout: .quad 1
os_file_stderr: .quad 2
/* Файли, відкриті fopen: номер дескриптора, -1 -- комірка вільна. */
os_file_pool:
        .rept   FILE_SLOTS
        .quad   -1
        .endr
os_file_pool_end:
/* Режим stdout: 0 -- ще не визначено, 1 -- повний буфер, 2 -- порядковий. */
os_out_mode:    .quad 0

        .bss
        .balign 16
os_envp:        .skip 8
os_out_len:     .skip 8
os_termios:     .skip 64
os_outbuf:      .skip OUTBUF_SIZE

        .text

/* ---------------------------------------------------------------------
 * _start: стек на вході -- argc, argv[0..argc-1], NULL, envp..., NULL.
 * main(argc, argv) і вихід із його кодом через exit (зі скиданням stdout).
 * --------------------------------------------------------------------- */
        .globl  _start
_start:
        xor     %ebp, %ebp
        mov     (%rsp), %rdi             /* argc */
        lea     8(%rsp), %rsi            /* argv */
        lea     8(%rsi,%rdi,8), %rdx     /* envp = argv + argc + 1 */
        mov     %rdx, os_envp(%rip)
        and     $-16, %rsp
        call    main
        mov     %eax, %edi
        call    exit
        hlt

/* os_write_all(rdi=fd, rsi=буфер, rdx=довжина): записати все, з повтором
 * після EINTR і часткового запису. Помилку запису мовчки пропускає, як і
 * printf, результат якого ядро не перевіряє. */
os_write_all:
        push    %rbx
        push    %r12
        push    %r13
        mov     %rdi, %rbx
        mov     %rsi, %r12
        mov     %rdx, %r13
1:      test    %r13, %r13
        jz      3f
        mov     $SYS_WRITE, %eax
        mov     %rbx, %rdi
        mov     %r12, %rsi
        mov     %r13, %rdx
        syscall
        cmp     $-EINTR, %rax
        je      1b
        test    %rax, %rax
        jle     3f
        add     %rax, %r12
        sub     %rax, %r13
        jmp     1b
3:      pop     %r13
        pop     %r12
        pop     %rbx
        ret

/* os_out_flush: вивести накопичене в буфері stdout. */
os_out_flush:
        mov     os_out_len(%rip), %rdx
        test    %rdx, %rdx
        jz      1f
        movq    $0, os_out_len(%rip)
        mov     $1, %edi
        lea     os_outbuf(%rip), %rsi
        jmp     os_write_all
1:      ret

/* os_detect_mode: stdout -- термінал? Тоді порядковий буфер, інакше повний. */
os_detect_mode:
        mov     $SYS_IOCTL, %eax
        mov     $1, %edi
        mov     $TCGETS, %esi
        lea     os_termios(%rip), %rdx
        syscall
        mov     $1, %ecx
        mov     $2, %edx
        test    %rax, %rax
        cmovz   %rdx, %rcx
        mov     %rcx, os_out_mode(%rip)
        ret

/* os_put(rdi=fd, rsi=байти, rdx=довжина): fd 1 -- через буфер stdout,
 * будь-який інший (stderr) -- одразу, без буфера. */
os_put:
        cmp     $1, %rdi
        jne     os_write_all
        push    %rbx
        push    %r12
        push    %r13
        mov     %rsi, %r12
        mov     %rdx, %r13
        cmpq    $0, os_out_mode(%rip)
        jne     1f
        call    os_detect_mode
1:      mov     os_out_len(%rip), %rax
        add     %r13, %rax
        cmp     $OUTBUF_SIZE, %rax
        jbe     2f
        call    os_out_flush             /* не влазить -- спершу скинути */
        cmp     $OUTBUF_SIZE, %r13
        jb      2f
        mov     $1, %edi                 /* шматок більший за буфер -- напряму */
        mov     %r12, %rsi
        mov     %r13, %rdx
        call    os_write_all
        jmp     9f
2:      lea     os_outbuf(%rip), %rdi
        add     os_out_len(%rip), %rdi
        mov     %r12, %rsi
        mov     %r13, %rcx
        rep movsb
        add     %r13, os_out_len(%rip)
        cmpq    $2, os_out_mode(%rip)
        jne     9f
        mov     %r12, %rdi               /* термінал: скинути, якщо є '\n' */
        mov     %r13, %rcx
        mov     $'\n', %al
        repne scasb
        jne     9f
        call    os_out_flush
9:      pop     %r13
        pop     %r12
        pop     %rbx
        ret

/* os_strlen(rdi) -> rax; os_strnlen(rdi, rsi=межа) -> rax. */
os_strlen:
        mov     $-1, %rsi
os_strnlen:
        xor     %eax, %eax
1:      cmp     %rsi, %rax
        jae     2f
        cmpb    $0, (%rdi,%rax)
        je      2f
        inc     %rax
        jmp     1b
2:      ret

/* ---------------------------------------------------------------------
 * Форматування. Ціль (target) -- 5 слів у кадрі викликача:
 *   +0 вид (0 -- дескриптор, 1 -- буфер snprintf), +8 fd або адреса буфера,
 *   +16 місткість буфера, +24 скільки байтів мало б вийти, +32 скільки
 *   справді записано в буфер.
 * --------------------------------------------------------------------- */

/* os_emit(rdi=ціль, rsi=байти, rdx=довжина) */
os_emit:
        add     %rdx, 24(%rdi)
        cmpq    $0, (%rdi)
        jne     1f
        mov     8(%rdi), %rdi
        jmp     os_put
1:      mov     16(%rdi), %rcx           /* місткість */
        test    %rcx, %rcx
        jz      3f
        dec     %rcx                     /* місце під завершальний нуль */
        sub     32(%rdi), %rcx
        jbe     3f
        cmp     %rdx, %rcx
        cmova   %rdx, %rcx               /* rcx = min(місце, довжина) */
        mov     %rdi, %r8
        mov     8(%r8), %rdi
        add     32(%r8), %rdi
        add     %rcx, 32(%r8)
        rep movsb
3:      ret

/* os_vfmt(rdi=ціль, rsi=формат, rdx=масив аргументів із регістрів,
 *         rcx=їх кількість, r8=аргументи в стеку викликача) */
os_vfmt:
        push    %rbp
        mov     %rsp, %rbp
        push    %rbx
        push    %r12
        push    %r13
        push    %r14
        push    %r15
        sub     $56, %rsp                /* -48 к-сть, -56 стек, -96..-64 цифри */
        mov     %rdi, %rbx
        mov     %rsi, %r12
        mov     %rdx, %r13
        xor     %r14d, %r14d             /* номер наступного аргументу */
        mov     %rcx, -48(%rbp)
        mov     %r8, -56(%rbp)

.Lvf_loop:
        mov     %r12, %r15               /* звичайний текст до '%' або кінця */
1:      movzbl  (%r15), %eax
        test    %al, %al
        jz      2f
        cmp     $'%', %al
        je      2f
        inc     %r15
        jmp     1b
2:      cmp     %r12, %r15
        je      3f
        mov     %rbx, %rdi
        mov     %r12, %rsi
        mov     %r15, %rdx
        sub     %r12, %rdx
        call    os_emit
3:      mov     %r15, %r12
        cmpb    $0, (%r12)
        je      .Lvf_done
        inc     %r12                     /* r12 -- на символі після '%' */
        movzbl  (%r12), %eax
        cmp     $'%', %al
        je      .Lvf_pct
        cmp     $'c', %al
        je      .Lvf_char
        cmp     $'s', %al
        je      .Lvf_str
        cmp     $'d', %al
        je      .Lvf_int
        cmp     $'l', %al
        je      .Lvf_long
        cmp     $'.', %al
        je      .Lvf_prec
.Lvf_unknown:                            /* невідоме -- '%' як є, далі текст */
        mov     %rbx, %rdi
        lea     -1(%r12), %rsi
        mov     $1, %edx
        call    os_emit
        jmp     .Lvf_loop

.Lvf_pct:
        mov     %rbx, %rdi
        mov     %r12, %rsi
        mov     $1, %edx
        call    os_emit
        inc     %r12
        jmp     .Lvf_loop

.Lvf_char:
        call    .Lvf_next
        mov     %al, -96(%rbp)
        mov     %rbx, %rdi
        lea     -96(%rbp), %rsi
        mov     $1, %edx
        call    os_emit
        inc     %r12
        jmp     .Lvf_loop

.Lvf_str:
        call    .Lvf_next
        mov     $-1, %rsi
.Lvf_str_n:                              /* rax -- рядок, rsi -- межа довжини */
        test    %rax, %rax
        jnz     1f
        lea     os_null_str(%rip), %rax
1:      mov     %rax, %r15
        mov     %rax, %rdi
        call    os_strnlen
        mov     %rbx, %rdi
        mov     %r15, %rsi
        mov     %rax, %rdx
        call    os_emit
        inc     %r12
        jmp     .Lvf_loop

.Lvf_int:
        call    .Lvf_next
        movslq  %eax, %rax
        jmp     .Lvf_signed

.Lvf_long:
        movzbl  1(%r12), %eax
        cmp     $'d', %al
        je      1f
        cmp     $'u', %al
        jne     .Lvf_unknown
        inc     %r12
        call    .Lvf_next
        jmp     .Lvf_unsigned
1:      inc     %r12
        call    .Lvf_next

.Lvf_signed:                             /* rax -- знакове значення */
        test    %rax, %rax
        jns     .Lvf_unsigned
        mov     %rax, %r15
        movb    $'-', -96(%rbp)
        mov     %rbx, %rdi
        lea     -96(%rbp), %rsi
        mov     $1, %edx
        call    os_emit
        mov     %r15, %rax
        neg     %rax                     /* LONG_MIN дає 2^63 -- далі беззнаково */
.Lvf_unsigned:
        lea     -64(%rbp), %rsi          /* цифри пишуться з кінця буфера */
        mov     $10, %ecx
1:      xor     %edx, %edx
        div     %rcx
        add     $'0', %dl
        dec     %rsi
        mov     %dl, (%rsi)
        test    %rax, %rax
        jnz     1b
        lea     -64(%rbp), %rdx
        sub     %rsi, %rdx
        mov     %rbx, %rdi
        call    os_emit
        inc     %r12
        jmp     .Lvf_loop

.Lvf_prec:                               /* лише "%.*s" */
        cmpb    $'*', 1(%r12)
        jne     .Lvf_unknown
        cmpb    $'s', 2(%r12)
        jne     .Lvf_unknown
        add     $2, %r12
        call    .Lvf_next
        movslq  %eax, %rax
        mov     %rax, -88(%rbp)          /* точність; від'ємна -- без межі */
        call    .Lvf_next
        mov     -88(%rbp), %rsi
        test    %rsi, %rsi
        jns     .Lvf_str_n
        mov     $-1, %rsi
        jmp     .Lvf_str_n

/* .Lvf_next -> rax: наступний аргумент -- спершу з регістрів, далі зі стеку. */
.Lvf_next:
        cmp     -48(%rbp), %r14
        jae     1f
        mov     (%r13,%r14,8), %rax
        inc     %r14
        ret
1:      mov     %r14, %rax
        sub     -48(%rbp), %rax
        mov     -56(%rbp), %rcx
        mov     (%rcx,%rax,8), %rax
        inc     %r14
        ret

.Lvf_done:
        add     $56, %rsp
        pop     %r15
        pop     %r14
        pop     %r13
        pop     %r12
        pop     %rbx
        pop     %rbp
        ret

/* ---------------------------------------------------------------------
 * printf / fprintf / snprintf
 * --------------------------------------------------------------------- */
        .globl  printf
printf:                                  /* rdi=формат, rsi..r9 -- аргументи */
        push    %rbp
        mov     %rsp, %rbp
        sub     $80, %rsp
        movq    $0, -40(%rbp)
        movq    $1, -32(%rbp)
        movq    $0, -24(%rbp)
        movq    $0, -16(%rbp)
        movq    $0, -8(%rbp)
        mov     %rsi, -80(%rbp)
        mov     %rdx, -72(%rbp)
        mov     %rcx, -64(%rbp)
        mov     %r8, -56(%rbp)
        mov     %r9, -48(%rbp)
        mov     %rdi, %rsi
        lea     -40(%rbp), %rdi
        lea     -80(%rbp), %rdx
        mov     $5, %ecx
        lea     16(%rbp), %r8
        call    os_vfmt
        mov     -16(%rbp), %rax
        leave
        ret

        .globl  fprintf
fprintf:                                 /* rdi=FILE*, rsi=формат, rdx..r9 */
        push    %rbp
        mov     %rsp, %rbp
        sub     $80, %rsp
        mov     (%rdi), %rax
        movq    $0, -40(%rbp)
        mov     %rax, -32(%rbp)
        movq    $0, -24(%rbp)
        movq    $0, -16(%rbp)
        movq    $0, -8(%rbp)
        mov     %rdx, -80(%rbp)
        mov     %rcx, -72(%rbp)
        mov     %r8, -64(%rbp)
        mov     %r9, -56(%rbp)
        lea     -40(%rbp), %rdi
        lea     -80(%rbp), %rdx
        mov     $4, %ecx
        lea     16(%rbp), %r8
        call    os_vfmt
        mov     -16(%rbp), %rax
        leave
        ret

        .globl  snprintf
snprintf:                                /* rdi=буфер, rsi=місткість, rdx=формат, rcx..r9 */
        push    %rbp
        mov     %rsp, %rbp
        sub     $80, %rsp
        movq    $1, -40(%rbp)
        mov     %rdi, -32(%rbp)
        mov     %rsi, -24(%rbp)
        movq    $0, -16(%rbp)
        movq    $0, -8(%rbp)
        mov     %rcx, -80(%rbp)
        mov     %r8, -72(%rbp)
        mov     %r9, -64(%rbp)
        mov     %rdx, %rsi
        lea     -40(%rbp), %rdi
        lea     -80(%rbp), %rdx
        mov     $3, %ecx
        lea     16(%rbp), %r8
        call    os_vfmt
        mov     -24(%rbp), %rcx
        test    %rcx, %rcx
        jz      1f
        mov     -32(%rbp), %rdi
        add     -8(%rbp), %rdi
        movb    $0, (%rdi)               /* завершальний нуль */
1:      mov     -16(%rbp), %rax
        leave
        ret

/* ---------------------------------------------------------------------
 * Файли
 * --------------------------------------------------------------------- */
        .globl  fopen
fopen:                                   /* rdi=шлях, rsi=режим; лише "r" */
        cmpb    $'r', (%rsi)
        jne     9f
        mov     $SYS_OPEN, %eax
        mov     $(O_RDONLY | O_CLOEXEC), %esi
        xor     %edx, %edx
        syscall
        test    %rax, %rax
        js      9f
        lea     os_file_pool(%rip), %rcx
        lea     os_file_pool_end(%rip), %rdx
1:      cmp     %rdx, %rcx
        jae     8f
        cmpq    $-1, (%rcx)
        je      2f
        add     $8, %rcx
        jmp     1b
2:      mov     %rax, (%rcx)
        mov     %rcx, %rax
        ret
8:      mov     %rax, %rdi               /* вільних комірок нема -- закрити */
        mov     $SYS_CLOSE, %eax
        syscall
9:      xor     %eax, %eax
        ret

        .globl  fread
fread:                                   /* rdi=буфер, rsi=розмір, rdx=к-сть, rcx=FILE* */
        push    %rbx
        push    %r12
        push    %r13
        push    %r14
        push    %r15
        mov     %rdi, %r12
        mov     %rsi, %r15
        mov     %rsi, %rax
        imul    %rdx, %rax
        mov     %rax, %r13               /* скільки байтів просили */
        mov     (%rcx), %rbx             /* fd; NULL тут падає, як у glibc */
        xor     %r14d, %r14d             /* скільки прочитано */
1:      mov     %r13, %rdx
        sub     %r14, %rdx
        jz      3f
        mov     $SYS_READ, %eax
        mov     %rbx, %rdi
        lea     (%r12,%r14), %rsi
        syscall
        cmp     $-EINTR, %rax
        je      1b
        test    %rax, %rax
        jle     3f
        add     %rax, %r14
        jmp     1b
3:      xor     %eax, %eax
        test    %r15, %r15
        jz      4f
        mov     %r14, %rax
        xor     %edx, %edx
        div     %r15                     /* повних елементів */
4:      pop     %r15
        pop     %r14
        pop     %r13
        pop     %r12
        pop     %rbx
        ret

        .globl  fclose
fclose:                                  /* rdi=FILE* */
        mov     %rdi, %r8                /* не rcx: syscall його затирає */
        mov     (%r8), %rdi
        mov     $SYS_CLOSE, %eax
        syscall
        lea     os_file_pool(%rip), %rdx
        cmp     %rdx, %r8
        jb      1f
        lea     os_file_pool_end(%rip), %rdx
        cmp     %rdx, %r8
        jae     1f
        movq    $-1, (%r8)               /* комірка знову вільна */
1:      xor     %eax, %eax
        ret

        .globl  fflush
fflush:                                  /* NULL або stdout -- скинути буфер */
        test    %rdi, %rdi
        jz      1f
        cmpq    $1, (%rdi)
        jne     2f
1:      call    os_out_flush
2:      xor     %eax, %eax
        ret

        .globl  fgets
fgets:                                   /* rdi=буфер, rsi=місткість, rdx=FILE* */
        push    %rbx
        push    %r12
        push    %r13
        push    %r14
        mov     %rdi, %r12
        mov     %rsi, %r13
        mov     (%rdx), %rbx
        xor     %r14d, %r14d
        xor     %eax, %eax
        test    %r13, %r13
        jle     9f                       /* місткість <= 0 -- NULL */
1:      lea     1(%r14), %rax
        cmp     %r13, %rax
        jge     3f                       /* лишилось місце лише під нуль */
        mov     $SYS_READ, %eax
        mov     %rbx, %rdi
        lea     (%r12,%r14), %rsi
        mov     $1, %edx
        syscall
        cmp     $-EINTR, %rax
        je      1b
        test    %rax, %rax
        jle     2f
        movzbl  (%r12,%r14), %eax
        inc     %r14
        cmp     $'\n', %al
        jne     1b
        jmp     3f
2:      xor     %eax, %eax               /* кінець вводу */
        test    %r14, %r14
        jz      9f                       /* і нічого не прочитано -- NULL */
3:      movb    $0, (%r12,%r14)
        mov     %r12, %rax
9:      pop     %r14
        pop     %r13
        pop     %r12
        pop     %rbx
        ret

/* ---------------------------------------------------------------------
 * Решта
 * --------------------------------------------------------------------- */
        .globl  exit
exit:                                    /* edi=код */
        push    %rdi
        call    os_out_flush
        pop     %rdi
        mov     $SYS_EXIT_GROUP, %eax
        syscall
        hlt

        .globl  strchr
strchr:                                  /* rdi=рядок, esi=символ */
        mov     %esi, %ecx
1:      movzbl  (%rdi), %eax
        cmp     %cl, %al
        je      2f
        test    %al, %al
        jz      3f
        inc     %rdi
        jmp     1b
2:      mov     %rdi, %rax
        ret
3:      xor     %eax, %eax
        ret

        .globl  strrchr
strrchr:                                 /* rdi=рядок, esi=символ */
        xor     %eax, %eax
        mov     %esi, %ecx
1:      movzbl  (%rdi), %edx
        cmp     %cl, %dl
        jne     2f
        mov     %rdi, %rax
2:      test    %dl, %dl
        jz      3f
        inc     %rdi
        jmp     1b
3:      ret

        .globl  getenv
getenv:                                  /* rdi=ім'я -> значення або NULL */
        mov     os_envp(%rip), %r8
        test    %r8, %r8
        jz      9f
1:      mov     (%r8), %rsi              /* "ІМ'Я=ЗНАЧЕННЯ" */
        test    %rsi, %rsi
        jz      9f
        mov     %rdi, %rdx
2:      movzbl  (%rdx), %eax
        test    %al, %al
        jz      3f
        cmp     %al, (%rsi)
        jne     4f
        inc     %rdx
        inc     %rsi
        jmp     2b
3:      cmpb    $'=', (%rsi)
        jne     4f
        lea     1(%rsi), %rax
        ret
4:      add     $8, %r8
        jmp     1b
9:      xor     %eax, %eax
        ret

        .globl  getrlimit
getrlimit:                               /* edi=ресурс, rsi=struct rlimit* */
        mov     $SYS_GETRLIMIT, %eax
        syscall
        jmp     os_sysret

        .globl  setrlimit
setrlimit:
        mov     $SYS_SETRLIMIT, %eax
        syscall
os_sysret:                               /* -errno -> -1, як у libc */
        test    %rax, %rax
        jns     1f
        mov     $-1, %rax
1:      ret

        .section .rodata
os_null_str:    .asciz "(null)"

        .section .note.GNU-stack,"",@progbits
