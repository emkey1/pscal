#!/bin/bash
# Works a Debug build of the Mac app from scripts, in the running app (MacSelfTest.swift).
#
#   ios/MacTests/run.sh [--app PSCAL.app] [--work DIR] [--sandbox] [case...]
#
# Each case is a cases/*.txt, run in a fresh launch behind whatever is on the screen. It needs a
# login session with a display, which may be locked, and no permissions. The app is a copy with a
# name of its own, and so with its own settings, none when a case begins. Its folder is DIR/folder,
# with a directory `mactest` in its home made again for each case. The user's own are left alone.
# What a case leaves (log, pictures, the screen's text) is in DIR. Exit status: 0 all passed.
#
# --sandbox is for a build with PSCAL_MAC_HOST_SHELL=NO, the App Store's. Its copy is let into DIR
# and nowhere else besides what the App Store build may do, and keeps its settings between cases.
set -u
# The cases go in this order everywhere: mount_restart needs what mount left.
export LC_COLLATE=C
unset LC_ALL
here="$(cd "$(dirname "$0")" && pwd)"
app="${here}/../../build/DerivedData-mac/Build/Products/Debug/PSCAL.app"
work=""
sandbox=""
settings=""
cases=()
while [ $# -gt 0 ]; do
    case "$1" in
        --app) app="$2"; shift 2 ;;
        --work) work="$2"; shift 2 ;;
        --sandbox) sandbox=1; shift ;;
        -*) sed -n '2,13p' "$0"; exit 2 ;;
        *) cases+=("$1"); shift ;;
    esac
done
[ -d "${app}" ] || { echo "no app at ${app}" >&2; exit 2; }
[ -n "${work}" ] || work="$(mktemp -d)"
mkdir -p "${work}"
work="$(cd "${work}" && pwd)"
if [ ${#cases[@]} -eq 0 ]; then
    for file in "${here}"/cases/*.txt; do
        [ -n "${sandbox}" ] && grep -qE '^(host|menu New Mac Shell|welcome press Open a Mac Shell)' "${file}" && continue
        [ -z "${sandbox}" ] && [ "${file##*/}" = container.txt ] && continue
        cases+=("$(basename "${file}" .txt)")
    done
fi
if [ -z "${sandbox}" ] && [[ " ${cases[*]} " = *" container "* ]]; then
    echo "container is for --sandbox: here it would use this user's own PSCAL folder" >&2
    exit 2
fi
if [ -n "${sandbox}" ]; then
    copy="${work}/sandboxed/PSCAL.app"
    rm -rf "${work}/sandboxed" && mkdir -p "${work}/sandboxed" && cp -R "${app}" "${copy}" || exit 2
    codesign -d --entitlements - --xml "${app}" > "${work}/sandboxed/rights" 2>/dev/null
    grep -q app-sandbox "${work}/sandboxed/rights" || { echo "not a sandboxed build: ${app}" >&2; exit 2; }
    key=com.apple.security.temporary-exception.files.absolute-path.read-write
    /usr/libexec/PlistBuddy -c "Add :${key} array" -c "Add :${key}:0 string ${work}/" "${work}/sandboxed/rights"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.pscal.PSCAL.sandboxtest" "${copy}/Contents/Info.plist"
    # Not with the hardened runtime: signed by nobody, it won't load a Debug build's own library.
    codesign -f -s - --entitlements "${work}/sandboxed/rights" "${copy}" || exit 2
    app="${copy}"
else
    # Settings go by the app's name.
    settings=com.pscal.PSCAL.mactest
    copy="${work}/app/PSCAL.app"
    rm -rf "${work}/app" && mkdir -p "${work}/app" && cp -R "${app}" "${copy}" || exit 2
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier ${settings}" "${copy}/Contents/Info.plist" || exit 2
    codesign -f -s - "${copy}" 2>/dev/null || { echo "can't sign ${copy}" >&2; exit 2; }
    app="${copy}"
fi
folder="${work}/folder"
mkdir -p "${folder}"
home="${folder}/Documents/home"

# Wakes the display, and keeps it on until this ends. While it sleeps, macOS leaves a new window at the 90%
# it opens from, and clicks land beside what they are meant for.
caffeinate -d -u -w $$ &

failed=0
sshd=""
finish() {
    [ -n "${sshd}" ] && kill "${sshd}" 2>/dev/null
    [ -n "${settings}" ] || return
    defaults delete "${settings}" 2>/dev/null
    rm -rf "${work:?}/app"
}
trap finish EXIT
for name in "${cases[@]}"; do
    dir="${work}/${name}"
    rm -rf "${dir}" && mkdir -p "${dir}"
    # @OUT@ is a folder of the Mac outside the app's own.
    sed "s|@OUT@|${work}/outside/folder|g" "${here}/cases/${name}.txt" > "${dir}/script" || exit 2
    mkdir -p "${work}/outside" && rm -rf "${work}/outside" && mkdir -p "${work}/outside/folder/sub"
    echo from-the-mac > "${work}/outside/folder/hello.txt"
    echo secret > "${work}/outside/secret.txt"
    # A window opens as large as the last one was.
    [ -n "${settings}" ] && defaults delete "${settings}" 2>/dev/null
    # MotePad's drafts, which an app that was stopped leaves for the next.
    rm -rf "${folder:?}/Library/Application Support"
    mkdir -p "${home}/mactest"
    rm -rf "${home}/mactest" && cp -R "${here}/files" "${home}/mactest" || exit 2
    cp "${here}"/../../Tests/explore/sample.* "${home}/mactest" || exit 2
    if grep -q @PORT@ "${dir}/script"; then
        # A server of the test's own: this Mac only, one key, and a plain shell whatever is asked.
        port=$((20000 + RANDOM % 20000))
        mkdir -p -m 700 "${dir}/sshd" "${home}/mactest/key"
        ssh-keygen -q -t ed25519 -N "" -f "${dir}/sshd/host"
        ssh-keygen -q -t ed25519 -N "" -f "${home}/mactest/key/id"
        cp "${home}/mactest/key/id.pub" "${dir}/sshd/allowed" && chmod 600 "${dir}/sshd/allowed"
        printf '%s\n' "Port ${port}" "ListenAddress 127.0.0.1" "HostKey ${dir}/sshd/host" \
            "AuthorizedKeysFile ${dir}/sshd/allowed" "PidFile none" "PasswordAuthentication no" \
            "KbdInteractiveAuthentication no" "UsePAM no" "StrictModes no" \
            "Subsystem sftp /usr/libexec/sftp-server" \
            'ForceCommand if [ -n "$SSH_ORIGINAL_COMMAND" ]; then exec /bin/sh -c "$SSH_ORIGINAL_COMMAND"; else exec env -i TERM="$TERM" LANG=en_US.UTF-8 PS1="far> " /bin/sh; fi' \
            > "${dir}/sshd/config"
        /usr/sbin/sshd -D -e -f "${dir}/sshd/config" 2> "${dir}/sshd/log" &
        sshd=$!
        sed -i '' "s|@PORT@|${port}|g; s|@USER@|$(id -un)|g" "${dir}/script"
    fi
    # The Mac's own shell starts here, not in the user's home with the user's dotfiles.
    mkdir -p "${dir}/shell"
    echo "PS1='mac> '" | tee "${dir}/shell/.zshrc" > "${dir}/shell/.bash_profile"
    # `container` is for the sandbox: the app has only the folder macOS gives it, as a user's has.
    own=(--env PSCAL_MAC_FOLDER="${folder}")
    [ "${name}" = container ] && own=(--env PSCAL_MAC_TEST_CONTAINER=1)
    # Only `welcome` meets the screen a newcomer does.
    seen=YES
    [ "${name}" = welcome ] && seen=NO
    open -g -n --env PSCAL_MAC_SELFTEST="${dir}" --env PSCAL_MAC_SHELL_HOME="${dir}/shell" "${own[@]}" \
        --env TEST_SECRET=hostile --stdout "${dir}/out" --stderr "${dir}/err" "${app}" --args -com.pscal.welcome.seen "${seen}" || exit 2
    pid=""
    for ((i = 0; i < 480; i++)); do
        grep -q 'DONE failures=' "${dir}/log" 2>/dev/null && break
        sleep 0.25
        if [ -z "${pid}" ]; then
            for p in $(pgrep -x PSCAL); do
                ps -E -p "${p}" | grep -qF "PSCAL_MAC_SELFTEST=${dir}" && pid="${p}"
            done
        elif ! kill -0 "${pid}" 2>/dev/null; then
            break
        fi
    done
    if grep -q 'DONE failures=0' "${dir}/log" 2>/dev/null; then
        echo "PASS ${name}"
        # Not one that had nothing to wait for but the app's start or a long program.
        [ "${name}" = diagnostics ] && grep '^[0-9.]* slow: ' "${dir}/log"
    else
        failed=1
        echo "FAIL ${name}: ${dir}"
        grep -v '^ *$' "${dir}/log" 2>/dev/null | cut -c1-800 | tail -160
        grep -q 'DONE failures=' "${dir}/log" 2>/dev/null || echo "  the app ended or hung before the script did"
        grep Terminating "${dir}/err"
    fi
    # A copy that hangs would hold up the next case. Only the one started here.
    for ((i = 0; i < 8; i++)); do
        [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null || break
        sleep 0.25
    done
    [ -n "${sshd}" ] && kill "${sshd}" 2>/dev/null
    sshd=""
    if [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null; then
        [ "$(tail -1 "${dir}/script")" = quit ] && { failed=1; echo "FAIL ${name}: the app did not quit"; }
        kill -9 "${pid}"
    fi
    # What a Mac shell left running when its tab or the app went: each writes its pid in a file.
    for file in "${dir}"/shell/pid*; do
        [ -f "${file}" ] || continue
        left="$(cat "${file}")"
        # The hangup has been sent, but a shell takes a moment to go.
        for ((i = 0; i < 20; i++)); do kill -0 "${left}" 2>/dev/null || break; sleep 0.1; done
        kill -0 "${left}" 2>/dev/null && { failed=1; echo "FAIL ${name}: ${file##*/} ${left} still runs"; kill "${left}"; }
    done
    crash="$(find "${HOME}/Library/Logs/DiagnosticReports" -name 'PSCAL-*.ips' -newer "${dir}/script" 2>/dev/null)"
    [ -n "${crash}" ] && { failed=1; echo "FAIL ${name}: crash report ${crash}"; }
done
exit "${failed}"
