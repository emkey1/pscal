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

# Nothing a command compiles with may be shared by every command in the process.
bash "${ROOT}/Tests/ios_host_statics.sh" "${BUILD_DIR}"

# Run the targeted jobspec regression against the iOS-flavored binary.
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_subshell
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_cd_nested
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_deep_nesting
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_fd_above_stdio
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only proc_pid_fd_sourced
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_big_substitution
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_keeps_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_closed_stdout
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only closed_stdout_bash5
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_applets_closed
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_applets_closed_stdin
# Every bash_parity_export* test, by substring.
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_export
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_read_fields
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_prefix_order
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_readonly_prefix
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_unset_local
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_set_list
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_now
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_substitution
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_exit_loop
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_kill_zero
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_kill_running_subshell
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_own_group
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_group_signal
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only group_signal_foreground
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_shell_number
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_job_signal
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_kill_new_job
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_signals
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_exit_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_keeps_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exit_trap_in_substitution
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_control_in_functions
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_read_limit
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only timeout_nested_shell
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_kill_self
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_kill_ended
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exit_trap_program
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_program
python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_stdin
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_env_program
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_nohup_program
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stale_pwd
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_compound_pipeline
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_reader_left_stage
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_background_group
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_background_pids
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_background_release
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loops_start_together
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_path_names_together
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_options_together
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_background_starter
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_background_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_job_own_state
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_debug_trap_stage
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stage_word_fails
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_job_words
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only trap_chld_children
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_wait_killed
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_beside_job
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_wait_every_job
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_syntax_error
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only syntax_error_text_runs_out
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_empty_body
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_printf_long
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_printf_conversions
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_substitution
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_eof
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_closed_stdout
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_wait
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_group_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_nested_shell_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_set_not_inherited
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_assign_pipeline
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_subshell_close_paren
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_assign_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_redirect_failure
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_combined_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only combined_redirect_append
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_option_flags
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_and_or_list
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_backslash_escape
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_quoted_glob
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_set_flags
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_condition_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_bare_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_empty_stage
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_builtin_failure
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_failure
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_exec_empty_name
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_procsub_on_fd
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_redirect_word_turn
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_dbracket_redirect_word
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_indirect_positional
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_procsub_writer_on_fd
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_procsub_forms
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only procsub_source
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_bang_param_ops
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stdout_stays_closed
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_dup_word_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stage_stdio_reuse
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stdin_redirect_loop
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_heredoc_escapes
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_big_here
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_array_literal
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_tilde
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_param_ops
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_ifs_join
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_ifs_literal
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only ifs_literal_bash5
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_double_bracket
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_brace_expansion
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_printf_forms
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_set_options
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_special_vars
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_append_and_names
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_arith_ops
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_arith_errors
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_ansi_c_quoting
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_heredoc_lines
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_eval_source_state
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_traps_named
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_delivery
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_alias_text
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_process_subst
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_declare_unset
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_condition_list
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_skip
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash5_forms
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_alias_type_lookup
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_negated_errexit
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_alias_option_lookup
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_posixly_correct_aliases
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_return_in_loop
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_read_write_redirect
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_return_trap
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_bracket_word
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_glob_locale
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_history_options
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stray_rparen
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only stray_rparen_status
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only nohup_trap_hup
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash5_trap_entry_ignored
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only exsh_version
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash5_history_options
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only dbracket_collate
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_eval_after_eval
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_depth
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_exit_stages
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_nested_calls
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_test_literal
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_control_in_substitution
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_call_stack
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_stage_jobs
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_job_lines
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_job_specs
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_ulimit
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_mkfifo
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_conditions
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_loop_errexit
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_long_lists
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_substitution_file
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only substitution_file_job
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_redirect_targets
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_pipestatus_not
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash_parity_trap_debug_function
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only command_v_applets_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only compiler_dump_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only fstat_regular_file_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only who_file_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only task_mask_routes_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only ssh_keygen_forms_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only jobspec
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only jobs_wait_all
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only jobspec_kill
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only watch_top_vproc
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only watch_top_foreground_vproc
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only watch_local_script_path_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only lps_shell_label
# Every bash5_* test, by substring.
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only bash5_
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only epoch_variables
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only many_descriptors_reach_children
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only top_tree_default
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only lps_tree_option
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only kernel_tree_root
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_help_grep_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_empty_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_clike_head_ios
# A script's `cmd &` starts its children with SIGINT ignored, and a frontend then
# hung for good waiting for the SIGINT catcher to stop.
( trap '' INT; RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_clike_head_ios )
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontend_status_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_rea_head_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_frontend_stage_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontends_at_once_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontends_at_once_run_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontends_at_once_aether_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only vm_files_follow_cd_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only imports_follow_cd_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_redirect_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_pipe_redirect_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_redirect_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_dual_stream_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_dual_stream_shell_vproc_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_abs_log_redirect_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_abs_log_redirect_shell_vproc_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_simple_web_redirect_ios
RUN_VPROC_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only pipeline_bg_tool_simple_web_redirect_shell_vproc_ios
RUN_VPROC_TESTS=1 RUN_IOS_TIME_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only time_frontend_example
RUN_VPROC_TESTS=1 RUN_IOS_FRONTEND_STDIN_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontend_stdin_findprimes_direct
RUN_VPROC_TESTS=1 RUN_IOS_FRONTEND_STDIN_TESTS=1 python3 "${HARNESS}" --executable "${EXE}" --only frontend_stdin_findprimes_time

# Runs under its own throwaway roots, not the harness: a regression here removes files.
bash "${ROOT}/Tests/ios_vproc/test_empty_path.sh" "${EXE}"
# $HOME names the home as pwd and realpath do (/home), under its own throwaway root.
bash "${ROOT}/Tests/ios_vproc/test_virtual_home.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_kill_blocked.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_kill_vm_reader.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_kill_last_stage.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_cancel_wait_race.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_killed_rows.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_dev_stdio.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_thread_end_streams.sh" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_closed_pipe.sh" "${EXE}"
python3 "${ROOT}/Tests/ios_vproc/test_thread_end_raw_mode.py" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_imports_cache.sh" "${EXE}"
python3 "${ROOT}/Tests/ios_vproc/test_termios_base.py" "${EXE}"
bash "${ROOT}/Tests/ios_vproc/test_applets.sh" "${EXE}"
# Shells, applets and jobs that run at the same time, and more of them than there is room for.
bash "${ROOT}/Tests/ios_vproc/test_together.sh" "${EXE}"
# Tools and programs that are killed in the middle of something, and what they leave to the others.
bash "${ROOT}/Tests/ios_vproc/test_killed_tools.sh" "${EXE}"
# Programs that are wrong, enormous or unlucky, each run as a tool inside the shell's process.
python3 "${ROOT}/Tests/robustness/run.py" --app-shell "${EXE}"
# Root, su, sudo and passwd: who a task is and what a normal user may not touch.
bash "${ROOT}/Tests/run_ios_root_regression.sh" "${EXE}"

# How the line editor wraps, which only shows on a terminal.
RUN_VPROC_TESTS=1 python3 "${INTERACTIVE_HARNESS}" --executable "${EXE}" --only line_wrap
# What Ctrl-C, Ctrl-Z, Ctrl-\ and a kill do to a line at the prompt.
RUN_VPROC_TESTS=1 python3 "${INTERACTIVE_HARNESS}" --executable "${EXE}" --only interactive_keys

# Optional interactive PTY signal regressions. Enable explicitly while
# debugging local Ctrl-C/Ctrl-Z behavior:
#   RUN_INTERACTIVE_SIGNAL_TESTS=1 Tests/run_exsh_ios_host_tests.sh
if [ "${RUN_INTERACTIVE_SIGNAL_TESTS:-0}" = "1" ]; then
  RUN_VPROC_TESTS=1 python3 "${INTERACTIVE_HARNESS}" --executable "${EXE}"
fi
