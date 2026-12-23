#!/usr/bin/env bash
#
# Check a built PSCAL.app for what App Review and the bundled licences need:
# one privacy manifest, the export compliance key, every licence text, no
# executable besides the app's own, compressed or not, and no page in Docs that
# its index does not list (plans and other internal notes stay out). A Mac app may
# have the Mac shell tab's launcher too, unless it is sandboxed as the App Store
# build is: then it has to have what the sandbox needs and not the launcher.
#
# Usage: check_app_bundle.sh PATH/PSCAL.app
set -uo pipefail

app="${1:?usage: check_app_bundle.sh PATH/PSCAL.app}"
[ -d "${app}" ] || { echo "check_app_bundle: no such app: ${app}" >&2; exit 2; }
info="${app}/Info.plist"
in="${app}"
mac=""
if [ -d "${app}/Contents" ]; then
    mac=1
    info="${app}/Contents/Info.plist"
    in="${app}/Contents/Resources"
fi
bad=0
fail() {
    echo "check_app_bundle: $*" >&2
    bad=1
}

/usr/bin/plutil -lint -s "${in}/PrivacyInfo.xcprivacy" || fail "no valid PrivacyInfo.xcprivacy"

key="$(/usr/libexec/PlistBuddy -c 'Print :ITSAppUsesNonExemptEncryption' "${info}" 2>/dev/null)"
[ "${key}" = "false" ] || fail "ITSAppUsesNonExemptEncryption is '${key}', not false"

index="${in}/Docs/Licenses/index.tsv"
if [ -s "${index}" ]; then
    while IFS=$'\t' read -r file _; do
        [ -s "${in}/Docs/Licenses/${file}" ] || fail "licence missing or empty: ${file}"
    done < "${index}"
else
    fail "no Docs/Licenses/index.tsv"
fi

while IFS= read -r file; do
    page="${file#"${in}"/Docs/}"
    case "${page}" in
        README.md | Licenses/*) continue ;;
    esac
    /usr/bin/grep -qF "](${page})" "${in}/Docs/README.md" || fail "not in the index of Docs: ${page}"
done < <(/usr/bin/find "${in}/Docs" -type f)

while IFS= read -r file; do
    fail "compressed payload: ${file#"${app}"/}"
done < <(/usr/bin/find "${app}" -name '*.deflate')

launcher=""
if [ -n "${mac}" ]; then
    rights="$(/usr/bin/codesign -d --entitlements - --xml "${app}" 2>/dev/null)"
    has() { /usr/bin/grep -qF "<key>com.apple.security.$1</key><true/>" <<< "${rights}"; }
    if has app-sandbox; then
        for right in network.client network.server files.user-selected.read-write files.bookmarks.app-scope; do
            has "${right}" || fail "sandboxed without ${right}"
        done
    else
        launcher="Contents/MacOS/pscal-host-shell"
        [ -x "${app}/${launcher}" ] || fail "neither the sandbox nor the Mac shell's launcher"
    fi
fi

# A Debug build has Xcode's own dylibs beside the app binary.
while IFS= read -r file; do
    name="${file#"${app}"/}"
    [ -n "${launcher}" ] && [ "${name}" = "${launcher}" ] && continue
    case "${name#"${mac:+Contents/MacOS/}"}" in
        PSCAL | PSCAL.debug.dylib | __preview.dylib) continue ;;
    esac
    case "$(/usr/bin/file -b "${file}")" in
        Mach-O*) fail "second executable: ${file#"${app}"/}" ;;
    esac
done < <(/usr/bin/find "${app}" -type f -size +3k)

[ "${bad}" -eq 0 ] && echo "check_app_bundle: ok: $(/usr/bin/wc -l < "${index}" | /usr/bin/tr -d ' ') licences, ${launcher:+the shell launcher and }one executable${mac:+, for the Mac}"
exit "${bad}"
