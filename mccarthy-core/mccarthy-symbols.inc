/* mccarthy-symbols.inc
 * Єдині числові ідентичності символів для модулів ядра та обчислювача.
 * Порядок узгоджений із початковим заповненням таблиці символів у main.
 */
.set NIL_SYM, 1
.set T_SYM,   5
.set SID_QUOTE,  6             /* 00000001 payload, tag 10 */
.set SID_ATOM,   10             /* 00000010 */
.set SID_EQ,     14             /* 00000011 */
.set SID_CONS,   18             /* 00000100 */
.set SID_CAR,    22             /* 00000101 */
.set SID_CDR,    26             /* 00000110 */
.set SID_COND,   30             /* 00000111 */
.set SID_LAMBDA, 34             /* 00001000 */
.set SID_DEFINE, 38             /* 00001001 */
.set SID_LABEL,  682            /* 10101010 — LABEL, sens function table */

.set QUOTE_SYM,  9
.set ATOM_SYM,   13
.set EQ_SYM,     17
.set COND_SYM,   21
.set CAR_SYM,    25
.set CDR_SYM,    29
.set CONS_SYM,   33
.set LABEL_SYM,  37
.set LAMBDA_SYM, 41
.set DEFINE_SYM, 45
.set ZEROP_SYM,      49
.set TIMES_SYM,      53
.set DIFFERENCE_SYM, 57
.set PLUS_SYM,       61
/* LISP 1.5 Programmer's Manual (1962), Appendix A, "Functions and
 * Constants in the LISP System... as of August 1962" -- real,
 * physical x86-64 primitives (not LABEL/LAMBDA library functions;
 * those belong in a .lisp library file, not here). Exact page
 * citations in tests/historical-facility-extensions/PROVENANCE.md. */
.set NULL_SYM,      65
.set EQUAL_SYM,      69
.set LIST_SYM,       73
.set AND_SYM,        77
.set OR_SYM,         81
.set NOT_SYM,        85
.set RPLACA_SYM,     89
.set RPLACD_SYM,     93
.set MINUS_SYM,      97
.set ADD1_SYM,       101
.set SUB1_SYM,       105
.set MAX_SYM,        109
.set MIN_SYM,        113
.set RECIP_SYM,      117
.set QUOTIENT_SYM,   121
.set REMAINDER_SYM,  125
.set DIVIDE_SYM,     129
.set EXPT_SYM,       133
.set LESSP_SYM,      137
.set GREATERP_SYM,   141
.set ONEP_SYM,       145
.set MINUSP_SYM,     149
.set NUMBERP_SYM,    153
.set FIXP_SYM,       157
.set FLOATP_SYM,     161
.set LOGOR_SYM,      165
.set LOGAND_SYM,     169
.set LOGXOR_SYM,     173
.set LEFTSHIFT_SYM,  177
.set FUNCTION_SYM,   181
.set FUNARG_SYM,     185
.set PROG_SYM,       189
.set GO_SYM,         193
.set RETURN_SYM,     197
.set SETQ_SYM,       201
.set SET_SYM,        205
.set GET_SYM,        209
.set DEFLIST_SYM,    213
.set REMPROP_SYM,    217
.set FLAG_SYM,       221
.set REMFLAG_SYM,    225
.set ARRAY_SYM,      229
.set ARRAYOBJ_SYM,   233
.set BITS_SYM,       237
