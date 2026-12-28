/* Мінімальна Win64 прокладка для автономного насіння Маккарті.
 * Не містить Lisp-семантики: лише точка входу, консоль і CRT-ввід/вивід.
 */
#include <windows.h>
#include <fcntl.h>
#include <io.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

extern int call_seed_sysv(void);

int w_printf(const char *format, ...) {
    va_list args;
    int result;
    va_start(args, format);
    result = vprintf(format, args);
    va_end(args);
    return result;
}

void w_exit(int status) {
    ExitProcess((UINT)status);
}

int main(void) {
    SetConsoleOutputCP(65001);
    /* Keep evaluator stdout byte-identical across Linux and Windows. */
    _setmode(_fileno(stdout), _O_BINARY);
    return call_seed_sysv();
}
