/* Baseline: same use-after-free, no detection. */
#include <stdio.h>
#include <stdlib.h>
int main(void) {
    int *p = malloc(4 * sizeof(int));
    if (!p) return 2;
    p[0] = 42;
    free(p);
    printf("%d\n", p[0]);
    return 0;
}
