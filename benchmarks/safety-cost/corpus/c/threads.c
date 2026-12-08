/* Baseline: shared counter guarded by a mutex. */
#include <stdio.h>
#include <stdlib.h>
#include <pthread.h>
static long counter = 0;
static pthread_mutex_t mu = PTHREAD_MUTEX_INITIALIZER;
static void *worker(void *arg) {
    long iters = *(long *)arg;
    for (long i = 0; i < iters; i++) {
        pthread_mutex_lock(&mu);
        counter++;
        pthread_mutex_unlock(&mu);
    }
    return NULL;
}
int main(int argc, char **argv) {
    long iters = argc > 1 ? atol(argv[1]) : 200000;
    pthread_t t[4];
    for (int i = 0; i < 4; i++) pthread_create(&t[i], NULL, worker, &iters);
    for (int i = 0; i < 4; i++) pthread_join(t[i], NULL);
    printf("%ld\n", counter);
    return 0;
}
