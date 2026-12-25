// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// posix_spawn, never fork: the VM's threads are running. This file is compiled without the
// vproc shim, so every call here is the Mac's own.

#import "PSCALHostShell.h"
#import "PSCALPlatform.h"

#include <errno.h>
#include <fcntl.h>
#include <pwd.h>
#include <signal.h>
#include <spawn.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <termios.h>
#include <unistd.h>

@implementation PSCALHostShell {
    int _master;
    dispatch_queue_t _queue; // Owns the master and what is not yet written to it.
    dispatch_source_t _reader;
    dispatch_source_t _writer;
    dispatch_source_t _exit;
    BOOL _writerRunning;
    BOOL _paused;
    NSMutableData *_unwritten;
}

static struct passwd *PSCALUser(struct passwd *entry, char *buffer, size_t size) {
    struct passwd *found = NULL;
    return getpwuid_r(getuid(), entry, buffer, size, &found) == 0 ? found : NULL;
}

+ (NSString *)loginShell {
    struct passwd entry;
    char buffer[4096];
    struct passwd *user = PSCALUser(&entry, buffer, sizeof buffer);
    return user && user->pw_shell && access(user->pw_shell, X_OK) == 0 ? @(user->pw_shell) : @"/bin/zsh";
}

+ (NSDictionary<NSString *, NSString *> *)loginEnvironment {
    NSMutableDictionary<NSString *, NSString *> *values = [@{
        @"HOME" : NSHomeDirectory(),
        @"SHELL" : self.loginShell,
        @"PATH" : @"/usr/bin:/bin:/usr/sbin:/sbin", /* A login shell adds to it from /etc. */
        @"TERM" : @"xterm-256color",
        @"COLORTERM" : @"truecolor",
        @"TERM_PROGRAM" : @"PSCAL",
    } mutableCopy];
    struct passwd entry;
    char buffer[4096];
    struct passwd *user = PSCALUser(&entry, buffer, sizeof buffer);
    if (user) {
        values[@"USER"] = values[@"LOGNAME"] = @(user->pw_name);
        values[@"HOME"] = @(user->pw_dir);
    }
    char temporary[PATH_MAX];
    if (confstr(_CS_DARWIN_USER_TEMP_DIR, temporary, sizeof temporary) > 0) {
        values[@"TMPDIR"] = @(temporary);
    }
    /* A language and region macOS has no locale for would be an error in every program. */
    NSLocale *locale = NSLocale.currentLocale;
    NSString *name = [NSString stringWithFormat:@"%@_%@.UTF-8", locale.languageCode, locale.countryCode];
    BOOL known = [NSFileManager.defaultManager fileExistsAtPath:[@"/usr/share/locale" stringByAppendingPathComponent:name]];
    values[@"LANG"] = known ? name : @"en_US.UTF-8";
    const char *agent = PSCALPlatformSshAgentSocket();
    if (agent) {
        values[@"SSH_AUTH_SOCK"] = @(agent);
    }
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    if (version) {
        values[@"TERM_PROGRAM_VERSION"] = version;
    }
#if DEBUG
    const char *home = getenv("PSCAL_MAC_SHELL_HOME"); /* A test's own, with no one's dotfiles in it. */
    if (home) {
        values[@"HOME"] = @(home);
    }
#endif
    return values;
}

static char **PSCALCStrings(NSArray<NSString *> *strings) {
    char **list = calloc(strings.count + 1, sizeof(char *));
    for (NSUInteger i = 0; list && i < strings.count; ++i) {
        list[i] = strdup(strings[i].UTF8String);
    }
    return list;
}

static void PSCALFreeCStrings(char **list) {
    for (char **item = list; item && *item; ++item) {
        free(*item);
    }
    free(list);
}

static int PSCALOpenTerminal(int columns, int rows, int *slaveOut) {
    int master = posix_openpt(O_RDWR | O_NOCTTY);
    if (master < 0) {
        return -1;
    }
    char name[128];
    struct winsize window = {.ws_row = (unsigned short)rows, .ws_col = (unsigned short)columns};
    if (fcntl(master, F_SETFD, FD_CLOEXEC) != 0 || grantpt(master) != 0 || unlockpt(master) != 0 ||
        ptsname_r(master, name, sizeof name) != 0) {
        int reason = errno;
        close(master);
        errno = reason;
        return -1;
    }
    int slave = open(name, O_RDWR | O_NOCTTY | O_CLOEXEC);
    if (slave < 0) {
        int reason = errno;
        close(master);
        errno = reason;
        return -1;
    }
    struct termios modes;
    if (tcgetattr(slave, &modes) == 0) {
        modes.c_iflag |= IUTF8;
        tcsetattr(slave, TCSANOW, &modes);
    }
    ioctl(slave, TIOCSWINSZ, &window);
    fcntl(master, F_SETFL, fcntl(master, F_GETFL) | O_NONBLOCK);
    *slaveOut = slave;
    return master;
}

- (nullable instancetype)initWithArguments:(NSArray<NSString *> *)arguments
                               environment:(NSDictionary<NSString *, NSString *> *)environment
                                 directory:(NSString *)directory
                                   columns:(int)columns
                                      rows:(int)rows
                                    output:(void (^)(NSData *))output
                                     ended:(void (^)(int))ended {
    self = [super init];
    if (!self || arguments.count == 0) {
        errno = EINVAL;
        return nil;
    }
    int slave = -1;
    _master = PSCALOpenTerminal(columns, rows, &slave);
    if (_master < 0) {
        return nil;
    }

    posix_spawn_file_actions_t actions;
    posix_spawnattr_t attributes;
    posix_spawn_file_actions_init(&actions);
    posix_spawnattr_init(&attributes);
    /* The descriptor itself, not another opening of the terminal: then closing ours here is
     * never the terminal's last close, which waits with the terminal locked for a reader. */
    for (int fd = STDIN_FILENO; fd <= STDERR_FILENO; ++fd) {
        posix_spawn_file_actions_adddup2(&actions, slave, fd);
    }
    posix_spawn_file_actions_addchdir_np(&actions, directory.fileSystemRepresentation);
    /* None of what the runtime does with signals or descriptors reaches the program. */
    sigset_t none, all;
    sigemptyset(&none);
    sigfillset(&all);
    posix_spawnattr_setsigmask(&attributes, &none);
    posix_spawnattr_setsigdefault(&attributes, &all);
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK |
                                              POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_CLOEXEC_DEFAULT);

    NSMutableArray<NSString *> *pairs = [NSMutableArray array];
    [environment enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", key, value]];
    }];
    /* The launcher, the program, its argv. A login shell's name begins with a dash. */
    NSMutableArray<NSString *> *words = [arguments mutableCopy];
    if (words.count > 1 && [words[1] isEqualToString:@"-l"]) {
        words[0] = [@"-" stringByAppendingString:words[0].lastPathComponent];
        [words removeObjectAtIndex:1];
    }
    NSString *launcher = [[NSBundle mainBundle] pathForAuxiliaryExecutable:@"pscal-host-shell"];
    [words insertObjects:@[ launcher ?: @"pscal-host-shell", arguments[0] ]
               atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)]];
    char **argv = PSCALCStrings(words);
    char **envp = PSCALCStrings(pairs);
    pid_t pid = 0;
    int reason = posix_spawn(&pid, words[0].fileSystemRepresentation, &actions, &attributes, argv, envp);
    PSCALFreeCStrings(argv);
    PSCALFreeCStrings(envp);
    posix_spawn_file_actions_destroy(&actions);
    posix_spawnattr_destroy(&attributes);
    close(slave);
    if (reason != 0) {
        close(_master);
        errno = reason;
        return nil;
    }
    _pid = pid;
    [self startWithOutput:output ended:ended];
    return self;
}

- (void)startWithOutput:(void (^)(NSData *))output ended:(void (^)(int))ended {
    int master = _master;
    pid_t pid = _pid;
    _unwritten = [NSMutableData data];
    _queue = dispatch_queue_create("com.pscal.hostshell", DISPATCH_QUEUE_SERIAL);

    _reader = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)master, 0, _queue);
    dispatch_source_t reader = _reader;
    /* One buffer at a time, though there may be more: the source fires again. A terminal hands over
     * little at a read, and a program that writes as fast as it is read would keep this here for
     * ever, with a Ctrl-C and the page's request to wait behind it on this queue. */
    void (^drain)(void) = ^{
        char buffer[65536];
        size_t held = 0;
        BOOL gone = NO;
        while (held < sizeof buffer) {
            ssize_t count = read(master, buffer + held, sizeof buffer - held);
            if (count > 0) {
                held += (size_t)count;
            } else if (count == 0 || errno != EINTR) {
                gone = count == 0 || errno != EAGAIN; /* Nothing has the terminal open. */
                break;
            }
        }
        if (held > 0) {
            output([NSData dataWithBytes:buffer length:held]);
        }
        if (gone) {
            dispatch_source_cancel(reader);
        }
    };
    dispatch_source_set_event_handler(_reader, drain);

    _writer = dispatch_source_create(DISPATCH_SOURCE_TYPE_WRITE, (uintptr_t)master, 0, _queue);
    __weak PSCALHostShell *weakSelf = self;
    dispatch_source_set_event_handler(_writer, ^{ [weakSelf flush]; });

    /* The descriptor closes only once no source watches it. */
    dispatch_group_t watching = dispatch_group_create();
    for (dispatch_source_t source in @[ _reader, _writer ]) {
        dispatch_group_enter(watching);
        dispatch_source_set_cancel_handler(source, ^{ dispatch_group_leave(watching); });
    }
    dispatch_group_notify(watching, _queue, ^{ close(master); });

    /* By pid, not by SIGCHLD or wait-for-any, which others in this process may use. */
    _exit = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)pid, DISPATCH_PROC_EXIT, _queue);
    dispatch_source_t exitSource = _exit;
    __block BOOL reaped = NO;
    void (^reap)(void) = ^{
        int status = 0;
        if (reaped || waitpid(pid, &status, WNOHANG) != pid) {
            return;
        }
        reaped = YES;
        /* After close the descriptor is gone, and its number may be another file's by now. */
        if (!dispatch_source_testcancel(reader)) {
            drain();
        }
        dispatch_source_cancel(exitSource);
        int code = WIFSIGNALED(status) ? 128 + WTERMSIG(status) : WEXITSTATUS(status);
        dispatch_async(dispatch_get_main_queue(), ^{ ended(code); });
    };
    dispatch_source_set_event_handler(_exit, reap);
    dispatch_resume(_reader);
    dispatch_resume(_exit);
    dispatch_async(_queue, reap); /* It may have ended before the source was there. */
}

/* On the queue. */
- (void)flush {
    while (_unwritten.length > 0) {
        ssize_t count = write(_master, _unwritten.bytes, _unwritten.length);
        if (count > 0) {
            [_unwritten replaceBytesInRange:NSMakeRange(0, (NSUInteger)count) withBytes:NULL length:0];
        } else if (count < 0 && errno == EINTR) {
            continue;
        } else if (count < 0 && errno == EAGAIN) {
            break;
        } else {
            _unwritten.length = 0;
        }
    }
    BOOL wanted = _unwritten.length > 0;
    if (wanted != _writerRunning) {
        _writerRunning = wanted;
        wanted ? dispatch_resume(_writer) : dispatch_suspend(_writer);
    }
}

- (void)write:(NSData *)data {
    dispatch_async(_queue, ^{
        if (dispatch_source_testcancel(self->_reader)) {
            return;
        }
        [self->_unwritten appendData:data];
        [self flush];
    });
}

- (void)setColumns:(int)columns rows:(int)rows {
    dispatch_async(_queue, ^{
        if (!dispatch_source_testcancel(self->_reader)) {
            struct winsize window = {.ws_row = (unsigned short)rows, .ws_col = (unsigned short)columns};
            ioctl(self->_master, TIOCSWINSZ, &window);
        }
    });
}

- (void)setPaused:(BOOL)paused {
    dispatch_async(_queue, ^{
        if (paused != self->_paused && !dispatch_source_testcancel(self->_reader)) {
            self->_paused = paused;
            paused ? dispatch_suspend(self->_reader) : dispatch_resume(self->_reader);
        } else if (self->_paused) {
            [self finishReader];
        }
    });
}

/* On the queue. A suspended source never finishes its cancel. */
- (void)finishReader {
    if (_paused && dispatch_source_testcancel(_reader)) {
        _paused = NO;
        dispatch_resume(_reader);
    }
}

- (void)close {
    dispatch_source_cancel(_reader);
    dispatch_async(_queue, ^{
        [self finishReader];
        dispatch_source_cancel(self->_writer);
        if (!self->_writerRunning) {
            self->_writerRunning = YES;
            dispatch_resume(self->_writer);
        }
    });
}

- (void)dealloc {
    if (!_reader) {
        return; /* It never started. */
    }
    dispatch_source_cancel(_reader);
    dispatch_source_cancel(_writer);
    if (_paused) {
        dispatch_resume(_reader);
    }
    if (!_writerRunning) {
        dispatch_resume(_writer);
    }
}

@end
