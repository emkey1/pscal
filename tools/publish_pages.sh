#!/usr/bin/env bash
#
# Publish the App Store listing's privacy policy with GitHub Pages:
#
#   ios/AppStore/privacy-policy.md  ->  https://emkey1.github.io/pscal/privacy/
#
# The listing and the app's settings link there, and the policy promises that
# the page follows the app, so run this after every change to the policy.
#
# The gh-pages branch holds only what is written below: no source, no plans.
# The commit is made from the committed policy without a checkout, so the
# working tree is not touched.
#
#   tools/publish_pages.sh          commit to gh-pages and push it to origin
#   tools/publish_pages.sh --dry    make the commit, print it, don't push
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
policy=ios/AppStore/privacy-policy.md
git diff --quiet HEAD -- "${policy}" || { echo "$0: commit ${policy} first" >&2; exit 1; }

GIT_INDEX_FILE="$(mktemp -u "${TMPDIR:-/tmp}/pscal-pages.XXXXXX")"
export GIT_INDEX_FILE
trap 'rm -f "${GIT_INDEX_FILE}"' EXIT

# page <path>: put standard input in the branch at that path.
page() {
    git update-index --add --cacheinfo "100644,$(git hash-object -w --stdin),$1"
}

{ printf -- '---\ntitle: PSCAL privacy policy\n---\n\n'; git show "HEAD:${policy}"; } | page privacy/index.md
page index.md <<'PAGE'
---
title: PSCAL
---

# PSCAL

Four languages and a shell, for iPhone and iPad.

- [Privacy policy](privacy/)
- [Source code](https://github.com/emkey1/pscal)
- [Questions and bug reports](https://github.com/emkey1/pscal/issues)
PAGE
page _config.yml <<'PAGE'
title: PSCAL
theme: jekyll-theme-primer
PAGE
tree="$(git write-tree)"

parent=()
if git ls-remote --exit-code origin refs/heads/gh-pages >/dev/null; then
    git fetch -q --no-recurse-submodules origin gh-pages
    tip="$(git rev-parse FETCH_HEAD)"
    if [ "$(git rev-parse "${tip}^{tree}")" = "${tree}" ]; then
        echo "gh-pages is already up to date"
        exit 0
    fi
    parent=(-p "${tip}")
fi
commit="$(git commit-tree "${tree}" ${parent[@]+"${parent[@]}"} -m "Pages from $(git rev-parse --short HEAD)")"
git ls-tree -r --name-only "${commit}"
if [ "${1:-}" = --dry ]; then
    echo "not pushed: ${commit}"
    exit 0
fi
git push -q --no-recurse-submodules origin "${commit}:refs/heads/gh-pages"
echo "pushed ${commit}; Pages serves it in a minute or two: https://emkey1.github.io/pscal/privacy/"
