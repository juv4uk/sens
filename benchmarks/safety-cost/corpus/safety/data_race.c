/* Baseline: same unsynchronised shared write. */
#include <stdio.h>
#include <pthread.h>
static long shared = 0;
static void *worker(void *arg) {
    (void)arg;
    for (long i = 0; i < 200000; i++) shared += 1;
    return NULL;
}
int main(void) {
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], NULL, worker, NULL);
    for (int i = 0; i < 4; i++) pthread_join(t[i], NULL);
    printf("%ld\n", shared);
    return 0;
}
