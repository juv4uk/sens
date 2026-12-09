/* Tracing mark-sweep over a growing live heap: how the pause scales.
 * Usage: marksweep_scale <live_objects> <collections> */
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

#define MAX_OBJ 400000

typedef struct Obj {
    long mark;
    long nrefs;
    struct Obj *refs[2];
} Obj;

static Obj *heap[MAX_OBJ];
static long heap_len = 0;

static Obj *alloc_obj(void) {
    Obj *o = calloc(1, sizeof(Obj));
    if (!o) exit(2);
    heap[heap_len++] = o;
    return o;
}

static void mark(Obj *o) {
    if (!o || o->mark) return;
    o->mark = 1;
    for (long i = 0; i < o->nrefs; i++) mark(o->refs[i]);
}

static double now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec * 1000.0 + ts.tv_nsec / 1e6;
}

static int cmp_double(const void *a, const void *b) {
    double x = *(const double *)a, y = *(const double *)b;
    return (x > y) - (x < y);
}

int main(int argc, char **argv) {
    long target = argc > 1 ? atol(argv[1]) : 50000;
    int collections = argc > 2 ? atoi(argv[2]) : 15;

    Obj **roots = calloc((size_t)target + 8, sizeof(Obj *));
    if (!roots) return 2;
    long root_count = 0;
    double *pauses = calloc((size_t)collections, sizeof(double));
    if (!pauses) return 2;

    /* Build a live linked chain of `target` reachable objects. */
    Obj *head = alloc_obj();
    Obj *cur = head;
    for (long i = 1; i < target; i++) {
        Obj *n = alloc_obj();
        cur->nrefs = 1;
        cur->refs[0] = n;
        cur = n;
    }
    roots[root_count++] = head;

    for (int c = 0; c < collections; c++) {
        /* add garbage cycles so sweep has work to do */
        for (int i = 0; i < 200; i++) {
            Obj *a = alloc_obj();
            Obj *b = alloc_obj();
            a->nrefs = 1; a->refs[0] = b;
            b->nrefs = 1; b->refs[0] = a;
        }
        double t0 = now_ms();
        for (long i = 0; i < root_count; i++) mark(roots[i]);
        long n = 0;
        for (long i = 0; i < heap_len; i++) {
            if (heap[i]->mark) { heap[i]->mark = 0; heap[n++] = heap[i]; }
            else free(heap[i]);
        }
        heap_len = n;
        pauses[c] = now_ms() - t0;
    }

    qsort(pauses, (size_t)collections, sizeof(double), cmp_double);
    printf("live=%ld collections=%d pause_p50_ms=%.4f pause_p90_ms=%.4f pause_max_ms=%.4f\n",
           target, collections,
           pauses[collections / 2],
           pauses[(collections * 9) / 10],
           pauses[collections - 1]);
    free(roots);
    free(pauses);
    return 0;
}
