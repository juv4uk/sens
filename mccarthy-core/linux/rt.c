/* Мале ядро на Linux x86-64 без системної бібліотеки (sens#6804).
 *
 * Тут усе, що ядро брало з libc: точка входу, ввід і вивід, змінні
 * середовища, межа стека. Нижче -- тільки виклики самої системи (syscall).
 * Заголовків не підключено жодного. */

typedef unsigned long size_t;
typedef __builtin_va_list va_list;

/* Ядро може викликати з невирівняним стеком. */
#define ENTRY __attribute__((force_align_arg_pointer))

enum { SYS_read = 0, SYS_write = 1, SYS_open = 2, SYS_close = 3, SYS_ioctl = 16,
       SYS_getrlimit = 97, SYS_setrlimit = 160, SYS_exit_group = 231 };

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

/* Ядро вживає лише %c, %s, %ld (і %d, %% про всяк випадок). */
static void format(struct sink *k, const char *f, va_list ap) {
    for (; *f; f++) {
        if (*f != '%') { emit(k, *f); continue; }
        int wide = 0;
        f++;
        if (*f == 'l') { wide = 1; f++; }
        if (*f == 's') {
            const char *s = __builtin_va_arg(ap, const char *);
            if (!s) s = "(null)";
            while (*s) emit(k, *s++);
        } else if (*f == 'c') {
            emit(k, (char)__builtin_va_arg(ap, int));
        } else if (*f == 'd') {
            long v = wide ? __builtin_va_arg(ap, long) : __builtin_va_arg(ap, int);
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

ENTRY int printf(const char *f, ...) {
    struct sink k = { &f_out, 0, 0, 0 };
    va_list ap;
    __builtin_va_start(ap, f);
    format(&k, f, ap);
    __builtin_va_end(ap);
    return (int)k.n;
}

ENTRY int fprintf(FILE *s, const char *f, ...) {
    struct sink k = { s, 0, 0, 0 };
    va_list ap;
    __builtin_va_start(ap, f);
    format(&k, f, ap);
    __builtin_va_end(ap);
    return (int)k.n;
}

ENTRY int snprintf(char *buf, size_t size, const char *f, ...) {
    struct sink k = { 0, buf, size, 0 };
    va_list ap;
    __builtin_va_start(ap, f);
    format(&k, f, ap);
    __builtin_va_end(ap);
    if (size) buf[k.n < size ? k.n : size - 1] = 0;
    return (int)k.n;
}

ENTRY FILE *fopen(const char *path, const char *mode) {
    if (mode[0] != 'r') return 0;               /* ядро тільки читає */
    for (int i = 0; i < 8; i++) {
        if (files[i].used) continue;
        long fd = sys3(SYS_open, (long)path, 0, 0);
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

__asm__(".text\n"
        ".globl _start\n"
        "_start:\n"
        "    xor  %rbp, %rbp\n"
        "    mov  %rsp, %rdi\n"       /* argc, argv, envp лежать на стеку */
        "    and  $-16, %rsp\n"
        "    call rt_start\n");
