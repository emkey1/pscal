#!/usr/bin/env bash
#
# Put the licence of everything built into the app in the bundle's
# Docs/Licenses. The Licences screen in the app's settings and the `licenses`
# command both read them there; most of these licences ask for their notice to
# travel with the binary, and a link to a website doesn't.
#
# Run after the Docs copy in "Bundle Toolchain Data", whose rsync --delete
# would remove them. (It did, until 2026-12-22: they were copied in an earlier
# phase, and builds up to 35 shipped none.)
#
# A missing or empty text stops the build. A new library in the app needs an
# entry here; `licenses` in src/smallclue/src/core.c has its own list of the
# file names.
#
# Usage: bundle_licences.sh <bundle_root>
set -euo pipefail

bundle_root="${1:?usage: bundle_licences.sh <bundle_root>}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
dest="${bundle_root}/Docs/Licenses"
sdl="${root}/third-party/SDL2"

die() {
    echo "[bundle licences] error: $*" >&2
    exit 1
}

/bin/rm -rf "${dest}"
/bin/mkdir -p "${dest}"
index="${dest}/index.tsv"
: > "${index}"

# begin <file name> <title> <licence>: start a file, and list it for the app.
begin() {
    out="${dest}/$1"
    [ ! -e "${out}" ] || die "$1 is listed twice"
    : > "${out}"
    printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "${index}"
}

heading() {
    if [ -s "${out}" ]; then
        printf '\n\n' >> "${out}"
    fi
    printf '%s\n%s\n\n' "$1" "----------------------------------------" >> "${out}"
}

# text <heading> <path>: a whole licence file.
text() {
    [ -s "$2" ] || die "missing or empty: $2"
    heading "$1"
    /bin/cat "$2" >> "${out}"
}

# from <heading> <path> <pattern> [<end pattern>]: a source file from the line
# matching the pattern to the end pattern's line, or to the end of the file,
# for a licence inside a source file.
from() {
    [ -s "$2" ] || die "missing or empty: $2"
    local body last='$'
    [ -z "${4:-}" ] || last="/$4/"
    body="$(/usr/bin/sed -n "/$3/,${last}p" "$2")"
    [ -n "${body}" ] || die "no line matching '$3' in $2"
    heading "$1"
    printf '%s\n' "${body}" >> "${out}"
}

# top <heading> <path>: a source file's first comment block.
top() {
    [ -s "$2" ] || die "missing or empty: $2"
    local body
    body="$(/usr/bin/sed -n '/\/\*/,/\*\//p;/\*\//q' "$2")"
    case "${body}" in
        *[Cc]opyright*|*"public domain"*) ;;
        *) die "no licence in the first comment of $2" ;;
    esac
    heading "$1"
    printf '%s\n' "${body}" >> "${out}"
}

begin pscal_LICENSE.txt "PSCAL" "Apache 2.0"
text "PSCAL" "${root}/LICENSE"
text "PSCAL: NOTICE" "${root}/NOTICE"
for part in components/pscal-core components/exsh components/pascal components/clike \
            components/rea components/aether src/smallclue; do
    # The parts share one licence text, so only their notices are added.
    /usr/bin/grep -q "Apache License" "${root}/${part}/LICENSE" ||
        die "${part}/LICENSE is no longer the Apache License"
    text "$(basename "${part}"): NOTICE" "${root}/${part}/NOTICE"
done

begin curl_LICENSE.txt "curl" "curl (MIT style)"
text "curl" "${root}/third-party/curl-8.24.0/COPYING"

begin freetype_LICENSE.txt "FreeType" "FreeType License"
heading "FreeType"
echo "Portions of this software are copyright (c) The FreeType Project (https://freetype.org). All rights reserved." >> "${out}"
text "The FreeType Project License" "${sdl}/SDL2_ttf-2.24.0/external/freetype/docs/FTL.TXT"

begin hterm_LICENSE.txt "hterm" "BSD"
text "hterm" "${root}/third-party/hterm/LICENSE"

begin libgit2_LICENSE.txt "libgit2" "GPL 2 with linking exception"
heading "libgit2"
echo "Linked unmodified. Its source: https://github.com/libgit2/libgit2; the exact commit is recorded in third-party/libgit2 of https://github.com/emkey1/pscal." >> "${out}"
text "libgit2 and the libraries inside it (LibXDiff under the LGPL, PCRE2, llhttp and others)" \
    "${root}/third-party/libgit2/COPYING"

begin micro_LICENSE.txt "Micro editor" "MIT"
text "Micro" "${root}/third-party/micro/LICENSE"
text "Micro's syntax files" "${root}/third-party/micro/runtime/syntax/LICENSE"
text "Go and the libraries in Micro" "${root}/third-party/micro/LICENSE-THIRD-PARTY"

begin nextvi_LICENSE.txt "Nextvi" "ISC style"
text "Nextvi" "${root}/components/pscal-core/third-party/nextvi/LICENSE"

begin openrsync_LICENSE.txt "openrsync" "ISC"
text "openrsync" "${root}/third-party/openrsync/LICENSE.md"

begin openssh_LICENSE.txt "OpenSSH" "BSD"
text "OpenSSH" "${root}/third-party/openssh-10.6p2/LICENCE"

begin openssl_LICENSE.txt "OpenSSL" "Apache 2.0"
text "OpenSSL" "${root}/third-party/openssl-4.1.1/LICENSE.txt"

begin roboto_LICENSE.txt "Roboto fonts" "SIL Open Font License 1.1"
text "Roboto" "${root}/fonts/Roboto/OFL.txt"

begin sdl_LICENSE.txt "SDL2" "zlib"
text "SDL2" "${sdl}/SDL2-2.32.10/LICENSE.txt"
text "HIDAPI, in SDL2" "${sdl}/SDL2-2.32.10/src/hidapi/LICENSE-bsd.txt"
text "yuv2rgb, in SDL2" "${sdl}/SDL2-2.32.10/src/video/yuv2rgb/LICENSE"
text "SDL2_image" "${sdl}/SDL2_image-2.8.12/LICENSE.txt"
from "stb_image, in SDL2_image" "${sdl}/SDL2_image-2.8.12/src/stb_image.h" \
    "This software is available under 2 licenses"
top "NanoSVG, in SDL2_image" "${sdl}/SDL2_image-2.8.12/src/nanosvg.h"
from "QOI, in SDL2_image" "${sdl}/SDL2_image-2.8.12/src/qoi.h" "-- LICENSE" "^SOFTWARE"
from "miniz, in SDL2_image" "${sdl}/SDL2_image-2.8.12/src/miniz.h" \
    "This is free and unencumbered software"
text "SDL2_mixer" "${sdl}/SDL2_mixer-2.8.2/LICENSE.txt"
from "stb_vorbis, in SDL2_mixer" "${sdl}/SDL2_mixer-2.8.2/src/codecs/stb_vorbis/stb_vorbis.h" \
    "This software is available under 2 licenses"
text "minimp3, in SDL2_mixer" "${sdl}/SDL2_mixer-2.8.2/src/codecs/minimp3/LICENSE"
text "SDL2_ttf" "${sdl}/SDL2_ttf-2.24.0/LICENSE.txt"

begin yyjson_LICENSE.txt "yyjson" "MIT"
text "yyjson" "${root}/components/pscal-core/src/third_party/yyjson/LICENSE"

echo "[bundle licences] staged $(/usr/bin/wc -l < "${index}" | /usr/bin/tr -d ' ') file(s) into ${dest}"
