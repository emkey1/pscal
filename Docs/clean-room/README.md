# Clean-room specifications

PSCAL moved from GPL-derived code to Apache 2.0 in November 2026. Two parts of the iOS and
iPadOS app were rewritten for that, each by an engineer who was given a specification and
never saw the code being replaced. These are those specifications, kept as the record of
what the new code was written from.

- [tty-spec.md](tty-spec.md): the terminal layer in
  `components/pscal-core/src/runtime/vproc/tty/`. Section 8 lists every known difference
  from a Linux terminal (L1 to L28) and the three stages in which they were removed.
- [term-web-spec.md](term-web-spec.md): the terminal page and its host in the app
  (`ios/Sources/App/HtermTerminalView.swift` and the page it loads).

Each was written by someone who read the old code and describes it from the outside: what
callers and programs can observe, not how it was done. The rule for the rewrite, and for
any later work on these parts: nobody who works on them reads the Linux kernel's sources
or the code that was replaced. Man pages, POSIX and black-box runs on a real system are
the references.

The specifications are frozen as written (dated in their text) and describe the state of
the tree then, including paths that have since moved. For what the terminal layer does
today, see [../pty_limitations.md](../pty_limitations.md).
