#!/usr/bin/env bash
#
# Put the app's documentation in the bundle's Docs, which RuntimeAssetInstaller
# copies to ~/Docs. ios/AppDocs/README.md is its index, and the list: a page
# ships if the index links to it. Everything else in the repository's Docs is
# for people working on PSCAL (plans, specifications, notes on the app's
# insides) and stays out. Until 2026-12-22 the whole folder shipped.
#
# This empties the bundle's Docs first. bundle_aether_docs.sh and
# bundle_licences.sh then add Docs/Aether and Docs/Licenses.
#
# Usage: bundle_docs.sh <bundle_root>
set -euo pipefail

bundle_root="${1:?usage: bundle_docs.sh <bundle_root>}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
index="${root}/ios/AppDocs/README.md"
dest="${bundle_root}/Docs"

/bin/rm -rf "${dest}"
/bin/mkdir -p "${dest}"
/bin/cp -f "${index}" "${dest}/README.md"

count=0
while IFS= read -r page; do
    case "${page}" in
        Aether/* | Licenses/*) continue ;;
    esac
    if [ ! -s "${root}/Docs/${page}" ]; then
        echo "[bundle docs] error: ios/AppDocs/README.md links to Docs/${page}, which is missing or empty" >&2
        exit 1
    fi
    /bin/mkdir -p "$(dirname "${dest}/${page}")"
    /bin/cp -f "${root}/Docs/${page}" "${dest}/${page}"
    count=$((count + 1))
done < <(/usr/bin/grep -oE '\]\([^):]+\)' "${index}" | /usr/bin/sed 's/^](//;s/)$//')

[ "${count}" -gt 0 ] || { echo "[bundle docs] error: no pages in ${index}" >&2; exit 1; }
/usr/bin/touch "${bundle_root}/.bundle_docs.stamp"
echo "[bundle docs] staged the index and ${count} page(s) into ${dest}"
