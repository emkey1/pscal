#ifndef PSCAL_IOS_SHIM_H
#define PSCAL_IOS_SHIM_H

#ifdef PSCAL_TARGET_IOS
#include <dirent.h>
#include <errno.h>
#include <poll.h>
#include <libgen.h>
#include <locale.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>
#include <pthread.h>
#include <setjmp.h>
#include "ios/tty/pscal_fd.h"
#include "ios/vproc.h"

#ifndef vprocSetCompatErrno
static inline int pscal_ios_vproc_set_compat_errno(int err) {
    errno = pscalCompatErrno(err);
    return -1;
}
#define vprocSetCompatErrno pscal_ios_vproc_set_compat_errno
#endif

int pscal_ios_open(const char *path, int oflag, ...);
int pscal_ios_openat(int fd, const char *path, int oflag, ...);
int pscal_ios_mkdirat(int fd, const char *path, mode_t mode);
ssize_t pscal_ios_read(int fd, void *buf, size_t nbyte);
ssize_t pscal_ios_write(int fd, const void *buf, size_t nbyte);
int pscal_ios_fprintf(FILE *stream, const char *format, ...);
int pscal_ios_printf(const char *format, ...);
int pscal_ios_fputs(const char *s, FILE *stream);
int pscal_ios_puts(const char *s);
size_t pscal_ios_fwrite(const void *ptr, size_t size, size_t nitems, FILE *stream);
int pscal_ios_fputc(int c, FILE *stream);
int pscal_ios_close(int fd);
int pscal_ios_dup(int fd);
int pscal_ios_dup2(int fd, int target);
int pscal_ios_fcntl(int fd, int cmd, ...);
void pscal_ios_closefrom(int lowfd);
int pscal_ios_ioctl(int fd, unsigned long request, ...);
int pscal_ios_tcgetattr(int fd, struct termios *termios_p);
int pscal_ios_tcsetattr(int fd, int optional_actions,
    const struct termios *termios_p);
int pscal_ios_isatty(int fd);
int pscal_ios_fstat(int fd, struct stat *buf);
int pscal_ios_stat(const char *path, struct stat *buf);
int pscal_ios_lstat(const char *path, struct stat *buf);
int pscal_ios_access(const char *path, int mode);
int pscal_ios_faccessat(int fd, const char *path, int mode, int flag);
int pscal_ios_utimes(const char *path, const struct timeval times[2]);
int pscal_ios_futimes(int fd, const struct timeval times[2]);
FILE *pscal_ios_fopen(const char *path, const char *mode);
DIR *pscal_ios_opendir(const char *path);
int pscal_ios_mkdir(const char *path, mode_t mode);
int pscal_ios_rmdir(const char *path);
int pscal_ios_unlink(const char *path);
int pscal_ios_remove(const char *path);
int pscal_ios_rename(const char *oldpath, const char *newpath);
int pscal_ios_link(const char *target, const char *linkpath);
int pscal_ios_mkstemp(char *templ);
char *pscal_ios_mkdtemp(char *templ);
int pscal_ios_symlink(const char *target, const char *linkpath);
char *pscal_ios_realpath(const char *path, char *resolved_path);
ssize_t pscal_ios_readlink(const char *path, char *buf, size_t bufsize);
/* The path as the host names it, for code that goes straight to libc. Free it. */
char *pscal_ios_host_path(const char *path);

extern __thread sigjmp_buf pscal_ios_fork_jmpbuf;
pid_t pscal_ios_fork_dispatch(int jump_rc);
pid_t pscal_ios_waitpid(pid_t pid, int *status, int options);
int pscal_ios_daemon(int nochdir, int noclose);
int pscal_ios_poll_devices_ready(struct pollfd *fds, nfds_t nfds, int ready);
int pscal_ios_kill(pid_t pid, int sig);
void pscal_ios__exit(int code) __attribute__((noreturn));
int pscal_ios_execv(const char *path, char *const argv[]);
int pscal_ios_execvp(const char *file, char *const argv[]);
int pscal_ios_execl(const char *path, const char *arg, ...);
int pscal_ios_execle(const char *path, const char *arg, ...);
int pscal_ios_execlp(const char *file, const char *arg, ...);

#ifndef PSCAL_IOS_SHIM_IMPLEMENTATION
# define fork() pscal_ios_fork_dispatch(sigsetjmp(pscal_ios_fork_jmpbuf, 1))
# define _exit(code) pscal_ios__exit(code)
# define waitpid(...) pscal_ios_waitpid(__VA_ARGS__)
# define daemon(...) pscal_ios_daemon(__VA_ARGS__)
# define kill(...) pscal_ios_kill(__VA_ARGS__)
# define getpid() vprocGetPidShim()
# define execv(...) pscal_ios_execv(__VA_ARGS__)
# define execvp(...) pscal_ios_execvp(__VA_ARGS__)
# define execl(...) pscal_ios_execl(__VA_ARGS__)
# define execle(...) pscal_ios_execle(__VA_ARGS__)
# define execlp(...) pscal_ios_execlp(__VA_ARGS__)

/* libc answers these in one buffer for the whole app, and scp sends the name it gets. */
# undef basename
# undef dirname
# define basename(path) vprocBasenameShim((path))
# define dirname(path) vprocDirnameShim((path))

/* libc's is the whole app's, and it crashes if two clients load a locale at once. */
# undef setlocale
# define setlocale(category, name) vprocSetlocaleShim((category), (name))

/* libc's environment is the whole app's. A client has the one its shell started it with, what it
 * changes stays its own, and it sees only what was exported, as it would in its own process.
 * `extern char **environ;` after this declares vprocEnvironShim again, compatibly. */
# undef getenv
# undef setenv
# undef unsetenv
# undef environ
# define getenv(name) vprocGetenvShim((name))
# define setenv(name, value, overwrite) vprocSetenvShim((name), (value), (overwrite))
# define unsetenv(name) vprocUnsetenvShim((name))
# define environ (*vprocEnvironShim())

# define read(...) pscal_ios_read(__VA_ARGS__)
# define open(...) pscal_ios_open(__VA_ARGS__)
# define openat(...) pscal_ios_openat(__VA_ARGS__)
# define write(...) pscal_ios_write(__VA_ARGS__)
# define fprintf(...) pscal_ios_fprintf(__VA_ARGS__)
# define printf(...) pscal_ios_printf(__VA_ARGS__)
# define fputs(...) pscal_ios_fputs(__VA_ARGS__)
# define puts(...) pscal_ios_puts(__VA_ARGS__)
/* Without these, `ssh-keygen -y` wrote the key with fwrite to the app's own stdout,
 * past the command's pipe or $(...), while its comment and newline went through. */
# define fwrite(...) pscal_ios_fwrite(__VA_ARGS__)
# define fputc(...) pscal_ios_fputc(__VA_ARGS__)
# define close(...) pscal_ios_close(__VA_ARGS__)
# define pipe(...) vprocPipeShim(__VA_ARGS__)
# define socket(...) vprocSocketShim(__VA_ARGS__)
# define socketpair(...) vprocSocketpairShim(__VA_ARGS__)
# define dup(...) pscal_ios_dup(__VA_ARGS__)
# define dup2(...) pscal_ios_dup2(__VA_ARGS__)
# define fcntl(...) pscal_ios_fcntl(__VA_ARGS__)
# define closefrom(...) pscal_ios_closefrom(__VA_ARGS__)
# define ioctl(...) pscal_ios_ioctl(__VA_ARGS__)
# define tcgetattr(fd, termios_p) pscal_ios_tcgetattr((fd), (termios_p))
# define tcsetattr(fd, opt, termios_p) \
    pscal_ios_tcsetattr((fd), (opt), (termios_p))
# define isatty(fd) pscal_ios_isatty((fd))
# undef fstat
# define fstat(fd, buf) pscal_ios_fstat((fd), (buf))
# define stat(path, buf) pscal_ios_stat((path), (buf))
# define lstat(path, buf) pscal_ios_lstat((path), (buf))
# define readlink(path, buf, bufsize) pscal_ios_readlink((path), (buf), (bufsize))
# define access(path, mode) pscal_ios_access((path), (mode))
# define faccessat(fd, path, mode, flag) \
    pscal_ios_faccessat((fd), (path), (mode), (flag))
# define utimes(path, times) pscal_ios_utimes((path), (times))
# define futimes(fd, times) pscal_ios_futimes((fd), (times))
# define chdir(path) vprocChdirShim((path))
# define getcwd(buffer, size) vprocGetcwdShim((buffer), (size))
/* vproc_shim.h may have these already. A file made here obeys the task's mask, and umask sets
 * that, not the whole app's. */
# undef fopen
# undef mkdir
# undef mkdirat
# undef creat
# undef umask
# define umask(mask) vprocUmaskShim((mask))
# define creat(path, mode) pscal_ios_open((path), O_CREAT | O_WRONLY | O_TRUNC, (mode))
# define mkdirat(fd, path, mode) pscal_ios_mkdirat((fd), (path), (mode))
# define fopen(path, mode) pscal_ios_fopen((path), (mode))
/* fflush(NULL) is about this command's streams. libc's waits for those of every command in the app. */
# define fflush(stream) ((stream) ? (fflush)(stream) : vprocFlushStreams())
# define opendir(path) pscal_ios_opendir((path))
# define mkdir(path, mode) pscal_ios_mkdir((path), (mode))
# define rmdir(path) pscal_ios_rmdir((path))
# define unlink(path) pscal_ios_unlink((path))
# define remove(path) pscal_ios_remove((path))
# define rename(oldpath, newpath) pscal_ios_rename((oldpath), (newpath))
# define link(target, linkpath) pscal_ios_link((target), (linkpath))
# undef mkstemp
# define mkstemp(templ) pscal_ios_mkstemp((templ))
# undef mkdtemp
# define mkdtemp(templ) pscal_ios_mkdtemp((templ))
# define symlink(target, linkpath) pscal_ios_symlink((target), (linkpath))
# define pthread_create(thread, attr, start_routine, arg) \
    vprocPthreadCreateShim((thread), (attr), (start_routine), (arg))
#endif

#endif /* PSCAL_TARGET_IOS */

#endif /* PSCAL_IOS_SHIM_H */
