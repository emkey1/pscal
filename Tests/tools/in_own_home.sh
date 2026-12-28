#!/usr/bin/env bash
# Runs a test with a home and a temporary folder of its own, removed when it
# ends, so that suites can run side by side (ctest --parallel). The one lies in
# the other, since the home is all that an app's shell and tools can see: their
# /tmp is ~/tmp.
#
# usage: in_own_home.sh COMMAND [ARGUMENT...]
set -u
base="${TMPDIR:-/tmp}"
own="$(mktemp -d "${base%/}/suite.XXXXXX")" || exit 1
trap 'chmod -R u+w "$own" 2>/dev/null; rm -rf "$own"' EXIT
mkdir -p "$own/home/tmp" || exit 1
HOME="$own/home" TMPDIR="$own/home/tmp" "$@" < /dev/null
