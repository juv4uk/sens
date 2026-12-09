/* Allocator metadata overhead: requested vs actually consumed bytes. */
#include <stdio.h>
#include <stdlib.h>
#include <malloc.h>

int main(void) {
    const size_t sizes[] = {8, 16, 32, 64, 128, 256, 1024, 4096};
    size_t total_req = 0, total_use = 0;
    for (unsigned s = 0; s < sizeof(sizes) / sizeof(sizes[0]); s++) {
        void *p = malloc(sizes[s]);
        if (!p) return 2;
        size_t use = malloc_usable_size(p);
        printf("requested=%zu usable=%zu overhead=%zu\n", sizes[s], use, use - sizes[s]);
        total_req += sizes[s];
        total_use += use;
        free(p);
    }
    printf("total_requested=%zu total_usable=%zu overhead_pct=%.1f\n",
           total_req, total_use,
           (double)(total_use - total_req) * 100.0 / (double)total_req);
    return 0;
}
