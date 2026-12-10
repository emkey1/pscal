# PSCAL terminal layer: specification for a clean-room replacement

**Audience:** the engineer writing the replacement for `src/runtime/vproc/tty/` in pscal-core, who must not see the code being replaced.

**What this is:** what the terminal layer must do and what callers need from it. It says nothing about how the old code achieves any of this. Interface names, signatures, numeric values and error codes appear because callers depend on them. Everything else is described from the outside.

**How to read it:** "must" marks a requirement. "Today" marks a fact about current behaviour that is not necessarily desirable.

**Linux is the goal (added 2026-11-04, section 8).** Sections 2 to 5 record what the layer did at the base commit, because callers were written against it, so they remain the starting point and the interface. They are not the target. A program on this terminal must see what it would see on Linux, and section 8 lists every known difference, what must change, and in what order. Where sections 2 to 5 and section 8 disagree, section 8 wins once its item is done; until then, a difference stays a named bug, not a design choice.

## 0. Provenance and coverage

Written from the tree at `.claude/worktrees/licence-apache` (umbrella origin/main a4fa6223 per the coordinator; pscal-core working tree at 934dead5).

| Source | How much was read |
|---|---|
| `src/runtime/vproc/tty/*` | all |
| `src/runtime/vproc/vproc.h`, `vproc_shim.h`, `src/common/runtime_tty.c` | all |
| `src/runtime/vproc/vproc.c` (16,753 lines) | about 65%: every session, shim, ioctl, poll, open, stat and foreground path found. Not read: lines 120-1000, 6640-7100, 7320-9600 (fd table, creation, location device), 9945-11040, 11640-12120, 14530-15060 |
| `Tests/ios_vproc/test_session_terminal.c`, `test_resize_harness.c`, `test_scp_prompt_regression.c`, `test_jobcontrol_shims.c`, `test_pgid_sid.c`, `test_signal_shims.c` | all |
| `Tests/ios_vproc/test_vproc.c` (8,396 lines) | test list and about 500 lines of bodies; most entries in section 6 are by test name only |
| `src/common/path_virtualization.c` | lines 1-250 only |
| `CMakeLists.txt` | the two wiring sites |
| `PSCALRuntime.mm`, `openssh_app.c`, `micro_app.c` | include lists only, bodies **not read** |
| `shell_execution.inc`, `shell_builtins.inc`, `shell_command_utils.inc`, `shell_runtime_state.inc`, `builtin.c`, `smallclue/src/core.c` | **not read** |

No shell command could be run while writing this (see section 7), so nothing here comes from a grep. The usage figures in 1.6 are therefore observations from the files read, not totals. Section 7 gives the command that produces the totals, and lists what callers in the unread files could add to this interface.

## 1. Interface

### 1.1 Headers and include paths

Callers include these by two prefixes, and both must keep working: `runtime/vproc/tty/<name>.h` and `ios/tty/<name>.h`. The second is used by the tests, `PSCALRuntime.mm`, `openssh_app.c` and `micro_app.c`.

| Header | Included by (seen) |
|---|---|
| `pscal_tty.h` | `pscal_pty.h`, `micro_app.c`, `test_resize_harness.c` |
| `pscal_pty.h` | `vproc.c`, `PSCALRuntime.mm`, `openssh_app.c`, all pty tests |
| `pscal_fd.h` | `path_virtualization.c`, `PSCALRuntime.mm`, `test_scp_prompt_regression.c` |
| `ish_compat.h` | `vproc.c` |
| `pscal_tty_host.h` | `vproc.c` |

`pscal_pty.h` must make everything in `pscal_tty.h` and `pscal_fd.h` visible, and those must make the compat names visible, because callers rely on the transitive includes. The header `ish_compat.h` and any iSH naming can go, provided these names still resolve or callers are changed.

`vproc.h` forward-declares `struct pscal_fd` and uses only pointers to it.

### 1.2 Types

**`struct winsize_`**: four 16-bit unsigned fields in this order: `row`, `col`, `xpixel`, `ypixel`.

**`struct termios_`**: exactly this layout, 36 bytes with no padding or trailing fields: `dword_t iflags, oflags, cflags, lflags; byte_t line; byte_t cc[19];`. This is an ABI: applets pass a pointer to their own copy of this struct through `ioctl`, and a test places a guard region directly after it and asserts that nothing past `sizeof(struct termios_)` is touched.

**`struct pscal_fd_ops`**: the operations table of an open file. All entries may be NULL; callers test for that where noted in 2.1.

```
ssize_t (*read)(struct pscal_fd *fd, void *buf, size_t bufsize);
ssize_t (*write)(struct pscal_fd *fd, const void *buf, size_t bufsize);
int     (*poll)(struct pscal_fd *fd);
ssize_t (*ioctl_size)(int cmd);
int     (*ioctl)(struct pscal_fd *fd, int cmd, void *arg);
int     (*close)(struct pscal_fd *fd);
```

**`struct pscal_fd`**: one open file. It is not terminal-specific: `vproc.c` builds in-process pipes and the `/dev/location` device on it with its own ops, and tests build fake terminals on it. Members used from outside the directory:

| Member | Type | Use |
|---|---|---|
| `flags` | `unsigned` | open flags as given at open (`O_ACCMODE`, `O_NONBLOCK`, `O_NOCTTY`). Read and written by `vproc.c`, by tests, and by the tty's read and write |
| `ops` | `const struct pscal_fd_ops *` | called directly by `vproc.c` and tests |
| `tty` | `struct tty *` | NULL when the file is not a terminal. `vprocIsattyShim` answers "is a terminal" from this being non-NULL. A test passes it to `tty_input` |
| `lock` | `lock_t` | taken by `vproc.c` around changes to `flags` |
| `userdata` | `void *` | owned by the ops; zero at creation |

Other members are private.

**`struct tty`**: one side of a terminal. Today `vproc.c` reaches inside it. A replacement must keep these or supply accessors and change the callers (this is a small, bounded edit, listed by line in 1.5):

| Member | Meaning | Used for |
|---|---|---|
| `lock` | lock guarding the terminal's state | taken directly around the reads below and around `tty_hangup` |
| `session` | owning session id, 0 for none | read and set |
| `fg_group` | foreground process group, 0 for none | read and set |
| `winsize` | `struct winsize_` | read |
| `termios` | `struct termios_` | `lflags` read to see whether the terminal is in line mode |
| `driver` | `struct tty_driver *` | compared with `&pty_master` and `&pty_slave` |
| `type` | major number, one of the `TTY_*_MAJOR` | compared; used in `st_rdev` |
| `num` | terminal number | used in `st_rdev`, `st_ino`, in attribute calls and in `TIOCGPTPEER_` |
| `pty.other` | the opposite side of a pair | used to reach the slave from the master |

Everything else in `struct tty` is private and is not specified here.

**`struct tty_driver` and `struct tty_driver_ops`**: exist so a custom driver can be passed to `pscalPtyOpenFake`, and so `pty_master`/`pty_slave` have an identity to compare against.

```
struct tty_driver_ops {
    int  (*init)(struct tty *tty);
    int  (*open)(struct tty *tty);
    int  (*close)(struct tty *tty);
    int  (*write)(struct tty *tty, const void *buf, size_t len, bool blocking);
    int  (*ioctl)(struct tty *tty, int cmd, void *arg);
    void (*cleanup)(struct tty *tty);
};
struct tty_driver { const struct tty_driver_ops *ops; int major; struct tty **ttys; unsigned limit; };
```

`DEFINE_TTY_DRIVER(name, driver_ops, major, size)` defines a driver with a table of `size` terminals. No use outside the directory was seen. Unless the census in section 7 finds one, the driver types may become private, keeping only an opaque identity for `pty_master` and `pty_slave` and whatever `pscalPtyOpenFake` turns into.

**Fixed-width and POSIX-shaped names** (see 1.6 for usage): `byte_t` u8, `word_t` u16, `dword_t` u32, `sdword_t` s32, `qword_t` u64, `sqword_t` s64, `pid_t_` s32, `uid_t_` u32, `gid_t_` u32, `mode_t_` u16, `off_t_` s64, `sigset_t_` u64.

**`lock_t`**: a mutex usable with `lock()`, `unlock()`. See 1.6.

### 1.3 Constants

These numeric values are Linux's and are part of the ABI: `smallclue`'s `stty` issues the requests in these numbers and reads the struct in this layout.

Terminal numbers:

| Name | Value |
|---|---|
| `TTY_CONSOLE_MAJOR` | 4 |
| `TTY_ALTERNATE_MAJOR` | 5 |
| `TTY_PSEUDO_MASTER_MAJOR` | 128 |
| `TTY_PSEUDO_SLAVE_MAJOR` | 136 |
| `DEV_TTY_MINOR` | 0 |
| `DEV_CONSOLE_MINOR` | 1 |
| `DEV_PTMX_MINOR` | 2 |

Special character indexes in `cc`:

| Name | Index | Name | Index | Name | Index |
|---|---|---|---|---|---|
| `VINTR_` | 0 | `VMIN_` | 6 | `VREPRINT_` | 12 |
| `VQUIT_` | 1 | `VSWTC_` | 7 | `VDISCARD_` | 13 |
| `VERASE_` | 2 | `VSTART_` | 8 | `VWERASE_` | 14 |
| `VKILL_` | 3 | `VSTOP_` | 9 | `VLNEXT_` | 15 |
| `VEOF_` | 4 | `VSUSP_` | 10 | `VEOL2_` | 16 |
| `VTIME_` | 5 | `VEOL_` | 11 | | |

Flag bits:

| Field | Bits |
|---|---|
| `lflags` | `ISIG_` 1<<0, `ICANON_` 1<<1, `ECHO_` 1<<3, `ECHOE_` 1<<4, `ECHOK_` 1<<5, `ECHOKE_` 1<<6, `NOFLSH_` 1<<7, `ECHOCTL_` 1<<9, `IEXTEN_` 1<<15 |
| `iflags` | `INLCR_` 1<<6, `IGNCR_` 1<<7, `ICRNL_` 1<<8, `IXON_` 1<<10 |
| `oflags` | `OPOST_` 1<<0, `ONLCR_` 1<<2, `OCRNL_` 1<<3, `ONOCR_` 1<<4, `ONLRET_` 1<<5 |

Requests:

| Name | Value | Name | Value |
|---|---|---|---|
| `TCGETS_` | 0x5401 | `TIOCGWINSZ_` | 0x5413 |
| `TCSETS_` | 0x5402 | `TIOCSWINSZ_` | 0x5414 |
| `TCSETSW_` | 0x5403 | `TIOCPKT_` | 0x5420 |
| `TCSETSF_` | 0x5404 | `FIONREAD_` | 0x541b |
| `TCFLSH_` | 0x540b | `TIOCGPTN_` | 0x80045430 |
| `TIOCSCTTY_` | 0x540e | `TIOCSPTLCK_` | 0x40045431 |
| `TIOCGPGRP_` | 0x540f | `TIOCGPTPEER_` | 0x5441 |
| `TIOCSPGRP_` | 0x5410 | `TIOCGPKT_` | 0x80045438 |

`TIOCGPTN_` and `TIOCGPKT_` have the top bit set, and `ops->ioctl` takes an `int`, so these arrive as negative ints. Comparisons must survive that.

Flush arguments: `TCIFLUSH_` 0, `TCOFLUSH_` 1, `TCIOFLUSH_` 2.

Buffer size: `TTY_BUF_SIZE` is 4096. It is public: a test sizes its input from it and asserts the exact capacity in 2.3.

Pty numbers range from 0 to 4095. `pscalPtyGetLimit()` returns 4096.

Poll event bits returned by `ops->poll` (not the host's `POLL*` values): `POLL_READ` 1, `POLL_PRI` 2, `POLL_WRITE` 4, `POLL_ERR` 8, `POLL_HUP` 16, `POLL_NVAL` 32. The compat header removes any host definition of the last four names before defining them. Note `POLL_ERR`, `POLL_HUP`, `POLL_PRI` and `POLL_IN`-style names also exist as `siginfo` codes in `<signal.h>` on Darwin, which is why this matters.

Error values: negative Linux numbers, as macros.

| Name | Value | Name | Value | Name | Value |
|---|---|---|---|---|---|
| `_EPERM` | -1 | `_EBADF` | -9 | `_ENOTDIR` | -20 |
| `_ENOENT` | -2 | `_EAGAIN` | -11 | `_EISDIR` | -21 |
| `_ESRCH` | -3 | `_ENOMEM` | -12 | `_EINVAL` | -22 |
| `_EINTR` | -4 | `_EACCES` | -13 | `_EMFILE` | -24 |
| `_EIO` | -5 | `_EFAULT` | -14 | `_ENOTTY` | -25 |
| `_ENXIO` | -6 | `_EBUSY` | -16 | `_ENOSPC` | -28 |
| | | `_EEXIST` | -17 | `_EPIPE` | -32 |
| | | `_ENODEV` | -19 | `_ENOTEMPTY` | -39 |
| | | | | `_ENOTSUP` | -95 |
| | | | | `_ETIMEDOUT` | -110 |

Signal aliases: `SIGINT_`, `SIGQUIT_`, `SIGTSTP_`, `SIGTTIN_`, `SIGTTOU_`, `SIGWINCH_`, each equal to the host's number. `NUM_SIGS` is 64.

### 1.4 Sign convention

The terminal layer never touches `errno` to report failure. Functions returning `int`, `ssize_t` or the `ops` entries return a non-negative result or a negative `_E*` code. `vproc.c` turns those into `-1` and `errno` at the shim boundary with `pscalCompatErrno`.

**`int pscalCompatErrno(int err)`**: returns 0 for `err >= 0`. Otherwise maps `_EAGAIN`, `_EINTR`, `_EIO`, `_ENOTTY`, `_EINVAL`, `_EPERM`, `_ENOMEM`, `_ENXIO`, `_ENOSPC`, `_EPIPE`, `_ENOTSUP`, `_ETIMEDOUT`, `_EACCES`, `_EBADF` to the host's values, and **any other negative value to the host's `EIO`**.

Functions returning a pointer differ: `tty_alloc` returns NULL on failure; `tty_get` and `pscalPtyOpenFake` return an error encoded in the pointer. `ERR_PTR(err)` encodes, `PTR_ERR(p)` decodes, `IS_ERR(p)` is true when `p`, as an unsigned integer, lies in the last 4095 addresses.

### 1.5 Functions

**Open file object (`pscal_fd.h`)**

| Signature | Contract |
|---|---|
| `struct pscal_fd *pscal_fd_create(const struct pscal_fd_ops *ops)` | A new open file holding one reference, with zero `flags`, NULL `tty`, NULL `userdata`. NULL if out of memory |
| `struct pscal_fd *pscal_fd_retain(struct pscal_fd *fd)` | Adds a reference and returns `fd`. NULL gives NULL. Atomic |
| `int pscal_fd_close(struct pscal_fd *fd)` | NULL gives `_EBADF`. Drops a reference atomically. If references remain, returns 0. On the last, calls `ops->close` if present, frees, and returns what `close` returned, or 0 |
| `int pscalPollWakeFd(void)` | Host read end of the process-wide wake pipe, created on first use, or -1 if it could not be made |
| `void pscalPollDrain(void)` | Reads the wake pipe until empty, without waiting |
| `void pscal_fd_poll_wakeup(struct pscal_fd *fd, int events)` | Makes the wake pipe readable. `fd` may be NULL and `events` is ignored (`vproc.c` passes host `POLLIN` and the like). Never blocks, never raises SIGPIPE |

**Terminal (`pscal_tty.h`)**

| Signature | Contract |
|---|---|
| `extern const struct pscal_fd_ops pscal_tty_fd_ops` | The ops of every open of a terminal, with all six entries set |
| `extern struct tty_driver *tty_drivers[256]` | Indexed by major; entries for console, pty master and pty slave are set on first pty use. No use outside seen |
| `extern lock_t ttys_lock` | Global terminal-table lock. No use outside seen |
| `struct tty *tty_alloc(struct tty_driver *, int type, int num)` | New terminal with the defaults of 2.2, holding no references and not entered in any table. NULL on failure |
| `struct tty *tty_get(struct tty_driver *, int type, int num)` | Returns terminal `num` of the driver, creating it (and running `init`) if absent or only reserved. Adds a reference. Error pointer on failure: `_ENOMEM`, or the error from `init` |
| `int tty_open(struct tty *, struct pscal_fd *)` | Attaches an open to a terminal and may claim it as controlling (2.12). Returns 0 |
| `void tty_release(struct tty *)` | Drops a terminal reference; the last one runs driver cleanup, vacates the table slot and session mapping, and frees. Caller holds `ttys_lock` |
| `ssize_t tty_input(struct tty *, const char *input, size_t len, bool blocking)` | Feeds bytes in as if typed. See 2.3 to 2.5 for processing. Caller holds no terminal lock |
| `void tty_set_winsize(struct tty *, struct winsize_)` | See 2.9. Callers hold no terminal lock, and one holds the session-registry lock |
| `void tty_hangup(struct tty *)` | Marks hung up and wakes all readers and pollers. **Caller holds `tty->lock`** |
| `int pscalTtyOpenControlling(int flags, struct pscal_fd **out_fd)` | See 2.12 |
| `int pscalTtySessionPtyNum(pid_t_ sid)` | The terminal number of the session's controlling terminal if it is a pty (either side), else -1. -1 for `sid <= 0` |
| `void pscalTtyDropSession(pid_t_ sid)` | See 2.12. **Called with the task-table lock held** (3.4) |
| `void pscalTtySetSessionReader(struct pscal_fd *fd)` | See 3.2. NULL or non-terminal is a no-op |
| `bool pscalTtyTakeEofKey(struct pscal_fd *fd)` | See 2.7. NULL or non-terminal gives false |
| `int pscalTtyCheckBackgroundRead(struct pscal_fd *fd)` | See 2.13. NULL or non-terminal gives 0 |

**Pty (`pscal_pty.h`)**

| Signature | Contract |
|---|---|
| `extern struct tty_driver pty_master, pty_slave` | Identity objects, compared by `vproc.c` |
| `int pscalPtyOpenMaster(int flags, struct pscal_fd **out_master, int *out_pty_num)` | See 2.14 |
| `int pscalPtyOpenSlave(int pty_num, int flags, struct pscal_fd **out_slave)` | See 2.14 |
| `int pscalPtyUnlock(struct pscal_fd *master)` | Clears the lock through the master's ioctl. `_EINVAL` if `master`, its ops, or its ioctl is NULL |
| `struct tty *pscalPtyOpenFake(struct tty_driver *driver)` | See 3.3 |
| `bool pscalPtyIsMaster(struct pscal_fd *)`, `bool pscalPtyIsSlave(struct pscal_fd *)` | True when the file is an open of a terminal of that driver. NULL or non-terminal gives false |
| `bool pscalPtyExists(int pty_num)` | True when the number is reserved or live. Out of range gives false |
| `int pscalPtyGetLimit(void)` | 4096 |
| `int pscalPtyGetSlaveInfo(int pty_num, mode_t_ *perms, uid_t_ *uid, gid_t_ *gid)` | Fills any non-NULL out with the slave's attributes, for a reserved or live number. Returns 0, or **-1** (not an `_E*` code) if out of range or unallocated |
| `int pscalPtySetSlaveInfo(int pty_num, const mode_t_ *perms, const uid_t_ *uid, const gid_t_ *gid)` | Sets each non-NULL field, for a reserved or live number, and updates the host node (3.6). 0, or `_ENOENT` if out of range or unallocated |

**Process hooks (`pscal_tty_host.h`)**

The terminal layer asks these about the calling process. Each has a weak do-nothing default in `pscal_tty_host.c` for builds without vproc (weak only under `PSCAL_TARGET_IOS`). `vproc.c` supplies real versions of the ones marked V; the terminal code itself supplies the ones marked T.

| Signature | By | Default | Meaning |
|---|---|---|---|
| `int pscalTtyCurrentPid(void)` | V | -1 | caller's vproc pid; on a thread with no vproc, the session shell's pid; otherwise the host pid |
| `int pscalTtyCurrentPgid(void)` | V | -1 | caller's process group |
| `int pscalTtyCurrentSid(void)` | V | -1 | caller's session |
| `bool pscalTtyIsSessionLeader(void)` | V | false | caller's pid equals its session id |
| `bool pscalTtyIsControlling(struct tty *)` | T | true | see 2.12 |
| `void pscalTtySetControlling(struct tty *)` | T | no-op | see 2.12. Called from `vproc.c` |
| `void pscalTtyClearControlling(struct tty *)` | T | no-op | see 2.12 |
| `void pscalTtySetForegroundPgid(int sid, int fg_pgid)` | V | no-op | Records the foreground group in vproc's task table, without calling back into the terminal |
| `int pscalTtyGetForegroundPgid(int sid)` | V | -1 | Reads that record. -1 if none |
| `int pscalTtySendGroupSignal(int pgid, int sig)` | V | 0 | Signals a group through vproc. 0, or `_ESRCH` if `pgid <= 0` or there is no such group |

The weak defaults of the T group sit in the same file as the V group's. Whatever replaces this file must keep the result linking under both `PSCAL_TARGET_IOS` and `VPROC_ENABLE_STUBS_FOR_TESTS`. Note `pscalTtyIsControlling`'s default is true while the real version is false for an unknown session. How the host test suite links this could not be checked, since its build file was not found at `Tests/ios_vproc/CMakeLists.txt`.

**Provided to the terminal layer by `vproc.c`:** `int pscalHostOpenRaw(const char *path, int flags, mode_t mode)`, `vprocHostClose`, `vprocHostRead`, `vprocHostWrite`, `vprocHostPipeUnowned`, `vprocInterposeBypassEnter`, `vprocInterposeBypassExit`.

**Provided by `common/path_truncate.h`:** `pathTruncateEnabled`, `pathTruncateExpand`.

**Direct uses of `struct tty` members in `vproc.c`** (line numbers at 934dead5, for the edit if the struct goes opaque):

| Member | Lines seen |
|---|---|
| `->tty` on an open | 3591, 5025, 5081, 5160, 5358, 5406, 5669, 7226, 12318, 12546, 12693, 13128, 13810, 13822, 13914, 14368, 15663, 16375 |
| `session`, `fg_group` | 3594-3595, 5097-5098, 5117-5118, 12321-12322, 12551-12553, 16378-16382 |
| `lock` | 3593, 5175, 5672, 12320, 12550, 12694, 16377 |
| `winsize` | 5176 |
| `termios.lflags` | 5673 |
| `pty.other` | 5358, 5362, 5406, 7231 |
| `driver` | 7230, 7233 |
| `type` | 13132, 14369 |
| `num` | 7236, 13135, 14369-14370, 14377, 15669 |

### 1.6 Compat helper usage

These exist only because of `ish_compat.h`. Figures are **occurrences seen in the files read, not totals**; run the census in section 7 before relying on any "none".

| Helper | Seen outside the directory | Rename cost |
|---|---|---|
| `lock`, `unlock` | `vproc.c`, about 30 calls, on `tty->lock` and `fd->lock` only | Small, but the bare names are worth losing: replace with accessors or a named lock function |
| `lock_t` | as the type of `fd->lock`, `tty->lock` | Small |
| `lock_init`, `lock_try`, `LOCK_INITIALIZER` | none seen | None |
| `cond_t`, `cond_init`, `cond_destroy`, `wait_for`, `notify` | none seen | None |
| `struct list`, `list_*`, `container_of`, `zero_init`, `UNUSED` | none seen | None |
| `ERR_PTR`, `PTR_ERR`, `IS_ERR` | none seen | None unless the census finds `pscalPtyOpenFake` or `tty_get` callers |
| `dword_t` | `vproc.c` (9801, 11261, 11313), `test_session_terminal.c` | Small |
| `word_t` | `vproc.c` (5031-5032, 5093-5096, 15448-15451) | Small |
| `byte_t` | `vproc.c` termios conversion | Small |
| `pid_t_` | `vproc.c` (9926, 12552-12553, 16378-16382); `pscalTtyDropSession`, `pscalTtySessionPtyNum` signatures | Small |
| `uid_t_`, `gid_t_`, `mode_t_` | `vproc.c` (7201-7216, 14374-14376, 14432-14434); `pscalPty*SlaveInfo` signatures | Small |
| `sqword_t`, `qword_t`, `sdword_t`, `off_t_`, `sigset_t_` | none seen | None |
| `_E*` | `vproc.c`: `_EBADF`, `_EAGAIN`, `_EINTR`, `_EPIPE`, `_EIO`, `_ENOTTY`, `_EINVAL`, `_ENXIO`, `_EMFILE`, `_ESRCH`. `test_scp_prompt_regression.c`: `_EINVAL`, `_EIO`, `_EAGAIN`, `_ENOTTY` | Moderate: also the return-value contract of every ops table in `vproc.c` and the tests. Leading-underscore-capital names are reserved in C, so a rename is worthwhile, but it touches those ops |
| `POLL_READ`, `POLL_WRITE`, `POLL_PRI`, `POLL_ERR`, `POLL_HUP`, `POLL_NVAL` | `vproc.c` (15771-15776, 16042, 16160). Its in-process pipe ops return host `POLLIN` etc. to the same caller (section 5) | Small, and worth doing because the names collide with `<signal.h>`. The numbers must stay |
| `SIGWINCH_` | `vproc.c` (13860-13869) | Trivial |
| `SIGINT_`, `SIGQUIT_`, `SIGTSTP_`, `SIGTTIN_`, `SIGTTOU_` | none seen | None |
| `NUM_SIGS`, `sig_mask`, `sigset_has`, `sigset_add` | none seen | None |
| `pscalCompatErrno` | `vproc.c` (5370, 5434, 5443, 13759) | Small |

## 2. Behaviour

### 2.1 Model

A pty is a pair: the **master**, held by whatever draws the screen and supplies keys, and the **slave**, which programs see as their terminal. Each side has its own input queue, its own termios record and its own session fields.

- Bytes written to the slave go through the slave's output processing, then into the master's queue, where they wait for a read of the master.
- Bytes written to the master go through the master's output processing (off by default), then through the slave's input processing, into the slave's queue.
- `tty_input` applied to the slave does the second half directly, without involving the master. `vproc.c` uses that to write keys.

Several opens may exist on one side. They share the queue, modes, session and hung-up state. `flags`, including `O_NONBLOCK`, belong to each open separately.

`vproc.c` may call any entry of `ops` directly; it tests `ops` for NULL in the session paths but not in `vprocWriteShim` or `vprocReadShim`. So a terminal's ops must have every entry set.

### 2.2 Defaults at allocation

**Slave:**

- `iflags` = `ICRNL_ | IXON_`
- `oflags` = `OPOST_ | ONLCR_`
- `cflags` = 0
- `lflags` = `ISIG_ | ICANON_ | ECHO_ | ECHOE_ | ECHOK_ | ECHOCTL_ | ECHOKE_ | IEXTEN_`
- `line` = 0
- `winsize` all zero
- no session, no foreground group, input queue empty, not hung up

`cc`:

| Index | Value | Index | Value |
|---|---|---|---|
| `VINTR_` | 0x03 | `VSTOP_` | 0x13 |
| `VQUIT_` | 0x1c | `VSUSP_` | 0x1a |
| `VERASE_` | 0x7f | `VEOL_` | 0 |
| `VKILL_` | 0x15 | `VREPRINT_` | 0x12 |
| `VEOF_` | 0x04 | `VDISCARD_` | 0x0f |
| `VTIME_` | 0 | `VWERASE_` | 0x17 |
| `VMIN_` | 1 | `VLNEXT_` | 0x16 |
| `VSWTC_` | 0 | `VEOL2_` and 17, 18 | 0 |
| `VSTART_` | 0x11 | | |

**Master:** the same, except `iflags`, `oflags` and `lflags` are all 0.

### 2.3 Input processing in line mode

This is what happens to each byte given to `tty_input` on a terminal whose `ICANON_` is set. Only the slave can be in line mode: a master's input is always treated as non-canonical, whatever its flags say.

**Translations, in order.** With `INLCR_`, NL becomes CR. Otherwise, with `ICRNL_`, CR becomes NL. Then, with `IGNCR_`, a byte that is now CR is discarded and counts as consumed.

**A byte with value 0 is always ordinary data.** It never matches a special character, even when a `cc` entry is 0. That is how `cc` entries are disabled.

**Then, in this priority:**

1. **`VERASE_`**: removes the last byte of the unfinished line. Nothing happens if the queue is empty or the last byte in the queue ends a line.
2. **`VKILL_`**: removes bytes back to the end of the last finished line, or everything if there is none.
3. **`VEOF_`**: appends an end-of-file mark that ends the current line (2.7). It takes one position in the queue. Wakes readers. Not echoed.
4. **NL, or `VEOL_` if set**: appends the byte, ending the line. Wakes readers.
5. **`VINTR_` or `VSUSP_`, when the terminal has a session reader and `ISIG_` is clear**: see 3.2. It clears the whole queue unless `NOFLSH_`, then appends the byte, ending a line. Wakes readers.
6. **`VINTR_`, `VQUIT_` or `VSUSP_`, when `ISIG_` is set**: see 2.5.
7. **Anything else**: appended to the unfinished line, unless the long-line rule below applies.

Readers and pollers are woken only when a line ends, never for a byte of an unfinished line.

**Long-line rule.** A line can never hold more than `TTY_BUF_SIZE - 1` bytes plus its terminator. When appending an ordinary byte would leave no room for a terminator and the queue holds no finished line, the byte is discarded, counted as consumed, and not echoed. This holds whether or not the caller is blocking, because no reader could ever make room. Typing `TTY_BUF_SIZE + 1000` ordinary bytes and then NL must deliver exactly `TTY_BUF_SIZE` bytes, the last being NL, and leave nothing behind.

**When the queue is full and holds a finished line,** a reader can make room. A blocking caller waits for that. A non-blocking caller stops, with the partial-count result below.

### 2.4 Input processing in non-canonical mode

Applies to the master always, and to the slave when `ICANON_` is clear.

- No input translation at all: CR stays CR whatever `ICRNL_` says.
- No echo at all, whatever `ECHO_` says.
- On the slave, the signal characters of 2.5 still apply when `ISIG_` is set. On the master they never do.
- Every other byte, including 0 and any `VEOF_`, `VERASE_` value, is appended as data.
- Full queue: a blocking caller waits for room, a non-blocking caller stops.
- Readers and pollers are woken when the queue goes from empty to non-empty, and again at the end of the call if the queue is non-empty.

### 2.5 Signals from keys

When `ISIG_` is set on a slave and a byte (non-zero) equals `VINTR_`, `VQUIT_` or `VSUSP_`, the signal is `SIGINT`, `SIGQUIT` or `SIGTSTP` respectively, and:

- If the terminal has a foreground group: the entire input queue is cleared unless `NOFLSH_` is set, and the signal is scheduled.
- If it has none: the byte is swallowed, no signal.
- Either way the byte is consumed and not queued. In line mode it is then echoed per 2.6, with no following newline.

Scheduled signals are sent **after** the terminal's lock is released, at the end of the `tty_input` call, once for each distinct signal regardless of how many keys asked for it, in ascending signal number, to whatever the foreground group is at that moment, through `pscalTtySendGroupSignal`. This matters because sending a signal takes the task-table lock.

### 2.6 Echo

Only in line mode, and only with `ECHO_` set, except where noted. Echo goes through the driver's write, non-blocking: on a pty, directly to the other side's queue, bypassing output processing. **If the other side's queue is full the echo is lost, and the key-writer must not wait.** The terminal's lock is not held across the echo on a pty.

A byte "shows as control" when `ECHOCTL_` is set and it is below 0x20 or equals 0x7f, other than tab, NL, `VSTART_` or `VSTOP_`. Bytes at or above 0x80 do not show as control.

| Event | Echoed |
|---|---|
| Ordinary byte | The byte, or `^` followed by the byte XOR 0x40 if it shows as control |
| NL or `VEOL_` | CR NL, whatever the byte was |
| `VEOF_` | Nothing |
| `VERASE_`, with `ECHO_` and `ECHOE_` | BS SP BS for the removed byte, twice if the removed byte shows as control. The erase key itself is never echoed |
| `VKILL_`, with `ECHO_` and `ECHOK_` | The same for each byte removed. The kill key itself is never echoed |
| Signal key (2.5) | As an ordinary byte |
| Session-reader `VINTR_` (3.2), with `ECHO_` and showing as control | `^C` CR NL (using the actual byte) |
| Session-reader `VSUSP_` (3.2), with `ECHO_` and showing as control | `^Z`, no newline |
| Byte discarded by `IGNCR_` or the long-line rule | Nothing |

`ECHOKE_` needs no separate treatment. A test requires typing `gone` then the interrupt key at a command to produce exactly `gone^C` CR NL.

### 2.7 Read

`ssize_t ops->read(fd, buf, bufsize)`, in this order:

1. `bufsize == 0` returns 0, with no other checks.
2. A hung-up terminal returns 0 at once, **even with data queued**. A master whose slave has hung up likewise.
3. On a slave: the background check of 2.13, whose error is returned.
4. On a master in packet mode: the first byte of the result is the packet status, which is always 0 today. If `bufsize` was 1 the read returns 1 at once. The count returned includes this byte.
5. Waits as below, then copies.

**Line mode** (slave with `ICANON_` set). Waits until the queue holds a finished line. A hang-up while waiting returns 0; a non-blocking open returns `_EAGAIN` instead of waiting. A read returns at most one line, including its terminator (NL or `VEOL_`), and at most `bufsize` bytes. The rest stays for the next read. A short read may split a line, and later reads return the remainder without waiting.

**End-of-file mark:**

- The mark itself is never copied to the caller.
- A mark with nothing before it in the queue: the read returns 0, the mark is consumed, and a per-terminal count of end-of-file reads goes up by one. `pscalTtyTakeEofKey` asks whether a 0 was this: if the count is positive it decrements it and returns true.
- A mark after an unfinished line: the read returns that text, and the mark is consumed when the last of that text is taken, so the next read waits for new input. With a small `bufsize`, the earlier reads leave the mark in place.
- A mark after a finished line: the mark stays, and the next read returns 0.

So `"one\n", EOF, "two\n"` read back as `one\n`, then 0, then `two\n`. `"xy", EOF` read back as `xy`, then a wait.

A 0 from any other cause (hang-up, `VMIN_` of 0) must not change the count.

**Non-canonical** (`ICANON_` clear on a slave, or any master). A master behaves as `VMIN_` 1 and `VTIME_` 0 whatever its `cc` holds. Waits while fewer than `VMIN_` bytes are queued. A hang-up while waiting returns 0; a non-blocking open returns `_EAGAIN`. With the queue empty the wait has no time limit. With some bytes queued and `VTIME_` above 0, the wait is limited to `VTIME_` tenths of a second, restarted at each wake, and on expiry the read returns what there is. `VMIN_` of 0 never waits and may return 0, whatever `VTIME_` says.

Then at most `bufsize` queued bytes are returned. Text queued while the terminal was in line mode is treated as plain bytes, terminators included. If the queue is then headed by an end-of-file mark and the last byte copied was not a line terminator, the mark is consumed. A mark that falls inside the copied range is delivered as a byte 0x00 (today; not relied on by any test seen). A hang-up with an empty queue returns 0.

**A read already waiting must follow a mode change** (see B5 in section 4). If `ICANON_` changes while a slave read waits, it re-evaluates under the new mode at once, with no new input needed.

**Blocked reads are not interrupted by signals.** No virtual signal wakes them: only input, hang-up, a change of mode or thread cancellation. `_EINTR` from a read comes only from the background check. This is why the session reader exists (3.2).

**Bytes taken from the queue wake writers waiting for room.**

### 2.8 Write and output processing

`ssize_t ops->write(fd, buf, bufsize)`:

- A hung-up terminal, or a master whose slave has hung up, returns `_EIO`.
- With `OPOST_` set, each byte is transformed: CR is dropped if `ONLRET_`; otherwise CR becomes NL if `OCRNL_`; NL becomes CR NL if `ONLCR_` (a CR turned into NL by `OCRNL_` does not then gain a CR). With `OPOST_` clear, bytes pass unchanged.
- The result goes through the driver's write, blocking unless this open has `O_NONBLOCK`. On a pty, that means the other side's input processing. The caller waits with no lock held if the other side's queue is full.
- A negative driver result is returned as is. `_ENOMEM` if a working buffer cannot be had.
- **Any non-negative driver result returns `bufsize`,** the size asked for, not the size after processing and not the size taken (see section 5).

Background writes are never stopped (2.13). A write is not a cancellation risk beyond the wait above (3.5).

### 2.9 Ioctl

`int ops->ioctl(fd, cmd, arg)`. On a hung-up terminal, `TIOCSPGRP_` returns `_ENOTTY` and every other request returns `_EIO`.

| Request | `arg` | Effect | Result |
|---|---|---|---|
| `TCGETS_` | `struct termios_ *` | Copies out. On a master, the slave's | 0. On a master with no slave left, `_ENOTTY` |
| `TCSETS_` | `const struct termios_ *` | Replaces the whole record, including `cc`. On a master, the slave's. If `ICANON_` changes, wakes waiting readers | 0. As above |
| `TCSETSW_` | same | Same as `TCSETS_`, with no drain | 0 |
| `TCSETSF_` | same | Same, after clearing the slave's input queue and waking writers | 0 |
| `TIOCGWINSZ_` | `struct winsize_ *` | Copies out. On a master, the slave's | 0 |
| `TIOCSWINSZ_` | `const struct winsize_ *` | As `tty_set_winsize`, below. On a master, on the slave | 0 |
| `TCFLSH_` | the value itself, not a pointer | `TCIFLUSH_`, `TCIOFLUSH_`: clears this side's input queue and wakes writers. `TCOFLUSH_`: nothing | 0, or `_EINVAL` for any other value |
| `TIOCSCTTY_` | the value itself: non-zero forces | See 2.12 | See 2.12 |
| `TIOCGPGRP_` | `pid_t_ *` (32-bit) | See 2.12 | 0 or `_ENOTTY` |
| `TIOCSPGRP_` | `const dword_t *` | See 2.12 | 0 or `_ENOTTY` |
| `FIONREAD_` | `dword_t *` | Bytes in this side's queue, including unfinished line text and end-of-file marks | 0 |
| `TIOCSPTLCK_` | `const dword_t *` | Master only: non-zero locks, zero unlocks the slave | 0, or `_ENOTTY` on a slave |
| `TIOCGPTN_` | `dword_t *` | Master only: the terminal number | 0, or `_ENOTTY` on a slave |
| `TIOCPKT_` | `const dword_t *` | Master only: non-zero sets packet mode | 0, or `_ENOTTY` on a slave |
| `TIOCGPKT_` | `dword_t *` | Master only: reads it as 0 or 1 | 0, or `_ENOTTY` on a slave |
| Other, including `TIOCGPTPEER_` | | | `_ENOTTY` |

`TIOCGPTPEER_` is implemented in `vprocIoctlShim`, through `pscalPtyOpenSlave`. It never reaches the op.

`ssize_t ops->ioctl_size(int cmd)` returns the size in bytes of `arg`'s target: `sizeof(struct termios_)` for the four termios requests; `sizeof(struct winsize_)` for the two winsize requests; 4 for `TIOCGPGRP_`, `TIOCSPGRP_`, `TIOCSPTLCK_`, `TIOCGPTN_`, `TIOCGPTPEER_`, `TIOCPKT_`, `TIOCGPKT_`, `FIONREAD_`; 0 for `TCFLSH_`, `TIOCSCTTY_`; -1 otherwise. No caller of it was seen; it is safe to keep.

**Host request numbers are handled above this layer.** `vprocIoctlShim` translates host requests (`TIOCGETA` and so on) to these numbers and converts between `struct termios` and `struct termios_`, and between `struct winsize` and `struct winsize_`. Those conversions copy the flags named in 1.3 and the `cc` entries present on the host. Requests in Linux numbers pass the caller's pointer straight through. The op receives only Linux numbers and Linux structs.

**`tty_set_winsize(tty, ws)`:** stores the size, and sends `SIGWINCH` even if the size did not change. The target is the foreground group. If that is 0 and the terminal has a session: ask `pscalTtyGetForegroundPgid`; if positive, use it and also adopt it as the foreground group; otherwise use the session id. With no target, no signal is sent.

### 2.10 Flush

Clearing a queue discards finished lines, unfinished text and end-of-file marks, and wakes writers. `TCOFLUSH_` and the output half of `TCIOFLUSH_` do nothing, as output is never held inside the layer on the writer's side.

### 2.11 Poll and wakeups

`int ops->poll(fd)` returns a mask, never blocks, and takes these into account:

| State | Bits |
|---|---|
| Always | `POLL_WRITE` (even with the other side's queue full) |
| Hung up | adds `POLL_READ`, `POLL_ERR`, `POLL_HUP` |
| Master whose slave has hung up | adds `POLL_READ`, `POLL_HUP` |
| Otherwise, `ICANON_` set on this side | adds `POLL_READ` if a finished line or end-of-file mark is queued |
| Otherwise | adds `POLL_READ` if the queue is non-empty, whatever `VMIN_` says |
| Master with non-zero packet status | adds `POLL_PRI`. Never true today |

**Wake pipe.** One host pipe for the whole process. Every event a poller could be waiting on makes it readable: `vprocPollShim` adds its read end to the host poll, drains it when readable, and asks every `pscal_fd` again. Requirements on the pipe:

- Created once, on first use, lazily, by whichever thread gets there first.
- **Owned by no vproc** (`vprocHostPipeUnowned`). See B10.
- Both ends non-blocking and close-on-exec.
- A write must not raise SIGPIPE: where the platform has a per-descriptor setting, use it; otherwise block the signal on that thread around the write and consume any instance raised.
- Reads and writes use the host functions (`vprocHostRead`, `vprocHostWrite`), not the shims.
- A write to a full pipe is simply lost, as readers re-ask every file when woken.

**When a wake is required:** whenever a finished line, an end-of-file mark or non-canonical data becomes available, and on hang-up. Each open of the terminal causes one wake byte today, though one per event would be enough.

`vproc.c` also calls `pscal_fd_poll_wakeup` itself, from the session queue and pipes, with NULL or with its own `fd`.

No poll wake happens today when room appears for a writer (poll always reports writable anyway) or on a mode change. So text that becomes readable only because the mode went from line to non-canonical is not reported to a poller until the next wake or its timeout. Adding that wake is allowed.

### 2.12 Sessions and the controlling terminal

The layer keeps a process-wide map from session id to controlling terminal. An entry holds a reference on its terminal.

**`pscalTtyIsControlling(tty)`:** true if `tty` is the map's entry for the caller's session. False for NULL or a caller with `sid <= 0`.

**`pscalTtySetControlling(tty)`:** with `tty->session` non-zero and `tty` not already controlling for the caller, enters `tty` under `tty->session`, adding a reference, and releases any previous entry for that session. NULL or a zero `session` is a no-op. `vproc.c` calls this after setting `session` and `fg_group` by hand.

**`pscalTtyClearControlling(tty)`:** if the map's entry for `tty->session` is `tty`, removes it, clears `session` and `fg_group` on the terminal, and releases the reference.

**`pscalTtyDropSession(sid)`:** removes the entry for `sid`, clears `session` and `fg_group` on the terminal if it was owned by `sid`, and releases the reference. No-op if `sid <= 0` or there is no entry. vproc calls this when the last task of a session goes away.

**Claim on open (`tty_open`):** an open without `O_NOCTTY` claims the terminal if all of these hold: the terminal has no session; the caller is a session leader; the caller's session has no controlling terminal. Then `session` is the caller's sid, `fg_group` is the caller's pgid (or the sid if that is not positive), the map entry is made, and `pscalTtySetForegroundPgid` is told. This applies to a master too.

**`TIOCSCTTY_`:**

| Situation | Result |
|---|---|
| Caller's sid not positive, or caller not a leader | `_EPERM` |
| Already the caller's controlling terminal | 0 |
| Caller's session has a controlling terminal and this terminal is not owned by that session | `_EPERM` |
| Terminal owned by another session and force is zero | `_EPERM` |
| Otherwise | Claimed as on open. With force, any previous entry for the caller's session is dropped first as in `pscalTtyDropSession` |

**`TIOCGPGRP_`:** on a master, returns the slave's foreground group, with no checks; `_ENOTTY` only if no slave remains. On a slave, `_ENOTTY` unless the terminal is the caller's controlling terminal and has a non-zero foreground group.

**`TIOCSPGRP_`:** `_ENOTTY` unless the terminal is the caller's controlling terminal and the caller's sid equals `session`. On success stores the value, unvalidated, and calls `pscalTtySetForegroundPgid(session, value)`.

**`pscalTtyOpenControlling(flags, out_fd)`:** `_EINVAL` if `out_fd` is NULL; otherwise sets `*out_fd` NULL. `_ENXIO` if the caller's sid is not positive or the session has no controlling terminal. `_ENOMEM` if an open cannot be made. On success `*out_fd` is a new open with `flags` and its own reference on the terminal, and the result is 0.

`vprocOpenShim` builds `/dev/tty` on this, and it depends on `_ENXIO` and `_ENOTTY` to trigger binding the session's terminal and retrying. `/dev/console` and `/dev/tty1` also use it, with no retry.

### 2.13 Background reads and writes

**Read check.** If the terminal is the caller's controlling terminal, it has a non-zero foreground group, and the caller's process group differs, the layer sends `SIGTTIN` to the caller's group. The result is `_EINTR` if that was delivered and `_EIO` if `pscalTtySendGroupSignal` failed. Otherwise there is no effect and the result is 0. There is no check for ignored or blocked `SIGTTIN` or for an orphaned group.

The check is run at the start of every slave read and by `pscalTtyCheckBackgroundRead`. The check does not re-run after a wait, so a read waiting when the foreground group changes keeps waiting.

**Write:** no check. Background writes succeed. `SIGTTOU_` is defined but unused.

**`pscalTtyCheckBackgroundRead(fd)`:** exists because reads of the session's terminal are served from a queue in `vproc.c` and never reach the op, so a background job needs the check made separately. It returns the check's result only and reads nothing.

### 2.14 Pty allocation

**`pscalPtyOpenMaster(flags, out_master, out_pty_num)`:**

- `_EINVAL` if either out pointer is NULL.
- Allocates the **lowest free number**, where a number is free when no slave holds it and it is not reserved.
- `_ENOSPC` if all 4096 are taken.
- Creates master and slave together. The slave starts **locked**, with attributes per the reservation (below), and the host node is made (3.6).
- Returns a new open of the master with `flags`. The slave is not opened. An open without `O_NOCTTY` may claim the master (2.12).
- On failure, the number is given back and any terminal made is released: `_ENOMEM` for an allocation failure, or the error from `init`.
- Out values are set only on success.

**Reservation.** Between choosing a number and creating the pair, the number is visibly taken. `pscalPtyExists` is true, `Get`/`SetSlaveInfo` work and apply to the eventual slave, and `pscalPtyOpenSlave` returns `_ENXIO`. Default attributes: perms 0620, uid `geteuid()`, gid `getegid()`.

**`pscalPtyOpenSlave(pty_num, flags, out_slave)`:**

| Case | Result |
|---|---|
| `out_slave` NULL | `_EINVAL` |
| Number out of range, free or only reserved | `_ENXIO` |
| Master gone | `_EIO` |
| Still locked | `_EIO` |
| Allocation failure | `_ENOMEM` |
| Otherwise | 0, and a new open with `flags` and its own reference |

Permissions are not checked. Any number of slave opens may exist, and a slave may be reopened after all opens have closed, if the master is still there.

**Numbering and reuse.** A number becomes free only when the slave is gone, which needs the master released and every open and session reference to the slave released. Masters and slaves are found by number.

**`vprocOpenShim`** maps paths onto these: `/dev/ptmx` to `pscalPtyOpenMaster`, `/dev/pts/<n>` and `/private/dev/pts/<n>` to `pscalPtyOpenSlave`, with `vprocStatShim` answering from `pscalPtyGetSlaveInfo` (`ENOENT` on -1). `vprocFstatShim` reports `st_rdev` from `type` and `num` and `st_ino` as `num + 3`.

### 2.15 Close and hang-up

**A terminal reference** is held by each open, by the session map's entry, and by a master for its slave.

**Closing an open** detaches it, runs driver close, drops the reference.

**Last slave open closed:** the master becomes hung up, and its waiting reads and writes wake. "Last" means no opens remain; the master's own reference and the session map's are not counted. Today the master stays hung up even if the slave is later reopened.

**Master's last reference dropped:** the slave becomes hung up, its waiting readers wake, the link between them is broken so later slave opens give `_EIO`, and the host node is removed.

**Hung-up terminal:**

| Operation | Result |
|---|---|
| Read | 0 immediately |
| Write | `_EIO` |
| Poll | `POLL_READ`, `POLL_WRITE`, `POLL_ERR`, `POLL_HUP` |
| Ioctl | `_ENOTTY` for `TIOCSPGRP_`, else `_EIO` |
| `tty_input` | still queues; `vproc.c` writes keys this way and the bytes then just wait |

**A master before any slave open** is not hung up: reads wait, and writes go into the slave's queue, whose processing applies.

**`tty_hangup` directly on a master** is how `vprocSessionStdioDestroy` stops its output thread: that thread's read must return 0 promptly so that the join finishes, and a blocked master read must wake.

No signal is sent on hang-up. `SIGHUP` is not generated.

### 2.16 Limits

| Limit | Value | When reached |
|---|---|---|
| Queue on each side | 4096 positions; an end-of-file mark takes one | Blocking input waits; non-blocking input stops; line mode drops per 2.3 |
| Line length | 4095 bytes plus terminator | Excess dropped silently |
| Pty numbers | 4096 | `_ENOSPC` |
| Session map | grows without limit | If it cannot grow, the terminal does not become controlling. No error is reported |

**`tty_input`'s result:** the number of bytes consumed, including discarded and signal bytes. If stopped by a full queue with some consumed, that count. If none were consumed, `_EAGAIN` (non-blocking). `len` of 0 returns 0.

## 3. PSCAL specifics

### 3.1 Everything runs in one process

Each command is a thread (or several) with a `VProc`, a virtual process with its own descriptor table. There is no fork. Host fds, `pthread_cancel`, process-wide signal handlers and a single address space are shared by every session and command. Multiple terminal sessions (tabs) run at the same time. Host signals are not how control keys reach commands: the app sends keys as bytes and the layer above turns them into virtual signals, which `vprocKillShim` delivers through the task table.

Virtual signals do not wake blocked terminal reads (2.7).

### 3.2 The session's terminal queue

**This whole mechanism is not how Linux works, and goes when section 8's L20 is done.** Until then it stays, and everything below holds.

A session (`VProcSessionStdio`, one per tab) owns a pty and, lazily, a queue in `vproc.c`. That code is **not** being replaced, but it depends on exact terminal behaviour, so it is described here.

**Setup.** `vprocSessionStdioInitWithPty(session, slave, master, id, kernel_pid)`:

- takes `stdin_pscal_fd` = `pty_slave` = `slave`, and `stdout_pscal_fd` and `stderr_pscal_fd` as extra references to `slave`;
- calls `pscalTtySetSessionReader(slave)`, which marks the terminal permanently as having a session reader and changes `tty_input`'s line-mode treatment of the interrupt and suspend keys (2.3 item 5);
- starts an output thread that reads the master in chunks of up to 8192 bytes and hands them to the session's output handler, or to a backlog when none is attached or output is paused;
- registers slave and master under the session id, adding references. If a window size was already recorded for the session (a resize may arrive first), applies it at once with `tty_set_winsize`.

`vprocSessionStdioActivate` on a thread binds the terminal as the controlling terminal of the caller's session, if the terminal has no session yet, by setting `session` and `fg_group` to the sid and calling `pscalTtySetControlling`.

**Keys in.** `vprocSessionWriteToMaster[Mode]` feeds `tty_input` on the slave directly, until all bytes are consumed, retrying `_EINTR`. `blocking=false` must return promptly with a partial count, or `-1`/`EAGAIN` if nothing fit. This is called from the app's UI side, so **a non-blocking `tty_input` must never wait**, including in echo.

**The reader thread** starts on demand (first read of the terminal, first poll, or `vprocSessionInputEnsureShim`). It is a host thread with no vproc, made with `vprocHostPthreadCreate`, with `vprocSessionStdioActivate` and `vprocSetShellSelfPid` applied. It calls `ops->read` on the slave for **one byte at a time**, in a loop, and moves bytes into the queue.

What it does with results:

| Read result | Action |
|---|---|
| 0, and `pscalTtyTakeEofKey` true | Adds an end-of-file mark to the queue |
| 0 otherwise, on the session's terminal | Treated as "nothing yet": short back-off (1 to 16 ms), retry until stopped |
| `_EIO` on the session's terminal | Same |
| `_EINTR` | Retry at once |
| `_EAGAIN` | Back-off, retry |
| Anything else | End of input: queue marked ended, thread exits |

Because hang-up reads as 0, the thread stays until `stop_requested` is set by session teardown.

**Control keys.** The byte values 3 and 26 are matched literally (not through `cc`), unless the session has control-byte passthrough or `PSCALI_DISABLE_SOFT_SIGNALING` is set:

- Shell in the foreground and reading its prompt: queued as a byte.
- Foreground group contains a remote client (command name `ssh`, `scp` or `sftp`): queued as a byte.
- Otherwise SIGINT or SIGTSTP goes to the foreground group through vproc. If nobody could be signalled, queued as a byte.
- If signalled: when the terminal is in line mode, queue and marks are cleared. An interrupt flag is set, recording whether it was the interrupt key.

**Reading.** Every read through the shims on any open of the session's terminal, including a dup and `/dev/tty` or `/dev/pts/N` opened separately, is served from the queue and never reaches the terminal op. In a pipeline stage `pscalTtyCheckBackgroundRead` runs first.

| Queue state | Reader sees |
|---|---|
| Bytes | Up to `count`, stopping at the next end-of-file mark and, when the terminal is in line mode, after the first NL |
| End-of-file mark first | 0, once. If the shell is reading its prompt, the mark is silently discarded instead |
| Interrupt flag from the interrupt key, line mode, pipeline stage (set with `vprocSetPipelineStage`) | 0, and a per-thread flag is set. All further reads on that thread return 0 until `vprocTakeTerminalInterrupted` clears it. The shell turns that into status 130 |
| Interrupt flag from the interrupt key, shell reading its prompt | One byte, 0x03, and any pending virtual SIGINT is consumed |
| Interrupt flag, any other case (raw mode, the suspend key) | `-1`, `errno` `EINTR` |
| Nothing, non-blocking | `-1`, `errno` `EAGAIN` |
| Nothing, blocking | Waits |
| Input ended | 0 |

Non-blocking comes from `O_NONBLOCK` on the file descriptor's open, or an explicit `Mode` argument. Up to 8 end-of-file marks are held; more are dropped.

**Modes.** What the shell gives a command is line mode with echo, and `ISIG_` clear: Ctrl-C and Ctrl-Z stay bytes for the session reader to act on. At the prompt the terminal is raw: `ICANON_`, `ECHO_`, `ISIG_` clear. The shell switches between them at every command, while the reader thread is parked in a read of the terminal. Hence B5.

**Control keys and line mode, end to end.** With `ISIG_` clear in line mode, a Ctrl-C must get past an unfinished line at once, or the reader, which only sees finished lines, would never see it. That is 2.3 item 5. The reader then receives byte 3 immediately, the queue is emptied, and any waiting command read ends.

Without a session reader, the same bytes stay data, as on any terminal.

**Session teardown.** `vprocSessionStdioDestroy`: unregisters, hangs up the master by `tty_hangup` under `tty->lock`, joins the output thread, sets the reader's stop flag, closes the stdio references and the master, then waits for the reader to finish. The reader holds its own reference to the slave, blocked in a read, so **dropping the master's last reference must hang up the slave and wake that read**, or teardown waits for ever.

**Resize.** `vprocSetSessionWinsize(id, cols, rows)` records the size, applying it via `tty_set_winsize` if a slave is registered (`xpixel` and `ypixel` zero); `ESRCH` otherwise, with the size kept for later. `vprocGetSessionWinsize` reads `winsize` under `tty->lock`, falling back to the recorded size if the terminal's is zero.

### 3.3 The fake pty

`pscalPtyOpenFake(driver)` gives a terminal that has a custom driver instead of a master. `_EINVAL` as an error pointer if `driver` is NULL; `_ENOSPC` likewise if no number is free. It reserves a number from the pty slave numbering and stores the new terminal in the **slave table**, by setting the driver's `ttys`, `limit` and `major` to the slave driver's. So `pscalPtyOpenSlave(n)` and `pscalPtyGetSlaveInfo(n)` find it, `pscalPtyExists(n)` is true, and it occupies a number. `type` is `TTY_PSEUDO_SLAVE_MAJOR`; default attributes apply; the host node is made. `pscalPtyIsSlave` is false for it, as its driver is not `pty_slave`.

The returned reference belongs to the caller. Output written to it goes to `driver->ops->write`. The driver's `init` runs at creation.

**No caller was seen in the files read.** The census in section 7 decides whether this needs to exist. If it has no caller it can be dropped.

Also present and possibly unused: a console driver, major 4, up to 64 terminals, whose write discards data and reports the full size, which is registered in `tty_drivers`.

### 3.4 Locks held by callers

The replacement's internal locks are its own business, but these are observable, because getting them wrong deadlocks.

| Entry point | What the caller may hold | Consequence |
|---|---|---|
| `pscalTtyDropSession` | **The task-table lock**, which is not recursive (vproc calls it while clearing a task) | Must not call any hook that takes it, directly or through release and cleanup: none of `pscalTtyCurrent*`, `pscalTtyIsSessionLeader`, `pscalTtySendGroupSignal`, `pscalTty*ForegroundPgid` |
| `pscal_fd_close` | A vproc's descriptor-table lock; the session-registry lock | The whole close path, including last-reference cleanup and host node removal, must not use hooks, shims or any `vproc*` function that takes those locks. Host removal uses raw functions with the bypass (3.6) |
| `tty_set_winsize` | The session-registry lock | May send a signal (task-table lock). Must not call session-registry functions |
| Any `ops` entry, `tty_input` | No terminal lock | Must be safe from any thread |
| `tty_hangup` | **`tty->lock`** | Must not retake it. Must not hold it across a wake |

The hooks marked V take the task-table lock (`pscalTtyCurrentPid` excepted), and resolving the shell's pid on a thread with no vproc can also take the session-registry lock. `pscalTtyDropSession` is entered with the task-table lock held. So **the replacement must not hold a lock that `pscalTtyDropSession` or the close path needs while it calls a hook**. The order vproc uses when it takes terminal locks directly is the session-registry lock, then `tty->lock`. A signal must be sent with no terminal lock held, as 2.5 requires for keys, and a replacement should do the same for `SIGTTIN` and `SIGWINCH`.

A pair of queues filling in both directions must not deadlock: one thread blocked writing the master and another blocked writing the slave. Neither may hold a lock while waiting. Likewise, echo into a full queue from a master write must not wait.

### 3.5 Blocking and cancellation

| Call | Can block? |
|---|---|
| `ops->read` | Yes, unless `O_NONBLOCK` |
| `ops->write`, `tty_input` with `blocking` | Yes, on a full queue |
| `tty_input` with `blocking` false | Never. No waiting of any kind, echo included |
| `ops->poll`, `ops->ioctl`, `pscal_fd_*`, hooks, `pscalPty*`, `pscalTty*` | No |

**Cancellation.** `kill` on a job cancels its threads with `pthread_cancel`, wherever they are. So:

- **A blocking wait must be a cancellation point, and must release every lock the layer holds when cancelled.** A POSIX condition wait reacquires its mutex before cleanup handlers run; without a handler to release it, the thread dies holding the lock and everything else that touches that terminal hangs. Include any "waiting" bookkeeping in the cleanup.
- **Nothing else with a layer lock held may be a cancellation point.** That rules out host I/O that is a cancellation point, debug `fprintf`, `nanosleep`, and any other condition wait. The notes in `ios-applet-vproc-rules.md` say vproc's host I/O reaches the kernel through the non-cancel entry points, which would make `vprocHostWrite` and `vprocHostRead` safe here; the bodies of those two functions were not read, so confirm that, or send the wake with no layer lock held.
- **The caller's cleanup path re-enters the layer.** `vprocReadShim` and `vprocWriteShim` install a handler that calls `pscal_fd_close` on the reference they hold, so after a cancelled read or write that call must succeed, with no lock left held.
- `vprocCondWait` and `vprocCondTimedWait` are static to `vproc.c` and not available here. The layer needs its own equivalent.

**Non-blocking `tty_input`** runs on threads that also serve the app's UI; **no waiting**, and no call that blocks on the state of another thread beyond short lock holds.

### 3.6 Host nodes for `/dev/pts`

When path truncation is on (`pathTruncateEnabled()`), a pty number also has a placeholder file on the host, so that directory listings show it:

| Event | Host effect |
|---|---|
| Number reserved, pair made, or attributes set | Ensures directory `/dev/pts` (0755), file `/dev/pts/ptmx` (0666), file `/dev/pts/<n>` (created exclusive, 0620), then applies the slave's perms (masked to 0777), uid and gid |
| Master's last reference dropped, or reservation given back | Removes `/dev/pts/<n>` |

Paths are expanded with `pathTruncateExpand`. All failures are ignored. Host calls must bypass the shims: `pscalHostOpenRaw` for the open, `vprocHostClose` to close, and `mkdir`, `chmod`, `chown`, `unlink` inside `vprocInterposeBypassEnter`/`Exit`.

The removal path runs during last-reference cleanup, so it must not take any vproc lock (3.4).

### 3.7 Shim-bypass build requirements

`CMakeLists.txt` force-includes `runtime/vproc/vproc_shim.h` into **every** iOS source, which turns `read`, `write`, `close`, `dup`, `pipe`, `open`, `fstat`, `stat`, `chmod`, `chown`, `ioctl`, `poll`, `getpid`, `kill`, `pthread_create`, `sigaction`, `pthread_sigmask`, `getenv` and others into `vproc*Shim` calls, which take slots in the current vproc's table rather than host fds.

A source file that calls host functions on host fds needs the per-source definitions `VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1`. Setting only the first has no effect, as the shim header undefines it unless the second is also set. Today:

| Line | File | Why |
|---|---|---|
| `CMakeLists.txt` 112 | `pscal_fd.c` | wake pipe, `fcntl`, signal mask, `sigwait` |
| `CMakeLists.txt` 113 | `pscal_pty.c` | `mkdir`, `chmod`, `chown`, `unlink`, `geteuid` |
| `CMakeLists.txt` 1968-1972 | all five `.c` files | the source list, under `PSCAL_PLATFORM_IOS` |

`pscal_tty.c` and `ish_compat.c` are compiled **with** the shims active today. If new files have different names, or if a terminal source starts calling host functions, these lines must change. An interposer also routes host `read`, `write`, `ioctl` and their non-cancel forms through the shims unless bypass is active, so a host call without the bypass may loop back into the shim even in a file with the shims disabled. `vprocHostRead` and similar deal with that. Use them.

Do not use `pthread_create` in the layer, as it is a macro for the vproc shim. If a thread were ever needed, `vprocHostPthreadCreate`.

## 4. Behaviours that look like past bug fixes

Each is a requirement, with the reason it matters.

**B1. End of file is a mark in the queue, not byte 4, and gives one 0-byte read.** Input continues afterwards. Earlier input is read first. Applications treat one 0 as end of file; a shell at its prompt would treat it as the end of the session, so a mark that outlives its command must be possible to discard (`pscalTtyTakeEofKey` keeps it distinguishable from the other reasons a read gives 0).

**B2. How the end-of-file key pairs with the text before it decides what the next read sees.** `"xy"^D` gives `xy` and then waits, because the key's job there was to release a partial line. `"one\n"^D` gives `one\n`, then 0, because the line had already been released and the key still means end of file. Getting this wrong either hides a real end of file or invents one.

**B3. An over-long unfinished line must never stall the key writer.** Nothing can drain text that has no terminator, so a wait there would be permanent, and the writer may be the UI. Excess bytes are discarded and one position stays free for the terminator, so that the line can still end.

**B4. On a terminal with a session reader, Ctrl-C and Ctrl-Z must reach the reader immediately in line mode, without Return,** discarding what was typed. In line mode with `ISIG_` clear, the reader thread only ever receives finished lines, so a key left behind unfinished text would do nothing until Return: Ctrl-C at `cat` would appear dead. On a terminal without a session reader the same bytes must remain ordinary line text.

**B5. A read already waiting follows a mode change, in both directions.** The session's reader thread is parked in a terminal read nearly all the time, and every command changes the mode while it is parked. Without this, a reader parked as line-mode does not receive raw keys until Return, and one parked as non-canonical returns a literal byte 4 instead of an end-of-file mark. Setting termios must wake readers when `ICANON_` changes, and the wait must re-check.

**B6. A waiting read's cancel must release the terminal's lock.** See 3.5. Without it, one `kill` could hang the whole session.

**B7. The interrupt key's echo includes CR NL when it ends a command's line read.** On a normal system a shell moves to a new line after its child dies from SIGINT. Here the command has not died, so nothing else moves the cursor, and `gone^C` would otherwise run into the next prompt.

**B8. Interrupt key at a command: lines typed ahead are discarded.** With `ISIG_` clear, 2.3 item 5 clears the terminal's queue and the session reader clears its own. Otherwise lines typed before Ctrl-C would run as commands after the interrupted one.

**B9. The session's terminal must not take `O_NONBLOCK` from `fcntl`, while a separate open of the same terminal must.** Applies at the `vprocFcntlShim` level, not in the op. But the op must honor each open's `flags` separately, because the session's one open is shared by the reader and all later commands, whereas `stty -F` opens by name with `O_NONBLOCK` and then clears it.

**B10. The wake pipe belongs to no vproc.** A descriptor created through a vproc-owned call is closed when that vproc ends, while the global keeps the number. Host numbers are reused, so a later wake would then write into, and a later drain read from, some unrelated file that received that number: user data gets corrupted with no error anywhere.

**B11. Wakes must use the host's non-shim I/O and tolerate a closed or full pipe without SIGPIPE.** A signal handler belongs to the whole app, and a stray SIGPIPE on the wrong thread can end every session.

**B12. Echo must not hold the terminal's lock across the write to the other side.** Otherwise a master write and a slave write can deadlock on each other's lock. Echo is also non-blocking and may be lost, so that a full master queue cannot stall the key-writer.

**B13. A master's terminal modes apply to the slave.** `TCGETS_`, the `TCSETS*` family and winsize on a master act on the slave, so that the app can configure the terminal from its end. `FIONREAD_` and `TCFLSH_` stay on the side they were called on.

**B14. A 0 from a hung-up or non-canonical read must not be mistaken for an end-of-file key.** Password prompts in `ssh` and `scp` read through this path, and a transient 0 used to end them after the first character. The session reader treats a non-key 0 and `_EIO` as "try again" and needs the distinction. Both results must remain as specified here.

**B15. Signals are sent after the terminal's lock is released.** `tty_input` is deliberately ordered so as not to hold terminal and task state at once.

**B16. The terminal's foreground group can be adopted from vproc's record during a resize.** `tty_set_winsize` asks `pscalTtyGetForegroundPgid` when it has none, and finally uses the session id. A resize can arrive before the session's job-control state settles, and a program must still get SIGWINCH.

**B17. `pscalTtySetForegroundPgid` must not call back into the terminal.** vproc separates "record" from "record and sync the terminal" to prevent a loop; the terminal uses only the former.

**B18. Poll on the session's terminal reports an end-of-file key as readable, and an unfinished line as not readable.** Tools like `ssh` poll before reading, including through a dup of stdin. Poll merges the terminal op's answer with the queue's, so an op that claimed readability for an unfinished line would make callers spin.

**B19. Reservation prevents two allocators from racing to the same number.** Number selection and host node creation are separated, so the number must be visibly taken during that gap, and given back on failure.

**B20. Slave opens before unlock fail `_EIO`.** `vprocOpenShim` on `/dev/ptmx` tries a slave open immediately and quietly tolerates that failure.

**B21. A slave's last close hangs up the master, ignoring the session map's reference.** A terminal that became someone's controlling terminal holds an extra reference; counting it would mean the master never learns its slave has gone.

**B22. `tty_set_winsize` works before a session exists.** Resize can come before a shell starts: size is stored, no signal, no failure.

**B23. In line mode the session queue gives one line per read.** Typed-ahead lines belong to whoever reads next, as a command may read one line and exit. The queue enforces this itself, using `lflags`, so `lflags` must be readable at any time under `tty->lock` or an accessor.

**B24. An ioctl on a slot whose target pointer is smaller than the host's struct must not overrun.** `struct termios_` is smaller than Darwin's `struct termios`. The op must copy exactly its own struct's size.

**B25. Output write lengths reported to callers count input bytes, not expanded bytes.** With `ONLCR_` adding CRs, returning the expanded size would look like a write of too much. (But see section 5 on the partial case.)

## 5. Known gaps

Each is what the code did at the base commit or failed to do. They weren't required for the first replacement, which had to preserve behaviour. **Since the owner's design rule of 2026-11-04 they are bugs against Linux, except VDISCARD and VSWTC, which Linux doesn't implement either. Section 8 says what to do about each and in what order.** Where noted below, a fix changes behaviour callers may have adapted to, so section 8 changes those callers with it.

**Termios features not implemented:**

- `VWERASE_`, `VLNEXT_`, `VREPRINT_`, `VDISCARD_`, `VEOL2_`, `VSWTC_`: values are stored and returned, and do nothing.
- `IXON_`, `VSTART_`, `VSTOP_`: no flow control. Those bytes are data.
- `IEXTEN_`: stored; gates nothing.
- `ECHOKE_`, `ECHONL`, `ECHOPRT`: not implemented.
- `TOSTOP` and background write stops: not implemented.
- `ONOCR_`, tab expansion, `XCASE`, delays and every `iflags` bit other than the three translated: not implemented. `ISTRIP`, `IUCLC`, `IGNBRK`, `INPCK` and parity are ignored.
- `cflags` and `line`: stored only.
- `VTIME_` with `VMIN_` 0: not honored; such a read never waits.
- Input translation and echo in non-canonical mode: absent (2.4). **Filling this in alone would break callers**: the prompt and frontends set non-canonical mode and may leave `ICRNL_` or `ECHO_` set. Linux honours those flags, so the callers are wrong too: fix both together, callers first (section 8, L2).

**Hang-up and session gaps:**

- No `SIGHUP` on hang-up or on session leader exit, and no `SIGCONT`.
- A read of a hung-up terminal returns 0 immediately even with data queued, so **output written just before the slave closes can be lost** if the master has not read it yet. Linux delivers it first.
- A master stays hung up after its slave is reopened.
- Read of a master after the slave's close returns 0, not `EIO` as on Linux. The output thread treats 0 as the end.
- `TIOCSCTTY_` with force, taking a terminal from another session, leaves the old session's map entry pointing at it.
- A map entry should hold exactly one reference. Today one can be left over in two cases: when the map cannot grow, and when `pscalTtySetControlling` is called on a terminal already mapped for its own session by a thread in a *different* session (`vprocSessionStdioActivate` can do this). A leftover reference keeps the number from being reused and keeps the slave's last close from hanging up the master. Holding exactly one is the correct behaviour and is what 2.12 and 2.15 specify, but it means those two events may start happening where today they do not, so test session teardown and tab reuse.
- `TIOCSPGRP_` does not validate the group, send `SIGTTOU`, or give `EPERM`.
- Background read does not check for ignored or blocked `SIGTTIN` or an orphaned group.
- An open of a master without `O_NOCTTY` can claim it as controlling.
- No `TIOCNOTTY`, `TIOCSTI`, `TCSBRK`, `TCXONC`, `TIOCOUTQ`, `TIOCEXCL`, or `TIOCGSID`.
- Permissions are stored and reported, not enforced.

**Reporting gaps:**

- A slave or master write returns `bufsize` even when the other side's queue stopped a non-blocking write early. The rest is lost silently. A fix would be correct by POSIX, but `tty_write`'s callers do not currently loop on short writes in the session paths seen, so review them before changing.
- `POLL_WRITE` is always reported, even with no room.
- `FIONREAD_` counts unfinished line text and end-of-file marks, where Linux counts only what a read could return.
- `pscalCompatErrno` turns `_ENOENT`, `_ESRCH`, `_EMFILE`, `_EEXIST` and others into `EIO`. So `chmod` on a missing `/dev/pts/N` reports `EIO`, and a full table on `TIOCGPTPEER_` reports `EIO`.
- `vproc.c`'s in-process pipe ops return host `POLLIN`, `POLLOUT`, `POLLERR` and `POLLHUP` from `ops->poll`, while the terminal returns `POLL_READ` and so on, and `vprocPollShim` treats every result as the `POLL_*` values. That works only because the two sets are numerically identical on Darwin and Linux. **The numeric values in 1.3 are therefore required**, unless that code is changed at the same time.
- Packet mode's status byte is always 0; no event sets it.

**Wake pipe race:** a process-wide wake pipe drained by whichever poller wakes first can in principle cost a second poller its wake, if it enters its host poll just after another drained. Today's readers re-ask all their files on any wake. A per-waiter mechanism would be an improvement, and is not required.

**Debug tracing:** `PSCALI_TTY_DEBUG` and `PSCALI_TOOL_DEBUG` turn on `[tty-sig]` lines on stderr today. Not required.

**Outside this layer, for information:** `ttyname` on a slot (`who am i` prints nothing), and `/dev/fd`, which does not exist in the app. `vprocFstatShim` calls every `pscal_fd` a character device, in-process pipes included, so `tail -f` on a pipe never ends. Not part of this replacement.

## 6. Test map

All under `Tests/ios_vproc/`. `T` is `test_session_terminal.c` (each case in its own process with a 30-second alarm, so a hang fails that case). `V` is `test_vproc.c`, whose bodies were mostly read by name only, marked (n). `S` is `test_scp_prompt_regression.c`, `R` is `test_resize_harness.c`.

| Requirement | Test |
|---|---|
| Raw keys, one at a time and in bursts, in order (2.4) | T `case_raw_every_key_one_at_a_time`, `case_raw_burst_stays_in_order` |
| Another open of the terminal shares keys (2.1, 3.2) | T `case_second_open_of_the_terminal` |
| Line waits for Return, echo with CR NL, ICRNL (2.3, 2.6) | T `case_line_waits_for_return_and_echoes` |
| Line delivered whole over many lines | T `case_line_every_key_of_many_lines` |
| One line per read (2.7, B23) | T `case_line_one_line_per_read` |
| Erase (2.3) | T `case_line_erase_key` |
| End-of-file mark semantics (2.7, B1, B2) | T `case_line_end_of_file_key` |
| Old EOF discarded at prompt (3.2, B1) | T `case_prompt_ignores_old_end_of_file_key` |
| Long line (2.3, B3) | T `case_line_too_long_for_the_buffer`, V `session_write_to_master_nonblocking_respects_capacity` (body read: first call returns partial count, second `EAGAIN`, in non-canonical mode) |
| Ctrl-C/Z past an unfinished line (B4) | T `case_line_control_keys_get_past_the_line` |
| The same bytes without session reader stay data (B4) | T `case_control_keys_stay_data_without_session_reader` |
| Interrupt key ends a waiting read, echo `^C`, sticky until taken (3.2, B7) | T `case_interrupt_key_ends_a_waiting_read` |
| Typed-ahead lines discarded (B8) | T `case_interrupt_key_takes_lines_typed_ahead` |
| Raw mode gets `EINTR`, not end of input (3.2) | T `case_interrupt_key_leaves_raw_mode_input_open` |
| Prompt gets byte 3, no pending signal left (3.2) | T `case_prompt_takes_the_interrupt_key` |
| Waiting read follows mode (B5) | T `case_waiting_reader_follows_change_to_raw`, `_to_line`, `case_prompt_and_command_turns` |
| Poll: line, unfinished line, EOF key (2.11, B18) | T `case_poll_sees_lines_and_the_end_of_file_key` |
| `struct termios_` size and Linux requests (1.2, B24) | T `case_termios_in_linux_numbers` |
| Host requests, including top-bit numbers | T `case_termios_in_the_hosts_numbers` |
| Reader survives 0 and `_EIO`, and poll through stdin and a dup (B14, B18) | S `main`; V `session_input_reader_ignores_transient_pty_zero_read` (n), `scp_like_prompt_survives_first_character_input` (n), `scp_like_prompt_survives_transient_eio_after_first_character` (n) |
| Session winsize, ioctl read-back, deferred replay (3.2, B22) | R all; V `winsize_round_trip` (vproc's own record) |
| `pscal_fd` generic: custom ops, retain, userdata | S `create_interactive_input_fd` |
| `O_NONBLOCK` per open, session's refused (B9), F_GETFL modes | V `fcntl_on_pty` (body read) |
| `/dev/tty` in a pipeline stage (2.12) | V `dev_tty_available_in_pipeline` (start of body read) |
| `/dev/ptmx` open, session registration (B20) | V `ptmx_open_registers_session` (body read) |
| Output through master to handler; backlog, late attach, pause | V `session_output_handler_delayed_attach_receives_pending_output`, `session_output_handler_burst_tabs`, `session_output_pause_resume_flushes_backlog` (bodies read) |
| Background `SIGTTIN` (2.13) | V `background_tty_signals` (n), `background_stop_foreground_cont` (n) |
| Foreground group (2.12) | V `foreground_handoff_resumes_stopped_group` (n), `pgid`/`sid` file `foreground_pgid_round_trip`, `foreground_updates_multiple_times`, jobcontrol file `tcsetpgrp_tracks_session_foreground` (these use the task table with no terminal) |
| Control keys routed, no bleed between sessions (3.2) | V `session_control_chars_route_to_shell_input_when_shell_foreground` (n), `session_ctrl_fallback_byte_remains_readable_without_forced_interrupt` (n), `session_ctrl_c_dispatches_to_foreground_job_when_not_shell_foreground` (n), `session_ctrl_z_*` (n), `session_ctrl_c_does_not_bleed_between_sessions` (n), `session_ctrl_z_does_not_bleed_between_sessions` (n) |
| Cancelled read releases its descriptor (3.5, B6) | V `cancelled_read_lets_go_of_its_descriptor` (n). **Likely uses an in-process pipe, not a terminal; check** |
| Wake pipe survives closure of first poller (B10) | V `destroy_leaves_replaced_stdio_number_alone` (body read) covers a related collision, not the pipe directly |
| `/dev/ptmx` stat | V `device_stat_bypasses_truncation` (body read) |
| Session termination | V `terminate_session_discards_entries` (n) |

**No test found, in what was read:**

- Input: `INLCR_`, `IGNCR_`, `VKILL_`, `VEOL_`, 0 byte as data, `VQUIT_`, `NOFLSH_`, `ISIG_`-set signal generation through `tty_input` on a slave (no test sends these with `ISIG_` on), once-per-signal coalescing and ordering.
- Echo: erase and kill echo sequences, `ECHOE_`/`ECHOK_` off, `ECHOCTL_` off, `^Z` echo with no newline, double erase of a control byte.
- Read: `VMIN_`/`VTIME_`, `VMIN_` 0, non-blocking `_EAGAIN` on a real terminal in both modes, packet mode, a partial read of a line.
- Write: every output flag (`ONLCR_` is seen only indirectly), `_EIO` after hang-up, blocked write on a full queue, reported length.
- Ioctl: `TCFLSH_`, `FIONREAD_`, `TCSETSF_` flush, `TIOCSCTTY_` in all its cases, `TIOCGPGRP_`/`TIOCSPGRP_` on a real terminal, `TIOCGPTN_`, `TIOCSPTLCK_`, `TIOCPKT_`, hung-up results.
- Pty: lowest-number allocation and reuse, `_ENOSPC`, locked and unallocated `pscalPtyOpenSlave` errors, reservation visibility, `Get`/`SetSlaveInfo`, `pscalPtyIsMaster`/`IsSlave`, host nodes, `pscalPtyOpenFake`.
- Close: master hang-up on last slave close, slave hang-up on master close, hang-up results (`pscalPtyOpenSlave` after master gone), `pscalTtyDropSession`, `pscalTtyClearControlling`, claim on open, `pscalTtyOpenControlling` errors, `pscalTtySessionPtyNum`.
- Concurrency: cancellation of a read or write blocked **in a terminal**, both queues full at once.
- `tty_set_winsize` signal target selection (`R` delivers its signal by `pthread_kill` itself and does not check the layer's).
- `pscalCompatErrno` mapping.

Recommendation: a `test_tty_contract.c` driving `ops` and `tty_input` directly, with no session, would cover most of this and can be written from this document before the replacement exists, then run against the old code to check this specification.

## 7. What could not be determined

**1. The usage census is incomplete.** No shell command could run: the Bash tool refused every call because this agent's working directory resolved to the shared checkout rather than the worktree, and a search agent spawned for the job hit the same refusal. So 1.6 records what was seen, and 80,000 lines of callers were not read: `shell_execution.inc`, `shell_builtins.inc`, `shell_command_utils.inc`, `shell_runtime_state.inc`, `builtin.c`, `smallclue/src/core.c`, and the bodies of `PSCALRuntime.mm`, `openssh_app.c` and `micro_app.c`. **They may use names not listed here.** To fill it in, from the worktree root:

```
grep -rnwE 'tty_input|tty_get|tty_alloc|tty_open|tty_release|tty_set_winsize|tty_hangup|tty_drivers|ttys_lock|pscal_tty_fd_ops|pty_master|pty_slave|pscal_console_driver|pscal_fd_create|pscal_fd_retain|pscal_fd_close|pscalPollWakeFd|pscalPollDrain|pscal_fd_poll_wakeup|pscalCompatErrno|pscalHostOpenRaw|DEFINE_TTY_DRIVER|TTY_BUF_SIZE|container_of|zero_init|ERR_PTR|PTR_ERR|IS_ERR|lock_t|lock_init|lock_try|LOCK_INITIALIZER|cond_t|cond_init|cond_destroy|wait_for|notify|list_init|list_add|list_remove|list_for_each_entry|sqword_t|qword_t|dword_t|sdword_t|word_t|byte_t|pid_t_|uid_t_|gid_t_|mode_t_|off_t_|sigset_t_' components src ios Tests --include='*.c' --include='*.h' --include='*.inc' --include='*.m' --include='*.mm' --exclude-dir=tty
grep -rnE 'pscalTty[A-Z]|pscalPty[A-Z]|\b_E[A-Z]+\b|\bPOLL_(READ|WRITE|PRI|ERR|HUP|NVAL)\b|\bSIG[A-Z]+_\b|\b(V[A-Z0-9]+|ISIG|ICANON|ECHO[A-Z]*|NOFLSH|IEXTEN|INLCR|IGNCR|ICRNL|IXON|OPOST|ONLCR|OCRNL|ONOCR|ONLRET|TC[A-Z]+|TIOC[A-Z]+|FIONREAD)_\b|struct (tty|tty_driver|termios_|winsize_|pscal_fd)\b|->tty\b' components src ios Tests --include='*.c' --include='*.h' --include='*.inc' --include='*.m' --include='*.mm' --exclude-dir=tty
```

These commands have not been run, for the reason above. A name such as `lock` or `notify` is too common to grep alone; restrict any such hit to files from section 1.1. Also check whether `components/aether/external/pscal-core` holds its own copy of this directory; the vendored copy was not examined.

**2. Whether `pscalPtyOpenFake`, the driver types and `tty_alloc` have callers.** None was seen. The census settles it.

**3. How the session reader thread interacts with the background check.** It has no vproc, so the hooks resolve its identity to the session shell's pid, group and session. If the terminal's `fg_group` differs from the shell's group, then by the rules in 2.13 each of its reads gets `_EINTR` and sends `SIGTTIN` to the shell's group, and the reader retries at once with no back-off. From reading alone it could not be established how often this occurs in practice: `vprocSetForegroundPgid` hands the terminal update to the kernel thread, whose session context appears to be the default session, so `fg_group` may not follow it, while `tcsetpgrp` on a terminal slot updates it directly. The existing tests pass, but they do not show which case they exercise. **Preserve 2.13 as specified, and test this on the old code before relying on it.** The coordinator may want this examined on its own, as it could be an existing busy loop.

**4. How the host test suites build and link** (`pscal_tty_host.c`'s weak symbols under `VPROC_ENABLE_STUBS_FOR_TESTS`). No build file was found at `Tests/ios_vproc/CMakeLists.txt`.

**5. Which modes the shell really sets for commands and the prompt.** Section 3.2 takes this from the tests' own description and the notes in `ios-applet-vproc-rules.md`, not from `shell_*.inc`.

**6. Whether the header forwarders under `ios/tty/` live in the replaced directory.** Files under `ios/tty/` were not listed. If they forward to `runtime/vproc/tty/`, then renaming the headers means changing them too.

## 8. Linux is the reference

Added 2026-11-04. The owner's design rule, in their words: "In terms of how things should work, exsh should iOS/iPadOS PSCAL should always look like Posix/Linux from an API perspective. The VM is really the kernel in that version of PSCAL."

### 8.1 What this means for the layer

**The goal.** A program that uses termios, `ioctl`, the `tc*` calls, `setsid`, `setpgid`, `kill`, `read`, `write` or `poll` on a terminal sees what it would see on Linux. A difference that exists only because everything runs in one process is a bug, even where sections 2 to 5 describe it as a requirement. A release may ship with one, as a named gap in its notes. It can't be the design.

**The kernel.** The VM, vproc and this layer together are the kernel. The host is hardware: nothing a program does on a terminal may reach the host's signals, process groups or terminals. The terminal page is the terminal hardware at the master end: it supplies key bytes and a window size, and knows nothing of termios or signals. The semantics belong here and in vproc, not in the shell, an applet or a tool. A tool must never be special-cased by its name.

**Sources you may use.**

- POSIX.1-2024, Base Definitions chapter 11, General Terminal Interface.
- The Linux man-pages: `termios(3)`, `ioctl_tty(2)` (or the `TCSETS(2const)` family it was split into), `pty(7)`, `pts(4)`, `credentials(7)`, `setsid(2)`, `setpgid(2)`, `tcgetpgrp(3)`, `tcgetsid(3)`, `signal(7)`, `stty(1)`.
- What a real Linux machine does when you run a program on it. Black-box observation decides anything the documents leave open.

**Do not read the Linux kernel's sources, or any code derived from them.** They are GPL, and this is a clean-room replacement written to remove GPL code. The rule that keeps you from the old layer and iSH keeps you from `n_tty.c` too. Darwin is not a reference: where Linux and Darwin differ, Linux wins, and where Linux and POSIX differ, Linux wins.

### 8.2 What must change

"Done" means the differential test in 8.4 agrees with Linux on that item. The stage column is the order in 8.3. The rows state what the spec's author understands Linux to do; if the differential test shows otherwise, Linux is right and the row is wrong.

**Termios**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L1 | A new terminal's `cflags` hold `B38400 \| CS8 \| CREAD`, on both sides. `stty -a` on a fresh pty prints what Linux prints | 2.2 | A |
| L2 | Translation (`INLCR`, `IGNCR`, `ICRNL`) and echo depend on their flags, not on `ICANON`. Only line editing is limited to line mode. So a program that clears `ICANON` and leaves `ECHO` or `ICRNL` set gets echo and translation, as on Linux. A master's modes are zero, so it stays raw | 2.4, section 5 | B: callers first |
| L3 | `VWERASE`, `VREPRINT`, `VEOL2` and `VLNEXT` act when `IEXTEN` is set. `VDISCARD` and `VSWTC` stay stored only, because `termios(3)` says Linux doesn't implement them | section 5 | A |
| L4 | `IEXTEN` gates L3 | section 5 | A |
| L5 | Echo: `ECHONL`, `ECHOPRT`, `ECHOKE` against plain `ECHOK` (the kill key, then NL), `ECHOE` off (the erase key shows as itself), erasing across a tab, and `IUTF8`, where erase removes a whole character. Echo goes through output processing, so NL shows as CR NL only with `OPOST` and `ONLCR`, and `VEOL` shows as itself | 2.6 | A |
| L6 | Flow control: `IXON`, `IXANY`, `IXOFF`, `VSTART`, `VSTOP`, `TCXONC`. The keys are consumed, not data. While stopped, writers wait (or `EAGAIN`) and poll doesn't report writable. **`IXON` is on by default on Linux, so Ctrl-S will freeze output for people, and the owner should hear that before it lands** | section 5 | B |
| L7 | The other `iflags` and `oflags` bits that Linux honours on a pty, tab expansion (`TAB3`) among them. `ISTRIP` and `IUCLC` included. Delays and parity need no action on a pty | section 5 | A |
| L8 | `VMIN` 0 with `VTIME` above 0 is a timed read. `VMIN` and `VTIME` both above 0 keep the inter-byte timer 2.7 already describes | 2.7 | A |
| L9 | A signal key: one signal per key in the order typed, not one per distinct signal in ascending order. It's echoed per the flags, and input and pending output are flushed unless `NOFLSH`. With `ISIG` clear those bytes are ordinary data in every case | 2.3 item 5, 2.5 | C, with L20 |
| L10 | A signal interrupts a blocked terminal read, write or poll. A handler without `SA_RESTART`: `EINTR`. With it: the call restarts. A stop stops the task in the call, and `SIGCONT` resumes it. A fatal signal ends it. The cancellation rules of 3.5 still hold for how a task dies | 2.7, 3.1 | C |
| L11 | In line mode `FIONREAD` counts what a read could return, not unfinished text or end-of-file marks | 2.9 | A |
| L12 | A non-blocking write returns the count of input bytes actually taken, or `EAGAIN` if none, and poll reports writable only with room. Review callers that don't loop on short writes | 2.8, 2.11, section 5, B25 | B |
| L13 | Packet mode reports its events (`TIOCPKT_FLUSHREAD` and so on) with `POLLPRI` | 2.7, 2.11 | A |
| L14 | Errors reach the caller as their real `errno`. `pscalCompatErrno` must stop turning `ENOENT`, `ESRCH`, `EMFILE`, `EEXIST` and others into `EIO` | section 5 | A |

**Job control and foreground groups**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L15 | Background read on the controlling terminal: `SIGTTIN` to the caller's group, and the read restarts when it's continued. If `SIGTTIN` is ignored or blocked by the caller, or the group is orphaned: `EIO` | 2.13 | A, with a vproc hook |
| L16 | Background write with `TOSTOP` set: `SIGTTOU` to the group, unless ignored or blocked, when the write proceeds. Orphaned group: `EIO`. Without `TOSTOP` it proceeds | 2.8, 2.13 | A, with a vproc hook |
| L17 | From a background group, changing the terminal (`TCSETS*`, `TCFLSH`, `TCXONC`, `TCSBRK`, `TIOCSPGRP`): `SIGTTOU` whatever `TOSTOP` says, with the same exceptions. This is why a shell blocks `SIGTTOU` around `tcsetpgrp`, so check that exsh does | 2.9, 2.12 | B: callers first |
| L18 | `TIOCSPGRP`: `EINVAL` for a negative group, `EPERM` for a group not in the caller's session, `ENOTTY` if it isn't the controlling terminal. `TIOCGPGRP` on the controlling terminal succeeds with no foreground group. Add `TIOCGSID`, `TIOCNOTTY`, `TIOCEXCL`, `TIOCNXCL`, `TIOCGEXCL`, `TIOCOUTQ`, `TCSBRK` and `TCSBRKP`. `TIOCSTI` as a default Linux install allows it | 2.9, 2.12, section 5 | A |
| L19 | **A master never becomes a controlling terminal** on open, with or without `O_NOCTTY`. `TIOCSCTTY` with force, taking a terminal from another session, also clears that session's claim | 2.12, 2.14, section 5 | A |

**The session's queue**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L20 | **There is no reader thread and no queue beside the terminal.** A read reaches the line discipline. A command runs with `ISIG` set, so Ctrl-C and Ctrl-Z act through the line discipline on the foreground group, and `stty -isig` or a remapped `VINTR` work. `ssh` gets byte 3 because it cleared `ISIG`, never because of its name. `^C` leaves the cursor where it is, and the shell moves to a new line when its child dies of the signal, as bash does. A pipeline ends because `SIGINT` ended its stages, and the shell sees status 130 from `wait` | 3.2, 2.3 item 5, B4, B7, B8, B14, B18, B23, `pscalTtySetSessionReader`, `pscalTtyTakeEofKey`, `pscalTtyCheckBackgroundRead`, `vprocTakeTerminalInterrupted`, `PSCALI_DISABLE_SOFT_SIGNALING` | C, last |

**Hang-up**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L21 | Master's last close: the slave hangs up, the session leader gets `SIGHUP` then `SIGCONT`, and the foreground group gets `SIGHUP`. So closing a terminal ends its jobs by signal, and a job that ignores `SIGHUP` lives on with reads giving 0 and writes `EIO` | 2.15, section 5 | C |
| L22 | Session leader's exit: `SIGHUP` to the foreground group, and the session loses its terminal. `TIOCNOTTY` from a leader: `SIGHUP` then `SIGCONT` to the foreground group, and the same | 2.12, 2.15 | C |
| L23 | A group that becomes orphaned with a stopped member: `SIGHUP` then `SIGCONT` to it. This is vproc's process-exit path, not this layer | new | C |
| L24 | **Output written before a slave's last close reaches the master first.** A master read returns what's queued and then `EIO`, not 0, so the session's output thread must treat `EIO` as the end. Reopening the slave clears the master's hung-up state | 2.7, 2.15, section 5, 3.2 | B |

**Window size**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L25 | `SIGWINCH` goes to the foreground group, and only when the size actually changed. With no foreground group, no signal: a program reads the size when it starts. No fallback to the session id and no adopting a group from vproc | 2.9, B16 | A: check `test_resize_harness` and whatever relies on a repeat signal |
| L26 | A resize through either side changes the slave's one size. `xpixel` and `ypixel` are stored and returned | 2.9, 3.2 | A |

**Permissions and neighbours**

| Id | Linux's behaviour | Replaces | Stage |
|---|---|---|---|
| L27 | `/dev/pts/N` permissions are enforced, with `grantpt` semantics. Waits for the app's uid model (the owner's root identity work), because uid checks belong to this same kernel layer | section 5 | later |
| L28 | Outside this layer, named so they aren't lost: `ttyname` on a slot, `/dev/fd`, and `fstat` calling every in-process descriptor a character device, which keeps `tail -f` on a pipe running for ever | section 5 | outside |

### 8.3 Order

**A: this layer alone.** Nothing outside needs changing, apart from the small vproc hooks L15 and L16 need, to ask whether a signal is ignored or blocked and whether a group is orphaned. L1, L3, L4, L5, L7, L8, L11, L13, L14, L15, L16, L18, L19, L25, L26.

**B: callers change first, in the same landing.** L2 needs a census of everything first-party that clears `ICANON`: the exsh prompt, the frontends, the smallclue applets, editors, and `ssh`. Each must clear what it means to clear, as it would have to on Linux. L6, L12, L17, L24.

**C: vproc delivers signals as a kernel would.** L10 first, because everything after it needs a blocked read to wake. Then L21, L22, L23. Then L9 and L20, which retire the session's queue. L20 is the largest item here and changes `vproc.c` and exsh. Other sessions are working in those paths, so check what's landed first.

Stages A and B can land before C. Until L20 is done, section 3.2 and the items of section 4 that it names stay in force, and the session's queue stays a named gap in release notes.

### 8.4 How it's checked

**A differential test, the way exsh is held to bash.** One C program that uses only POSIX and Linux calls, and prints what it observes:

1. Run it natively on a Linux machine, and record that output as the reference. A bench host can do this, and CI's Linux step can rerun it.
2. Run it on the iOS-flavoured build, under vproc, and compare.

Where an item can't be reached from one program, add a case to `Tests/ios_vproc/test_session_terminal.c` that records why. It needs one case at least for each row of 8.2, including:

- every error in L18;
- `SIGTTIN` and `SIGTTOU` with the signal default, ignored, blocked and from an orphaned group;
- a typed line, then Ctrl-C, then `read`, with `ISIG` set and clear;
- `VMIN` and `VTIME` in all four combinations;
- `TIOCSWINSZ` to the same size, a new size, and with no foreground group;
- last close from each side, with output still queued.

An existing test that encodes a replaced behaviour changes in the same commit as its item, and the commit says so. Run the suites that section 6 maps, the interactive harness on both flavours, `Tests/ios_host_statics.sh`, and the app's `workspace_test.py` and `app_smoke_test.py` before an item counts as done.

### 8.5 Where a real Linux machine corrected this document

From stage A's differential test, 2026-11-04. The layer follows Linux on all of these, and each overrides the section named:

- **1.3:** `ECHOKE` is bit 11, and bit 6 is `ECHONL`.
- **2.2, L1:** setting modes on a pty forces `CS8` and `CREAD` and clears `PARENB`.
- **2.3:** `IGNCR` doesn't discard a CR that `INLCR` produced.
- **2.3, 2.6:** bytes dropped from an over-long line are still echoed.
- **2.7:** end-of-file marks read in raw mode come back as byte 0. A zero-length read from the background still stops the caller. A change from raw to line mode releases what's queued.
- **2.8:** `ONLRET` keeps CR.
- **2.11:** with no `VTIME`, poll waits for `VMIN` bytes.
- **2.14:** a free pty number gives `ENOENT`.
- **L18:** `TIOCSTI` gives `EIO` for non-root on the reference machine, which has `dev.tty.legacy_tiocsti=0`. Kernels differ here by configuration, so this is the owner's call.

**Seen in the app, 2026-11-05, and not this layer's:** a shell `trap` doesn't fire on iOS for any signal, even for `kill -USR1 $$` in a script, on the old layer as well as this one. The plain build and bash both fire it. A peer session's branch `trap-delivery` covers this, held until after build 32. Until it lands, a `WINCH` trap can't show that a resize reached a shell script, so `workspace_test.py` reports that one as KNOWN. The differential test proves the terminal's part.

**Still limited by a later stage:** `VLNEXT` works in line mode only until L2. A leader's `TIOCNOTTY` sends no signals until L22. Packet mode's STOP and START wait for L6. Taking a terminal by force has no privilege check until the uid model (L27).
