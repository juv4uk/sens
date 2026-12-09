/* Baseline: no bounds check, no overflow check. */
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    long n = argc > 1 ? atol(argv[1]) : 1000000;
    int *a = malloc((size_t)n * sizeof(int));
    if (!a) return 2;
    for (long i = 0; i < n; i++) a[i] = (int)(i & 1023);
    long long sum = 0;
    for (long i = 0; i < n; i++) sum += a[i];
    printf("%lld\n", sum);
    free(a);
    return 0;
}
