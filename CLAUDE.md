# CLAUDE.md — PBuild (PSCAL umbrella)

Standing environment facts and policies for every session. Coding practices
and test-harness details live in [AGENTS.md](AGENTS.md); deep operational lore
lives in the auto-memory files (this file wins if they disagree).

## Repo layout and branches

- This is the thin umbrella/integrator repo. The real code lives in git
  submodules under `components/`: `pscal-core`, `rea`, `aether`, `clike`,
  `pascal`, `exsh` (all public under github.com/emkey1). Dependency chain:
  aether → rea → pscal-core.
- PBuild's `CMakeLists.txt` lists component sources as plain relative paths
  (`components/<name>/src/...`), so the build compiles the submodule working
  trees directly. There is no FetchContent in the umbrella and no
  `build/_deps/`. **Edit `components/<name>/` and rebuild — the recorded
  gitlink SHA has no effect on a local incremental build.** (The SHA matters
  only where sources are re-materialised from git: fresh clones, CI checkout,
  and `tools/deploy_aether_to_hosts.sh`, which builds the pinned SHA.)
- aether additionally vendors rea+pscal-core as submodules under
  `components/aether/external/`. When pscal-core or rea change, those pins go
  stale and break the *standalone* aether build while PBuild stays green.
  Bump them as part of shipping (see Ship flow).
- All 11 submodules declare a tracking branch in `.gitmodules` (`main`, except
  dvtm/micro/openrsync which use `master`), so **`git submodule update
  --remote`** advances every one to its branch tip; commit the resulting
  gitlinks. Git has no branch-tip gitlink mode — the superproject always
  records a SHA — so the commit step is unavoidable, but it no longer means
  hand-picking SHAs. This clone also sets `push.recurseSubmodules=on-demand`,
  which matters because `tools/check_submodule_refs.sh` fails CI on a gitlink
  whose commit was never pushed.
- `lib/pascal`, `lib/rea` and `lib/clike` are the source of the library units.
  Each of those frontend repos keeps a copy in its own `lib/<language>`, so a clone
  of it works alone. After editing one here, run `tools/sync_frontend_units.sh`,
  commit in the frontend and bump its gitlink; CI fails if a copy differs.
- `third-party/libgit2` is upstream's, not a fork: GPLv2 with a linking exception,
  linked unmodified, with what PSCAL needs done from `CMakeLists.txt`. Never patch
  its files. `--remote` moves it to upstream's tip, so don't commit that move with
  the first-party bumps; moving it is a separate, tested change.
- **Active development branch is `main`.** Commit and push there directly.
  (`AetherLang` was the active branch early on, with `main` synced from it by
  fast-forward; that's no longer the case — as of 2026-07-03 `main` is
  current and `AetherLang` should be treated like any other branch, not a
  required landing spot.)
- **The Aether benchmark and fine-tuning material live in the aether repo**
  (moved 2026-10-17; their history before that stays here). Harness, replay,
  oracle, corpus and training tools are in `components/aether/tools/`; suites
  and archived results in `components/aether/bench/`; corpus, datasets, run
  configs and run records in `components/aether/training/`; per-run reports
  and the bench runbook in `components/aether/docs/benchmarks/` and
  `components/aether/docs/bench_runbook.md`. Work on them in an aether
  checkout and ship them like any aether change.

## Build and test

- Configure/build: `cmake --build build --target <aether|rea|pascal|clike|exsh>`
  (build dir already configured). Binaries land in `build/bin/`.
- A plain configure is `RelWithDebInfo` (`-O2 -g`). A build directory keeps the
  type it was first configured with, and one from before this default is `-O0`, so
  check `CMAKE_BUILD_TYPE` in its `CMakeCache.txt` before trusting a timing. Use
  `-DCMAKE_BUILD_TYPE=Debug` for a debugger or a sanitizer.
- Run frontends with `--no-cache` when testing compiler changes:
  `./build/bin/aether --no-cache prog.ae`.
- Full sweep: `ctest --test-dir build --parallel 8 --output-on-failure`, every suite
  that CI runs on a host build (`python3 Tests/run_all_suites.py` runs core, library
  and scope one after another). Consult
  the per-suite baselines before declaring regressions (memory:
  pscal-test-baseline has the itemized known failures).
- Aether language version: `components/aether/VERSION` (YYYY-MM-DD-N). Bump
  only on language-affecting changes via `components/aether/tools/bump_version.py`
  + CHANGELOG.
- Aether parse errors come from the AST parser (`ast_parser.c`), the default
  frontend since 2026-06-27. Grep the error string there first.

## Fleet

Which machines exist, their host names, counts and hardware, endpoints, ports,
the ssh user and credential locations are all private. They live in two untracked
files, never in this public repo:

- **`CLAUDE.local.md`**, beside this file. Claude Code loads it automatically;
  it holds the fleet table (see it for which machine is the "GPU host" or
  "training host" below, and for each host's memory), the T'Ra scheduler
  address and the credential table.
- **`~/.config/pscal/fleet.env`** (or `$PSCAL_FLEET_ENV`), `export NAME=value`
  lines that the tools read (aether's `tools/fleet_env.py`; shell drivers here
  such as `tools/deploy_aether_to_hosts.sh` `source` it): AETHER_DEPLOY_HOSTS
  (the autodeploy targets), AETHER_HOST_<ALIAS> and AETHER_TRAIN_SSH_USER (the
  training driver), AETHER_REMOTE_GPU_HOST, TRA_QUEUE_URL and the like.

Copy both to every machine that runs sessions or tools. Never put a host name
(short MagicDNS names included), a hardware model, a machine count, a tailnet
address or a credential location into a tracked file: tracked files say "the GPU
hosts", "the training host", or neutral aliases (`host-a` .. `host-g`, as the
archived benchmark records in aether do). Aether's public-hygiene check
(`fleet-hardware` rule) fails on them; pscal's CI runs it.

- **All shared-GPU LLM jobs go through the T'Ra scheduler** (address in
  `CLAUDE.local.md`, `$TRA_QUEUE_URL` for the tools) — never hit Ollama/LM
  Studio directly for batch work (direct hits caused the qwen3.6 contention
  mystery). Workflow: `GET /api/targets` (never guess names) → `/jobs/explain`
  → `POST /jobs` → poll `/jobs/{id}?wait=`. Max one job per endpoint; different
  endpoints in parallel is encouraged.

## Ship flow — do this after every verified fix, without being asked

1. Commit in the component repo(s) and push.
2. Bump dependent gitlinks: if pscal-core or rea changed, update
   `components/aether/external/` pins (`git -C components/aether update-index
   --cacheinfo 160000,<sha>,external/<name>` or checkout+add) and push aether.
3. Bump the `components/` gitlinks in PBuild, commit, push `main`.
4. Autodeploy (post-commit hook → `tools/deploy_aether_to_hosts.sh`) builds the
   pushed SHA on every bench host (AETHER_DEPLOY_HOSTS). Verify it ran; confirm
   with `ssh <host> '~/aether-current/build/aether --version'` (hosts and user in
   CLAUDE.local.md) when in doubt. (No `bin/` on the hosts — that path is the
   local PBuild layout, not the deployed one; `deploy_aether_to_hosts.sh`
   verifies `build/aether`.)
5. If the language changed, also confirm the VERSION bump (step 0, really).

Never leave verified work uncommitted at the end of a task. The `/ship` skill
wraps steps 1–4.

## Long runs (anything over ~10 minutes)

- Run remote-and-detached (tmux on the GPU hosts) or local under
  `tmux + caffeinate`. Never the harness background Bash for hours-long jobs
  (they die on session interrupt/compaction) and never a foreground Bash call
  that can hit the 2-minute timeout.
- Drivers must be resumable: per-unit output + skip-finished check, `set -u`
  not `-e`, so any death resumes with no lost work. Inside a unit,
  aether's `tools/aether_doc_bench.py --resume --output-json <same path>` continues a
  killed run from its checkpoint: finished cases are kept, missing and
  infra-failed ones run, and a changed configuration is refused. When a run is
  done with a T'Ra destination (or is killed), it asks the queue to unload that
  model (`POST /api/llm/release`; the queue keeps it if a running job still uses
  it). A driver that runs the same model again next passes `--keep-loaded`.
- **Smoke-test every new script on one item and inspect the real output
  artifact before trusting it for a long/overnight run.** "Process alive" and
  completion echoes prove nothing. Watch macOS↔Linux mismatches (`timeout`
  absent on mac, `sed -i ''` vs `sed -i`).
- On completion, notify (PushNotification) rather than waiting to be polled.
  Status questions should be answerable from the run's own log/progress files.

## Budgets and result triage

- **Never use a serving tool's default context or a stingy output-token cap.**
  The GPU hosts have plenty of memory (CLAUDE.local.md): set context large (20k–32k minimum, 128k where it
  fits) and output budgets generous — reasoning models return EMPTY content
  when truncated. Ollama `/v1` silently ignores `options.num_ctx`; use
  `OLLAMA_CONTEXT_LENGTH` or a `PARAMETER num_ctx` model variant. Ollama
  keep-alive default (5 min) is too short; use 1h.
- **Sanity-check every eval score the moment it lands.** A bogus/surprising
  result (0/30 from a capable model) means immediate triage — gen_ok →
  returncodes → stderr histogram → sample generations — then fix and rerun.
  Never flag-and-move-on.
- Prefer parallel advancement across the fleet (via T'Ra) over serial
  measurement; idle GPU hosts are wasted money.

## Credentials — a hard rule

**NEVER write, append, or heredoc into a token/credential file. Read-only.**
(This is how tokens get corrupted and how leaks happen.) Where each credential
lives is in `CLAUDE.local.md`.

Never do unauthenticated HF downloads; we have a token — use it.

## Chips / spawned tasks

- When authoring a chip prompt, don't embed architecture snapshots (they go
  stale — the "translate.c rewriter" boilerplate cost five corrected sessions).
  Point at living docs (`components/aether/docs/parser_roadmap.md`, this file)
  and say "verify current architecture before editing".
- When picking up a chip, first check recent commits — it may already be done.

## Environment quirks

- macOS filesystem is case-insensitive; the GPU hosts are Linux. Never create
  paths differing only by case (the `Tools/` vs `tools/` split); `git add`
  can silently no-op across case variants.
- zsh: quote or escape `=`/globs in ad-hoc commands (`echo ===` fails with
  "== not found"; unmatched globs error with "no matches found").
- Use absolute paths in Bash tool calls; cwd does not persist reliably.
- Heredocs over ssh are fragile: write scripts locally, `scp`, run detached
  via `setsid`/tmux.
- Read a file before Writing over it (harness requirement); memory files
  included.
