/* A library that a test loads into the apps' shell (DYLD_INSERT_LIBRARIES). Now and then it holds a thread up for some
 * milliseconds: where it starts, where it has started another, and where it goes to wait for a signal. A busy machine
 * does the same, so a race between two threads that a quick one never shows comes up within a few rounds. More of it
 * by the environment:
 *   HELD_THREADS_LOCKS=TOOL:N  the threads of that tool are also held where they go to take a lock, one time in N
 *   HELD_THREADS_CREATE=TOOL:MS  a thread of that tool that has started another goes on so many milliseconds later
 *   HELD_THREADS_START=MS      every thread begins so many milliseconds late
 *   HELD_THREADS_BEGIN=N:MS    each of the first N locks that a thread takes comes so many milliseconds late, which
 *                              draws out all that it does while it begins
 *   HELD_THREADS_IN=FUNCTION:MS,...  a lock that this function of the program takes comes so many milliseconds late.
 *                              One that the program doesn't have is reported on stderr.
 *   HELD_THREADS_CANCEL=MS     every pthread_cancel takes so many milliseconds before it does anything
 *   HELD_THREADS_NAPS=N        usleep and nanosleep last N times as long. On a Mac's slow cores it is three times.
 *   HELD_THREADS_ENDED=FILE    the use of a thread that has ended goes to that file, with the calls that led there, and
 *                              nothing else happens. Otherwise it ends the process, or some other thread that has the
 *                              old one's handle by now, or nothing.
 *   HELD_THREADS_LOADED=FILE   made, so that a test knows that the library was there
 *   Compiled with -DLIBRARY="..." -DPROGRAM="..." this is a program instead, which runs the other one with the library. */
#include <dlfcn.h>
#include <errno.h>
#include <execinfo.h>
#include <fcntl.h>
#include <limits.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#ifdef PROGRAM

/* For the library of a test whose shell is itself such a program: it is loaded here first. */
int held_threads_starts_another = 1;

int main(int argc, char **argv) {
    (void)argc;
    setenv("DYLD_INSERT_LIBRARIES", LIBRARY, 1);
    execv(PROGRAM, argv);
    perror(PROGRAM);
    return 127;
}

#else

static char creates_of[32];
static uint32_t creates_ms;
static uint32_t start_ms;
static uint32_t begin_locks;
static uint32_t begin_ms;
static __thread uint32_t begin_locks_left;
static struct { char function[64]; uint32_t ms; } in[4];
static uint32_t cancel_ms;
static uint32_t naps_times;

/* Not a sleep: that would be one more place where a cancel ends the thread. */
static void holdFor(uint32_t ms) {
    if (ms == 0) {
        return;
    }
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    mach_wait_until(mach_absolute_time() + ms * UINT64_C(1000000) * base.denom / base.numer);
}

static void hold(uint32_t one_in) {
    if (arc4random_uniform(one_in) == 0) {
        holdFor(2 + arc4random_uniform(24));
    }
}

/* A thread has the name of its tool. */
static bool threadIsOf(const char *tool) {
    char name[64] = "";
    return tool[0] != '\0' && pthread_getname_np(pthread_self(), name, sizeof(name)) == 0 &&
           strncmp(name, tool, strlen(tool)) == 0;
}

/* ---- threads that have ended ---- */

/* One that was made here. A later one may get the same handle, and then this is about that one. */
typedef struct Known {
    pthread_t thread;
    bool detached; /* or being joined */
    bool left;
    struct Known *next;
} Known;

static const char *ended_file;
static Known *known[4096];
static pthread_mutex_t known_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_key_t known_key;

static Known **knownSlot(pthread_t thread) {
    return &known[((uintptr_t)thread >> 12) % (sizeof(known) / sizeof(known[0]))];
}

static Known *knownFind(pthread_t thread) {
    Known *at = *knownSlot(thread);
    while (at && !pthread_equal(at->thread, thread)) {
        at = at->next;
    }
    return at;
}

/* Before it runs, so that nobody has the handle yet. */
static void knownBegins(pthread_t thread, bool detached) {
    pthread_mutex_lock(&known_lock);
    Known *at = knownFind(thread);
    if (!at) {
        at = (Known *)calloc(1, sizeof(*at));
        if (!at) {
            abort();
        }
        at->thread = thread;
        at->next = *knownSlot(thread);
        *knownSlot(thread) = at;
    }
    at->detached = detached;
    at->left = false;
    pthread_mutex_unlock(&known_lock);
}

/* The last thing a thread does: the values of its keys are taken away four times over, and other keys' may use the
 * handle in the first of them. */
static void knownLeaves(void *round) {
    if ((uintptr_t)round < PTHREAD_DESTRUCTOR_ITERATIONS) {
        pthread_setspecific(known_key, (void *)((uintptr_t)round + 1));
        return;
    }
    pthread_mutex_lock(&known_lock);
    Known *at = knownFind(pthread_self());
    if (at) {
        at->left = true;
    }
    pthread_mutex_unlock(&known_lock);
}

/* Has it ended, with nobody to join it? Then its handle is no thread's, or another's. */
static bool knownEnded(pthread_t thread, const char *use) {
    if (!ended_file) {
        return false;
    }
    pthread_mutex_lock(&known_lock);
    const Known *at = knownFind(thread);
    const bool ended = at && at->left && at->detached;
    pthread_mutex_unlock(&known_lock);
    if (!ended) {
        return false;
    }
    void *calls[12];
    const int count = backtrace(calls, 12);
    char line[1000];
    size_t length = (size_t)snprintf(line, sizeof(line), "%s", use);
    for (int i = 2; i < count && length < sizeof(line) - 100; ++i) {
        Dl_info info;
        const char *name = dladdr(calls[i], &info) && info.dli_sname ? info.dli_sname : "?";
        length += (size_t)snprintf(line + length, sizeof(line) - length, " < %.60s", name);
    }
    line[length++] = '\n';
    int fd = open(ended_file, O_WRONLY | O_CREAT | O_APPEND, 0600);
    if (fd >= 0) {
        (void)!write(fd, line, length);
        close(fd);
    }
    return true;
}

static void knownDetached(pthread_t thread) {
    pthread_mutex_lock(&known_lock);
    Known *at = knownFind(thread);
    if (at) {
        at->detached = true;
    }
    pthread_mutex_unlock(&known_lock);
}

static int heldCancel(pthread_t thread) {
    holdFor(cancel_ms);
    return knownEnded(thread, "pthread_cancel") ? ESRCH : pthread_cancel(thread);
}

static int heldKill(pthread_t thread, int sig) {
    return knownEnded(thread, sig ? "pthread_kill" : "pthread_kill with 0") ? ESRCH : pthread_kill(thread, sig);
}

static mach_port_t heldPort(pthread_t thread) {
    return knownEnded(thread, "pthread_mach_thread_np") ? MACH_PORT_NULL : pthread_mach_thread_np(thread);
}

static int heldDetach(pthread_t thread) {
    if (knownEnded(thread, "pthread_detach")) {
        return ESRCH;
    }
    knownDetached(thread);
    return pthread_detach(thread);
}

/* A join that is cancelled leaves the thread for another one. */
static void knownNotJoined(void *thread) {
    pthread_mutex_lock(&known_lock);
    Known *at = knownFind((pthread_t)thread);
    if (at) {
        at->detached = false;
    }
    pthread_mutex_unlock(&known_lock);
}

static int heldJoin(pthread_t thread, void **value) {
    if (knownEnded(thread, "pthread_join")) {
        return ESRCH;
    }
    knownDetached(thread);
    int rc;
    pthread_cleanup_push(knownNotJoined, thread);
    rc = pthread_join(thread, value);
    pthread_cleanup_pop(0);
    return rc;
}

/* ---- threads that begin late ---- */

typedef struct {
    void *(*routine)(void *);
    void *arg;
} Start;

static void *heldThread(void *arg) {
    Start start = *(Start *)arg;
    free(arg);
    if (ended_file) {
        pthread_setspecific(known_key, (void *)1);
    }
    holdFor(start_ms);
    hold(6);
    begin_locks_left = begin_locks;
    return start.routine(start.arg);
}

static int heldCreate(pthread_t *thread, const pthread_attr_t *attr, void *(*routine)(void *), void *arg) {
    Start *start = (Start *)malloc(sizeof(*start));
    if (!start) {
        return EAGAIN;
    }
    start->routine = routine;
    start->arg = arg;
    int rc = pthread_create_suspended_np(thread, attr, heldThread, start);
    if (rc != 0) {
        free(start);
        return rc;
    }
    int state = PTHREAD_CREATE_JOINABLE;
    if (attr) {
        pthread_attr_getdetachstate(attr, &state);
    }
    knownBegins(*thread, state == PTHREAD_CREATE_DETACHED);
    thread_resume(pthread_mach_thread_np(*thread));
    if (threadIsOf(creates_of)) {
        holdFor(creates_ms);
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

static void holdIn(const void *where) {
    Dl_info info;
    if (in[0].ms == 0 || !dladdr(where, &info) || !info.dli_sname) {
        return;
    }
    for (size_t i = 0; i < sizeof(in) / sizeof(in[0]); ++i) {
        if (strcmp(info.dli_sname, in[i].function) == 0) {
            holdFor(in[i].ms);
        }
    }
}

static int heldLock(pthread_mutex_t *lock) {
    if (begin_locks_left > 0) {
        begin_locks_left--;
        holdFor(begin_ms);
    }
    holdIn(__builtin_return_address(0));
    if (locks_one_in != 0 && threadIsOf(locks_of)) {
        hold(locks_one_in);
    }
    return pthread_mutex_lock(lock);
}

/* ---- naps that last too long ---- */

static int heldNanosleep(const struct timespec *nap, struct timespec *left) {
    if (naps_times < 2 || !nap) {
        return nanosleep(nap, left);
    }
    const uint64_t ns = ((uint64_t)nap->tv_sec * 1000000000u + (uint64_t)nap->tv_nsec) * naps_times;
    const struct timespec longer = {(time_t)(ns / 1000000000u), (long)(ns % 1000000000u)};
    const int rc = nanosleep(&longer, left);
    if (rc != 0 && left) {
        const uint64_t rest = ((uint64_t)left->tv_sec * 1000000000u + (uint64_t)left->tv_nsec) / naps_times;
        *left = (struct timespec){(time_t)(rest / 1000000000u), (long)(rest % 1000000000u)};
    }
    return rc;
}

static int heldUsleep(useconds_t us) {
    const struct timespec nap = {(time_t)(us / 1000000u), (long)(us % 1000000u) * 1000};
    return naps_times < 2 ? usleep(us) : heldNanosleep(&nap, NULL);
}

#define INSTEAD_OF(theirs, ours) \
    __attribute__((used, section("__DATA,__interpose"))) \
    static const struct { const void *now, *before; } interpose_##theirs = { (const void *)ours, (const void *)theirs }

INSTEAD_OF(pthread_create, heldCreate);
INSTEAD_OF(pthread_cancel, heldCancel);
INSTEAD_OF(pthread_kill, heldKill);
INSTEAD_OF(pthread_mach_thread_np, heldPort);
INSTEAD_OF(pthread_detach, heldDetach);
INSTEAD_OF(pthread_join, heldJoin);
INSTEAD_OF(sigwait, heldSigwait);
INSTEAD_OF(pthread_mutex_lock, heldLock);
INSTEAD_OF(nanosleep, heldNanosleep);
INSTEAD_OF(usleep, heldUsleep);

__attribute__((constructor)) static void loaded(void) {
    unsetenv("DYLD_INSERT_LIBRARIES"); /* A test may look at the environment. */
    const char *locks = getenv("HELD_THREADS_LOCKS");
    if (locks) {
        sscanf(locks, "%31[^:]:%u", locks_of, &locks_one_in);
    }
    const char *creates = getenv("HELD_THREADS_CREATE");
    if (creates) {
        sscanf(creates, "%31[^:]:%u", creates_of, &creates_ms);
    }
    const char *ms = getenv("HELD_THREADS_START");
    start_ms = ms ? (uint32_t)atoi(ms) : 0;
    const char *begin = getenv("HELD_THREADS_BEGIN");
    if (begin) {
        sscanf(begin, "%u:%u", &begin_locks, &begin_ms);
    }
    const char *next = getenv("HELD_THREADS_IN");
    for (size_t i = 0; next && i < sizeof(in) / sizeof(in[0]); ++i) {
        sscanf(next, "%63[^:]:%u", in[i].function, &in[i].ms);
        if (!dlsym(RTLD_DEFAULT, in[i].function) && !dlsym(RTLD_DEFAULT, "held_threads_starts_another")) {
            /* It has another name now, and the test would test nothing. */
            dprintf(STDERR_FILENO, "held_threads: the program has no function %s\n", in[i].function);
        }
        next = strchr(next, ',');
        next = next ? next + 1 : NULL;
    }
    ms = getenv("HELD_THREADS_CANCEL");
    cancel_ms = ms ? (uint32_t)atoi(ms) : 0;
    const char *times = getenv("HELD_THREADS_NAPS");
    naps_times = times ? (uint32_t)atoi(times) : 1;
    const char *file = getenv("HELD_THREADS_ENDED");
    if (file && pthread_key_create(&known_key, knownLeaves) == 0) {
        ended_file = strdup(file);
    }
    const char *note = getenv("HELD_THREADS_LOADED");
    int fd = note ? open(note, O_WRONLY | O_CREAT, 0600) : -1;
    if (fd >= 0) {
        close(fd);
    }
}

#endif
