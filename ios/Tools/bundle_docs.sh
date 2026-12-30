#!/usr/bin/env bash
#
# Put the app's documentation in the bundle's Docs, which RuntimeAssetInstaller
# copies to ~/Docs. ios/AppDocs/README.md is its index, and the list: a page
# ships if the index links to it. Everything else in the repository's Docs is
# for people working on PSCAL (plans, specifications, notes on the app's
# insides) and stays out. Until 2026-12-22 the whole folder shipped.
#
# A page comes from the repository's Docs, or from the docs folder of the
# language it is about. The app's copy differs a little: a program is called by
# its name, not build/bin/<name>, examples are in ~/Examples, source citations
# are gone, a link to a page's copy on GitHub is one to the copy here, and a link
# to a page that does not ship is plain text.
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
    source=""
    for folder in Docs components/{pascal,clike,rea,exsh,pscal-core}/docs; do
        [ -s "${root}/${folder}/${page}" ] && { source="${root}/${folder}/${page}"; break; }
    done
    if [ -z "${source}" ]; then
        echo "[bundle docs] error: ios/AppDocs/README.md links to ${page}, which is missing or empty" >&2
        exit 1
    fi
    /bin/mkdir -p "$(dirname "${dest}/${page}")"
    /bin/cp -f "${source}" "${dest}/${page}"
    count=$((count + 1))
done < <(/usr/bin/grep -oE '\]\([^):]+\)' "${index}" | /usr/bin/sed 's/^](//;s/)$//')

[ "${count}" -gt 0 ] || { echo "[bundle docs] error: no pages in ${index}" >&2; exit 1; }
/usr/bin/find "${dest}" -name '*.md' ! -name NextVi.md ! -path "${dest}/README.md" -print0 |
    /usr/bin/xargs -0 /usr/bin/perl -0pi -e '
        use File::Basename;
        use File::Spec;
        s/【.*?】//gs;
        s{(?:\./)?\bbuild/bin/}{}g;
        s{\bcomponents/(pascal|clike|rea|exsh)/examples/}{~/Examples/$1/}g;
        s{(?<![/\w])examples/(base|sdl)/}{~/Examples/pascal/$1/}g if $ARGV =~ m{/pascal_};
        my $here = dirname($ARGV);
        BEGIN { $docs = shift }
        s{\]\(https://github\.com/emkey1/[\w-]+/blob/main/docs/([\w./-]+\.md)(#[^)]*)?\)}
         {-e "$docs/$1" ? "](" . File::Spec->abs2rel("$docs/$1", $here) . ($2 // "") . ")" : $&}gei;
        s{\[([^\]]+)\]\((?!\w+:)([^)#\s]+\.md)(#[^)]*)?\)}
         {(-e "$here/$2" || $2 =~ /^Aether\//) ? $& : $1}ge;
    ' "${dest}"
/usr/bin/touch "${bundle_root}/.bundle_docs.stamp"
echo "[bundle docs] staged the index and ${count} page(s) into ${dest}"
