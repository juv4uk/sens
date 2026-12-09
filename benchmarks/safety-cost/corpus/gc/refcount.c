/* Reference counting: deterministic, no pauses — but cycles leak.
 * Two nodes pointing at each other keep refcount 1 forever. */
#include <stdio.h>
#include <stdlib.h>

typedef struct Node {
    struct Node *next;
    long refs;
    long id;
} Node;

static long live = 0;

static Node *node_new(long id) {
    Node *n = calloc(1, sizeof(Node));
    if (!n) exit(2);
    n->id = id;
    n->refs = 1;
    live++;
    return n;
}

static void node_release(Node *n) {
    if (!n) return;
    if (--n->refs == 0) {
        node_release(n->next);
        free(n);
        live--;
    }
}

int main(void) {
    /* acyclic: released correctly */
    Node *a = node_new(1);
    Node *b = node_new(2);
    a->next = b;
    b->refs++;
    node_release(a);

    long after_acyclic = live;

    /* cyclic: a <-> b, each holds a reference to the other */
    Node *x = node_new(3);
    Node *y = node_new(4);
    x->next = y; y->refs++;
    y->next = x; x->refs++;
    node_release(x);
    node_release(y);

    printf("live_after_acyclic=%ld live_after_cycle=%ld leaked=%ld\n",
           after_acyclic, live, live - after_acyclic);
    return 0;
}
