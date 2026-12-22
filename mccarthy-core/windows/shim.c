/* Прокладка між ядром (mccarthy-kernel.s) і Windows.
 *
 * Ядро лишається тим самим асемблером: воно передає аргументи так, як у
 * Linux (System V), і кличе кілька функцій libc. Тут кожна з них має двійника
 * k_*, який приймає виклик по-лінуксовому й виконує його засобами Windows.
 * Імена підмінює препроцесор під час збирання (див. build.sh).
 *
 * Шляхи й аргументи всередині ядра -- UTF-8; для Windows вони переводяться
 * в UTF-16, інакше файли з кирилицею в назві не відкриваються.
 */
#include <windows.h>
#include <shellapi.h>
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define SYSV __attribute__((sysv_abi, force_align_arg_pointer))
typedef long long i64;

FILE *k_stderr, *k_stdin;
extern SYSV i64 kernel_main(i64 argc, char **argv);

static wchar_t *wide(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    wchar_t *w = malloc((size_t)n * sizeof *w);
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
    return w;
}

static char *utf8(const wchar_t *w) {
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL);
    char *s = malloc((size_t)n);
    WideCharToMultiByte(CP_UTF8, 0, w, -1, s, n, NULL, NULL);
    return s;
}

/* У Windows long має 32 біти, а ядро друкує 64-бітні числа як %ld. */
static const char *fix_format(const char *f, char *out, size_t size) {
    size_t o = 0;
    for (; *f && o + 3 < size; f++) {
        if (f[0] == '%' && f[1] == 'l' && f[2] == 'd') {
            memcpy(out + o, "%ll", 3);
            o += 3;
            f++; /* пропустити 'l'; 'd' допише наступний крок */
        } else {
            out[o++] = *f;
        }
    }
    out[o] = 0;
    return out;
}

SYSV int k_printf(const char *f, i64 a, i64 b, i64 c, i64 d, i64 e) {
    char g[512];
    return printf(fix_format(f, g, sizeof g), a, b, c, d, e);
}

SYSV int k_fprintf(FILE *s, const char *f, i64 a, i64 b, i64 c, i64 d) {
    char g[512];
    return fprintf(s, fix_format(f, g, sizeof g), a, b, c, d);
}

SYSV int k_snprintf(char *buf, size_t n, const char *f, i64 a, i64 b, i64 c) {
    char g[512];
    return snprintf(buf, n, fix_format(f, g, sizeof g), a, b, c);
}

SYSV FILE *k_fopen(const char *path, const char *mode) {
    wchar_t *p = wide(path), *m = wide(mode);
    FILE *f = _wfopen(p, m);
    free(p);
    free(m);
    return f;
}

SYSV size_t k_fread(void *b, size_t size, size_t n, FILE *f) { return fread(b, size, n, f); }
SYSV int k_fclose(FILE *f) { return fclose(f); }
SYSV int k_fflush(FILE *f) { return fflush(f); }
SYSV char *k_fgets(char *b, int n, FILE *f) { return fgets(b, n, f); }
SYSV void k_exit(int code) { exit(code); }
SYSV char *k_strchr(const char *s, int c) { return strchr(s, c); }

/* Ядро шукає теку програми за останньою '/'; у Windows буває й '\'. */
SYSV char *k_strrchr(const char *s, int c) {
    char *a = strrchr(s, c);
    if (c == '/') {
        char *b = strrchr(s, '\\');
        if (b && (!a || b > a)) return b;
    }
    return a;
}

SYSV char *k_getenv(const char *name) {
    wchar_t *n = wide(name);
    const wchar_t *v = _wgetenv(n);
    free(n);
    if (v) return utf8(v);
#ifdef SENS_TABLES_DEFAULT
    if (strcmp(name, "SENS_TABLES") == 0) return SENS_TABLES_DEFAULT;
#endif
    return NULL;
}

/* Стек задає компонувальник (--stack), тож ядру лише повідомляється його
 * розмір: від нього рахується межа глибини рекурсії. */
SYSV int k_getrlimit(int resource, unsigned long long *limit) {
    (void)resource;
    limit[0] = limit[1] = STACK_BYTES;
    return 0;
}

SYSV int k_setrlimit(int resource, const void *limit) {
    (void)resource;
    (void)limit;
    return -1;
}

int main(void) {
    int argc = 0, i;
    wchar_t **wargv = CommandLineToArgvW(GetCommandLineW(), &argc);
    char **argv = calloc((size_t)argc + 1, sizeof *argv);
    wchar_t self[32768];

    for (i = 0; i < argc; i++) argv[i] = utf8(wargv[i]);
    if (argc > 0 && GetModuleFileNameW(NULL, self, 32768)) argv[0] = utf8(self);

    k_stderr = stderr;
    k_stdin = stdin;
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
    SetConsoleOutputCP(CP_UTF8);
    return (int)kernel_main(argc, argv);
}
