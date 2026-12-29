# PSCAL for macOS: plan for a native Mac app with the iOS GUI

Status: being built, 2026-12-25. The work landed on `main` on
2026-12-24, in this repository and in pscal-core, exsh, rea, pascal, clike, aether and
smallclue. Every question to the owner is answered.
Phases 1 to 5 and Workspace are done, and phase 6 waits for the owner's steps. The
results, and what they changed in this plan, are in sections 10 to 18.

## Owner's decisions (2026-12-17)

| # | Question | Answer |
|---|---|---|
| 1 | Catalyst or fully native? | **Fully native** macOS app |
| 2 | Intel Macs? | Ideally yes: universal binary (arm64 + x86_64) |
| 3 | A tab that runs the Mac's own shell, outside the VM? | **Yes** |
| 4 | Where `~` is | **The same as on iPad**: the app's own private home |
| 5 | Mac App Store, direct download, or both | **Both** (section 6) |
| 6 | Universal purchase | Yes, one listing with iOS; the app is free |
| 7 | Offer the iPad build on Apple-silicon Macs meanwhile? | **No** |
| 8 | First Mac release without micro? | **No**: micro must be in it |
| 9 | Timing | **Alongside** the iOS App Store work |
| 10 | Workspace in the first Mac release? | **Yes**: no Mac release without Workspace |
| 11 | Oldest macOS | **macOS 13 Ventura** |
| 12 | Developer ID certificate | **Yes**: the owner sets it up when distribution comes |
| 13 | Compiler education (added 2026-12-22) | **Yes**: an integrated disassembler, and tools that show each step from source code to bytecode to execution (section 2, "Code Explorer") |

## Summary

Build a **second app target, `PscalMac`, for the macOS SDK**: SwiftUI for the
app shell and settings, AppKit for everything the iOS app does in UIKit
(terminal host view, Workspace, extra windows). It looks and behaves like the
iPad app, but it's a real Mac app: real windows, a menu bar, Mac keyboard
handling.

Three things keep this from being a second app written from scratch:

1. **The C runtime is shared unchanged.** The VM, the frontends, exsh,
   smallclue and the vproc layer are built for macOS in the same "iOS flavour"
   the app uses (`-DPSCAL_FORCE_IOS=ON`). That flavour already runs on macOS
   today, as `Tests/run_exsh_ios_host_tests.sh` and `Tests/ios_host_statics.sh`
   show. Programs see exactly what they see on iPad.
2. **The terminal itself is shared.** The terminal is hterm in a web view
   (`TerminalWeb/term.html`, `term.js`, `term.css`), and `WKWebView` exists on
   macOS. The terminal looks identical on both. Its controller, the tab manager
   and the SwiftUI around it are shared too (`HtermTerminalController.swift`,
   `SshWindowManager.swift`); only the native host view is rewritten.
3. **About a third of the Swift has no UIKit in it** (runtime sessions, the
   bootstrap, asset installer, audio engine, file service, MotePad store, audio
   library, metrics) and goes into both targets as it is.

Rough size: the first Mac release needs Workspace (decision 10), so it comes at
full parity, in about 4–6 months. An internal build with terminal tabs, SDL
windows, ssh and the host shell tab is usable for testing after about 8–10
weeks, and Workspace starts early so it isn't left to the end. The details are
in section 8.

## 1. What exists today

| Piece | Where | Mac relevance |
|---|---|---|
| App entry | `ios/Sources/App/PscalApp.swift` | SwiftUI `App` + `UIApplicationDelegateAdaptor`; a Mac version is a new small file |
| Terminal page | `TerminalWeb/` (hterm) | **shared**, unchanged |
| Terminal host | `HtermTerminalView.swift` (1,700 lines), `TerminalInputBridge.swift` (1,067), `TerminalRenderer.swift`, `TerminalNativeTextView.swift`, `TerminalSelection.swift` | UIKit: `UIScrollView` container, hidden `UITextView` for keys; rewritten in AppKit |
| Workspace | `WorkspaceViewController.swift` and about 20 `Workspace*.swift` files (about 15,000 lines) | UIKit views and controllers; rewritten in AppKit, models and theme kept |
| Extra windows | `EditorWindowManager.swift`, `SshWindowManager.swift` | the first is a `UIScene` session, off in the builds that ship; the second is the tabs, and ssh is one of them |
| Bridge | `ios/Sources/Bridge/PSCALRuntime.mm` (3,433 lines), `PSCALInterpose.c` | the runtime half is shared; the `UIWindow`/SDL focus half (from about line 2550) is iOS-only |
| SDL | vendored SDL 2.32.10, with PSCAL patches only in `src/video/uikit` | macOS uses SDL's Cocoa backend; the uikit patches don't apply there |
| SDL threading | `components/pscal-core/src/backend_ast/sdl_ios_dispatch.h` | SDL builtins run on the main queue under `PSCAL_TARGET_IOS`; Cocoa needs the same, so it carries over |
| 3D | `graphics_3d_backend_ios.c` | already the default on macOS (Metal via the SDL renderer, memory `apple-3d-metal-frame-path`) |
| vproc | `components/pscal-core/src/runtime/vproc/` (about 22,600 lines) | shared; `vproc_shim.h` remaps about 90 libc calls whenever `PSCAL_TARGET_IOS` is set |
| micro | Go c-archive (`ios/Tools/build_micro_embed_archive.sh` takes `--goos ios\|darwin`) | Go supports `darwin/arm64` and `darwin/amd64` natively, so micro needs no special trick on a native Mac target |
| Libraries | CMake `pscal_*_static`, SDL2 static, vendored OpenSSL, curl, OpenSSH, libgit2 | rebuilt for the macOS SDK |
| Tests | `ios/Tools/app_smoke_test.py`, `workspace_test.py`, `PscalAppUITests`, `ios/KeyTests`, `Tests/run_ios_*` | adapt; see section 7 |
| CI | `.github/workflows/ci.yml:305` builds the iOS app for the simulator | add a macOS app build job |

The leftovers of an earlier Mac Catalyst attempt are gone (phase 1): its CMake
switch, build script, project settings, entitlements and Swift branches. A few
`TARGET_OS_MACCATALYST` tests stay in shared C, where `PSCAL_TARGET_IOS` already
decides.

### How much Swift is UI

Lines in `ios/Sources/App` (about 36,000 in all), sorted by how much of each
file touches UIKit:

- **No or almost no UIKit (about 9,500 lines), shared as is or with a few `#if`:**
  `PscalRuntimeBootstrap` (2,841, has 31 UIKit lines to split off),
  `RuntimeAssetInstaller` (1,360), `WorkspaceAudioEngine` (1,356, `AVAudioSession`
  is iOS-only), `ShellRuntimeSession`, `SshRuntimeSession`, `WorkspaceFileService`,
  `WorkspaceMotePadStore`, `WorkspaceAudioLibrary`, `TerminalSessionMetrics`,
  `TerminalUtils`, `TerminalGeometry*`, `PathTruncation`, `WorkspaceBridge`,
  `WorkspaceTestHooks`.
- **Mixed (about 5,500 lines), model shared, view split:** `TerminalBuffer`
  (1,884), `TerminalFontSettings`, `WorkspaceTheme`, `SshWindowManager` (session
  logic shared; window and picker code per platform).
- **SwiftUI views (about 2,300 lines), mostly shared:** `TerminalSettingsView`,
  `AppDiagnosticsView`, `TerminalView`, `ShellTerminalView`, `SshTerminalView`;
  the `UIColor`/`UIFont` uses go through a small typealias layer.
- **UIKit views and controllers (about 19,000 lines), rewritten in AppKit:**
  Workspace (controller, window view, applet kit and the applets), the terminal
  host and input, `EditorWindowManager`, `TerminalRootViewController`.

## 2. Architecture

### Targets and code sharing

- One Xcode project (`ios/PSCAL.xcodeproj`; renaming the folder is optional),
  two app targets: `PSCALApp` (iOS/iPadOS, unchanged; scheme `PscalApp`) and
  `PscalMac` (macOS).
- **Shared code goes in by target membership, not by moving files.** A
  platform-neutral file is a member of both targets. That keeps the churn in
  iOS files small while the iOS App Store work goes on (decision 9). A local
  Swift package (`PscalShared`) can come later, once the split has settled.
- A small `Platform.swift` gives the shared code `PlatformColor`,
  `PlatformFont`, `PlatformImage` and `PlatformPasteboard` (`UIColor`/`NSColor`
  and so on), which removes most `#if os(...)` from shared files.
- Mac-only files live in `ios/Sources/Mac/` (or a renamed `apple/Mac/`), with the
  Mac host view, Workspace port, window controllers and menus.
- The bridge is `PSCALRuntime.mm` (shared: start the shell, output pump, tty
  callbacks) and `PSCALPlatform.h`, implemented by `PSCALPlatformUIKit.mm` (SDL
  window tracking, key-window guards, the escape gesture, clipboard) and
  `PSCALPlatformAppKit.mm` (the app's folder, clipboard, bringing windows
  forward, and SDL's keys, section 10).

### The terminal on the Mac

- `HtermMacView`: an `NSView` that hosts the same `WKWebView`, loads the same
  page through the same custom URL scheme, and uses the same message-handler
  protocol (`term.js` posts to `window.webkit.messageHandlers`).
- Keys: on iOS, `term.js` leaves hterm's own keyboard handler off and keys
  arrive through the hidden text view. On the Mac, an `NSView` subclass that
  implements `keyDown` and `NSTextInputClient` (for dead keys, input methods and
  emoji) feeds the same bytes to the session. Mac specifics: Option as Meta
  (setting), Cmd shortcuts reserved for menus, function keys, Home/End/PgUp/PgDn.
- Selection, copy and paste use `NSPasteboard`; the context menu becomes a
  right-click `NSMenu`.
- Window resize feeds the grid size to vproc's tty exactly as iOS does
  (SIGWINCH on the session).

### Windows, tabs and menus

- Main window: the same tab bar UI as iPad (`TerminalTabsRootView`'s layout,
  drawn in SwiftUI, so most of it is shared). Mac native tabs (`NSWindow`
  tabbing) are a possible later setting.
- vi and ssh stay in the terminal window, as in the iOS app that ships: iOS's floating
  editor window is behind a build flag that nothing sets (`EDITOR_FLOATING_WINDOW`), and
  `ssh host` opens a tab. Settings and App Diagnostics are ordinary `NSWindow`s.
- Menu bar: PSCAL (About, Settings…, Quit), File (New Tab, New Mac Shell Tab,
  Close Tab), Edit (Copy, Paste, Select All, Find), View (font
  size), Apps (Workspace and its applets), Explore, Window, Help (the welcome, the tour and the
  guides, section 19). The iOS `UIKeyCommand` list (73 uses in 8 files) is the inventory of
  shortcuts to carry over.
- Settings: the SwiftUI `TerminalSettingsView` in a SwiftUI `Settings` scene.

### SDL windows

- SDL's Cocoa backend makes each SDL window a real `NSWindow`, which is what a
  Mac user expects: movable, resizable, beside the terminal. None of the iOS
  key-window guards or the uikit patches are needed.
- `sdl_ios_dispatch.h` already runs SDL builtins on the main queue; keep that on
  the Mac (rename to `sdl_apple_dispatch.h` when convenient). The app owns the
  main run loop, and that works with two provisions: SDL is handed the keys
  AppKit's loop took, and nothing waits on the main queue (section 10).
- 3D stays on the Metal path; OpenGL exists on macOS, so the
  `PSCAL_APPLE_3D_OPENGL=1` fallback also works there.
- Audio: SDL_mixer through CoreAudio; the Workspace audio engine already has a
  "is SDL audio open" check.

### Workspace

- Kept as on iPad: a desktop inside the main window, with its own windows,
  Desktops, dock or ☰ menu and applets. That's "the same GUI".
- Shared: theme, MotePad store, file service, audio engine and library, the
  `ws` command bridge (`WorkspaceBridge`), test hooks, the window arrangement
  format, so a saved layout means the same on both.
- The views are not written twice, as this plan first had it. Both apps compile
  the same `Workspace*.swift`, and the Mac app has a layer over AppKit with the
  UIKit names they use. Section 18 has the reasons and what it costs.

### Code Explorer: from source to running bytecode (decision 13)

PSCAL is a compiler education tool at heart, so the app shows the whole
pipeline and not only its output. One window, linked panes, one program:

| Pane | Shows | What exists today | What is missing |
|---|---|---|---|
| Source | the file, with the selected range marked | — | an editor or read-only view with line and column marks |
| Tokens | the lexer's output | the lexers' `Token` has type, line and column | no frontend has a token dump |
| Syntax tree | the AST, as an outline and as a drawn tree | `--dump-ast-json` in pascal, clike, rea and exsh | the JSON has no line or column, so a node can't be linked to its source |
| Types and rewrites | the tree after semantic analysis and after the optimizer | the JSON's `var_type_annotated`; rea's `--dump-rewrite` | one dump per step, so two steps can be compared |
| Bytecode | the disassembler: offset, bytes, mnemonic, operands, constants, globals | `--dump-bytecode-only`, `pscald`, `pscald --emit-asm`; `BytecodeChunk.lines` and `file_spans` give each byte its source line | text only; the app needs it as data |
| As loaded | the same code after linking and load-time fusion | — | a before/after dump, since the VM runs fused instructions |
| Execution | step, step over, run to a line or offset, run slowly; the value stack, call frames, locals and globals, changes marked | `--vm-trace-head=N`, which prints offset, opcode number and stack depth to stderr | a stepping hook with real values, and pausing |

- **Everything is linked.** Selecting a source line marks its tokens, tree nodes
  and instructions, and the other way round. While stepping, the current
  instruction and its source line are marked together.
- **The data comes from the compiler, never from parsing its text output.**
  pscal-core gets one structured export (JSON, versioned) for tokens, trees and
  bytecode, used by the app and by a command-line flag, so it can be tested
  without a UI and other tools can read it. `dumpASTJSON` keeps its present
  format, because `pscaljson2bc` reads it: line and column go in as added fields.
- **Stepping must cost nothing when it's off.** The dispatch loop already tests
  `trace_head_instructions` before each instruction, and fusion already turns
  itself off while it is set. The step hook goes behind that same test. A paused
  VM waits on its own thread, where Ctrl-C, `kill` and closing the tab still end
  it. Because stepping turns fusion off, the Execution pane follows the
  "Bytecode" listing, not "As loaded".
- **The UI is SwiftUI with no AppKit or UIKit types**, so the iPad can get the
  same window. Opened from the menu bar, from a file in Workspace, or by a shell
  command in a VM tab.
- Languages: Pascal, CLike and Rea first, then Aether (its own parser builds the
  same AST, `ast_parser.c`), then exsh.
- Editing a program as assembly and running it (`pscalasm`) fits the same window
  later; it isn't in the first version.

## 3. Runtime layer

### VM tabs: the iOS in-process model, unchanged

- Built with `PSCAL_FORCE_IOS=ON` for the macOS SDK, so `PSCAL_TARGET_IOS`,
  vproc, the virtual paths, virtual `$HOME`, the tool runner and the applet
  rules are exactly the iPad ones. Every fix to vproc or the tty layer lands on
  both. This follows the owner's rule that the VM is the kernel (memory
  `ios-posix-api-vm-kernel`) and the OS goal (memory `pscal-os-goal`).
- `CMakeLists.txt` already has a `PSCAL_FORCE_IOS AND NOT PSCAL_REAL_IOS` path
  (lines 60 and 1931), used by the host tests; today it takes the host's
  OpenSSL. The app build must use the vendored static OpenSSL and curl instead,
  so the app doesn't depend on Homebrew.
- `PSCALInterpose.c` turns runtime interposing on when `PSCALI_IOS_APP` isn't
  defined. Define it (or an equivalent `PSCALI_MAC_APP`) for the Mac app so it
  behaves as in the iOS app, and check the result in phase 1.

### `~` on the Mac (decision 4: same as iPad)

- On iPad, `~` in the app is the app's Documents folder (memory
  `ios-virtual-home`), visible in the Files app.
- On the Mac the same rule: `~` is the app's own private folder, never the
  user's real home. In a sandboxed build that's the container's
  `Data/Documents`, which `FileManager` returns by itself. In a build without
  the sandbox `FileManager`'s Documents is the user's real `~/Documents`, so
  the app picks its own folder instead:
  `~/Library/Application Support/PSCAL/Documents`, laid out as on iPad, with the
  shell's home in `home` inside it.
- **Without a sandbox only the VM's paths keep a program in that folder.** On
  iPad `/usr`, `/Library`, `/Applications` and `/System` pass through to the real
  disk and the sandbox refuses what matters. Here a VM tab could make files in
  the real `/Applications`, and `/usr/../Users` was the user's home. In the Mac
  app only `/System/Library` (sealed by macOS) passes through, `..` is resolved
  first, a link's target is stored as the path it means inside the tree, and the
  setting that turns the mapping off is gone.
  `ios/MacTests/cases/containment.txt` checks it. It is a fence against
  accidents, not a security boundary: code outside the VM's file calls, such as
  a Go or C library making its own system call, isn't held by it.
- **`mount` takes a folder of the Mac only if the user has picked it.** `mount DIR` asks
  with the open panel; the app remembers what was picked, so a line in `/etc/fstab` works
  at the next launch. Naming any other folder by its path is refused, and so is picking the
  whole disk. `-o ro` holds, for root too. A relative link inside a mounted folder can't
  lead out of it. The sandboxed build has the entitlements for this: user-selected files
  and app-scoped bookmarks.
- The Files-app equivalent: a "Show Home in Finder" menu item. Real folders
  elsewhere come in through the existing `mount` picker (`NSOpenPanel` plus
  security-scoped bookmarks on the Mac).

### Host shell tab (decision 3)

- A separate tab type, "Mac Shell", marked with a computer in the tab bar: the user's
  login shell (`$SHELL -l`) on a real PTY, outside the VM, in the same terminal page. File,
  New Mac Shell Tab (Shift-Command-T) opens one, or a right click on the tab bar's +. It's
  the one place where the app reaches the Mac directly, kept apart from the VM's tabs as the
  VM-as-kernel rule needs.
- Its environment is made new, as Terminal's is: the account's own home, shell and name, the
  system's `PATH`, a locale macOS has, and the ssh agent's socket. Nothing of the app's own
  environment is in it, and the VM's shells don't get the agent.
- `PSCAL_MAC_HOST_SHELL=NO` to `xcodebuild` builds the app without the tab, its code or the
  launcher. The App Store build uses that.
- Started with `posix_spawn` on a `posix_openpt` PTY, not `fork`: the app
  process has VM threads running, and `fork` in a threaded process is unsafe.
  `ios/Sources/Mac/PSCALHostShell.m` does it, compiled without the vproc shim,
  and reaps by pid with a process source. It needs a small launcher in the app,
  `ios/HostShellLauncher` (section 10).
- **The sandbox decides whether this tab is useful** (section 6): in a
  sandboxed app the shell inherits the sandbox and can barely do anything.

## 4. Build

### CMake

- New presets `macos-app-debug` and `macos-app-release`:
  `CMAKE_OSX_SYSROOT=macosx`, `PSCAL_FORCE_IOS=ON`, `PSCAL_BUILD_STATIC_LIBS=ON`,
  `SDL=ON` with the vendored SDL (Cocoa backend), vendored static OpenSSL and
  curl, `CMAKE_OSX_DEPLOYMENT_TARGET=13.0` (decision 11), and a define that
  marks the app build. A separate build directory from the command-line
  `build/`, so the two flavours never mix.
- Universal binary (decision 2): one configured build per architecture
  (`macos-app-release` and `macos-app-release-x86_64`), because OpenSSL, the Go
  archive and curl's configure checks are per architecture. Then
  `ios/Tools/ensure_static_libs.sh` joins the archives with `lipo`. Debug builds
  stay arm64-only.
- `ios/Tools/bundle_mac_resources.sh` puts the toolchain data and licences in the
  app (`bundle_licences.sh`, shared with iOS, stops the build if a licence is
  missing). Neither app carries a tool runner: tools run in the process.

### Xcode

- `PscalMac` target: `SDKROOT=macosx`, the same `PRODUCT_BUNDLE_IDENTIFIER`
  as the shipped iOS app, `com.pscal.PSCAL` (the `PSCALApp` target's own
  setting; `com.pscal.PscalApp` in the project file is only the unused
  project-level default), for universal purchase (section 6), Hardened
  Runtime on, its own entitlements file, its own Info.plist.
- Linker flags as for `iphoneos`, with AppKit, Metal, OpenGL, CoreAudio,
  AudioToolbox, AVFoundation, GameController, IOKit, Carbon (SDL Cocoa needs it)
  and ForceFeedback in place of the iOS-only frameworks.
- On the iOS target (`PSCALApp`), set `SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD = NO`
  (decision 7). Also untick "iPhone and iPad Apps on Apple Silicon Macs" in App
  Store Connect, since that availability is on by default for iPad apps. This
  matters for the current iOS submission and has been passed to that session.

### CI

- The job `mac-app-build` builds the app and then works it with
  `ios/MacTests/run.sh` (section 7).
- Add `Tests/run_exsh_ios_host_tests.sh` to the macOS CI job: the Mac app's
  runtime is exactly that build, and it isn't in CI today.

## 5. Signing and notarization

- A direct-download Mac app must be signed with a **Developer ID Application**
  certificate and **notarized** by Apple (uploaded to Apple's notary service,
  which scans it and returns a ticket that is stapled to the app). Without
  that, macOS refuses to open it by default. The team's Apple Developer account
  can make the certificate; the owner has to create it, as it needs the
  account holder.
- `ios/Tools/release_mac.sh download` builds the app, signs it, makes the `.dmg`,
  has it notarized and staples the ticket; attaching it to the GitHub release is
  a separate step.
- Hardened Runtime entitlements: Apple events, so that a command in the Mac shell
  tab can control another app once the user agrees. The VM doesn't JIT; plugins
  (`Docs/pscal_ext_plugin_guide.md`) need `disable-library-validation` only if
  the Mac app loads unsigned plugins, so leave plugins off as on iOS at first.

## 6. Distribution: both channels (decision 5)

There are two ways to get a Mac app to people, and the app can use one or both:

- **Mac App Store.** Users install it from the App Store, it updates itself, and
  it appears under the same free listing as the iOS app (decision 6). The price
  of that: every Mac App Store app must run inside Apple's **App Sandbox**. The
  sandbox lets the app touch only its own folder and folders the user picks, and
  anything the app starts inherits the same limits. The VM tabs don't mind (they
  already live by those rules on iPad). The **host shell tab would be nearly
  useless** there: the user's shell couldn't read their files, and most tools
  would fail.
- **Direct download (Developer ID).** A notarized `.dmg` from the GitHub
  releases page or a website. No sandbox is needed, so the host shell tab works
  fully. Updates are by downloading a new version, unless an updater (Sparkle)
  is added later.

**Decided: both.** The App Store build is sandboxed and has no host shell tab;
the direct-download build has no sandbox and has the tab. They're the same
target. One build setting, `PSCAL_MAC_HOST_SHELL`, picks the code and the
entitlements (`ios/Sources/Mac/PscalMac.entitlements` or `PscalMacAppStore.entitlements`),
and both carry the same bundle ID.

Universal purchase (decision 6): a native macOS app that uses the iOS app's
bundle ID joins the iOS app's App Store record, so it's one free listing for
iPhone, iPad and Mac. The direct-download build carries the same bundle ID, but
the two Mac builds keep separate homes and settings (the sandboxed one inside
its container), so a user who switches between them sees two homes. The app
can offer to copy one into the other.

## 7. Tests

- **`ios/MacTests/run.sh`** (exists): works a Debug build of the running app from
  scripts, one per `cases/*.txt`, in a folder and with settings of its own. The app sends itself real
  key events, reads its own screen and takes pictures of its own windows (`MacSelfTest.swift`), so it
  needs no permissions, but it does need a login session with a display. That may be locked; the
  script wakes it, as clicks miss while it sleeps.
- **`app_smoke_test.py --platform mac`** (exists): the iOS list, run in the Mac app. It
  starts the app with `open -g -n` in a folder made for the run (`PSCAL_MAC_FOLDER`), so
  a user's own home is left alone, and stops only the copy it started. `dev_location` is
  left out: it would put a permission question on the screen. It needs a login session
  with a display, which may be locked. Not on the laptop: it takes six minutes.
- **`PscalAppUITests`**: a `PscalMacUITests` target; XCUITest drives macOS apps
  directly.
- **`workspace_test.py --platform mac`** (exists): the iOS Workspace checks, run in a copy of
  the Mac app with a name, folder and settings of its own.
- **Keys**: `ios/KeyTests` extended for Mac keys (Option as Meta, function keys,
  Cmd shortcuts reaching menus, dead keys and input methods).
- **Host shell tab**: a UI test that opens one, runs `echo $0; tty; stty size`,
  resizes the window and checks the size changes.
- **Intel**: run the smoke test under Rosetta (`arch -x86_64`) on an Apple-silicon
  build Mac once per release.
- **Gate**: the iOS release gate (memory `vproc-change-gate`) plus a Mac smoke
  pass, once the Mac app ships.

## 8. Phased roadmap

Effort in focused working days or weeks for one person or session; rough, and
assuming the phase 1 spikes come back clean. The first Mac release needs
Workspace (decision 10), so Workspace runs as its own track from phase 2 on,
beside the other phases, rather than coming last.

| Phase | What | Done when | Effort |
|---|---|---|---|
| 0 | Turn off "Designed for iPad" on the iOS target and in App Store Connect (in the iOS submission plan) | iPad build not offered on Macs | <1 day |
| 1 | **Foundation and spikes**: `macos-app` presets, universal libs, vendored OpenSSL/curl, Go `darwin` archive for micro; `PscalMac` target with a SwiftUI shell; shared files added by membership with `Platform.swift`; bridge split; exsh running in one window in the hterm page. Spikes: SDL Cocoa under an app-owned run loop; `posix_spawn` host shell beside VM threads; `PSCALInterpose` behaviour; remove the Catalyst leftovers; CI job | a Mac window shows an exsh prompt, `pascal hello.pas` and `micro` run | 2–3 weeks |
| 2 | **Terminal parity**: tabs, `NSTextInputClient` input, Option as Meta, selection and copy/paste, font settings, scrollback, resize, menus, Settings window, "Show Home in Finder"; `app_smoke_test.py --platform mac` | smoke test passes the iOS command list (modulo KNOWN) | 2–3 weeks |
| 3 | **SDL and graphics**: SDL windows as Mac windows, focus back to the terminal, Metal 3D, audio | the SDL smoke list (`sdl_open_close`, `gl_quad_strip` and the rest) passes 5 of 5 runs | 1–2 weeks |
| 4 | **Other windows**: vi and ssh in the running app (each in a tab, as on iOS), `mount` picker via `NSOpenPanel`, and no other way to mount a Mac folder (section 3), diagnostics | ssh and editor UI tests pass | 1–2 weeks |
| 5 | **Host shell tab** (direct-download build only) | its UI test passes; no stray signals in the VM tabs | 1 week |
| W | **Workspace track**, from phase 2 on: controller, window view, applet kit, then the applets one by one (smallest first, File Manager and MotePad last); `workspace_test.py` on the Mac. The browser keeps the iOS limit, which the age rating rests on: only local files and servers on the device open in it, websites go to the default browser (`WorkspaceBrowserAddress.isOnThisDevice`) | `workspace_test.py` passes on the Mac | 8–12 weeks |
| E | **Code Explorer track** (decision 13): E1, the structured export and its command-line flag, with tests, for tokens, trees with positions, and bytecode, after phase 1; E2, the window with the linked static panes, after phase 2; E3, the VM step hook and the Execution pane | for one sample program per language, selecting a line marks its tokens, nodes and instructions; stepping it to the end gives the same output as running it; VM benchmarks unchanged with stepping off | 5–8 weeks |
| 6 | **Distribution**: Developer ID certificate (owner), signing, notarization and `.dmg` in the release script; sandboxed App Store build without the host shell tab; Mac build added to the iOS app's App Store record | a notarized download opens with no warning; App Store Connect accepts a Mac build | 1 week |
| 7 | **Release gate**: full Mac smoke, Workspace and key tests on arm64 and under Rosetta; TestFlight for Mac | owner's hands-on review passes | 1–2 weeks |
| — | **Internal test build** (phases 1–5) | | **about 8–10 weeks** |
| — | **First Mac release** (all phases) | | **about 4–6 months** |

With two sessions in parallel (one on phases 1–5, one on the Workspace track
once phase 1 is done) the release moves towards the 4-month end.

Working alongside the iOS App Store submission (decision 9):

- All Mac work happens on a branch (umbrella and the components it touches)
  until phase 1 is done. The changes to shared iOS files (target membership,
  `Platform.swift` typealiases, the bridge split, a few `#if os(...)`) land on
  `main` between iOS builds, never inside a release window, and each such
  landing passes the iOS gate (smoke test on the simulator, vproc gate if C
  changed).
- Mac-only files (`ios/Sources/Mac/`, the new target) don't affect the iOS
  build and can land at any time once CI builds both.
- Coordinate bundle ID, privacy answers and review notes with the App Store
  session (`plan-pscal-app-store-sub`).

## 9. Open questions

Decision 13 came after the phases were drawn up. This plan reads it as part of
the first Mac release, with the iPad getting the same window afterwards; the
owner can still change either. Every other question so far is answered in the
table at the top.

One from phase 1: a VM tab of the direct-download build is fenced in by the VM's
paths and not by a sandbox (section 3). If that isn't enough, the choice is to
sandbox the direct-download app as well and start the host shell from an
unsandboxed helper.

## 10. Phase 1 results

Everything here was seen in the running app, except where it says otherwise.
No spike stands in the way of a decision.

### Spike: SDL's Cocoa backend under the app's own run loop

Works for 2D and for 3D through OpenGL, each program in a window of its own beside
the terminal. Four things had to change:

- **Keys were lost.** SDL makes an SDL event from a key only when its own pump
  takes the key off the application's queue, unless `NSApp` is SDL's own class.
  AppKit's loop takes most of them first: a program polling keys never saw one.
  The app now keeps the keys meant for an SDL window and puts them back as SDL is
  about to look (`pscalMacSdlWillPump`). SDL itself isn't patched.
- **Waiting froze the app.** SDL builtins run on the main queue, and
  `WaitKeyEvent` and a graphics `ReadKey` waited there, so the terminal and the
  menus stopped for good. The Mac app only looks for events on the main thread and
  sleeps on the program's own. The main thread is then away 2 ms at most, and
  Ctrl-C in the terminal ends a waiting program.
- **Closing a window crashed.** The vproc shim is macros, and they rename
  Objective-C messages too: `[window close]` became `[window vprocCloseShim]`. The
  Mac libraries compile Objective-C without the shim.
- **The close button did nothing**, because iOS ignores SDL's quit event. On the Mac it
  sets `QuitRequested`, as in the command-line build.

Also: SDL with the iOS flavour on the macOS SDK had never been built. OpenGL
headers are now chosen by platform (`pscal_gles.h`). One SDL window per process
is still the limit, as on iPad.

### Spike: a host shell beside the VM's threads

Works: job control, Ctrl-C, Ctrl-Z, SIGWINCH, hangup and exit status are right, a flood
of output leaves the app responsive, the shell gets no descriptor of the app's, no
zombie stays, and an interrupt in the VM's tab doesn't reach the host shell or the
other way round.

- `posix_spawn` can't be relied on to make the PTY the controlling terminal.
  Opening it in the file actions did for `/bin/sh` and didn't for `/bin/zsh`, which then
  got no signals at all. A launcher of a few lines calls `TIOCSCTTY` and becomes the
  shell. The App Store build leaves it out with the tab.
- The app must not close its copy of the terminal's other end last: that
  close waits for a reader, with the terminal locked, and hung. The child gets the
  same descriptor by `dup2`, so it can't happen.

### Spike: interposing

`PSCALInterpose.c` is off in the Mac app as in the iOS app, since both define
`PSCALI_IOS_APP` (by reading). But `vproc.c` has interposing of its own for the
host tests, in the `__DATA,__interpose` section. Devices ignore that section in an
app; macOS honours it, for libc's own calls too. The effect: `echo hi > file`
in a VM tab wrote to the terminal and left the file empty. It isn't compiled into
the Mac app now, and the built app has no such section.

## 11. Phase 2

**Signed off, 2026-12-25.** Its test is the whole of `app_smoke_test.py --platform mac`, on a Mac
with someone logged in at the screen. Three runs of the Release build of `e23bcc775`, Apple silicon,
macOS 26.7, screen locked: 1,368 of 1,368 rows each time, about 340 s a run, no crash reports. The
second and third ran side by side from two copies of the app. One row, `dev_location`, isn't asked
of the Mac app (section 7).

The `diagnostics` case ran five times on the same Mac. The terminal answered a quarter of a second
after the diagnostics window closed, each time. On CI's hosted Macs that takes 3.5 to 5 seconds. Why
isn't known; it has been seen nowhere else.

In place, each with a case in `ios/MacTests/cases` that passes in the running app:

- **Keyboard**: the left Option key is Meta, or both, or neither (Settings, Keyboard).
  An input method's text shows at the cursor, underlined, and its candidates open there.
  Shift with Page Up, Page Down, Home and End looks back through the output.
- **Selection**: drag, Copy, Select All with the scrollback, Paste, and Find.
- **Menus**: Settings (Cmd-,), font size, scrolling, Clear Scrollback, next and previous
  tab, tabs 1 to 9.
- **Settings** is a window for the tab in front, with what the iOS sheet has.

What the tests found:

- **A click made the terminal deaf.** WebKit makes its view first responder at each click,
  without asking `acceptsFirstResponder`. It now hands the keyboard straight back.
- **Keys typed into Find also reached the shell**, since WebKit passes up what it didn't
  use. The terminal takes keys only while it is first responder itself.
- **`PollKeyAny` ended the app**: it polled SDL from the program's thread.
- **A tab's shell had the whole environment** of whatever opened the app: a terminal's
  tokens and tool paths, say. The app now cuts its own down to what iOS gives before
  `main`. Phase 5's host shell must take its environment from the login shell instead.

Not checked: a person at a real keyboard with a real input method, and accents typed with
dead keys (the tests hand over the composed text). The prompt still says `iDevice`.

## 12. Phase 3

Done by its own test: the seven SDL rows of the smoke list pass 5 of 5 runs in the Mac
app (Debug build). The rest was seen in the running app too:

- **Drawing**: Pascal, CLike and Rea examples in 2D, in 3D through Metal
  (`multibouncingballs_3dc`, `planets_inner_3d`, `Checkers3D`) and through OpenGL
  (`landscape`, `Sphere3D`). The main thread was away 2 ms at most meanwhile.
- **Focus**: when a program's window goes, the terminal is in front with the keyboard, not
  Settings or whatever else lay behind. If the user has turned to another window, that one stays.
  SDL hides its window before it closes it, so the app asks beforehand
  (`pscalMacSdlWillClose`).
- **Clicks**: while a program's window was open, clicks on SwiftUI buttons in the app's other
  windows did nothing, and nor did the first one after it had closed. AppKit cancels a gesture when
  anything but its own loop has taken an event, and SDL's pump does that all the time. The app turns
  that check off (`NSGestureRecognizerCancelOnDetectedTrackingLoop`). Found with the tour, section 19.
- **Sound**: a second of silence takes about a second, so the device does take the samples.
- **Endings**: closing the tab closes the program's window, the app quits with one open, and a
  second graphics program in another tab does no harm. As on iPad there is one SDL window
  per process, and the second program takes it over.

The iOS smoke test passes with these changes (1,362 of 1,362), and so do the host suites.

Not checked: sound by ear, game controllers, more than one screen, and the App Store build.

## 13. Phase 4

Done by its own test: the `ssh`, `editor`, `mount`, `mount_restart` and `diagnostics` cases of
`ios/MacTests` pass in the running app.

- **ssh**: against a server the test starts for itself on this Mac: a session in a tab, a
  command inline with its exit status, `scp` both ways, a pipe into ssh, a resize, Ctrl-C and
  vi at the far end.
- **vi**: typing, a resize between commands and in the middle of an insert, a second tab.
- **mount**: section 3. The case answers the real open panel with its Cancel and supplies the
  folder itself, since the panel is another process's.
- **Diagnostics**: a window, from the tab bar and the Help menu. All 15 checks pass.

What the tests found, all but the third in the iOS app's code too:

- **A resize made vi run its last command again**: a pasted line was pasted twice. In the
  middle of an insert it ended the insert, and what was typed next ran as commands.
- **`ssh -i key host` looked for the key in the home directory**, not where it was typed.
- **Diagnostics would have written to the user's own Documents folder** on a Mac.
- **A session that ended right after it wrote could lose its last lines.** Diagnostics caught it
  in one run of two.
- **A file in a mounted folder didn't open by its whole path** (`cat ~/m/file`), `umount` of a
  long mount point found nothing, and `-o ro` was listed but not enforced.

The iOS smoke test passes with these changes (1,363 of 1,363), and so do the host suites and the
vproc tests. The whole Mac smoke test ran later (section 11).

Not checked: pressing Mount in the real panel, and the sandboxed build. While the screen is
locked WebKit doesn't draw the terminal into the window, so there the pictures of it are the
page's own.

## 14. Phase 5

Done by its own test: the `host_tab` case of `ios/MacTests` passes in the running app. In a
Mac Shell tab it checks the login shell and its environment, the size before and after a
resize, Ctrl-C, Ctrl-Z, `vi`, and a flood of output that Ctrl-C ends at once. A program in the
VM's tab runs on meanwhile and isn't touched. `exit` closes the tab; closing the tab or
quitting ends what ran in it, and no zombie stays. A shell that fails as it starts keeps its
tab, so its message can be read.

The build without the tab was made too, and holds neither the code nor the launcher.

What the tests found:

- **Every question a program asked the terminal was answered twice**, on iOS too: once by the
  page and once by the app's copy of the screen. The second answer was read as typing. Only
  the copy answers now (`reports` case).
- **`CSI > 4 ; 2 m` underlined the app's copy of the screen**, so it showed after a change of
  tab. vim sends it, about its keys. This was on iOS too.
- **A closed shell's descriptor could be read once more** after its number had become another
  file's. Only the phase 1 spike had this.

The strip above the first line is gone.

The iOS smoke test passed after these changes (1363 of 1363), and the universal Mac Release build
is good. The host suites were not run again, since no runtime C changed. The full Mac smoke test
ran later (section 11).

Not checked: a user's own login shell with their own settings (the test gives it a home of
its own).

## 15. Track E: the Code Explorer

E1, E2 and E3 are done by their "done when" for Pascal, CLike, Rea and Aether. exsh is left: it
has a tree of its own, and runs a function's or a pipeline stage's commands apart, so stepping
it needs a design first.

- **The export** (E1): `--explore=FILE` writes the tokens, the tree after each step, the
  bytecode as compiled and as loaded, constants, globals and each routine's variables as JSON,
  one record a line. The format is in `src/compiler/explore.h` of pscal-core. `explore_tests`
  checks it against the source, the disassembler and a run.
- **The window** (E2): the Explore menu, or `explore FILE` in a VM tab. The panes are linked both
  ways, the tree is an outline or drawn, and saving the file compiles it again.
- **Running** (E3): `--step=FILE` and `--step-from=FILE`, in `src/vm/step.h`. The VM writes its
  state before an instruction and waits for the next command: `step`, `line`, `over`, `out`,
  `to`, `until`, `run` or `pause`. The window drives it through two named pipes, with the
  program in a terminal of its own, so it can read the keyboard and Ctrl-C ends it.

Checked: all 281 test programs of the three languages print the same under the stepper as
without it, with and without the address and undefined-behaviour sanitizers; stopping at every
instruction, three were cut off by the test's time limit. The time of the benchmarks
didn't change with stepping off. The `explorer` and `stepping` cases of `ios/MacTests` pass in
the running app.

What the tests found:

- **CLike placed a statement at its second token**, so a statement that starts a line could be
  given the wrong one, also in runtime errors. Fixed in the parser.
- **Showing a value could change the program**: reading a field of a variant record through the
  usual accessor makes it the active one. The state is written without that accessor.
- **Another thread can change a value while it is written**, so the writer takes the locks the
  VM takes.
- **In the apps a stream's descriptor is the host's**, and `read` and `poll` take the task's.
  The commands are read from a descriptor that is the task's.

As it is now: only the main thread is stepped, other threads run on. Stepping turns fusion off,
so what runs is the "Bytecode" pane, not "As Loaded". A program outside PSCAL's folder has to be
copied in first. The window isn't in the iPad app, though its views use no AppKit.

## 16. Phase 6, up to the owner's steps

Neither half of "done when" is met: both need a certificate or an upload, which are the owner's.
Ready for them:

- **Both builds**, from one setting, each with its own entitlements.
  `ios/Tools/check_app_bundle.sh` checks a Mac app too: that one with the sandbox has its rights
  and no launcher, and one without it has the launcher. The Mac app had no privacy manifest and
  no export compliance key; now it has both.
- **`ios/Tools/release_mac.sh`**. `download` was run with nobody's signature: it makes a
  universal, hardened app that verifies in its disk image, and that app starts. Its signing with
  a Developer ID, its notarizing and all of `appstore` have not been run.
- **The sandboxed app was worked** with `ios/MacTests/run.sh --sandbox`, a copy with a name of its
  own. Every case passes except those of the Mac shell tab, which isn't in it.

What the sandbox showed:

- **The app couldn't write its own home**, so the App Store build would have started with an
  empty, read-only PSCAL. The app cuts down the environment it was started with, and had dropped
  the variable that tells Foundation where the container is. The `container` case runs the app
  in the container, as a user's does.
- **`TMPDIR` in a VM tab could be the container's own path**, which means nothing in the VM. A
  shell in the apps gets `/tmp` now if the variable names no place in the VM's tree.

The owner's steps:

1. Make a Developer ID Application certificate, and store a notary password:
   `xcrun notarytool store-credentials NAME`. Then
   `ios/Tools/release_mac.sh download --identity "Developer ID Application: ..." --notary NAME`.
2. Add macOS to the app's record in App Store Connect. Then
   `ios/Tools/release_mac.sh appstore --team TEAM`, and Transporter for the package.
3. Open the downloaded app on a Mac that has never had it.

Not checked: Mount pressed in the real panel in the sandbox, where macOS itself gives the right to
the folder (the test is let into it another way). Not done: offering to copy the home of one build
into the other's (section 6).

The Mac app has the iOS app's version number now, 1.35, for the one listing.

Found on the way, in code this work didn't change: the iOS smoke run stalled once in
`curl -sI URL | head -1` and passed whole when run again. curl's cleanup was waiting for a lock no
thread held. The likely cause, read and not reproduced: the SIGPIPE that ends curl also cancels
its helper thread, which can end holding that lock. To be fixed on its own.

Also found and fixed, in `TerminalBuffer.swift`, which iOS shares: about one run in twenty of a short
program in the Explorer showed no output. A terminal's page is filled from a snapshot of the buffer.
The snapshot sent the blank rows under the text too, which scrolled the text out of a page lower than
the buffer. Shrinking the buffer also pushed text off the top while there were blank rows to give up.
Both now do as hterm does, and the snapshot takes in output still waiting in its queue. The
`explorer_output` case runs a program 20 times: 120 of 120 runs show their output now.

## 17. Phase 7, what it waits for

Nothing of the release gate has passed as a whole yet. Each part and what it needs:

- **The full Mac smoke run**: passed on Apple silicon (section 11). To be run again on the build that
  is released.
- **Workspace**: coded and tested by script (section 18). A person has to work it by hand.
- **Keys**: the `keyboard` case of `ios/MacTests` covers what a script can send. A person has to try
  an input method and dead keys at a real keyboard.
- **Intel**: done on an Intel Mac, with build 38 itself and then with the full set of tests (section 20).
- **TestFlight for Mac and the hands-on review**: the owner's, after their steps in section 16.

## 18. Workspace on the Mac, as built

Apps > Start Workspace (⌃⌘W) turns the main window into the desktop, and Back to Tabs, in its
place, turns it back. The rest of the Apps menu is the iPad's Applets list, from the same
`WorkspaceToolRegistry.menuGroups`, and Code Explorer. An applet picked while the tabs are on screen
starts Workspace and opens there.

**One copy of the code.** The controller, the window view and the 20 applets are the iOS files,
about 18,000 lines. Where they said `import UIKit` they now import AppKit on the Mac, and
`ios/Sources/Mac/MacUIKit*.swift` (about 3,800 lines) defines the UIKit names they use on top of
AppKit: a `UIView` is an `NSView`, a `UITextView` holds an `NSTextView`, an alert is an `NSAlert` sheet,
an action sheet and a context menu are an `NSMenu`, a popover is an `NSPopover`. It is AppKit
throughout, not Catalyst. A second copy in AppKit would have needed every later fix made twice. The
cost is the layer: an applet that uses a new part of UIKit needs that part added there.

What differs on purpose:

- New Tab, Close Tab, Next and Previous Tab, Tab N and the text sizes in the menu bar act on the
  Workspace window in front while it is on screen.
- Words: click for tap, right-click for touch and hold, macOS for iOS.
- Settings opens the app's own Settings window for the terminal. The Equalizer's sliders are
  upright `NSSlider`s. The Monitor's memory is the whole Mac's.

Changed for iOS too, in `WorkspaceWindowView.swift`: a window dragged or resized slowly fell behind
the finger, since each step dropped what rounding to whole points left over.

Tests:

- `workspace_test.py --platform mac`, all five parts, on the bridge and its hooks.
- `ios/MacTests/cases/workspace.txt` and `workspace_files.txt`, with real mouse and key events:
  windows, tabs, Desktops, menus, alerts, the File Manager and MotePad. `apps_menu.txt` starts
  every app from the menu bar, also with the main window in the Dock or closed.
- CI runs both on every push that touches the app.
- On iOS: the smoke test three times (1,369 checks each), and `workspace_test.py` on an iPhone and an
  iPad simulator (312 and 310 checks). Run straight after the smoke test, the Workspace script fails
  14 or 15 checks there. The app from before this work fails 14 of them too, waiting for a web page.
  The other is the terminal's height: after leaving Workspace it can stay two rows short until the
  device turns, and its page can stop drawing. The app from before this work does that as well. That
  one was a fault in the app, fixed in `e23bcc775`; the script now checks the page after each move.

Not tested: playing a video (the test makes one with `ffmpeg`, which wasn't there), Copy and Paste
in MotePad (a test would overwrite the clipboard of whoever is at the Mac), and use by a person.

## 19. The welcome screen and the tour

The app opened on a bare prompt, which said neither what PSCAL is for nor what to type. The iOS
app has nothing to reuse here. Both parts are in `ios/Sources/Mac/MacWelcome.swift`.

- **The welcome**: a sheet over the main window the first time the app starts. It says that PSCAL is
  a place to learn how programming languages work, and shows one line of Pascal as source, tokens,
  syntax tree, bytecode and result. They are what the compiler really makes of that line.
- **The tour**: six steps in a panel beside the terminal, five in the App Store build, which has no
  Mac Shell. Its buttons do what they describe: they type commands in new tabs, start a game, open
  the Code Explorer on a small program, start Workspace apps, and open the guides. The window grows
  by the panel's width, and goes back afterwards and on quitting.
- **Later**: Help > Welcome to PSCAL, PSCAL Tour and Guides.

The setting `com.pscal.welcome.seen` says that the sheet has been closed once. Test scripts start the
app with `-com.pscal.welcome.seen YES`, or they would type at the sheet.

`ios/MacTests/cases/welcome.txt` clicks through all of it, also while a game is open. Not tested:
VoiceOver, and a person new to PSCAL.

## 20. Intel, and the tests on release builds

The first run on an Intel Mac was build 38 as released: it starts there, natively, and the shell, the
compilers, git, curl and Workspace work. The full set of tests then found two faults only Intel has:

- `mount` said "not a directory" for every folder. It looked up the system's `stat` by its plain name,
  and on x86_64 that one fills in an older struct. The headers use `stat$INODE64`.
- micro didn't save. Go's library calls `stat64`, `lstat64` and `fstatat64` there, which
  `ios/Tools/go_archive_redirect_libc.py` didn't send through PSCAL's paths.

And one every release build has, on iOS too: a picked folder mounted with `mount -p` didn't come back in
the next launch. The runtime looked up the app's function by name, and a release build leaves out what
nothing refers to. The tests had run on Debug builds, where it is there.

So the tests are to be run on a release build with the self-test in it, for both processors at once:

    xcodebuild -scheme PscalMac -configuration Release ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
      'OTHER_CFLAGS=$(inherited) -DDEBUG=1' \
      'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG $(PSCAL_HOST_SHELL_DEFINE_$(PSCAL_MAC_HOST_SHELL))' ...

Not on a build to be released: `DEBUG` lets a script drive the app.
