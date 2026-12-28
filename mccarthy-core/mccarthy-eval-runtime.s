/* mccarthy-eval-runtime.s
 * Повний обчислювач, винесений в окремий машинний модуль.
 * ABI зовнішньої точки входу: eval(rdi=вираз, rsi=оточення) -> rax=значення.
 */
#include "mccarthy-symbols.inc"

    .section .rodata
.Lme_fmt_condition_unbound:
    .asciz "CONDITION kind=UNBOUND name=%s\n"

    .text
    .globl eval

/* Служби ядра, які використовує обчислювач:
 * спільний стан даних ядра: symtab (таблиця адрес імен символів, тільки читання).
 * array_linear_index, array_nth_node, atomp, caar, cadar, caddar,
 * caddr, cadr, car, cdr, cons, deflist_prim, dim_width,
 * division_by_zero, eq_prim, equal_prim, fixnump, flag_prim,
 * get_prim, getfix, integer_overflow, mkfix, negative_exponent,
 * prog_feature, remflag_prim, remprop_prim, stack_exhausted,
 * stack_limit; повідомлення друкуються через fprintf(stderr, ...).
 */
/* evcon[c;a] = [eval[caar[c];a] -> eval[cadar[c];a]; T -> evcon[cdr[c];a]]
 * Deviation from the 1960 paper, noted honestly: if no clause matches
 * (c reaches NIL), McCarthy leaves this undefined; we return NIL as a
 * safe fallback rather than leaving it truly undefined (a documented
 * simplification, not a silently different semantics). */
.Lme_evcon:
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12          /* c */
    mov     %rsi, %r13          /* a */
    cmp     $NIL_SYM, %r12
    je      .Lme_evcon_nomatch
    mov     %r12, %rdi
    call    caar
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    je      .Lme_evcon_next
    mov     %r12, %rdi
    call    cadar
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    jmp     .Lme_evcon_done
.Lme_evcon_next:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call .Lme_evcon
    jmp     .Lme_evcon_done
.Lme_evcon_nomatch:
    mov     $NIL_SYM, %rax
.Lme_evcon_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

/* appq[m] = [null[m] -> NIL; T -> cons[list[QUOTE;car[m]]; appq[cdr[m]]]]
 * Exactly the 1960 paper's own appq, used by apply -- see
 * mccarthy-1960-eval-apply-primary-source-2026-08-28.md. Needed here
 * for the same reason it exists in the original: plain_call's evlis
 * already evaluated these values once; feeding them back into eval
 * unquoted would evaluate them a SECOND time as if they were code
 * (e.g. the realized list (A) would be evaluated as "call A with no
 * args", not treated as the data value (A)). Found this the hard way,
 * via a real segfault, not by remembering the paper. */
.Lme_appq:
    push    %r12
    push    %r13
    sub     $8, %rsp
    mov     %rdi, %r12
    cmp     $NIL_SYM, %r12
    je      .Lme_appq_nil
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    mov     $NIL_SYM, %rsi
    call    cons                /* (car[m]) */
    mov     $QUOTE_SYM, %rdi
    mov     %rax, %rsi
    call    cons                /* (QUOTE car[m]) */
    mov     %rax, %r13
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    call .Lme_appq
    mov     %rax, %rsi
    mov     %r13, %rdi
    call    cons
    jmp     .Lme_appq_done
.Lme_appq_nil:
    mov     $NIL_SYM, %rax
.Lme_appq_done:
    add     $8, %rsp
    pop     %r13
    pop     %r12
    ret

/* =================================================================
 * eval(rdi=e, rsi=a) -> rax -- now complete: QUOTE/ATOM/EQ/COND/CAR/
 * CDR/CONS/LABEL/LAMBDA/plain-call, matching the 1960 paper in full.
 * ================================================================= */
eval:
    /* push-down list guard: вичерпаний стек — названа умова, не segfault */
    lea     -40(%rsp), %rax
    cmp     stack_limit(%rip), %rax
    jb      stack_exhausted
    push    %rbx
    push    %r12
    push    %r13
    push    %r14
    push    %r15
    mov     %rdi, %r12
    mov     %rsi, %r13

    /* Explicit () is an immediate value distinct from the NIL symbol. */
    cmp     $EMPTY_LIST_VALUE, %r12
    jne     .Lme_not_empty_list
    mov     $EMPTY_LIST_VALUE, %rax
    jmp     .Lme_eval_done
.Lme_not_empty_list:
    test    $3, %r12
    jz      .Lme_not_atom
    /* T self-evaluates, matching how NIL already, implicitly,
     * self-evaluates via assoc's not-found fallback. Without this,
     * T never appears as a value -- every COND T-clause silently
     * fails, and every "truthy" comparison silently reads as false. */
    cmp     $T_SYM, %r12
    jne     .Lme_not_t
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_not_t:
    /* fixnums self-evaluate too, same reasoning as T above -- a
     * literal number is never meant to be looked up in the
     * environment, it already IS its own value. */
    mov     %r12, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .Lme_not_fixnum
    mov     %r12, %rax
    jmp     .Lme_eval_done
.Lme_not_fixnum:
    mov     %r12, %rdi
    call    dim_width
    test    %rax, %rax
    jnz     .Lme_dim_self
    mov     %r12, %rdi
    mov     %r13, %rsi
    call assoc
    jmp     .Lme_eval_done
.Lme_dim_self:
    mov     %r12, %rax
    jmp     .Lme_eval_done

.Lme_not_atom:
    mov     (%r12), %r14
    test    $3, %r14
    jz      .Lme_head_not_atom

    cmp     $QUOTE_SYM, %r14
    jne     .Lme_try_function
    mov     %r12, %rdi
    call    cadr
    jmp     .Lme_eval_done

.Lme_try_function:
    /* eq[car[form];FUNCTION] -> list[FUNARG;cadr[form];a]
     * (Appendix B, LISP 1.5 Manual 1962, ст.71 -- real, source-
     * confirmed formula, verified by direct page-image read, not
     * OCR). FUNCTION wraps its argument together with the CURRENT
     * environment a into a 3-list (FUNARG fn a) -- this triple IS
     * this kernel's "function value" representation. Its own
     * argument, cadr[form], is used unevaluated on purpose, matching
     * the real formula exactly (fn is typically a raw (LAMBDA ...)
     * or (LABEL name (LAMBDA ...)) expression, not a value). */
    cmp     $FUNCTION_SYM, %r14
    jne     .Lme_try_prog
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %r15
    mov     %r13, %rdi
    mov     $NIL_SYM, %rsi
    call    cons
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    mov     %rax, %rsi
    mov     $FUNARG_SYM, %rdi
    call    cons
    jmp     .Lme_eval_done

.Lme_try_prog:
    /* eq[car[form];PROG] -> prog[cdr[form];a] (Appendix B, ст.71,
     * and the canonical worked example in the main body, "V. THE
     * PROGRAM FEATURE", ст.29-30 -- both verified by direct
     * page-image read). PROG/GO/RETURN/SETQ/SET are all handled
     * inside prog_feature itself, not as general eval special forms
     * -- the manual is explicit these are "peculiar to prog", never
     * meaningful outside one. */
    cmp     $PROG_SYM, %r14
    jne     .Lme_try_atom
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    prog_feature
    jmp     .Lme_eval_done

.Lme_try_atom:
    cmp     $ATOM_SYM, %r14
    jne     .Lme_try_eq
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    test    $3, %rax
    jz      .Lme_atom_false
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_atom_false:
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_eq:
    cmp     $EQ_SYM, %r14
    jne     .Lme_try_cond
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    eq_prim
    test    %rax, %rax
    jz      .Lme_eq_false
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_eq_false:
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_cond:
    cmp     $COND_SYM, %r14
    jne     .Lme_try_car
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call .Lme_evcon
    jmp     .Lme_eval_done

.Lme_try_car:
    cmp     $CAR_SYM, %r14
    jne     .Lme_try_cdr
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    car
    jmp     .Lme_eval_done

.Lme_try_cdr:
    cmp     $CDR_SYM, %r14
    jne     .Lme_try_cons
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    cdr
    jmp     .Lme_eval_done

.Lme_try_cons:
    cmp     $CONS_SYM, %r14
    jne     .Lme_try_zerop
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    jmp     .Lme_eval_done

/* Arithmetic, added 2026-08-28 -- not in McCarthy 1960's own seven,
 * bolted on exactly the way every real Lisp bolts on numbers: as
 * ordinary extra dispatch branches over a new fixnum tag, nothing
 * about QUOTE/CAR/CDR/CONS/ATOM/EQ/COND/LABEL/LAMBDA changed. */
.Lme_try_zerop:
    cmp     $ZEROP_SYM, %r14
    jne     .Lme_try_times
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    test    %rax, %rax
    jz      .Lme_zerop_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_zerop_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

/* times[x1;...;xn] -- LISP 1.5 Programmer's Manual (1962), SS4.2 p.32:
 * "is a function of any number of arguments, whose value is the
 * product (with correct sign) of its arguments." Real n-ary fold, not
 * the earlier hard-coded 2-argument version -- source-faithful now,
 * not a documented narrowing (issue #27). evlis evaluates every
 * argument first (matches evlis[cdr[e];a] used by every other
 * multi-arg form in this evaluator); the fold itself needs no
 * environment lookups, so a plain loop over already-evaluated fixnums
 * is enough. n=2 reduces to exactly the previous fixed-arity behavior. */
.Lme_try_times:
    cmp     $TIMES_SYM, %r14
    jne     .Lme_try_difference
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    mov     $1, %r15
.Lme_times_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_times_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    imul    %rax, %r15
    jo      integer_overflow
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_times_loop
.Lme_times_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_difference:
    cmp     $DIFFERENCE_SYM, %r14
    jne     .Lme_try_plus
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %r15, %rdi
    sub     %rax, %rdi
    jo      integer_overflow
    call    mkfix
    jmp     .Lme_eval_done

/* plus[x1;...;xn] -- LISP 1.5 Programmer's Manual (1962), SS4.2 p.31:
 * "is a function of any number of arguments whose value is the
 * algebraic sum of the arguments." Same n-ary fold as times above,
 * source-faithful now (issue #27); n=2 reduces to the previous
 * fixed-arity behavior exactly. */
.Lme_try_plus:
    cmp     $PLUS_SYM, %r14
    jne     .Lme_try_null
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    xor     %r15, %r15
.Lme_plus_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_plus_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    add     %rax, %r15
    jo      integer_overflow
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_plus_loop
.Lme_plus_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

/* --- LISP 1.5 Appendix A primitives (issue #7 Phase 2), "стосується
 * заліза" -- real x86-64 instructions, not LABEL/LAMBDA library code.
 * Exact page citations: tests/historical-facility-extensions/PROVENANCE.md */

.Lme_try_null:
    cmp     $NULL_SYM, %r14
    jne     .Lme_try_equal
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    je      .Lme_null_true
    cmp     $EMPTY_LIST_VALUE, %rax
    je      .Lme_null_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_null_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_equal:
    cmp     $EQUAL_SYM, %r14
    jne     .Lme_try_list
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    equal_prim
    test    %rax, %rax
    jz      .Lme_equal_call_false
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_equal_call_false:
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

/* list[x1;...;xn] -- evlis already builds exactly this list. */
.Lme_try_list:
    cmp     $LIST_SYM, %r14
    jne     .Lme_try_and
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    jmp     .Lme_eval_done

/* and[x1;...;xn] -- FSUBR, short-circuit (not evlis: must stop at the
 * first false without evaluating the rest). Value is T or NIL, per
 * the Manual's own wording ("the value of and is false or true
 * respectively"), not the last evaluated value. */
.Lme_try_and:
    cmp     $AND_SYM, %r14
    jne     .Lme_try_or
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rbx
.Lme_and_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_and_true
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    je      .Lme_and_false
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_and_loop
.Lme_and_true:
    mov     $T_SYM, %rax
    jmp     .Lme_and_done
.Lme_and_false:
    mov     $NIL_SYM, %rax
.Lme_and_done:
    jmp     .Lme_eval_done

.Lme_try_or:
    cmp     $OR_SYM, %r14
    jne     .Lme_try_not
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rbx
.Lme_or_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_or_false
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    jne     .Lme_or_true
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_or_loop
.Lme_or_true:
    mov     $T_SYM, %rax
    jmp     .Lme_or_done
.Lme_or_false:
    mov     $NIL_SYM, %rax
.Lme_or_done:
    jmp     .Lme_eval_done

.Lme_try_not:
    cmp     $NOT_SYM, %r14
    jne     .Lme_try_rplaca
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    cmp     $NIL_SYM, %rax
    je      .Lme_not_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_not_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

/* rplaca[x;y] / rplacd[x;y] -- pseudo-functions, destructive. Guarded
 * the same way car/cdr already guard: a non-pointer (bit0==1) is left
 * untouched rather than dereferenced, same fallback philosophy as the
 * rest of this kernel. Value is x (the modified pair), conventional. */
.Lme_try_rplaca:
    cmp     $RPLACA_SYM, %r14
    jne     .Lme_try_rplacd
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rbx
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .Lme_rplaca_done
    mov     %rsi, (%rbx)
.Lme_rplaca_done:
    mov     %rbx, %rax
    jmp     .Lme_eval_done

.Lme_try_rplacd:
    cmp     $RPLACD_SYM, %r14
    jne     .Lme_try_get
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rbx
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    jnz     .Lme_rplacd_done
    mov     %rsi, 8(%rbx)
.Lme_rplacd_done:
    mov     %rbx, %rax
    jmp     .Lme_eval_done

.Lme_try_get:
    /* get[x;y] (Appendix B ст.58-59) -- ordinary primitive, both
     * args evaluated. x must evaluate to a symbol. */
    cmp     $GET_SYM, %r14
    jne     .Lme_try_deflist
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    get_prim
    jmp     .Lme_eval_done

.Lme_try_deflist:
    cmp     $DEFLIST_SYM, %r14
    jne     .Lme_try_remprop
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    deflist_prim
    jmp     .Lme_eval_done

.Lme_try_remprop:
    cmp     $REMPROP_SYM, %r14
    jne     .Lme_try_flag
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    remprop_prim
    jmp     .Lme_eval_done

.Lme_try_flag:
    cmp     $FLAG_SYM, %r14
    jne     .Lme_try_remflag
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    flag_prim
    jmp     .Lme_eval_done

.Lme_try_remflag:
    cmp     $REMFLAG_SYM, %r14
    jne     .Lme_try_minus
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    remflag_prim
    jmp     .Lme_eval_done

.Lme_try_minus:
    cmp     $MINUS_SYM, %r14
    jne     .Lme_try_add1
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    neg     %rax
    jo      integer_overflow
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_add1:
    cmp     $ADD1_SYM, %r14
    jne     .Lme_try_sub1
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    inc     %rax
    jo      integer_overflow
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_sub1:
    cmp     $SUB1_SYM, %r14
    jne     .Lme_try_max
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    dec     %rax
    jo      integer_overflow
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

/* max/min[x1;...;xn] -- no neutral identity element is defined for
 * these (unlike plus/times), so the first evaluated argument initializes
 * the fold; an empty argument list is undefined by the Manual and
 * degrades harmlessly here rather than crashing. */
.Lme_try_max:
    cmp     $MAX_SYM, %r14
    jne     .Lme_try_min
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
.Lme_max_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_max_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    cmp     %r15, %rax
    cmovg   %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_max_loop
.Lme_max_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_min:
    cmp     $MIN_SYM, %r14
    jne     .Lme_try_recip
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
.Lme_min_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_min_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    cmp     %r15, %rax
    cmovl   %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_min_loop
.Lme_min_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

/* recip[x] = quotient[1;x] -- exactly the Manual's own formula; for a
 * fixnum-only kernel this already gives 0 for |x|>1 by construction
 * ("the reciprocal of any fixed point number is defined as zero"). */
.Lme_try_recip:
    cmp     $RECIP_SYM, %r14
    jne     .Lme_try_quotient
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     $1, %rax
    test    %rcx, %rcx
    jz      division_by_zero
    cqto
    idiv    %rcx
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_quotient:
    cmp     $QUOTIENT_SYM, %r14
    jne     .Lme_try_remainder
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     %r15, %rax
    test    %rcx, %rcx
    jz      division_by_zero
    cqto
    idiv    %rcx
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_remainder:
    cmp     $REMAINDER_SYM, %r14
    jne     .Lme_try_divide
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     %r15, %rax
    test    %rcx, %rcx
    jz      division_by_zero
    cqto
    idiv    %rcx
    mov     %rdx, %rdi
    call    mkfix
    jmp     .Lme_eval_done

/* divide[x;y] = cons[quotient[x;y];remainder[x;y]] -- exact Manual
 * formula, one idiv gives both halves directly. */
.Lme_try_divide:
    cmp     $DIVIDE_SYM, %r14
    jne     .Lme_try_expt
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     %r15, %rax
    test    %rcx, %rcx
    jz      division_by_zero
    cqto
    idiv    %rcx
    mov     %rdx, %rbx
    mov     %rax, %r15
    mov     %r15, %rdi
    call    mkfix
    mov     %rax, %r15
    mov     %rbx, %rdi
    call    mkfix
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    jmp     .Lme_eval_done

/* expt[x;y] = x^y for nonnegative y; fixed-width overflow is explicit. */
.Lme_try_expt:
    cmp     $EXPT_SYM, %r14
    jne     .Lme_try_lessp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     %r15, %rdx
    test    %rcx, %rcx
    js      negative_exponent
    jz      .Lme_expt_result_one
    cmp     $1, %rdx
    je      .Lme_expt_result_one
    cmp     $-1, %rdx
    je      .Lme_expt_result_minus_one
    test    %rdx, %rdx
    jz      .Lme_expt_result_zero
    mov     $1, %rax
.Lme_expt_loop:
    test    %rcx, %rcx
    jz      .Lme_expt_done
    imul    %rdx, %rax
    jo      integer_overflow
    dec     %rcx
    jmp     .Lme_expt_loop
.Lme_expt_done:
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done
.Lme_expt_result_one:
    mov     $1, %rdi
    call    mkfix
    jmp     .Lme_eval_done
.Lme_expt_result_minus_one:
    test    $1, %rcx
    jz      .Lme_expt_result_one
    mov     $-1, %rdi
    call    mkfix
    jmp     .Lme_eval_done
.Lme_expt_result_zero:
    xor     %edi, %edi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_lessp:
    cmp     $LESSP_SYM, %r14
    jne     .Lme_try_greaterp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %r15, %rcx
    cmp     %rax, %rcx
    jl      .Lme_lessp_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_lessp_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_greaterp:
    cmp     $GREATERP_SYM, %r14
    jne     .Lme_try_onep
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %r15, %rcx
    cmp     %rax, %rcx
    jg      .Lme_greaterp_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_greaterp_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_onep:
    cmp     $ONEP_SYM, %r14
    jne     .Lme_try_minusp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    cmp     $1, %rax
    je      .Lme_onep_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_onep_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_minusp:
    cmp     $MINUSP_SYM, %r14
    jne     .Lme_try_numberp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    test    %rax, %rax
    js      .Lme_minusp_true
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_minusp_true:
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_numberp:
    cmp     $NUMBERP_SYM, %r14
    jne     .Lme_try_fixp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .Lme_numberp_false
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_numberp_false:
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

/* fixp[x] -- this kernel is fixnum-only, so fixp and numberp coincide
 * exactly (there is no separate floating-point type to distinguish
 * them from, per floatp below). */
.Lme_try_fixp:
    cmp     $FIXP_SYM, %r14
    jne     .Lme_try_floatp
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    fixnump
    test    %rax, %rax
    jz      .Lme_fixp_false
    mov     $T_SYM, %rax
    jmp     .Lme_eval_done
.Lme_fixp_false:
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

/* floatp[x] -- always NIL: this kernel implements no floating-point
 * type at all (an honest, real boundary, not a silent omission; see
 * README.md/ZEROP's own fixed-point-only narrowing for the same
 * reasoning). The argument is still evaluated for consistency with
 * every other predicate here, even though the answer never depends
 * on it. */
.Lme_try_floatp:
    cmp     $FLOATP_SYM, %r14
    jne     .Lme_try_logor
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done

.Lme_try_logor:
    cmp     $LOGOR_SYM, %r14
    jne     .Lme_try_logand
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    xor     %r15, %r15
.Lme_logor_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_logor_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    or      %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_logor_loop
.Lme_logor_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_logand:
    cmp     $LOGAND_SYM, %r14
    jne     .Lme_try_logxor
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    mov     $-1, %r15
.Lme_logand_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_logand_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    and     %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_logand_loop
.Lme_logand_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_logxor:
    cmp     $LOGXOR_SYM, %r14
    jne     .Lme_try_leftshift
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rbx
    xor     %r15, %r15
.Lme_logxor_loop:
    cmp     $NIL_SYM, %rbx
    je      .Lme_logxor_done
    mov     %rbx, %rdi
    call    car
    mov     %rax, %rdi
    call    getfix
    xor     %rax, %r15
    mov     %rbx, %rdi
    call    cdr
    mov     %rax, %rbx
    jmp     .Lme_logxor_loop
.Lme_logxor_done:
    mov     %r15, %rdi
    call    mkfix
    jmp     .Lme_eval_done

/* leftshift[x;n] = x * 2^n; negative n shifts right.
 * Do not inherit x86's modulo-64 count masking. */
.Lme_try_leftshift:
    cmp     $LEFTSHIFT_SYM, %r14
    jne     .Lme_try_write_bytes
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %r15
    mov     %r12, %rdi
    call    caddr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    getfix
    mov     %rax, %rcx
    mov     %r15, %rax
    test    %rcx, %rcx
    js      .Lme_leftshift_right
    cmp     $62, %rcx
    jae     .Lme_leftshift_large
    mov     %rcx, %r8
.Lme_leftshift_left_loop:
    test    %r8, %r8
    jz      .Lme_leftshift_done
    imul    $2, %rax, %rax
    jo      integer_overflow
    dec     %r8
    jmp     .Lme_leftshift_left_loop
.Lme_leftshift_large:
    test    %rax, %rax
    jz      .Lme_leftshift_done
    jmp     integer_overflow
.Lme_leftshift_right:
    neg     %rcx
    cmp     $63, %rcx
    jbe     .Lme_leftshift_right_count_ready
    mov     $63, %rcx
.Lme_leftshift_right_count_ready:
    sar     %cl, %rax
.Lme_leftshift_done:
    mov     %rax, %rdi
    call    mkfix
    jmp     .Lme_eval_done

.Lme_try_write_bytes:
    cmp     $WRITE_BYTES_SYM, %r14
    jne     .Lme_plain_call
    mov     %r12, %rdi
    call    cadr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %rdi
    call    write_bytes
    jmp     .Lme_eval_done

.Lme_plain_call:
    /* T -> eval[cons[assoc[car[e];a]; appq[evlis[cdr[e];a]]]; a]
     * (the appq[...] is the fix above -- 1960 paper's apply does
     * this too, cons[f;appq[args]], for exactly this reason)
     *
     * Real bug found and fixed 2026-09-22 (issue #28 follow-up, live
     * testing after ENV's removal in #21): assoc's not-found case
     * returns NIL_SYM -- the same sentinel this kernel already, and
     * deliberately, uses to make unbound atoms self-evaluate to NIL
     * (see the T/NIL self-evaluation comment in the atom branch
     * above). Calling an unbound symbol as a function used to build
     * cons[NIL_SYM;args] and re-eval it regardless; since NIL_SYM is
     * itself unbound too, that new expression's own head resolves
     * through this exact path again, producing the same expression
     * forever -- unbounded recursion, stack overflow, segfault, not
     * a clean result. (ENV) reproduced this directly once ENV.stopped
     * being a recognized top-level form, but it was never
     * ENV-specific: any typo'd or undefined function name in
     * head position triggered it. Fix: if assoc found nothing,
     * there is no function to call -- return NIL_SYM immediately,
     * consistent with how this kernel already treats every other
     * unbound-atom case, instead of trying to apply it. */
    mov     %r14, %rdi
    mov     %r13, %rsi
    call assoc
    cmp     $NIL_SYM, %rax
    jne     .Lme_plain_call_found
    /* Diagnostic only, added 2026-09-22 -- a stderr side-channel, not
     * a semantic change. The VALUE returned to the running program is
     * still NIL, byte-for-byte the same as before this line existed;
     * this kernel keeps using the old Lisp's own value semantics
     * (unbound atom -> NIL) exactly as already documented above.
     * stdout (what every fixture's .expected compares against) is
     * untouched -- this writes to stderr only, so #9's own
     * 22-plain-call-unbound-function-no-crash.lisp still expects and
     * gets NIL on stdout. Format inspired by wsm-os-lisp's own REPL
     * condition-reporting convention (`CONDITION kind=... `), not
     * copied from any Rust source -- this file stays pure asm. */
    mov     %r14, %rdx
    shr     $2, %rdx
    mov     symtab(,%rdx,8), %rdx
    mov     stderr(%rip), %rdi
    lea     .Lme_fmt_condition_unbound(%rip), %rsi
    xor     %eax, %eax
    call    fprintf
    mov     $NIL_SYM, %rax
    jmp     .Lme_eval_done
.Lme_plain_call_found:
    mov     %rax, %r15
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rdi
    call .Lme_appq
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    jmp     .Lme_eval_done

.Lme_head_not_atom:
    mov     %r12, %rdi
    call    caar
    cmp     $LABEL_SYM, %rax
    jne     .Lme_try_lambda
    /* eval[cons[caddar[e];cdr[e]]; cons[cons[cadar[e];car[e]];a]]
     * (uses a dotted (name . form) binding, matching this system's
     * own assoc/pair convention throughout -- not the literal
     * list[...] in the 1960 text, which would make assoc's plain
     * cdr-return inconsistent with every other binding in the
     * system. A deliberate, noted fix, not a silent deviation.) */
    mov     %r12, %rdi
    call    cadar               /* name */
    mov     %rax, %r15
    mov     %r12, %rdi
    call    car                 /* car[e] = (LABEL name (LAMBDA...)) */
    mov     %r15, %rdi          /* name */
    mov     %rax, %rsi
    call    cons                /* (name . car[e]) */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    cons                /* ((name . car[e]) . a) */
    mov     %rax, %r13          /* new_env */

    mov     %r12, %rdi
    call    caddar              /* (LAMBDA params body) */
    mov     %rax, %r15
    mov     %r12, %rdi
    call    cdr                 /* raw, unevaluated argument expressions */
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons                /* ((LAMBDA params body) arg1 arg2 ...) */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    jmp     .Lme_eval_done

.Lme_try_lambda:
    cmp     $LAMBDA_SYM, %rax
    jne     .Lme_try_funarg
    /* APPLY declares its own DIM4 identity inline:
     * (DECLARE (BITS 0010)). This is metadata, not an expression;
     * skip the leading declaration and execute the following body form. */
    mov     %r12, %rdi
    call    caddar
    mov     %rax, %rbx
    test    $3, %rax
    jnz     .Lme_lambda_body_ready
    mov     %rax, %rdi
    call    car
    cmp     $DECLARE_SYM, %rax
    jne     .Lme_lambda_body_ready
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    call    cdr
    mov     %rax, %rdi
    call    cdr
    mov     %rax, %rdi
    call    cdr
    mov     %rax, %rdi
    call    car
    mov     %rax, %rbx
.Lme_lambda_body_ready:
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %r15
    mov     %r12, %rdi
    call    cadar
    mov     %rax, %rdi
    mov     %r15, %rsi
    call pair
    mov     %rax, %rdi
    mov     %r13, %rsi
    call append
    mov     %rax, %r15
    mov     %rbx, %rdi
    mov     %r15, %rsi
    call    eval
    jmp     .Lme_eval_done

.Lme_try_funarg:
    /* eq[car[fn];FUNARG] -> apply[cadr[fn];args;caddr[fn]] (Appendix
     * B, ст.70 -- car[e] here IS the FUNARG triple itself, produced
     * earlier by FUNCTION, sitting directly in call-head position;
     * this is the real historical closure mechanism, not invented
     * semantics). Arguments are evaluated under the CURRENT env
     * (r13, the call site) exactly as any other call -- only the
     * wrapped function's own body runs under the CAPTURED env
     * (caddr of the triple) instead of r13. Reuses the same
     * reconstruct-and-re-eval trick .Lme_plain_call already relies on:
     * build (innerfn . evaluated-args) and hand it to eval under the
     * captured environment, letting eval's own LABEL/LAMBDA dispatch
     * (above) do the actual application. */
    cmp     $FUNARG_SYM, %rax
    jne     .Lme_try_arrayobj
    mov     %r12, %rdi
    call    car                 /* (FUNARG innerfn captured_env) */
    mov     %rax, %rdi
    call    caddr               /* captured_env */
    mov     %rax, %r15
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    call    cadr                /* innerfn */
    mov     %rax, %rbx
    mov     %r12, %rdi
    call    cdr                 /* raw args */
    mov     %rax, %rdi
    mov     %r13, %rsi          /* evaluate args under CURRENT env */
    call evlis
    mov     %rax, %rdi
    call .Lme_appq
    mov     %rax, %rsi
    mov     %rbx, %rdi          /* innerfn */
    call    cons                /* (innerfn . appq'd-args) */
    mov     %rax, %rdi
    mov     %r15, %rsi          /* captured_env */
    call    eval
    jmp     .Lme_eval_done

.Lme_try_arrayobj:
    /* car[e] = (ARRAYOBJ storage dims), produced by array_declare_one
     * and reached here via the same plain_call reconstruct-and-re-eval
     * mechanism DEFINE'd names already use. First evaluated arg ==
     * SET -> alpha[SET;x;i;j] mutates; otherwise -> alpha[i;j] fetches
     * (ст.28). Out-of-bounds coordinates degrade gracefully (car/cdr's
     * own tag-check already makes walking past NIL safe; the raw
     * mutation write below is guarded the same way .Lme_try_rplaca/
     * .Lme_try_rplacd already guard theirs). */
    cmp     $ARRAYOBJ_SYM, %rax
    jne     .Lme_try_compute_head
    /* Після розпізнавання ARRAYOBJ кадр eval зберігає r12–r15.
     * Тому storage утримується в r15, dims — у r14, а обчислені
     * аргументи — у r13; проміжні виклики не змінюють цих значень. */
    mov     %r12, %rdi
    call    car                 /* triple = (ARRAYOBJ storage dims) */
    mov     %rax, %r14          /* r14 = triple */
    mov     %r14, %rdi
    call    cadr                /* storage */
    mov     %rax, %r15          /* storage */
    mov     %r14, %rdi
    call    caddr               /* dims */
    mov     %rax, %r14          /* r14 = dims (triple no longer needed) */
    mov     %r12, %rdi
    call    cdr                 /* raw args (appq'd) */
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis               /* evaluated args */
    mov     %rax, %r13          /* r13 = evaluated args (e/env no longer needed) */
    mov     %r13, %rdi
    call    car                 /* first evaluated arg */
    cmp     $SET_SYM, %rax
    je      .Lme_arrayobj_set

    mov     %r13, %rdi          /* GET: coords = evaluated args */
    mov     %r14, %rsi          /* dims */
    call    array_linear_index
    mov     %rax, %rsi
    mov     %r15, %rdi          /* storage */
    call    array_nth_node
    mov     %rax, %rdi
    call    car
    jmp     .Lme_eval_done

.Lme_arrayobj_set:
    mov     %r13, %rdi
    call    cadr                /* new value */
    mov     %rax, %r12          /* r12 = new value (e no longer needed) */
    mov     %r13, %rdi
    call    cdr                /* skip value */
    mov     %rax, %rdi
    call    cdr                /* coordinates */
    mov     %rax, %rdi
    mov     %r14, %rsi          /* dims */
    call    array_linear_index
    mov     %rax, %rsi
    mov     %r15, %rdi          /* storage */
    call    array_nth_node
    mov     %rax, %rbx          /* node */
    mov     %rbx, %rdi
    call    atomp
    test    %rax, %rax
    mov     %rbx, %rdi
    jnz     .Lme_arrayobj_set_oob
    mov     %r12, (%rdi)        /* write new value into node's car */
.Lme_arrayobj_set_oob:
    mov     %r12, %rax          /* return the value regardless, matching RPLACA's convention */
    jmp     .Lme_eval_done

.Lme_try_compute_head:
    /* T -> apply[eval[fn;a];args;a] (Appendix B, ст.70, apply's own
     * final fallback) -- car[e] is compound but headed by neither
     * LABEL, LAMBDA, nor FUNARG: it must be an arbitrary expression
     * that itself COMPUTES a function value at the call site, e.g.
     * ((MAKE-ADDER 5) 3) or ((FUNCTION FOO) 3). Evaluate car[e]
     * under the current env to find out what it actually is, then
     * feed the result back through eval's own generic dispatch --
     * the same reconstruct-and-re-eval mechanism used throughout
     * this kernel (.Lme_plain_call, .Lme_try_funarg above). If the computed
     * value is itself LABEL/LAMBDA/FUNARG-headed, this correctly
     * recurses into the matching branch above; anything else reports
     * CONDITION kind=UNBOUND the same way any other uncallable head
     * already does, once the reconstructed call's own head is
     * dispatched as a plain atom. */
    mov     %r12, %rdi
    call    car
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval
    mov     %rax, %r15
    mov     %r12, %rdi
    call    cdr
    mov     %rax, %rdi
    mov     %r13, %rsi
    call evlis
    mov     %rax, %rdi
    call .Lme_appq
    mov     %rax, %rsi
    mov     %r15, %rdi
    call    cons
    mov     %rax, %rdi
    mov     %r13, %rsi
    call    eval

.Lme_eval_done:
    pop     %r15
    pop     %r14
    pop     %r13
    pop     %r12
    pop     %rbx
    ret

