/* Мале ядро на Linux x86-64 без системної бібліотеки (sens#6804).
 *
 * Тут усе, що ядро брало з libc: точка входу, ввід і вивід, змінні
 * середовища, межа стека. Нижче -- тільки виклики самої системи (syscall).
 * Заголовків не підключено жодного.
 *
 * Збирається і gcc, і TinyCC (sens#6807), тому без змінної кількості
 * аргументів: printf, fprintf і snprintf приймають їх асемблерні
 * перехідники внизу файла. */

typedef unsigned long size_t;

/* Ядро може викликати з невирівняним стеком. */
#define ENTRY __attribute__((force_align_arg_pointer))

enum { SYS_read = 0, SYS_write = 1, SYS_open = 2, SYS_close = 3, SYS_ioctl = 16,
       SYS_getrlimit = 97, SYS_setrlimit = 160, SYS_exit_group = 231,
       O_WRONLY = 1, O_CREAT = 0100, O_TRUNC = 01000, O_APPEND = 02000 };

static long sys3(long n, long a, long b, long c) {
    long r;
    __asm__ volatile("syscall" : "=a"(r) : "a"(n), "D"(a), "S"(b), "d"(c)
                     : "rcx", "r11", "memory");
    return r;
}

/* gcc може сам вставити ці виклики, тому вони мають бути. */
void *memcpy(void *d, const void *s, size_t n) {
    char *a = d; const char *b = s;
    while (n--) *a++ = *b++;
    return d;
}
/* TinyCC копіює структури через memmove. */
void *memmove(void *d, const void *s, size_t n) {
    char *a = d; const char *b = s;
    if (a < b) while (n--) *a++ = *b++;
    else { a += n; b += n; while (n--) *--a = *--b; }
    return d;
}
void *memset(void *d, int c, size_t n) {
    char *a = d;
    while (n--) *a++ = (char)c;
    return d;
}

typedef struct FILE {
    int fd;
    int used;          /* файл відкрито */
    size_t len, pos;   /* вивід: зайнято len; ввід: прочитано len, віддано pos */
    char buf[4096];
} FILE;

static FILE files[8];
static FILE f_in = { .fd = 0 }, f_out = { .fd = 1 }, f_err = { .fd = 2 };
FILE *stdin = &f_in, *stderr = &f_err;
static int out_is_tty;
static char **environment;

static void write_all(int fd, const char *s, size_t n) {
    while (n) {
        long r = sys3(SYS_write, fd, (long)s, (long)n);
        if (r <= 0) return;
        s += r; n -= (size_t)r;
    }
}

static void flush_out(void) {
    write_all(1, f_out.buf, f_out.len);
    f_out.len = 0;
}

/* stdout буферизується (на терміналі -- до кінця рядка), stderr -- ні:
 * як у libc, тож порядок повідомлень у тестах той самий. */
static void put(FILE *f, char c) {
    if (f == &f_err) { write_all(2, &c, 1); return; }
    f_out.buf[f_out.len++] = c;
    if (f_out.len == sizeof f_out.buf || (out_is_tty && c == '\n')) flush_out();
}

struct sink { FILE *file; char *text; size_t size, n; };

static void emit(struct sink *k, char c) {
    if (k->file) put(k->file, c);
    else if (k->n + 1 < k->size) k->text[k->n] = c;
    k->n++;
}

/* Аргументи виклику в порядку System V: перші шість у регістрах (їх
 * перехідник склав у reg), решта на стеку. */
struct args { long *reg; int i; long *stack; };

static long next(struct args *a) {
    return a->i < 6 ? a->reg[a->i++] : *a->stack++;
}

/* Ядро вживає лише %c, %s, %ld (і %d, %% про всяк випадок). */
static void format(struct sink *k, const char *f, struct args *ap) {
    for (; *f; f++) {
        if (*f != '%') { emit(k, *f); continue; }
        int wide = 0;
        f++;
        if (*f == 'l') { wide = 1; f++; }
        if (*f == 's') {
            const char *s = (const char *)next(ap);
            if (!s) s = "(null)";
            while (*s) emit(k, *s++);
        } else if (*f == 'c') {
            emit(k, (char)next(ap));
        } else if (*f == 'd') {
            long v = next(ap);
            if (!wide) v = (int)v;
            unsigned long u = v < 0 ? 0UL - (unsigned long)v : (unsigned long)v;
            char digits[24];
            int i = 0;
            do digits[i++] = (char)('0' + u % 10); while (u /= 10);
            if (v < 0) emit(k, '-');
            while (i) emit(k, digits[--i]);
        } else if (*f) {
            emit(k, *f);
        } else {
            break;
        }
    }
}

/* printf(f, ...) */
__attribute__((used)) static long rt_printf(long *reg, long *stack) {
    struct sink k = { &f_out, 0, 0, 0 };
    struct args a = { reg, 1, stack };
    format(&k, (const char *)reg[0], &a);
    return (long)(int)k.n;
}

/* fprintf(s, f, ...) */
__attribute__((used)) static long rt_fprintf(long *reg, long *stack) {
    struct sink k = { (FILE *)reg[0], 0, 0, 0 };
    struct args a = { reg, 2, stack };
    format(&k, (const char *)reg[1], &a);
    return (long)(int)k.n;
}

/* snprintf(buf, size, f, ...) */
__attribute__((used)) static long rt_snprintf(long *reg, long *stack) {
    char *buf = (char *)reg[0];
    size_t size = (size_t)reg[1];
    struct sink k = { 0, buf, size, 0 };
    struct args a = { reg, 3, stack };
    format(&k, (const char *)reg[2], &a);
    if (size) buf[k.n < size ? k.n : size - 1] = 0;
    return (long)(int)k.n;
}

ENTRY FILE *fopen(const char *path, const char *mode) {
    long flags, permissions;
    if (mode[0] == 'r') {
        flags = 0;                             /* O_RDONLY */
        permissions = 0;
    } else if (mode[0] == 'w') {
        flags = O_WRONLY | O_CREAT | O_TRUNC;
        permissions = 0644;
    } else if (mode[0] == 'a') {
        flags = O_WRONLY | O_CREAT | O_APPEND;
        permissions = 0644;
    } else {
        return 0;
    }
    for (int i = 0; i < 8; i++) {
        if (files[i].used) continue;
        long fd = sys3(SYS_open, (long)path, flags, permissions);
        if (fd < 0) return 0;
        files[i] = (FILE){ .fd = (int)fd, .used = 1 };
        return &files[i];
    }
    return 0;
}

static int refill(FILE *f) {
    long r = sys3(SYS_read, f->fd, (long)f->buf, sizeof f->buf);
    f->pos = 0;
    f->len = r > 0 ? (size_t)r : 0;
    return r > 0;
}

ENTRY size_t fread(void *to, size_t size, size_t n, FILE *f) {
    char *d = to;
    size_t want = size * n, got = 0;
    while (got < want) {
        if (f->pos == f->len && !refill(f)) break;
        d[got++] = f->buf[f->pos++];
    }
    return size ? got / size : 0;
}

/* Binary file output for the exact BITS arena snapshot. The return value
 * follows fwrite: number of complete elements written, not byte count. */
ENTRY size_t fwrite(const void *from, size_t size, size_t n, FILE *f) {
    const char *s = from;
    size_t want, done = 0;
    if (!f || !f->used || !size || n > (~(size_t)0) / size) return 0;
    want = size * n;
    while (done < want) {
        long r = sys3(SYS_write, f->fd, (long)(s + done), (long)(want - done));
        if (r == -4) continue;                 /* EINTR */
        if (r <= 0) break;
        done += (size_t)r;
    }
    return done / size;
}

ENTRY char *fgets(char *to, int n, FILE *f) {
    int i = 0;
    flush_out();                                /* запрошення REPL видно */
    while (i + 1 < n) {
        if (f->pos == f->len && !refill(f)) break;
        to[i] = f->buf[f->pos++];
        if (to[i++] == '\n') break;
    }
    if (!i) return 0;
    to[i] = 0;
    return to;
}

ENTRY int fclose(FILE *f) {
    f->used = 0;
    return (int)sys3(SYS_close, f->fd, 0, 0);
}

ENTRY int fflush(FILE *f) {
    if (!f || f == &f_out) flush_out();
    return 0;
}

ENTRY _Noreturn void exit(int code) {
    flush_out();
    for (;;) sys3(SYS_exit_group, code, 0, 0);
}

ENTRY char *strchr(const char *s, int c) {
    for (;; s++) {
        if (*s == (char)c) return (char *)s;
        if (!*s) return 0;
    }
}

ENTRY char *strrchr(const char *s, int c) {
    const char *last = 0;
    for (;; s++) {
        if (*s == (char)c) last = s;
        if (!*s) return (char *)last;
    }
}

ENTRY char *getenv(const char *name) {
    for (char **e = environment; *e; e++) {
        const char *a = *e, *b = name;
        while (*b && *a == *b) a++, b++;
        if (!*b && *a == '=') return (char *)a + 1;
    }
    return 0;
}

ENTRY int getrlimit(int resource, void *limit) {
    return (int)sys3(SYS_getrlimit, resource, (long)limit, 0);
}

ENTRY int setrlimit(int resource, const void *limit) {
    return (int)sys3(SYS_setrlimit, resource, (long)limit, 0);
}

extern long main(long argc, char **argv);

__attribute__((used)) static void rt_start(long *stack) {
    long argc = stack[0];
    char **argv = (char **)(stack + 1);
    char termios[64];
    environment = argv + argc + 1;
    out_is_tty = sys3(SYS_ioctl, 1, 0x5401 /* TCGETS */, (long)termios) == 0;
    exit((int)main(argc, argv));
}

/* Перехідник: шість регістрів аргументів -- у масив на стеку, далі
 * rt_<ім'я>(масив, аргументи зі стека) з вирівняним стеком. */
#define VARARGS(name)                                                   \
    ".globl " #name "\n"                                                 \
    #name ":\n"                                                          \
    "    push %r9\n    push %r8\n    push %rcx\n"                        \
    "    push %rdx\n    push %rsi\n    push %rdi\n"                       \
    "    mov  %rsp, %rdi\n"                                              \
    "    lea  56(%rsp), %rsi\n"                                          \
    "    push %rbp\n"                                                    \
    "    mov  %rsp, %rbp\n"                                              \
    "    and  $-16, %rsp\n"                                              \
    "    call rt_" #name "\n"                                            \
    "    leave\n"                                                        \
    "    add  $48, %rsp\n"                                               \
    "    ret\n"

__asm__(".text\n"
        VARARGS(printf)
        VARARGS(fprintf)
        VARARGS(snprintf)
        ".globl _start\n"
        "_start:\n"
        "    xor  %rbp, %rbp\n"
        "    mov  %rsp, %rdi\n"       /* argc, argv, envp лежать на стеку */
        "    and  $-16, %rsp\n"
        "    call rt_start\n");
