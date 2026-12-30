#pragma once

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef void (*PSCALRuntimeOutputHandler)(const char *utf8, size_t length, void *context);
typedef void (*PSCALRuntimeExitHandler)(int status, void *context);
typedef void (*PSCALRuntimeSessionOutputHandler)(uint64_t session_id,
                                                 const char *utf8,
                                                 size_t length,
                                                 void *context);
typedef void (*PSCALLocationReaderObserver)(int readers, void *context);

typedef struct PSCALRuntimeContext PSCALRuntimeContext;
typedef struct VProcSessionStdio VProcSessionStdio;

/// Creates a runtime context that can host an independent shell session.
PSCALRuntimeContext *PSCALRuntimeCreateRuntimeContext(void);
/// Destroys a runtime context after shutdown; no-op if the context is active.
void PSCALRuntimeDestroyRuntimeContext(PSCALRuntimeContext *ctx);
/// Sets the runtime context for the current thread (NULL restores the shared context).
void PSCALRuntimeSetCurrentRuntimeContext(PSCALRuntimeContext *ctx);
/// Returns the runtime context for the current thread (shared context if unset).
PSCALRuntimeContext *PSCALRuntimeGetCurrentRuntimeContext(void);
/// Returns the active session id for the current runtime context (0 if none).
uint64_t PSCALRuntimeCurrentSessionId(void);
/// Returns the active session id from the calling thread's vproc stdio (0 if none).
uint64_t PSCALRuntimeCurrentThreadSessionId(void);
/// Returns the runtime context currently associated with a session id (or NULL).
PSCALRuntimeContext *PSCALRuntimeGetRuntimeContextForSession(uint64_t session_id);
/// Returns the VProc session stdio stored in the current runtime context.
VProcSessionStdio *PSCALRuntimeGetCurrentRuntimeStdio(void);
/// Sets the VProc session stdio for the current runtime context.
void PSCALRuntimeSetCurrentRuntimeStdio(VProcSessionStdio *stdio_ctx);
/// Returns a unique session id for PTY-backed sessions.
uint64_t PSCALRuntimeNextSessionId(void);
/// Associates the current runtime context with the session id.
void PSCALRuntimeRegisterSessionContext(uint64_t session_id);
/// Removes any runtime context association for the session id.
void PSCALRuntimeUnregisterSessionContext(uint64_t session_id);

/// Configures the callbacks used to stream stdout/stderr data and completion status.
void PSCALRuntimeConfigureHandlers(PSCALRuntimeOutputHandler output_handler,
                                   PSCALRuntimeExitHandler exit_handler,
                                   void *context);
void PSCALRuntimeOutputDidProcess(size_t length);
void PSCALRuntimeSetOutputBufferingEnabled(int enabled);
size_t PSCALRuntimeDrainOutput(uint8_t **out_buffer, size_t max_bytes);
/// Called when output arrives in an empty buffer, so a reader need not poll for it. It runs on
/// the writing thread with the buffer locked: it may schedule a drain, never drain. Once this
/// returns after being given NULL, the old handler is not running and won't be called again.
typedef void (*PSCALRuntimeOutputAvailableHandler)(void *context);
void PSCALRuntimeSetOutputAvailableHandler(PSCALRuntimeOutputAvailableHandler handler, void *context);

/// Completes interposer initialization once the app runtime is ready.
void PSCALRuntimeInterposeBootstrap(void);

/// Enables or disables interposed logic after bootstrap.
void PSCALRuntimeInterposeSetFeatureEnabled(int enabled);

/// Launches the PSCAL shell (exsh) with the provided argv vector.
/// Returns -1 if a runtime is already active or the PTY could not be created.
int PSCALRuntimeLaunchExsh(int argc, char* argv[]);

/// Launches exsh on a dedicated pthread with an explicit stack size (in bytes).
/// Useful on iOS where the default libdispatch worker stack is too small for the compilers.
int PSCALRuntimeLaunchExshWithStackSize(int argc, char* argv[], size_t stackSizeBytes);

/// Writes UTF-8 input into the running exsh instance (no-op if not active).
void PSCALRuntimeSendInput(const char *utf8, size_t length);
/// Writes UTF-8 input into the specified session (direct PTY mode).
void PSCALRuntimeSendInputForSession(uint64_t session_id, const char *utf8, size_t length);
/// Writes UTF-8 input directly to the session master PTY, bypassing the input queue.
void PSCALRuntimeSendInputUrgent(uint64_t session_id, const char *utf8, size_t length);

/// Returns non-zero while the runtime is active.
int PSCALRuntimeIsRunning(void);

/// Configures the destination file for AddressSanitizer crash reports when available.
void PSCALRuntimeConfigureAsanReportPath(const char *path);

/// Updates the PTY window size (columns/rows). Safe to call before launching;
/// the size will be applied once exsh starts.
void PSCALRuntimeUpdateWindowSize(int columns, int rows);
/* The terminal's view measures itself again and tells the session, even a size it told it
 * before. For `reset`, after whatever else may have set the size. */
void PSCALRuntimeRefreshWindowSize(void);
/// Requests the UI to update the current tab title (iOS only).
int PSCALRuntimeSetTabTitle(const char *title);
/// Requests the UI to update the current tab startup command (iOS only).
int PSCALRuntimeSetTabStartupCommand(const char *command);

void pscalRuntimeDebugLog(const char *message);
void PSCALRuntimeLogLine(const char *message);
void PSCALRuntimeSetDebugLogMirroring(int enable);
void PSCALRuntimeBeginScriptCapture(const char *path, int append);
void PSCALRuntimeEndScriptCapture(void);
int PSCALRuntimeScriptCaptureActive(void);

/// Returns a newly allocated C string containing the runtime log for the
/// current session; caller must free() the result. Returns NULL on failure.
char *pscalRuntimeCopySessionLog(void);

/// Clears the in-memory runtime log for the current session.
void pscalRuntimeResetSessionLog(void);

/// Returns a newly allocated C string containing the marketing (short) app
/// version from the bundle. Caller must free(); returns NULL on failure.
char *pscalRuntimeCopyMarketingVersion(void);

/// Injects a runtime control signal (virtualized on iOS). No-op if inactive.
/// SIGINT/SIGTSTP/SIGTERM are handled through vproc/runtime control paths.
void PSCALRuntimeSendSignal(int signo);
/// Injects a control signal targeted at a specific session id.
/// Returns non-zero when the signal was dispatched to a virtual foreground target.
int PSCALRuntimeSendSignalForSession(uint64_t session_id, int signo);

/// Configures the PATH_TRUNCATE environment variable used by the shell to
/// present sandboxed paths as a shorter root (e.g. "/").
/// Passing NULL or an empty string clears the setting.
void PSCALRuntimeApplyPathTruncation(const char *path);

/// Enable or disable the virtual /dev/location device.
void PSCALRuntimeSetLocationDeviceEnabled(int enabled);

/// Writes a payload into the virtual /dev/location device.
int PSCALRuntimeWriteLocationDevice(const char *utf8, size_t length);
/// Registers an observer for /dev/location reader count changes (iOS only).
void PSCALRuntimeRegisterLocationReaderObserver(PSCALLocationReaderObserver cb, void *context);

/// Creates/destroys an isolated shell runtime context for embedding scenarios
/// (e.g. multiple iPadOS windows). The caller owns the returned pointer.
void *PSCALRuntimeCreateShellContext(void);
void PSCALRuntimeDestroyShellContext(void *ctx);

/// Makes a shell context current for the next exsh launch. Pass takeOwnership=0
/// when the caller will free the context; non-zero transfers ownership to the
/// runtime (it will free any previously owned context).
void PSCALRuntimeSetShellContext(void *ctx, int takeOwnership);

/// Launches an OpenSSH ssh session backed by a kernel-managed virtual TTY.
/// Returns 0 on success and provides UI read/write fds.
int PSCALRuntimeCreateSshSession(int argc,
                                 char **argv,
                                 uint64_t session_id,
                                 int *out_read_fd,
                                 int *out_write_fd);

/// The directory the next ssh session made on this thread starts in.
void PSCALRuntimeSetSshSessionDirectory(const char *directory);

/// Runs an ICMP echo ping through the native iOS networking stack.
/// On success, returns a malloc-allocated UTF-8 transcript in out_output.
int PSCALRuntimePingHost(const char *host,
                         int count,
                         int timeout_ms,
                         char **out_output);

/// Launches an exsh shell session backed by a kernel-managed virtual TTY.
/// Returns 0 on success and provides UI read/write fds.
int PSCALRuntimeCreateShellSession(int argc,
                                   char **argv,
                                   uint64_t session_id,
                                   int *out_read_fd,
                                   int *out_write_fd);

/// Registers a per-session output handler (direct PTY mode).
void PSCALRuntimeRegisterSessionOutputHandler(uint64_t session_id,
                                              PSCALRuntimeSessionOutputHandler handler,
                                              void *context);
/// Unregisters a per-session output handler.
void PSCALRuntimeUnregisterSessionOutputHandler(uint64_t session_id);
/// Pauses/resumes per-session output delivery (with bounded backlog replay on resume).
void PSCALRuntimeSetSessionOutputPaused(uint64_t session_id, int paused);

/// Updates the virtual terminal size for a session-backed PTY.
int PSCALRuntimeSetSessionWinsize(uint64_t session_id, int cols, int rows);
/// Reads the current virtual terminal size for a session-backed PTY.
int PSCALRuntimeGetSessionWinsize(uint64_t session_id, int *cols_out, int *rows_out);
/// Updates the session PTY size and notifies the session thread (SIGWINCH).
void PSCALRuntimeUpdateSessionWindowSize(uint64_t session_id, int columns, int rows);

/// Requests the UI to open an additional shell tab (iOS only).
int pscalRuntimeOpenShellTab(void);
/// `ws open`: asks Workspace to open a tool, passing it an absolute path if not NULL. Returns
/// 0 once accepted, -EINVAL for an unknown tool, -EOPNOTSUPP when Workspace isn't on screen.
int pscalRuntimeWorkspaceOpen(const char *tool, const char *path);
/// `ws status`: a malloc-allocated "key=value" list. Caller must free().
char *pscalRuntimeWorkspaceStatus(void);
/// `ws applets`: a malloc-allocated list, one applet window per line. Caller must free().
char *pscalRuntimeWorkspaceApplets(void);
/// Where the mount command put folders, as the shell sees them: a malloc-allocated list, one
/// per line. Caller must free().
char *pscalRuntimeCopyMountTargets(void);
/// Opens an interactive iOS folder picker and returns a malloc-allocated path.
/// Caller must free() the returned string; NULL indicates cancel/error with errno set.
char *pscalRuntimePickMountSourceDirectory(void);
/// Puts the symbolic links in the app's tree right after iOS has moved it (path_truncate.h).
size_t pscalRuntimeRenewLinks(void);
/// Whether a program that waits for the app on this thread has a signal to act on, or has been
/// ended. Parks it while it is stopped.
bool pscalRuntimeWaitIsOver(void);
/// The label /etc/fstab names a folder outside the app's storage by ("UUID=..."), made the
/// first time and the same after; malloc-allocated. NULL with errno on failure.
char *pscalRuntimeMountSourceLabel(const char *path);
/// The folder a label from pscalRuntimeMountSourceLabel names; malloc-allocated, NULL with
/// errno ENOENT for a label it never made.
char *pscalRuntimeMountSourceForLabel(const char *label);

/// Notifies the UI that an SDL window/session became active (iOS only).
void pscalRuntimeSdlDidOpen(void);
/// Notifies the UI that the SDL window/session ended (iOS only).
void pscalRuntimeSdlDidClose(void);

/// Promotes an SDL UIWindow to key/visible on iOS.
void pscalIOSPromoteSDLWindow(void);
/// Restores TerminalWindow as key/visible on iOS.
void pscalIOSRestoreTerminalWindowKey(void);
/// Returns non-zero while SDL window mode is active on iOS.
int pscalIOSSDLModeActive(void);

#ifdef __cplusplus
}
#endif
