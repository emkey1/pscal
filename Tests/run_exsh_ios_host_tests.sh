#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ROOT}/build/ios-host"
EXE="${BUILD_DIR}/bin/exsh"
# The exsh corpus and harnesses live in the exsh submodule since the repo split.
HARNESS="${ROOT}/components/exsh/tests/exsh_test_harness.py"
INTERACTIVE_HARNESS="${ROOT}/components/exsh/tests/exsh_interactive_test_harness.py"

# Configure (or reconfigure) the iOS-flavored host build.
cmake -S "${ROOT}" -B "${BUILD_DIR}" \
  -DPSCAL_FORCE_IOS=ON \
  -DVPROC_ENABLE_STUBS_FOR_TESTS=ON \
  -DENABLE_EXT_BUILTIN_3D=ON \
  -DPSCAL_NO_CLI_ENTRYPOINTS=OFF \
  -DPSCAL_BUILD_STATIC_LIBS=ON \
  -DSDL=OFF \
  -DPSCAL_USE_BUNDLED_CURL=OFF

# Build the exsh binary that exercises the vproc path.
cmake --build "${BUILD_DIR}" --target exsh

# The same shell with threads held up now and then, as on a busy machine. That finds races a quick one never shows.
# IOS_HOST_TEST_HELD=1: for every step. Otherwise only for the steps that ask for it.
HELD="${BUILD_DIR}/held"
mkdir -p "${HELD}"
cc -dynamiclib -o "${HELD}/held.dylib" "${ROOT}/Tests/ios_vproc/held_threads.c"
cc -DLIBRARY="\"${HELD}/held.dylib\"" -DPROGRAM="\"${EXE}\"" -o "${HELD}/exsh" "${ROOT}/Tests/ios_vproc/held_threads.c"
rm -f "${HELD}/loaded"
HELD_THREADS_LOADED="${HELD}/loaded" "${HELD}/exsh" -c :
[ -e "${HELD}/loaded" ] || { echo "the library that holds the threads up was not loaded"; exit 1; }
if [ "${IOS_HOST_TEST_HELD:-0}" = 1 ]; then
  EXE="${HELD}/exsh"
fi

# The steps below run $IOS_HOST_TEST_JOBS at a time. What a step prints is shown when it ends, and one that fails does
# not keep the others from running. Each has a temporary folder of its own, since $$ is the same number in every shell of
# the apps and the names of temporary files with it. Such a shell takes the home for /, so the folder is there as well.
JOBS="${IOS_HOST_TEST_JOBS:-4}"
RESULTS="$(mktemp -d /tmp/ios_host.XXXXXX)"
trap 'for d in "${RESULTS}" "${HOME}${RESULTS}"; do chmod -R u+w "$d" 2>/dev/null; rm -rf "$d"; done' EXIT
set +e
steps=0
run_step() {
  local own="${RESULTS}/tmp.${steps}"
  mkdir -p "${own}" "${HOME}${own}"
  # A script's background jobs start with SIGINT and SIGQUIT ignored, and their children with them.
  TMPDIR="${own}" perl -e '$SIG{INT} = $SIG{QUIT} = "DEFAULT"; exec @ARGV or die' "$@" \
    > "${RESULTS}/${steps}.log" 2>&1 < /dev/null
  echo "$? $*" > "${RESULTS}/${steps}.status"
  cat "${RESULTS}/${steps}.log"
}
step() {
  steps=$((steps + 1))
  while [ "$(jobs -rp | wc -l)" -ge "${JOBS}" ]; do sleep 0.1; done
  run_step "$@" &
}
# corpus NAME: the tests of the shell's corpus with NAME in their name
corpus() { step env RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only "$1"; }

# All these shells have the same root, and each is number 2 in it. This test reads /proc/2, so nothing runs beside it.
corpus proc_pid_fd_sourced
wait

# Nothing a command compiles with may be shared by every command in the process.
step bash "${ROOT}/Tests/ios_host_statics.sh" "${BUILD_DIR}"

corpus bash_parity_subshell
corpus bash_parity_cd_nested
corpus bash_parity_deep_nesting
corpus bash_parity_fd_above_stdio
corpus bash_parity_big_substitution
corpus bash_parity_substitution_keeps_redirect
corpus bash_parity_closed_stdout
corpus closed_stdout_bash5
corpus bash_parity_applets_closed
# Every bash_parity_export* test, by substring.
corpus bash_parity_export
corpus bash_parity_read_fields
corpus bash_parity_prefix_order
corpus bash_parity_readonly_prefix
corpus bash_parity_unset_local
corpus bash_parity_set_list
corpus bash_parity_trap_now
corpus bash_parity_trap_substitution
corpus bash_parity_trap_exit_loop
corpus bash_parity_kill_zero
corpus bash_parity_kill_running_subshell
corpus bash_parity_own_group
corpus bash_parity_kill_job_group
corpus bash_parity_group_signal
corpus group_signal_foreground
corpus bash_parity_shell_number
corpus bash_parity_job_signal
corpus bash_parity_kill_new_job
corpus bash_parity_exec_signals
corpus bash_parity_trap_exit_status
corpus bash_parity_trap_keeps_status
corpus bash_parity_exit_trap_in_substitution
corpus bash_parity_loop_control_in_functions
corpus bash_parity_read_limit
corpus timeout_nested_shell
corpus bash_parity_kill_self
corpus bash_parity_kill_ended
corpus bash_parity_exit_trap_program
corpus bash_parity_exec_program
step python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_stdin
corpus bash_parity_env_program
corpus bash_parity_nohup_program
corpus bash_parity_command_line_options
corpus bash_parity_startup_files
corpus bash_parity_first_line
corpus bash_parity_script_parameters
corpus bash_parity_stale_pwd
corpus bash_parity_compound_pipeline
corpus bash_parity_reader_left_stage
corpus bash_parity_background_group
corpus bash_parity_background_pids
corpus bash_parity_background_release
corpus bash_parity_loops_start_together
corpus bash_parity_path_names_together
corpus bash_parity_options_together
corpus bash_parity_background_starter
corpus bash_parity_background_redirect
corpus bash_parity_job_own_state
corpus bash_parity_debug_trap_stage
corpus bash_parity_stage_word_fails
corpus bash_parity_job_words
corpus trap_chld_children
corpus bash_parity_wait_killed
corpus bash_parity_wait_stopped_job
corpus bash_parity_kill_by_number
corpus bash_parity_error_words
corpus bash_parity_ignored_stops
corpus bash_parity_substitution_beside_job
corpus bash_parity_wait_every_job
corpus bash_parity_syntax_error
corpus syntax_error_text_runs_out
corpus bash_parity_empty_body
corpus bash_parity_printf_long
corpus bash_parity_printf_conversions
corpus bash_parity_exec_substitution
corpus bash_parity_substitution_eof
corpus bash_parity_substitution_closed_stdout
corpus bash_parity_substitution_wait
corpus bash_parity_group_redirect
corpus bash_parity_nested_shell_redirect
corpus bash_parity_set_not_inherited
corpus bash_parity_assign_pipeline
corpus bash_parity_assign_status
corpus bash_parity_redirect_failure
corpus bash_parity_combined_redirect
corpus combined_redirect_append
corpus bash_parity_option_flags
corpus bash_parity_and_or_list
corpus bash_parity_backslash_escape
corpus bash_parity_quoted_glob
corpus bash_parity_set_flags
corpus bash_parity_loop_status
corpus bash_parity_condition_status
corpus bash_parity_bare_redirect
corpus bash_parity_empty_stage
corpus bash_parity_builtin_failure
corpus bash_parity_exec_failure
corpus bash_parity_exec_empty_name
corpus bash_parity_procsub_on_fd
corpus bash_parity_redirect_word_turn
corpus bash_parity_dbracket_redirect_word
corpus bash_parity_indirect_positional
corpus bash_parity_procsub_writer_on_fd
corpus bash_parity_procsub_forms
corpus procsub_source
corpus bash_parity_bang_param_ops
corpus bash_parity_stdout_stays_closed
corpus bash_parity_dup_word_redirect
corpus bash_parity_stage_stdio_reuse
corpus bash_parity_stdin_redirect_loop
corpus bash_parity_heredoc_escapes
corpus bash_parity_big_here
corpus bash_parity_array_literal
corpus bash_parity_tilde
corpus bash_parity_param_ops
corpus bash_parity_ifs_join
corpus bash_parity_ifs_literal
corpus ifs_literal_bash5
corpus bash_parity_double_bracket
corpus bash_parity_brace_expansion
corpus bash_parity_printf_forms
corpus bash_parity_set_options
corpus bash_parity_special_vars
corpus bash_parity_append_and_names
corpus bash_parity_arith_ops
corpus bash_parity_arith_errors
corpus bash_parity_ansi_c_quoting
corpus bash_parity_heredoc_lines
corpus bash_parity_eval_source_state
corpus bash_parity_traps_named
corpus bash_parity_trap_delivery
corpus bash_parity_alias_text
corpus bash_parity_process_subst
corpus bash_parity_declare_unset
corpus bash_parity_condition_list
corpus bash_parity_loop_skip
corpus bash_parity_alias_type_lookup
corpus bash_parity_negated_errexit
corpus bash_parity_alias_option_lookup
corpus bash_parity_posixly_correct_aliases
corpus bash_parity_return_in_loop
corpus bash_parity_read_write_redirect
corpus bash_parity_return_trap
corpus bash_parity_bracket_word
corpus bash_parity_glob_locale
corpus bash_parity_history_options
corpus bash_parity_stray_rparen
corpus stray_rparen_status
corpus nohup_trap_hup
corpus exsh_version
corpus dbracket_collate
corpus bash_parity_eval_after_eval
corpus bash_parity_substitution_depth
corpus bash_parity_trap_exit_stages
corpus bash_parity_nested_calls
corpus bash_parity_test_literal
corpus bash_parity_loop_control_in_substitution
corpus bash_parity_call_stack
corpus bash_parity_stage_jobs
corpus bash_parity_job_lines
corpus bash_parity_job_specs
corpus bash_parity_ulimit
corpus bash_parity_mkfifo
corpus bash_parity_loop_conditions
corpus bash_parity_loop_errexit
corpus bash_parity_long_lists
corpus bash_parity_substitution_file
corpus substitution_file_job
corpus bash_parity_redirect_targets
corpus bash_parity_pipestatus_not
corpus bash_parity_trap_debug_function
# `eval`, `.` and a trap run in a task of their own, and `wait` there didn't find the script's jobs.
corpus bash_parity_wait_inside
corpus bash_parity_trap_ignored_programs
corpus bash_parity_trap_list
# A shell that timeout or xargs starts leaves the jobs of the one above alone.
corpus bash_parity_wait_beside_tools
# echo looked for its output once for each character.
corpus bash_parity_long_echo
corpus bash_parity_readonly_locals
corpus command_v_applets_ios
corpus help_every_command
# What a pattern or a cd -P gives comes from the apps' own translation of paths.
corpus bash_parity_glob_text
corpus bash_parity_cd_logical
corpus compiler_dump_ios
corpus fstat_regular_file_ios
corpus who_file_ios
corpus task_mask_routes_ios
corpus ssh_keygen_forms_ios
corpus jobspec
corpus jobs_wait_all
corpus watch_top_vproc
corpus watch_top_foreground_vproc
corpus watch_local_script_path_ios
corpus lps_shell_label
# Every bash5_* test, by substring.
corpus bash5_
corpus epoch_variables
corpus many_descriptors_reach_children
corpus top_tree_default
corpus lps_tree_option
corpus kernel_tree_root
corpus pipeline_help_grep_ios
corpus pipeline_empty_ios
corpus pipeline_clike_head_ios
# A script's `cmd &` starts its children with SIGINT ignored, and a frontend then
# hung for good waiting for the SIGINT catcher to stop.
step perl -e '$SIG{INT} = "IGNORE"; exec @ARGV' env RUN_VPROC_TESTS=1 \
  python3 "${HARNESS}" --executable "${EXE}" --only pipeline_clike_head_ios
corpus frontend_status_ios
corpus pipeline_rea_head_ios
corpus pipeline_frontend_stage_ios
corpus frontends_at_once_ios
corpus frontends_at_once_run_ios
corpus frontends_at_once_aether_ios
corpus vm_files_follow_cd_ios
corpus imports_follow_cd_ios
corpus pipeline_bg_redirect_ios
corpus pipeline_bg_pipe_redirect_ios
corpus pipeline_bg_tool_redirect_ios
corpus pipeline_bg_tool_simple_web_redirect_ios
corpus pipeline_bg_tool_simple_web_redirect_shell_vproc_ios
RUN_IOS_TIME_TESTS=1 corpus time_frontend_example
RUN_IOS_FRONTEND_STDIN_TESTS=1 corpus frontend_stdin_findprimes_direct
RUN_IOS_FRONTEND_STDIN_TESTS=1 corpus frontend_stdin_findprimes_time

# Small scripts against what bash prints for them, and Tab.
step python3 "${ROOT}/components/exsh/tests/tools/small_scripts.py" "${EXE}" --app \
  "${ROOT}/components/exsh/tests/tests/small_scripts.txt" "${ROOT}/components/exsh/tests/tests/known_differences.txt"
step env RUN_VPROC_TESTS=1 python3 "${INTERACTIVE_HARNESS}" --executable "${EXE}" --only interactive_tilde_completion

# The tools against what a GNU/Linux system's programs print.
step python3 "${ROOT}/src/smallclue/tests/run_tools.py" --app "${EXE}"

# Runs under its own throwaway roots, not the harness: a regression here removes files.
step bash "${ROOT}/Tests/ios_vproc/test_empty_path.sh" "${EXE}"
# $HOME names the home as pwd and realpath do (/home), under its own throwaway root.
step bash "${ROOT}/Tests/ios_vproc/test_virtual_home.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_kill_blocked.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_script_ends.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_kill_vm_reader.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_kill_last_stage.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_cancel_wait_race.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_killed_rows.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_dev_stdio.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_thread_end_streams.sh" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_closed_pipe.sh" "${EXE}"
step python3 "${ROOT}/Tests/ios_vproc/test_thread_end_raw_mode.py" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_imports_cache.sh" "${EXE}"
step python3 "${ROOT}/Tests/ios_vproc/test_termios_base.py" "${EXE}"
step bash "${ROOT}/Tests/ios_vproc/test_applets.sh" "${EXE}"
# Shells, applets and jobs that run at the same time, and more of them than there is room for.
step bash "${ROOT}/Tests/ios_vproc/test_together.sh" "${EXE}"
# Tools and programs that are killed in the middle of something, and what they leave to the others.
step bash "${ROOT}/Tests/ios_vproc/test_killed_tools.sh" "${EXE}"
# Those that a kill finds before they have begun, or when they have just ended.
step bash "${ROOT}/Tests/ios_vproc/test_late_threads.sh" "${EXE}"
# Programs that are wrong, enormous or unlucky, each run as a tool inside the shell's process.
step python3 "${ROOT}/Tests/robustness/run.py" --app-shell "${EXE}"
# The time that a large script takes to begin and end.
step python3 "${ROOT}/Tests/run_large_program_tests.py" --bin "$(dirname "${EXE}")" --only exsh-
# Root, su, sudo and passwd: who a task is and what a normal user may not touch.
step bash "${ROOT}/Tests/run_ios_root_regression.sh" "${EXE}"

# The shell on a terminal: how the line editor wraps, and what Ctrl-C, Ctrl-Z, Ctrl-\ and a kill do.
for part in 1 2 3 4; do
  step env RUN_VPROC_TESTS=1 python3 "${INTERACTIVE_HARNESS}" --executable "${EXE}" --part "${part}/4"
done
# With threads that take their time to begin, as each of the first locks they take comes a millisecond late.
step env RUN_VPROC_TESTS=1 HELD_THREADS_BEGIN=300:1 \
  python3 "${INTERACTIVE_HARNESS}" --executable "${HELD}/exsh" --only interactive_terminal_stays,interactive_killed_while_stopped,interactive_killed_in_substitution

# ssh, sftp and scp as far as they go without a server, and dvtm built for a device.
step bash "${ROOT}/Tests/run_ios_ssh_virtual_home_regression.sh"
step bash "${ROOT}/Tests/run_ios_sftp_hostname_regression.sh"
step bash "${ROOT}/Tests/run_ios_sftp_batch_path_regression.sh"
step bash "${ROOT}/Tests/run_ios_sftp_local_commands_regression.sh"
step bash "${ROOT}/Tests/run_ios_scp_authprompt_regression.sh" "${EXE}"
step bash "${ROOT}/Tests/run_ios_dvtm_sanity.sh"

# The tools' own suites, each command in a shell of the apps, git next to the system's. That shell takes $HOME for its
# root, so each suite has one of its own.
TOOLS="${ROOT}/Tests/tools/in_app_shell.sh"
tools() { step env APP_SHELL="${EXE}" SMALLCLUE="${TOOLS}" bash "${ROOT}/Tests/tools/in_own_home.sh" "$@"; }
for suite in path_truncate_smoke clone_regressions phase_a_parity mutation_parity remote_parity; do
  tools python3 "${ROOT}/Tests/smallclue/run_git_${suite}.py" --smallclue "${TOOLS}"
done
tools bash "${ROOT}/Tests/run_smallclue_rsync_regression.sh"
tools bash "${ROOT}/Tests/run_scp_recursive_regression.sh"

# These take a terminal's streams each, so one after the other.
wait
JOBS=1
corpus pipeline_bg_tool_dual_stream_ios
corpus pipeline_bg_tool_dual_stream_shell_vproc_ios
corpus pipeline_bg_tool_abs_log_redirect_ios
corpus pipeline_bg_tool_abs_log_redirect_shell_vproc_ios

wait
passed="$(cat "${RESULTS}"/*.status | grep -c '^0 ')"
echo "Of ${steps} steps ${passed} passed."
if [ "${passed}" -ne "${steps}" ]; then
  echo "Failed (exit status, command):"
  cat "${RESULTS}"/*.status | grep -v '^0 '
  exit 1
fi
