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
#ifndef __TINYC__
#include <shellapi.h>
#endif
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef __TINYC__
/* TCC не знає sysv_abi: переклад виклику роблять перехідники thunks.S. */
#define SYSV
#define K(name) w_##name
__declspec(dllimport) int __wgetmainargs(int *, wchar_t ***, wchar_t ***, int, int *);
/* Заголовки TCC неповні: бракує кількох оголошень Win32. */
#ifndef CP_UTF8
#define CP_UTF8 65001
__declspec(dllimport) int __stdcall MultiByteToWideChar(unsigned, unsigned long, const char *, int, wchar_t *, int);
__declspec(dllimport) int __stdcall WideCharToMultiByte(unsigned, unsigned long, const wchar_t *, int, char *, int, const char *, int *);
#endif
#ifndef STACK_SIZE_PARAM_IS_A_RESERVATION
#define STACK_SIZE_PARAM_IS_A_RESERVATION 0x00010000
#endif
#else
#define SYSV __attribute__((sysv_abi, force_align_arg_pointer))
#define K(name) k_##name
#endif
typedef long long i64;

FILE *k_stderr, *k_stdin;
#ifdef __TINYC__
extern i64 call_kernel(i64 argc, char **argv);
#else
extern SYSV i64 kernel_main(i64 argc, char **argv);
#define call_kernel kernel_main
#endif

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

SYSV int K(printf)(const char *f, i64 a, i64 b, i64 c, i64 d, i64 e) {
    char g[512];
    return printf(fix_format(f, g, sizeof g), a, b, c, d, e);
}

SYSV int K(fprintf)(FILE *s, const char *f, i64 a, i64 b, i64 c, i64 d) {
    char g[512];
    return fprintf(s, fix_format(f, g, sizeof g), a, b, c, d);
}

SYSV int K(snprintf)(char *buf, size_t n, const char *f, i64 a, i64 b, i64 c) {
    char g[512];
    return snprintf(buf, n, fix_format(f, g, sizeof g), a, b, c);
}

SYSV FILE *K(fopen)(const char *path, const char *mode) {
    wchar_t *p = wide(path), *m = wide(mode);
    FILE *f = _wfopen(p, m);
    free(p);
    free(m);
    return f;
}

SYSV size_t K(fread)(void *b, size_t size, size_t n, FILE *f) { return fread(b, size, n, f); }
SYSV int K(fclose)(FILE *f) { return fclose(f); }
SYSV int K(fflush)(FILE *f) { return fflush(f); }
/* З консолі читаємо широкими символами: інакше набрана кирилиця прийшла б у
 * кодуванні консолі, а не UTF-8. Файли й канали читаються як є. */
static char *console_line(HANDLE h, char *out, int size) {
    wchar_t w[1024];
    DWORD got = 0;
    int max = (size - 1) / 3, len;
    if (max > 1024) max = 1024;
    if (max < 1 || !ReadConsoleW(h, w, (DWORD)max, &got, NULL) || !got) return NULL;
    if (w[0] == 26) return NULL; /* Ctrl-Z -- кінець вводу */
    len = WideCharToMultiByte(CP_UTF8, 0, w, (int)got, out, size - 1, NULL, NULL);
    if (len >= 2 && out[len - 2] == '\r' && out[len - 1] == '\n') out[--len - 1] = '\n';
    out[len] = 0;
    return out;
}
SYSV char *K(fgets)(char *b, int n, FILE *f) {
    HANDLE h = GetStdHandle(STD_INPUT_HANDLE);
    DWORD mode;
    if (f == stdin && GetConsoleMode(h, &mode)) return console_line(h, b, n);
    return fgets(b, n, f);
}
SYSV void K(exit)(int code) { exit(code); }
SYSV char *K(strchr)(const char *s, int c) { return strchr(s, c); }

/* Ядро шукає теку програми за останньою '/'; у Windows буває й '\'. */
SYSV char *K(strrchr)(const char *s, int c) {
    char *a = strrchr(s, c);
    if (c == '/') {
        char *b = strrchr(s, '\\');
        if (b && (!a || b > a)) return b;
    }
    return a;
}

/* zig записує шлях таблиць у UTF-8, а TCC -- у кодуванні Windows (ANSI):
 * якщо це не UTF-8, перекладаємо. */
static char *as_utf8(char *s) {
    wchar_t w[2048];
    if (MultiByteToWideChar(CP_UTF8, 8 /* відхиляти хибні байти */, s, -1, w, 2048)) return s;
    if (!MultiByteToWideChar(0 /* CP_ACP */, 0, s, -1, w, 2048)) return s;
    return utf8(w);
}
SYSV char *K(getenv)(const char *name) {
    wchar_t *n = wide(name);
    const wchar_t *v = _wgetenv(n);
    free(n);
    if (v) return utf8(v);
#ifdef SENS_TABLES_DEFAULT
    if (strcmp(name, "SENS_TABLES") == 0) return as_utf8(SENS_TABLES_DEFAULT);
#endif
    return NULL;
}

/* Стек задає компонувальник (--stack), тож ядру лише повідомляється його
 * розмір: від нього рахується межа глибини рекурсії. */
SYSV int K(getrlimit)(int resource, unsigned long long *limit) {
    (void)resource;
    limit[0] = limit[1] = STACK_BYTES;
    return 0;
}

SYSV int K(setrlimit)(int resource, const void *limit) {
    (void)resource;
    (void)limit;
    return -1;
}

static int run(void) {
    int argc = 0, i;
    wchar_t **wargv;
    static char *argv[64];
    static wchar_t self[32768];
#ifdef __TINYC__
    wchar_t **wenv;
    int newmode = 0;
    __wgetmainargs(&argc, &wargv, &wenv, 0, &newmode);
#else
    wargv = CommandLineToArgvW(GetCommandLineW(), &argc);
#endif
    if (argc > 63) argc = 63;

    for (i = 0; i < argc; i++) argv[i] = utf8(wargv[i]);
    if (argc > 0 && GetModuleFileNameW(NULL, self, 32768)) argv[0] = utf8(self);

    k_stderr = stderr;
    k_stdin = stdin;
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
    SetConsoleOutputCP(CP_UTF8);
    return (int)call_kernel(argc, argv);
}

/* Глибока рекурсія ядра йде власним стеком, тому воно працює в окремому
 * потоці з великим стеком: це не залежить від ключів компонувальника. */
static DWORD WINAPI kernel_thread(LPVOID unused) {
    (void)unused;
    exit(run());
}

int main(void) {
    HANDLE t = CreateThread(NULL, (SIZE_T)STACK_BYTES, kernel_thread, NULL,
                            STACK_SIZE_PARAM_IS_A_RESERVATION, NULL);
    if (!t) return 2;
    WaitForSingleObject(t, INFINITE);
    return 2;
}
