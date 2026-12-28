#!/usr/bin/env bash
# Says whether the jobs that build and work the iOS and Mac apps (.github/workflows/ci.yml) have anything to check:
# prints "true" or "false", and why on stderr.
#
# usage: ci_apps_to_check.sh [BASE]
#
# "false" only if everything that differs from BASE, a commit those jobs have passed, is on the list below: files that
# no app holds and no app job reads. A file or folder that isn't on it counts as the apps', a new one included, and so
# does every submodule. The list the other way round, of what the apps are made of, had left out four of the six
# components, and the apps went unbuilt for changes in those.
#
# Without BASE it is the last commit of main whose CI run passed, asked of GitHub with gh ($GH_TOKEN,
# $GITHUB_REPOSITORY). Since a run passes only if its app jobs did, or had nothing to check, no change slips through
# when a run fails or is cancelled. If there is no such commit here, the answer is "true".
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

not_the_apps='^(RELEASE_NOTES_[^/]*\.md|CHANGELOG\.md|AGENTS\.md|CLAUDE\.md|CONTRIBUTING\.md|TODO|releases\.json'
not_the_apps+='|\.claude/.*|\.github/pull_request_template\.md|\.github/workflows/(create-release|hygiene|nightly|sdl-smoke)\.yml'
not_the_apps+='|Docs/archive/.*'
not_the_apps+='|Tests/(cache|data|examples|explore|http_tls|json2bc|manual|native_cache|pscalvm_frontend|rea_negatives|scope_verify|terminal_input|tiny|vm[^/]*)/.*'
not_the_apps+='|Tests/run_(native|pscalasm|tiny|json2bc|explore|cache|vm2_phase4|pscalvm_frontend)_tests\.sh)$'

say() {
    echo "$2" >&2
    echo "$1"
    exit 0
}

base="${1:-}"
if [ -z "$base" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
    base="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs?branch=main&event=push&status=success&per_page=1" \
        --jq '.workflow_runs[0].head_sha // empty')" || base=""
fi
[ -n "$base" ] || say true "No commit is known that passed: the apps are checked."
git cat-file -e "$base^{commit}" 2> /dev/null || say true "$base is not in this clone: the apps are checked."

changed="$(git diff --name-only --no-renames "$base" HEAD)"
[ -n "$changed" ] || say false "Nothing has changed since $base, which passed."
apps="$(grep -vE "$not_the_apps" <<< "$changed" || true)"
[ -n "$apps" ] || say false "Nothing in the apps has changed since $base, which passed."
say true "Changed since $base, which passed: $(head -20 <<< "$apps" | paste -sd ' ' -)"
