/* Статичний вираз ATOM(QUOTE A) для чистого вимірювання evaluator. */
#include "mccarthy-seed-symbols.inc"

    .section .data
    .align 16
bench_quote_args:
    .quad SEED_A_SYM, SEED_NIL_SYM
bench_quote:
    .quad SEED_QUOTE_SYM, bench_quote_args
bench_atom_args:
    .quad bench_quote, SEED_NIL_SYM

    .globl seed_bench_expr
seed_bench_expr:
    .quad SEED_ATOM_SYM, bench_atom_args

    .globl seed_bench_env
seed_bench_env:
    .quad SEED_NIL_SYM

    .globl seed_bench_expected
seed_bench_expected:
    .quad SEED_T_SYM

    .section .note.GNU-stack,"",@progbits
