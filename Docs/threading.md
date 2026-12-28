# Threading and Worker Pool Guide

The PSCAL virtual machine exposes a shared worker pool so front ends can offload
bytecode routines, VM builtins, or host callbacks onto background threads. The
enhanced task/pool model (naming, stats, pooling) is **intended for the exsh
shell front end**; other front ends still have basic worker support but should
not assume every exsh convenience is available. This guide collects the
conventions that apply across languages and shells so script authors can plan
thread names, size the pool, and interpret the metrics exposed by `ThreadStats`.

## Default policy

Concurrency is the default expectation across PSCAL runtime/front-end code.
When fixing cross-session bugs, prefer per-instance/per-session isolation (TLS,
session-scoped state, VM-context routing) over broad serialization locks.
Global single-instance locks should be treated as temporary diagnostics only,
unless a command explicitly documents single-instance behavior as a hard requirement.

## Thread naming conventions

Each worker keeps a printable identifier of at most 63 characters
(`THREAD_NAME_MAX` is 64 bytes, the NUL included). A longer name is cut to its
first 63 characters, so callers should place the most distinctive tokens
first; `ThreadLookup` then finds the thread by those 63 characters, not by the
longer name.
When no name is supplied the runtime falls back to `worker-<slot>` using the
pool index, ensuring that reused slots remain recognisable in diagnostic output
and across generations. Wrapper helpers in the Pascal
`Threading` unit and language front ends translate friendly helper names into
these records so handle lookups stay portable across runtimes.

`ThreadStats` returns both the numeric `id` and the `pool_generation` counter, so
reused workers can be distinguished even if they are assigned the same name.
Fields such as `paused`, `cancel_requested`, and `ready_for_reuse` mirror the
flags stored in the VM’s thread table, allowing monitoring dashboards to mirror
what the runtime observes.

Use `ThreadSetName(threadId, "label")` to assign human-readable identifiers to
workers and `ThreadLookup("label")` when you need to map those labels back to
handles from another part of the program. Both helpers fall back to the slot
owner when the caller executes inside an embedded VM so names remain visible to
all front ends. `ThreadSetName` also
works on a handle from `CreateThread`; in Pascal it returns a Boolean (True when
the name was set) and may be called as a statement. Renaming a thread drops its
old name, and `ThreadLookup` of a name no thread has (`ThreadLookup('nope')`)
returns -1.

## When a thread stops with a run-time error

A run-time error ends the thread it happens in. Its message goes to standard error
at once, and the main program and the other threads go on. `WaitForThread` gives 1
for that thread and `ThreadGetStatus` false.

The program does not then end as if all had gone well. When it reaches its end, its
exit status is the one the error would have had in the main program: 1 in CLike and
Rea, and in Pascal the error's number, such as 200 for a division by zero, or 1 for
an error Free Pascal has no number for. The first error counts. A status the program
gives itself is kept: `halt(n)` and `exit(n)`, 0 included, a nonzero result of
CLike's `main`, and a nonzero `ExitCode` in Pascal.

- In Aether, a branch of `par` that stops ends the whole program, with status 1.
- In Pascal, an exception that no `try` in its thread takes ends the whole program,
  with status 217.
- A builtin run as a task (`ThreadSpawnBuiltin`, `ThreadPoolSubmit`, Aether's
  `task_spawn`) reports through its own status only, and a thread that was cancelled
  has not failed. Neither changes the exit status.
- exsh ends with the status of its last command, as any shell does.

## How a program with threads ends

A program is over when its main part reaches its end, not when its last thread does.
Threads that still run are stopped then, wherever they are: one that waits for a file,
a pipe, a socket, a key, a channel or another thread waits no longer. Only a write that
has begun is finished first. If that is a write to a full pipe, the program ends when
somebody reads it.

- `halt` ends the whole program in whatever thread it is called, with its status. The
  first `halt` counts.
- Ctrl-C ends the program and all its threads at once, writes to a pipe included, and the
  exit status is 130.
- An HTTP session or a SQLite database that the program left open is closed. Ctrl-C ends
  a request or a query that is under way.

## What threads share

- **Global variables.** An assignment is never seen half done. `n := n + 1` is a read and
  a write, though, so two threads that count in one variable lose some: put a mutex around it.
- **Standard input and output.** One `writeln` or `printf` comes out in one piece, in the
  order in which the threads made the calls, in the iOS and Mac apps as anywhere else.
- **Files.** Several threads can use one file variable. `close` in one waits until a read
  or write in another is done.
- **Sockets.** Several threads can wait in `socketaccept` or `socketreceive` on one socket.
  Each connection or message goes to one of them.

A thread that waits holds nobody else up: the others go on, open files and print. The two
ends of a FIFO can be two threads of one program.

## Submitting builtins from Pascal

`ThreadPoolSubmit(Builtin, Args..., Options)` and `ThreadSpawnBuiltin` take the
builtin's arguments before the options record:
`ThreadPoolSubmit('delay', 10, ThreadOptionsQueue('queue'))` queues `Delay(10)`
on a thread named `queue`. The `Threading` unit's `PoolSubmitNamed(Builtin,
Name)` and `SpawnBuiltinNamed(Builtin, Name)` pass no arguments, so they are
for builtins that take none: `PoolSubmitNamed('delay', 'queue')` stops with
`Delay requires an integer argument`.

## Pool sizing and environment overrides

The VM lazily grows the worker pool up to `VM_MAX_WORKERS` (15 workers plus the
main thread). New slots are only reserved when a job cannot reuse an idle worker
and the cap has not been reached. All front ends
honour the optional environment variables `PSCAL_THREAD_POOL_SIZE` (Pascal,
CLike, Rea, Tiny) and `PSCALSHELL_THREAD_POOL_SIZE` (exsh). Set either variable
to an integer between `1` and `VM_MAX_WORKERS` to clamp the pool. Values outside
the range are ignored and the VM falls back to its lazy allocator.

These variables are read at process/VM startup; changing them after exsh (or an
embedded VM) has launched will not resize the active pool for that session.
Quick check: run `PSCALSHELL_THREAD_POOL_SIZE=3 build/bin/exsh -c "threadpoolsubmit delay 1 && threadstatsjson"` and confirm `pool_generation` entries show at most 3 workers. Values outside `1..15` are ignored and the pool grows lazily.

Interactive shells can export the shell-specific variable in `~/.exshrc`; the
repository template shows a commented example that also wires in a helper for
printing worker summaries. Pascal code can consult
`PSCAL_THREAD_POOL_SIZE` (or emit hints for operators) before queueing work; the
`ThreadingConfig` sample demonstrates a portable pattern for reading the
variable and reporting the configured cap alongside `ThreadStatsCount`.

## Cooperative cancellation and reuse

The worker loop respects `ThreadPause`, `ThreadResume`, `ThreadCancel`, and
`ThreadKill`, toggling per-thread atomics before resuming jobs or abandoning
assignments. Workers mark themselves `awaiting_reuse` once they have published a
result and stay parked until the caller consumes the status flag and releases
the slot, preventing accidental reuse while downstream code still holds a
handle. Cancelling a worker merely raises
`cancelRequested`; long-running routines are expected to poll their pause state
(e.g. between iterations) and exit promptly when the flag is raised. Submitting
jobs with `submitOnly` keeps the caller’s slot available so interactive shells
can continue handling input while background jobs drain the queue.

Safe vs. unsafe work on workers:
- Safe (exsh workers): pure computation; file/network I/O that is thread-safe in
  the host; VM builtins documented as thread-safe; DNS/HTTP helpers that do not
  touch terminal state.
- Avoid/unsafe (exsh workers): UI/SDL work; terminal/geometry updates
  (window-size calls, cursor rendering); host APIs that demand main-thread
  affinity (UIKit/SwiftUI bridges); builtins that mutate global state without
  locking (e.g., PATH_TRUNCATE/application-global env reshaping). These should
  stay on the foreground/main thread.
- Enforcement: exsh’s `threadpoolsubmit`/`threadspawnbuiltin` reject any
  builtin not on the thread-safe allowlist and set the last status to 1, so UI /
  terminal-bound operations are blocked from workers by default.

If a worker is cancelled or dies mid-job, queued work remains until a slot is
reused; consume `status_ready`/`result_consumed` promptly to avoid handle leaks,
and prefer cooperative cancellation so the worker can clean up.

## Interpreting `ThreadStats`

`ThreadStats` and `ThreadStatsCount` count only thread-pool workers. Threads
made with `BeginThread`, `CreateThread` or `spawn` do not appear in them.

`ThreadStats` returns an array of records with a stable schema. Each entry
includes lifecycle flags (`active`, `idle`, `status_ready`, `result_consumed`),
wall-clock timestamps (`queued_at`, `started_at`, `finished_at`), and a nested
`metrics` record. The `metrics.start` and `metrics.end` samples include CPU
runtime, microsecond-resolution `getrusage` totals, and resident-set estimates.
When a worker is still running, `ThreadStats` synthesises an `end` sample from
the current counters so monitors always receive up-to-date numbers.
`ThreadMetrics` is part of the public VM surface, so embedders can collect the
same data without round-tripping through a builtin.

For quick shell-level reporting, the `.exshrc` template wires a helper that
feeds `ThreadStats` into `pscjson2bc` or other text processors. Pascal, CLike,
and Rea code can call `ThreadStatsCount` (from the `Threading` unit) to gauge
pool pressure without materialising the full record array.
The default exsh rc also provides `threadpool` (Python-backed) to show id,
pool_generation, name, active/ready/status fields at a glance.

## Manual verification and benchmarking

Manual smoke tests help confirm concurrency changes before committing to a full
bench run:

- Run `build/bin/exsh components/exsh/examples/exsh/threading_demo` to confirm thread names,
  status handling, and cooperative cancellation behave as expected for the
  builtins allowed on worker threads.
- Run `build/bin/exsh components/exsh/examples/exsh/parallel-check github.com example.com` to
  queue DNS probes in parallel, tag workers with `ThreadSetName`, and release
  cached status/result pairs via `ThreadGetResult(..., true)` while the shell
  keeps running foreground commands.
- Run `build/bin/exsh components/exsh/examples/exsh/context_smoke` to exercise nested `exsh`
  launches that each install an isolated shell runtime context.
- Execute `build/bin/pascal components/pascal/examples/base/docs_examples/ThreadingConfig`
  after exporting `PSCAL_THREAD_POOL_SIZE=<n>` to verify Pascal observes the
  configured limit and reports worker usage through `ThreadStatsCount`.
- When adjusting pool sizing heuristics, compare throughput with Bash via the
  upstream `shellbench` harness. The project notes include recommended command
  lines and historical baselines for the `assign.sh`, `cmp.sh`, `eval.sh`,
  `null.sh`, `subshell.sh`, and `stringop1.sh` suites; keep exsh within a few
  percent of the tracked numbers while watching for `?` or `error` tallies that
  indicate control-flow regressions. Latest run:
  `tools/shellbench_cacheable/shellbench -s ../../build/bin/exsh,bash sample/assign.sh sample/cmp.sh sample/eval.sh sample/null.sh sample/subshell.sh sample/stringop1.sh`
  returned numeric counts across all cases (e.g., exsh `assign.sh: positional`
  ~84k/s vs bash ~437k/s; `subshell.sh: command subs` ~10.7k/s vs 1.6k/s).

Capturing the same metrics before and after a change helps isolate whether a
regression stems from pool contention (increasing queue times) or worker reuse
bugs (slots never returning to the idle state).

## Work plan (exsh threading/task model)

Status legend: [ ] pending, [~] in progress, [x] done

- [x] Clarify scope: enhanced pool/task model is exsh-only; other front ends keep basic workers.
- [x] Catalog safe vs. unsafe builtins/host ops for exsh workers; document and gate where needed (worker allowlist enforced).
- [x] Enforce main-thread affinity for UI/SDL/terminal-bound operations; add guards in exsh builtins (blocked by allowlist).
- [x] Harden cancellation/cleanup paths: ensure `status_ready`/`result_consumed` are cleared and slots return to idle; add tests (threadpool_smoke).
- [x] Verify env overrides are startup-only and add regression notes for pool sizing/env bounds (documented quick check).
- [x] Add shell-level diagnostics: a concise `threadpool` helper in exsh showing names, generation, and ready/status fields.
- [x] Benchmark/smoke tests: `components/exsh/examples/exsh/threading_demo`, `threadpool_smoke`, and `parallel-check` all pass (the DNS run requires network access to resolve hosts); shellbench rerun via `tools/shellbench_cacheable/shellbench -s ../../build/bin/exsh,bash ...` with all benchmarks returning numeric counts.
- [x] Per-VM shell context scaffold: allocate/free shell runtime state per VM, swap contexts when a VM is active, and ensure nested shell calls reuse the caller’s context so each exsh instance stays isolated.
- [x] Migrate remaining global shell state (jobs/arrays/traps/history) into the per-VM context and expose multi-instance entry points for iOS multi-window shells/background tasks.  Shell tool threads now install an isolated shell runtime context before running `exsh_main`, and new helpers `shellRuntimeActivateContext`/`shellRuntimeCurrentContext` let the iOS host select a context per window.
