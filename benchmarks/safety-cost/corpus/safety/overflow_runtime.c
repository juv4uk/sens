/* Baseline: signed overflow is UB; unsigned wraps silently. */
#include <stdio.h>
#include <unistd.h>
int main(void) {
    unsigned char acc = 250;
    unsigned char step = (unsigned char)(getpid() & 15);
    acc = (unsigned char)(acc + step);
    printf("%d\n", acc);
    return 0;
}
