/* Baseline: many small allocations; metadata overhead is invisible to the program. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 200000;
    long long checksum = 0;
    for (long i = 0; i < n; i++) {
        char *p = malloc(32);
        if (!p) return 2;
        memset(p, (int)(i & 127), 32);
        checksum += p[0] + p[31];
        free(p);
    }
    printf("%lld\n", checksum);
    return 0;
}
