#!/usr/bin/env bash
# tools/ci_apps_to_check.sh, in a repository of its own: what makes CI build the apps, and what doesn't.
set -euo pipefail
script="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/tools/ci_apps_to_check.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/ci_apps.XXXXXX")"
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GITHUB_REPOSITORY
cd "$work"
git init -q -b main .
git config user.name test
git config user.email test@example.invalid
mkdir -p Docs/archive Tests/examples Tests/libs components .github/workflows
touch Docs/page.md Docs/archive/old.md Tests/examples/run.py Tests/libs/run.py CHANGELOG.md .github/workflows/{ci,hygiene}.yml
git add .
gitlink() { git update-index --add --cacheinfo "160000,$1,components/$2"; }
gitlink 1111111111111111111111111111111111111111 pascal
git commit -qm base
base="$(git rev-parse HEAD)"

failures=0
# answer WANTED WHAT [FILE...]: what the script says once FILEs have changed
answer() {
    local wanted="$1" what="$2" file said
    shift 2
    git checkout -q -B try "$base"
    for file in "$@"; do
        case "$file" in
            components/*) gitlink 2222222222222222222222222222222222222222 "${file#components/}" ;;
            *) mkdir -p "$(dirname "$file")"; echo changed >> "$file"; git add "$file" ;;
        esac
    done
    [ $# -eq 0 ] || git commit -qm "$what"
    said="$("$script" "${asked:-$base}" 2> /dev/null)"
    if [ "$said" = "$wanted" ]; then
        echo "PASS: $what"
    else
        echo "FAIL: $what: $said, not $wanted"
        failures=$((failures + 1))
    fi
}
answer false "nothing changed"
answer false "notes and an archived page" CHANGELOG.md RELEASE_NOTES_V.1.md Docs/archive/old.md
answer false "a suite the apps don't run" Tests/examples/run.py
answer false "another workflow" .github/workflows/hygiene.yml
answer true "this workflow" .github/workflows/ci.yml
answer true "a component" components/pascal
answer true "a new component" components/new
answer true "a page of the app's" Docs/page.md
answer true "a library test, which the app holds" Tests/libs/run.py
answer true "a folder nobody has thought of" newfolder/file.c
answer true "a file of the apps' among others" CHANGELOG.md Tests/examples/run.py components/pascal
asked=0000000000000000000000000000000000000000 answer true "a commit that isn't here"
asked=" " answer true "no commit" CHANGELOG.md
[ "$failures" -eq 0 ] || exit 1
echo "All app check tests passed."
