#!/bin/bash
# A mutable static in a frontend's compile path is shared by every command on iOS, where a
# pipeline's stages and a terminal's tabs are threads of one process. compiler.c's made
# `clike a | clike b` crash the whole app. Such a variable has to be PSCAL_THREAD_LOCAL.
# The same goes for the shell, the VM, the builtins and the applets: two `md` at once shared the
# marks of the page they were drawing.
# Usage: ios_host_statics.sh <iOS-flavoured build dir>. Lists what nm finds in writable data.
set -euo pipefail
BUILD_DIR="${1:?usage: ios_host_statics.sh <build dir>}"
if [ "$(uname)" != "Darwin" ]; then
    echo "SKIP ios_host_statics: nm -m is macOS only"
    exit 0
fi

# Read-only in practice, or process-wide on purpose. Add here only with a reason.
ALLOWED='
_holdPendingWarnings.registered
_aetherCollectionTypeAdvice.arrayNames
_aetherCollectionTypeAdvice.mapNames
_g_sigArity
_g_sigArityCount
_g_sigArityCap
_g_sigArityOnce
_break_requested
_interrupted
_alarm_fired
_win_resized
_client_x11_get_proto.data
_client_x11_get_proto.proto
_esc_txt
_compat_banner.check
_proposals_match.check
_pscalKexBannerRetryBudgetMs.cached
_dh_new_group1.gen
_dh_new_group1.group1
_dh_new_group14.gen
_dh_new_group14.group14
_dh_new_group16.gen
_dh_new_group16.group16
_dh_new_group18.gen
_dh_new_group18.group18
_moduli_filename
_crypto_int16_optblocker
_crypto_int32_optblocker
_crypto_int64_optblocker
_monotime_ts.gettime_failed
_default_ssh_port.port
_kex_default_pk_alg.pkalgs
_keywords
_log_facilities
_log_levels
_ssh_bzero
_cclasses
_signo
_pick_salt.salt
_helpers
_nhelpers
_ssh_init.called
_umac_ctx
_umac128_ctx
_g_pscal_ios_tty_lock
_g_pscal_ios_virtual_ttys
_pscal_ios_translate_etc_path.kPrefixes
_pscal_openssh_hostkey_dir.dirbuf
_pscal_openssh_hostkey_path.pathbuf
'

# The shell, the VM, the builtins and the applets: "FILE SYMBOL", under the reason it may be shared.
# Locks, once flags, conditions and thread keys are told by their names and are not listed.
# vproc.c and the terminal code beside it are the app's kernel, and are not looked at.
ALLOWED_SHARED='
# A host shell has these to itself. In the app they only serve as the pattern for a new tab, and
# each shell works on its own (shellRuntimeCreateContext).
shell.c _gShellRuntimeDefault
shell.c _gShellAliasTable
shell.c _gShellAliasTableCount
shell.c _gShellFunctionTable
shell.c _gShellFunctionTableCount
shell.c _gShellFunctionTableIndex
shell.c _gShellOptionTable
shell.c _gShellProcessExportFlags
# Atomic counters and flags, right for every thread.
shell.c _gShellCommandTextWanted
shell.c _gShellDebugSwitchGeneration
shell.c _gShellNameRefsMade
shell.c _gShellFuncNestSeen
shell.c _gShellFunctionChanges
shell.c _shellOpenHereBody.counter
builtin.c _gRandBaseSeed
builtin.c _gRandThreadCounter
builtin.c _s_pascalInteriorRefs
vm.c _gVmLiveCount
vm.c _gVmThreadJobsRunning
utils.c _g_type_tables_generation
builtin_network_api.c _g_http_session_gen
builtin_network_api.c _g_http_session_run
obj_header.c _g_obj_canary_claimed
# Changed only with their lock held.
ast.c _gShellWordRegistry
ast.c _gShellWordRegistryCount
ast.c _gShellWordRegistryEnabled
ast.c _gShellWordRegistryRoom
shell.c _gShellCollateCache
shell.c _gShellCollateCount
shell.c _gShellShimCookieHead
shell.c _gShellVmPool
shell.c _shellJobTextIntern.capacity
shell.c _shellJobTextIntern.count
shell.c _shellJobTextIntern.texts
builtin.c _gVmShimCookieHead
builtin.c _gVmStderrSharedShim
builtin.c _gVmStdinSharedShim
builtin.c _gVmStdoutSharedShim
builtin.c _vm_orig_termios
builtin.c _vm_termios_saved
builtin_network_api.c _g_http_session_locks
builtin_network_api.c _g_http_sessions
sqlite_builtins.c _sqliteHandleCapacity
sqlite_builtins.c _sqliteHandleTable
sqlite_builtins.c _sqliteUserLeft
yyjson_builtins.c _jsonHandleCapacity
yyjson_builtins.c _jsonHandleTable
runtime_clipboard.c _clipboard_fallback
runtime_clipboard.c _clipboard_fallback_len
sierpinski_threads.c _gSierpinskiPendingWorkers
sierpinski_threads.c _gSierpinskiWorkersReleased
utils.c _g_intern_table
vm.c _gVmProcRegistry
vm.c _gVmProcRegistryCount
vm.c _gVmBuiltinNeedsLockCache
vm.c _gVmBuiltinPointerBases
vm.c _gVmBuiltinTypeCache
vm.c _runtimeVTables
vm.c _s_disposeQuarantine
vm.c _s_disposeQuarantineNext
vm.c _s_integerAddressBlocks
vm.c _s_integerAddressCapacity
vm.c _s_integerAddressCount
vm.c _s_integerAddressTable
micro_app.c _gMicroBridgeStateCapacity
micro_app.c _gMicroBridgeStateCount
micro_app.c _gMicroBridgeStates
micro_app.c _gMicroEditorAtWork
micro_app.c _gMicroEditors
micro_app.c _gMicroInputGates
nextvi_app.c _s_nextvi_session_cap
nextvi_app.c _s_nextvi_session_count
nextvi_app.c _s_nextvi_sessions
utmp_rec.c _gTerminalLogins
utmp_rec.c _gWriterCancelState
path_truncate.c _g_pathTruncateAlias
path_truncate.c _g_pathTruncateAliasLen
path_truncate.c _g_pathTruncateCancelState
path_truncate.c _g_pathTruncateMountCount
path_truncate.c _g_pathTruncateMounts
path_truncate.c _g_pathTruncatePrimary
path_truncate.c _g_pathTruncatePrimaryLen
path_truncate.c _g_pathTruncateReadOnlyMounts
path_truncate.c _g_procBaseSeeded
path_truncate.c _g_procBootId
path_truncate.c _g_procBootMonoNs
path_truncate.c _g_procBootTime
path_truncate.c _g_procDevicePrunePending
path_truncate.c _g_procPrunePending
path_truncate.c _g_procRefreshLastDeviceMs
path_truncate.c _g_procRefreshLastDevicePruneMs
path_truncate.c _g_procRefreshLastFullMs
path_truncate.c _g_procRefreshLastNetMs
path_truncate.c _g_procRefreshLastPruneMs
path_truncate.c _g_procRefreshLastVmMs
path_truncate.c _g_procRefreshRoot
path_truncate.c _pathTruncateFetchPrefix.memo_canonical
path_truncate.c _pathTruncateFetchPrefix.memo_env
# Filled once, under a once flag or an atomic, and read afterwards.
builtins.c _gShellBuiltinEntries
builtins.c _gShellBuiltinTable
shell.c _gShellUtf8Locale
builtin.c _builtinRegistryHash
builtin.c _builtinTypeHash
builtin.c _builtin_registry
builtin.c _builtin_registry_capacity
builtin.c _builtin_registry_count
builtin.c _extra_vm_builtins
builtin.c _extra_vm_builtins_capacity
builtin.c _num_extra_vm_builtins
builtin.c _gBuiltinNameAliasCount
builtin.c _gBuiltinNameAliases
builtin.c _gBuiltinNameRejecterCount
builtin.c _gBuiltinNameRejecters
builtin.c _gCUntypedNode
builtin.c _gNewIntegerBaseNode
builtin.c _gThreadBuiltinAllowlist.body
builtin.c _gThreadBuiltinAllowlist.init
builtin.c _gThreadBuiltinAllowlistCount
builtin.c _g_core_builtin_masks.body
builtin.c _g_core_builtin_masks.init
builtin.c _g_effect_override_set
builtin.c _g_effect_overrides
builtin.c _g_effect_overrides_cap
builtin.c _g_extra_builtins_published
builtin.c _g_extra_builtins_published_count
builtin.c _g_language_only_ids
builtin.c _g_language_only_slot
builtin.c _g_shell_replaced
builtin.c _g_shell_replaced_count
builtin.c _g_shell_view
builtin.c _g_shell_view_used
builtin.c _vmBuiltinDispatchTable
vm.c _vmInterpretProgram.dispatch_table
vm.c _vmRunEndFns
vm.c _vmInterpretProgram.dispatch_table_state
obj_header.c _g_long_double_box_destructor_registered
obj_header.c _g_obj_destructor_registered
obj_header.c _g_obj_destructors
utils.c _g_array_obj_destructor_registered
utils.c _g_channel_destructor_registered
utils.c _g_closure_env_destructor_registered
utils.c _g_enum_obj_destructor_registered
utils.c _g_file_obj_destructor_registered
utils.c _g_map_destructor_registered
utils.c _g_mstream_destructor_registered
utils.c _g_pointer_obj_cache_ready
utils.c _g_pointer_obj_destructor_registered
utils.c _g_record_obj_cache_state
utils.c _g_record_obj_destructor_registered
utils.c _g_set_obj_destructor_registered
utils.c _g_string_obj_destructor_registered
utils.c _g_task_destructor_registered
registry.c _registry
runtime_paths.c _s_runtime_paths.0
runtime_paths.c _s_runtime_paths.1
runtime_paths.c _s_runtime_paths.2
runtime_paths.c _s_runtime_paths.3
runtime_paths.c _s_runtime_paths.4
runtime_paths.c _s_runtime_paths.5
runtime_paths.c _s_runtime_paths.6
runtime_paths.c _s_runtime_paths.7
runtime_paths.c _s_runtime_paths.8
runtime_paths.c _s_runtime_paths.9
systeminfo.c _gSiSplit
systeminfo.c _gSiText
integration.c _g_smallclue_registered_count
integration.c _g_smallclue_registered_names
core.c _gAppCommandRunner
path_truncate.c _g_pathTruncateProvisionHook
# Looked up on first use, with the same answer for whoever asks first.
core.c _gSmallclueProcessStartMonoNs
core.c _smallclueHostRealpathPath.found
core.c _smallclueHostStatPath.found
path_truncate.c _pathTruncateSnapshotProcVmState.found
path_truncate.c _pathTruncateSnapshotProcVmWorkers.found
pscal_hosts.c _resolve_system_freeaddrinfo.fn
pscal_hosts.c _resolve_system_getaddrinfo.fn
utmp_rec.c _layoutIs64.cached
utmp_rec.c _smallclueUtmpTerminalOpened.boot
vm.c _pscalVmCallFrameCeiling.cached
vm.c _pscalVmMutexesCeiling.cached
vm.c _pscalVmStackCeilingValues.cached
vm.c _pscalVmThreadsCeiling.cached
vm.c _vmPageRoundUp.page_size
# The VM and its signals: Ctrl-C and a stop reach every program in front.
builtin.c _g_vm_interrupt_broadcast
builtin.c _g_vm_sigint_pipe.0
builtin.c _g_vm_sigint_pipe.1
builtin.c _g_vm_sigint_seen
builtin.c _g_vm_signal_termios
builtin.c _g_vm_signal_termios_valid
builtin.c _g_vm_suspend_requested
globals.c _break_requested
# One for the app: pid 1, and the one drawing window.
init_app.c _initShutdownSignal
init_app.c _runitHup
init_app.c _runitServiceCount
init_app.c _runitServices
init_app.c _runitTerm
terrain_shader.c _gCurrentLighting
terrain_shader.c _gCurrentLightingPreset
terrain_shader.c _gCurrentPalette
terrain_shader.c _gCurrentPalettePreset
terrain_shader.c _gStyleInitialised
# The terminal that the host build stands in for, with one session. The app has none of it.
main.c _gHostBridgeDone
main.c _gHostBridgeResized
main.c _gHostBridgeStatus
# Switches and counters for debugging.
main.c _shellDebugLog.log_line
main.c _shellDebugLog.log_line_checked
main.c _shellDebugLogf.log_line
main.c _shellDebugLogf.log_line_checked
runner.c _runtimeDebugLogEnabled.enabled
runner.c _runtimeDebugLogEnabled.initialized
builtin.c _vmTraceStdoutEnabled.trace_mode
micro_app.c _microResizeTraceEnabled.cached
micro_app.c _pscalMicroNotifySessionWinsize.miss_log_budget
pscal_hosts.c _g_pscal_hosts_log_override
vm.c _gVmBuiltinCallCounts
vm.c _gVmBuiltinProfileEnabled
vm.c _gVmOpcodeCounts
vm.c _gVmOpcodeProfileEnabled
vm.c _gVmOpcodeProfileHeaderPrinted
vm.c _gVmOpcodeProfileStream
vm.c _gVmOpcodeProfileStreamOwned
vm.c _gVmShellBuiltinProfileCapacity
vm.c _gVmShellBuiltinProfileCount
vm.c _gVmShellBuiltinProfiles
vm.c _vmIosDebugLogf.debug_log
vm.c _vmIosDebugLogf.debug_log_checked
vm.c _vmIosDebugLogf.log_line
vm.c _vmIosDebugLogf.log_line_checked
vproc_test_app.c _gVprocTestDebug
vproc_test_app.c _vprocTestSpawnExec.msg
# Never written, or refused in the app (plugins).
od_app.c _smallclueOdCommand.dash
plugin_loader.c _g_ext_plugin_capacity
plugin_loader.c _g_ext_plugin_count
plugin_loader.c _g_ext_plugin_paths
'

list_writable() {
    nm -m "$1" 2>/dev/null | awk -v want="$2" '
        /\.o:$/ { obj = $1; sub(/:$/, "", obj); next }
        /\(__DATA,__data\)|\(__DATA,__bss\)|\(__DATA,__common\)|\(common\)/ {
            if ($NF !~ /^ltmp/ && (want == "" || index(want, " " obj " "))) print obj, $NF
        }'
}

# ssh, scp and sftp can run at once in the app as well, on threads of their own, so what one
# run keeps is PSCAL_SSH_THREAD_LOCAL. These go by file: openrsync has a log.c and a misc.c too,
# and the archive names both alike. ssh-keygen runs alone, and moduli is only part of it.
list_writable_openssh() {
    local dir="$BUILD_DIR/CMakeFiles/pscal_core_static.dir/third-party/openssh-10.7p2"
    [ -d "$dir" ] || return 0
    find "$dir" -name '*.c.o' ! -name 'ssh-keygen.c.o' ! -name 'moduli.c.o' | sort | while read -r object; do
        nm -m "$object" 2>/dev/null | awk -v obj="$(basename "$object")" '
            /\(__DATA,__data\)|\(__DATA,__bss\)|\(__DATA,__common\)|\(common\)/ {
                if ($NF !~ /^ltmp/) print obj, $NF
            }'
    done
}

list_writable_shared() {
    local objects="$BUILD_DIR/CMakeFiles"
    find "$objects/exsh.dir" "$objects/pscal_core_static.dir/components/pscal-core/src" \
        "$objects/pscal_core_static.dir/src/smallclue/src" "$objects/pscal_vm_static.dir" \
        -name '*.c.o' ! -path '*/runtime/vproc/*' | sort | while read -r object; do
        nm -m "$object" 2>/dev/null | awk -v obj="$(basename "$object" .o)" '
            /\(__DATA,__data\)|\(__DATA,__bss\)|\(__DATA,__common\)|\(common\)/ {
                if ($NF !~ /^ltmp/ && $NF !~ /([mM]utex|[mM]u|[lL]ock|[oO]nce|[cC]ond|[cC]v|[kK]ey)$/) print obj, $NF
            }'
    done
}

found=$(
    list_writable "$BUILD_DIR/libpscal_pascal_static.a" ""
    list_writable "$BUILD_DIR/libpscal_clike_static.a" ""
    list_writable "$BUILD_DIR/libpscal_rea_static.a" ""
    list_writable "$BUILD_DIR/libpscal_aether_static.a" ""
    list_writable "$BUILD_DIR/libpscal_json2bc_static.a" ""
    list_writable "$BUILD_DIR/libpscal_pscald_static.a" ""
    list_writable "$BUILD_DIR/libpscal_pscalasm_static.a" ""
    list_writable "$BUILD_DIR/libpscal_core_static.a" " compiler.c.o globals.c.o frontend_kind.c.o diagmap.c.o "
    list_writable_openssh
)

status=0
# A name is looked up without a pipe: grep -q leaves at the match, and a printf still writing would
# make the pipeline fail.
while read -r obj symbol; do
    [ -n "$symbol" ] || continue
    if ! grep -qx -- "$symbol" <<< "$ALLOWED"; then
        echo "FAIL ios_host_statics: $symbol in $obj is process-wide; make it PSCAL_THREAD_LOCAL"
        status=1
    fi
done <<< "$found"
shared=$(list_writable_shared)
if [ -z "$shared" ]; then
    echo "FAIL ios_host_statics: no objects of the shell and the VM under $BUILD_DIR/CMakeFiles"
    status=1
fi
while read -r obj symbol; do
    [ -n "$symbol" ] || continue
    # A second variable of one name in one function gets a number from the compiler, which any other change moves.
    [[ "$symbol" =~ ^(_[^.]+\.[^.]+)\.[0-9]+$ ]] && symbol=${BASH_REMATCH[1]}
    if ! grep -qxF -- "$obj $symbol" <<< "$ALLOWED_SHARED"; then
        echo "FAIL ios_host_statics: $symbol in $obj is shared by every tab; make it PSCAL_THREAD_LOCAL, or list it with the reason"
        status=1
    fi
done <<< "$shared"
# strtok keeps its place in libc's one static, which no nm of our data shows. Two loops starting
# together read each other's metadata through it. grep reads all of nm's output, as with pipefail
# -q could end nm early and hide a match.
if nm -u "$BUILD_DIR/bin/exsh" 2>/dev/null | grep -x _strtok > /dev/null; then
    echo "FAIL ios_host_statics: exsh calls strtok, whose place in a string is process-wide; use strtok_r"
    status=1
fi
# The same for what answers in one buffer of libc's: the macros in vproc_shim.h and pscal_ios_shim.h
# keep these from libc, so a reference means a source got past them. hcreate has one table per process.
for name in _basename _dirname _hcreate _hsearch _hdestroy; do
    if nm -u "$BUILD_DIR/bin/exsh" 2>/dev/null | grep -x "$name" > /dev/null; then
        echo "FAIL ios_host_statics: exsh calls ${name#_}, whose state is process-wide"
        status=1
    fi
done
# libc's getopt keeps its place for the whole process. An applet gets the per-thread one through thread_getopt.h.
for name in _getopt _getopt_long _optarg _opterr _optind _optopt _optreset; do
    if nm -u "$BUILD_DIR/bin/exsh" 2>/dev/null | grep -x "$name" > /dev/null; then
        echo "FAIL ios_host_statics: exsh uses libc's ${name#_}, whose state is process-wide; include thread_getopt.h"
        status=1
    fi
done

# setlocale is the whole app's, and libc crashes if two threads load a locale at once.
if nm -u "$BUILD_DIR/bin/exsh" 2>/dev/null | grep -x _setlocale > /dev/null; then
    echo "FAIL ios_host_statics: exsh calls setlocale, which is the whole app's; the macros in vproc_shim.h and pscal_ios_shim.h keep it from libc"
    status=1
fi

# libc's environment is the whole app's, and a capture of it for a command crashed when a client's
# unsetenv shifted it. Through pscal_ios_shim.h a client reads and changes the one it was given.
openssh_objects="$BUILD_DIR/CMakeFiles/pscal_core_static.dir/third-party/openssh-10.7p2"
if [ -d "$openssh_objects" ]; then
    while read -r object; do
        if nm -u "$object" 2>/dev/null | grep -xE '_(getenv|setenv|unsetenv|putenv|environ)' > /dev/null; then
            echo "FAIL ios_host_statics: $(basename "$object") uses libc's environment, which is the whole app's"
            status=1
        fi
    done < <(find "$openssh_objects" -name '*.c.o' | sort)
fi

[ "$status" -eq 0 ] && echo "PASS ios_host_statics"
exit "$status"
