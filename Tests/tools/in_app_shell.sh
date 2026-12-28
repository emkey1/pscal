#!/usr/bin/env bash
# Runs a tool (ls, git, rsync and so on) as the apps do, inside their shell's
# process. For test suites that take the tools' program, smallclue, as a file.
#
# usage: APP_SHELL=build/ios-host/bin/exsh in_app_shell.sh TOOL [ARGUMENT...]
exec "${APP_SHELL:?the shell in the apps\' flavour}" -c '"$0" "$@"' "$@"
