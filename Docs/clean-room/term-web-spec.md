# Terminal page and scroll view: clean-room specification

This is the only description of the code being replaced. You should not need the old files, and you must not read them.

## 0. Scope and conventions

**Replace, with new code:**

- `ios/Sources/App/TerminalWeb/term.js`
- `ios/Sources/App/TerminalWeb/term.html`
- `ios/Sources/App/TerminalWeb/term.css`
- **the whole of** `ios/Sources/App/HtermTerminalView.swift`: every type in it. Sections 5 to 9 specify that file.

**Do not change:**

- `ios/Sources/App/TerminalWeb/hterm_all.js` (BSD-licensed libapps hterm plus local patches)
- any other Swift file. They use the members in section 6, which must keep working as written.
- `TerminalKeyInputView`, which lives in `TerminalInputBridge.swift`. You may read that file and the other callers.

**Do not read** the old `term.js`, `term.html`, `term.css` or `HtermTerminalView.swift`. Names that appear in this document are the only ones you need from them. Anything not named in section 6 is yours to name and structure.

**Words.** MUST and MUST NOT are requirements. MAY is permission. "Page" means the replacement for the three web files. "Native" means the Swift side.

**Reason tags.** Each reason is marked by where it came from:

- *[documented]*: stated in the project's docs, tests or comments.
- *[hterm]*: follows from reading `hterm_all.js`.
- *[inferred]*: my reading of why it is needed. No document states it, so test it before relying on it.

**Behaviour baseline.** This is a licence rewrite, so what the user sees should not change. Section 11 lists places where the current behaviour looks like a defect. The default for each is to match the current behaviour and leave the fix to a separate change, unless the coordinator says otherwise.

**Source state.** Written from the worktree `.claude/worktrees/licence-apache`, branch `worktree-licence-apache`, whose ref read `e55830e9` when this was written, **including its uncommitted changes**. Those changes split "on screen" from "has the keyboard" (8.2) and are requirements. See section 12.

**hterm line numbers** refer to the `hterm_all.js` in that worktree. You may read that file freely.

### 0.1 The surroundings

- Each terminal tab has one `HtermTerminalController`, one `WKWebView` and one running copy of the page. Several run at once and share nothing.
- The web view is non-opaque with a clear background. Its own scroll view is disabled, with panning off. A native scroll view (section 5) hosts it and takes the scroll gestures.
- **The keyboard does not go through the page.** A hidden native text view, `TerminalKeyInputView`, normally holds first responder and sends typed text straight to the runtime. Pastes are native too.
- Native feeds the same output stream to a second emulator, `TerminalBuffer`. That is the fallback renderer and the source of bracketed-paste state.
- When a tab is not visible, native removes the web view from the view hierarchy. The page keeps running.
- In Workspace, several terminals are on screen at once and at most one has the keyboard (8.2).
- Native may tear the page down and load it again at any time (section 3.14).

---

## 1. Native to page

### 1.1 Rules for every function

- You are writing both sides of this interface. Keep these names and shapes anyway: the docs and manual test procedures use them, and the old and new builds can then be compared directly. "Swift calls" below describes what the native side does today, and what your native side must do unless section 11 says otherwise.
- All functions are properties of a global object `window.exports`. Swift calls them as script strings through `evaluateJavaScript`, in the top-level frame, from the main thread.
- `evaluateJavaScript` reports an error if a script's result is a type it cannot serialise. So return `undefined` unless a return value is specified below. MUST NOT return a Promise, function or DOM node.
- Work MUST finish synchronously before returning, except where a deferred step is specified.
- A bad argument MUST NOT throw.

### 1.2 Availability

`exports` does not exist today until the terminal is ready, and native learns of readiness from the `load` message. Everything MUST be defined before `load` is posted.

| Function | Can Swift call it before `load`? |
|---|---|
| `resetForEpoch` | **Yes.** Swift does not check. Today this throws because `exports` is undefined, and the error is ignored. See D-2. |
| `newScrollTop` | **Yes.** Swift does not check. Today this throws and the error is ignored. |
| All others in 1.3 | No. Swift calls them only after `load`, or as a delayed follow-up to a call made after `load`. A delayed size query can land on a page that has just been reset, and native only logs that error. |

### 1.3 Functions Swift calls

**`exports.writeB64ForEpoch(epoch, b64)`**
- Arguments: an integer, and a base64 string of raw output bytes. Each call carries at most 128 KiB before encoding.
- Does: if `epoch` is finite and equals the page's current epoch and `b64` is non-empty, decodes the bytes and writes them to the terminal under the rules in 3.3. Otherwise it does nothing.
- Returns: nothing.
- When: repeatedly, in order. Native sends the next chunk only after this call's completion handler runs, so a slow or hung call stalls all output for the tab. Output is held back until native has seen `load` and knows the host size.
- Chunks are cut at arbitrary byte positions, so a UTF-8 character or an escape sequence can span two calls.

**`exports.resetForEpoch(epoch)`**
- Argument: an integer.
- Does: if `epoch` is finite, makes it the current epoch; otherwise adds 1 to the current epoch. Then performs a full hterm reset (`term.reset()`), reports application-cursor state (3.13), and refreshes the viewport and scroll state.
- Returns: nothing.
- When: when a session's view attaches to its terminal, just before native replays a snapshot of the screen. The page's epoch starts at 1 on every load.
- `term.reset()` does not clear scrollback rows. *[hterm, line 15704]* See D-5.

**`exports.reflowAndGetSize()`**
- Does: re-measures the character cell and recomputes the viewport (hterm `scrollPort_.syncCharacterSize()` and `scrollPort_.resize()`), posts a `resize` message with the current grid, and returns the grid.
- Returns: `[columns, rows]`, an array of exactly two numbers. Native ignores anything else.
- When: at `load`, on any host size change, when a session binds, about 60 ms after each style update, and after any `resize` message native rejects.

**`exports.getSize()`**
- Returns: `[columns, rows]` from `term.screenSize.width` and `.height`, using 0 for a non-finite value. Does not reflow.
- When: only as a fallback in the same script string, which is literally `exports.reflowAndGetSize ? exports.reflowAndGetSize() : exports.getSize()`.

**`exports.setGridSize(columns, rows)`**
- Does: forces the grid to this size. If either argument is non-finite, does nothing. Otherwise floors each value and raises it to at least 1, applies it with hterm's `term.realizeSize_(columns, rows)`, reports application-cursor state and scroll state, and **always** posts `resize` with the applied size, even if nothing changed.
- Returns: nothing.
- When: when the runtime or a session dictates a grid. Native remembers the size from the `resize` message and forwards it to the runtime, so the message is the acknowledgement. Native sends this call only if its remembered size differs.

**`exports.updateStyle(style)`**
- Argument: one object, built from JSON by Swift:

| Field | Type | Today's value |
|---|---|---|
| `foregroundColor` | string | `#RRGGBB`, uppercase hex |
| `backgroundColor` | string | `#RRGGBB`, uppercase hex |
| `fontFamily` | string | `UIFont.familyName`, unquoted, may contain spaces |
| `fontSize` | number | point size, may be fractional |
| `blinkCursor` | boolean | `false` |
| `cursorShape` | string | `"BLOCK"`; hterm also accepts `BEAM` and `UNDERLINE` |
| `colorPaletteOverrides` | optional | **not sent today**; absent means no overrides |

- Does: applies the style (3.10).
- Returns: nothing.
- When: at `load` and on **every SwiftUI update of the view**, which can be very often and usually with unchanged values. It MUST be safe to repeat: it must not clear the screen, flicker or lose scroll position. Native asks for the size again about 60 ms later and re-applies any forced grid.

**`exports.setFocused(focused)`**
- Argument: a boolean.
- Does: `term.focus()` when true, `term.blur()` when false. See 3.7.
- Returns: nothing.

**`exports.newScrollTop(y)`**
- Argument: a number of CSS pixels, possibly fractional.
- Does: sets the scroll position of hterm's screen element (`term.scrollPort_.screen_.scrollTop`). The browser may round or clamp what it is given, so what the property holds afterwards can differ from what was assigned. What it holds afterwards MUST become the page's record of the last reported position, so this call does not echo back as a `newScrollTop` message.
- Returns: nothing.
- When: whenever the native scroll view moves because of the user.

**`exports.scrollToBottom()`**
- Does: `term.scrollEnd()`.
- When: after user input. Native coalesces these to at most one per main-queue turn.

**`exports.setUserGesture()`**
- Does: sets `term.accessibilityReader_.hasUserGesture = true`.
- When: after every piece of user input, because native input never produces the key events hterm listens for. *[hterm, lines 5705-5709]*

**`exports.copy()`**
- Does: `term.copySelectionToClipboard()`. It copies hterm's current selection, and does nothing if there is none.
- When: when the user chooses Copy or Cut, or presses Cmd-C or Cmd-X. Native treats Cut as Copy.

**`exports.releaseMemory(keepRows)`**
- Argument: a number. A non-number, or a value below zero, counts as 0. Fractions are floored.
- Does: reduces scrollback to at most `keepRows`, and leaves the normal cap in force afterwards (3.11).
- Returns: `[before, after]`, the two values of `term.scrollbackRows_.length`. Native logs them.

### 1.4 Functions Swift does not call, which MUST stay

The docs and manual test procedures name some of these, so keep all of them.

| Function | Behaviour |
|---|---|
| `exports.write(data)` | Writes a string under the rules in 3.3. `null` or `undefined` counts as an empty string; other values are converted to a string. Each UTF-16 code unit counts as one byte of the UTF-8 stream, so ASCII works directly. |
| `exports.writeB64(b64)` | Same as `writeB64ForEpoch` with no epoch check. Empty input does nothing. |
| `exports.getCharacterSize()` | Returns `[width, height]` from `term.scrollPort_.characterSize`. |
| `exports.clearScrollback()` | `term.clearScrollback()`. |
| `exports.setScrollbackLimit(rows)` | `term.setScrollbackLimit(rows)`. Note that 0 means unbounded. |
| `exports.scrollbackRowCount()` | Returns `term.scrollbackRows_.length`. |

### 1.5 Other globals

- `window.term` MUST be the `hterm.Terminal` instance. The documented manual tests read `term.scrollbackRows_` and `term.getRowText()`.
- Native injects at document start, before any page script: `window.PSCALI_HERM_DEBUG` (a boolean) and `window.PSCALI_HERM_INSTANCE_ID` (an integer). The page reads the first (3.15). Nothing in the page needs the second.

---

## 2. Page to native

**Transport.** `window.webkit.messageHandlers.<name>.postMessage(payload)`. A message with no data MUST post `null`, because `postMessage` requires an argument. Native registers exactly the eleven names below, and posting to any other name throws.

**`load`**
- Payload: `null`.
- Fires: once per page load, after the terminal is ready and everything in `exports` exists.
- Native: marks the page loaded, tells its observers, then in this order applies the style, applies the focus state, flushes held output, asks for the size and applies any forced grid. Native tolerates seeing `load` again after a reload.

**`syncFocus`**
- Payload: `null`.
- Fires: once right after `load`, and whenever hterm's screen element gains DOM focus.
- Native: works out whether this tab should be focused and calls `exports.setFocused` with the answer. So a repeated `setFocused(true)` while already focused MUST NOT fire this again, or the two sides will loop.

**`focus`**
- Payload: `null`.
- Fires: on a mouse-down on hterm's screen element, unless a non-collapsed selection exists (see D-3 for which document that means).
- Native: gives first responder to the key input view, which brings up the keyboard.

**`sendInput`**
- Payload: a string.
- Fires: whenever hterm has data for the running program, and for Tab (3.4). Can fire many times a second during a burst of replies.
- Native: sends it to the session **and treats it as user input**, calling `setUserGesture` and `scrollToBottom`. So use it only for real terminal input.

**`resize`**
- Payload: `{columns: <number>, rows: <number>}`. Native also accepts `[columns, rows]`, but send the object.
- Fires: when hterm's grid changes, on every reflow, and on every `setGridSize`. Repeats with the same size are normal and harmless. A single style update produces at least three.
- Native: if both are above 0, remembers the size, forwards it to the runtime and calls back into SwiftUI. Otherwise it treats the message as failed and **immediately re-queries with `reflowAndGetSize`** (see D-4).

**`propUpdate`**
- Payload: a two-element array `[name, value]`.
- Fires: see 3.13.
- Native: acts only on the name `"applicationCursor"`, ignores other names, and ignores a value equal to the one it already holds.

**`newScrollHeight`**
- Payload: a finite number, in CSS pixels.
- Fires: when the value changes (3.6).
- Native: sets the native scroll view's content height, and clamps its offset to fit.

**`newScrollTop`**
- Payload: a finite number, in CSS pixels.
- Fires: when the value changes (3.6).
- Native: moves the native scroll view without echoing back, ignoring changes under 0.5 and clamping to the valid range.

**`openLink`**
- Payload: a string URL.
- Fires: when hterm wants to open a link (3.9).
- Native: opens it with `UIApplication.shared.open`. Ignores a string that does not parse as a URL.

**`selectionChanged`**
- Payload: `{x, y, width, height}` in CSS pixels relative to the viewport, or `null`.
- Fires: see 3.8.
- Native: for a rectangle, moves first responder from the key view to the web view and shows the edit menu at that spot; it skips repeats of the same rectangle while the menu is showing. For `null`, hides the menu and returns first responder to the key view. Anything malformed counts as `null`.

**`log`**
- Payload: a string.
- Fires: only in debug mode (3.15).
- Native: writes it to `NSLog`.

---

## 3. Terminal behaviour

These are outcomes. How you arrange the code is up to you.

### 3.1 Bringing up hterm

- R1. Set `hterm.defaultStorage` to an in-memory store (`new lib.Storage.Memory()`) **before** `lib.init()`. Otherwise hterm chooses `lib.Storage.Local`. *[hterm, line 5248]* Preferences must not persist or leak between tabs and app launches, because native re-sends the style at every load. *[inferred]*
- R2. Start from the window `load` event, wait for `lib.init()`, then create `new hterm.Terminal()`.
- R3. Set the hook `term.onTerminalReady` before calling `term.decorate(element)`, and decorate the `#terminal` element.
- R4. Set the preferences in 3.2 before decorating.
- R5. Once ready, the page's own IO MUST be in the foreground (`term.io.push()`) and all IO overrides MUST be on that object, because hterm buffers data sent to an IO that is not in the foreground. *[hterm, line 18612]* Do a full reset before any output, so the terminal starts blank.

### 3.2 Required preferences

Set with `term.getPrefs().set(name, value)`.

| Preference | Value | hterm default | Reason |
|---|---|---|---|
| `background-color` | `transparent` | grey | Nothing visible before style arrives (3.10). |
| `foreground-color` | `transparent` | light grey | Same. |
| `cursor-color` | `transparent` | translucent red | Same. |
| `terminal-encoding` | `iso-2022` | `utf-8` | **Must be set.** Character-set switching, which curses programs use for line drawing, depends on it. *[inferred]* |
| `enable-resize-status` | `false` | `false` | No size overlay. Set it explicitly. |
| `copy-on-select` | `false` | `true` | Selecting must not overwrite the clipboard. Copy is explicit. *[inferred]* |
| `enable-clipboard-notice` | `false` | `true` | No "copied" overlay. *[inferred]* |
| `user-css-text` | see 4.3 | empty | Styles inside hterm's iframe. |
| `screen-padding-size` | `4` | `8` | Native's grid calculation and the look depend on the padding. The number is a requirement. |
| `audible-bell-sound` | empty string | a bundled sound | **Workaround, keep it.** On iOS 16, WebKit can freeze while setting up the bell's sound. A simulator that has just been reset shows it most readily. *[documented]* |

### 3.3 Output reaching the screen

- R6. Decoded bytes go through `term.io.writeUTF8`. It decodes as a stream, so a character split across two calls renders correctly. *[hterm, line 18587]* Do not decode them yourself in a way that loses state between calls.
- R7. **Stick to the bottom.** If the view was at the end before a write (`term.scrollPort_.isScrolledEnd`), it MUST still be at the end after it (`scrollPort_.scrollRowToBottom(term.getRowCount())`). If the user has scrolled back, a write MUST NOT move the view.
- R8. **Repaint without tearing.** After any write or reset, force a repaint on the next animation frame, no more than one per frame however many writes arrive. It must invalidate the row cache as well as redraw (`scrollPort_.scheduleInvalidate()` and `scheduleRedraw()`), and then report scroll state. A big burst right after launch can otherwise leave some rows unpainted. *[documented]*
- R9. Stale output MUST be dropped by the epoch check in 1.3. When a tab re-attaches, output queued for its old state must not land on top of the replayed snapshot. *[inferred]*

### 3.4 Input and pastes leaving the page

- R10. `term.io.sendString` MUST post `sendInput`. This carries hterm's replies to the program, such as device status reports and colour query replies.
- R11. hterm's keystroke hook is `term.io.onVTKeystroke`. Current behaviour is that keystrokes hterm detects **do not** reach native, and hterm logs them and drops them. See D-1.
- R12. **Tab.** A Tab keydown on the screen element with no Cmd, Ctrl or Option MUST be stopped before hterm or the browser acts on it (capture phase, default prevented, propagation stopped), and MUST post `sendInput` with a tab character, or `ESC [ Z` when Shift is held. Tab with Cmd, Ctrl or Option MUST pass untouched. This keeps Tab from moving focus away from the terminal while the web view holds first responder, and leaves system shortcuts alone. *[inferred]*
- R13. **Pastes do not come through the page.** Native intercepts paste on both the key view and the web view, decides on bracketed-paste wrapping itself, and sends the text to the runtime. The page MUST NOT implement a paste path or wrap anything.

### 3.5 Resize and reporting the grid

- R14. When hterm reports a size change (`term.io.onTerminalResize(width, height)`, whose arguments hterm documents as string or number), post `resize` with numeric values if both are finite and above 0. Otherwise report the size from `term.screenSize`.
- R15. A reflow means re-measure and report, as in `reflowAndGetSize`. It MUST work at any time after ready.
- R16. Native sets the web view's frame to 10000 by 10000 points before it is first laid out in a view. So the grid can be enormous until native sizes it. The page MUST NOT clamp or treat this as an error. Native holds output until it knows the real host size, and then asks again.
- R17. hterm's private `term.realizeSize_` is the way to force a grid. It triggers hterm's own resize notification when the size changes, so forcing a new size produces two `resize` messages. That is fine.

### 3.6 Scroll synchronisation with the native view

The native scroll view shows the indicator and takes the pan. hterm owns the real content. The two exchange positions.

- R18. **Reported height.** The value is the pixel height hterm has set on its hidden scroll area (`term.scrollPort_.scrollArea_.style.height`, read as a number). It is not `scrollHeight`. Report it through `newScrollHeight` when it differs from the last value reported.
- R19. **Reported position.** The value is `term.scrollPort_.screen_.scrollTop`. Report it through `newScrollTop` when it differs from the last value reported.
- R20. **When to check both.** On every `scroll` event of the screen element, every time hterm recalculates the scroll area, after each repaint in R8, after `resetForEpoch`, and after `setGridSize`. hterm has no callback for recalculation, so the page must arrange to observe calls to `hterm.ScrollPort.prototype.syncScrollHeight`. *[hterm, line 13158]* The scrollback trim also goes through that function, so this covers trimming.
- R21. **hterm's own touch scrolling MUST be off, with text selection still working.** hterm's internal handler calls the overridable `term.scrollPort_.onTouch(e)`, then returns early if `e.defaultPrevented` is true. *[hterm, lines 13808-13813]* Calling `preventDefault()` would also stop the browser's long-press selection. *[documented]* So `defaultPrevented` must read true to hterm while the event is not actually cancelled.
- R22. The screen element MUST NOT show or use its own scrollbar for the user (4.3). Setting its `scrollTop` from script must still work.

### 3.7 Focus

- R23. hterm makes its screen `contenteditable` so that browsers bring up a virtual keyboard. *[hterm, lines 12456-12463]* The page MUST turn that off once ready, so WebKit never offers its own keyboard against the native key view. *[inferred]* Follow it with a blur and a focus, so the terminal ends up focused with the new setting in force. *[inferred]*
- R24. **Losing first responder is not losing focus.** Native moves first responder away from the web view nearly all the time, since the key view holds it. That causes a `blur` while the screen is still the active element of its document. hterm MUST NOT see such a blur (stop it in the capture phase), or the terminal would look unfocused while the user is typing. *[documented for the blocking; the visual consequence is inferred]*
- R25. A real blur, from `setFocused(false)` or anything that changes the document's active element, MUST reach hterm.
- R26. `syncFocus` and `focus` fire as described in section 2.

### 3.8 Selection and copy

- R27. Long-press selection in the terminal MUST work. Rows are selectable because hterm marks its row container `user-select: text`, and R21 keeps the browser's handling alive.
- R28. When the selection is non-empty, has at least one range, and its bounding rectangle has a non-zero width or height, post `selectionChanged` with that rectangle. Post on each selection change. When it stops being so, post `null` once, and only if a rectangle was the last thing sent.
- R29. hterm's screen lives in an **iframe**. *[hterm, lines 12380-12416]* The selection, and its `selectionchange` event, belong to that iframe's document (`term.scrollPort_.getDocument()`), not the top-level `document`. The current page checks the top-level `document` only. See D-3.
- R30. A press on the screen while a selection exists MUST NOT post `focus`, because that gesture belongs to the selection UI. The same document question applies. *[documented for the rule]*
- R31. Copying is on request only, through `exports.copy`.

### 3.9 Links

- R32. Replace the global `hterm.openUrl` so it posts `openLink`. hterm's default opens a browser window, which does nothing useful here. *[hterm, line 5429]*
- R33. Links hterm marks with the class `uri-node` MUST look underlined (4.3).

### 3.10 Styling

- R34. `updateStyle` sets these preferences: `background-color`, `foreground-color`, `font-family`, `font-size`, `color-palette-overrides`, `cursor-blink` and `cursor-shape`, from the matching fields. `cursor-color` takes the **foreground** colour, as there is no separate field. Values pass through unchanged.
- R35. An absent `colorPaletteOverrides` means no overrides.
- R36. After applying a style, the grid MUST be re-measured and reported three times: before returning, on the next animation frame, and about 24 ms after that frame. Font and metric changes take time to settle, and an early measurement can be stale. *[inferred; a native comment confirms that early grid reports can be stale]*
- R37. **The screen's own background stays transparent at all times**, even after a colour is set (4.3). The colour you see behind the text is native: the container view behind the transparent web view. The `background-color` preference still matters for colour query replies and any cell or feature that uses the default background. *[hterm for the preference; inferred for the design]*

### 3.11 Scrollback limits and release

Background *[documented]*: each row leaving the top of the screen stays alive as a DOM node outside the document, at about 560 bytes of process memory per plain row and more for coloured rows. Unbounded, this got the app killed by the system after an hour or two. The cap machinery is a local patch inside `hterm_all.js`, and the page only sets the policy.

- R38. Once ready, the page MUST call `term.setScrollbackLimit(5000)`. Keep that text in `term.js`, because `Tests/run_ios_terminalweb_tests.sh` looks for `term.setScrollbackLimit(` in that file (4.4).
- R39. `releaseMemory(keepRows)` outcomes:
  - With `keepRows` of 0, scrollback is emptied using `term.clearScrollback()`. It MUST NOT use `setScrollbackLimit(0)`, which means **unbounded**. *[hterm, line 15607]*
  - With a positive `keepRows`, scrollback is trimmed to exactly that many rows if it held more. `term.setScrollbackLimit` trims immediately and exactly when called. *[hterm, line 15613]*
  - Either way, the cap in force afterwards equals the cap in force before (`term.scrollbackLimit_`). The dropped rows stay gone, and scrollback grows again from the smaller size. *[documented]*
- R40. What native sends *[documented]*: warning pressure and the diagnostics button keep 1000 rows, critical pressure keeps 200.
- R41. Web content memory may not drop promptly after a release. The row count is the measure that matters. *[documented]*

### 3.12 Colour query replies (OSC 10, 11, 12)

**These replies are implemented in `hterm_all.js`, not the page.** It is a local patch at lines 21095-21203, so keeping that file keeps the behaviour. *[hterm]* Without the patch a query goes unanswered, and a program waiting for the reply hangs. *[documented in that file]*

The page has only two duties:

- R42. Keep `sendString` routed to `sendInput` (R10), or replies never leave.
- R43. Native applies the style before it flushes output, so programs get real colours and not the transparent startup values. Nothing in the page may change that order, for example by deferring the preference changes in `updateStyle`.

For testing, the expected reply is `ESC ] 10 ; rgb:RRRR/GGGG/BBBB BEL`, and likewise for 11 and 12. A chained query such as `ESC ] 10 ; ? ; ? ; ? BEL` gets all three.

### 3.13 Application cursor and bracketed paste state

- R44. **Application cursor** is reported by the page. Post `propUpdate` with `["applicationCursor", term.keyboard.applicationCursor]` after every write, after `resetForEpoch` and after `setGridSize`. Native passes it to the key input view, which needs it to encode cursor keys.
- R45. Today the page posts this on all of those events, whether or not the value changed, and native ignores repeats. The page MAY suppress repeats, but the first check after every page load MUST post even if the value is `false`, because native keeps its old value across a reload.
- R46. **Bracketed paste state is not reported by the page.** Native tracks it from its own emulator (`TerminalBuffer.bracketedPasteEnabled`) and wraps pastes itself. In editor mode it always wraps. The page MUST NOT report it, and native would ignore it if it did.

### 3.14 Reload and recovery

- R47. If the web content process dies or a navigation fails, native marks the page not loaded and loads it again about 1.15 seconds later. The page MUST come up cleanly from nothing, with no state kept in any storage, and send `load` again.
- R48. After that, native re-applies style, focus and forced grid. The main tab replays recent output from its own history. See D-2 for session tabs.

### 3.15 Debug mode

Debug mode is on only when `window.PSCALI_HERM_DEBUG === true`. It MUST have no effect otherwise.

- R49. When on, the page posts `log` messages: one when the terminal is ready, one for each of the first few writes giving its length, row count, cursor position and a text and hex preview, one for the screen's computed style on the first write, and one for each style update. It also draws a visible outline around the screen.
- R50. The exact wording is free. Nothing parses it. Debug work MUST NOT slow normal output.

---

## 4. HTML, CSS and packaging

### 4.1 `term.html`

- HTML5 doctype, UTF-8 charset.
- A viewport fixed at scale 1, with user scaling off and the minimum and maximum scale both 1, and a height of the device height. Native treats CSS pixels and points as the same when exchanging scroll positions and rectangles, and a pinch zoom would break the grid. *[inferred]*
- Loads `term.css` by relative URL.
- One element with `id="terminal"`.
- Loads `hterm_all.js` and then `term.js` by relative URL, in that order, as ordinary scripts.

### 4.2 `term.css` (the top-level document)

- The body has no margin, a transparent background and no scrolling or overflow.
- `#terminal` fills the whole viewport by being pinned to all four edges.

### 4.3 `user-css-text` (inside hterm's iframe)

`term.css` cannot reach inside the iframe, so these go in the preference. hterm sets several of these inline on the screen element, so overriding them needs `!important`. *[hterm, lines 12487-12499]*

- `x-screen`: background transparent and overflow hidden, both with `!important`, and a transparent tap highlight.
- `x-row`: legibility-optimised text rendering, and normal font ligatures. hterm turns ligatures off by default, and fonts with ligatures must show them. *[inferred]*
- `.uri-node`: underlined.

### 4.4 Packaging constraints

- File names MUST stay `term.html`, `term.css` and `term.js`. The URL scheme handler serves **only** those three plus `hterm_all.js`, by last path component, and fails anything else. So do not add more files.
- The page URL is `pscal-terminal://terminal/term.html`. Use relative URLs only.
- `ios/Sources/App/TerminalWeb/` is a folder reference, copied into the app as `TerminalWeb/`. App Diagnostics checks that `TerminalWeb/term.html` and `TerminalWeb/hterm_all.js` exist.
- `Tests/run_ios_terminalweb_tests.sh` MUST keep passing. For the page, it requires that `term.js` passes `node --check` (when node is installed) and contains `term.setScrollbackLimit(`. Its other checks are on `hterm_all.js`.

---

## 5. The scroll view

### 5.1 Purpose

The web view must keep filling the visible area and never move on screen, while a native scroll view shows a real indicator and takes the pan gesture over a much taller virtual height. The page does the actual scrolling when told the new offset.

### 5.2 Required behaviour

- S1. It is a `UIScrollView` subclass.
- S2. **Content view stays in place.** It has a settable property `contentView: UIView?`. At any `contentOffset`, the content view MUST appear at the same position within the scroll view's visible area. So as the offset changes, its frame origin in scroll view coordinates tracks the offset. Its size is not touched.
- S3. **Base position.** The origin of the content view's frame at the moment it is assigned to `contentView` is the base position, and the tracked origin is the base plus the current offset. See D-6.
- S4. `contentView` may be set to `nil`, and all behaviour must be safe with it nil. Assigning does not add the view as a subview; the caller does that.
- S5. **Indicator and offset follow `contentSize`.** Nothing special is needed beyond S2: the caller sets `contentSize` from the page's virtual height, and standard scroll view behaviour moves the indicator and limits the offset.
- S6. **Delegate forwarding.** External code assigns an ordinary `UIScrollViewDelegate` to `delegate`:
  - reading `delegate` back returns what was assigned;
  - the external delegate MUST receive every `UIScrollViewDelegate` method it implements, including ones this class has no interest in;
  - the content view tracking MUST keep working whatever is assigned, including `nil`;
  - on each scroll, the content view MUST already be in its new position when the external delegate's `scrollViewDidScroll` runs;
  - the external delegate is held weakly. The object that owns the scroll view is also its delegate, so a strong reference would leak.
- S7. UIKit may decide which optional delegate methods exist when a delegate is assigned, rather than on each call. Verify that an external delegate assigned after init still gets its callbacks. The only external delegate today implements only `scrollViewDidScroll`, but S6 asks for all of them.
- S8. It has no-argument construction through `UIView`'s usual `init()`/`init(frame:)`. Coder-based init may be unavailable.

### 5.3 What the calling code uses

The container in section 8 is the only user, and no other file sees this class. Since you are writing both, these names are a suggestion and not a contract.

| Member | How it is used |
|---|---|
| No-argument construction | Once. |
| `delegate` | Set to the container, once. |
| `contentView` | Set to the web view when installing, and to `nil` when uninstalling. |
| A position-refresh method, named as you like | No arguments and no result. Immediately puts the content view where S2 says it belongs. Needed after install, after layout changes and after clamping the offset. Does nothing if `contentView` is nil. |
| Inherited `UIScrollView` and `UIView` members | `contentSize`, `contentOffset`, `setContentOffset(_:animated:)`, `bounds`, `frame`, `bounces`, `alwaysBounceVertical`, `showsVerticalScrollIndicator`, `showsHorizontalScrollIndicator`, `delaysContentTouches`, `canCancelContentTouches`, `isOpaque`, `backgroundColor`, `clipsToBounds`, `contentInsetAdjustmentBehavior`, `autoresizingMask`, `addSubview`. These MUST keep their standard meaning. |

### 5.4 Context

Section 8.10 says how the container drives this view.

---

## 6. Members other Swift files use

These MUST exist with exactly these signatures. Everything else in the file is yours to name. Files searched are listed in section 12.

### 6.1 `HtermTerminalController`

Declared `final class HtermTerminalController: NSObject`, and it also serves as the web view's message handler and navigation delegate. Callers compare instances with `===`, so it must stay a class. It is not main-actor isolated, because callers use it from background queues.

| Signature | Threads | Used by |
|---|---|---|
| `static func makeOnMainThread() -> HtermTerminalController` | any | `PscalRuntimeBootstrap`, `ShellRuntimeSession`, `SshRuntimeSession` |
| `let instanceId: Int` | any | the same, and the three terminal views, in log lines |
| `private(set) var isLoaded: Bool` (read only outside) | main | `PscalRuntimeBootstrap`, `TerminalView`, `WorkspaceTestHooks` |
| `let webView: WKWebView` | main | `WorkspaceTestHooks`, which reads `webView.window` |
| `var onLoaded: (() -> Void)?` | main | `TerminalView` assigns it |
| `func enqueueOutput(_ data: Data)` | any | `PscalRuntimeBootstrap`, `ShellRuntimeSession`, `SshRuntimeSession` |
| `func discardPendingOutput()` | any | `ShellRuntimeSession`, `SshRuntimeSession` |
| `func reloadFromSnapshot(_ data: Data)` | any | `ShellRuntimeSession`, `SshRuntimeSession` |
| `func outputMetrics() -> OutputMetrics` | any | `ShellRuntimeSession`, `SshRuntimeSession` |
| `func forceGridSize(columns: Int, rows: Int)` | main | `PscalRuntimeBootstrap`, `ShellRuntimeSession`, `SshRuntimeSession` |
| `func noteRuntimeSize(columns: Int, rows: Int)` | main | `ShellRuntimeSession`, `SshRuntimeSession` |
| `func setResizeSessionId(_ sessionId: UInt64)` | main | `PscalRuntimeBootstrap`, `ShellRuntimeSession`, `SshRuntimeSession` |
| `static let releaseScrollbackRequest: Notification.Name`, with the value `"com.pscal.terminal.releaseScrollbackRequest"` | any | `AppDiagnosticsView` posts it |

Also keep `func attach(to view: UIView)`, which pins the web view to all four edges of `view`. I saw no caller, but the search was not complete.

**`HtermTerminalController.OutputMetrics`** is a nested `struct` with these `let` fields, all read by `TerminalSessionMetrics.swift` and its `[TermMetrics]` log line:

`pendingBytes: Int`, `isLoaded: Bool`, `hostSizeReady: Bool`, `trimCount: Int`, `reloadCount: Int`, `discardCount: Int`

### 6.2 `HtermTerminalView`

Declared `struct HtermTerminalView: UIViewRepresentable`. `TerminalView`, `ShellTerminalView` and `SshTerminalView` build it with the memberwise initialiser and argument labels, so the names, types, **order** and defaults MUST match:

| Property | Type | Default |
|---|---|---|
| `controller` | `HtermTerminalController` | none |
| `font` | `UIFont` | none |
| `foregroundColor` | `UIColor` | none |
| `backgroundColor` | `UIColor` | none |
| `focusToken` | `Int` | `0` |
| `isVisible` | `Bool` | `true` |
| `isActive` | `Bool` | `true` |
| `onInput` | `((String) -> Void)?` | `nil` |
| `onPaste` | `((String) -> Void)?` | `nil` |
| `onInterrupt` | `(() -> Void)?` | `nil` |
| `onSuspend` | `(() -> Void)?` | `nil` |
| `onResize` | `((Int, Int) -> Void)?` | `nil` |
| `onReady` | `((HtermTerminalController) -> Void)?` | `nil` |
| `onDetach` | `((HtermTerminalController) -> Void)?` | `nil` |
| `onLoadStateChange` | `((Bool) -> Void)?` | `nil` |

`SshTerminalView` leaves out `isVisible`. `ShellTerminalView` and `SshTerminalView` leave out `onLoadStateChange`.

### 6.3 `HtermTerminalContainerView`

I found no use outside `HtermTerminalView.swift`. It appears only as the wrapper's view type, so its members are yours to name.

### 6.4 What this file needs from elsewhere

These stay as they are.

| Name | Where | Use |
|---|---|---|
| `TerminalKeyInputView` | `TerminalInputBridge.swift` | the hidden key view (8.7) |
| `TerminalTabManager.shared.openShellTab(restoreProfileDefaults: Bool = true) -> Int32` | `SshWindowManager.swift` | Cmd-T |
| `TerminalTabManager.shared.closeSelectedTab()` | `SshWindowManager.swift` | Cmd-W |
| `PSCALRuntimeUpdateSessionWindowSize(sessionId, columns, rows)`, as `UInt64, Int32, Int32` | C bridge | grid size to the runtime |
| `pscalIOSSDLModeActive()`, where 0 means inactive | C bridge | 8.5 |
| `tabInitLog(_:)`, `runtimeDebugLog(_:)` | `PscalRuntimeBootstrap.swift` | logging (7.12) |
| `sshResizeLog(_:)` | `TerminalUtils.swift` | logging (7.12) |

The file imports SwiftUI, WebKit, UIKit and Foundation.

---

## 7. The controller's behaviour

One controller owns one web view and one page for its whole life. These are outcomes.

### 7.1 Creation and loading

- N1. `makeOnMainThread()` returns a new controller from any thread. All construction happens on the main thread, and a caller on another thread waits for it.
- N2. `instanceId` is a positive integer, unique per controller, counting up from 1.
- N3. Before the first load the web view has: the scheme handler (9.2) for `pscal-terminal`, the two document-start main-frame globals in 1.5, all eleven message handlers, a frame of 10000 by 10000 points, a non-opaque clear background, and its own scroll view disabled (scrolling, bouncing, content-touch delay and touch cancelling all off, and the pan gesture recogniser disabled).
- N4. Loading the page starts during construction, from `pscal-terminal://terminal/term.html`. The controller is its web view's navigation delegate.
- N5. The controller MUST be free to deallocate. WebKit retains message handlers strongly, so a handler must not retain the controller (9.3). Deallocation removes all eleven handlers, on the main thread even if the last reference goes elsewhere, and stops the memory signals (7.11).

### 7.2 Handling page messages

Section 2 gives each message's meaning. Malformed payloads are ignored, except `resize` (7.7) and `selectionChanged` (where they count as `null`). Scroll, selection, focus and application-cursor messages go to the container currently bound for display (8.3), and do nothing if none is bound.

### 7.3 The load protocol

- N6. On `load`: `isLoaded` becomes true and `onLoaded` runs (every time). `onLoadStateChange(true)` runs only on a change from not loaded.
- N7. Then, in this order: the latest style is applied, the latest focus state is applied, held output is delivered, the size is queried, and any forced grid is applied. Style MUST go before output (R43).

### 7.4 Output queue and flow control

- N8. `enqueueOutput` may be called from any thread, returns promptly and never waits for the page. Empty data is ignored.
- N9. **Backlog cap.** The queue holds at most 2 MiB. On overflow the **oldest** bytes go, `trimCount` rises by one for that call, and the first time per controller an `NSLog` line says so.
- N10. **Delivery.** Delivery happens on the main thread, in order, in chunks of at most 128 KiB before encoding, as `exports.writeB64ForEpoch(<epoch>, "<base64>")`.
- N11. **One at a time.** At most one write script is in flight per controller. The next chunk goes only after the previous call's completion handler runs, whether or not it reported an error. Errors are logged. This completion handler is the flow control, and session classes add their own on top by watching their own byte counts.
- N12. **Holding.** Nothing is delivered until the page is loaded and the host size is known (7.7). Held output MUST go out by itself once both are true, without waiting for more output. See D-9.
- N13. A delivery chain belonging to an older epoch MUST stop as soon as the epoch changes.

### 7.5 Epochs and snapshots

The page's half is in 1.3.

- N14. Native keeps its own epoch, starting at 1. Each write carries the current value.
- N15. `reloadFromSnapshot(data)`: from any thread, and it runs on the main thread (immediately if already there). Raises the epoch, adds one to `reloadCount`, and replaces the whole queue with `data`. Then calls `exports.resetForEpoch(<epoch>)`, whether or not the page is loaded (D-2). Non-empty data is delivered if the page is ready, and otherwise held.
- N16. `discardPendingOutput()`: from any thread, and it runs on the main thread (immediately if already there). Raises the epoch, adds one to `discardCount`, and empties the queue. It tells the page nothing. Session classes call it when detaching, and a snapshot follows on the next attach.

### 7.6 Metrics

- N17. `outputMetrics()` returns the current queue size, whether the page is loaded, whether the host size is known, and the three counters. It may be called from any thread. The counters only go up over a controller's life. See D-8.

### 7.7 Grid size

- N18. **Host size.** The container reports its usable size whenever layout runs. A non-positive width or height counts as 1. The first report, and any later change, makes the controller query the page if it is loaded. Any report may release held output. *See 13.2 T3: a view with no size must not change the terminal's size.*
- N19. **Querying.** Native evaluates the script in 1.3. If queries overlap, only the newest one's answer counts. A valid answer of two numbers runs `onResize(columns, rows)`, but is not forwarded to the runtime. Errors are logged.
- N20. **Queries happen:** at `load`, on the host size change in N18, when a non-zero session binds while the page is loaded, 60 ms after each style application, and when a `resize` message is rejected.
- N21. **`resize` messages.** Accept the object form, or a two-element array. If both values are above 0, native records the size as the grid the page now has, forwards it to the runtime (N22) and runs `onResize`. Otherwise it queries again (D-4).
- N22. **Forwarding to the runtime.** With a bound session, call `PSCALRuntimeUpdateSessionWindowSize` and record the size as the runtime's known size. With session 0, remember the latest size for later instead.
- N23. `setResizeSessionId(_:)` records the session. Zero means unbound and does nothing else. A non-zero value replays a remembered size, unless the runtime's known size is different, in which case the remembered size is dropped. Then, if loaded, it queries the page, so a session that binds late still learns the true size. *[documented]*
- N24. `noteRuntimeSize(columns:rows:)` records the runtime's known size. Non-positive values are ignored. It sends nothing.
- N25. `forceGridSize(columns:rows:)` raises each value to at least 1. A request equal to the last request is ignored. Otherwise it becomes the current request and is applied now if the page is loaded.
- N26. **Applying a forced grid** means `exports.setGridSize(columns, rows)`, skipped if the page's recorded grid already matches. A successful call records that size. The current request is applied again at every `load` and after every style application, so a forced grid wins back after hterm measures a different size.

### 7.8 Style

- N27. Colours are resolved against the web view's current trait collection, so light and dark variants work. They are written as `#RRGGBB` uppercase, each component scaled by 255 and truncated, including greyscale colours. If a colour cannot be read, use `#FFFFFF` for foreground and `#000000` for background.
- N28. The payload is in 1.3, taken from the font's `familyName` and `pointSize`, with `blinkCursor` false and `cursorShape` `"BLOCK"`.
- N29. The latest style is always remembered. It is applied at once if loaded, and otherwise held. It is applied again at each `load`.
- N30. After each application: errors are logged, the size is queried 60 ms later (N20), and the forced grid is applied again (N26).

### 7.9 Focus and input helpers

- N31. The latest focus state is remembered. It is sent through `exports.setFocused` at once if loaded, otherwise held, and sent again at each `load`.
- N32. **After user input,** if loaded: call `exports.setUserGesture()`, and schedule `exports.scrollToBottom()` for the next main-queue turn, at most one pending, and only if still loaded then.
- N33. **Copy,** if loaded: call `exports.copy()`.
- N34. **Moving the page's scroll position** sends `exports.newScrollTop(<y>)` with no loaded check.

### 7.10 Web content crash and recovery

- N35. Recovery starts when the web content process terminates, or when a navigation fails (committed or provisional). Two navigation errors do not count: `NSURLErrorCancelled`, and WebKit's process-terminated error, which the termination callback already handles.
- N36. After such an event: `isLoaded` is false; the record of the page's grid is cleared, so a forced grid is sent again; queued output is **kept**; the latest style and focus are held for re-application; `onLoadStateChange(false)` runs only if it had been loaded.
- N37. The page is loaded again after 1.15 seconds, with at most one reload pending however many events arrive.
- N38. The main tab replays output from its own history when told it is unloaded. Session tabs do not. See D-2.

### 7.11 Memory pressure

- N39. Each controller listens to three signals, because none covers the others *[documented]*:
  - a `DispatchSource` memory-pressure source for warning and critical, on the main queue. On a device this is the first to fire. In the simulator it tracks the Mac's memory, not the app's;
  - `UIApplication.didReceiveMemoryWarningNotification`;
  - `releaseScrollbackRequest`, posted by the App Diagnostics button. It is the only one a tester can trigger in the simulator.
- N40. A critical event calls `exports.releaseMemory(200)`. Everything else calls `exports.releaseMemory(1000)`. If the page is not loaded, it logs that and does nothing.
- N41. **Keep these log lines,** because the docs use them to verify the path. `[Hterm <id>] memory pressure signalled (critical=<true|false>)` goes through `runtimeDebugLog`. `[Hterm <id>] <warning|critical> memory pressure, scrollback <before> -> <after> rows` goes through both `runtimeDebugLog` and `NSLog`, with -1 for a missing count. A failed call goes to `NSLog`.

### 7.12 Debug logging switches

- N42. `static let debugEnabled: Bool` is computed once. If `PSCALI_HERM_DEBUG` is in the environment, it is on unless the value is `"0"`. Otherwise `PSCALI_PTY_OUTPUT_LOG` decides by the same rule. Otherwise it is off. It sets `window.PSCALI_HERM_DEBUG` for the page.
- N43. When it is on: `NSLog` the page load, the `load` message, the first output queued and first chunk sent, and host size changes. The container writes scroll and layout traces to standard error.
- N44. Always on: the page's `log` messages, evaluation errors, navigation resets, the first trim, and a missing page URL all go to `NSLog`.
- N45. Lifecycle events go through `tabInitLog`, which has its own switch, prefixed `Hterm[<id>]` for the controller and `HtermView[<id>]` for the container: creation, page load, load messages, output being held or released, host size, reloads, install and uninstall, attach and detach, active and visible changes.
- N46. Grid events go through `sshResizeLog`, prefixed `[ssh-resize] hterm[<id>]`: size queries and results, forced grids, session binding, and runtime forwarding or deferral.
- N47. Apart from N41, the wording is free. Logging MUST NOT change behaviour or do real work while its switch is off.

---

## 8. The container's behaviour

`HtermTerminalContainerView` is a main-actor `UIView` built from one controller, and it is not opaque.

### 8.1 Structure

- V1. It holds the scroll view from section 5, filling its bounds and resizing with it, and the hidden key view. A tap recogniser that does not cancel touches asks for keyboard focus.
- V2. **Scroll view settings:** no bouncing, vertical indicator on, horizontal off, no content-touch delay, touches not cancellable, non-opaque with a clear background, clips to bounds, and content inset adjustment never.
- V3. **Key view settings:** pinned 1 by 1 point at the bottom-left corner. Clear background, text and tint colours. No scrolling and empty text. Autocorrect, capitalisation, spell checking, smart quotes, smart insert and delete, and smart dashes all off. Dark keyboard. Both input-assistant button groups empty. Input starts disabled until the display state is known.

### 8.2 On screen versus has the keyboard

**This split is a requirement.** Workspace shows several terminals at once. Each of its windows counts as on screen, including one fully covered by another.

- V4. There are two independent flags, `isVisible` and `isActive`, both starting true. In the tab bar, the selected tab has both set. In Workspace (`WorkspaceTerminalTabs.swift`), each window's selected tab has `isVisible`, and other tabs in that window do not. Only the focused window's selected tab has `isActive`, and with the bare desktop focused, none does.
- V5. **On screen, without the keyboard:** the web view stays attached and sized, output keeps being displayed, and scroll sync keeps working. The key view does not take first responder.
- V6. **`isActive` false:** the key view's `inputEnabled` is false, any waiting focus request is dropped, the page is told it is unfocused, and the key view gives up first responder.
- V7. `inputEnabled` always equals `isActive`.
- V8. **`isVisible` false:** the web view is removed and the container stops being the display target. On becoming true while the page is loaded, it is installed again and the host size is re-reported.
- V9. Setting the same values again MUST have no other effect, because SwiftUI does this on every update.

### 8.3 Installing the web view

- V10. "Displayed" means on screen, in a window, and that window is the key window. The web view is installed exactly while displayed, **whether or not the page has loaded**. Otherwise startup can hang: WebKit may hold off loading a page whose view is not in a window. *[documented]*
- V11. **Installing** takes the web view from any previous parent, fills the scroll view's bounds with resizing on, re-applies the web view settings in N3 (apart from the frame), sets it as the scroll view's content view and adds it as a subview. It puts it in position and reports the host size.
- V12. **Removing** takes it out only if it is still this container's subview, and clears the content view.
- V13. **Binding.** While displayed, this container is the controller's display target (7.2). On leaving, it unbinds only if it is still the current target, since another container may have taken over the same controller.
- V14. **Layout.** On every layout pass: a hosted web view takes the scroll view's size and is put back in position; the host size is reported from the scroll view's bounds (even if not hosted); the offset is clamped (8.10); and displayed state is re-evaluated.

### 8.4 Window attach and detach callbacks

- V14a. A notification that a window became or stopped being key is handled while it is being delivered, on the main queue. It is never kept for later, and its object isn't retained past that call: an SDL window can be gone a moment afterwards, and a device crash report points at exactly this.
- V15. The wrapper supplies an attach and a detach callback. Attach runs when the view gains a window, and detach when it loses one, never twice in a row. Detach also runs on deallocation if attached. A waiting focus request is retried on attach. The callbacks may be replaced at any time, and the newest ones are the ones used.

### 8.5 First-responder rules

- V16. The key view may take first responder only when **all** of these hold:
  - `isActive` is true, and the view is in a window;
  - the app's state is active;
  - `pscalIOSSDLModeActive()` is 0;
  - no SDL window is showing. That means no non-hidden window, in any connected window scene, whose class name contains both `sdl` and `window`, ignoring case;
  - the terminal is on screen, and either its window is the key window or no other window in its scene is. iPad needs the second case: a terminal there can join its window before that window is key, and the user should not have to tap to get a keyboard. *[documented]*
- V17. **A request while not allowed** is remembered. It is retried when the view moves to a window, gains a window, becomes displayed, or the page loads.
- V18. **A request while allowed:** if the key view is already first responder, the request is satisfied. If taking first responder fails, the request stays waiting and is retried after 1.05 seconds, with at most one retry pending. Success cancels any waiting retry.
- V19. **Requests come from:** a tap, a change of `focusToken`, and the page's `focus` message. The `.terminalInputFocusRequested` notification is not handled here today.

### 8.6 What the page is told about focus

- V20. The page counts as focused when the view's window is the key window, `isActive` is true and it is on screen. Otherwise the page is told unfocused and the key view gives up first responder. This is worked out when the view moves to a window, when its window's key status changes, and on the page's `syncFocus` message.
- V21. The key view's own first-responder changes (`onFocusChange`) are also sent to the page.
- V22. **Key-window notifications:** only this view's own window counts. If that window resigns key while the app is active and no other window in its scene is key, the notification is ignored, because it is transient. *[inferred]*
- V23. **Changes in displayed state:** on leaving it, the key view gives up first responder and the web view is removed. On entering it, the web view is installed and a waiting focus request is retried.
- V24. **When the page's load state changes:** input enablement is updated. On loaded, the web view is installed if displayed, the host size is reported and a waiting focus request is retried.

### 8.7 Key view wiring

Refreshed on every SwiftUI update, so the newest callbacks are always used.

| `TerminalKeyInputView` member | Connects to |
|---|---|
| `onInput` | the controller's input callback, which runs the wrapper's `onInput` and then N32 |
| `onPaste` | the wrapper's `onPaste`, then N32 |
| `onCopy` | N33 |
| `onInterrupt`, `onSuspend` | the wrapper's callbacks |
| `onCloseTab` | `TerminalTabManager.shared.closeSelectedTab()` |
| `onNewTab` | `TerminalTabManager.shared.openShellTab()`, ignoring the result |
| `onFocusChange` | V21 |
| `inputEnabled` | V7 |
| `applicationCursorEnabled` | the latest value from `propUpdate` |

### 8.8 The selection menu

Runs on the next main-queue turn after a `selectionChanged` message. See D-3 for when that message fires today.

- V25. **For a rectangle:** if it equals the last one and the menu is still showing, nothing happens. Otherwise the key view gives up first responder, the web view takes it, and the menu shows from the web view at the rectangle grown by 4 points on each side and clipped to the web view's bounds. If clipping leaves nothing, use the grown rectangle unclipped. Use `UIMenuController.shared`.
- V26. **For `null`:** only if this container showed the menu, it hides it, forgets the rectangle and, if `isActive`, gives first responder back to the key view.

### 8.9 Copy and paste on the web view

The web view is a `WKWebView` subclass that can always become first responder.

- V27. Copy, Cut and Select All are always offered. Paste is offered only when the pasteboard has strings. Other actions keep WebKit's default.
- V28. Copy and Cut run the copy callback (N33) if one is set, and otherwise fall back to WebKit's default.
- V29. Paste with an empty or missing pasteboard string does nothing. Otherwise it runs the paste callback with the text (the wrapper's `onPaste`, then N32) if one is set, and otherwise falls back to WebKit's default.
- V30. Both callbacks are refreshed on every SwiftUI update.

### 8.10 Scroll sync

- V31. **Height from the page:** ignored unless the web view is installed. A non-finite or negative height counts as 0. The content size becomes the scroll view's width (or the larger of its current content width and 1, if the bounds have no width) by that height. Then the offset is clamped.
- V32. **Position from the page:** ignored unless installed, or if non-finite. Clamped between 0 and content height minus bounds height. A change under 0.5 is ignored. The move is not animated and MUST NOT be sent back to the page.
- V33. **User scrolling:** each scroll the user causes sends the new vertical offset to the page (N34). Moves made because of V32 or V34 MUST NOT be sent.
- V34. **Clamping** keeps the offset in range on both axes. If it is already within 0.5, only the content view's position is refreshed. Otherwise the offset moves without being sent, and then the position is refreshed.

### 8.11 Debug output

See N43 and N45.

---

## 9. The other types in the file

### 9.1 `HtermTerminalView`

The signature is in 6.2.

- W1. **The controller is fixed for the view's life.** The controller given when the view is first created is the one used from then on.
- W2. **On creation and on each update,** all of the following apply: the container's background becomes `backgroundColor`; all callbacks are connected as below; the input callbacks in 8.7 are refreshed; the flags in 8.2 are applied; the style in 7.8 is applied; the attach and detach callbacks are refreshed; the page's load state is passed to the container (V24).
- W3. `onInput` runs the caller's callback and then N32. `onResize` is passed straight through. `onLoadStateChange` tells the bound container first, then runs the caller's callback.
- W4. `onReady(controller)` runs as the attach callback, and `onDetach(controller)` as the detach callback (V15).
- W5. **Focus token.** The baseline is 0. A `focusToken` different from the last seen value, including a non-zero value at creation, requests keyboard focus once.

### 9.2 The URL scheme handler

- W6. One shared instance serves the `pscal-terminal` scheme for all controllers.
- W7. The resource is the URL's last path component, or `term.html` if that is empty. Only these four names are served: `term.html` (`text/html`), `term.css` (`text/css`), `term.js` and `hterm_all.js` (`application/javascript`). All use the text encoding `utf-8`.
- W8. Files come from the `TerminalWeb` subdirectory of the app bundle. They may be cached in memory, safely across threads.
- W9. A missing URL fails with `NSURLErrorBadURL`. Any other name, or an unreadable file, fails with `NSURLErrorFileDoesNotExist`, with a message naming the resource. Stopping a task needs no action.

### 9.3 The weak message bridge

- W10. Whatever is registered with `WKUserContentController` MUST hold the controller weakly and pass messages to it, because WebKit retains handlers strongly (N5). Once the controller is gone, messages are dropped.

---

## 10. Test ideas

**Harness.** Behaviour needs real WebKit, because hterm builds its screen in an iframe and needs layout. *[documented]* Serve `ios/Sources/App/TerminalWeb/` over HTTP from a page that stubs `window.webkit.messageHandlers` for the eleven names and records what arrives, give `#terminal` an explicit pixel size, then call `exports.*` and read `term.*`. Rows live in `term.scrollPort_.getDocument()`, not the top-level document. Run anything heavy, such as builds and simulators, where the project's rules say to.

**Comparison.** The strongest check available to you is differential: drive the current app build and the new one the same way and compare what the stub or the screen shows.

**Interface (1, 2)**
- After `load`, every function in 1.3 and 1.4 exists.
- `load` arrives exactly once, followed by `syncFocus`. No messages use a name outside the eleven.
- `reflowAndGetSize` and `getSize` return two numbers. `releaseMemory` returns two numbers.
- `evaluateJavaScript` of each function reports no "unsupported type" error.

**Startup (3.1, 3.2, 3.10)**
- Before the first `updateStyle`, a screenshot shows nothing but what is behind the web view, even after a write.
- No `audio` element exists in either document.
- Line drawing works: `printf '\033(0lqqk\033(B\n'` draws a box corner and line, not letters.

**Output (3.3)**
- Split `é` (0xC3 0xA9) across two `writeB64ForEpoch` calls: one character renders.
- Split an escape sequence across two calls: it still takes effect.
- A write with a stale epoch shows nothing. After `resetForEpoch(n)`, epoch `n` writes show and `n-1` writes do not.
- At the bottom, output keeps the view at the bottom. Scrolled back, output leaves the view on the same content.
- A large startup burst paints every row. Compare `term.getRowText()` with what is on screen.

**Input (3.4)**
- `printf '\033[6n'`: `sendInput` carries a cursor position report.
- Tab and Shift-Tab with the web view focused give `\t` and `ESC [ Z`, and DOM focus stays on the screen. Ctrl-Tab posts nothing.
- A paste does not pass through the page: no `sendInput` for it. A paste reaches the program exactly once.

**Resize (3.5)**
- `setGridSize(100, 30)`: `getSize` returns `[100, 30]` and `resize` arrives with those values.
- `setGridSize(NaN, 5)` does nothing. `setGridSize(0.5, -3)` gives 1 by 1.
- A larger `fontSize` gives fewer columns, and `resize` reports it.
- Rotate the device, and run `stty size` before and after.

**Scroll (3.6, 5)**
- After more than a screen of output, `newScrollHeight` grows, and the value equals the scroll area's style height.
- `newScrollTop(y)` posts no `newScrollTop` back.
- Dragging in the app scrolls history, the indicator tracks and the text stays in place on screen.
- Long-press still selects text after touch scrolling has been used.

**Focus (3.7)**
- With the key view holding first responder, the cursor looks focused.
- `setFocused(false)` makes it look unfocused. `setFocused(true)` twice gives at most one `syncFocus`.
- Tapping the terminal brings up the native keyboard, and never WebKit's. No web input accessory appears.

**Selection and links (3.8, 3.9)**
- Select text, then copy from the menu: the pasteboard holds the selected text, with no overlay. Selecting alone leaves the pasteboard alone.
- Record whether `selectionChanged` fires. See D-3.
- `printf '\033]8;;https://example.com\033\\link\033]8;;\033\\\n'`: the text is underlined, and activating it posts `openLink`.

**Scrollback (3.11)**
- 200,000 lines: `scrollbackRowCount` settles at 5000 plus at most the 256-row trim slack.
- Alternate-screen output adds nothing, and primary scrollback survives the round trip.
- `releaseMemory(1000)` returns `[n, 1000]` with the limit still 5000. `releaseMemory(0)` returns `[n, 0]`, also with the limit still 5000. `releaseMemory("x")` behaves like 0.
- Rendered rows still match `term.getRowText()` while scrolled back after a trim, and `term.scrollPort_.invalidate()` does not throw.
- In the app, the "Release Terminal Scrollback" button in App Diagnostics writes a line like `[Hterm 1] warning memory pressure, scrollback 5178 -> 1000 rows` to `Documents/var/log/pscal_runtime.log`. The simulator cannot be made to deliver the other two pressure signals on demand.

**Colour and modes (3.12, 3.13)**
- `printf '\033]11;?\007'` as the first thing a program does: the reply carries the real background colour. Repeat for 10 and 12, and the chained form.
- `printf '\033[?1h'` posts `applicationCursor` true, and arrow keys then send `ESC O A`. `printf '\033[?1l'` reverses it.
- `printf '\033[?2004h'`, then paste into `cat -v`: the paste is wrapped. The stub saw no bracketed-paste property.

**Recovery (3.14)**
- Kill the web content process: within about 2 seconds the terminal returns with its style, and `load` was posted again. Do this on the main tab and on a second tab, and compare with the current build (D-2).

**HTML and CSS (4)**
- No pinch zoom. No bounce or scrollbar from the page itself.
- `Tests/run_ios_terminalweb_tests.sh` passes.

**Scroll view on its own (5)**
- With a content view and a 10000-point `contentSize`, change `contentOffset`: the view's position relative to the visible area does not change, and its size does not change.
- An external delegate's `scrollViewDidScroll` sees the content view already moved.
- Read back `delegate`. Assign `nil` and scroll: tracking still works and nothing crashes.
- `contentView = nil`, then `syncContentViewPosition()`: nothing happens.
- A delegate that implements `scrollViewWillBeginDragging` gets it.
- Release the owner: the scroll view and the delegate are both freed.

**Swift surface (6)**
- The app builds with no change to any other Swift file. This is the check that matters most for section 6.

**Controller (7)**
- Queue more than 2 MiB before the page loads: `pendingBytes` stays at 2 MiB or below, `trimCount` rises and the newest bytes are what show.
- While a large output runs, no more than one write script is in flight, and the output is byte-for-byte correct: `seq 1 200000 | md5` against a host run, or compare `term.getRowText()`.
- Output queued before the web view has a host size appears by itself once it does, with no further output.
- Re-attach a session tab: `reloadCount` rises, and the screen matches the session's state.
- Close a tab: the controller deallocates (use a weak reference or the allocations tool), and later memory signals do not reach it.
- Kill the web content process: `onLoadStateChange(false)` and then `true` fire, style and focus return, a forced grid is re-sent, and only one reload happens.
- The `[TermMetrics]` log line still reports all its fields.

**Grid (7.7)**
- Start a shell, resize and rotate: `stty size` always matches the rendered grid and the session.
- Start ssh with a window size set before the session binds: the remembered size arrives after binding, and is dropped if the runtime already has another.

**Debug switches (7.12)**
- With `PSCALI_HERM_DEBUG=1`, `window.PSCALI_HERM_DEBUG` is true and the outline shows. With `=0`, or unset, neither.
- With only `PSCALI_PTY_OUTPUT_LOG=1`, debug mode is on.

**On screen versus keyboard (8.2)**
- Launch with `PSCALI_WORKSPACE_TEST=1` and drive `ios/Tools/workspace_test.py`. Open two windows: `dump` shows both terminals with `webAttached` and `loaded` true, one window focused, and `keyInputFocused` true.
- Send output to the window behind (`type <tab> <text>`): it appears, with the other keeping the keyboard. Move focus: the keyboard follows and neither web view detaches.
- `focus-desktop`: `keyInputFocused` goes false, and both terminals stay attached.
- With two tabs in one window, `select-tab` moves `webAttached` to the selected tab. The other tab's web view detaches, and its output is there on return.
- Leave Workspace, and switch tabs in the tab bar: the same holds.
- Bring up the keyboard in Workspace: the window's terminal gets a smaller grid, and `stty size` agrees.

**First responder (8.5, 8.6)**
- Run an SDL program: the terminal does not take the keyboard. When it ends, typing works.
- Background and foreground the app: the keyboard comes back without a tap if the terminal is active.
- iPad with a second window: only the key window's terminal gets input. Bring up a fresh tab, and the keyboard appears with no extra tap.

**Selection menu, copy and paste (8.8, 8.9)**
- Cmd-C with a selection copies it. Cmd-V pastes once. Paste is not offered with an empty pasteboard.
- If the menu path fires (D-3): the keyboard goes away while it shows and returns when the selection clears.

**Scheme handler (9.2)**
- A page request for an unknown file fails. App Diagnostics' "Terminal web assets" check passes.

---

## 11. Discrepancies and decisions

All of these came from reading, and **none has been confirmed by running the app**. The default for each is to match the current behaviour described here. The coordinator may override any of them.

**D-1. hterm's detected keystrokes are dropped.**
hterm calls `io.onVTKeystroke` (lowercase s). *[hterm, lines 17923, 18548]* The current page assigns a differently capitalised property that hterm does not read, so hterm's default runs: it logs and drops the keystroke. This matters only when the web view holds first responder and a hardware key is pressed, for example while the selection menu is up. Tab works anyway through R12. The evident intent was to forward them. **Default: not forwarded.** The likely fix is to route `onVTKeystroke` to `sendInput`.

**D-2. The page's epoch can fall out of step with native's, which drops all output.**
Native's epoch only goes up, and the page's starts at 1 on each load. There are two ways they diverge:
- *A reset before ready.* `reloadFromSnapshot` raises native's epoch and calls `resetForEpoch` without checking that the page is loaded. Before ready, that call fails. Later writes carry the new epoch while the page holds 1.
- *A reload.* After the web content process dies, native's epoch stays where it was and the page returns to 1.

In either case every write to that tab is silently dropped until the next `resetForEpoch`. Session tabs (shell and ssh) use this path. The main tab never changes its epoch from 1, so it should be unaffected. **Default: as described, epoch starts at 1.** Possible fixes: the page adopts the first epoch it is given after a fresh load, or native re-sends its epoch at each `load`. This could lose whole tabs' output, so **please look at this one first**.

**D-3. Selection is watched on the wrong document.**
See R29. The current page listens for `selectionchange`, and tests for a selection, on the top-level document, while hterm's selection is in the iframe. So `selectionChanged` probably never fires today, and `focus` probably fires on every press. Native's edit-menu path (moving first responder and showing the menu) may therefore be dormant, with the system's own callout doing the work. Turning it on would change what the user sees. **Default: the top-level document, as now.** Measure this on the current build before changing it.

**D-4. A `resize` with a non-positive size can spin.**
Native answers such a message by re-querying, and the re-query posts `resize` again. If the grid were ever 0, that repeats forever. It looks unreachable in normal use, since hterm starts at 80 by 24. **The page MAY decline to post non-positive sizes**, as native's other paths cover it. This is the one deviation allowed by default.

**D-5. A reset leaves scrollback in place.**
`resetForEpoch` is a full hterm reset, which clears both screens but not `scrollbackRows_`. Native then replays a snapshot that includes scrollback. So each re-attach of a session tab may add a duplicate copy of up to 400 rows of history. **Default: as now, with no extra clearing.** Compare by re-attaching a tab several times.

**D-6. Re-installing while scrolled back may displace the web view.**
On install, the container sets the web view's frame to the scroll view's `bounds`, and the origin of `bounds` equals the current offset. By S3 that becomes the base position, and the tracked origin is then base plus offset, about twice the offset. So after switching away from a scrolled-back tab and returning, the web view may sit off-screen until something resets it. **Default: S3 and V11 as written.** Treating the base as the frame origin minus the current offset would fix it. Test: scroll back, switch tabs, switch back.

**D-7. `updateStyle` runs on every SwiftUI update.**
Each call causes three reflows and at least three `resize` messages. It is not a defect in the page. You MAY skip work when the style is unchanged, but only if a later font or layout change is still measured correctly, since native relies on the re-measure at `load`. **Default: do the full work each time.**

**D-8. `outputMetrics()` can deadlock.**
Called off the main thread, it waits for the main thread to read two flags. Session classes call it on their output queue, and `terminalBufferMetrics()` waits on that same queue, and App Diagnostics calls that on the main actor. So the two could wait on each other. **You MAY read those flags without blocking the main thread**, for example under a lock. The values are for metrics only. This is an allowed deviation.

**D-9. Held output can get stuck.**
Today, if a snapshot arrives while the page is loaded but the host size is not yet known, held output can stay held until the next `load`, because a later host size report or new output does not restart delivery. N12 requires it to go out, so a correct implementation fixes this. This is an allowed deviation.

**D-10. Repeating a forced grid is ignored, even after the grid changed.**
N25 compares a request with the last *request*, not the current grid. So a repeat does nothing until the next style application re-asserts it (N26). Since style is applied on every SwiftUI update, this rarely shows. **Default: as described.**

---

## 12. What could not be determined

This work had file reading only. Shell commands were refused in this session, so:

- **Git history of `term.js` was not read.** The reasons here come from `Docs/ios_terminal_scrollback.md`, `Tests/run_ios_terminalweb_tests.sh`, and comments in the Swift and in `hterm_all.js`. Reasons tagged *[inferred]* might be stated in commit messages.
- **No grep was run. Section 6 comes from reading files by eye.**
  - Read in full, or for the relevant parts, and included in section 6: `PscalRuntimeBootstrap`, `ShellRuntimeSession`, `SshRuntimeSession`, `TerminalView`, `ShellTerminalView`, `SshTerminalView`, `WorkspaceTestHooks`, `AppDiagnosticsView`, `TerminalSessionMetrics`.
  - Read in full, with no use of these types found: `EditorWindowManager`, `SshWindowManager`, `TerminalRootViewController`, `TerminalRenderer`, `TerminalSelection`, `TerminalSettingsView`, `TerminalUtils`, `TerminalGeometry`, `TerminalGeometryHelper`, `TerminalFontSettings`, `KeyboardAwareHostingController`, `PathTruncation`, `RuntimeAssetInstaller`, `PscalApp`, `WorkspaceViewController`, `WorkspaceWindowView`, `WorkspaceTerminalTabs`.
  - Directories could not be listed, so **another Swift file in `ios/Sources/App` could exist that nothing here names**. A compile, or the grep in the coordinator's hands, will reveal anything missed.
  - Not read: `TerminalBuffer.swift`, most of `TerminalInputBridge.swift`, `ios/Sources/Bridge`, `ios/Tools` (including `app_smoke_test.py` and `workspace_test.py`), and most of `Tests`.
- **`TerminalBuffer` also has a status-report responder** and sees the same output as hterm, so a program's status query might be answered twice. That would be existing behaviour, and it would show up in the tests in section 10.
- **The source was changing during this work.** `HtermTerminalView.swift` and `TerminalView.swift` changed while they were being read, and this describes the later versions, including uncommitted changes. Check for further changes before finishing.
- **Nothing here was checked by running the app.**

## 13. The page is the terminal hardware

Added 2026-11-04. The owner's design rule, in their words: "In terms of how things should work, exsh should iOS/iPadOS PSCAL should always look like Posix/Linux from an API perspective. The VM is really the kernel in that version of PSCAL." The kernel side of this is section 8 of `tty-spec.md`. This section is what it asks of the page and its host.

### 13.1 The model

The page and its Swift host are the screen and keyboard at the master end of a pty. They do what a terminal does on Linux and nothing else: they send key bytes, draw output and report a window size. They know nothing of termios, sessions, process groups or signals. Terminal *emulation* is hterm's job and stays as this document describes.

### 13.2 What that requires

- **T1. A control key is a byte.** `onInterrupt` and `onSuspend` must send 0x03 and 0x1A as key input, in order with what was typed before them, on every route. The line discipline decides what they mean, so `stty -isig`, a remapped `VINTR`, or `ssh` in raw mode all work. Today Ctrl-C does this, but the host's suspend path signals the session directly with `SIGTSTP` and uses the byte only as a fallback, which is a bug. Those two paths are in `PscalRuntimeBootstrap.swift`, outside this replacement, and should be fixed with them.
- **T2. Nothing outside the kernel sends a signal to a program.** The host doesn't send `SIGWINCH` or `SIGINT` itself. Size goes through the runtime's window-size call, and the signal follows from the kernel's rules (`tty-spec.md` L25). *Open, outside this replacement: `PSCALRuntime.mm`'s window-size paths still `pthread_kill` a real `SIGWINCH` at the shell's thread, and closing a tab sends `SIGINT` through `requestClose`, where `tty-spec.md` L21's hang-up belongs. `vprocSigactionShim` says what depends on the wake: it mirrors `SIGWINCH` handlers to the host so that this signal wakes ssh's client loop. It can go once `tty-spec.md` L10 has signals waking blocked calls.*
- **T3. A view with no size leaves the terminal's size alone.** A hidden, detached or zero-sized view isn't a resize. N18's "counts as 1" must not reach the runtime as a 1×1 window: today it does, and the kernel layer clamps it, so a shell briefly sees 10 columns by 4 rows at launch and when a view attaches. A real terminal keeps its size while its window is hidden, and a program keeps running at that size. The query in N20 waits for a usable size.
- **T4. A resize that changes nothing isn't sent.** The host compares with the runtime's known size (N22, N24) before calling it, so re-attaching a view or switching tabs doesn't repeat one.
- **T5. Flow control is the kernel's.** Ctrl-S and Ctrl-Q are ordinary key bytes here. When the kernel honours `IXON` (`tty-spec.md` L6), output stops because the kernel stopped it. The page's own back-pressure (7.4) is a separate matter between the host and the page, and never consumes a key or changes what a program sees.
- **T6. A hang-up is the end of a terminal, not an error.** When the session's master ends, the page shows what it already has. The host's reader must treat a master read of `EIO`, as well as 0, as the end of output, and must deliver what was queued before it (`tty-spec.md` L24).
- **T7. A window's key notifications are handled during the post.** Never keep the notification's object across an async hop such as a `Task` or a dispatch. A window released while it is key posts its resign notification from its own dealloc, so the object is good only until the post returns. Reading it later was a real crash on the iPad. Copy out what you need, by value, before leaving the handler. *Added from the SDL crash work.*
- **T9. The controller offers `scheduleScrollToBottom()`,** which `TerminalTabManager.scrollSelectedToBottom()` on `main` calls (umbrella `568c8d0a`) when the keyboard shows or hides. It brings the prompt back into view and sends no input to the terminal. It replaced the app typing a space and a delete into the selected tab, which a running program received as keys. *Added from the SDL crash work.*
- **T8. The grid has one source: the size measured from the view.** A burst of layout changes settles on the measured size, with no feedback loop between the page, the host and the runtime, and the last measurement wins rather than the last write. In the app before this rewrite, each SDL window opening or closing wrote the grid up to 276 times from competing sources (120x50, 114x70 and 152x4 among them), nothing re-measured afterwards, and one simulator run left the grid at the old size after a turn to landscape. So: re-measure after a rotation and after a burst has quietened, and a terminal reset re-measures too. A value the page reports that the view's measurement doesn't support must not stick. *Added from the SDL crash work. That session hasn't shown this is the iPad's geometry bug, but the requirement stands either way.*

### 13.3 What it doesn't change

Workspace's windows, tabs, focus and the rest of the UI are not part of the terminal and aren't affected. Nor is anything in sections 1 to 12 not named above.
