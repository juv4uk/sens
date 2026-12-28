/* Windows CRT-міст для аварійних printf/exit із System V seed. */
#include <stdarg.h>
#include <stdio.h>
#include <windows.h>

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
