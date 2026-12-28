/* Спільні операції над Lisp-списками для автономного насіння та повного ядра.
 * ABI: System V AMD64. Cons-комірка: car за зміщенням 0, cdr за зміщенням 8.
 * NIL_SYM є 1 в обох представленнях значень.
 */
#include "mccarthy-symbols.inc"

    .text
    .globl assoc
    .globl pair
    .globl append
    .globl evlis
    .globl caar
    .globl cadr
    .globl caddr
    .globl cddr
    .globl cadar
    .globl caddar

assoc:                          /* assoc(rdi=sym, rsi=alist) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
.Lassoc_loop:
    cmp     $NIL_SYM, %rsi
    je      .Lassoc_nil
    mov     (%rsi), %rdx
    mov     (%rdx), %rcx
    cmp     %rcx, %rdi
    je      .Lassoc_found
    mov     8(%rsi), %rsi
    jmp     .Lassoc_loop
.Lassoc_found:
    mov     8(%rdx), %rax
    ret
.Lassoc_nil:
    mov     $NIL_SYM, %rax
    ret

pair:                           /* pair(rdi=x, rsi=y) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    push    %r12
    push    %r13
    push    %rbx
    sub     $16, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $EMPTY_LIST_VALUE, %r12
    je      .Lpair_nil
    cmp     $NIL_SYM, %r12
    je      .Lpair_nil
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, %rbx
    mov     %r13, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rbx, %rdi
    mov     %rax, %rsi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cons
    mov     %rax, (%rsp)
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %r12
    mov     %r13, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %r13
    mov     %r12, %rdi
    mov     %r13, %rsi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    pair
    mov     %rax, %rsi
    mov     (%rsp), %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cons
    jmp     .Lpair_done
.Lpair_nil:
    mov     $NIL_SYM, %rax
.Lpair_done:
    add     $16, %rsp
    pop     %rbx
    pop     %r13
    pop     %r12
    ret

append:                         /* append(rdi=l1, rsi=l2) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    push    %r12
    push    %r13
    sub     $24, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $NIL_SYM, %r12
    je      .Lappend_base
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, (%rsp)
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    append
    mov     %rax, %rsi
    mov     (%rsp), %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cons
    jmp     .Lappend_done
.Lappend_base:
    mov     %r13, %rax
.Lappend_done:
    add     $24, %rsp
    pop     %r13
    pop     %r12
    ret

evlis:                          /* evlis(rdi=m, rsi=a) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    push    %r12
    push    %r13
    sub     $24, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
    cmp     $NIL_SYM, %r12
    je      .Levlis_base
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, %rdi
    mov     %r13, %rsi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    eval
    mov     %rax, (%rsp)
    mov     %r12, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    evlis
    mov     %rax, %rsi
    mov     (%rsp), %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cons
    jmp     .Levlis_done
.Levlis_base:
    mov     $NIL_SYM, %rax
.Levlis_done:
    add     $24, %rsp
    pop     %r13
    pop     %r12
    ret


/* Композиції car/cdr — спільний чистий шар доступу до cons-комірок.
 * car/cdr лишаються у власних runtime: їхня перевірка тегів різна.
 * Ці функції однакові для обох layout: car@0, cdr@8, NIL=1.
 */
cadr:                           /* car(cdr(rdi)) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     car

caddr:                          /* car(cdr(cdr(rdi))) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     car

cddr:                           /* cdr(cdr(rdi)) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     cdr

caar:                           /* car(car(rdi)) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     car

cadar:                          /* car(cdr(car(rdi))) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     car

caddar:                         /* car(cdr(cdr(car(rdi)))) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .Llist_stack_alignment_failure
#endif
    sub     $8, %rsp
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    car
    mov     %rax, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .Llist_stack_alignment_failure
#endif
    call    cdr
    mov     %rax, %rdi
    add     $8, %rsp
    jmp     car


#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
.Llist_stack_alignment_failure:
    ud2
#endif

#ifndef _WIN32
    .section .note.GNU-stack,"",@progbits
#endif
