/* Resource lifecycle: what manual management costs when an error path is missed.
 * Counts open file descriptors through /proc/self/fd. */
#include <dirent.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int fd_count(void) {
    DIR *d = opendir("/proc/self/fd");
    if (!d) return -1;
    int n = 0;
    while (readdir(d)) n++;
    closedir(d);
    return n - 2; /* "." and ".." */
}

/* Correct: every path closes. */
static int manual_correct(int n) {
    for (int i = 0; i < n; i++) {
        int fd = open("/dev/null", O_RDONLY);
        if (fd < 0) return -1;
        if (i == n - 1) { close(fd); return 0; }  /* early return still closes */
        close(fd);
    }
    return 0;
}

/* Broken: the early return forgets to close. */
static int manual_leaky(int n) {
    for (int i = 0; i < n; i++) {
        int fd = open("/dev/null", O_RDONLY);
        if (fd < 0) return -1;
        if (i == n - 1) return 0;                 /* fd stays open */
        close(fd);
    }
    return 0;
}

int main(void) {
    int base = fd_count();
    manual_correct(100);
    int after_correct = fd_count();
    manual_leaky(100);
    int after_leaky = fd_count();
    printf("baseline=%d after_correct=%d after_leaky=%d leaked_fds=%d\n",
           base, after_correct, after_leaky, after_leaky - after_correct);
    return 0;
}
