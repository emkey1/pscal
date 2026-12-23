#!/usr/bin/env bash
#
# Build the Mac app for people to have, from what is checked out.
#
#   release_mac.sh download --identity "Developer ID Application: NAME (TEAM)" [--notary PROFILE]
#       build/mac-release/PSCAL-VERSION-BUILD.dmg, for the GitHub release: the app with the Mac
#       shell tab and no sandbox. With --notary, Apple's notary checks it and its ticket is
#       stapled on; without that macOS won't open it for anybody else. PROFILE is the name given to
#       `xcrun notarytool store-credentials`, which keeps the password in the keychain.
#
#   release_mac.sh appstore --team TEAM
#       build/mac-release/appstore/PSCAL.pkg, for Transporter: sandboxed, without that tab. Xcode
#       has to be signed in to the account.
#
# --identity - signs with nobody's name, to try the script. Nothing here uploads to App Store
# Connect or to GitHub.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
ios="$(dirname "${here}")"
out="$(dirname "${ios}")/build/mac-release"
usage() { sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 2; }
die() { echo "release_mac: $*" >&2; exit 1; }

kind="${1:-}"
[ $# -gt 0 ] && shift
identity="" team="" notary=""
while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || usage
    case "$1" in
        --identity) identity="$2" ;;
        --team) team="$2" ;;
        --notary) notary="$2" ;;
        *) usage ;;
    esac
    shift 2
done

mkdir -p "${out}"
xcode() {
    local log="${out}/$1.log"
    shift
    xcodebuild -project "${ios}/PSCAL.xcodeproj" -scheme PscalMac -configuration Release \
        -destination 'generic/platform=macOS' -derivedDataPath "${out}/DerivedData" "$@" > "${log}" 2>&1 ||
        { grep -E 'error:' "${log}" | sort -u | head -20 >&2; die "xcodebuild failed: ${log}"; }
}

# What both must be, whoever signed: all of what App Review and the licences need, whole and universal.
check() {
    bash "${here}/check_app_bundle.sh" "$1"
    codesign --verify --deep --strict "$1"
    local archs signed rights
    archs=" $(lipo -archs "$1/Contents/MacOS/PSCAL") "
    [[ "${archs}" = *" arm64 "* && "${archs}" = *" x86_64 "* ]] || die "not universal:${archs}"
    signed="$(codesign -dv "$1" 2>&1)"
    grep -q 'flags=.*runtime' <<< "${signed}" || die "no hardened runtime"
    rights="$(codesign -d --entitlements - --xml "$1" 2>/dev/null)"
    [[ "${rights}" != *get-task-allow* ]] || die "signed for debugging (get-task-allow)"
}

case "${kind}" in
download)
    [ -n "${identity}" ] || usage
    signing=(CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=${identity}" CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO)
    if [ "${identity}" = - ]; then
        [ -z "${notary}" ] || die "only an app signed with a Developer ID can be notarized"
        signing+=(DEVELOPMENT_TEAM=)
    else
        [[ "${identity}" =~ \(([A-Z0-9]{10})\)$ ]] || die "no team in the identity: ${identity}"
        signing+=("DEVELOPMENT_TEAM=${BASH_REMATCH[1]}" OTHER_CODE_SIGN_FLAGS=--timestamp)
    fi
    xcode download "${signing[@]}" PSCAL_MAC_HOST_SHELL=YES build
    app="${out}/DerivedData/Build/Products/Release/PSCAL.app"
    check "${app}"
    read_info() { /usr/libexec/PlistBuddy -c "Print :$1" "${app}/Contents/Info.plist"; }
    dmg="${out}/PSCAL-$(read_info CFBundleShortVersionString)-$(read_info CFBundleVersion).dmg"
    disk="${out}/disk"
    rm -rf "${disk}" "${dmg}"
    mkdir "${disk}"
    ditto "${app}" "${disk}/PSCAL.app"
    ln -s /Applications "${disk}/Applications"
    hdiutil create -quiet -volname PSCAL -srcfolder "${disk}" -fs HFS+ -format UDZO "${dmg}"
    rm -rf "${disk}"
    if [ "${identity}" != - ]; then codesign --sign "${identity}" --timestamp "${dmg}"; fi
    if [ -n "${notary}" ]; then
        xcrun notarytool submit "${dmg}" --keychain-profile "${notary}" --wait | tee "${out}/notary.log"
        grep -q 'status: Accepted' "${out}/notary.log" ||
            die "not accepted; xcrun notarytool log ID --keychain-profile ${notary} says why"
        xcrun stapler staple "${dmg}"
        spctl --assess --type open --context context:primary-signature --verbose "${dmg}"
    else
        echo "release_mac: not notarized, so not for anybody else yet"
    fi
    echo "${dmg}"
    ;;
appstore)
    [[ "${team}" =~ ^[A-Z0-9]{10}$ ]] || usage
    archive="${out}/PSCAL.xcarchive"
    rm -rf "${archive}" "${out}/appstore"
    xcode archive "DEVELOPMENT_TEAM=${team}" CODE_SIGN_STYLE=Automatic PSCAL_MAC_HOST_SHELL=NO \
        -allowProvisioningUpdates -archivePath "${archive}" archive
    plutil -create xml1 "${out}/export.plist"
    plutil -insert method -string app-store-connect "${out}/export.plist"
    plutil -insert destination -string export "${out}/export.plist"
    plutil -insert teamID -string "${team}" "${out}/export.plist"
    xcodebuild -exportArchive -archivePath "${archive}" -exportOptionsPlist "${out}/export.plist" \
        -exportPath "${out}/appstore" -allowProvisioningUpdates > "${out}/export.log" 2>&1 ||
        die "the export failed: ${out}/export.log"
    # The archive has a development signature: the package's app is the one that counts.
    rm -rf "${out}/expanded"
    pkgutil --expand-full "${out}/appstore/PSCAL.pkg" "${out}/expanded"
    check "$(find "${out}/expanded" -type d -name PSCAL.app -prune | head -1)"
    rm -rf "${out}/expanded"
    echo "${out}/appstore/PSCAL.pkg"
    ;;
*) usage ;;
esac
