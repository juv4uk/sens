/* mccarthy-eval.s -- McCarthy 1960 eval/apply, hand-translated to real
 * x86_64 (System V AMD64 ABI), синтаксис AT&T; збирання виконує TinyCC.
 *
 * Representation: 64-bit tagged word.
 *   bit0 == 1  -> immediate symbol/atom (payload = value >> 1)
 *   bit0 == 0  -> pointer to a 16-byte cons cell (car:8, cdr:8),
 *                 always 16-byte aligned so bit0 is naturally 0.
 *
 * The two original traces remain the executable compatibility baseline:
 *   Trace 1: eval[(CONS (QUOTE A) (QUOTE B)); NIL]          = (A . B)
 *   Trace 2: eval[((LAMBDA (X) (CONS X X)) (QUOTE A)); NIL] = (A . A)
 * Implemented forms: atom->assoc, QUOTE, ATOM, EQ, COND, CAR, CDR, CONS, LAMBDA.
 * ATOM, EQ and COND return the tagged values selected by the McCarthy evaluator.
 * LABEL and general function application remain outside this small verified step.
 */

#include "mccarthy-seed-symbols.inc"

    .section .rodata
fmt_result:
    .asciz "(%c . %c)\n"
fmt_heap_oom:
    .asciz "ПОМИЛКА: купу Маккарті вичерпано або її покажчик пошкоджено\n"
fmt_atom_test_failed:
    .asciz "ПОМИЛКА: порушено семантику ATOM (атом має давати T, cons — NIL)\n"
fmt_eq_test_failed:
    .asciz "ПОМИЛКА: порушено семантику EQ (очікувалося T або NIL)\n"
fmt_cond_test_failed:
    .asciz "ПОМИЛКА: порушено семантику COND (неправильний вибір гілки)\n"
fmt_cond_skip_failed:
    .asciz "ПОМИЛКА: COND не пропустив хибну першу умову\n"
fmt_cond_first_true_failed:
    .asciz "ПОМИЛКА: COND не вибрав першу істинну умову\n"
fmt_cond_no_match_failed:
    .asciz "ПОМИЛКА: COND неправильно обробив відсутність істинних умов\n"
fmt_cond_computed_true_failed:
    .asciz "ПОМИЛКА: COND неправильно обчислив істинну умову\n"
fmt_cond_computed_false_failed:
    .asciz "ПОМИЛКА: COND неправильно обчислив хибну умову\n"

    .section .data
    .align 16
seed_atom_true_a_quote_args:
    .quad SEED_A_SYM, SEED_NIL_SYM
seed_atom_true_a_quote:
    .quad SEED_QUOTE_SYM, seed_atom_true_a_quote_args
seed_atom_true_a_args:
    .quad seed_atom_true_a_quote, SEED_NIL_SYM
seed_atom_true_a_expr:
    .quad SEED_ATOM_SYM, seed_atom_true_a_args

seed_atom_true_nil_quote_args:
    .quad SEED_NIL_SYM, SEED_NIL_SYM
seed_atom_true_nil_quote:
    .quad SEED_QUOTE_SYM, seed_atom_true_nil_quote_args
seed_atom_true_nil_args:
    .quad seed_atom_true_nil_quote, SEED_NIL_SYM
seed_atom_true_nil_expr:
    .quad SEED_ATOM_SYM, seed_atom_true_nil_args

seed_atom_false_value:
    .quad SEED_A_SYM, SEED_B_SYM
seed_atom_false_quote_args:
    .quad seed_atom_false_value, SEED_NIL_SYM
seed_atom_false_quote:
    .quad SEED_QUOTE_SYM, seed_atom_false_quote_args
seed_atom_false_args:
    .quad seed_atom_false_quote, SEED_NIL_SYM
seed_atom_false_expr:
    .quad SEED_ATOM_SYM, seed_atom_false_args

/* Сталі форми (EQ (QUOTE A) (QUOTE A)) та (EQ (QUOTE A) (QUOTE B)). */
seed_eq_true_args_tail:
    .quad seed_atom_true_a_quote, SEED_NIL_SYM
seed_eq_true_args:
    .quad seed_atom_true_a_quote, seed_eq_true_args_tail
seed_eq_true_expr:
    .quad SEED_EQ_SYM, seed_eq_true_args

seed_eq_false_quote_b_args:
    .quad SEED_B_SYM, SEED_NIL_SYM
seed_eq_false_quote_b:
    .quad SEED_QUOTE_SYM, seed_eq_false_quote_b_args
seed_eq_false_args_tail:
    .quad seed_eq_false_quote_b, SEED_NIL_SYM
seed_eq_false_args:
    .quad seed_atom_true_a_quote, seed_eq_false_args_tail
seed_eq_false_expr:
    .quad SEED_EQ_SYM, seed_eq_false_args

/* EQ порівнює тотожність cons-покажчиків, а не структуру комірок. */
seed_eq_cons_shared_value:
    .quad SEED_A_SYM, SEED_NIL_SYM
seed_eq_cons_shared_quote_args:
    .quad seed_eq_cons_shared_value, SEED_NIL_SYM
seed_eq_cons_shared_quote:
    .quad SEED_QUOTE_SYM, seed_eq_cons_shared_quote_args
seed_eq_same_cons_args_tail:
    .quad seed_eq_cons_shared_quote, SEED_NIL_SYM
seed_eq_same_cons_args:
    .quad seed_eq_cons_shared_quote, seed_eq_same_cons_args_tail
seed_eq_same_cons_expr:
    .quad SEED_EQ_SYM, seed_eq_same_cons_args

seed_eq_cons_distinct_value_a:
    .quad SEED_A_SYM, SEED_NIL_SYM
seed_eq_cons_distinct_value_b:
    .quad SEED_A_SYM, SEED_NIL_SYM
seed_eq_cons_distinct_quote_a_args:
    .quad seed_eq_cons_distinct_value_a, SEED_NIL_SYM
seed_eq_cons_distinct_quote_a:
    .quad SEED_QUOTE_SYM, seed_eq_cons_distinct_quote_a_args
seed_eq_cons_distinct_quote_b_args:
    .quad seed_eq_cons_distinct_value_b, SEED_NIL_SYM
seed_eq_cons_distinct_quote_b:
    .quad SEED_QUOTE_SYM, seed_eq_cons_distinct_quote_b_args
seed_eq_distinct_cons_args_tail:
    .quad seed_eq_cons_distinct_quote_b, SEED_NIL_SYM
seed_eq_distinct_cons_args:
    .quad seed_eq_cons_distinct_quote_a, seed_eq_distinct_cons_args_tail
seed_eq_distinct_cons_expr:
    .quad SEED_EQ_SYM, seed_eq_distinct_cons_args

/* COND witnesses:
 * (COND ((QUOTE NIL) (QUOTE B)) ((QUOTE T) (QUOTE A))) => A
 * (COND ((QUOTE T) (QUOTE B)) ((QUOTE T) (QUOTE A)))   => B
 * (COND ((QUOTE NIL) (QUOTE B)))                        => NIL
 */
seed_cond_quote_nil_args:
    .quad SEED_NIL_SYM, SEED_NIL_SYM
seed_cond_quote_nil:
    .quad SEED_QUOTE_SYM, seed_cond_quote_nil_args
seed_cond_quote_t_args:
    .quad SEED_T_SYM, SEED_NIL_SYM
seed_cond_quote_t:
    .quad SEED_QUOTE_SYM, seed_cond_quote_t_args
seed_cond_quote_b_args:
    .quad SEED_B_SYM, SEED_NIL_SYM
seed_cond_quote_b:
    .quad SEED_QUOTE_SYM, seed_cond_quote_b_args

seed_cond_false_clause_tail:
    .quad seed_cond_quote_b, SEED_NIL_SYM
seed_cond_false_clause:
    .quad seed_cond_quote_nil, seed_cond_false_clause_tail
seed_cond_true_a_clause_tail:
    .quad seed_atom_true_a_quote, SEED_NIL_SYM
seed_cond_true_a_clause:
    .quad seed_cond_quote_t, seed_cond_true_a_clause_tail
seed_cond_true_b_clause_tail:
    .quad seed_cond_quote_b, SEED_NIL_SYM
seed_cond_true_b_clause:
    .quad seed_cond_quote_t, seed_cond_true_b_clause_tail

seed_cond_skip_clauses_tail:
    .quad seed_cond_true_a_clause, SEED_NIL_SYM
seed_cond_skip_clauses:
    .quad seed_cond_false_clause, seed_cond_skip_clauses_tail
seed_cond_skip_expr:
    .quad SEED_COND_SYM, seed_cond_skip_clauses

seed_cond_first_true_clauses_tail:
    .quad seed_cond_true_a_clause, SEED_NIL_SYM
seed_cond_first_true_clauses:
    .quad seed_cond_true_b_clause, seed_cond_first_true_clauses_tail
seed_cond_first_true_expr:
    .quad SEED_COND_SYM, seed_cond_first_true_clauses

seed_cond_no_match_clauses:
    .quad seed_cond_false_clause, SEED_NIL_SYM
seed_cond_no_match_expr:
    .quad SEED_COND_SYM, seed_cond_no_match_clauses

/* Додаткові свідки: умови COND мають обчислюватися evaluator. */
seed_cond_atom_pred_args:
    .quad seed_atom_true_a_quote, SEED_NIL_SYM
seed_cond_atom_pred:
    .quad SEED_ATOM_SYM, seed_cond_atom_pred_args

/* (COND ((ATOM (QUOTE A)) (QUOTE A)) ((QUOTE T) (QUOTE B))) => A */
seed_cond_computed_true_clause_tail:
    .quad seed_atom_true_a_quote, SEED_NIL_SYM
seed_cond_computed_true_clause:
    .quad seed_cond_atom_pred, seed_cond_computed_true_clause_tail
seed_cond_computed_true_clauses_tail:
    .quad seed_cond_true_b_clause, SEED_NIL_SYM
seed_cond_computed_true_clauses:
    .quad seed_cond_computed_true_clause, seed_cond_computed_true_clauses_tail
seed_cond_computed_true_expr:
    .quad SEED_COND_SYM, seed_cond_computed_true_clauses

/* (COND ((EQ (QUOTE A) (QUOTE B)) (QUOTE B)) ((ATOM (QUOTE A)) (QUOTE B))) => B */
seed_cond_computed_false_clause_tail:
    .quad seed_cond_quote_b, SEED_NIL_SYM
seed_cond_computed_false_clause:
    .quad seed_eq_false_expr, seed_cond_computed_false_clause_tail
seed_cond_computed_fallback_clause_tail:
    .quad seed_cond_quote_b, SEED_NIL_SYM
seed_cond_computed_fallback_clause:
    .quad seed_cond_atom_pred, seed_cond_computed_fallback_clause_tail
seed_cond_computed_false_clauses_tail:
    .quad seed_cond_computed_fallback_clause, SEED_NIL_SYM
seed_cond_computed_false_clauses:
    .quad seed_cond_computed_false_clause, seed_cond_computed_false_clauses_tail
seed_cond_computed_false_expr:
    .quad SEED_COND_SYM, seed_cond_computed_false_clauses

    .section .bss
    .align 16
heap:
    .skip 16 * 4096          /* 4096 cons cells, bump-allocated */
heap_end:
heap_ptr:
    .skip 8

    .text
    .globl main
    .globl cons
    .globl car
    .globl cdr
    .globl eval

/* ---- tagged symbol identities are in mccarthy-seed-symbols.inc ---- */

/* ---------------------------------------------------------------
 * cons(rdi=car_val, rsi=cdr_val) -> rax = tagged pointer
 * --------------------------------------------------------------- */
cons:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    mov     heap_ptr(%rip), %rax
    lea     heap(%rip), %rcx
    cmp     %rcx, %rax
    jb      .cons_oom
    test    $15, %rax
    jnz     .cons_oom
    lea     16(%rax), %rdx
    lea     heap_end(%rip), %rcx
    cmp     %rcx, %rdx
    ja      .cons_oom
    mov     %rdi, (%rax)
    mov     %rsi, 8(%rax)
    mov     %rdx, heap_ptr(%rip)
    ret

.cons_oom:
    sub     $8, %rsp
    lea     fmt_heap_oom(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $70, %edi
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    exit
    ud2

car:                            /* car(rdi=ptr) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    mov     (%rdi), %rax
    ret

cdr:                            /* cdr(rdi=ptr) -> rax */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    mov     8(%rdi), %rax
    ret

atomp:                          /* atomp(rdi=val) -> rax (1/0) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    mov     %rdi, %rax
    and     $1, %rax
    ret

eq_prim:                        /* eq_prim(rdi=a, rsi=b) -> rax (1/0) */
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    xor     %eax, %eax
    cmp     %rsi, %rdi
    sete    %al
    ret

/* ---------------------------------------------------------------
 * eval(rdi=e, rsi=a) -> rax -- the main dispatcher
 * --------------------------------------------------------------- */
eval:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    push    %r12
    push    %r13
    push    %r14
    sub     $16, %rsp
    mov     %rdi, %r12          /* e */
    mov     %rsi, %r13          /* a */

    mov     %r12, %rdi
    call    atomp
    test    %rax, %rax
    jz      .not_atom
    mov     %r12, %rdi
    mov     %r13, %rsi
    call    assoc
    jmp     .eval_done

.not_atom:
    mov     %r12, %rdi
    call    car
    mov     %rax, %r14          /* head = car[e] */
    mov     %r14, %rdi
    call    atomp
    test    %rax, %rax
    jz      .head_not_atom

    cmp     $SEED_QUOTE_SYM, %r14
    jne     .try_atom
    mov     %r12, %rdi
    call    cadr
    jmp     .eval_done

.try_atom:
    cmp     $SEED_ATOM_SYM, %r14
    jne     .try_eq
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    atomp
    test    %rax, %rax
    jz      .atom_false
    mov     $SEED_T_SYM, %rax
    jmp     .eval_done
.atom_false:
    mov     $SEED_NIL_SYM, %rax
    jmp     .eval_done

.try_eq:
    cmp     $SEED_EQ_SYM, %r14
    jne     .try_cond
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, (%rsp)
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     (%rsp), %rdi
    call    eq_prim
    test    %rax, %rax
    jz      .eq_false
    mov     $SEED_T_SYM, %rax
    jmp     .eval_done
.eq_false:
    mov     $SEED_NIL_SYM, %rax
    jmp     .eval_done

.try_cond:
    cmp     $SEED_COND_SYM, %r14
    jne     .try_car
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    evcon
    jmp     .eval_done

.try_car:
    cmp     $SEED_CAR_SYM, %r14
    jne     .try_cdr
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    car
    jmp     .eval_done

.try_cdr:
    cmp     $SEED_CDR_SYM, %r14
    jne     .try_cons
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    cdr
    jmp     .eval_done

.try_cons:
    cmp     $SEED_CONS_SYM, %r14
    jne     .eval_done          /* T-> plain-call fallback: neither trace needs it */
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, (%rsp)
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     (%rsp), %rdi
    call    cons
    jmp     .eval_done

.head_not_atom:
    mov     %r12, %rdi
    call    caar
    cmp     $SEED_LAMBDA_SYM, %rax
    jne     .eval_done          /* LABEL not exercised by either trace */

    mov     %r12, %rdi
    call    cdr                 /* raw argument expressions */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    evlis               /* evaluated args */
    mov     %rax, (%rsp)
    mov     %r12, %rdi
    call    cadar               /* parameter list */
    mov     %rax, %rdi
    mov     (%rsp), %rsi
    call    pair                /* new bindings */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    append               /* new environment */
    mov     %rax, 8(%rsp)
    mov     %r12, %rdi
    call    caddar               /* lambda body */
    mov     %rax, %rdi
    mov     8(%rsp), %rsi
    call    eval                 /* eval[body; new-env] */

.eval_done:
    add     $16, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    ret

/* evcon(rdi=clauses, rsi=environment) -> value.
 * Select the first clause whose test is not NIL; return NIL if none match.
 */
evcon:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    mov     %rsi, %r13
.evcon_loop:
    cmp     $SEED_NIL_SYM, %r12
    je      .evcon_no_match
    mov     %r12, %rdi
    call    caar
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $SEED_NIL_SYM, %rax
    jne     .evcon_match
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %r12
    jmp     .evcon_loop
.evcon_match:
    mov     %r12, %rdi
    call    cadar
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    jmp     .evcon_done
.evcon_no_match:
    mov     $SEED_NIL_SYM, %rax
.evcon_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

/* ---------------------------------------------------------------
 * print_sym(rdi=tagged symbol) -> al = ASCII char
 * --------------------------------------------------------------- */
print_sym:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    cmp     $SEED_A_SYM, %rdi
    je      .is_a
    cmp     $SEED_B_SYM, %rdi
    je      .is_b
    mov     $'?', %al
    ret
.is_a:
    mov     $'A', %al
    ret
.is_b:
    mov     $'B', %al
    ret

/* ---------------------------------------------------------------
 * print_pair(rdi=cons cell) -- prints "(car . cdr)\n" via printf
 * --------------------------------------------------------------- */
print_pair:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    push    %rbx
    sub     $16, %rsp
    mov     %rdi, %rbx
    mov     (%rbx), %rdi
    call    print_sym
    movzbl  %al, %edx
    mov     %edx, (%rsp)
    mov     8(%rbx), %rdi
    call    print_sym
    movzbl  %al, %ecx
    movzbl  (%rsp), %edx
    lea     fmt_result(%rip), %rdi
    mov     %edx, %esi
    mov     %ecx, %edx
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    add     $16, %rsp
    pop     %rbx
    ret

/* =================================================================
 * main -- build both traced expressions as real in-memory list
 * structure via cons, run them through eval, print the result.
 * ================================================================= */
#ifdef MCCARTHY_TEST_HEAP_LIMIT
main:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    push    %r12
    mov     $4097, %r12d
    lea     heap(%rip), %rax
    mov     %rax, heap_ptr(%rip)
.heap_limit_loop:
    mov     $SEED_A_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons
    dec     %r12d
    jne     .heap_limit_loop
    pop     %r12
    xor     %eax, %eax
    ret
#else
main:
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    mov     %rsp, %r11
    and     $15, %r11
    cmp     $8, %r11
    jne     .stack_alignment_failure
#endif
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    sub     $8, %rsp

    lea     heap(%rip), %rax    /* heap_ptr starts unset (.bss is zeroed) -- point it at heap */
    mov     %rax, heap_ptr(%rip)

    /* ---- Trace 1: e1 = (CONS (QUOTE A) (QUOTE B)) ---- */
    mov     $SEED_A_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (A) */
    mov     $SEED_QUOTE_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* qA = (QUOTE A) */
    mov     %rax, %r12           /* r12 = qA */

    mov     $SEED_B_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (B) */
    mov     $SEED_QUOTE_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* qB = (QUOTE B) */
    mov     %rax, %r13           /* r13 = qB */

    mov     %r13, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (qB) */
    mov     %r12, %rdi
    mov     %rax, %rsi
    call    cons                 /* (qA qB) */
    mov     $SEED_CONS_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* e1 = (CONS qA qB) */

    mov     %rax, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval                 /* result1 = eval[e1;NIL] */
    mov     %rax, %rdi
    call    print_pair           /* prints "(A . B)" */

    /* ---- Trace 2: e2 = ((LAMBDA (X) (CONS X X)) (QUOTE A)) ---- */
    mov     $SEED_X_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* params = (X) */
    mov     %rax, %r12

    mov     $SEED_X_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (X) */
    mov     $SEED_X_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* (X X) */
    mov     $SEED_CONS_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* body = (CONS X X) */
    mov     %rax, %r13

    mov     %r13, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (body) */
    mov     %r12, %rdi
    mov     %rax, %rsi
    call    cons                 /* (params body) */
    mov     $SEED_LAMBDA_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* lambda_expr = (LAMBDA params body) */
    mov     %rax, %r14

    mov     $SEED_A_SYM, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (A) */
    mov     $SEED_QUOTE_SYM, %rdi
    mov     %rax, %rsi
    call    cons                 /* arg1 = (QUOTE A) */

    mov     %rax, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    cons                 /* (arg1) */
    mov     %r14, %rdi
    mov     %rax, %rsi
    call    cons                 /* e2 = (lambda_expr arg1) */

    mov     %rax, %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval                 /* result2 = eval[e2;NIL] */
    mov     %rax, %rdi
    call    print_pair           /* prints "(A . A)" */

    /* Перевіряємо ATOM[A] = T, ATOM[NIL] = T, ATOM[cons] = NIL. */
    lea     seed_atom_true_a_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_T_SYM, %rax
    jne     .seed_atom_test_failed

    lea     seed_atom_true_nil_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_T_SYM, %rax
    jne     .seed_atom_test_failed

    lea     seed_atom_false_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_NIL_SYM, %rax
    jne     .seed_atom_test_failed

    /* EQ: тотожні атоми/cons -> T; різні атоми/cons -> NIL. */
    lea     seed_eq_true_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_T_SYM, %rax
    jne     .seed_eq_test_failed

    lea     seed_eq_false_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_NIL_SYM, %rax
    jne     .seed_eq_test_failed

    lea     seed_eq_same_cons_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_T_SYM, %rax
    jne     .seed_eq_test_failed

    lea     seed_eq_distinct_cons_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_NIL_SYM, %rax
    jne     .seed_eq_test_failed

    /* COND: skip false clauses, choose the first true clause, return NIL on no match. */
    lea     seed_cond_skip_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_A_SYM, %rax
    jne     .seed_cond_skip_failed

    lea     seed_cond_first_true_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_B_SYM, %rax
    jne     .seed_cond_first_true_failed

    lea     seed_cond_no_match_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_NIL_SYM, %rax
    jne     .seed_cond_no_match_failed

    /* Обчислені умови: ATOM повертає T; EQ для A та B повертає NIL. */
    lea     seed_cond_computed_true_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_A_SYM, %rax
    jne     .seed_cond_computed_true_failed

    lea     seed_cond_computed_false_expr(%rip), %rdi
    mov     $SEED_NIL_SYM, %rsi
    call    eval
    cmp     $SEED_B_SYM, %rax
    jne     .seed_cond_computed_false_failed

    xor     %eax, %eax
    jmp     .seed_main_done

.seed_atom_test_failed:
    lea     fmt_atom_test_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $71, %eax
    jmp     .seed_main_done

.seed_eq_test_failed:
    lea     fmt_eq_test_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $72, %eax
    jmp     .seed_main_done

.seed_cond_skip_failed:
    lea     fmt_cond_skip_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $73, %eax
    jmp     .seed_main_done

.seed_cond_first_true_failed:
    lea     fmt_cond_first_true_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $74, %eax
    jmp     .seed_main_done

.seed_cond_no_match_failed:
    lea     fmt_cond_no_match_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $75, %eax
    jmp     .seed_main_done

.seed_cond_computed_true_failed:
    lea     fmt_cond_computed_true_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $76, %eax
    jmp     .seed_main_done

.seed_cond_computed_false_failed:
    lea     fmt_cond_computed_false_failed(%rip), %rdi
    xor     %eax, %eax
#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
    test    $15, %rsp
    jnz     .stack_alignment_failure
#endif
    call    printf
    mov     $77, %eax
    jmp     .seed_main_done

.seed_main_done:
    add     $8, %rsp
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret
#endif

#ifdef MCCARTHY_TEST_STACK_ALIGNMENT
.stack_alignment_failure:
    ud2
#endif

    .section .note.GNU-stack,"",@progbits
