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
    static const unsigned int left[3] = {40, 65535, 1234};
    static const unsigned int right[3] = {2, 1, 5678};
    static const int expected[3] = {42, 65536, 6912};
    FILE *input;
    unsigned char code[11];
    int count = 0;

    if (argc != 2 || !(input = fopen(argv[1], "rb"))) {
        fputs("ПОМИЛКА: не вдалося відкрити файл машинного коду\\n", stderr);
        return 2;
    }

    while (1) {
        size_t got = fread(code, 1, sizeof(code), input);
        void *memory;
        int result;

        if (got == 0) break;
        if (got != sizeof(code) || count >= 3 ||
            code[0] != 0xB8 ||
            code[1] != (unsigned char)(left[count] & 0xff) ||
            code[2] != (unsigned char)((left[count] >> 8) & 0xff) ||
            code[3] != 0 || code[4] != 0 ||
            code[5] != 0x05 ||
            code[6] != (unsigned char)(right[count] & 0xff) ||
            code[7] != (unsigned char)((right[count] >> 8) & 0xff) ||
            code[8] != 0 || code[9] != 0 ||
            code[10] != 0xC3) {
            fputs("ПОМИЛКА: некоректне кодування PLUS\\n", stderr);
            fclose(input);
            return 3;
        }

#if defined(_WIN32)
        DWORD old_protection;
        memory = VirtualAlloc(NULL, sizeof(code),
                              MEM_COMMIT | MEM_RESERVE, PAGE_READWRITE);
        if (!memory) {
            fputs("ПОМИЛКА: VirtualAlloc\\n", stderr);
            fclose(input);
            return 4;
        }
        memcpy(memory, code, sizeof(code));
        if (!VirtualProtect(memory, sizeof(code), PAGE_EXECUTE_READ,
                            &old_protection)) {
            VirtualFree(memory, 0, MEM_RELEASE);
            fclose(input);
            fputs("ПОМИЛКА: VirtualProtect\\n", stderr);
            return 5;
        }
#else
        memory = mmap(NULL, sizeof(code), PROT_READ | PROT_WRITE,
                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (memory == MAP_FAILED) {
            perror("mmap");
            fclose(input);
            return 4;
        }
        memcpy(memory, code, sizeof(code));
        if (mprotect(memory, sizeof(code), PROT_READ | PROT_EXEC) != 0) {
            perror("mprotect");
            munmap(memory, sizeof(code));
            fclose(input);
            return 5;
        }
#endif
        result = ((generated_function)memory)();
        printf("%d\\n", result);

#if defined(_WIN32)
        VirtualFree(memory, 0, MEM_RELEASE);
#else
        munmap(memory, sizeof(code));
#endif
        if (result != expected[count]) {
            fputs("ПОМИЛКА: неправильний результат PLUS\\n", stderr);
            fclose(input);
            return 6;
        }
        count++;
    }

    if (ferror(input) || fclose(input) != 0 || count != 3) {
        fputs("ПОМИЛКА: неповний потік PLUS\\n", stderr);
        return 7;
    }
    return 0;
}
