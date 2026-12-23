#include "PSCALBuildConfig.h"
#include "PSCALPlatform.h"
#include "PSCALRuntime.h"

#include <AppKit/AppKit.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

// The Mac app's half of the bridge. PSCALPlatformUIKit.mm is the iOS app's.

extern char **environ;

/// Where the user's ssh keys are held, as launchd told the app. The VM's shells don't get it.
static char *sshAgentSocket;

extern "C" const char *PSCALPlatformSshAgentSocket(void) { return sshAgentSocket; }

/// The app's shells start with the app's environment. On iOS that is a handful of variables; on a
/// Mac it is all that whatever opened the app had, a terminal's tokens and tool paths included. So
/// it's cut down to what iOS gives, and what is only ever set on purpose for this app or to debug
/// it. Before main, while nothing else can be reading it. The sandbox names the app's home in
/// CFFIXED_USER_HOME: without it Foundation goes to the user's own, where nothing may be written.
__attribute__((constructor)) static void PSCALKeepOnlyOwnEnvironment(void) {
    static const char *const names[] = {"HOME", "CFFIXED_USER_HOME", "TMPDIR", "USER", "LOGNAME", "TZ"};
    static const char *const prefixes[] = {"PSCAL", "EXSH_", "APP_SANDBOX", "__CF", "XPC_", "DYLD_", "Malloc", "OBJC_", "NS",
                                           "ASAN_", "TSAN_", "UBSAN_", "MTL_"};
    const char *agent = getenv("SSH_AUTH_SOCK");
    sshAgentSocket = agent ? strdup(agent) : NULL;
    size_t kept = 0;
    for (size_t i = 0; environ && environ[i]; i++) {
        const char *entry = environ[i];
        size_t length = strcspn(entry, "=");
        bool keep = false;
        for (const char *name : names) {
            keep = keep || (strlen(name) == length && strncmp(entry, name, length) == 0);
        }
        for (const char *prefix : prefixes) {
            keep = keep || strncmp(entry, prefix, strlen(prefix)) == 0;
        }
        if (keep) {
            environ[kept++] = environ[i];
        }
    }
    if (environ) {
        environ[kept] = NULL;
    }
    setenv("PATH", "/usr/bin:/bin", 1);
    setenv("SHELL", "/bin/sh", 1);
}

extern "C" const char *PSCALPlatformContainerRoot(void) {
    static const char *root = [] {
        // A test's own folder, so that it leaves the user's alone.
        const char *given = getenv("PSCAL_MAC_FOLDER");
        char resolved[PATH_MAX];
        NSString *own = nil;
        if (given && given[0] == '/' && realpath(given, resolved) &&
            ![@(resolved) isEqualToString:NSHomeDirectory().stringByResolvingSymlinksInPath]) {
            own = @(resolved);
        } else if (getenv("APP_SANDBOX_CONTAINER_ID")) {
            // The sandbox gives the app a home folder of its own, laid out like the iOS container.
            return strdup([NSHomeDirectory() stringByStandardizingPath].fileSystemRepresentation);
        } else {
            // Without it NSHomeDirectory is the user's. The runtime empties Documents/tmp at launch
            // and installs into Documents, so it must never be given that.
            NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                                    NSUserDomainMask, YES).firstObject;
            own = [support stringByAppendingPathComponent:@"PSCAL"];
        }
        NSError *error = nil;
        if (own.length == 0 ||
            ![NSFileManager.defaultManager createDirectoryAtPath:[own stringByAppendingPathComponent:@"Documents"]
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:&error]) {
            NSLog(@"PSCAL: cannot create the app's folder %@: %@", own, error);
            abort();
        }
        return strdup(own.fileSystemRepresentation);
    }();
    return root;
}

extern "C" void PSCALPlatformDefaultWindowSize(int *columns, int *rows) {
    *columns = 80;
    *rows = 24;
}

extern "C" int pscalPlatformClipboardSet(const char *utf8, size_t len) {
    if (!utf8) return -1;
    NSString *str = [[NSString alloc] initWithBytes:utf8 length:len encoding:NSUTF8StringEncoding];
    if (!str) return -1;
    NSPasteboard *board = NSPasteboard.generalPasteboard;
    [board clearContents];
    return [board setString:str forType:NSPasteboardTypeString] ? 0 : -1;
}

extern "C" char *pscalPlatformClipboardGet(size_t *out_len) {
    NSString *str = [NSPasteboard.generalPasteboard stringForType:NSPasteboardTypeString];
    if (!str) return NULL;
    NSData *data = [str dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) return NULL;
    size_t len = (size_t)data.length;
    char *buf = (char *)malloc(len + 1);
    if (!buf) return NULL;
    memcpy(buf, data.bytes, len);
    buf[len] = '\0';
    if (out_len) *out_len = len;
    return buf;
}

// An SDL program's window is an ordinary window here, beside the terminal's. "Promoting" it is
// bringing it forward once, and nothing has to be hidden to give the terminal the keyboard.

static void PSCALMacOnMain(dispatch_block_t block) {
    if (pthread_main_np() != 0) {
        block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), block);
    }
}

static BOOL PSCALMacIsSDLWindow(NSWindow *window) {
    return [NSStringFromClass(window.class) hasPrefix:@"SDL"];
}

static NSWindow *PSCALMacFindWindow(BOOL sdl) {
    for (NSWindow *window in NSApp.orderedWindows) {
        if (PSCALMacIsSDLWindow(window) == sdl && window.isVisible && window.canBecomeKeyWindow) {
            return window;
        }
    }
    return nil;
}

extern "C" void pscalIOSPromoteSDLWindow(void) {
    PSCALMacOnMain(^{
        [PSCALMacFindWindow(YES) makeKeyAndOrderFront:nil];
    });
}

extern "C" void pscalIOSRestoreTerminalWindowKey(void) {
    PSCALMacOnMain(^{
        [PSCALMacFindWindow(NO) makeKeyAndOrderFront:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:@"terminalInputFocusRequested" object:nil];
    });
}

extern "C" int pscalIOSSDLModeActive(void) {
    __block int active = 0;
    PSCALMacOnMain(^{
        active = PSCALMacFindWindow(YES).isKeyWindow ? 1 : 0;
    });
    return active;
}

// SDL hides a window before it closes it, so whether it was in front is asked before either. If the
// user has turned to another window, that one keeps its place.
extern "C" void pscalMacSdlWillClose(void) {
    PSCALMacOnMain(^{
        for (NSWindow *window in NSApp.orderedWindows) {
            if (!window.isVisible) {
                continue;
            }
            if (PSCALMacIsSDLWindow(window)) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [NSNotificationCenter.defaultCenter postNotificationName:@"PSCALProgramWindowClosed" object:nil];
                });
            }
            return;
        }
    });
}

// SDL's Cocoa backend turns a key event into an SDL event only when its own pump takes it off the
// application's queue, unless NSApp is SDL's class. Here AppKit's loop takes most of them. Those
// for an SDL window are kept, and go back on the queue as SDL is about to look at it.

static NSMutableArray<NSEvent *> *sKeptSDLKeys;
static BOOL sSDLPumping;

static void PSCALMacWatchSDLKeys(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        sKeptSDLKeys = [NSMutableArray array];
        NSEventMask keys = NSEventMaskKeyDown | NSEventMaskKeyUp | NSEventMaskFlagsChanged;
        [NSEvent addLocalMonitorForEventsMatchingMask:keys handler:^NSEvent *(NSEvent *event) {
            if (sSDLPumping || !PSCALMacIsSDLWindow(event.window) ||
                (event.modifierFlags & NSEventModifierFlagCommand)) {
                return event;
            }
            if (sKeptSDLKeys.count < 256) {
                [sKeptSDLKeys addObject:event];
            }
            return nil;
        }];
    });
}

extern "C" void pscalMacSdlWillPump(void) {
    PSCALMacWatchSDLKeys();
    sSDLPumping = YES;
    for (NSEvent *event in sKeptSDLKeys.reverseObjectEnumerator) {
        [NSApp postEvent:event atStart:YES];
    }
    [sKeptSDLKeys removeAllObjects];
}

extern "C" void pscalMacSdlDidPump(void) {
    sSDLPumping = NO;
}
