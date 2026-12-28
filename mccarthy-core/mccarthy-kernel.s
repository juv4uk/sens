/* mccarthy-kernel.s -- базовий машинний модуль: пам'ять, теговані значення,
 * комірки, примітивні операції, читач, друкар, драйвер і служби runtime.
 * Обчислення винесено до окремого модуля mccarthy-eval-runtime.s.
 * x86_64 (System V ABI), збирання й компонування виконує TinyCC.
 */

    #include "mccarthy-symbols.inc"

    .section .rodata
env_gc_stats:        .asciz "MCCARTHY_GC_STATS"
env_bits_file:       .asciz "MCCARTHY_BITS_FILE"
env_code_file:       .asciz "MCCARTHY_CODE_FILE"
env_bits_load_file:  .asciz "MCCARTHY_BITS_LOAD_FILE"
env_bits_file_mode:  .asciz "wb"
code_file_mode:      .asciz "ab"
fmt_mode_rb:         .asciz "rb"
env_bitword_stats:   .asciz "MCCARTHY_TEST_BITWORD_STATS"
env_repl_surface:    .asciz "MCCARTHY_SURFACE"
value_repl_ukr:      .asciz "ukr"
value_repl_lisp:     .asciz "lisp"
fmt_gc_stats:        .asciz "GC-STATS cycles=%ld last-reclaimed=%ld used-cells=%ld capacity=%ld\n"
fmt_bitword_stats:   .asciz "BITS-STATS words=%ld payload-bits=%ld\n"
magic_bits_file:     .asciz "MBITSv1"
msg_bits_file_open:  .asciz "CONDITION kind=BITS-FILE-OPEN\n"
msg_bits_file_write: .asciz "CONDITION kind=BITS-FILE-WRITE\n"
msg_bits_file_read:   .asciz "CONDITION kind=BITS-FILE-READ\n"
msg_bits_file_format: .asciz "CONDITION kind=BITS-FILE-FORMAT\n"
msg_codegen_bytes_open: .asciz "CONDITION kind=CODEGEN-BYTES-OPEN\n"
msg_codegen_bytes_write: .asciz "CONDITION kind=CODEGEN-BYTES-WRITE\n"
msg_codegen_bytes_type: .asciz "CONDITION kind=CODEGEN-BYTES-TYPE\n"
msg_codegen_bytes_width: .asciz "CONDITION kind=CODEGEN-BYTES-WIDTH\n"
msg_codegen_bytes_list: .asciz "CONDITION kind=CODEGEN-BYTES-LIST\n"
msg_stack_exhausted: .asciz "CONDITION kind=STACK-EXHAUSTED\n"
msg_heap_exhausted:  .asciz "CONDITION kind=HEAP-EXHAUSTED\n"
msg_symtab_full:     .asciz "CONDITION kind=SYMTAB-FULL\n"
msg_strheap_full:    .asciz "CONDITION kind=STRHEAP-FULL\n"
msg_token_too_long:  .asciz "CONDITION kind=TOKEN-TOO-LONG\n"
msg_invalid_bits_form: .asciz "CONDITION kind=INVALID-BITS-FORM\n"
msg_bitheap_full:     .asciz "CONDITION kind=BITHEAP-FULL\n"
msg_bitword_table_full: .asciz "CONDITION kind=BITWORD-TABLE-FULL\n"
msg_unexpected_eof:  .asciz "CONDITION kind=UNEXPECTED-EOF\n"
msg_unexpected_close: .asciz "CONDITION kind=UNEXPECTED-CLOSE\n"
msg_source_too_large: .asciz "CONDITION kind=SOURCE-TOO-LARGE\n"
msg_source_unreadable: .asciz "CONDITION kind=SOURCE-UNREADABLE\n"
msg_fixnum_required: .asciz "CONDITION kind=FIXNUM-REQUIRED\n"
msg_integer_overflow: .asciz "CONDITION kind=INTEGER-OVERFLOW\n"
msg_division_by_zero: .asciz "CONDITION kind=DIVISION-BY-ZERO\n"
msg_negative_exponent: .asciz "CONDITION kind=NEGATIVE-EXPONENT\n"
msg_array_dimension_invalid: .asciz "CONDITION kind=ARRAY-DIMENSION-INVALID\n"
msg_invalid_repl_surface: .asciz "CONDITION kind=INVALID-REPL-SURFACE expected=ukr|lisp\n"
fmt_str:
    .asciz "%s"
fmt_int:
    .asciz "%ld"
fmt_space:
    .asciz " "
fmt_dot:
    .asciz " . "
fmt_char:
    .asciz "%c"
fmt_open:
    .asciz "("
fmt_close:
    .asciz ")"
fmt_empty_list:
    .asciz "()"
fmt_newline:
    .asciz "\n"
fmt_mode_r:
    .asciz "r"
fmt_prompt:
    .asciz "> "
fmt_prompt_ukr:
    .asciz "укр> "
fname_startup:
    .asciz "startup.lisp"
fmt_condition_setq_unbound:
    .asciz "CONDITION kind=SETQ-UNBOUND name=%s\n"
fmt_condition_go_notfound:
    .asciz "CONDITION kind=GO-LABEL-NOT-FOUND name=%s\n"

sym_NIL:    .asciz "NIL"
sym_T:      .asciz "T"

    .section .bss
/* Розміри пам'яті (reconstruction-derived, під Intel Core i5-6400):
 * HEAP_CELLS комірок cons по 16 Б; бітова карта позначок збирача
 * займає HEAP_CELLS/8 Б = 256 КіБ — рівно L2 одного ядра Skylake, тож
 * фаза позначення працює з кешу. Для порівняння: IBM 704 у статті
 * McCarthy 1960 мав ~15 000 вільних регістрів. */
.set HEAP_CELLS,   2097152
.set SYMTAB_CAP,   65536
.set STRHEAP_SIZE, 1048576
.set TOKBUF_SIZE,  256
.set FILEBUF_SIZE, 16777216
.set BITWORD_CAP,  65536
.set BITHEAP_SIZE, 2097152
.set BITHEAP_BITS, 16777216

    .align 16
strheap:                    /* permanent storage for interned symbol names */
    .skip STRHEAP_SIZE
strheap_end:
strheap_ptr:
    .skip 8

symtab:                     /* array of pointers to interned name strings */
    .skip 8 * SYMTAB_CAP
symtab_count:
    .skip 8

/* Bitword storage. Payloads form one contiguous MSB-first bit stream:
 * each metadata entry is {width:qword, bit_offset:qword}.
 * No word-to-word byte alignment; bitheap is BITHEAP_BITS bits. */
bitword_meta:
    .skip 16 * BITWORD_CAP
bitword_count:
    .skip 8
bitheap:
    .skip BITHEAP_SIZE
bitheap_bit_cursor:
    .skip 8
bits_load_magic_buffer:
    .skip 8
bits_load_u64:
    .skip 8
bits_load_extra:
    .skip 1

filebuf:                    /* loaded contents of the argv[1] .lisp file */
    .skip FILEBUF_SIZE

/* ── base registers (McCarthy 1960, с. 26: «a fixed set of base registers
 * in the program which contains the locations of list structures that are
 * accessible to the program») — усі глобальні змінні, що можуть тримати
 * Lisp-значення, лежать між gc_roots_begin і gc_roots_end; збирач сміття
 * консервативно сканує цю область як корені. Нове глобальне Lisp-значення
 * додавати лише сюди. ── */
    .align 16
gc_roots_begin:
proplist_table:             /* one property-list head per symbol, index-parallel
                              * to symtab (Appendix B ст.58-59, GET/DEFLIST/
                              * REMPROP) -- each slot holds a flat, alternating
                              * (indicator value indicator value ...) list, per
                              * the manual's own NIL/FF property-list diagrams.
                              * Initialized to NIL_SYM per-symbol in intern, not
                              * here -- NIL_SYM is 1, not 0, so a zeroed .skip
                              * region would NOT already mean "empty". */
    .skip 8 * SYMTAB_CAP

tokbuf:                     /* scratch buffer for the token currently being read */
    .skip TOKBUF_SIZE

input_ptr:                  /* reader's current position in the source buffer */
    .skip 8

linebuf:                    /* one line of REPL input at a time */
    .skip 4096
repl_surface_ukr:           /* 1 = Ukrainian projection, 0 = LISP */
    .skip 8

    .align 8
argc_saved:
    .skip 8

global_env:
    .skip 8
gc_roots_end:

/* ── free storage (McCarthy 1960, с. 26, розділ 4c) ── */
    .align 16
heap:                       /* cons-cell area: bump-allocated until full, then
                             * reclaimed cells come from free_list */
    .skip 16 * HEAP_CELLS
heap_end:
heap_ptr:                   /* high-water mark of ever-allocated cells */
    .skip 8
free_list:                  /* FREE: «A certain register, FREE, in the program
                             * contains the location of the first register in
                             * this list» (с. 26); next link lives in cdr */
    .skip 8
stack_base:                 /* top of the push-down list (native stack) for root scan */
    .skip 8
stack_limit:                /* lowest safe rsp for eval (push-down list guard) */
    .skip 8
gc_cycles:                  /* number of reclamation cycles run */
    .skip 8
gc_last_reclaimed:          /* cells returned to FREE by the last cycle */
    .skip 8
gc_markstack_top:
    .skip 8
    .align 64
gc_markbits:                /* one «sign» bit per cell (see reclaim) */
    .skip HEAP_CELLS / 8
    .align 16
gc_markstack:               /* explicit marking stack: each cell pushed at most once */
    .skip 8 * HEAP_CELLS

    .text
    .globl main
    .globl eval
    .globl write_bytes
    .globl symtab
    .globl array_linear_index
    .globl array_nth_node
    .globl atomp
    .globl caar
    .globl cadar
    .globl caddar
    .globl caddr
    .globl cadr
    .globl car
    .globl cddr
    .globl cdr
    .globl cons
    .globl deflist_prim
    .globl dim_width
    .globl division_by_zero
    .globl eq_prim
    .globl equal_prim
    .globl fixnump
    .globl flag_prim
    .globl get_prim
    .globl getfix
    .globl integer_overflow
    .globl mkfix
    .globl negative_exponent
    .globl prog_feature
    .globl remflag_prim
    .globl remprop_prim
    .globl stack_exhausted
    .globl stack_limit

/* Tagged runtime word:
 *   bits[1:0] == 00  -> cons pointer (16-byte aligned heap address)
 *   bits[1:0] == 01  -> interned symbol (payload = symtab index)
 *   bits[1:0] == 10  -> reserved, not produced by this runtime
 *   bits[1:0] == 11  -> fixnum (payload = signed value)
 */

/* =================================================================
 * Primitives (unchanged in spirit from mccarthy-eval-runtime.s)
 * ================================================================= */
cons:
    /* McCarthy 1960, с. 26: «When a word is required to form some additional
     * list structure, the first word on the free-storage list is taken and
     * the number in register FREE is changed to become the location of the
     * second word on the free-storage list.»  Контракт реєстрів той самий,
     * що й у старого bump-cons: змінюються лише rax і rdx. */
    mov     free_list(%rip), %rax
    test    %rax, %rax
    jz      .cons_bump
    mov     8(%rax), %rdx            /* next free register (cdr link) */
    mov     %rdx, free_list(%rip)
.cons_fill:
    mov     %rdi, (%rax)
    mov     %rsi, 8(%rax)
    ret
.cons_bump:
    /* Ще не використана частина області: бере наступну комірку. */
    mov     heap_ptr(%rip), %rax
    lea     heap_end(%rip), %rdx
    cmp     %rdx, %rax
    jae     .cons_reclaim
    lea     16(%rax), %rdx
    mov     %rdx, heap_ptr(%rip)
    jmp     .cons_fill
.cons_reclaim:
    /* «Nothing happens until the program runs out of free storage. When a
     * free register is wanted, and there is none left on the free-storage
     * list, a reclamation cycle starts.» (с. 27)
     * Усі регістри, крім rax/rdx, кладуться на стек: так вони стають
     * частиною push-down list, яку сканує reclaim, і відновлюються після. */
    push    %rcx
    push    %rsi
    push    %rdi
    push    %r8
    push    %r9
    push    %r10
    push    %r11
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    call    reclaim
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    pop     %r11
    pop     %r10
    pop     %r9
    pop     %r8
    pop     %rdi
    pop     %rsi
    pop     %rcx
    mov     free_list(%rip), %rax
    test    %rax, %rax
    jz      heap_exhausted
    mov     8(%rax), %rdx
    mov     %rdx, free_list(%rip)
    jmp     .cons_fill

/* reclaim — один «reclamation cycle» McCarthy 1960 (с. 27).
 *
 * «First, the program finds all registers accessible from the base registers
 * and makes their signs negative. [...] If the program encounters a register
 * in this process which already has a negative sign, it assumes that this
 * register has already been reached.
 *  After all of the accessible registers have had their signs changed, the
 * program goes through the area of memory reserved for the storage of list
 * structures and puts all the registers whose signs were not changed in the
 * previous step back on the free-storage list, and makes the signs of the
 * accessible registers positive again.»
 *
 * reconstruction-derived відхилення (див. docs/RECLAMATION-1960.md):
 *  - «знак» = біт у gc_markbits, бо старший біт слова тут зайнятий
 *    від'ємними fixnum (тег 11); «повернути знак у плюс» = очистити карту
 *    перед наступним циклом;
 *  - base registers = регістри процесора (покладені на стек у cons) +
 *    увесь стек викликів [rsp, stack_base) + область [gc_roots_begin,
 *    gc_roots_end); сканування консервативне: будь-яке слово з тегом 00,
 *    що вказує в зайняту частину області, вважається досяжним;
 *  - позначення йде явним стеком gc_markstack, а не рекурсією, щоб
 *    глибокі списки не переповнили стек процесора. */
reclaim:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    /* очистити позначки для зайнятої частини області */
    mov     heap_ptr(%rip), %rcx
    lea     heap(%rip), %rax
    sub     %rax, %rcx
    shr     $4, %rcx                 /* rcx = used cells */
    add     $63, %rcx
    shr     $6, %rcx                 /* qwords of bitmap */
    lea     gc_markbits(%rip), %rdi
    xor     %eax, %eax
    rep stosq
    movq    $0, gc_markstack_top(%rip)
    /* корені: стек (разом із регістрами, покладеними в cons) */
    lea     8(%rsp), %rdi            /* skip reclaim's own return address area */
    mov     stack_base(%rip), %rsi
    call    gc_mark_range
    /* корені: глобальні base registers */
    lea     gc_roots_begin(%rip), %rdi
    lea     gc_roots_end(%rip), %rsi
    call    gc_mark_range
    /* sweep: від кінця до початку, щоб FREE ішов за зростанням адрес */
    movq    $0, free_list(%rip)
    xor     %r12, %r12               /* reclaimed count */
    lea     heap(%rip), %rbx
    mov     heap_ptr(%rip), %r13
    lea     gc_markbits(%rip), %r14
.reclaim_sweep:
    cmp     %rbx, %r13
    jbe     .reclaim_sweep_done
    sub     $16, %r13
    mov     %r13, %rax
    sub     %rbx, %rax
    shr     $4, %rax                 /* cell index */
    bt      %rax, (%r14)
    jc      .reclaim_sweep            /* «sign» changed: accessible */
    movq    $0, (%r13)               /* free register: car 0 (never a live car) */
    mov     free_list(%rip), %rdx
    mov     %rdx, 8(%r13)
    mov     %r13, free_list(%rip)
    inc     %r12
    jmp     .reclaim_sweep
.reclaim_sweep_done:
    mov     %r12, gc_last_reclaimed(%rip)
    incq    gc_cycles(%rip)
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

/* gc_mark_range(rdi=begin, rsi=end): кожне 8-байтове слово в [begin,end)
 * трактується як можливий корінь; потім стек позначення спорожнюється. */
gc_mark_range:
    push    %rbx
    push    %r12
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rsi, %r12
    and     $-8, %rbx
.gmr_loop:
    cmp     %r12, %rbx
    jae     .gmr_drain
    mov     (%rbx), %rdi
    call    gc_mark_value
    add     $8, %rbx
    jmp     .gmr_loop
.gmr_drain:
    mov     gc_markstack_top(%rip), %rax
    test    %rax, %rax
    jz      .gmr_done
    dec     %rax
    mov     %rax, gc_markstack_top(%rip)
    lea     gc_markstack(%rip), %rdx
    mov     (%rdx,%rax,8), %rbx      /* cell address */
    mov     (%rbx), %rdi             /* car */
    test    %rdi, %rdi
    jz      .gmr_drain               /* car 0 = register on free list: do not follow */
    call    gc_mark_value
    mov     8(%rbx), %rdi            /* cdr */
    call    gc_mark_value
    jmp     .gmr_drain
.gmr_done:
    add     $8, %rsp
    pop     %r12
    pop     %rbx
    ret

/* gc_mark_value(rdi=word): якщо слово — вказівник у зайняту частину області
 * (тег 00), позначити його комірку («make its sign negative») і покласти на
 * стек позначення; уже позначену — пропустити. Змінює rax, rcx, rdx. */
gc_mark_value:
    test    $3, %dil
    jnz     .gmv_ret
    lea     heap(%rip), %rax
    cmp     %rax, %rdi
    jb      .gmv_ret
    cmp     heap_ptr(%rip), %rdi
    jae     .gmv_ret
    sub     %rax, %rdi
    shr     $4, %rdi                 /* cell index (interior pointers round down) */
    lea     gc_markbits(%rip), %rdx
    bts     %rdi, (%rdx)
    jc      .gmv_ret                 /* «already has a negative sign» */
    shl     $4, %rdi
    add     %rax, %rdi               /* cell address */
    mov     gc_markstack_top(%rip), %rcx
    lea     gc_markstack(%rip), %rdx
    mov     %rdi, (%rdx,%rcx,8)
    inc     %rcx
    mov     %rcx, gc_markstack_top(%rip)
.gmv_ret:
    ret

/* Названі fail-closed умови ресурсів: повідомлення в stderr, stdout
 * скидається (exit), код виходу 3. rdi = рядок повідомлення. */
fatal_condition:
    and     $-16, %rsp
    push    %rdi
    push    %rdi                     /* keep 16-byte alignment */
    xor     %edi, %edi
    call    fflush                   /* earlier results first: chronological output */
    pop     %rdi
    pop     %rdi
    mov     %rdi, %rsi
    mov     stderr(%rip), %rdi
    xor     %eax, %eax
    call    fprintf
    mov     $3, %edi
    call    exit

heap_exhausted:
    lea     msg_heap_exhausted(%rip), %rdi
    jmp     fatal_condition

source_unreadable:
    lea     msg_source_unreadable(%rip), %rdi
    jmp     fatal_condition

fixnum_required:
    lea     msg_fixnum_required(%rip), %rdi
    jmp     fatal_condition

integer_overflow:
    lea     msg_integer_overflow(%rip), %rdi
    jmp     fatal_condition

division_by_zero:
    lea     msg_division_by_zero(%rip), %rdi
    jmp     fatal_condition

negative_exponent:
    lea     msg_negative_exponent(%rip), %rdi
    jmp     fatal_condition

array_dimension_invalid:
    lea     msg_array_dimension_invalid(%rip), %rdi
    jmp     fatal_condition

source_too_large:
    lea     msg_source_too_large(%rip), %rdi
    jmp     fatal_condition

stack_exhausted:
    lea     msg_stack_exhausted(%rip), %rdi
    jmp     fatal_condition

/* setup_pushdown_list: push-down list (стек) під машину власника —
 * м'яка межа стеку піднімається до PUSHDOWN_BYTES (1 ГіБ), якщо жорстка
 * межа дозволяє; stack_limit = stack_base - межа + запас 256 КіБ, щоб
 * eval встиг назвати умову до справжнього переповнення. */
.set PUSHDOWN_BYTES, 1073741824
.set RLIMIT_STACK,   3
setup_pushdown_list:
    sub     $24, %rsp                /* rlimit {cur,max} + alignment */
    mov     $RLIMIT_STACK, %edi
    mov     %rsp, %rsi
    call    getrlimit
    mov     (%rsp), %rax             /* soft */
    mov     8(%rsp), %rcx            /* hard */
    mov     $PUSHDOWN_BYTES, %rdx
    cmp     %rdx, %rax
    jae     .spl_have                /* soft already >= 1 GiB (or infinity) */
    cmp     %rdx, %rcx
    jb      .spl_have                /* hard limit too low: keep soft */
    mov     %rdx, (%rsp)
    mov     $RLIMIT_STACK, %edi
    mov     %rsp, %rsi
    call    setrlimit
    test    %eax, %eax
    jnz     .spl_have
    mov     $PUSHDOWN_BYTES, %rax
.spl_have:
    mov     $PUSHDOWN_BYTES, %rdx
    cmp     %rdx, %rax
    jbe     .spl_limit
    mov     %rdx, %rax               /* cap infinity/huge at 1 GiB for the guard */
.spl_limit:
    mov     stack_base(%rip), %rcx
    sub     %rax, %rcx
    add     $262144, %rcx
    mov     %rcx, stack_limit(%rip)
    add     $24, %rsp
    ret

/* car(rdi=val) -> rax. З перевіркою типу: будь-який не-вказівник
 * (bit0==1, тобто atomp -- покриває обидва immediate-теги цього
 * kernel-а, символи й fixnum-и) повертає NIL замість розіменування
 * rdi як адреси пам'яті. Виправляє клас краху "невірна арність",
 * задокументований у README.md ("Three real crashes... 3. Wrong
 * arity") -- caddr[e] на закороткому списку діставався car(NIL_SYM),
 * розіменовуючи сирі тег-біти (крихітне непарне число) як вказівник.
 * Узгоджується з наявною філософією тихого fallback-у на NIL цього
 * kernel-а (вже вжитою для незв'язаних символів в assoc), не нова
 * концепція. */
car:
    mov     %rdi, %rax
    and     $3, %rax
    jnz     .car_not_pointer
    mov     (%rdi), %rax
    ret
.car_not_pointer:
    mov     $NIL_SYM, %rax
    ret

/* cdr(rdi=val) -> rax. Та сама перевірка типу, що й у car вище. */
cdr:
    mov     %rdi, %rax
    and     $3, %rax
    jnz     .cdr_not_pointer
    mov     8(%rdi), %rax
    ret
.cdr_not_pointer:
    mov     $NIL_SYM, %rax
    ret

atomp:
    mov     %rdi, %rax
    and     $3, %rax
    setne   %al
    movzbl   %al, %eax
    ret

eq_prim:
    xor     %eax, %eax
    cmp     %rsi, %rdi
    sete    %al
    ret

/* equal_prim(rdi=x, rsi=y) -> rax (1/0). LISP 1.5 Manual (1962),
 * Appendix A: "equal is true if its arguments are the same
 * S-expression... It uses eq on the atomic level and is recursive."
 * Recursive, callee-saves r12/r13 like evlis/pair/append above. */
equal_prim:
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13

    /* Клас тегу перевірено один раз. Для двох cons-покажчиків поля
     * читаються напряму: повторна перевірка в car/cdr тут зайва. */
    mov     %r12, %rax
    and     $3, %rax
    setne   %al
    mov     %r13, %rcx
    and     $3, %rcx
    setne   %cl
    cmpb    %cl, %al
    jne     .equal_prim_false
    testb   %al, %al
    jnz     .equal_prim_atoms
.equal_prim_recurse:
    mov     (%r12), %rdi
    mov     (%r13), %rsi
    call    equal_prim
    test    %rax, %rax
    jz      .equal_prim_false
    mov     8(%r12), %rdi
    mov     8(%r13), %rsi
    call    equal_prim
    jmp     .equal_prim_done
.equal_prim_atoms:
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    eq_prim
    jmp     .equal_prim_done
.equal_prim_false:
    xor     %eax, %eax
.equal_prim_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

/* fixnump(rdi=val) -> rax (1/0): bits[1:0] == 11 */
fixnump:
    mov     %rdi, %rax
    and     $3, %rax
    cmp     $3, %rax
    sete    %al
    movzbl   %al, %eax
    ret

/* mkfix(rdi=n) -> rax = tagged signed 62-bit fixnum. */
mkfix:
    /* max fixnum = 0x1fffffffffffffff */
    mov     $0x1fffffff, %ecx
    shl     $32, %rcx
    mov     $0xffffffff, %eax
    or      %rax, %rcx
    cmpq    %rcx, %rdi
    jg      integer_overflow
    /* min fixnum = 0xe000000000000000 */
    mov     $0xe0000000, %ecx
    shl     $32, %rcx
    cmpq    %rcx, %rdi
    jl      integer_overflow
    mov     %rdi, %rax
    shl     $2, %rax
    or      $3, %rax
    ret

/* getfix(rdi=value) -> rax = signed integer; reject non-fixnum values. */
getfix:
    mov     %rdi, %rax
    and     $3, %rax
    cmp     $3, %rax
    jne     fixnum_required
    mov     %rdi, %rax
    sar     $2, %rax
    ret

/* prog_feature/prog_cond/prog_find_label/prog_setvar -- the PROG
 * feature (Appendix B ст.71 + the canonical worked LENGTH/REV
 * examples in the main body, "V. THE PROGRAM FEATURE", ст.29-30,
 * both verified by direct page-image read). PROG's statement list
 * is not evaluated by plain recursive descent like every other form
 * in this kernel -- it needs a genuine sequential walk with jumps,
 * so this is a real loop over a "current statement" pointer, not a
 * fold. GO re-scans the body from the start on every jump rather
 * than using the real system's own internal go-list cache -- a
 * reconstruction-derived equivalent (same precedent already used for
 * PAIR/REVERSE, rewritten from the source's own PROG/GO form into
 * direct recursion): identical observable behaviour, simpler control
 * flow, no new data structure. */
prog_feature:                     /* rdi = cdr[e] = (vars stmt...), rsi = a */
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    push    %rbx
    sub     $16, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r14            /* r14 = new_env, starts as a */
    mov     %r12, %rdi
    call    car
    mov     %rax, %r13            /* r13 = vars (walking, setup only) */
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rbx            /* rbx = body (FIXED, for GO rescans) */
    mov     %rax, %r15            /* r15 = cur (current statement ptr) */

.prog_bind_vars:
    cmp     $NIL_SYM, %r13
    je      .prog_bind_done
    mov     %r13, %rdi
    call    car
    mov     %rax, %rdi
    mov     $NIL_SYM, %rsi
    call    cons                  /* (v . NIL) -- program vars start at NIL */
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    cons                  /* ((v . NIL) . new_env) */
    mov     %rax, %r14
    mov     %r13, %rdi
    call    cdr
    mov     %rax, %r13
    jmp     .prog_bind_vars
.prog_bind_done:

.prog_main_loop:
    cmp     $NIL_SYM, %r15
    je      .prog_return_nil      /* ran out of statements -> NIL */
    mov     %r15, %rdi
    call    car
    mov     %rax, %r12            /* r12 = stmt (prog_cdr no longer needed) */
    mov     %r12, %rdi
    call    atomp
    test    %rax, %rax
    jz      .prog_stmt_compound
    /* atomic top-level entry = a label -- inert when reached in
     * sequence, just skip past it */
    mov     %r15, %rdi
    call    cdr
    mov     %rax, %r15
    jmp     .prog_main_loop

.prog_stmt_compound:
    mov     %r12, %rdi
    call    car
    mov     %rax, %r13            /* r13 = head (stable across calls below) */

    cmp     $RETURN_SYM, %r13
    jne     .prog_try_go
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    eval
    jmp     .prog_done            /* rax already holds the return value */

.prog_try_go:
    cmp     $GO_SYM, %r13
    jne     .prog_try_setq
    mov     %r12, %rdi
    call    cadr                  /* target label, raw/unevaluated */
    mov     %rax, %rdi
    mov     %rbx, %rsi
    call    prog_find_label
    mov     %rax, %r15
    jmp     .prog_main_loop

.prog_try_setq:
    cmp     $SETQ_SYM, %r13
    jne     .prog_try_set
    mov     %r12, %rdi
    call    cadr                  /* var, raw/unevaluated (SETQ quotes it) */
    mov     %rax, (%rsp)
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    eval
    mov     %rax, %rsi
    mov     (%rsp), %rdi
    mov     %r14, %rdx
    call    prog_setvar
    mov     %r15, %rdi
    call    cdr
    mov     %rax, %r15
    jmp     .prog_main_loop

.prog_try_set:
    cmp     $SET_SYM, %r13
    jne     .prog_try_cond
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    eval                  /* SET evaluates its first arg too */
    mov     %rax, (%rsp)
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    eval
    mov     %rax, %rsi
    mov     (%rsp), %rdi
    mov     %r14, %rdx
    call    prog_setvar
    mov     %r15, %rdi
    call    cdr
    mov     %rax, %r15
    jmp     .prog_main_loop

.prog_try_cond:
    cmp     $COND_SYM, %r13
    jne     .prog_ordinary_stmt
    /* COND at the top level of a PROG has two peculiarities (ст.71):
     * (a) GO may appear as a clause's value part, jumping instead of
     * evaluating; (b) running out of clauses is NOT an error here --
     * the PROG just continues with its next statement. */
    mov     %r15, %rdi
    call    cdr                   /* fallthrough_cur = cdr[cur] */
    mov     %rax, 8(%rsp)
    mov     %r12, %rdi
    call    cdr                   /* clauses = cdr[stmt] */
    mov     %rax, %rdi
    mov     %r14, %rsi
    mov     %rbx, %rdx
    mov     8(%rsp), %rcx
    call    prog_cond             /* rax=0 -> keep looping, cur in rdx;
                                    * rax=1 -> the whole PROG returns,
                                    * value in rdx (RETURN inside a
                                    * top-level COND clause -- the
                                    * manual's own LENGTH example) */
    test    %rax, %rax
    jnz     .prog_cond_returned
    mov     %rdx, %r15
    jmp     .prog_main_loop
.prog_cond_returned:
    mov     %rdx, %rax
    jmp     .prog_done

.prog_ordinary_stmt:
    /* "Executing a statement means evaluating it with the current
     * a-list and ignoring its value" (ст.30) */
    mov     %r12, %rdi
    mov     %r14, %rsi
    call    eval
    mov     %r15, %rdi
    call    cdr
    mov     %rax, %r15
    jmp     .prog_main_loop

.prog_return_nil:
    mov     $NIL_SYM, %rax

.prog_done:
    add     $16, %rsp
    pop     %rbx
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    ret

prog_cond:                        /* rdi=clauses, rsi=new_env, rdx=body, rcx=fallthrough_cur
                                    * returns: rax=0/rdx=next-cur, or
                                    * rax=1/rdx=prog's-final-value */
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    push    %rbx
    mov     %rdi, %r12
    mov     %rsi, %r13
    mov     %rdx, %r14
    mov     %rcx, %r15
.prog_cond_loop:
    cmp     $NIL_SYM, %r12
    je      .prog_cond_fallthrough
    mov     %r12, %rdi
    call    car
    mov     %rax, %rbx            /* rbx = clause */
    mov     %rbx, %rdi
    call    car                   /* pred = car[clause] */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    je      .prog_cond_next
    mov     %rbx, %rdi
    call    cadr                  /* valpart = cadr[clause] */
    mov     %rax, %rbx            /* rbx = valpart now */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .prog_cond_eval_valpart
    mov     %rbx, %rdi
    call    car
    mov     %rax, %r8             /* head of valpart (scratch, no calls before use) */
    cmp     $GO_SYM, %r8
    je      .prog_cond_do_go
    cmp     $RETURN_SYM, %r8
    je      .prog_cond_do_return
    jmp     .prog_cond_eval_valpart
.prog_cond_do_go:
    /* the ONLY documented placement for GO besides a PROG's own top
     * level (ст.71, rule 5b) */
    mov     %rbx, %rdi
    call    cadr                  /* target label */
    mov     %rax, %rdi
    mov     %r14, %rsi
    call    prog_find_label
    mov     %rax, %rdx
    xor     %eax, %eax
    jmp     .prog_cond_done
.prog_cond_do_return:
    /* not in the appendix's own placement rule for GO, but the
     * manual's own canonical LENGTH example (ст.29-30) uses exactly
     * this -- (COND ((NULL U) (RETURN V))) -- so a top-level PROG
     * COND must also recognize RETURN in its value part, ending the
     * whole PROG, not merely evaluating (RETURN V) as an ordinary,
     * unrecognized call. */
    mov     %rbx, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdx
    mov     $1, %eax
    jmp     .prog_cond_done
.prog_cond_eval_valpart:
    mov     %rbx, %rdi
    mov     %r13, %rsi
    call    eval                  /* discard value -- it's a statement */
    mov     %r15, %rdx
    xor     %eax, %eax
    jmp     .prog_cond_done
.prog_cond_next:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .prog_cond_loop
.prog_cond_fallthrough:
    mov     %r15, %rdx
    xor     %eax, %eax
.prog_cond_done:
    pop     %rbx
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    ret

prog_find_label:                  /* rdi=target, rsi=body */
    push    %r12
    push    %rbx
    sub     $8, %rsp
    mov     %rdi, %rbx             /* rbx = target */
    mov     %rsi, %r12             /* r12 = walking list pointer */
.prog_find_label_loop:
    cmp     $NIL_SYM, %r12
    je      .prog_find_label_notfound
    mov     %r12, %rdi
    call    car
    mov     %rax, (%rsp)           /* save item across the atomp call */
    mov     %rax, %rdi
    call    atomp
    mov     (%rsp), %rdi           /* item back into rdi */
    test    %rax, %rax
    jz      .prog_find_label_advance
    cmp     %rbx, %rdi
    jne     .prog_find_label_advance
    mov     %r12, %rdi
    call    cdr                    /* found -- return the remainder */
    jmp     .prog_find_label_done
.prog_find_label_advance:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .prog_find_label_loop
.prog_find_label_notfound:
    /* Real error A6 in the historical system ("GO refers to a
     * nonexistent location"). Graceful here, not a crash: report on
     * stderr and fall off the end (PROG returns NIL), matching every
     * other uncallable/unbound case in this kernel. */
    mov     %rbx, %rdx
    shr     $2, %rdx
    mov     symtab(,%rdx,8), %rdx
    mov     stderr(%rip), %rdi
    lea     fmt_condition_go_notfound(%rip), %rsi
    xor     %eax, %eax
    call    fprintf
    mov     $NIL_SYM, %rax
.prog_find_label_done:
    add     $8, %rsp
    pop     %rbx
    pop     %r12
    ret

prog_setvar:                      /* rdi=var, rsi=val, rdx=env */
    sub     $8, %rsp
.prog_setvar_loop:
    cmp     $NIL_SYM, %rdx
    je      .prog_setvar_notfound
    mov     (%rdx), %rcx           /* pair = car[env-node] */
    mov     (%rcx), %r8            /* key = car[pair] */
    cmp     %r8, %rdi
    je      .prog_setvar_found
    mov     8(%rdx), %rdx          /* advance to cdr[env-node] */
    jmp     .prog_setvar_loop
.prog_setvar_found:
    mov     %rsi, 8(%rcx)          /* mutate cdr[pair] in place */
    add     $8, %rsp
    ret
.prog_setvar_notfound:
    /* Real error A4/A5 in the historical system ("SETQ given on
     * nonexistent program variable"). Graceful here: report and
     * silently no-op, same posture as prog_find_label above. */
    mov     %rdi, %rdx
    shr     $2, %rdx
    mov     symtab(,%rdx,8), %rdx
    mov     stderr(%rip), %rdi
    lea     fmt_condition_setq_unbound(%rip), %rsi
    xor     %eax, %eax
    call    fprintf
    add     $8, %rsp
    ret

/* get_prim/deflist_prim/remprop_prim -- property lists (Appendix B
 * ст.58-59, both verified by direct page-image read). Each symbol
 * gets its own separate property list, a flat, alternating
 * (indicator value indicator value ...) list, per the manual's own
 * NIL/FF property-list diagrams -- stored in proplist_table,
 * index-parallel to symtab. This kernel does not model the "-1
 * sentinel head" or the PNAME/EXPR/SUBR indicators the real system
 * uses internally for ITS OWN function/name storage (that's
 * 704/CTSS-specific representation detail this kernel doesn't share
 * -- functions here live in global_env via DEFINE, not on property
 * lists) -- only the general, user-visible GET/DEFLIST/REMPROP
 * facility itself.
 *
 * CORRECTED 2026-09-22, after shipping this in PR #49: get[x;y]'s own
 * recursive step is a single cdr, exactly as scanned -- get[cdr[x];y],
 * NOT get[cddr[x];y] as this kernel first (wrongly) implemented it.
 * The original reasoning ("a single cdr would compare a VALUE against
 * an indicator on the next call") assumed every property list entry
 * is a strict (indicator value) pair -- true for DEFLIST's own
 * entries, but not for a FLAG (a bare indicator with no value
 * following it, ст.59: "an indicator on a property list that does
 * not have a property following it is called a flag"). A single-cdr
 * scan handles both uniformly: it just walks one cell at a time
 * looking for the first occurrence of the target indicator and
 * returns whatever comes right after it (cadr) -- correct whether
 * that occurrence sits at an even or odd position, i.e. regardless of
 * how many flags or pairs came before it. A cddr-stepping scan is
 * only correct if EVERY entry is a 2-element pair, which flag/remflag
 * (below) breaks by design. Found while reasoning through how to
 * implement flag/remflag correctly -- the bug had not yet been
 * exercised by any GET/DEFLIST-only fixture, since those never mix
 * flags into a plist. */
get_prim:                          /* rdi=symbol, rsi=indicator */
    mov     %rdi, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %rdi
    jmp     get_prim_walk

get_prim_walk:                     /* rdi=plist, rsi=indicator */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
.get_prim_walk_loop:
    cmp     $NIL_SYM, %r12
    je      .get_prim_walk_nil
    mov     %r12, %rdi
    call    car
    cmp     %r13, %rax
    je      .get_prim_walk_found
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .get_prim_walk_loop
.get_prim_walk_found:
    mov     %r12, %rdi
    call    cadr
    jmp     .get_prim_walk_done
.get_prim_walk_nil:
    mov     $NIL_SYM, %rax
.get_prim_walk_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

/* deflist[x;ind] -- x is a list of (u v) pairs; for each, prepends
 * ind and v onto u's own property list ("puts things on at the
 * front", ст.58 -- so a repeated indicator is shadowed by the newer
 * entry, never physically replaced, matching "the old value will be
 * replaced by the new one" as an observable effect of GET always
 * finding the front-most match first). Returns the list of u's,
 * consistent with define[x] = deflist[x;EXPR] and "the value of
 * define is the list of u's" (ст.58) -- deflist must return the same
 * shape for that equation to hold. */
deflist_prim:                      /* rdi=pairlist, rsi=ind */
    push    %r12
    push    %r13
    push    %r14
    push    %rbx
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $NIL_SYM, %r12
    je      .deflist_base
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14              /* onepair = (u v) */
    mov     %r14, %rdi
    call    car
    mov     %rax, %rbx              /* rbx = u */
    mov     %r14, %rdi
    call    cadr                    /* v */
    mov     %rax, %rdi
    mov     %rbx, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %rsi
    call    cons                    /* (v . plist) */
    mov     %rax, %rsi
    mov     %r13, %rdi
    call    cons                    /* (ind v . plist) */
    mov     %rbx, %rdx
    shr     $2, %rdx
    mov     %rax, proplist_table(,%rdx,8)
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    deflist_prim            /* recurse -- filtered rest of the list of u's */
    mov     %rax, %rsi
    mov     %rbx, %rdi
    call    cons                    /* u . (rest of the u's) */
    jmp     .deflist_done
.deflist_base:
    mov     $NIL_SYM, %rax
.deflist_done:
    add     $8, %rsp
    pop     %rbx
    pop     %r14
    pop     %r13
    pop     %r12
    ret

/* remprop[x;ind] -- x is a SYMBOL here (matching get/deflist's own
 * x=symbol convention, ст.58); removes ALL occurrences of ind (and
 * its following value) from x's property list. Value is always NIL
 * (ст.59). Rebuilds a filtered list rather than literally splicing
 * with RPLACD as the real system does -- same observable result,
 * simpler and safer than in-place list surgery in hand-written
 * assembly; not exposed to any caller as a semantic difference. */
remprop_prim:                      /* rdi=symbol, rsi=indicator */
    push    %r12
    push    %r13
    push    %r14
    mov     %rdi, %r14
    mov     %rsi, %r13
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %r12
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    remprop_filter
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     %rax, proplist_table(,%rdx,8)
    mov     $NIL_SYM, %rax
    pop     %r14
    pop     %r13
    pop     %r12
    ret

remprop_filter:                    /* rdi=plist, rsi=indicator -> filtered plist */
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $NIL_SYM, %r12
    je      .remprop_filter_base
    mov     %r12, %rdi
    call    car
    cmp     %r13, %rax
    je      .remprop_filter_skip
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14              /* this-ind */
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %r15              /* this-val */
    mov     %r12, %rdi
    call    cddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    remprop_filter
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    mov     %rax, %rsi
    mov     %r14, %rdi
    call    cons
    jmp     .remprop_filter_done
.remprop_filter_skip:
    mov     %r12, %rdi
    call    cddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    remprop_filter
    jmp     .remprop_filter_done
.remprop_filter_base:
    mov     $NIL_SYM, %rax
.remprop_filter_done:
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    ret

/* flag[l;ind]/remflag[l;ind] (ст.59) -- a flag is "an indicator on a
 * property list that does not have a property following it". flag
 * puts a bare indicator (a single element, not an (indicator value)
 * pair) onto the front of every symbol's plist in the list l, unless
 * it is already there ("no property list ever receives a duplicated
 * flag"); remflag removes all such bare occurrences. This is exactly
 * why get_prim_walk above was corrected to a single-cdr scan: a
 * cddr-stepping scan would misalign against a plist that mixes flags
 * (1 element) with ordinary (indicator value) pairs (2 elements). */
plist_member_prim:                 /* rdi=plist, rsi=target -> 1/0 */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
.plist_member_loop:
    cmp     $NIL_SYM, %r12
    je      .plist_member_no
    mov     %r12, %rdi
    call    car
    cmp     %r13, %rax
    je      .plist_member_yes
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .plist_member_loop
.plist_member_yes:
    mov     $1, %eax
    jmp     .plist_member_done
.plist_member_no:
    xor     %eax, %eax
.plist_member_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

flag_prim:                         /* rdi=symlist, rsi=ind -> NIL */
    push    %r12
    push    %r13
    push    %r14
    mov     %rdi, %r12
    mov     %rsi, %r13
.flag_loop:
    cmp     $NIL_SYM, %r12
    je      .flag_done
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14              /* r14 = s */
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %rdi
    mov     %r13, %rsi
    call    plist_member_prim
    test    %rax, %rax
    jnz     .flag_advance           /* already flagged -- no duplicate */
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %rsi
    mov     %r13, %rdi
    call    cons                    /* (ind . plist) */
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     %rax, proplist_table(,%rdx,8)
.flag_advance:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .flag_loop
.flag_done:
    mov     $NIL_SYM, %rax
    pop     %r14
    pop     %r13
    pop     %r12
    ret

remflag_filter:                    /* rdi=plist, rsi=ind -> filtered plist,
                                     * removes ONE element per match (a flag
                                     * has no following value to remove with
                                     * it, unlike remprop_filter above) */
    push    %r12
    push    %r13
    push    %r14
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $NIL_SYM, %r12
    je      .remflag_filter_base
    mov     %r12, %rdi
    call    car
    cmp     %r13, %rax
    je      .remflag_filter_skip
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    remflag_filter
    mov     %rax, %rsi
    mov     %r14, %rdi
    call    cons
    jmp     .remflag_filter_done
.remflag_filter_skip:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    remflag_filter
    jmp     .remflag_filter_done
.remflag_filter_base:
    mov     $NIL_SYM, %rax
.remflag_filter_done:
    pop     %r14
    pop     %r13
    pop     %r12
    ret

remflag_prim:                      /* rdi=symlist, rsi=ind -> NIL */
    push    %r12
    push    %r13
    push    %r14
    mov     %rdi, %r12
    mov     %rsi, %r13
.remflag_loop:
    cmp     $NIL_SYM, %r12
    je      .remflag_done
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     proplist_table(,%rdx,8), %rdi
    mov     %r13, %rsi
    call    remflag_filter
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     %rax, proplist_table(,%rdx,8)
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .remflag_loop
.remflag_done:
    mov     $NIL_SYM, %rax
    pop     %r14
    pop     %r13
    pop     %r12
    ret

/* array/STORE-equivalent (ст.27-28, "4.4 The Array Feature", verified
 * by direct page-image read). Only the "LIST" array kind is
 * implemented -- the manual itself says "non-list arrays are reserved
 * for future developments of the LISP system", so LIST is the only
 * kind that was ever real. Storage is an ordinary Lisp list of NIL
 * cells (O(n) indexed access via cdr-walking), not a true packed
 * vector -- a reconstruction-derived simplification: this kernel has
 * no separate vector/array memory region distinct from cons cells,
 * and the manual gives no observable behavior that would distinguish
 * the two (arrays are never compared with EQUAL against a literal,
 * only indexed). array[declarations] is architecturally top-level-
 * only, exactly like DEFINE and for the identical reason: it must
 * mutate global_env directly, and a nested eval call's local `a`
 * parameter never observes a mid-flight global_env mutation from
 * deeper in the same call chain -- only a fresh top-level eval
 * (which re-reads global_env) would. An array name becomes callable
 * the same way a DEFINE'd name does: bound in global_env to a value
 * that .head_not_atom below (see .try_arrayobj) knows how to apply
 * when plain_call reconstructs and re-evaluates the call. */
dims_product:                      /* rdi=dims list -> rax=tagged fixnum */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    cmp     $NIL_SYM, %r12
    je      .dims_product_base
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    test    %rax, %rax
    js      array_dimension_invalid
    mov     %rax, %r13
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    call    dims_product
    mov     %rax, %rdi
    call    getfix
    imul    %r13, %rax
    jo      integer_overflow
    mov     %rax, %rdi
    call    mkfix
    jmp     .dims_product_done
.dims_product_base:
    mov     $1, %rdi
    call    mkfix
.dims_product_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

make_nil_list:                     /* rdi=n (tagged fixnum) -> rax = list of n NIL_SYM */
    push    %r12
    push    %rbx
    sub     $8, %rsp
    call    getfix
    test    %rax, %rax
    js      array_dimension_invalid
    mov     %rax, %r12              /* r12 = raw counter */
    mov     $NIL_SYM, %rbx          /* rbx = accumulator */
.make_nil_list_loop:
    test    %r12, %r12
    jz      .make_nil_list_done
    mov     $NIL_SYM, %rdi
    mov     %rbx, %rsi
    call    cons
    mov     %rax, %rbx
    dec     %r12
    jmp     .make_nil_list_loop
.make_nil_list_done:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %rbx
    pop     %r12
    ret

array_linear_index:                /* rdi=coords, rsi=dims -> raw row-major index; -1 = OOB */
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %r12              /* coordinates */
    mov     %rsi, %r13              /* dimensions */
    xor     %r14, %r14              /* linear index */
.ali_loop:
    cmp     $NIL_SYM, %r12
    je      .ali_done
    cmp     $NIL_SYM, %r13
    je      .ali_invalid            /* too many coordinates */
    mov     %r13, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    test    %rax, %rax
    js      array_dimension_invalid
    mov     %rax, %r15              /* current dimension */
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix                  /* current coordinate */
    test    %rax, %rax
    js      .ali_invalid            /* negative coordinate */
    cmp     %r15, %rax
    jae     .ali_invalid            /* coordinate >= dimension */
    imul    %r15, %r14
    jo      integer_overflow
    add     %rax, %r14
    jo      integer_overflow
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    mov     %r13, %rdi
    call    cdr
    mov     %rax, %r13
    jmp     .ali_loop
.ali_done:
    cmp     $NIL_SYM, %r13
    jne     .ali_invalid            /* too few coordinates */
    mov     %r14, %rax
    jmp     .ali_return
.ali_invalid:
    mov     $-1, %rax               /* array_nth_node converts OOB to NIL */
.ali_return:
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    ret

array_nth_node:                    /* rdi=list, rsi=raw index -> node or NIL */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    test    %r13, %r13
    js      .ann_oob                /* negative index must not wrap to 2^64 */
.ann_loop:
    test    %r13, %r13
    jz      .ann_done
    cmp     $NIL_SYM, %r12
    je      .ann_oob                /* stop at end instead of walking NIL forever */
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    dec     %r13
    jmp     .ann_loop
.ann_done:
    mov     %r12, %rax
    jmp     .ann_return
.ann_oob:
    mov     $NIL_SYM, %rax
.ann_return:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

array_declare_one:                 /* rdi = (name dims LIST) -- mutates global_env */
    push    %r12
    push    %r13
    push    %r14
    push    %rbx
    sub     $8, %rsp
    mov     %rdi, %r12              /* spec */
    mov     %r12, %rdi
    call    car
    mov     %rax, %r13              /* name */
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %r14              /* dims */
    mov     %r14, %rdi
    call    dims_product
    mov     %rax, %rdi
    call    make_nil_list
    mov     %rax, %rbx              /* storage */
    mov     %r14, %rdi
    mov     $NIL_SYM, %rsi
    call    cons                    /* (dims) */
    mov     %rax, %rsi
    mov     %rbx, %rdi
    call    cons                    /* (storage dims) */
    mov     %rax, %rsi
    mov     $ARRAYOBJ_SYM, %rdi
    call    cons                    /* (ARRAYOBJ storage dims) */
    mov     %rax, %rsi
    mov     %r13, %rdi
    call    cons                    /* (name . (ARRAYOBJ storage dims)) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                    /* ((name.triple) . global_env) */
    mov     %rax, global_env(%rip)
    add     $8, %rsp
    pop     %rbx
    pop     %r14
    pop     %r13
    pop     %r12
    ret

array_declare_all:                 /* rdi = list of (name dims LIST) specs */
    push    %r12
    mov     %rdi, %r12
.ada_loop:
    cmp     $NIL_SYM, %r12
    je      .ada_done
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    call    array_declare_one
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .ada_loop
.ada_done:
    pop     %r12
    ret

/* =================================================================
 * Dynamic symbol table
 * ================================================================= */

/* strcmp_eq(rdi=a, rsi=b) -> rax (1/0), both null-terminated */
strcmp_eq:
.strcmp_loop:
    movzbl   (%rdi), %eax
    movzbl   (%rsi), %edx
    cmp     %eax, %edx
    jne     .strcmp_ne
    test    %al, %al
    jz      .strcmp_eq_yes
    inc     %rdi
    inc     %rsi
    jmp     .strcmp_loop
.strcmp_ne:
    xor     %eax, %eax
    ret
.strcmp_eq_yes:
    mov     $1, %eax
    ret

/* Read the user's projection once, after startup.lisp has been loaded.
 * The evaluator and startup library always keep their LISP identities. */
select_repl_surface:
    push    %rbx
    lea     env_repl_surface(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .select_repl_lisp
    mov     %rax, %rbx
    mov     %rbx, %rdi
    lea     value_repl_ukr(%rip), %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .select_repl_ukr
    mov     %rbx, %rdi
    lea     value_repl_lisp(%rip), %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .select_repl_lisp
    lea     msg_invalid_repl_surface(%rip), %rdi
    jmp     fatal_condition
.select_repl_ukr:
    movq    $1, repl_surface_ukr(%rip)
    pop     %rbx
    ret
.select_repl_lisp:
    movq    $0, repl_surface_ukr(%rip)
    pop     %rbx
    ret

/* strlen_z(rdi=s) -> rax */
strlen_z:
    xor     %rax, %rax
.strlen_loop:
    cmpb    $0, (%rdi,%rax)
    je      .strlen_done
    inc     %rax
    jmp     .strlen_loop
.strlen_done:
    ret

/* bitword_width(rdi=value) -> rax width or 0 for non-bitword. */
bitword_width:
    mov     %rdi, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .bitword_width_no
    mov     %rdi, %rax
    shr     $2, %rax
    cmp     bitword_count(%rip), %rax
    jae     .bitword_width_no
    shl     $4, %rax                      /* id * 16 bytes */
    lea     bitword_meta(%rip), %rdx
    mov     (%rdx,%rax,1), %rax           /* width */
    ret
.bitword_width_no:
    xor     %eax, %eax
    ret

/* bitword_bit_offset(rdi=value) -> rax absolute bit offset, or 0. */
bitword_bit_offset:
    mov     %rdi, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .bitword_bit_offset_no
    mov     %rdi, %rax
    shr     $2, %rax
    cmp     bitword_count(%rip), %rax
    jae     .bitword_bit_offset_no
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdx
    mov     8(%rdx,%rax,1), %rax
    ret
.bitword_bit_offset_no:
    xor     %eax, %eax
    ret

/* dim_width(rdi=value) -> exact width of a (BITS ...) value.
 * Accepts bitword tag (10). Legacy [01]+ symbols are also accepted for
 * compatibility with older images. */
dim_width:
    mov     %rdi, %rax
    and     $3, %rax
    cmp     $2, %rax
    je      bitword_width
    cmp     $1, %rax
    jne     .dim_width_no
    mov     %rdi, %rax
    shr     $2, %rax
    /* A DIM value is accepted only when its symbol id is interned. */
    cmp     symtab_count(%rip), %rax
    jae     .dim_width_no
    mov     symtab(,%rax,8), %rdi
    xor     %rcx, %rcx
.dim_width_loop:
    movzbl  (%rdi,%rcx,1), %eax
    test    %al, %al
    jz      .dim_width_end
    cmp     $'0', %al
    je      .dim_width_next
    cmp     $'1', %al
    jne     .dim_width_no
.dim_width_next:
    inc     %rcx
    jmp     .dim_width_loop
.dim_width_end:
    test    %rcx, %rcx
    jz      .dim_width_no
    mov     %rcx, %rax
    ret
.dim_width_no:
    xor     %eax, %eax
    ret


/* intern(rdi=name, null-terminated) -> rax = tagged symbol value */
intern:
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12          /* name to look up */
    xor     %r13, %r13          /* index i = 0 */
.intern_loop:
    cmp     symtab_count(%rip), %r13
    jge     .intern_new
    mov     symtab(,%r13,8), %rdi
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .intern_found
    inc     %r13
    jmp     .intern_loop
.intern_found:
    lea     0(,%r13,4), %rax     /* id*4 -- leaves bit1=0, marking "symbol" */
    or      $1, %rax
    jmp     .intern_done
.intern_new:
    cmpq    $SYMTAB_CAP, symtab_count(%rip)
    jae     .intern_symtab_full
    /* copy name into permanent string heap */
    mov     %r12, %rdi
    call    strlen_z
    mov     %rax, %rdx           /* len */
    mov     strheap_ptr(%rip), %rdi
    lea     1(%rdi,%rdx,1), %rax
    lea     strheap_end(%rip), %rcx
    cmp     %rcx, %rax
    ja      .intern_strheap_full
    mov     %rdi, %rcx           /* save dest start */
    xor     %rax, %rax
.intern_copy:
    cmp     %rax, %rdx
    je      .intern_copy_done
    movb    (%r12,%rax,1), %r8b
    movb    %r8b, (%rdi,%rax,1)
    inc     %rax
    jmp     .intern_copy
.intern_copy_done:
    movb    $0, (%rdi,%rdx,1)    /* null terminator */
    lea     1(%rdi,%rdx,1), %rax
    mov     %rax, strheap_ptr(%rip)
    mov     symtab_count(%rip), %r13
    mov     %rcx, symtab(,%r13,8)
    movq    $NIL_SYM, proplist_table(,%r13,8)
    lea     0(,%r13,4), %rax     /* id*4 -- leaves bit1=0, marking "symbol" */
    or      $1, %rax
    push    %rax
    inc     %r13
    mov     %r13, symtab_count(%rip)
    pop     %rax
.intern_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret
.intern_symtab_full:
    lea     msg_symtab_full(%rip), %rdi
    jmp     fatal_condition
.intern_strheap_full:
    lea     msg_strheap_full(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Reader: text -> S-expression, using the global input_ptr cursor
 * ================================================================= */

/* is_delim(al) -> sets ZF if al is space/tab/newline/'('/')'/0 */
skip_ws:
    mov     input_ptr(%rip), %rdi
.skip_ws_loop:
    movzbl  (%rdi), %eax
    cmp     $' ', %al
    je      .skip_ws_adv
    cmp     $'\t', %al
    je      .skip_ws_adv
    cmp     $'\n', %al
    je      .skip_ws_adv
    cmp     $'\r', %al
    je      .skip_ws_adv
    cmp     $';', %al
    je      .skip_ws_comment
    jmp     .skip_ws_done
.skip_ws_adv:
    inc     %rdi
    jmp     .skip_ws_loop
/* Lisp line comment: skip through CR/LF, then resume whitespace. */
.skip_ws_comment:
    movzbl  (%rdi), %eax
    test    %al, %al
    jz      .skip_ws_done
    cmp     $'\n', %al
    je      .skip_ws_adv
    cmp     $'\r', %al
    je      .skip_ws_adv
    inc     %rdi
    jmp     .skip_ws_comment
.skip_ws_done:
    mov     %rdi, input_ptr(%rip)
    ret

read_atom:
    push    %rbx
    push    %r12
    push    %r13
    call    skip_ws
    mov     input_ptr(%rip), %r12
    mov     %r12, %rsi
    lea     tokbuf(%rip), %rdi
.read_atom_loop:
    movzbl  (%rsi), %eax
    test    %al, %al
    jz      .read_atom_end
    cmp     $' ', %al
    je      .read_atom_end
    cmp     $9, %al
    je      .read_atom_end
    cmp     $10, %al
    je      .read_atom_end
    cmp     $13, %al
    je      .read_atom_end
    cmp     $'(', %al
    je      .read_atom_end
    cmp     $')', %al
    je      .read_atom_end
    lea     tokbuf+TOKBUF_SIZE-1(%rip), %rcx
    cmp     %rcx, %rdi
    jae     .read_atom_too_long
    movb    %al, (%rdi)
    inc     %rdi
    inc     %rsi
    jmp     .read_atom_loop

/* Довгий сирий токен допускається лише як суцільне двійкове слово. */
.read_atom_too_long:
    movzbl  (%r12), %eax
    cmp     $'0', %al
    je      .read_raw_dim_start
    cmp     $'1', %al
    jne     .read_atom_token_too_long
.read_raw_dim_start:
    mov     %r12, %rsi
.read_raw_dim_loop:
    movzbl  (%rsi), %eax
    cmp     $'0', %al
    je      .read_raw_dim_advance
    cmp     $'1', %al
    je      .read_raw_dim_advance
    test    %al, %al
    jz      .read_raw_dim_end
    cmp     $' ', %al
    je      .read_raw_dim_end
    cmp     $9, %al
    je      .read_raw_dim_end
    cmp     $10, %al
    je      .read_raw_dim_end
    cmp     $13, %al
    je      .read_raw_dim_end
    cmp     $'(', %al
    je      .read_raw_dim_end
    cmp     $')', %al
    je      .read_raw_dim_end
    jmp     .read_atom_token_too_long
.read_raw_dim_advance:
    inc     %rsi
    jmp     .read_raw_dim_loop
.read_raw_dim_end:
    cmp     %r12, %rsi
    je      .read_atom_token_too_long
    mov     %rsi, %r13
    movzbl  (%r13), %ebx
    movb    $0, (%r13)
    mov     %r12, %rdi
    call    intern
    movb    %bl, (%r13)
    mov     %r13, input_ptr(%rip)
    jmp     .read_atom_return
.read_atom_token_too_long:
    lea     msg_token_too_long(%rip), %rdi
    jmp     fatal_condition

.read_atom_end:
    movb    $0, (%rdi)
    mov     %rsi, input_ptr(%rip)
    lea     tokbuf(%rip), %rdi
    call    looks_numeric
    test    %rax, %rax
    jz      .read_atom_symbol
    lea     tokbuf(%rip), %rdi
    call    parse_int
    jmp     .read_atom_return
.read_atom_symbol:
    lea     tokbuf(%rip), %rdi
    call    intern_surface
.read_atom_return:
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

/* intern_surface maps only admitted Ukrainian names to their existing
 * LISP symbols. Unknown names remain ordinary user symbols. */
intern_surface:
    cmpq    $0, repl_surface_ukr(%rip)
    je      .intern_surface_raw
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.intern_surface_loop:
    mov     0(%r13), %rdi
    test    %rdi, %rdi
    jz      .intern_surface_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .intern_surface_match
    add     $16, %r13
    jmp     .intern_surface_loop
.intern_surface_match:
    mov     8(%r13), %rdi
    call    intern
    jmp     .intern_surface_done
.intern_surface_unmatched:
    mov     %r12, %rdi
    call    intern
.intern_surface_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret
.intern_surface_raw:
    jmp     intern

/* intern_bitword(rdi=start, rsi=end) -> tagged bitword (tag 10).
 * Compare exact content before allocating. Every new word starts at the
 * current bit cursor and consumes exactly its width: no byte alignment. */
intern_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    mov     %rdi, %r12
    mov     %rsi, %r13
    sub     %r12, %r13
    jz      .ibw_invalid

    /* Dedup by width and bit content before checking or consuming capacity. */
    xor     %r15, %r15
.ibw_dedup_loop:
    cmp     bitword_count(%rip), %r15
    jae     .ibw_alloc_new
    mov     %r15, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdx
    cmp     (%rdx,%rax,1), %r13
    jne     .ibw_dedup_next
    mov     8(%rdx,%rax,1), %rbx
    xor     %r11, %r11
.ibw_dedup_compare:
    cmp     %r13, %r11
    jae     .ibw_dedup_found
    mov     %rbx, %rax
    add     %r11, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    movzbl  (%r12,%r11,1), %ecx
    cmp     $'1', %cl
    sete    %cl
    movzbl  %cl, %ecx
    cmp     %eax, %ecx
    jne     .ibw_dedup_next
    inc     %r11
    jmp     .ibw_dedup_compare
.ibw_dedup_found:
    mov     %r15, %rax
    shl     $2, %rax
    or      $2, %rax
    jmp     .ibw_done
.ibw_dedup_next:
    inc     %r15
    jmp     .ibw_dedup_loop

.ibw_alloc_new:
    mov     bitword_count(%rip), %r15
    cmpq    $BITWORD_CAP, %r15
    jae     .ibw_table_full
    /* Check bit capacity and addition overflow before changing metadata. */
    mov     bitheap_bit_cursor(%rip), %r14
    mov     %r14, %rax
    add     %r13, %rax
    jc      .ibw_bitheap_full
    cmp     $BITHEAP_BITS, %rax
    ja      .ibw_bitheap_full

    mov     %r15, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdx
    mov     %r13, (%rdx,%rax,1)
    mov     %r14, 8(%rdx,%rax,1)

    /* The append-only arena is zero-initialized. Set only one-bits; zero-bits
     * in the same byte, including the next word's start, remain untouched. */
    lea     bitheap(%rip), %rbx
    xor     %r11, %r11
.ibw_pack_loop:
    cmp     %r13, %r11
    jae     .ibw_pack_done
    movzbl  (%r12,%r11,1), %eax
    cmp     $'1', %al
    jne     .ibw_pack_next
    mov     %r14, %rax
    add     %r11, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    mov     %edx, %ecx
    mov     $1, %r8d
    shl     %cl, %r8d
    shr     $3, %rax
    orb     %r8b, (%rbx,%rax,1)
.ibw_pack_next:
    inc     %r11
    jmp     .ibw_pack_loop
.ibw_pack_done:
    add     %r13, %r14
    mov     %r14, bitheap_bit_cursor(%rip)
    lea     1(%r15), %rax
    mov     %rax, bitword_count(%rip)
    mov     %r15, %rax
    shl     $2, %rax
    or      $2, %rax
    jmp     .ibw_done

.ibw_bitheap_full:
    lea     msg_bitheap_full(%rip), %rdi
    jmp     fatal_condition
.ibw_table_full:
    lea     msg_bitword_table_full(%rip), %rdi
    jmp     fatal_condition
.ibw_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition
.ibw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

/* read_binary_dim -> exact DIM bitword from [01]+ at input_ptr.
 * No decimal conversion, no width cap except memory, preserves leading zeros. */
read_binary_dim:
    push    %rbx
    push    %r12
    push    %r13
    call    skip_ws
    mov     input_ptr(%rip), %r12
    mov     %r12, %rsi
.read_binary_dim_loop:
    movzbl  (%rsi), %eax
    cmp     $'0', %al
    je      .read_binary_dim_digit
    cmp     $'1', %al
    je      .read_binary_dim_digit
    test    %al, %al
    jz      .read_binary_dim_end
    cmp     $' ', %al
    je      .read_binary_dim_end
    cmp     $9, %al
    je      .read_binary_dim_end
    cmp     $10, %al
    je      .read_binary_dim_end
    cmp     $13, %al
    je      .read_binary_dim_end
    cmp     $')', %al
    je      .read_binary_dim_end
    jmp     .read_binary_dim_invalid
.read_binary_dim_digit:
    inc     %rsi
    jmp     .read_binary_dim_loop
.read_binary_dim_end:
    cmp     %r12, %rsi
    je      .read_binary_dim_invalid
    mov     %rsi, %r13
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    intern_bitword
    mov     %r13, input_ptr(%rip)
    pop     %r13
    pop     %r12
    pop     %rbx
    ret
.read_binary_dim_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition


/* looks_numeric(rdi=tokbuf, null-terminated) -> rax (1/0):
 * a digit, or '-' followed immediately by a digit. */
/* looks_numeric(rdi=tokbuf, null-terminated) -> rax (1/0). Scans the
 * WHOLE token, not just the first character -- a token like "5.124"
 * starts with a digit but is not a valid integer, and this kernel has
 * no floating-point type at all. Getting this wrong doesn't error;
 * it silently mis-parses the '.' as a "digit" via unsigned wraparound
 * in parse_int, producing garbage (empirically found: "5.124" and
 * "1266.156" summed to 13218280, not a decimal-point error message).
 * A token only counts as numeric if, after an optional leading '-',
 * every remaining character is '0'-'9' and there's at least one. */
looks_numeric:
    movzbl   (%rdi), %eax
    cmp     $'-', %al
    jne     .ln_scan
    inc     %rdi
.ln_scan:
    xor     %r8, %r8             /* saw at least one digit? */
.ln_loop:
    movzbl   (%rdi), %eax
    test    %al, %al
    jz      .ln_check_end
    cmp     $'0', %al
    jb      .ln_no
    cmp     $'9', %al
    ja      .ln_no
    mov     $1, %r8
    inc     %rdi
    jmp     .ln_loop
.ln_check_end:
    test    %r8, %r8
    jz      .ln_no
    mov     $1, %eax
    ret
.ln_no:
    xor     %eax, %eax
    ret

/* parse_int(rdi=tokbuf) -> rax = tagged fixnum */
parse_int:
    sub     $8, %rsp
    xor     %r8, %r8             /* negative flag */
    movzbl   (%rdi), %eax
    cmp     $'-', %al
    jne     .pi_loop
    mov     $1, %r8
    inc     %rdi
.pi_loop:
    xor     %rsi, %rsi           /* accumulator */
.pi_digits:
    movzbl   (%rdi), %eax
    test    %al, %al
    jz      .pi_done
    sub     $'0', %al
    movzbq   %al, %rax
    imul    $10, %rsi, %rsi
    jo      integer_overflow
    add     %rax, %rsi
    jo      integer_overflow
    mov     $0x20000000, %edx
    shl     $32, %rdx
    cmpq    %rdx, %rsi
    ja      integer_overflow
    inc     %rdi
    jmp     .pi_digits
.pi_done:
    test    %r8, %r8
    jz      .pi_positive
    neg     %rsi
.pi_positive:
    mov     %rsi, %rdi
    call    mkfix
    add     $8, %rsp
    ret

read_sexpr:
    sub     $8, %rsp
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl   (%rdi), %eax
    cmp     $')', %al
    je      .read_sexpr_stray_close  /* a ')' where a datum must begin */
    test    %al, %al
    jz      .read_sexpr_eof          /* end of input where a datum must begin */
    cmp     $'(', %al
    jne     .read_sexpr_atom
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $'B', (%rdi)
    jne     .read_sexpr_list
    cmpb    $'I', 1(%rdi)
    jne     .read_sexpr_list
    cmpb    $'T', 2(%rdi)
    jne     .read_sexpr_list
    cmpb    $'S', 3(%rdi)
    jne     .read_sexpr_list
    movzbl  4(%rdi), %eax
    test    %al, %al
    jz      .read_sexpr_bits
    cmp     $' ', %al
    je      .read_sexpr_bits
    cmp     $9, %al
    je      .read_sexpr_bits
    cmp     $10, %al
    je      .read_sexpr_bits
    cmp     $13, %al
    je      .read_sexpr_bits
    cmp     $')', %al
    je      .read_sexpr_bits
    cmp     $'(', %al
    jne     .read_sexpr_list
.read_sexpr_bits:
    add     $4, %rdi
    mov     %rdi, input_ptr(%rip)
    call    read_list_bits
    add     $8, %rsp
    ret
.read_sexpr_list:
    call    read_list
    add     $8, %rsp
    ret
.read_sexpr_atom:
    call    read_atom
    add     $8, %rsp
    ret
.read_sexpr_stray_close:
    lea     msg_unexpected_close(%rip), %rdi
    jmp     fatal_condition
.read_sexpr_eof:
    lea     msg_unexpected_eof(%rip), %rdi
    jmp     fatal_condition

/* peek_dot() -> rax=1 if a standalone "." token is next (surrounded
 * by whitespace/parens/EOF on both sides, matching the printer's own
 * dotted-pair output convention "(A . B)") -- and CONSUMES just the
 * "." character itself, leaving the rest of input untouched. rax=0
 * and input_ptr left alone otherwise. A "." embedded in a longer
 * token (there are none in this kernel -- no floats, per
 * looks_numeric's own comment above) would never reach here anyway,
 * since read_atom's tokenizer only stops at whitespace/parens/EOF. */
peek_dot:
    sub     $8, %rsp
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl   (%rdi), %eax
    cmp     $'.', %al
    jne     .peek_dot_no
    movzbl   1(%rdi), %ecx
    test    %cl, %cl
    jz      .peek_dot_yes
    cmp     $' ', %cl
    je      .peek_dot_yes
    cmp     $'\t', %cl
    je      .peek_dot_yes
    cmp     $'\n', %cl
    je      .peek_dot_yes
    cmp     $'(', %cl
    je      .peek_dot_yes
    cmp     $')', %cl
    je      .peek_dot_yes
    jmp     .peek_dot_no
.peek_dot_yes:
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    mov     $1, %eax
    add     $8, %rsp
    ret
.peek_dot_no:
    xor     %eax, %eax
    add     $8, %rsp
    ret

read_list:
    mov     $EMPTY_LIST_VALUE, %r14
    jmp     .read_list_common

/* A non-empty proper list still uses NIL as its current cdr terminator.
 * Keep this entry separate from read_list, where an explicit () datum
 * receives its own immediate value. */
read_list_tail:
    mov     $NIL_SYM, %r14
.read_list_common:
    push    %r12
    push    %r13
    push    %r14
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl  (%rdi), %eax
    cmp     
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    cmp     $EMPTY_LIST_VALUE, %rbx
    jne     .print_not_empty_list
    lea     fmt_empty_list(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .print_done
.print_not_empty_list:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_elem
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    mov     %r14, %rax
    jmp     .read_list_done
.read_list_elem:
    call    read_sexpr
    mov     %rax, %r12
    call    peek_dot
    test    %rax, %rax
    jz      .read_list_proper
    call    read_sexpr
    mov     %rax, %r13
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl  (%rdi), %eax
    cmp     

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_dot_close
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
.read_list_dot_close:
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    cons
    jmp     .read_list_done
.read_list_proper:
    call    read_list_tail
    mov     %rax, %rsi
    mov     %r12, %rdi
    call    cons
.read_list_done:
    pop     %r14
    pop     %r13
    pop     %r12
    ret

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_elem
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    mov     %r14, %rax
    jmp     .read_list_done
.read_list_elem:
    call    read_sexpr
    mov     %rax, %r12
    call    peek_dot
    test    %rax, %rax
    jz      .read_list_proper
    call    read_sexpr
    mov     %rax, %r13
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl  (%rdi), %eax
    cmp     
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    cmp     $EMPTY_LIST_VALUE, %rbx
    jne     .print_not_empty_list
    lea     fmt_empty_list(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .print_done
.print_not_empty_list:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_elem
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    mov     %r14, %rax
    jmp     .read_list_done
.read_list_elem:
    call    read_sexpr
    mov     %rax, %r12
    call    peek_dot
    test    %rax, %rax
    jz      .read_list_proper
    call    read_sexpr
    mov     %rax, %r13
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl  (%rdi), %eax
    cmp     

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_dot_close
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
.read_list_dot_close:
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    cons
    jmp     .read_list_done
.read_list_proper:
    call    read_list_tail
    mov     %rax, %rsi
    mov     %r12, %rdi
    call    cons
.read_list_done:
    pop     %r14
    pop     %r13
    pop     %r12
    ret

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_dot_close
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
.read_list_dot_close:
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    cons
    jmp     .read_list_done
.read_list_proper:
    call    read_list_tail
    mov     %rax, %rsi
    mov     %r12, %rdi
    call    cons
.read_list_done:
    pop     %r14
    pop     %r13
    pop     %r12
    ret

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    cmp     $EMPTY_LIST_VALUE, %rbx
    jne     .print_not_empty_list
    lea     fmt_empty_list(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .print_done
.print_not_empty_list:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_elem
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    mov     %r14, %rax
    jmp     .read_list_done
.read_list_elem:
    call    read_sexpr
    mov     %rax, %r12
    call    peek_dot
    test    %rax, %rax
    jz      .read_list_proper
    call    read_sexpr
    mov     %rax, %r13
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    movzbl  (%rdi), %eax
    cmp     

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
)', %al
    jne     .read_list_dot_close
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
.read_list_dot_close:
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    cons
    jmp     .read_list_done
.read_list_proper:
    call    read_list_tail
    mov     %rax, %rsi
    mov     %r12, %rdi
    call    cons
.read_list_done:
    pop     %r14
    pop     %r13
    pop     %r12
    ret

read_list_bits:
    call    read_binary_dim
    push    %rax
    call    skip_ws
    mov     input_ptr(%rip), %rdi
    cmpb    $')', (%rdi)
    jne     .read_list_bits_invalid
    inc     %rdi
    mov     %rdi, input_ptr(%rip)
    pop     %rax
    ret
.read_list_bits_invalid:
    lea     msg_invalid_bits_form(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Printer
 * ================================================================= */
print_sym_name:                 /* rdi = тегований символ -> друк вибраної проєкції */
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %rax
    shr     $2, %rax
    mov     symtab(,%rax,8), %rsi
    cmpq    $0, repl_surface_ukr(%rip)
    je      .print_sym_name_emit
    mov     %rsi, %r12
    lea     ukr_lisp_surface_pairs(%rip), %r13
.print_sym_name_loop:
    mov     8(%r13), %rdi
    test    %rdi, %rdi
    jz      .print_sym_name_unmatched
    mov     %r12, %rsi
    call    strcmp_eq
    test    %rax, %rax
    jnz     .print_sym_name_match
    add     $16, %r13
    jmp     .print_sym_name_loop
.print_sym_name_match:
    mov     0(%r13), %rsi
    jmp     .print_sym_name_emit
.print_sym_name_unmatched:
    mov     %r12, %rsi
.print_sym_name_emit:
    lea     fmt_str(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

print_fixnum:                   /* rdi = тегований fixnum -> друк десяткового значення */
    sub     $8, %rsp
    call    getfix
    mov     %rax, %rsi
    lea     fmt_int(%rip), %rdi
    xor     %eax, %eax
    call    printf
    add     $8, %rsp
    ret

/* print_bitword(rdi = tagged bitword), reading exact bits across byte edges. */
print_bitword:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp
    mov     %rdi, %rbx
    call    bitword_width
    mov     %rax, %r12
    mov     %rbx, %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    lea     bitheap(%rip), %rbx
    xor     %r14, %r14
.pbw_loop:
    cmp     %r12, %r14
    jae     .pbw_done
    mov     %r13, %rax
    add     %r14, %rax
    mov     %rax, %rcx
    and     $7, %ecx
    mov     $7, %edx
    sub     %ecx, %edx
    shr     $3, %rax
    movzbl  (%rbx,%rax,1), %eax
    mov     %edx, %ecx
    shr     %cl, %eax
    and     $1, %eax
    add     $'0', %eax
    mov     %eax, %esi
    lea     fmt_char(%rip), %rdi
    xor     %eax, %eax
    call    printf
    inc     %r14
    jmp     .pbw_loop
.pbw_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

print_sexpr:
    push    %rbx
    mov     %rdi, %rbx
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jz      .print_cons
    /* bitword tag 10 */
    mov     %rbx, %rax
    and     $3, %rax
    cmp     $2, %rax
    jne     .print_not_bitword
    mov     %rbx, %rdi
    call    print_bitword
    jmp     .print_done
.print_not_bitword:
    mov     %rbx, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .print_symbol
    mov     %rbx, %rdi
    call    print_fixnum
    jmp     .print_done
.print_symbol:
    mov     %rbx, %rdi
    call    print_sym_name
    jmp     .print_done
.print_cons:
    lea     fmt_open(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
.print_tail_loop:
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .print_tail_end
    lea     fmt_space(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     (%rbx), %rdi
    call    print_sexpr
    mov     8(%rbx), %rbx
    jmp     .print_tail_loop
.print_tail_end:
    cmp     $NIL_SYM, %rbx
    je      .print_close
    lea     fmt_dot(%rip), %rdi
    xor     %eax, %eax
    call    printf
    mov     %rbx, %rdi
    call    print_sexpr
.print_close:
    lea     fmt_close(%rip), %rdi
    xor     %eax, %eax
    call    printf
.print_done:
    pop     %rbx
    ret

/* load_bitwords:
 * Відновлює таблицю BITS і payload із MCCARTHY_BITS_LOAD_FILE.
 * Перевіряє межі, ширини, точний обсяг payload, нульове хвостове заповнення
 * та відсутність зайвих байтів. Lisp-структури цей формат не містить.
 */
load_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_load_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .lbw_done
    mov     %rax, %rdi
    lea     fmt_mode_rb(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .lbw_open_error
    mov     %rax, %r12

    /* Magic: рівно вісім байтів, включно з NUL. */
    lea     bits_load_magic_buffer(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $8, %rax
    jne     .lbw_read_error
    lea     bits_load_magic_buffer(%rip), %rsi
    lea     magic_bits_file(%rip), %rdi
    mov     $8, %rcx
.lbw_magic_loop:
    movzbl  (%rsi), %eax
    cmpb    (%rdi), %al
    jne     .lbw_format_error
    inc     %rsi
    inc     %rdi
    loop    .lbw_magic_loop

    /* Кількість дескрипторів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r13
    cmp     $BITWORD_CAP, %r13
    ja      .lbw_format_error

    /* Точна кількість payload-бітів u64 little-endian. */
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %r14
    cmp     $BITHEAP_BITS, %r14
    ja      .lbw_format_error

    /* Ширини додатні; їхня сума точно дорівнює довжині payload. */
    xor     %rbx, %rbx
    xor     %r15, %r15
.lbw_width_loop:
    cmp     %r13, %r15
    jae     .lbw_width_done
    lea     bits_load_u64(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $1, %rax
    jne     .lbw_read_error
    mov     bits_load_u64(%rip), %rax
    test    %rax, %rax
    jz      .lbw_format_error
    mov     %rax, %rdx
    add     %rbx, %rdx
    jc      .lbw_format_error
    cmp     %r14, %rdx
    ja      .lbw_format_error
    mov     %r15, %rcx
    shl     $4, %rcx
    lea     bitword_meta(%rip), %rsi
    mov     %rax, (%rsi,%rcx,1)
    mov     %rbx, 8(%rsi,%rcx,1)
    mov     %rdx, %rbx
    inc     %r15
    jmp     .lbw_width_loop
.lbw_width_done:
    cmp     %r14, %rbx
    jne     .lbw_format_error

    /* Прочитати рівно ceil(payload_bits / 8) байтів у спільну арену. */
    mov     %r14, %r15
    add     $7, %r15
    shr     $3, %r15
    test    %r15, %r15
    jz      .lbw_payload_done
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     %r15, %rax
    jne     .lbw_read_error
.lbw_payload_done:

    /* Невикористані молодші біти останнього байта мають бути нульовими. */
    mov     %r14, %rax
    and     $7, %eax
    test    %eax, %eax
    jz      .lbw_padding_done
    mov     $8, %ecx
    sub     %eax, %ecx
    mov     $1, %edx
    shl     %cl, %edx
    dec     %edx
    mov     %r14, %rax
    shr     $3, %rax
    lea     bitheap(%rip), %rcx
    movzbl  (%rcx,%rax), %eax
    test    %edx, %eax
    jnz     .lbw_format_error
.lbw_padding_done:

    /* Формат не допускає байтів після payload. */
    lea     bits_load_extra(%rip), %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fread
    test    %rax, %rax
    jnz     .lbw_format_error

    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .lbw_close_error
    mov     %r13, bitword_count(%rip)
    mov     %r14, bitheap_bit_cursor(%rip)
.lbw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.lbw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.lbw_read_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition
.lbw_format_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_bits_file_format(%rip), %rdi
    jmp     fatal_condition
.lbw_close_error:
    lea     msg_bits_file_read(%rip), %rdi
    jmp     fatal_condition

/* export_bitwords:
 * Необов'язковий бінарний знімок арени за MCCARTHY_BITS_FILE.
 * Формат little-endian: ASCII "MBITSv1" і байт 0x00, кількість
 * дескрипторів u64, точна кількість payload-бітів u64, ширина u64
 * для кожного дескриптора, далі неперервний MSB-first payload.
 * Невикористані молодші біти можуть бути лише в останньому байті. */
export_bitwords:
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    lea     env_bits_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .ebw_done
    mov     %rax, %r12
    mov     %r12, %rdi
    lea     env_bits_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .ebw_open_error
    mov     %rax, %r13

    /* Eight-byte magic including the terminating zero. */
    lea     magic_bits_file(%rip), %rdi
    mov     $1, %rsi
    mov     $8, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $8, %rax
    jne     .ebw_write_error

    /* Header: descriptor count and exact valid payload-bit count. */
    lea     bitword_count(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    lea     bitheap_bit_cursor(%rip), %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error

    /* Prefix-summed widths recover descriptor boundaries. */
    xor     %r14, %r14
.ebw_width_loop:
    cmp     bitword_count(%rip), %r14
    jae     .ebw_payload
    mov     %r14, %rax
    shl     $4, %rax
    lea     bitword_meta(%rip), %rdi
    add     %rax, %rdi
    mov     $8, %rsi
    mov     $1, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .ebw_write_error
    inc     %r14
    jmp     .ebw_width_loop

.ebw_payload:
    /* Only the final physical byte can contain low-order padding bits. */
    mov     bitheap_bit_cursor(%rip), %r15
    add     $7, %r15
    shr     $3, %r15
    lea     bitheap(%rip), %rdi
    mov     $1, %rsi
    mov     %r15, %rdx
    mov     %r13, %rcx
    call    fwrite
    cmp     %r15, %rax
    jne     .ebw_write_error

    mov     %r13, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .ebw_close_error
.ebw_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

.ebw_open_error:
    lea     msg_bits_file_open(%rip), %rdi
    jmp     fatal_condition
.ebw_write_error:
    mov     %r13, %rdi
    call    fclose
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition
.ebw_close_error:
    lea     msg_bits_file_write(%rip), %rdi
    jmp     fatal_condition


/* write_bytes(rdi=proper list of exact 8-bit BITS) -> rax=original list.
 * Raw machine-code output is separate from the MBITSv1 runtime snapshot.
 * Each BITS item contributes exactly one byte in MSB-first order.
 * Validate the complete list before opening the file.
 */
write_bytes:
    push    %rbx
    push    %rbp
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    sub     $8, %rsp
    mov     %rdi, %rbx
    mov     %rbx, %r14
.wb_validate:
    cmp     $NIL_SYM, %r14
    je      .wb_validated
    test    $3, %r14
    jnz     .wb_list_error
    mov     (%r14), %rdi
    mov     %rdi, %rax
    and     $3, %eax
    cmp     $2, %eax
    jne     .wb_type_error
    call    bitword_width
    test    %rax, %rax
    jz      .wb_type_error
    cmp     $8, %rax
    jne     .wb_width_error
    mov     8(%r14), %r14
    jmp     .wb_validate
.wb_validated:
    cmp     $NIL_SYM, %rbx
    je      .wb_return
    lea     env_code_file(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %rdi
    lea     code_file_mode(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .wb_open_error
    mov     %rax, %r12
    mov     %rbx, %r14
.wb_next_word:
    cmp     $NIL_SYM, %r14
    je      .wb_close
    mov     (%r14), %rdi
    call    bitword_bit_offset
    mov     %rax, %r13
    xor     %r15d, %r15d
    xor     %r10d, %r10d
.wb_bit_loop:
    cmp     $8, %r15d
    jae     .wb_write_byte
    mov     %r13, %rax
    add     %r15, %rax
    mov     %rax, %rdx
    and     $7, %edx
    mov     $7, %ecx
    sub     %edx, %ecx
    shr     $3, %rax
    lea     bitheap(%rip), %rdx
    movzbl  (%rdx,%rax,1), %eax
    shr     %cl, %eax
    and     $1, %eax
    shl     $1, %r10d
    or      %eax, %r10d
    inc     %r15d
    jmp     .wb_bit_loop
.wb_write_byte:
    movb    %r10b, (%rsp)
    mov     %rsp, %rdi
    mov     $1, %rsi
    mov     $1, %rdx
    mov     %r12, %rcx
    call    fwrite
    cmp     $1, %rax
    jne     .wb_write_error
    mov     8(%r14), %r14
    jmp     .wb_next_word
.wb_close:
    mov     %r12, %rdi
    call    fclose
    test    %eax, %eax
    jnz     .wb_close_error
.wb_return:
    mov     %rbx, %rax
    add     $8, %rsp
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbp
    pop     %rbx
    ret
.wb_open_error:
    lea     msg_codegen_bytes_open(%rip), %rdi
    jmp     fatal_condition
.wb_type_error:
    lea     msg_codegen_bytes_type(%rip), %rdi
    jmp     fatal_condition
.wb_width_error:
    lea     msg_codegen_bytes_width(%rip), %rdi
    jmp     fatal_condition
.wb_list_error:
    lea     msg_codegen_bytes_list(%rip), %rdi
    jmp     fatal_condition
.wb_write_error:
    mov     %r12, %rdi
    call    fclose
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition
.wb_close_error:
    lea     msg_codegen_bytes_write(%rip), %rdi
    jmp     fatal_condition

/* =================================================================
 * Top-level driver: read forms from `program`, evaluate each with
 * an accumulating global_env, print results. (DEFINE name expr)
 * is handled here, not inside eval -- it is nothing but the same
 * cons+pair mechanism LAMBDA application already uses internally,
 * exposed as an explicit top-level operation, not new magic.
 * ================================================================= */
    .text

main:
    push    %rbx
    mov     %rsp, stack_base(%rip)   /* top of push-down list for reclaim */
    mov     %rsi, %rbx           /* argv, saved before any other call clobbers rsi */
    mov     %rdi, argc_saved(%rip)  /* argc, saved to memory (keeps push-count/stack
                                        alignment simple -- an extra register push
                                        here would need a matching pad, this doesn't) */
    call    setup_pushdown_list      /* after argc/argv are saved: it clobbers rdi/rsi */

    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
    lea     strheap(%rip), %rax
    mov     %rax, strheap_ptr(%rip)
    movq    $0, symtab_count(%rip)

    movq    $0, bitheap_bit_cursor(%rip)
    movq    $0, bitword_count(%rip)
    call    load_bitwords

    lea     sym_NIL(%rip), %rdi
    call    intern                /* guarantees NIL_SYM == 1 */
    lea     sym_T(%rip), %rdi
    call    intern                /* guarantees T_SYM == 3 */
    lea     sym_QUOTE(%rip), %rdi
    call    intern
    lea     sym_ATOM(%rip), %rdi
    call    intern
    lea     sym_EQ(%rip), %rdi
    call    intern
    lea     sym_COND(%rip), %rdi
    call    intern
    lea     sym_CAR(%rip), %rdi
    call    intern
    lea     sym_CDR(%rip), %rdi
    call    intern
    lea     sym_CONS(%rip), %rdi
    call    intern
    lea     sym_LABEL(%rip), %rdi
    call    intern
    lea     sym_LAMBDA(%rip), %rdi
    call    intern
    lea     sym_DEFINE(%rip), %rdi
    call    intern
    lea     sym_ZEROP(%rip), %rdi
    call    intern
    lea     sym_TIMES(%rip), %rdi
    call    intern
    lea     sym_DIFFERENCE(%rip), %rdi
    call    intern
    lea     sym_PLUS(%rip), %rdi
    call    intern
    lea     sym_NULL(%rip), %rdi
    call    intern
    lea     sym_EQUAL(%rip), %rdi
    call    intern
    lea     sym_LIST(%rip), %rdi
    call    intern
    lea     sym_AND(%rip), %rdi
    call    intern
    lea     sym_OR(%rip), %rdi
    call    intern
    lea     sym_NOT(%rip), %rdi
    call    intern
    lea     sym_RPLACA(%rip), %rdi
    call    intern
    lea     sym_RPLACD(%rip), %rdi
    call    intern
    lea     sym_MINUS(%rip), %rdi
    call    intern
    lea     sym_ADD1(%rip), %rdi
    call    intern
    lea     sym_SUB1(%rip), %rdi
    call    intern
    lea     sym_MAX(%rip), %rdi
    call    intern
    lea     sym_MIN(%rip), %rdi
    call    intern
    lea     sym_RECIP(%rip), %rdi
    call    intern
    lea     sym_QUOTIENT(%rip), %rdi
    call    intern
    lea     sym_REMAINDER(%rip), %rdi
    call    intern
    lea     sym_DIVIDE(%rip), %rdi
    call    intern
    lea     sym_EXPT(%rip), %rdi
    call    intern
    lea     sym_LESSP(%rip), %rdi
    call    intern
    lea     sym_GREATERP(%rip), %rdi
    call    intern
    lea     sym_ONEP(%rip), %rdi
    call    intern
    lea     sym_MINUSP(%rip), %rdi
    call    intern
    lea     sym_NUMBERP(%rip), %rdi
    call    intern
    lea     sym_FIXP(%rip), %rdi
    call    intern
    lea     sym_FLOATP(%rip), %rdi
    call    intern
    lea     sym_LOGOR(%rip), %rdi
    call    intern
    lea     sym_LOGAND(%rip), %rdi
    call    intern
    lea     sym_LOGXOR(%rip), %rdi
    call    intern
    lea     sym_LEFTSHIFT(%rip), %rdi
    call    intern
    lea     sym_FUNCTION(%rip), %rdi
    call    intern
    lea     sym_FUNARG(%rip), %rdi
    call    intern
    lea     sym_PROG(%rip), %rdi
    call    intern
    lea     sym_GO(%rip), %rdi
    call    intern
    lea     sym_RETURN(%rip), %rdi
    call    intern
    lea     sym_SETQ(%rip), %rdi
    call    intern
    lea     sym_SET(%rip), %rdi
    call    intern
    lea     sym_GET(%rip), %rdi
    call    intern
    lea     sym_DEFLIST(%rip), %rdi
    call    intern
    lea     sym_REMPROP(%rip), %rdi
    call    intern
    lea     sym_FLAG(%rip), %rdi
    call    intern
    lea     sym_REMFLAG(%rip), %rdi
    call    intern
    lea     sym_ARRAY(%rip), %rdi
    call    intern
    lea     sym_ARRAYOBJ(%rip), %rdi
    call    intern
    lea     sym_WRITE_BYTES(%rip), %rdi
    call    intern

    movq    $NIL_SYM, global_env(%rip)

    /* Auto-load startup.lisp, silently, if it exists in the current
     * directory -- before anything else, so its DEFINEs are already
     * in global_env for both file mode and the REPL. fopen returning
     * NULL (no such file) is not an error here, just "no startup
     * library today" -- skip cleanly, same as any other run. */
    lea     fname_startup(%rip), %rdi
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      .no_startup
    mov     %rax, %r12
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)
    mov     %r12, %rdi
    call    fclose
    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
.no_startup:

    /* argc < 2 (no file argument) -> interactive REPL on stdin.
     * argc >= 2 -> load argv[1] and process it in one pass, as before. */
    cmpq    $2, argc_saved(%rip)
    jl      .repl_mode

    /* Load the program from the file named in argv[1]. */
    mov     8(%rbx), %rdi        /* argv[1] */
    lea     fmt_mode_r(%rip), %rsi
    call    fopen
    test    %rax, %rax
    jz      source_unreadable
    mov     %rax, %r12           /* FILE* */
    lea     filebuf(%rip), %rdi
    mov     $1, %rsi
    mov     $FILEBUF_SIZE-1, %rdx
    mov     %r12, %rcx
    call    fread
    cmp     $FILEBUF_SIZE-1, %rax
    jae     source_too_large         /* never silently truncate a program */                /* rax = bytes actually read */
    lea     filebuf(%rip), %rdi
    movb    $0, (%rdi,%rax,1)    /* null-terminate the loaded text */
    mov     %r12, %rdi
    call    fclose

    lea     filebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .main_done

.repl_mode:
    call    select_repl_surface
.repl_loop:
    cmpq    $0, repl_surface_ukr(%rip)
    jne     .repl_prompt_ukr
    lea     fmt_prompt(%rip), %rdi
    jmp     .repl_prompt_ready
.repl_prompt_ukr:
    lea     fmt_prompt_ukr(%rip), %rdi
.repl_prompt_ready:
    xor     %eax, %eax
    call    printf
    xor     %edi, %edi           /* fflush(NULL) -- flush all open streams, so the
                                     prompt appears before fgets blocks for input */
    call    fflush

    lea     linebuf(%rip), %rdi
    mov     $4096, %rsi
    mov     stdin(%rip), %rdx
    call    fgets
    test    %rax, %rax
    jz      .repl_eof            /* NULL = EOF (Ctrl-D) */

    lea     linebuf(%rip), %rax
    mov     %rax, input_ptr(%rip)
    call    process_buffer
    jmp     .repl_loop

.repl_eof:
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf

.main_done:
    call    export_bitwords
    lea     env_gc_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_bitword_stats
    mov     stderr(%rip), %rdi
    lea     fmt_gc_stats(%rip), %rsi
    mov     gc_cycles(%rip), %rdx
    mov     gc_last_reclaimed(%rip), %rcx
    mov     heap_ptr(%rip), %r8
    lea     heap(%rip), %rax
    sub     %rax, %r8
    shr     $4, %r8
    mov     $HEAP_CELLS, %r9
    xor     %eax, %eax
    call    fprintf
.main_bitword_stats:
#ifdef MCCARTHY_TEST_BITWORD_STATS
    lea     env_bitword_stats(%rip), %rdi
    call    getenv
    test    %rax, %rax
    jz      .main_exit
    mov     stderr(%rip), %rdi
    lea     fmt_bitword_stats(%rip), %rsi
    mov     bitword_count(%rip), %rdx
    mov     bitheap_bit_cursor(%rip), %rcx
    xor     %eax, %eax
    call    fprintf
#endif
.main_exit:
    pop     %rbx
    xor     %eax, %eax
    ret

/* process_buffer() -- reads and evaluates every top-level form from
 * the current input_ptr until a NUL byte, printing each result
 * (DEFINE prints nothing). Shared by both file mode and REPL mode,
 * so the two don't silently diverge in behavior. */
process_buffer:
    push    %rbx
    sub     $16, %rsp
.pb_loop:
    call    skip_ws
    mov     input_ptr(%rip), %rax
    movzbl   (%rax), %eax
    test    %al, %al
    jz      .pb_done

    call    read_sexpr
    mov     %rax, %rbx           /* the top-level form just read */

    /* is it (DEFINE name expr)? -- DEFINE is top-level-only. */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .pb_eval_plain
    mov     %rbx, %rdi
    call    car
    cmp     $DEFINE_SYM, %rax
    jne     .pb_try_array
.pb_is_define:

    /* DEFINE binds name to the RAW, unevaluated form -- not eval[expr].
     * eval only recognizes LABEL/LAMBDA as the head of a call, never
     * as a standalone value-producing expression; plain_call's assoc
     * needs to get the raw (LABEL name (LAMBDA ...)) form back so it
     * can reconstruct and re-eval the call correctly. This makes
     * DEFINE a function-definition form (like defun), not a general
     * evaluated-constant binding -- a scoping choice, not an oversight. */
    mov     %rbx, %rdi
    call    cadr                 /* name */
    mov     %rax, (%rsp)
    mov     %rbx, %rdi
    call    caddr                /* raw definition form, e.g. (LABEL ...) */
    mov     (%rsp), %rdi         /* name */
    mov     %rax, %rsi
    call    cons                 /* (name . raw-form) */
    mov     %rax, %rdi
    mov     global_env(%rip), %rsi
    call    cons                 /* ((name.value) . global_env) */
    mov     %rax, global_env(%rip)
    jmp     .pb_loop            /* DEFINE prints nothing; silent success */

.pb_try_array:
    /* is it (ARRAY specs)? -- ARRAY is top-level-only for the same
     * architectural reason as DEFINE (ст.27-28, "4.4 The Array
     * Feature"): it must mutate global_env directly, and a nested
     * eval call's local `a` parameter never observes a mid-flight
     * global_env mutation made deeper in the same call chain -- only
     * a fresh top-level eval (which re-reads global_env) would.
     * Prints nothing, matching DEFINE's own silent convention -- a
     * reconstruction-derived, noted choice (the manual doesn't state
     * a return value for array[...] itself), not a claimed
     * historical fact. */
    cmp     $ARRAY_SYM, %rax
    jne     .pb_eval_plain
    mov     %rbx, %rdi
    call    cadr                 /* specs list */
    mov     %rax, %rdi
    call    array_declare_all
    jmp     .pb_loop

.pb_eval_plain:
    mov     %rbx, %rdi
    mov     global_env(%rip), %rsi
    call    eval
    mov     %rax, %rdi
    call    print_sexpr
    lea     fmt_newline(%rip), %rdi
    xor     %eax, %eax
    call    printf
    jmp     .pb_loop

.pb_done:
    add     $16, %rsp
    pop     %rbx
    ret

    .section .rodata
sym_QUOTE:  .asciz "QUOTE"
sym_ATOM:   .asciz "ATOM"
sym_EQ:     .asciz "EQ"
sym_COND:   .asciz "COND"
sym_CAR:    .asciz "CAR"
sym_CDR:    .asciz "CDR"
sym_CONS:   .asciz "CONS"
sym_LABEL:  .asciz "LABEL"
sym_LAMBDA: .asciz "LAMBDA"
sym_DEFINE: .asciz "DEFINE"
sym_ZEROP:      .asciz "ZEROP"
sym_TIMES:      .asciz "TIMES"
sym_DIFFERENCE: .asciz "DIFFERENCE"
sym_PLUS:       .asciz "PLUS"
sym_NULL:       .asciz "NULL"
sym_EQUAL:      .asciz "EQUAL"
sym_LIST:       .asciz "LIST"
sym_AND:        .asciz "AND"
sym_OR:         .asciz "OR"
sym_NOT:        .asciz "NOT"
sym_RPLACA:     .asciz "RPLACA"
sym_RPLACD:     .asciz "RPLACD"
sym_MINUS:      .asciz "MINUS"
sym_ADD1:       .asciz "ADD1"
sym_SUB1:       .asciz "SUB1"
sym_MAX:        .asciz "MAX"
sym_MIN:        .asciz "MIN"
sym_RECIP:      .asciz "RECIP"
sym_QUOTIENT:   .asciz "QUOTIENT"
sym_REMAINDER:  .asciz "REMAINDER"
sym_DIVIDE:     .asciz "DIVIDE"
sym_EXPT:       .asciz "EXPT"
sym_LESSP:      .asciz "LESSP"
sym_GREATERP:   .asciz "GREATERP"
sym_ONEP:       .asciz "ONEP"
sym_MINUSP:     .asciz "MINUSP"
sym_NUMBERP:    .asciz "NUMBERP"
sym_FIXP:       .asciz "FIXP"
sym_FLOATP:     .asciz "FLOATP"
sym_LOGOR:      .asciz "LOGOR"
sym_LOGAND:     .asciz "LOGAND"
sym_LOGXOR:     .asciz "LOGXOR"
sym_LEFTSHIFT:  .asciz "LEFTSHIFT"
sym_FUNCTION:   .asciz "FUNCTION"
sym_FUNARG:     .asciz "FUNARG"
sym_PROG:       .asciz "PROG"
sym_GO:         .asciz "GO"
sym_RETURN:     .asciz "RETURN"
sym_SETQ:       .asciz "SETQ"
sym_SET:        .asciz "SET"
sym_GET:        .asciz "GET"
sym_DEFLIST:    .asciz "DEFLIST"
sym_REMPROP:    .asciz "REMPROP"
sym_FLAG:       .asciz "FLAG"
sym_REMFLAG:    .asciz "REMFLAG"
sym_ARRAY:      .asciz "ARRAY"
sym_ARRAYOBJ:   .asciz "ARRAYOBJ"
sym_WRITE_BYTES: .asciz "WRITE-BYTES"
sym_APPEND:     .asciz "APPEND"

/* Exact Ukrainian (укр) names from current SENS tables for every
 * McCarthy-core/startup symbol with an existing two-column projection.
 * The table is only a spelling adapter; evaluator identities stay LISP. */
lisp_MEMBER: .asciz "MEMBER"
lisp_REVERSE: .asciz "REVERSE"
lisp_SUBST: .asciz "SUBST"
lisp_LENGTH: .asciz "LENGTH"
lisp_MAPLIST: .asciz "MAPLIST"
lisp_SUBLIS: .asciz "SUBLIS"
lisp_PAIR: .asciz "PAIR"
lisp_SASSOC: .asciz "SASSOC"
lisp_SEARCH: .asciz "SEARCH"
ukr_nil: .asciz "ні"
ukr_t: .asciz "так"
ukr_quote: .asciz "як-є"
ukr_atom: .asciz "атом?"
ukr_cdr: .asciz "решта"
ukr_car: .asciz "перше"
ukr_eq: .asciz "тотожне?"
ukr_cond: .asciz "за-умовою"
ukr_cons: .asciz "сполучити"
ukr_lambda: .asciz "функція"
ukr_define: .asciz "визначити"
ukr_not: .asciz "хибне?"
ukr_null: .asciz "порожній?"
ukr_list: .asciz "список"
ukr_append: .asciz "приєднати"
ukr_difference: .asciz "відняти"
ukr_function: .asciz "функція-значення"
ukr_go: .asciz "перейти"
ukr_greaterp: .asciz "більше?"
ukr_label: .asciz "мітка"
ukr_lessp: .asciz "менше?"
ukr_member: .asciz "значення-у-списку?"
ukr_numberp: .asciz "число?"
ukr_plus: .asciz "додати"
ukr_prog: .asciz "програма"
ukr_quotient: .asciz "частка"
ukr_return: .asciz "повернути"
ukr_reverse: .asciz "зворот"
ukr_set: .asciz "встановити"
ukr_setq: .asciz "встановити-ім'я"
ukr_subst: .asciz "замінити"
ukr_times: .asciz "помножити"
ukr_zerop: .asciz "нуль?"
ukr_add1: .asciz "додати-1"
ukr_expt: .asciz "піднести-до-степеня"
ukr_length: .asciz "довжина"
ukr_maplist: .asciz "відобразити-залишки"
ukr_max: .asciz "найбільше"
ukr_min: .asciz "найменше"
ukr_recip: .asciz "обернене"
ukr_remainder: .asciz "остача"
ukr_sub1: .asciz "відняти-1"
ukr_sublis: .asciz "підставити-пари"
ukr_and: .asciz "та"
ukr_divide: .asciz "поділити"
ukr_equal: .asciz "однакові?"
ukr_get: .asciz "отримати-значення"
ukr_logand: .asciz "побітове-і"
ukr_logxor: .asciz "побітове-виключне-або"
ukr_minusp: .asciz "від'ємне?"
ukr_onep: .asciz "одиниця?"
ukr_or: .asciz "або"
ukr_pair: .asciz "пара"
ukr_rplaca: .asciz "замінити-перше-пари-на-місці!"
ukr_rplacd: .asciz "замінити-решту-пари-на-місці!"
ukr_fixp: .asciz "значення-є-машинним-цілим-числом?"
ukr_floatp: .asciz "значення-є-числом-із-рухомою-комою?"
ukr_leftshift: .asciz "цілочисловий-зсув-вліво"
ukr_logor: .asciz "логічне-побітове-або"
ukr_remprop: .asciz "вилучити-властивість-на-місці!"
ukr_sassoc: .asciz "пошук-асоціації"
ukr_search: .asciz "знайти-початковий-індекс-підпослідовності"
ukr_write_bytes: .asciz "записати-байти"
ukr_lisp_surface_pairs:
    .quad ukr_nil, sym_NIL
    .quad ukr_t, sym_T
    .quad ukr_quote, sym_QUOTE
    .quad ukr_atom, sym_ATOM
    .quad ukr_cdr, sym_CDR
    .quad ukr_car, sym_CAR
    .quad ukr_eq, sym_EQ
    .quad ukr_cond, sym_COND
    .quad ukr_cons, sym_CONS
    .quad ukr_lambda, sym_LAMBDA
    .quad ukr_define, sym_DEFINE
    .quad ukr_not, sym_NOT
    .quad ukr_null, sym_NULL
    .quad ukr_list, sym_LIST
    .quad ukr_append, sym_APPEND
    .quad ukr_difference, sym_DIFFERENCE
    .quad ukr_function, sym_FUNCTION
    .quad ukr_go, sym_GO
    .quad ukr_greaterp, sym_GREATERP
    .quad ukr_label, sym_LABEL
    .quad ukr_lessp, sym_LESSP
    .quad ukr_member, lisp_MEMBER
    .quad ukr_numberp, sym_NUMBERP
    .quad ukr_plus, sym_PLUS
    .quad ukr_prog, sym_PROG
    .quad ukr_quotient, sym_QUOTIENT
    .quad ukr_return, sym_RETURN
    .quad ukr_reverse, lisp_REVERSE
    .quad ukr_set, sym_SET
    .quad ukr_setq, sym_SETQ
    .quad ukr_subst, lisp_SUBST
    .quad ukr_times, sym_TIMES
    .quad ukr_zerop, sym_ZEROP
    .quad ukr_add1, sym_ADD1
    .quad ukr_expt, sym_EXPT
    .quad ukr_length, lisp_LENGTH
    .quad ukr_maplist, lisp_MAPLIST
    .quad ukr_max, sym_MAX
    .quad ukr_min, sym_MIN
    .quad ukr_recip, sym_RECIP
    .quad ukr_remainder, sym_REMAINDER
    .quad ukr_sub1, sym_SUB1
    .quad ukr_sublis, lisp_SUBLIS
    .quad ukr_and, sym_AND
    .quad ukr_divide, sym_DIVIDE
    .quad ukr_equal, sym_EQUAL
    .quad ukr_get, sym_GET
    .quad ukr_logand, sym_LOGAND
    .quad ukr_logxor, sym_LOGXOR
    .quad ukr_minusp, sym_MINUSP
    .quad ukr_onep, sym_ONEP
    .quad ukr_or, sym_OR
    .quad ukr_pair, lisp_PAIR
    .quad ukr_rplaca, sym_RPLACA
    .quad ukr_rplacd, sym_RPLACD
    .quad ukr_fixp, sym_FIXP
    .quad ukr_floatp, sym_FLOATP
    .quad ukr_leftshift, sym_LEFTSHIFT
    .quad ukr_logor, sym_LOGOR
    .quad ukr_remprop, sym_REMPROP
    .quad ukr_sassoc, lisp_SASSOC
    .quad ukr_search, lisp_SEARCH
    .quad ukr_write_bytes, sym_WRITE_BYTES
    .quad 0, 0

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
