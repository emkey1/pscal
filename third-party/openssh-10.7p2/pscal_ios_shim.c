#define PSCAL_IOS_SHIM_IMPLEMENTATION
#include "pscal_ios_shim.h"

#ifdef PSCAL_TARGET_IOS

/*
 * The iOS build injects src/ios/vproc_shim.h with -include, which defines
 * syscall-like macros (open/read/fstat/...).
 *
 * This file is the implementation of PSCAL's OpenSSH shim and must call the
 * underlying libc/syscall APIs directly unless it intentionally calls vproc
 * helpers. Undefine injected macros before libc headers are parsed so normal
 * declarations remain visible.
 */
#ifdef waitpid
#undef waitpid
#endif
#ifdef kill
#undef kill
#endif
#ifdef read
#undef read
#endif
#ifdef write
#undef write
#endif
#ifdef dup
#undef dup
#endif
#ifdef dup2
#undef dup2
#endif
#ifdef close
#undef close
#endif
#ifdef fsync
#undef fsync
#endif
#ifdef pipe
#undef pipe
#endif
#ifdef socket
#undef socket
#endif
#ifdef accept
#undef accept
#endif
#ifdef socketpair
#undef socketpair
#endif
#ifdef fstat
#undef fstat
#endif
#ifdef stat
#undef stat
#endif
#ifdef lstat
#undef lstat
#endif
#ifdef chmod
#undef chmod
#endif
#ifdef chown
#undef chown
#endif
#ifdef fchmod
#undef fchmod
#endif
#ifdef fchown
#undef fchown
#endif
#ifdef ioctl
#undef ioctl
#endif
#ifdef lseek
#undef lseek
#endif
#ifdef isatty
#undef isatty
#endif
#ifdef open
#undef open
#endif
#ifdef pthread_create
#undef pthread_create
#endif

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdarg.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef PATH_MAX
#define PATH_MAX 4096
#endif

#include "common/runtime_tty.h"
#include "common/path_truncate.h"
#include "ios/tty/pscal_fd.h"
#include "ios/tty/pscal_compat.h"
#include "ios/vproc.h"

/* This file gets no macros from pscal_ios_shim.h, and it reads what its client was given. */
#undef getenv
#define getenv(name) vprocGetenvShim((name))

#ifndef vprocSetCompatErrno
static int pscal_ios_set_compat_errno(int err) {
    errno = pscalCompatErrno(err);
    return -1;
}
#define vprocSetCompatErrno pscal_ios_set_compat_errno
#endif

__attribute__((weak)) void pscalRuntimeDebugLog(const char *message);

int pscal_openssh_ssh_main(int argc, char **argv);
int pscal_openssh_scp_main(int argc, char **argv);
int pscal_openssh_sftp_main(int argc, char **argv);
int smallclueRunRsync(int argc, char **argv);
int smallclueLsCommand(int argc, char **argv);
int pscalVprocTestChildMain(int argc, char **argv);

typedef struct {
    int fd;
    int writer;
    bool active;
    struct termios term;
} pscal_ios_virtual_tty;

static pthread_mutex_t g_pscal_ios_tty_lock = PTHREAD_MUTEX_INITIALIZER;
static pscal_ios_virtual_tty g_pscal_ios_virtual_ttys[8];
__thread sigjmp_buf pscal_ios_fork_jmpbuf;

static int pscal_ios_translate_fd(int fd);
static int pscal_ios_register_virtual_tty(void);
static const char *pscal_ios_effective_path(const char *path,
    char *buffer, size_t buflen);

static bool pscal_ios_debug_enabled(void) {
    const char *tool_debug = getenv("PSCALI_TOOL_DEBUG");
    const char *ssh_debug = getenv("PSCALI_SSH_DEBUG");
    if ((tool_debug && *tool_debug && strcmp(tool_debug, "0") != 0) ||
        (ssh_debug && *ssh_debug && strcmp(ssh_debug, "0") != 0)) {
        return true;
    }
    return false;
}

static void pscal_ios_debug_log(const char *fmt, ...) {
    if (!pscal_ios_debug_enabled() || !fmt) {
        return;
    }
    char buf[256];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    if (&pscalRuntimeDebugLog != NULL) {
        pscalRuntimeDebugLog(buf);
    } else {
        fprintf(stderr, "%s\n", buf);
    }
}

static const char *pscal_ios_basename(const char *path) {
    if (!path) {
        return NULL;
    }
    const char *slash = strrchr(path, '/');
    return slash ? slash + 1 : path;
}

static int pscal_ios_askpass_main(int argc, char **argv) {
    (void)argc;
    const char *prompt = (argc > 1) ? argv[1] : "Password: ";
    if (prompt && *prompt) {
        fputs(prompt, stderr);
        if (prompt[strlen(prompt) - 1] != ' ') {
            fputc(' ', stderr);
        }
        fflush(stderr);
    }
    char buf[512];
    if (!fgets(buf, sizeof(buf), stdin)) {
        return 1;
    }
    fputs(buf, stdout);
    fflush(stdout);
    return 0;
}

static bool pscal_ios_env_has_absolute_path(const char *name) {
    if (!name || !*name) {
        return false;
    }
    const char *value = getenv(name);
    if (!value) {
        return false;
    }
    while (*value == ' ' || *value == '\t') {
        value++;
    }
    return value[0] == '/';
}

static size_t pscal_ios_trimmed_path_length(const char *path) {
    if (!path || path[0] == '\0') {
        return 0;
    }
    size_t len = strlen(path);
    while (len > 1 && path[len - 1] == '/') {
        len--;
    }
    return len;
}

static bool pscal_ios_paths_equal_normalized(const char *lhs, const char *rhs) {
    size_t lhs_len = pscal_ios_trimmed_path_length(lhs);
    size_t rhs_len = pscal_ios_trimmed_path_length(rhs);
    if (lhs_len == 0 || rhs_len == 0 || lhs_len != rhs_len) {
        return false;
    }
    return strncmp(lhs, rhs, lhs_len) == 0;
}

static bool pscal_ios_path_truncate_is_home_fallback(void) {
    if (pscal_ios_env_has_absolute_path("PSCALI_CONTAINER_ROOT")) {
        return false;
    }
    const char *truncate = getenv("PATH_TRUNCATE");
    const char *home = getenv("HOME");
    if (!truncate || truncate[0] != '/' || !home || home[0] != '/') {
        return false;
    }
    return pscal_ios_paths_equal_normalized(truncate, home);
}

static bool pscal_ios_path_truncate_context_active(void) {
    if (pscal_ios_env_has_absolute_path("PSCALI_CONTAINER_ROOT")) {
        return true;
    }
    if (pscal_ios_env_has_absolute_path("PATH_TRUNCATE")) {
        return !pscal_ios_path_truncate_is_home_fallback();
    }
    if (vprocCurrent() != NULL) {
        return !pscal_ios_path_truncate_is_home_fallback();
    }
    return false;
}

static bool pscal_ios_path_is_devtty(const char *path) {
    if (path == NULL) {
        return false;
    }
    if (strcmp(path, "/dev/tty") == 0) {
        return true;
    }
    if (strcmp(path, "/private/dev/tty") == 0) {
        return true;
    }
    return false;
}

static int pscal_ios_open_devtty(int oflag) {
    VProc *vp = vprocCurrent();
    if (vp) {
        /* The tab's terminal, whatever stdin is: a prompt has to reach the screen with
         * stdin or stderr on a file. Stdin stands in only where there is none. */
        int ttyfd = vprocOpenShim("/dev/tty", oflag & ~(O_CREAT | O_TRUNC | O_EXCL));
        if (ttyfd >= 0) {
            return ttyfd;
        }
        int dupfd = vprocDup(vp, STDIN_FILENO);
        if (dupfd >= 0) {
            return dupfd;
        }
        errno = ENOTTY;
        return -1;
    }
    if (!pscalRuntimeStdinIsInteractive()) {
        errno = ENOTTY;
        return -1;
    }
    return pscal_ios_register_virtual_tty();
}

static bool pscal_ios_get_clean_sysroot(char *out, size_t outlen) {
    if (!out || outlen == 0) {
        return false;
    }
    const char *root = getenv("PSCALI_SYSFILES_ROOT");
    if (!root || *root == '\0') {
        return false;
    }
    size_t root_len = strlen(root);
    if (root_len == 0 || root_len >= outlen) {
        return false;
    }
    memcpy(out, root, root_len);
    out[root_len] = '\0';
    while (root_len > 1 && out[root_len - 1] == '/') {
        out[--root_len] = '\0';
    }
    return true;
}

static bool pscal_ios_translate_etc_path(const char *path, char *out,
    size_t outlen) {
    if (path == NULL || out == NULL || outlen == 0) {
        return false;
    }
    static const char *kPrefixes[] = {
        "/etc/ssh",
        "/private/etc/ssh"
    };
    size_t matched_len = 0;
    for (size_t i = 0; i < sizeof(kPrefixes) / sizeof(kPrefixes[0]); ++i) {
        const char *prefix = kPrefixes[i];
        size_t prefix_len = strlen(prefix);
        if (strncmp(path, prefix, prefix_len) == 0 &&
            (path[prefix_len] == '\0' || path[prefix_len] == '/')) {
            matched_len = prefix_len;
            break;
        }
    }
    if (matched_len == 0) {
        return false;
    }

    char sysroot[PATH_MAX];
    if (!pscal_ios_get_clean_sysroot(sysroot, sizeof(sysroot))) {
        return false;
    }
    size_t sysroot_len = strlen(sysroot);
    if (sysroot_len == 0) {
        return false;
    }
    if (strncmp(path, sysroot, sysroot_len) == 0 &&
        (path[sysroot_len] == '\0' || path[sysroot_len] == '/')) {
        return false;
    }

    const char *suffix = path + matched_len;
    if (*suffix == '/') {
        ++suffix;
    }
    int written;
    if (*suffix != '\0') {
        written = snprintf(out, outlen, "%s/etc/ssh/%s", sysroot, suffix);
    } else {
        written = snprintf(out, outlen, "%s/etc/ssh", sysroot);
    }
    if (written <= 0 || (size_t)written >= outlen) {
        return false;
    }
    return true;
}

static bool pscal_ios_virtual_tty_snapshot(int fd,
    pscal_ios_virtual_tty *out) {
    bool found = false;
    int key = pscal_ios_translate_fd(fd);
    pthread_mutex_lock(&g_pscal_ios_tty_lock);
    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        const pscal_ios_virtual_tty *entry = &g_pscal_ios_virtual_ttys[i];
        if (entry->active && entry->fd == key) {
            if (out) {
                *out = *entry;
            }
            found = true;
            break;
        }
    }
    pthread_mutex_unlock(&g_pscal_ios_tty_lock);
    return found;
}

static bool pscal_ios_virtual_tty_release(int fd, int *writer_out) {
    bool released = false;
    int key = pscal_ios_translate_fd(fd);
    pthread_mutex_lock(&g_pscal_ios_tty_lock);
    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        pscal_ios_virtual_tty *entry = &g_pscal_ios_virtual_ttys[i];
        if (entry->active && entry->fd == key) {
            if (writer_out) {
                *writer_out = entry->writer;
            }
            entry->active = false;
            entry->fd = -1;
            entry->writer = -1;
            released = true;
            break;
        }
    }
    pthread_mutex_unlock(&g_pscal_ios_tty_lock);
    return released;
}

static bool pscal_ios_virtual_tty_update_termios(int fd,
    const struct termios *termios_p) {
    bool updated = false;
    if (!termios_p) {
        return true;
    }
    int key = pscal_ios_translate_fd(fd);
    pthread_mutex_lock(&g_pscal_ios_tty_lock);
    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        pscal_ios_virtual_tty *entry = &g_pscal_ios_virtual_ttys[i];
        if (entry->active && entry->fd == key) {
            entry->term = *termios_p;
            updated = true;
            break;
        }
    }
    pthread_mutex_unlock(&g_pscal_ios_tty_lock);
    return updated;
}

static bool pscal_ios_virtual_tty_exists(int fd) {
    return pscal_ios_virtual_tty_snapshot(fd, NULL);
}

static int pscal_ios_relocate_host_fd(int fd) {
    if (fd < 0) {
        return fd;
    }
    if (vprocCurrent() == NULL) {
        return fd;
    }
    if (fd >= 256) {
        return fd;
    }
    int relocated = fcntl(fd, F_DUPFD_CLOEXEC, 256);
    if (relocated < 0 && errno == EINVAL) {
        relocated = fcntl(fd, F_DUPFD, 256);
        if (relocated >= 0) {
            (void)fcntl(relocated, F_SETFD, FD_CLOEXEC);
        }
    }
    if (relocated < 0) {
        return fd;
    }
    (void)close(fd);
    return relocated;
}

static bool pscal_ios_stream_uses_session_write(FILE *stream) {
    return stream == stdout || stream == stderr;
}

static int pscal_ios_vfprintf(FILE *stream, const char *format, va_list ap) {
    if (!stream || !format) {
        errno = EINVAL;
        return -1;
    }
    if (!pscal_ios_stream_uses_session_write(stream)) {
        return vfprintf(stream, format, ap);
    }

    va_list measure_ap;
    va_copy(measure_ap, ap);
    int required = vsnprintf(NULL, 0, format, measure_ap);
    va_end(measure_ap);
    if (required < 0) {
        return -1;
    }

    size_t len = (size_t)required;
    char stack_buf[512];
    char *dyn_buf = NULL;
    char *buf = stack_buf;
    if (len + 1 > sizeof(stack_buf)) {
        dyn_buf = (char *)malloc(len + 1);
        if (!dyn_buf) {
            errno = ENOMEM;
            return -1;
        }
        buf = dyn_buf;
    }

    va_list write_ap;
    va_copy(write_ap, ap);
    int rendered = vsnprintf(buf, len + 1, format, write_ap);
    va_end(write_ap);
    if (rendered < 0) {
        free(dyn_buf);
        return -1;
    }

    int out_fd = fileno(stream);
    if (out_fd < 0) {
        free(dyn_buf);
        errno = EBADF;
        return -1;
    }

    size_t off = 0;
    while (off < len) {
        ssize_t n = pscal_ios_write(out_fd, buf + off, len - off);
        if (n <= 0) {
            free(dyn_buf);
            return -1;
        }
        off += (size_t)n;
    }

    free(dyn_buf);
    return rendered;
}

int pscal_ios_fprintf(FILE *stream, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    int rc = pscal_ios_vfprintf(stream, format, ap);
    va_end(ap);
    return rc;
}

int pscal_ios_printf(const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    int rc = pscal_ios_vfprintf(stdout, format, ap);
    va_end(ap);
    return rc;
}

int pscal_ios_fputs(const char *s, FILE *stream) {
    if (!stream || !s) {
        errno = EINVAL;
        return EOF;
    }
    if (!pscal_ios_stream_uses_session_write(stream)) {
        return fputs(s, stream);
    }
    int out_fd = fileno(stream);
    if (out_fd < 0) {
        errno = EBADF;
        return EOF;
    }
    size_t len = strlen(s);
    size_t off = 0;
    while (off < len) {
        ssize_t n = pscal_ios_write(out_fd, s + off, len - off);
        if (n <= 0) {
            return EOF;
        }
        off += (size_t)n;
    }
    return 0;
}

size_t pscal_ios_fwrite(const void *ptr, size_t size, size_t nitems, FILE *stream) {
    if (!stream || (!ptr && size != 0 && nitems != 0)) {
        errno = EINVAL;
        return 0;
    }
    if (!pscal_ios_stream_uses_session_write(stream)) {
        return fwrite(ptr, size, nitems, stream);
    }
    if (size == 0 || nitems == 0) {
        return 0;
    }
    int out_fd = fileno(stream);
    if (out_fd < 0) {
        errno = EBADF;
        return 0;
    }
    const char *bytes = (const char *)ptr;
    size_t len = size * nitems;
    size_t off = 0;
    while (off < len) {
        ssize_t n = pscal_ios_write(out_fd, bytes + off, len - off);
        if (n <= 0) {
            return off / size;
        }
        off += (size_t)n;
    }
    return nitems;
}

int pscal_ios_fputc(int c, FILE *stream) {
    unsigned char ch = (unsigned char)c;
    if (pscal_ios_fwrite(&ch, 1, 1, stream) != 1) {
        return EOF;
    }
    return ch;
}

int pscal_ios_puts(const char *s) {
    const char *text = s ? s : "(null)";
    int rc = pscal_ios_fputs(text, stdout);
    if (rc == EOF) {
        return EOF;
    }
    if (pscal_ios_write(STDOUT_FILENO, "\n", 1) != 1) {
        return EOF;
    }
    return 1;
}

static int pscal_ios_translate_fd(int fd) {
    VProc *vp = vprocCurrent();
    if (!vp) {
        return fd;
    }
    int saved_errno = errno;
    int host_fd = vprocTranslateFd(vp, fd);
    if (host_fd < 0) {
        errno = saved_errno;
        return fd;
    }
    return host_fd;
}

static bool pscal_ios_fd_is_vproc_managed(int fd) {
    VProc *vp = vprocCurrent();
    if (!vp) {
        return false;
    }
    int saved_errno = errno;
    int host_fd = vprocTranslateFd(vp, fd);
    if (host_fd >= 0) {
        errno = saved_errno;
        return true;
    }
    struct pscal_fd *pscal_fd = vprocGetPscalFd(vp, fd);
    if (pscal_fd) {
        pscal_fd_close(pscal_fd);
        errno = saved_errno;
        return true;
    }
    errno = saved_errno;
    return false;
}

static bool pscal_ios_session_stdio_matches(int fd) {
    if (fd != STDIN_FILENO && fd != STDOUT_FILENO && fd != STDERR_FILENO) {
        return false;
    }
    VProc *vp = vprocCurrent();
    if (!vp) {
        return false;
    }
    VProcSessionStdio *session = vprocSessionStdioCurrent();
    if (!session) {
        return false;
    }
    int host_fd = vprocTranslateFd(vp, fd);
    if (host_fd >= 0) {
        int session_fd = -1;
        if (fd == STDIN_FILENO) {
            session_fd = session->stdin_host_fd;
        } else if (fd == STDOUT_FILENO) {
            session_fd = session->stdout_host_fd;
        } else {
            session_fd = session->stderr_host_fd;
        }
        if (session_fd < 0) {
            return false;
        }
        struct stat host_st;
        struct stat session_st;
        if (fstat(host_fd, &host_st) != 0 || fstat(session_fd, &session_st) != 0) {
            return false;
        }
        return host_st.st_dev == session_st.st_dev &&
               host_st.st_ino == session_st.st_ino;
    }

    struct pscal_fd *session_pscal_fd = NULL;
    if (fd == STDIN_FILENO) {
        session_pscal_fd = session->stdin_pscal_fd ? session->stdin_pscal_fd : session->pty_slave;
    } else if (fd == STDOUT_FILENO) {
        session_pscal_fd = session->stdout_pscal_fd ? session->stdout_pscal_fd : session->pty_slave;
    } else {
        session_pscal_fd = session->stderr_pscal_fd ? session->stderr_pscal_fd : session->pty_slave;
    }
    if (!session_pscal_fd) {
        return false;
    }

    struct pscal_fd *pscal_fd = vprocGetPscalFd(vp, fd);
    if (!pscal_fd) {
        return false;
    }
    bool matches = (pscal_fd == session_pscal_fd);
    pscal_fd_close(pscal_fd);
    return matches;
}

static void pscal_ios_init_termios(struct termios *out) {
    if (!out) {
        return;
    }
    if (tcgetattr(STDIN_FILENO, out) == 0) {
        return;
    }
    if (tcgetattr(STDOUT_FILENO, out) == 0) {
        return;
    }
    memset(out, 0, sizeof(*out));
    out->c_lflag = ECHO | ICANON;
}

static int pscal_ios_register_virtual_tty(void) {
    int read_fd = dup(pscal_ios_translate_fd(STDIN_FILENO));
    if (read_fd == -1) {
        return -1;
    }
    int write_fd = dup(pscal_ios_translate_fd(STDOUT_FILENO));
    if (write_fd == -1) {
        write_fd = dup(pscal_ios_translate_fd(STDERR_FILENO));
        if (write_fd == -1) {
            close(read_fd);
            return -1;
        }
    }

    struct termios defaults;
    pscal_ios_init_termios(&defaults);

    pthread_mutex_lock(&g_pscal_ios_tty_lock);
    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        pscal_ios_virtual_tty *entry = &g_pscal_ios_virtual_ttys[i];
        if (!entry->active) {
            entry->fd = read_fd;
            entry->writer = write_fd;
            entry->active = true;
            entry->term = defaults;
            pthread_mutex_unlock(&g_pscal_ios_tty_lock);
            return read_fd;
        }
    }
    pthread_mutex_unlock(&g_pscal_ios_tty_lock);

    close(read_fd);
    close(write_fd);
    errno = EMFILE;
    return -1;
}

static void pscal_ios_ensure_std_virtual_tty(int fd) {
    if (fd != STDIN_FILENO && fd != STDOUT_FILENO && fd != STDERR_FILENO) {
        return;
    }

    bool interactive = false;
    if (pscal_ios_session_stdio_matches(fd)) {
        interactive = true;
    }
    if (fd == STDIN_FILENO) {
        interactive = interactive || pscalRuntimeStdinIsInteractive();
    } else if (fd == STDOUT_FILENO) {
        interactive = interactive || pscalRuntimeStdoutIsInteractive();
    } else if (fd == STDERR_FILENO) {
        interactive = interactive || pscalRuntimeStderrIsInteractive();
    }

    if (!interactive) {
        return;
    }

    if (pscal_ios_virtual_tty_exists(fd)) {
        return;
    }

    struct termios defaults;
    pscal_ios_init_termios(&defaults);

    int host_fd = pscal_ios_translate_fd(fd);
    pthread_mutex_lock(&g_pscal_ios_tty_lock);
    // Double check active status under lock
    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        if (g_pscal_ios_virtual_ttys[i].active &&
            g_pscal_ios_virtual_ttys[i].fd == host_fd) {
            pthread_mutex_unlock(&g_pscal_ios_tty_lock);
            return;
        }
    }

    for (size_t i = 0; i < sizeof(g_pscal_ios_virtual_ttys) /
         sizeof(g_pscal_ios_virtual_ttys[0]); ++i) {
        pscal_ios_virtual_tty *entry = &g_pscal_ios_virtual_ttys[i];
        if (!entry->active) {
            entry->fd = host_fd;
            // For std streams, we map the writer to the fd itself
            // (or -1 for stdin to indicate no writing).
            // This ensures pscal_ios_write writes to the correct fd.
            entry->writer = (fd == STDIN_FILENO) ? -1 : host_fd;
            entry->active = true;
            entry->term = defaults;
            break;
        }
    }
    pthread_mutex_unlock(&g_pscal_ios_tty_lock);
}

int pscal_ios_open(const char *path, int oflag, ...) {
    mode_t mode = 0;
    bool has_mode = false;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
        has_mode = true;
    }

    if (path != NULL && pscal_ios_path_is_devtty(path)) {
        return pscal_ios_open_devtty(oflag);
    }

    char remapped[PATH_MAX];
    const char *target_path = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target_path == NULL) {
        errno = EFAULT;
        return -1;
    }

    /* What it makes obeys the task's mask: libc's open would use the host's, the session shell's. */
    int fd;
    if (has_mode) {
        fd = vprocHostOpenMasked(target_path, oflag, mode);
    } else {
        fd = open(target_path, oflag);
    }
    return pscal_ios_relocate_host_fd(fd);
}

int pscal_ios_openat(int fd, const char *path, int oflag, ...) {
    mode_t mode = 0;
    bool has_mode = false;
    if (oflag & O_CREAT) {
        va_list ap;
        va_start(ap, oflag);
        mode = (mode_t)va_arg(ap, int);
        va_end(ap);
        has_mode = true;
    }

    if (!path) {
        errno = EFAULT;
        return -1;
    }

    if (pscal_ios_path_is_devtty(path)) {
        return pscal_ios_open_devtty(oflag);
    }

    char remapped[PATH_MAX];
    const char *target_path = path;
    if (path[0] == '/') {
        target_path = pscal_ios_effective_path(path, remapped, sizeof(remapped));
        if (target_path == NULL) {
            errno = EFAULT;
            return -1;
        }
    } else {
#if defined(AT_FDCWD)
        if (fd == AT_FDCWD) {
            target_path = pscal_ios_effective_path(path, remapped, sizeof(remapped));
            if (target_path == NULL) {
                errno = EFAULT;
                return -1;
            }
        }
#endif
    }

    int fd_host = pscal_ios_translate_fd(fd);
    int opened;
    if (has_mode) {
        opened = vprocHostOpenatMasked(fd_host, target_path, oflag, mode);
    } else {
        opened = openat(fd_host, target_path, oflag);
    }
    return pscal_ios_relocate_host_fd(opened);
}

ssize_t pscal_ios_read(int fd, void *buf, size_t nbyte) {
    if (fd == STDIN_FILENO) {
        ssize_t res = vprocReadShim(fd, buf, nbyte);
        if (res < 0 && getenv("PSCALI_TOOL_DEBUG")) {
            int saved_errno = errno;
            VProc *vp = vprocCurrent();
            int host = -1;
            int host_errno = 0;
            if (vp) {
                host = vprocTranslateFd(vp, fd);
                host_errno = errno;
            }
            fprintf(stderr,
                    "[pscal-ios-read] fd=%d res=%zd errno=%d vp=%p host=%d host_errno=%d\n",
                    fd, res, saved_errno, (void *)vp, host, host_errno);
            errno = saved_errno;
        }
        return res;
    }
    VProc *vp = vprocCurrent();
    if (vp) {
        int saved_errno = errno;
        int host_fd = vprocTranslateFd(vp, fd);
        if (host_fd >= 0) {
            errno = saved_errno;
            return vprocReadShim(fd, buf, nbyte);
        }
        struct pscal_fd *pscal_fd = vprocGetPscalFd(vp, fd);
        if (pscal_fd) {
            pscal_fd_close(pscal_fd);
            errno = saved_errno;
            return vprocReadShim(fd, buf, nbyte);
        }
        errno = saved_errno;
    }
    int host_fd = pscal_ios_translate_fd(fd);
    VProcSessionStdio *session = vprocSessionStdioCurrent();
    if (session && session->stdin_host_fd >= 0 &&
        session->stdin_host_fd == host_fd) {
        int flags = fcntl(host_fd, F_GETFL, 0);
        bool nonblocking = (flags >= 0) && ((flags & O_NONBLOCK) != 0);
        return vprocSessionReadInputShimMode(buf, nbyte, nonblocking);
    }
    return read(host_fd, buf, nbyte);
}

ssize_t pscal_ios_write(int fd, const void *buf, size_t nbyte) {
    VProc *vp = vprocCurrent();
    if (vp && pscal_ios_fd_is_vproc_managed(fd)) {
        return vprocWriteShim(fd, buf, nbyte);
    }
    pscal_ios_virtual_tty entry;
    if (pscal_ios_virtual_tty_snapshot(fd, &entry)) {
        int target = entry.writer >= 0 ? entry.writer : pscal_ios_translate_fd(fd);
        return write(target, buf, nbyte);
    }
    return write(pscal_ios_translate_fd(fd), buf, nbyte);
}

/* A socket ssh opened is on its task's list of host descriptors, and vprocHostClose() takes it
 * off. Closed behind the list's back, the number would be closed once more when the task ends,
 * by then perhaps another tab's. */
int pscal_ios_close(int fd) {
    if (fd >= 0 && fd <= 2) {
        int writer = -1;
        pscal_ios_virtual_tty_release(fd, &writer);
        return 0;
    }
    if (!pscal_ios_fd_is_vproc_managed(fd)) {
        int writer = -1;
        if (pscal_ios_virtual_tty_release(fd, &writer) && writer >= 0 &&
            writer != fd) {
            (void)vprocHostClose(pscal_ios_translate_fd(writer));
        }
        return vprocHostClose(pscal_ios_translate_fd(fd));
    }
    {
        int res = vprocCloseShim(fd);
        if (res == 0 || errno != EBADF) {
            return res;
        }
    }
    int writer = -1;
    if (pscal_ios_virtual_tty_release(fd, &writer) && writer >= 0 &&
        writer != fd) {
        int writer_res = vprocCloseShim(writer);
        if (writer_res < 0 && errno == EBADF) {
            vprocHostClose(pscal_ios_translate_fd(writer));
        }
    }
    return vprocHostClose(pscal_ios_translate_fd(fd));
}

int pscal_ios_dup(int fd) {
    VProc *vp = vprocCurrent();
    if (!vp) {
        return dup(fd);
    }
    int duped = vprocDup(vp, fd);
    if (duped >= 0) {
        return duped;
    }
    int saved_errno = errno;
    if (saved_errno != EBADF) {
        return -1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0) {
        errno = saved_errno;
        return -1;
    }
    int host_dup = vprocHostDup(fd);
    if (host_dup < 0) {
        return -1;
    }
    int slot = vprocAdoptHostFd(vp, host_dup);
    if (slot < 0) {
        vprocHostClose(host_dup);
        return -1;
    }
    return slot;
}

int pscal_ios_dup2(int fd, int target) {
    if (target < 0) {
        errno = EBADF;
        return -1;
    }
    VProc *vp = vprocCurrent();
    if (!vp) {
        return dup2(fd, target);
    }
    int rc = vprocDup2(vp, fd, target);
    if (rc >= 0) {
        return rc;
    }
    int saved_errno = errno;
    if (saved_errno != EBADF) {
        return -1;
    }
    struct stat st;
    if (fstat(fd, &st) != 0) {
        errno = saved_errno;
        return -1;
    }
    return vprocRestoreHostFd(vp, target, fd);
}

int pscal_ios_fcntl(int fd, int cmd, ...) {
    va_list ap;
    void *ptr_arg = NULL;
    long int_arg = 0;
    bool has_arg = true;
    bool ptr_variant = false;
    switch (cmd) {
        case F_GETFD:
        case F_GETFL:
#ifdef F_GETOWN
        case F_GETOWN:
#endif
#ifdef F_GETSIG
        case F_GETSIG:
#endif
            has_arg = false;
            break;
        case F_GETLK:
        case F_SETLK:
        case F_SETLKW:
            ptr_variant = true;
            break;
        default:
            break;
    }
    va_start(ap, cmd);
    if (has_arg) {
        if (ptr_variant) {
            ptr_arg = va_arg(ap, void *);
        } else {
            int_arg = va_arg(ap, long);
        }
    }
    va_end(ap);

    int target_fd = fd;
    VProc *vp = vprocCurrent();
    if (vp) {
        int translated = vprocTranslateFd(vp, fd);
        if (translated >= 0) {
            target_fd = translated;
        }
    } else {
        target_fd = pscal_ios_translate_fd(fd);
    }

    if (!has_arg) {
        return fcntl(target_fd, cmd);
    }
    if (ptr_variant) {
        return fcntl(target_fd, cmd, ptr_arg);
    }
    return fcntl(target_fd, cmd, int_arg);
}

void pscal_ios_closefrom(int lowfd) {
    if (lowfd < 0) {
        lowfd = 0;
    }
    VProc *vp = vprocCurrent();
    if (!vp) {
        /* Never close process-global FDs inside the PSCAL app runtime. */
        return;
    }
    /*
     * Sweep through descriptor numbers via the shim close path so we close:
     * 1) virtual descriptor-table entries, and
     * 2) host descriptors that are explicitly owned by this VProc.
     * This keeps closefrom() semantics for OpenSSH while avoiding closure of
     * unrelated process-global descriptors from other sessions/tabs.
     */
    long maxfd = sysconf(_SC_OPEN_MAX);
    if (maxfd <= 0 || maxfd > 32768) {
        maxfd = 32768;
    }
    /*
     * What's below lowfd stays open, so the host descriptors behind it do too.
     * This task owns them, and their numbers are up in the sweep.
     */
    int kept[64];
    size_t kept_count = 0;
    for (int fd = 0; fd < lowfd && kept_count < sizeof(kept) / sizeof(kept[0]); ++fd) {
        int host = vprocTranslateFd(vp, fd);
        if (host >= lowfd) {
            kept[kept_count++] = host;
        }
    }
    for (int fd = lowfd; fd < (int)maxfd; ++fd) {
        bool is_kept = false;
        for (size_t i = 0; i < kept_count && !is_kept; ++i) {
            is_kept = kept[i] == fd;
        }
        if (is_kept) {
            /* Only a slot with this number, if there is one. */
            (void)vprocClose(vp, fd);
        } else {
            (void)vprocCloseShim(fd);
        }
    }
}

int pscal_ios_tcgetattr(int fd, struct termios *termios_p) {
    VProc *vp = vprocCurrent();
    if (vp) {
#ifdef TIOCGETA
        return vprocIoctlShim(fd, TIOCGETA, termios_p);
#elif defined(TCGETS)
        return vprocIoctlShim(fd, TCGETS, termios_p);
#else
        return vprocIoctlShim(fd, 0, termios_p);
#endif
    }
    pscal_ios_ensure_std_virtual_tty(fd);
    pscal_ios_virtual_tty entry;
    if (pscal_ios_virtual_tty_snapshot(fd, &entry)) {
        if (termios_p) {
            *termios_p = entry.term;
        }
        return 0;
    }
    return tcgetattr(fd, termios_p);
}

int pscal_ios_tcsetattr(int fd, int optional_actions,
    const struct termios *termios_p) {
    VProc *vp = vprocCurrent();
    if (vp) {
#ifdef TIOCSETA
        unsigned long request = (unsigned long)TIOCSETA;
        if (optional_actions == TCSADRAIN) {
            request = (unsigned long)TIOCSETAW;
        } else if (optional_actions == TCSAFLUSH) {
            request = (unsigned long)TIOCSETAF;
        }
        return vprocIoctlShim(fd, request, termios_p);
#elif defined(TCSETS)
        unsigned long request = (unsigned long)TCSETS;
        if (optional_actions == TCSADRAIN) {
            request = (unsigned long)TCSETSW;
        } else if (optional_actions == TCSAFLUSH) {
            request = (unsigned long)TCSETSF;
        }
        return vprocIoctlShim(fd, request, termios_p);
#else
        return vprocIoctlShim(fd, 0, termios_p);
#endif
    }
    pscal_ios_ensure_std_virtual_tty(fd);
    if (pscal_ios_virtual_tty_update_termios(fd, termios_p)) {
        return 0;
    }
    return tcsetattr(fd, optional_actions, termios_p);
}

int pscal_ios_isatty(int fd) {
    VProc *vp = vprocCurrent();
    if (vp) {
        int rc = vprocIsattyShim(fd);
        if (rc == 1) {
            return 1;
        }
        if (fd == STDIN_FILENO || fd == STDOUT_FILENO || fd == STDERR_FILENO) {
            if (pscal_ios_session_stdio_matches(fd)) {
                return 1;
            }
            if (fd == STDIN_FILENO && pscalRuntimeStdinIsInteractive()) {
                return 1;
            }
            if (fd == STDOUT_FILENO && pscalRuntimeStdoutIsInteractive()) {
                return 1;
            }
            if (fd == STDERR_FILENO && pscalRuntimeStderrIsInteractive()) {
                return 1;
            }
        }
        return rc;
    }
    pscal_ios_ensure_std_virtual_tty(fd);
    if (pscal_ios_virtual_tty_exists(fd)) {
        return 1;
    }
    return isatty(pscal_ios_translate_fd(fd));
}

int pscal_ios_fstat(int fd, struct stat *buf) {
    if (!buf) {
        errno = EFAULT;
        return -1;
    }

    if (fstat(fd, buf) == 0) {
        return 0;
    }

    /*
     * In mixed host/vproc flows (common on iOS OpenSSH), descriptors may be
     * virtualized. Only fall back when the host fstat path reports EBADF.
     */
    if (errno == EBADF && vprocCurrent() != NULL) {
        return vprocFstatShim(fd, buf);
    }
    return -1;
}

int pscal_ios_ioctl(int fd, unsigned long request, ...) {
    va_list ap;
    void *arg = NULL;
    va_start(ap, request);
    if (request != (unsigned long)0) {
        arg = va_arg(ap, void *);
    }
    va_end(ap);

    VProc *vp = vprocCurrent();
    if (vp) {
        return vprocIoctlShim(fd, request, arg);
    }

    pscal_ios_ensure_std_virtual_tty(fd);

    if (pscal_ios_virtual_tty_exists(fd) &&
        request == (unsigned long)TIOCGWINSZ && arg != NULL) {
        struct winsize *wsz = (struct winsize *)arg;
        memset(wsz, 0, sizeof(*wsz));
        unsigned short rows = (unsigned short)pscalRuntimeDetectWindowRows();
        unsigned short cols = (unsigned short)pscalRuntimeDetectWindowCols();
        if (rows == 0) {
            rows = 24;
        }
        if (cols == 0) {
            cols = 80;
        }
        wsz->ws_row = rows;
        wsz->ws_col = cols;
        return 0;
    }

    if (pscal_ios_virtual_tty_exists(fd) &&
        request == (unsigned long)TIOCSWINSZ && arg != NULL) {
        struct winsize *wsz = (struct winsize *)arg;
        char buffer[16];
        if (wsz->ws_col > 0) {
            snprintf(buffer, sizeof(buffer), "%u", (unsigned)wsz->ws_col);
            vprocSetenvShim("COLUMNS", buffer, 1);
        }
        if (wsz->ws_row > 0) {
            snprintf(buffer, sizeof(buffer), "%u", (unsigned)wsz->ws_row);
            vprocSetenvShim("LINES", buffer, 1);
        }
        return 0;
    }

    int host_fd = pscal_ios_translate_fd(fd);
    if (arg != NULL) {
        return ioctl(host_fd, request, arg);
    }
    return ioctl(host_fd, request);
}

static const char *pscal_ios_effective_path(const char *path,
    char *buffer, size_t buflen) {
    if (path == NULL) {
        return NULL;
    }
    const char *source_path = path;
    char joined[PATH_MAX];
    if (path[0] != '/') {
        char cwd[PATH_MAX];
        /* The client's own directory, which begins as the shell's: ssh-keygen -R and sftp's lcd change it. */
        if (vprocGetcwdShim(cwd, sizeof(cwd)) != NULL && cwd[0] == '/') {
            int written = snprintf(joined, sizeof(joined), "%s/%s", cwd, path);
            if (written < 0 || (size_t)written >= sizeof(joined)) {
                errno = ENAMETOOLONG;
                return NULL;
            }
            source_path = joined;
        }
    }
    if (pscal_ios_translate_etc_path(source_path, buffer, buflen)) {
        return buffer;
    }
    /* A name joined to that directory is the app's, as the directory is: map it always. */
    if (source_path == path && path[0] == '/' && !pscal_ios_path_truncate_context_active()) {
        return source_path;
    }
    if (!pathTruncateExpand(source_path, buffer, buflen)) {
        return NULL;
    }
    if (source_path[0] == '/' && strcmp(source_path, buffer) != 0) {
        struct stat original_st;
        if (lstat(source_path, &original_st) == 0) {
            struct stat expanded_st;
            if (lstat(buffer, &expanded_st) != 0 &&
                (errno == ENOENT || errno == ENOTDIR)) {
                return source_path;
            }
        }
    }
    return buffer;
}

char *pscal_ios_host_path(const char *path) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return NULL;
    }
    return strdup(target);
}

ssize_t pscal_ios_readlink(const char *path, char *buf, size_t bufsize) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return readlink(target, buf, bufsize);
}

char *pscal_ios_realpath(const char *path, char *resolved_path) {
    if (path == NULL) {
        errno = EINVAL;
        return NULL;
    }
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return NULL;
    }

    char host_resolved[PATH_MAX];
    if (realpath(target, host_resolved) == NULL) {
        return NULL;
    }

    char virtual_resolved[PATH_MAX];
    const char *final_path = host_resolved;
    if (pathTruncateStrip(host_resolved, virtual_resolved,
            sizeof(virtual_resolved))) {
        final_path = virtual_resolved;
    }

    if (resolved_path != NULL) {
        size_t len = strlen(final_path);
        if (len >= PATH_MAX) {
            errno = ENAMETOOLONG;
            return NULL;
        }
        memcpy(resolved_path, final_path, len + 1);
        return resolved_path;
    }

    char *dup = strdup(final_path);
    if (dup == NULL) {
        errno = ENOMEM;
        return NULL;
    }
    return dup;
}

int pscal_ios_stat(const char *path, struct stat *buf) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return stat(target, buf);
}

int pscal_ios_lstat(const char *path, struct stat *buf) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return lstat(target, buf);
}

int pscal_ios_access(const char *path, int mode) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return access(target, mode);
}

int pscal_ios_faccessat(int fd, const char *path, int mode, int flag) {
    if (path != NULL && path[0] == '/') {
        char remapped[PATH_MAX];
        const char *target = pscal_ios_effective_path(path, remapped,
            sizeof(remapped));
        if (target == NULL) {
            errno = EFAULT;
            return -1;
        }
        return faccessat(fd, target, mode, flag);
    }
    return faccessat(fd, path, mode, flag);
}

int pscal_ios_utimes(const char *path, const struct timeval times[2]) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    if (times != NULL) {
        struct timeval tv[2];
        tv[0] = times[0];
        tv[1] = times[1];
        return utimes(target, tv);
    }
    return utimes(target, NULL);
}

int pscal_ios_futimes(int fd, const struct timeval times[2]) {
    int host_fd = pscal_ios_translate_fd(fd);
    if (times != NULL) {
        struct timeval tv[2];
        tv[0] = times[0];
        tv[1] = times[1];
        return futimes(host_fd, tv);
    }
    return futimes(host_fd, NULL);
}

FILE *pscal_ios_fopen(const char *path, const char *mode) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return NULL;
    }
    return vprocHostFopenMasked(target, mode);
}

DIR *pscal_ios_opendir(const char *path) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return NULL;
    }
    return opendir(target);
}

int pscal_ios_mkdir(const char *path, mode_t mode) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return vprocHostMkdirMasked(target, mode);
}

int pscal_ios_mkdirat(int fd, const char *path, mode_t mode) {
    if (!path) {
        errno = EFAULT;
        return -1;
    }
    char remapped[PATH_MAX];
    const char *target = path;
    if (path[0] == '/' || fd == AT_FDCWD) {
        target = pscal_ios_effective_path(path, remapped, sizeof(remapped));
        if (target == NULL) {
            errno = EFAULT;
            return -1;
        }
    }
    int fd_host = (fd == AT_FDCWD) ? AT_FDCWD : pscal_ios_translate_fd(fd);
    return vprocHostMkdiratMasked(fd_host, target, mode);
}

int pscal_ios_rmdir(const char *path) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return rmdir(target);
}

int pscal_ios_unlink(const char *path) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return unlink(target);
}

int pscal_ios_remove(const char *path) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(path, remapped,
        sizeof(remapped));
    if (target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return remove(target);
}

int pscal_ios_rename(const char *oldpath, const char *newpath) {
    char remapped_old[PATH_MAX];
    char remapped_new[PATH_MAX];
    const char *old_target = pscal_ios_effective_path(oldpath, remapped_old,
        sizeof(remapped_old));
    const char *new_target = pscal_ios_effective_path(newpath, remapped_new,
        sizeof(remapped_new));
    if (old_target == NULL || new_target == NULL) {
        errno = EFAULT;
        return -1;
    }
    return rename(old_target, new_target);
}

/* mkstemp and mkdtemp on an app path (known_hosts under /home, $TMPDIR as /tmp): the template is
 * filled in where it is, with only its random part, so the caller keeps the name it gave. */
static const char *pscal_ios_mktemp_host(const char *templ, char *host, size_t host_size, size_t *out_xs) {
    char remapped[PATH_MAX];
    const char *target = pscal_ios_effective_path(templ, remapped, sizeof(remapped));
    size_t len = strlen(templ);
    size_t xs = 0;
    while (xs < len && templ[len - 1 - xs] == 'X') {
        xs++;
    }
    *out_xs = xs;
    if (target == NULL || target == templ || strcmp(target, templ) == 0) {
        return NULL;
    }
    size_t tlen = strlen(target);
    if (tlen + 1 > host_size || tlen < xs || strcmp(target + tlen - xs, templ + len - xs) != 0) {
        return NULL;
    }
    memcpy(host, target, tlen + 1);
    return host;
}

int pscal_ios_mkstemp(char *templ) {
    if (templ == NULL) {
        errno = EINVAL;
        return -1;
    }
    char host[PATH_MAX];
    size_t xs = 0;
    if (pscal_ios_mktemp_host(templ, host, sizeof(host), &xs) == NULL) {
        return mkstemp(templ);
    }
    int fd = mkstemp(host);
    if (fd >= 0) {
        memcpy(templ + strlen(templ) - xs, host + strlen(host) - xs, xs);
    }
    return fd;
}

char *pscal_ios_mkdtemp(char *templ) {
    if (templ == NULL) {
        errno = EINVAL;
        return NULL;
    }
    char host[PATH_MAX];
    size_t xs = 0;
    if (pscal_ios_mktemp_host(templ, host, sizeof(host), &xs) == NULL) {
        return mkdtemp(templ);
    }
    if (mkdtemp(host) == NULL) {
        return NULL;
    }
    memcpy(templ + strlen(templ) - xs, host + strlen(host) - xs, xs);
    return templ;
}

int pscal_ios_link(const char *target, const char *linkpath) {
    char remapped_target[PATH_MAX];
    char remapped_link[PATH_MAX];
    const char *link_target = pscal_ios_effective_path(linkpath, remapped_link,
        sizeof(remapped_link));
    const char *target_path = pscal_ios_effective_path(target, remapped_target,
        sizeof(remapped_target));
    if (link_target == NULL || target_path == NULL) {
        errno = EFAULT;
        return -1;
    }
    return link(target_path, link_target);
}

int pscal_ios_symlink(const char *target, const char *linkpath) {
    char remapped_target[PATH_MAX];
    char remapped_link[PATH_MAX];
    const char *link_target = pscal_ios_effective_path(linkpath, remapped_link,
        sizeof(remapped_link));
    const char *target_path = pscal_ios_effective_path(target, remapped_target,
        sizeof(remapped_target));
    if (link_target == NULL || target_path == NULL) {
        errno = EFAULT;
        return -1;
    }
    return symlink(target_path, link_target);
}

pid_t pscal_ios_fork_dispatch(int jump_rc) {
    if (jump_rc != 0) {
        return vprocSimulatedForkParentResume();
    }
    return vprocSimulatedForkWithEnv("fork", true, &pscal_ios_fork_jmpbuf);
}

/*
 * A pid from fork() here is a task's, and the host knows nothing of it: its
 * waitpid says ECHILD every time, and its kill can reach an unrelated process
 * that has the same number. Only a real child, from posix_spawn, is the host's.
 */
pid_t pscal_ios_waitpid(pid_t pid, int *status, int options) {
    pid_t waited = vprocWaitPidShim(pid, status, options);
    if (waited == -1 && errno == ECHILD && pid > 0) {
        return waitpid(pid, status, options);
    }
    return waited;
}

/*
 * poll(2) on Darwin doesn't support devices: on a good descriptor for /dev/null
 * it says POLLNVAL, where select(2) says ready. Upstream's ppoll on a Mac is built
 * on pselect, and the app's goes through poll. So ssh gave up on any of its stdio
 * that was a device, as in ssh -n and ssh host cmd > /dev/null.
 */
int pscal_ios_poll_devices_ready(struct pollfd *fds, nfds_t nfds, int ready) {
    VProc *vp = vprocCurrent();
    for (nfds_t i = 0; ready > 0 && i < nfds; ++i) {
        if (fds[i].fd < 0 || !(fds[i].revents & POLLNVAL)) {
            continue;
        }
        /* A slot, so not pscal_ios_fstat: that asks the host about the number first. */
        struct stat st;
        int host = vp ? vprocTranslateFd(vp, fds[i].fd) : fds[i].fd;
        if (host < 0 || fstat(host, &st) != 0 || !S_ISCHR(st.st_mode)) {
            continue;
        }
        fds[i].revents = fds[i].events & (POLLIN | POLLOUT);
        if (fds[i].revents == 0) {
            ready--;
        }
    }
    return ready;
}

/* libc's forks for real and ends the parent, and the parent is the whole app. */
int pscal_ios_daemon(int nochdir, int noclose) {
    (void)nochdir;
    (void)noclose;
    errno = ENOSYS;
    return -1;
}

/* With no task, vprocKillShim would pass this on to the host. */
int pscal_ios_kill(pid_t pid, int sig) {
    if (!vprocCurrent()) {
        errno = ESRCH;
        return -1;
    }
    return vprocKillShim(pid, sig);
}

static int pscal_ios_exit_status_main(int argc, char **argv) {
    return argc > 1 ? atoi(argv[1]) : 127;
}

/*
 * After a simulated fork this thread is the child until it execs, usually with
 * an _exit behind a failed exec, and a real _exit would end the whole app. So
 * the child "execs" something that only returns this status, which resumes the
 * parent at its fork() for waitpid to collect it. Outside a simulated child the
 * exec fails and the app's exit() ends only this thread.
 */
void pscal_ios__exit(int code) {
    char status[16];
    snprintf(status, sizeof(status), "%d", code);
    char *argv[] = { (char *)"_exit", status, NULL };
    (void)vprocSimulatedExec(pscal_ios_exit_status_main, argv);
    exit(code);
}

int pscal_ios_execv(const char *path, char *const argv[]) {
    const char *base = pscal_ios_basename(path);
    VProcExecEntryFn entry = NULL;
    pscal_ios_debug_log("[ssh-fork] exec path=%s base=%s",
                        path ? path : "<null>",
                        base ? base : "<null>");
    if (base) {
        if (strcmp(base, "ssh") == 0) {
            entry = pscal_openssh_ssh_main;
        } else if (strcmp(base, "scp") == 0) {
            entry = pscal_openssh_scp_main;
        } else if (strcmp(base, "sftp") == 0) {
            entry = pscal_openssh_sftp_main;
        } else if (strcmp(base, "rsync") == 0) {
            entry = smallclueRunRsync;
        } else if (strcmp(base, "ls") == 0) {
            entry = smallclueLsCommand; /* sftp's lls */
        } else if (strcmp(base, "pscal-vproc-test-child") == 0) {
            entry = pscalVprocTestChildMain;
        } else if (strstr(base, "ssh-askpass") != NULL) {
            entry = pscal_ios_askpass_main;
        }
    }
    if (!entry) {
        errno = ENOENT;
        pscal_ios_debug_log("[ssh-fork] exec no entry for %s", base ? base : "<null>");
        return -1;
    }
    return vprocSimulatedExec(entry, argv);
}

int pscal_ios_execvp(const char *file, char *const argv[]) {
    return pscal_ios_execv(file, argv);
}

int pscal_ios_execl(const char *path, const char *arg, ...) {
    va_list ap;
    int argc = 0;
    const char *scan = arg;
    va_start(ap, arg);
    while (scan) {
        argc++;
        scan = va_arg(ap, const char *);
    }
    va_end(ap);

    char **argv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    if (!argv) {
        errno = ENOMEM;
        return -1;
    }
    argv[0] = (char *)arg;
    va_start(ap, arg);
    for (int i = 1; i < argc; ++i) {
        argv[i] = va_arg(ap, char *);
    }
    va_end(ap);
    argv[argc] = NULL;
    int rc = pscal_ios_execv(path, argv);
    free(argv);
    return rc;
}

int pscal_ios_execle(const char *path, const char *arg, ...) {
    va_list ap;
    int argc = 0;
    const char *scan = arg;
    va_start(ap, arg);
    while (scan) {
        argc++;
        scan = va_arg(ap, const char *);
    }
    char **envp = va_arg(ap, char **);
    va_end(ap);
    (void)envp;

    char **argv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    if (!argv) {
        errno = ENOMEM;
        return -1;
    }
    argv[0] = (char *)arg;
    va_start(ap, arg);
    for (int i = 1; i < argc; ++i) {
        argv[i] = va_arg(ap, char *);
    }
    va_end(ap);
    argv[argc] = NULL;
    int rc = pscal_ios_execv(path, argv);
    free(argv);
    return rc;
}

int pscal_ios_execlp(const char *file, const char *arg, ...) {
    va_list ap;
    int argc = 0;
    const char *scan = arg;
    va_start(ap, arg);
    while (scan) {
        argc++;
        scan = va_arg(ap, const char *);
    }
    va_end(ap);

    char **argv = (char **)calloc((size_t)argc + 1, sizeof(char *));
    if (!argv) {
        errno = ENOMEM;
        return -1;
    }
    argv[0] = (char *)arg;
    va_start(ap, arg);
    for (int i = 1; i < argc; ++i) {
        argv[i] = va_arg(ap, char *);
    }
    va_end(ap);
    argv[argc] = NULL;
    int rc = pscal_ios_execvp(file, argv);
    free(argv);
    return rc;
}

#endif /* PSCAL_TARGET_IOS */
