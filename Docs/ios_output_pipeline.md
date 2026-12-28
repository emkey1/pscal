# How output reaches the screen in the iOS app

A byte a program writes passes through four stages before it is drawn. Anyone looking into
lost output, slow output or lag should start by finding which stage holds it.

## 1. The terminal (pscal-core)
A program's `write` goes through the vproc shim to the slave side of its tab's pty
(`components/pscal-core/src/runtime/vproc/tty/pscal_tty.c`). Output processing happens there
(`ONLCR`, tabs), and the bytes wait on the master side. A writer blocks while that side is
full, or while Ctrl-S holds output.

## 2. The pty output thread (pscal-core)
Each session has one thread, named `vproc-pty-out`, that reads the master in chunks of up to
8 KB (`vproc.c`) and hands each chunk to the handler the app registered for the session
(`PSCALRuntimeRegisterSessionOutputHandler`, `ios/Sources/Bridge/PSCALRuntime.mm`). When the
app has asked for a pause (`PSCALRuntimeSetSessionOutputPaused`) and its backlog is full, the
thread stops reading. The master then fills and the program blocks in stage 1, which is the
backpressure for a program that prints faster than the screen can draw.

## 3. The session's output queue (Swift)
The handler copies the chunk and puts it on the session's serial queue
(`ShellRuntimeSession.consumeOutput`; the first tab does the same in
`PscalRuntimeBootstrap`). While a terminal page is attached, chunks are gathered for a short
interval and flushed together: once to the page (stage 4) and once to `TerminalBuffer`, the
app's own emulator, so all output is interpreted twice. If the gathered bytes pass a
high-water mark the session asks stage 2 to pause, and lets it go again below a low-water
mark.

A page out of sight gets nothing. What comes meanwhile is held, up to 2 MB, and sent when
the page shows again. Of more than that the page gets `TerminalBuffer`'s screen and
scrollback instead (`reloadFromSnapshot`), which counts every character as one cell; the page
has the widths, so a snapshot has no blanks at the end of a row and puts the cursor behind
the text before it rather than in a column. The system can end a page's process, seen or not
(`onPageLost`). The new page gets the snapshot, or in a tab of the app's own shell the last
2 MB of output. That is output the first page has had, so a color a program asked for in it
(OSC 4, 10 to 12) is not answered again: the answer would be typed at the prompt.

## 4. The terminal page (WKWebView)
`HtermTerminalController.enqueueOutput` adds the bytes to a backlog on the main thread.
`deliverOutput` sends one chunk at a time, of up to 128 KB, as
`exports.writeB64ForEpoch(epoch, base64, again)` through `evaluateJavaScript`, and sends
the next only when the page has answered. The epoch lets the page drop a chunk queued
before a reload; `again` marks output that an earlier page has had. Nothing is sent
until the page has loaded and its grid has been measured, so output is never laid out
for a size the page doesn't have.

## Keys go the other way
A key from the page or the hardware keyboard goes to `PSCALRuntimeSendInput`, which writes
it to the pty master (`vprocSessionWriteToMasterMode`). The terminal echoes it, and the echo
comes back through the four stages above. That round trip is what typing lag is made of.

## Finding where time goes
- The environment variables `PSCALI_PTY_TRACE` and `PSCALI_IO_DEBUG` log stages 1 and 2.
- The session records queue depths and pauses in stage 3 (`recordMetrics`).
