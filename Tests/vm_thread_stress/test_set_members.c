// The members of a set that two threads ask for at the same moment, neither having asked before. The first to ask
// builds the bits of the list (pscalSetBitsState in core/utils.h), and what the other finds of them must be whole:
// on ARM it could take an empty word for a built one and say that a member is none. test_set_members SECONDS THREADS
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "core/utils.h"
#ifndef SETS
#define SETS 4096
#endif
#define MEM 6
void pscalSetMaterialize(SetObj *s) { (void)s; abort(); }
static SetObj *sets[SETS]; static long long lists[SETS][MEM];
static _Atomic int go, done_n; static _Atomic long wrong; static _Atomic int stop;
static int nth;
static void *run(void *a) {
    int id = (int)(long)a, seen = 0; long bad = 0;
    for (;;) {
        while (atomic_load_explicit(&go, memory_order_acquire) == seen) { if (atomic_load(&stop)) return NULL; }
        seen++;
        for (int i = 0; i < SETS; i++) for (int m = 0; m < MEM; m++)
            if (!pscalSetHasOrdinal(sets[i], lists[i][(m + id * 3) % MEM])) bad++;
        atomic_fetch_add(&wrong, bad); bad = 0;
        atomic_fetch_add(&done_n, 1);
    }
}
int main(int c, char **v) {
    double secs = c > 1 ? atof(v[1]) : 10; nth = c > 2 ? atoi(v[2]) : 2;
    pthread_t t[16]; long rounds = 0; unsigned seed = 1;
    for (int i = 0; i < SETS; i++) { sets[i] = aligned_alloc(128, 256); memset(sets[i], 0, 256); sets[i]->set_values = lists[i]; sets[i]->set_size = MEM; atomic_init(&sets[i]->bits_n, -1); }
    for (long i = 0; i < nth; i++) pthread_create(&t[i], NULL, run, (void *)i);
    struct timespec a, b; clock_gettime(CLOCK_MONOTONIC, &a);
    do {
        // another list of the same length in the same place, as a mutator leaves it: the state cleared
        for (int i = 0; i < SETS; i++) { int base = rand_r(&seed) % 40; for (int m = 0; m < MEM; m++) lists[i][m] = base + m * 41; atomic_store_explicit(&sets[i]->bits_state, 0, memory_order_relaxed); }
        atomic_store(&done_n, 0); atomic_fetch_add_explicit(&go, 1, memory_order_release);
        while (atomic_load(&done_n) != nth) ;
        rounds++; clock_gettime(CLOCK_MONOTONIC, &b);
    } while ((b.tv_sec - a.tv_sec) + (b.tv_nsec - a.tv_nsec) / 1e9 < secs);
    atomic_store(&stop, 1);
    for (int i = 0; i < nth; i++) pthread_join(t[i], NULL);
    printf("%ld rounds of %d sets, %ld wrong answers\n", rounds, SETS, atomic_load(&wrong));
    return atomic_load(&wrong) != 0;
}
