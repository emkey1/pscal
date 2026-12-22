#!/usr/bin/env bash
#
# Check a built PSCAL.app for what App Review and the bundled licences need:
# one privacy manifest, the export compliance key, every licence text, no
# executable besides the app's own, compressed or not, and no page in Docs that
# its index does not list (plans and other internal notes stay out).
#
# Usage: check_app_bundle.sh PATH/PSCAL.app
set -uo pipefail

app="${1:?usage: check_app_bundle.sh PATH/PSCAL.app}"
[ -d "${app}" ] || { echo "check_app_bundle: no such app: ${app}" >&2; exit 2; }
bad=0
fail() {
    echo "check_app_bundle: $*" >&2
    bad=1
}

/usr/bin/plutil -lint -s "${app}/PrivacyInfo.xcprivacy" || fail "no valid PrivacyInfo.xcprivacy"

key="$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "${app}/Info.plist" 2>/dev/null)"
[ "${key}" = "false" ] || fail "ITSAppUsesNonExemptEncryption is '${key}', not false"

index="${app}/Docs/Licenses/index.tsv"
if [ -s "${index}" ]; then
    while IFS=$'\t' read -r file _; do
        [ -s "${app}/Docs/Licenses/${file}" ] || fail "licence missing or empty: ${file}"
    done < "${index}"
else
    fail "no Docs/Licenses/index.tsv"
fi

while IFS= read -r file; do
    page="${file#"${app}"/Docs/}"
    case "${page}" in
        README.md | Licenses/*) continue ;;
    esac
    /usr/bin/grep -qF "](${page})" "${app}/Docs/README.md" || fail "not in the index of Docs: ${page}"
done < <(/usr/bin/find "${app}/Docs" -type f)

while IFS= read -r file; do
    fail "compressed payload: ${file#"${app}"/}"
done < <(/usr/bin/find "${app}" -name '*.deflate')

# A simulator Debug build has Xcode's own dylibs beside the app binary.
while IFS= read -r file; do
    case "${file#"${app}"/}" in
        PSCAL | PSCAL.debug.dylib | __preview.dylib) continue ;;
    esac
    case "$(/usr/bin/file -b "${file}")" in
        Mach-O*) fail "second executable: ${file#"${app}"/}" ;;
    esac
done < <(/usr/bin/find "${app}" -type f -size +3k)

[ "${bad}" -eq 0 ] && echo "check_app_bundle: ok: $(/usr/bin/wc -l < "${index}" | /usr/bin/tr -d ' ') licences, one executable"
exit "${bad}"
