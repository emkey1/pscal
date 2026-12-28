/* A library that a test loads into the apps' shell (DYLD_INSERT_LIBRARIES). Now and then it holds a thread up for some
 * milliseconds: where it starts, where it has started another, and where it goes to wait for a signal. A busy machine
 * does the same, so a race between two threads that a quick one never shows comes up within a few rounds. With
 * HELD_THREADS_LOCKS=TOOL:N in the environment the threads of that tool are also held where they go to take a lock, one
 * time in N. The file that HELD_THREADS_LOADED names says that the library was there.
 *   Compiled with -DLIBRARY="..." -DPROGRAM="..." this is a program instead, which runs the other one with the library. */
#include <errno.h>
#include <fcntl.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#ifdef PROGRAM

int main(int argc, char **argv) {
    (void)argc;
    setenv("DYLD_INSERT_LIBRARIES", LIBRARY, 1);
    execv(PROGRAM, argv);
    perror(PROGRAM);
    return 127;
}

#else

/* Not a sleep: that would be one more place where a cancel ends the thread. */
static void hold(uint32_t one_in) {
    if (arc4random_uniform(one_in) != 0) {
        return;
    }
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    uint64_t ns = (2 + arc4random_uniform(24)) * UINT64_C(1000000);
    mach_wait_until(mach_absolute_time() + ns * base.denom / base.numer);
}

typedef struct {
    void *(*routine)(void *);
    void *arg;
} Start;

static void *heldThread(void *arg) {
    Start start = *(Start *)arg;
    free(arg);
    hold(6);
    return start.routine(start.arg);
}

static int heldCreate(pthread_t *thread, const pthread_attr_t *attr, void *(*routine)(void *), void *arg) {
    Start *start = (Start *)malloc(sizeof(*start));
    if (!start) {
        return EAGAIN;
    }
    start->routine = routine;
    start->arg = arg;
    int rc = pthread_create(thread, attr, heldThread, start);
    if (rc != 0) {
        free(start);
        return rc;
    }
    hold(6);
    return 0;
}

static int heldSigwait(const sigset_t *set, int *signo) {
    hold(2);
    return sigwait(set, signo);
}

static char locks_of[32];
static uint32_t locks_one_in;

static int heldLock(pthread_mutex_t *lock) {
    char name[64] = "";
    if (locks_one_in != 0 && pthread_getname_np(pthread_self(), name, sizeof(name)) == 0 &&
        strncmp(name, locks_of, strlen(locks_of)) == 0) {
        hold(locks_one_in);
    }
    return pthread_mutex_lock(lock);
}

#define INSTEAD_OF(theirs, ours) \
    __attribute__((used, section("__DATA,__interpose"))) \
    static const struct { const void *now, *before; } interpose_##theirs = { (const void *)ours, (const void *)theirs }

INSTEAD_OF(pthread_create, heldCreate);
INSTEAD_OF(sigwait, heldSigwait);
INSTEAD_OF(pthread_mutex_lock, heldLock);

__attribute__((constructor)) static void loaded(void) {
    unsetenv("DYLD_INSERT_LIBRARIES"); /* A test may look at the environment. */
    const char *locks = getenv("HELD_THREADS_LOCKS");
    if (locks) {
        sscanf(locks, "%31[^:]:%u", locks_of, &locks_one_in);
    }
    const char *note = getenv("HELD_THREADS_LOADED");
    int fd = note ? open(note, O_WRONLY | O_CREAT, 0600) : -1;
    if (fd >= 0) {
        close(fd);
    }
}

#endif
