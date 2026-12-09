/* Baseline: signed overflow is UB; the compiler may assume it never happens. */
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 1000000;
    int acc = 0;
    for (long i = 0; i < n; i++) acc = acc * 31 + (int)(i & 255);
    printf("%d\n", acc);
    return 0;
}
