# The terminal layer on iOS and iPadOS

An iOS app cannot fork, exec or open a host pty, so every tab's terminal is PSCAL's own:
the code in `components/pscal-core/src/runtime/vproc/tty/`, used through the vproc shims
(`components/pscal-core/src/runtime/vproc/`). Its target is Linux: a program on it should see
what it would see on a Linux pty, and a difference is a bug. This page replaces an older one
that described the first, pipe-based terminal and listed job control, `tcsetattr` and most
ioctls as missing. None of that is true any more.

## What it does
- **Devices.** `/dev/ptmx`, `/dev/pts/N`, `/dev/tty` and `/dev/console`, with a controlling
  terminal per session (`TIOCSCTTY`, `TIOCNOTTY`).
- **termios.** `tcgetattr` and `tcsetattr` in all three modes (`TCSETS`, `TCSETSW`, `TCSETSF`):
  canonical input with editing and echo, raw input with `VMIN` and `VTIME`, input and output
  mapping, `tcflush`, `tcflow`, `tcsendbreak` and `tcdrain`. `VTIME` counts elapsed time, not
  the wall clock.
- **Job control.** `tcsetpgrp`, `tcgetpgrp` and `tcgetsid`; `SIGINT`, `SIGQUIT` and `SIGTSTP`
  from the keyboard to the foreground group; `SIGTTIN` and `SIGTTOU` for a background group;
  `SIGHUP` and `SIGCONT` when the terminal goes away.
- **Flow control.** Ctrl-S stops output and Ctrl-Q starts it again when `IXON` is set, and a
  writer waits when the other side is full.
- **Window size.** `TIOCGWINSZ` and `TIOCSWINSZ`, with `SIGWINCH` to the foreground group. The
  app sends the size the view really has, however small.
- **Other ioctls.** `TIOCSTI`, `TIOCOUTQ`, `TIOCEXCL`, `TIOCNXCL`, `TIOCGEXCL`, `TIOCPKT`,
  `TIOCGPKT`, `TIOCGPTN`, `TIOCSPTLCK` and `TIOCGPTPEER`.

## What still differs
- Signals reach a tool when it next enters one of the shims (a read, a write, a wait),
  because nothing can interrupt a thread from outside. A loop that makes no such call is not
  stopped by Ctrl-C until it does. A program in one of PSCAL's languages is, because the VM
  looks for a signal between instructions.
- A "process" is a thread with a vproc, so what one program does to state the shims don't
  own (a libc global, say) can be seen by another.
- Each release's notes list the differences known at that release under "Differs from Linux
  on iOS" and "Known Issues".

## Where to look
- [vproc_pty_overview.md](vproc_pty_overview.md): how sessions, vprocs and the terminal fit
  together.
- `Tests/ios_vproc/`: the host tests for this layer, including a differential test that runs
  the same program on a real Linux pty.
