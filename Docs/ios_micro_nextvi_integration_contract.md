# iOS/iPadOS Editor Integration Contract (Nextvi and Micro)

This document is the source of truth for editor integration on iOS/iPadOS in PSCAL.

## Non-Negotiable Rules

1. iOS/iPadOS must run editors in-process (single executable model).
2. `micro` must never fallback to `vi` or `nextvi`.
3. `micro` integration must not depend on runtime payload execution (`PSCALI_MICRO_PATH`, `.deflate`, or sidecar binary execution).
4. Build must fail if `micro` integration is missing or incomplete.
5. Build must fail if any required editor component is missing.

How both got there, day by day in February and March 2026, is in
[archive/ios_micro_progress_2026-03.md](archive/ios_micro_progress_2026-03.md).

## Reference: How Nextvi Is Integrated

`nextvi` is integrated directly into `pscal_core_static`:

- Source inclusion:
  - `CMakeLists.txt` adds `components/pscal-core/third-party/nextvi/vi.c` to `PSCAL_CORE_SOURCES`.
- Entrypoint remap:
  - `main` is remapped to `nextvi_main_entry` via compile definitions.
- Dispatch path:
  - `smallclue` command `nextvi` calls `smallclueRunEditor`.
  - `smallclueRunEditor` calls `nextvi_main_entry` in-process.

This is the required model for `micro` as well: link-time integrated and in-process.

## Required Micro Integration Pattern

1. Produce/link a real in-process symbol:
   - `int pscal_micro_main_entry(int argc, char **argv);`
2. Ensure `pscal_micro_main_entry` is linked into `libpscal_core_static.a` for iOS/iPadOS builds.
3. Keep `smallclueRunMicro()` as a direct call to `pscal_micro_main_entry`.
4. Do not reference `nextvi` from `src/smallclue/src/micro_app.c`.
5. Do not add runtime fallbacks for missing `micro` binaries/payloads.
6. Treat missing Go toolchain/module resolution as a hard build failure.
7. If a Go TUI dependency assumes `/dev/tty` on Darwin, patch it for iOS embedding so it can use inherited stdio (PSCAL PTY) and never crash on typed-nil cleanup paths.
8. Embedded entrypoints must not re-panic across the C boundary; return a non-zero status on internal panic instead.
9. Interactive editors must set up and restore standard tty file descriptors around entrypoint invocation (same pattern used by `nextvi`) so UI init does not immediately return.
10. Embedded integrations that have config/home discovery logic must inject explicit writable config paths (for micro: `-config-dir`) to avoid iOS container root/path-truncation resolution issues.
11. iOS runtime bootstrap must seed writable editor config env (`HOME`, `XDG_CONFIG_HOME`, `MICRO_CONFIG_HOME`) under `Documents/home` before shell/app launch.
12. Embedded cleanup paths must be panic-safe for partially initialized terminal/screen state; cleanup panics must never mask the original startup error.
13. Embedded panic reporting must include a stack trace in stderr to keep iOS runtime failures diagnosable without LLDB.

## Integration Recipe (Any New Editor)

Use this exact sequence for future editors (`foo`, etc.):

1. Add a stable in-process C entrypoint symbol:
   - `int pscal_foo_main_entry(int argc, char **argv);`
2. Wire smallclue command dispatch directly to that symbol.
3. Link implementation artifacts into iOS static link graph at build time (no runtime payload execution path).
4. Add a hard validation gate in `ios/Tools/ensure_static_libs.sh`:
   - required archive exists
   - required symbol exists
   - forbidden fallback references are absent
5. Keep Xcode script phases fail-fast (`set -euo pipefail` and no `|| true` around required steps).
6. Verify on all supported Apple SDK variants used by PSCAL:
   - `iphoneos`
   - `iphonesimulator`
   - `macosx` (Mac Catalyst path)

## Several Micro Editors in One Process

Each tab can have a `micro` open, and all of them are goroutines of the app's one Go runtime. Upstream takes the process
for its own, so what belongs to one editor must not be left in anything the process has only once:

1. Micro's package variables belong to the *bound* editor. Whoever touches them holds `pscalScreenBindMu` and has its editor
   bound (`pscalBindRuntimeStateLocked`, `pscalCaptureRuntimeStateLocked`). A new package variable that holds state of an
   editor goes into both.
2. A goroutine that outlives a key press keeps its own editor's channel (`screen.Redrawer`, `BindDrawChan`). The package's
   may be another editor's by then.
3. The environment, `HOME`, the working directory and the umask are the tab's, not the process's: `pscalLookupEnv`,
   `shell.HostCommand` for whatever micro runs, and `pscal_micro_editor_bound` before a relative name is opened.
4. A thread inside Go code is never cancelled: that ends the app. While an editor runs, a kill of its task waits
   (`vprocKillsWait`), and `pscal_micro_go_hang_up` tells the editor to leave. It writes its backups first.
5. An editor leaves by `panic(pscalExitPanic{code})`, never by `os.Exit`. Questions and messages that upstream prints before
   its screen is up go through `pscalAsk` and `pscalPrint`.

`ios/Tools/build_micro_embed_archive.sh --test` runs the tests of all this on a Mac, and the part `editors` of
`ios/Tools/workspace_test.py` works two editors in the app.

## Build-Time Enforcement (Must Fail)

Current enforced checks in `ios/Tools/ensure_static_libs.sh`:

1. Required static archives must exist.
2. `libpscal_core_static.a` must export `nextvi_main_entry`.
3. `libpscal_core_static.a` must export `pscal_micro_main_entry`.
4. `libpscal_core_static.a` must export `pscal_micro_go_main_entry` and `pscal_micro_go_hang_up`.
5. `src/smallclue/src/micro_app.c` must not reference `nextvi`.
6. iOS static-lib ensure phase must run every build (not only when outputs are missing) so source edits cannot be masked by stale archives.

Any failure above is a hard build error.

## Build Prerequisites

1. A working Go toolchain must be available (`go`).
2. The micro module dependencies must be resolvable for the embed archive build.
3. If prerequisites are missing, configuration/build must stop with an explicit error.
4. Go dependency patching required for iOS embed must be deterministic and applied during build (no manual local edits in module cache).

## Explicitly Forbidden Behavior

1. Running `nextvi` when `micro` is requested.
2. Silent or implicit fallback from `micro` to any other editor.
3. Shipping a build where `micro` command exists but `pscal_micro_main_entry` is absent.

## Status

- `smallclue` micro dispatch is wired to `pscal_micro_main_entry`.
- `pscal_micro_main_entry` is now implemented in-process and forwards into embedded Go micro (`pscal_micro_go_main_entry`).
- Build gate fails if `pscal_micro_main_entry` is missing.
- Build gate fails if `src/smallclue/src/micro_app.c` references `nextvi`.
- iOS/iPadOS/Catalyst static builds now include an embedded `libpscal_micro_embed.a` archive built from `third-party/micro`.

## Entrypoint Naming Notes

1. `nextvi` integration renames its C `main` to `nextvi_main_entry` at compile time.
2. `micro` integration exports `pscal_micro_go_main_entry` from Go `c-archive` mode and wraps it via `pscal_micro_main_entry`.
3. Inside micro, the CLI body is in `pscalMicroMain()`; `main()` is only a thin wrapper for standalone builds.
4. No public `_main` symbol is used for micro integration in the final archive path.
