// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// pscal-host-shell PROGRAM NAME [ARGUMENT...]
//
// Makes the terminal on its standard input the controlling one, and becomes PROGRAM with NAME as
// its argv[0]. posix_spawn has nothing for this, and opening the terminal in its file actions does
// it for some programs only (/bin/sh yes, /bin/zsh no, on macOS 27). Without it a shell gets no
// Ctrl-C, no Ctrl-Z, no SIGWINCH and no hangup. PSCALHostShell.m starts it in a session of its own.

#include <errno.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 3) {
        return 2;
    }
    if (ioctl(STDIN_FILENO, TIOCSCTTY, 0) != 0) {
        fprintf(stderr, "no controlling terminal: %s\r\n", strerror(errno));
    }
    execv(argv[1], argv + 2);
    fprintf(stderr, "%s: %s\r\n", argv[1], strerror(errno));
    return errno == ENOENT ? 127 : 126;
}
