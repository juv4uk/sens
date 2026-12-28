#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#if defined(_WIN32)
#include <windows.h>
#else
#include <sys/mman.h>
#include <unistd.h>
#endif
typedef int (*generated_function)(void);
int main(int argc, char **argv) {
    static const int expected[5] = {42, 0, 255, 256, 65535};
    FILE *input;
    unsigned char code[6];
    int count = 0;
    if (argc != 2 || !(input = fopen(argv[1], "rb"))) return 2;
    while (1) {
        size_t got = fread(code, 1, sizeof(code), input);
        void *memory;
        int result;
        if (!got) break;
        if (got != 6 || count >= 5 || code[0] != 0xB8 ||
            code[3] || code[4] || code[5] != 0xC3 ||
            code[1] != (unsigned char)(expected[count] & 0xff) ||
            code[2] != (unsigned char)((expected[count] >> 8) & 0xff)) return 3;
#if defined(_WIN32)
        DWORD old_protection;
        memory = VirtualAlloc(NULL, 6, MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        if (!memory) return 4;
        memcpy(memory, code, 6);
        if (!VirtualProtect(memory, 6, PAGE_EXECUTE_READ, &old_protection)) return 5;
#else
        memory = mmap(NULL, 6, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (memory == MAP_FAILED) return 4;
        memcpy(memory, code, 6);
        if (mprotect(memory, 6, PROT_READ | PROT_EXEC)) return 5;
#endif
        result = ((generated_function)memory)();
        printf("%d\n", result);
#if defined(_WIN32)
        VirtualFree(memory, 0, MEM_RELEASE);
#else
        munmap(memory, 6);
#endif
        if (result != expected[count]) return 6;
        count++;
    }
    if (ferror(input) || fclose(input) || count != 5) return 7;
    return 0;
}
