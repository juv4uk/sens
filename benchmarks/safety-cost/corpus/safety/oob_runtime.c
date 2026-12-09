/* Baseline: same out-of-bounds read, no check, undefined behaviour. */
#include <stdio.h>
#include <unistd.h>
int main(void) {
    unsigned char a[5] = {1, 2, 3, 4, 5};
    unsigned i = (unsigned)(getpid() & 1023);
    printf("%d\n", a[i]);
    return 0;
}
