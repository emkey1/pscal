# Agent Notes

## Repository Context
- Runtime and front ends live under `src/`; unit tests under `Tests/`; executables build to `build/bin/` via CMake.
- Pascal/REA compiler logic is concentrated in `src/compiler/compiler.c`; many globals track compile state, so save/restore helpers are common.
- When `git add` fails with permission errors or `.git/index.lock`, rerun with elevation; the workspace sometimes lives on file systems that gate writes.

## Build & Test
- Configure with `cmake -S . -B build [-DSDL=ON] [-DBUILD_DASCAL=ON]`, then `cmake --build build`.
- Use `Tests/run_all_tests`; set `RUN_SDL=1` or `RUN_NET_TESTS=1` as needed. Prefer targeted scripts in `Tests/` for quicker iteration.
- `ctest --test-dir build --parallel 8 --output-on-failure` runs every suite that needs no more than the host's build: the front ends' own, libraries, scope, the VM, the terminal, examples. Each has a home and a temporary folder of its own, so they can run side by side. A new suite goes into that list (`pscal_add_suite` in `CMakeLists.txt`): CI runs the list, and nothing that isn't in it. A program of the front ends' suites has 25 seconds; a Debug build may need more (`TEST_TIMEOUT=120`).
- `Tests/run_native_tests.sh [clike|pascal|rea|aether|exsh]` runs the front ends' suites with every program translated to C (`--native`), and fails if any of them ran in the VM.
- `Tests/run_sanitized_tests.sh [ctest options]` runs the same list on a build with AddressSanitizer and UndefinedBehaviorSanitizer (its first lines say how to configure one) and fails on any report, also from a program whose test passed. The `nightly` workflow runs it when `main` has moved, and so it does the graphics tests. A change that takes many files along, or a new parser, is worth a run before it goes up: `gh workflow run nightly.yml --ref <branch>`.
- `Tests/robustness/run.py` holds programs that are wrong, enormous or unlucky: 100,000 levels of everything that nests, inheritance circles, errors in units and in threads, reduced fuzz inputs. Each must end by itself, soon, with the right exit status and a few lines. The table in `waits.py` has the programs that wait: for a file, a pipe, a socket, a key or each other, while something ends them, a Ctrl-C or their own `halt` for one. A crash or a hang found in a compiler or the VM gets its program there: a line in a table, or a file in `Tests/robustness/inputs/`. `--app-shell EXSH` runs them as the iOS and Mac apps do.
- What the iOS and Mac apps have for a kernel (`components/pscal-core/src/runtime/vproc`) has two suites of its own, both only on a Mac. After any change there, or in what a shell or tool does at a signal or at its end, run both. `Tests/run_ios_vproc_tests.sh` tests the layer itself in about three minutes: tasks, signals, descriptors, streams, and the terminal against what Linux does. `Tests/run_exsh_ios_host_tests.sh` runs the shell, tools and programs as the apps do, `$IOS_HOST_TEST_JOBS` steps at a time (4 unless set). With `IOS_HOST_TEST_HELD=1` its threads are held up now and then, as on a busy machine (`Tests/ios_vproc/held_threads.c`), which brings up races that a quick one never shows: after a change to how tasks start, end or take signals, give it some rounds. The `nightly` workflow runs it that way, too. `Tests/tools/in_app_shell.sh`, with `$APP_SHELL` for its shell, stands in for a tool there: it runs the tool inside the apps' shell, where people have it. CI runs both suites, `micro`'s tests as the app has it (`ios/Tools/build_micro_embed_archive.sh --test`), and `ios/Tools/app_smoke_test.py` on the app itself in a simulator.
- GitHub is short of Macs, and a job that finds none within a quarter of an hour ends as cancelled. On `main` the `mac-again` workflow starts such jobs again. On a branch do it yourself, once the run has ended: `gh run rerun <run> --failed`.
- Library conformance lives under `Tests/libs/`. Each front end has its own harness; the Rea suite (`Tests/libs/rea/run_tests.py`) spins up an HTTP helper, inspects optional extended built-ins (yyjson, etc.), and exports `REA_TEST_EXT_BUILTINS`/`REA_TEST_HAS_YYJSON` so JSON checks are skipped when support is absent.
- Scope validation suites live in `Tests/scope_verify/` (`clike`, `pascal`, `rea`). The harnesses are manifest-driven and support `--only`, `--list`, `--seed`, and `--cmd` overrides. Rea's runner (`Tests/scope_verify/rea/rea_scope_test_harness.py`) materialises fixtures via `--update` and records reports under `Tests/scope_verify/rea/out/`.
- Test manifests (e.g., `Tests/scope_verify/rea/tests/manifest.json`) are generated through the corresponding `build_manifest.py`; regenerate them when adding or editing cases to keep fixtures in sync.
- VM 2.0 phase gate: `Tests/vm_diff_harness.py --vm-a <bin dir> --vm-b <bin dir>` runs the Pascal/CLike/Rea/Aether fixture corpora (plus an optional sample of benchmark generations from `components/aether/bench/results`) through two VM builds and byte-compares stdout/stderr/exit codes; resumable via its `--out` dir, exits nonzero on any reproducible diff. See Docs/pscal_vm2_plan.md §4.
- For exsh tests that don't include PSCAL extenstions, the output should always be identical to what the bash shell would produce
- For exsh shellbench (https://github.com/shellspec/shellbench) is used as both benchmarking and functionality verification
- Appropriate tests should always be run.  It is NEVER appropriate not to test.  At the very least you should verify that modified code compiles

## Coding Practices
- C11 style: 4-space indent, braces on same line, camelCase for functions, uppercase snake for macros.
- Concurrency is the default design target. Do not "fix" races by serializing whole applets/subsystems with global locks unless explicitly requested; prefer per-instance/per-session isolation and thread-safe state ownership.
- What waits for a time asks `CLOCK_MONOTONIC` whether it is over, and never counts its naps: on a slow or throttled machine each lasts up to three times as long. `HELD_THREADS_NAPS=3` (`Tests/ios_vproc/held_threads.c`) and smallclue's `test_waits.sh` stretch them for a test.
- Many compiler helpers rely on implicit global state; when adding new stacks (like the vtable tracker), ensure push/pop happen on every exit path.
- Keep allocations paired with frees; leak auditors assume matcher functions like `freeVTableClassList` exist.
- When adding VM builtins, append them to the end of the dispatch tables/registration arrays so legacy builtin IDs remain stable.
  Never insert new entries mid-table—shifting established builtin IDs breaks existing bytecode, so this **must never happen**.

## Versions
- exsh is `MAJOR.MINOR.PATCH` in `components/exsh/VERSION` (2.0.0 is the V.1R34 release): MAJOR for a change that breaks a script that worked before, MINOR for new features or changed behaviour, PATCH for fixes only. Bump it once per PSCAL release that changes exsh, not per commit, and add the release's entry to `components/exsh/CHANGELOG.md` at the same time. `exsh --version`, `$EXSH_VERSION` and `EXSH_VERSINFO` read it; `BASH_VERSION` stays `5.2.0(1)-exsh`.
- Aether's language version is `components/aether/VERSION` (YYYY-MM-DD-N), bumped only on language-affecting changes with `components/aether/tools/bump_version.py`.

## Workflow Tips
- Always read existing globals before introducing new ones—regressions often come from missing reset logic during module/unit compiles.
- Tests are slow; when editing the compiler, run at least the relevant front-end suite prior to broader sweeps.
- Document any env vars you touch (`SDL_VIDEODRIVER`, `RUN_SDL`, etc.) in commits/PRs; future agents look here for quick bootstrapping.
- Binaries tend to have both a --dump-ast-json and --dump-bytecode options which can provide substantial clues as to what is going on in the AST building and compilation portions of the code when debugging.
- Commit early and often—small, frequent commits keep iPadOS and desktop work in sync and avoid multi-thousand-file diffs that are hard to review or push.
- The Aether benchmark harness and the fine-tuning corpus and tools moved to the aether repo on 2026-10-17 (`components/aether/bench/`, `components/aether/training/`, `components/aether/tools/`); see that repo's CLAUDE.md.
- On the GPU/training hosts, do not default to tiny context windows or overly conservative output-token caps just to be "safe". Those machines are provisioned for large-context benchmarking and training work. Start with a generous context and output budget, and only shrink it after a concrete memory-fit or latency problem is observed.
