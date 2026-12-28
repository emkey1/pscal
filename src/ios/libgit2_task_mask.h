/* Forced into libgit2's own sources on iOS, which take none of the vproc shims: what git makes
 * obeys the mask of the task running it. libc's would use the host's, the session shell's.
 * And a kill waits while git reads or writes a file: it holds locks then, on packs that every
 * git command in the app shares, and the next one would wait for good. (The struct members of these
 * names take the new ones too, in all of libgit2.) */
#pragma once
#include <fcntl.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <sys/uio.h>
#include <unistd.h>

int vprocHostOpenWhole(const char *path, int flags, ...);
ssize_t vprocHostReadWhole(int fd, void *buf, size_t count);
ssize_t vprocHostWriteWhole(int fd, const void *buf, size_t count);
ssize_t vprocHostPreadWhole(int fd, void *buf, size_t count, off_t offset);
ssize_t vprocHostPwriteWhole(int fd, const void *buf, size_t count, off_t offset);
int vprocHostCloseWhole(int fd);
int vprocHostMkdirMasked(const char *path, mode_t mode);
FILE *vprocHostFopenMasked(const char *path, const char *mode);
mode_t vprocUmaskShim(mode_t mask);

#define open vprocHostOpenWhole
#define read vprocHostReadWhole
#define write vprocHostWriteWhole
#define pread vprocHostPreadWhole
#define pwrite vprocHostPwriteWhole
#define close vprocHostCloseWhole
#define mkdir(path, mode) vprocHostMkdirMasked((path), (mode))
#define fopen(path, mode) vprocHostFopenMasked((path), (mode))
#define umask(mask) vprocUmaskShim((mask))
