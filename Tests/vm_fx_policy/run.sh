#!/usr/bin/env bash
# VM 2.0 Phase 6 (Docs/pscal_vm2_plan.md §6.3) regression suite: the --deny
# sandbox and the --fx-record/--fx-replay journal. Requires build/bin/pascal
# to already be built. Not previously wired into any automated runner --
# Tests/vm_fx_policy/replay_http_file.p existed but nothing ran it.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$(dirname "$SCRIPT_DIR")")"
PASCAL_BIN="$ROOT_DIR/build/bin/pascal"

. "$SCRIPT_DIR/../tools/harness_utils.sh"
harness_init

if [ ! -x "$PASCAL_BIN" ]; then
    echo "pascal binary not found at $PASCAL_BIN" >&2
    exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

# --- Case 1: --deny net rejects a network builtin cleanly ---------------
deny_out="$WORK_DIR/deny.out"
cat > "$WORK_DIR/net_test.pas" <<'EOF'
program NetTest;
var sess: integer;
begin
  sess := HttpSession();
  writeln('got session: ', sess);
end.
EOF
"$PASCAL_BIN" --deny net --no-cache "$WORK_DIR/net_test.pas" > "$deny_out" 2>&1
deny_status=$?
if [ "$deny_status" -eq 0 ]; then
    harness_report FAIL "vm_fx_deny_net" "--deny net rejects a network builtin" \
        "expected nonzero exit, got 0:\n$(cat "$deny_out")"
elif ! grep -q "denied by --deny/PSCAL_VM_DENY policy" "$deny_out"; then
    harness_report FAIL "vm_fx_deny_net" "--deny net rejects a network builtin" \
        "wrong diagnostic:\n$(cat "$deny_out")"
else
    harness_report PASS "vm_fx_deny_net" "--deny net rejects a network builtin"
fi

# --- Case 1b: --deny net rejects a raw socket builtin -----------------
# The socket* builtins had no effect classification, so they ran as pure.
cat > "$WORK_DIR/sock_test.pas" <<'EOF'
program SockTest;
var s: integer;
begin
  s := SocketCreate(0);
  writeln('socket: ', s >= 0);
end.
EOF
"$PASCAL_BIN" --deny net --no-cache "$WORK_DIR/sock_test.pas" > "$deny_out" 2>&1
deny_status=$?
if [ "$deny_status" -eq 0 ]; then
    harness_report FAIL "vm_fx_deny_net_socket" "--deny net rejects a socket builtin" \
        "expected nonzero exit, got 0:\n$(cat "$deny_out")"
elif ! grep -q "builtin 'socketcreate' denied by --deny/PSCAL_VM_DENY policy" "$deny_out"; then
    harness_report FAIL "vm_fx_deny_net_socket" "--deny net rejects a socket builtin" \
        "wrong diagnostic:\n$(cat "$deny_out")"
else
    harness_report PASS "vm_fx_deny_net_socket" "--deny net rejects a socket builtin"
fi

# --- Case 1c: --deny net reaches a builtin handed to the thread pool --
# A pooled/spawned builtin runs its handler on the worker, past the
# dispatch-time gate, so this used to print the lookup under --deny net.
cat > "$WORK_DIR/pool_test.pas" <<'EOF'
program PoolTest;
var t: integer;
begin
  t := ThreadPoolSubmit('dnslookup', 'localhost');
  WaitForThread(t);
  writeln('pool: ', ThreadGetResult(t, true));
end.
EOF
"$PASCAL_BIN" --deny net --no-cache "$WORK_DIR/pool_test.pas" > "$deny_out" 2>&1
deny_status=$?
if [ "$deny_status" -eq 0 ]; then
    harness_report FAIL "vm_fx_deny_net_thread_pool" "--deny net reaches a builtin queued on the thread pool" \
        "expected nonzero exit, got 0:\n$(cat "$deny_out")"
elif ! grep -q "builtin 'dnslookup' denied by --deny/PSCAL_VM_DENY policy" "$deny_out"; then
    harness_report FAIL "vm_fx_deny_net_thread_pool" "--deny net reaches a builtin queued on the thread pool" \
        "wrong diagnostic:\n$(cat "$deny_out")"
else
    harness_report PASS "vm_fx_deny_net_thread_pool" "--deny net reaches a builtin queued on the thread pool"
fi

# --- Case 1d: --deny proc lets halt end the program with its status ------
# halt/exit are proc-class, and the gate used to deny them: a program that
# ended with halt(n) under --deny proc printed its output and exited 1. Aether
# exits `fn main() -> Int` and its failed contracts through halt, and the
# benchmark and the MCP runner run under --deny net,proc.
cat > "$WORK_DIR/halt_test.pas" <<'EOF'
program HaltTest;
begin
  writeln('before');
  halt(3);
  writeln('after');
end.
EOF
"$PASCAL_BIN" --deny proc --no-cache "$WORK_DIR/halt_test.pas" > "$deny_out" 2>&1
deny_status=$?
if [ "$deny_status" -ne 3 ] || grep -q "denied by --deny" "$deny_out" || [ "$(cat "$deny_out")" != "before" ]; then
    harness_report FAIL "vm_fx_deny_proc_halt" "--deny proc lets halt end the program with its status" \
        "expected exit 3 and only 'before', got exit $deny_status:\n$(cat "$deny_out")"
else
    harness_report PASS "vm_fx_deny_proc_halt" "--deny proc lets halt end the program with its status"
fi

# --- Case 1e: --deny proc still rejects spawning work on a thread -------
cat > "$WORK_DIR/proc_pool_test.pas" <<'EOF'
program ProcPoolTest;
var t: integer;
begin
  t := ThreadPoolSubmit('dnslookup', 'localhost');
  WaitForThread(t);
  writeln('pool: ', ThreadGetResult(t, true));
end.
EOF
"$PASCAL_BIN" --deny proc --no-cache "$WORK_DIR/proc_pool_test.pas" > "$deny_out" 2>&1
deny_status=$?
if [ "$deny_status" -eq 0 ]; then
    harness_report FAIL "vm_fx_deny_proc_thread_pool" "--deny proc rejects a thread pool submission" \
        "expected nonzero exit, got 0:\n$(cat "$deny_out")"
elif ! grep -q "builtin 'threadpoolsubmit' denied by --deny/PSCAL_VM_DENY policy" "$deny_out"; then
    harness_report FAIL "vm_fx_deny_proc_thread_pool" "--deny proc rejects a thread pool submission" \
        "wrong diagnostic:\n$(cat "$deny_out")"
else
    harness_report PASS "vm_fx_deny_proc_thread_pool" "--deny proc rejects a thread pool submission"
fi

# --- Case 2: record -> mutate live state -> replay must match record ------
export VM_FX_TEST_TMP="$WORK_DIR"
export VM_FX_HTTP_TARGET="$WORK_DIR/http_target.txt"
echo "original content" > "$VM_FX_HTTP_TARGET"

record_out="$WORK_DIR/record.out"
"$PASCAL_BIN" --fx-record "$WORK_DIR/journal.fx" --no-cache "$SCRIPT_DIR/replay_http_file.p" > "$record_out" 2>&1
record_status=$?

echo "MUTATED between record and replay -- replay must not see this" > "$VM_FX_HTTP_TARGET"

replay_out="$WORK_DIR/replay.out"
"$PASCAL_BIN" --fx-replay "$WORK_DIR/journal.fx" --no-cache "$SCRIPT_DIR/replay_http_file.p" > "$replay_out" 2>&1
replay_status=$?

if [ "$record_status" -ne 0 ] || [ "$replay_status" -ne 0 ]; then
    harness_report FAIL "vm_fx_record_replay_match" "record/replay round-trip is immune to live-state mutation" \
        "record exit=$record_status replay exit=$replay_status\nrecord:\n$(cat "$record_out")\nreplay:\n$(cat "$replay_out")"
elif ! diff -q "$record_out" "$replay_out" > /dev/null 2>&1; then
    harness_report FAIL "vm_fx_record_replay_match" "record/replay round-trip is immune to live-state mutation" \
        "output mismatch (replay likely re-fetched live state instead of using the journal):\n$(diff -u "$record_out" "$replay_out")"
else
    harness_report PASS "vm_fx_record_replay_match" "record/replay round-trip is immune to live-state mutation"
fi

# --- Case 3: replay against a truncated/corrupt journal aborts cleanly ---
truncated_out="$WORK_DIR/truncated.out"
head -c 20 "$WORK_DIR/journal.fx" > "$WORK_DIR/journal_truncated.fx" 2>/dev/null
"$PASCAL_BIN" --fx-replay "$WORK_DIR/journal_truncated.fx" --no-cache "$SCRIPT_DIR/replay_http_file.p" > "$truncated_out" 2>&1
truncated_status=$?

if [ "$truncated_status" -eq 0 ]; then
    harness_report FAIL "vm_fx_replay_corrupt_journal" "replay against a truncated journal aborts cleanly" \
        "expected nonzero exit, got 0:\n$(cat "$truncated_out")"
elif ! grep -q "fx replay journal mismatch" "$truncated_out"; then
    harness_report FAIL "vm_fx_replay_corrupt_journal" "replay against a truncated journal aborts cleanly" \
        "expected a journal-mismatch diagnostic:\n$(cat "$truncated_out")"
else
    harness_report PASS "vm_fx_replay_corrupt_journal" "replay against a truncated journal aborts cleanly"
fi

# --- Case 4: the sys class, and exsh's `builtin` command under --deny -----
# SystemInfo is class sys (its own): --deny sys refuses it, --deny proc does not.
# exsh's `builtin NAME` calls a handler past the VM's dispatch gate, and ran
# `builtin DnsLookup` under --deny net until the shell checked the list itself.
cat > "$WORK_DIR/sys_test.pas" <<'PAS'
program SysTest;
begin
  writeln(Length(SystemInfo('os')) > 0);
end.
PAS
EXSH_BIN="$ROOT_DIR/build/bin/exsh"
sys_out="$WORK_DIR/sys.out"
"$PASCAL_BIN" --deny sys --no-cache "$WORK_DIR/sys_test.pas" > "$sys_out" 2>&1
sys_status=$?
proc_out=$("$PASCAL_BIN" --deny proc --no-cache "$WORK_DIR/sys_test.pas" 2>&1)
exsh_out=$("$EXSH_BIN" --deny sys,net -c 'builtin SystemInfo os; echo "sys=$?"; builtin DnsLookup localhost; echo "net=$?"; builtin SystemInfo cpu.logical >/dev/null 2>&1 || echo guarded' 2>&1)
exsh_ok=$("$EXSH_BIN" --deny net -c 'builtin SystemInfo cpu.logical' 2>&1)
if [ "$sys_status" -eq 0 ] || ! grep -q "denied by --deny" "$sys_out"; then
    harness_report FAIL "vm_fx_deny_sys" "--deny sys refuses SystemInfo, --deny proc does not" "$(cat "$sys_out")"
elif [ "$proc_out" != "TRUE" ] && [ "$proc_out" != "true" ]; then
    harness_report FAIL "vm_fx_deny_sys" "--deny sys refuses SystemInfo, --deny proc does not" "under --deny proc: $proc_out"
else
    harness_report PASS "vm_fx_deny_sys" "--deny sys refuses SystemInfo, --deny proc does not"
fi
if ! printf '%s\n' "$exsh_out" | grep -qx "sys=1" || ! printf '%s\n' "$exsh_out" | grep -qx "net=1" \
   || ! printf '%s\n' "$exsh_out" | grep -q "builtin: SystemInfo denied by --deny sys" \
   || ! printf '%s\n' "$exsh_out" | grep -qx "guarded" || printf '%s\n' "$exsh_out" | grep -q "127.0.0.1"; then
    harness_report FAIL "exsh_builtin_deny" "exsh's builtin command honours --deny" "$exsh_out"
elif ! [ "$exsh_ok" -ge 1 ] 2>/dev/null; then
    harness_report FAIL "exsh_builtin_deny" "exsh's builtin command honours --deny" "under --deny net: $exsh_ok"
else
    harness_report PASS "exsh_builtin_deny" "exsh's builtin command honours --deny"
fi

# --- Case 5: a refusal is one line, and --deny proc is the shell's "builtins only" ---
# Pascal printed its crash context and stack dump after the refusal; exsh's
# control flow and builtins were class proc, so --deny proc refused them all.
if grep -q "Crash Context\|execution Failed\|VM_DEBUG\|State Dump" "$sys_out"; then
    harness_report FAIL "vm_fx_deny_one_line" "a --deny refusal prints no crash dump" "$(cat "$sys_out")"
else
    harness_report PASS "vm_fx_deny_one_line" "a --deny refusal prints no crash dump"
fi
shell_out=$("$EXSH_BIN" --deny proc -c 'f() { echo "f $1"; }; if true && [ 1 -lt 2 ]; then echo ok; fi; f x; x=$(echo sub); echo "$x"; for i in 1 2; do printf "%s\n" "$i"; done | while read l; do echo "l$l"; done; ls / >/dev/null; echo "ls=$?"; (exec ls /) ; echo "exec=$?"' 2>&1)
shell_want='ok
f x
sub
l1
l2'
if [ "${shell_out#"$shell_want"}" = "$shell_out" ] \
   || ! printf '%s\n' "$shell_out" | grep -qx "ls=126" || ! printf '%s\n' "$shell_out" | grep -qx "exec=126" \
   || ! printf '%s\n' "$shell_out" | grep -q "ls: running a program is denied by --deny proc"; then
    harness_report FAIL "exsh_deny_proc" "exsh --deny proc runs builtins and refuses programs" "$shell_out"
else
    harness_report PASS "exsh_deny_proc" "exsh --deny proc runs builtins and refuses programs"
fi

harness_summary "vm_fx_policy"
harness_exit_code
exit $?
