#!/usr/bin/env bash
set -euo pipefail

root_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# When this runs from inside an Xcode build (script phase or scheme pre-action)
# the environment carries every platform's deployment target at once. clang
# rejects that outright -- "conflicting deployment targets, both '1.3' and
# '15.6' are present in environment" -- so CMake's compiler probe fails and the
# whole configure step dies before a single archive is produced. The iOS
# toolchain file sets the deployment target itself, so drop them all and let it
# decide. SDKROOT goes too: it points at whichever SDK Xcode is building, which
# is not necessarily the one this preset targets.
unset IPHONEOS_DEPLOYMENT_TARGET MACOSX_DEPLOYMENT_TARGET TVOS_DEPLOYMENT_TARGET \
      WATCHOS_DEPLOYMENT_TARGET XROS_DEPLOYMENT_TARGET DRIVERKIT_DEPLOYMENT_TARGET \
      SDKROOT 2>/dev/null || true

sdk_name="${SDK_NAME:-}"
configuration="${CONFIGURATION:-Debug}"
config_variant="$(printf '%s' "${configuration}" | /usr/bin/tr '[:upper:]' '[:lower:]')"
preset=""
build_dir=""
mac_archs=()
link_dir=""

case "${config_variant}" in
    debug|release)
        ;;
    *)
        config_variant="debug"
        ;;
esac

cmake_bin=""
cmake_candidates=()
if [[ -n "${CMAKE_BIN:-}" ]]; then
    cmake_candidates+=("${CMAKE_BIN}")
fi
cmake_candidates+=(
    "cmake"
    "/opt/homebrew/bin/cmake"
    "/usr/local/bin/cmake"
    "/Applications/CMake.app/Contents/bin/cmake"
    "/usr/bin/cmake"
)
for candidate in "${cmake_candidates[@]}"; do
    if [[ "${candidate}" == /* ]]; then
        if [[ -x "${candidate}" ]]; then
            cmake_bin="${candidate}"
            break
        fi
    else
        resolved="$(command -v "${candidate}" || true)"
        if [[ -n "${resolved}" && -x "${resolved}" ]]; then
            cmake_bin="${resolved}"
            break
        fi
    fi
done
if [[ -z "${cmake_bin}" ]]; then
    echo "[ios] error: unable to locate CMake executable (set CMAKE_BIN if needed)" >&2
    echo "[ios] checked: ${cmake_candidates[*]}" >&2
    exit 1
fi

case "${sdk_name}" in
    iphoneos*)
        preset="ios-device-${config_variant}"
        build_dir="${root_dir}/build/${preset}"
        ;;
    iphonesimulator*)
        preset="ios-simulator-${config_variant}"
        build_dir="${root_dir}/build/${preset}"
        ;;
    macosx*)
        # The Mac app. Each architecture is its own build, because OpenSSL and Go build one at a
        # time, and link_dir gets the archives of all of them joined.
        read -r -a mac_archs <<< "${ARCHS:-$(uname -m)}"
        link_dir="${root_dir}/build/macos-app-${config_variant}-libs"
        ;;
    *)
        # Non-iOS SDKs do not use PSCAL iOS static archives.
        exit 0
        ;;
esac

required_libs=(
    libpscal_core_static.a
    libpscal_exsh_static.a
    libpscal_pascal_static.a
    libpscal_clike_static.a
    libpscal_rea_static.a
    libpscal_aether_static.a
    libpscal_vm_static.a
    libpscal_json2bc_static.a
    libpscal_pscald_static.a
    libpscal_pscalasm_static.a
)

third_party_archive_specs=(
    "SDL2-static|third-party/SDL2/libSDL2d.a|third-party/SDL2/libSDL2.a"
    "SDL2_image|third-party/SDL2_image/libSDL2_imaged.a|third-party/SDL2_image/libSDL2_image.a"
    "SDL2_mixer|third-party/SDL2_mixer/libSDL2_mixerd.a|third-party/SDL2_mixer/libSDL2_mixer.a"
    "SDL2_ttf|third-party/SDL2_ttf/libSDL2_ttfd.a|third-party/SDL2_ttf/libSDL2_ttf.a"
    "freetype|third-party/SDL2_ttf/external/freetype/libfreetyped.a|third-party/SDL2_ttf/external/freetype/libfreetype.a"
)

nm_tool=""
if command -v xcrun >/dev/null 2>&1; then
    nm_tool="$(xcrun -f nm 2>/dev/null || true)"
fi
if [[ -z "${nm_tool}" ]]; then
    nm_tool="$(command -v nm || true)"
fi
if [[ -z "${nm_tool}" ]]; then
    echo "[ios] error: unable to locate 'nm' for static-archive validation" >&2
    exit 1
fi

require_symbol_in_archive() {
    local archive_path="$1"
    local symbol_name="$2"
    local symbol_regex="^_?${symbol_name}$"
    if ! ( "${nm_tool}" -gU "${archive_path}" 2>/dev/null || true ) | /usr/bin/awk 'NF >= 3 && $2 != "U" {print $NF}' | /usr/bin/grep -E "${symbol_regex}" >/dev/null; then
        if ! ( "${nm_tool}" -g "${archive_path}" 2>/dev/null || true ) | /usr/bin/awk 'NF >= 3 && $2 != "U" {print $NF}' | /usr/bin/grep -E "${symbol_regex}" >/dev/null; then
            echo "[ios] error: required symbol '${symbol_name}' is missing from ${archive_path}" >&2
            exit 1
        fi
    fi
}

resolve_existing_archive_path() {
    local primary_rel="$1"
    local fallback_rel="$2"
    local candidate=""

    candidate="${build_dir}/${primary_rel}"
    if [[ -f "${candidate}" ]]; then
        printf '%s\n' "${candidate}"
        return 0
    fi

    candidate="${build_dir}/${fallback_rel}"
    if [[ -f "${candidate}" ]]; then
        printf '%s\n' "${candidate}"
        return 0
    fi

    return 1
}

verify_or_rebuild_third_party_archives() {
    local spec=""
    local target=""
    local primary_rel=""
    local fallback_rel=""
    local archive_path=""
    local needs_rebuild=()

    for spec in "${third_party_archive_specs[@]}"; do
        IFS='|' read -r target primary_rel fallback_rel <<< "${spec}"
        archive_path="$(resolve_existing_archive_path "${primary_rel}" "${fallback_rel}" || true)"
        if [[ -z "${archive_path}" ]]; then
            echo "[ios] error: missing required archive ${build_dir}/${primary_rel} (or ${build_dir}/${fallback_rel})" >&2
            exit 1
        fi
        if [[ ! -s "${archive_path}" ]]; then
            echo "[ios] warning: archive is empty, scheduling rebuild: ${archive_path}" >&2
            needs_rebuild+=("${target}")
        fi
    done

    if [[ "${#needs_rebuild[@]}" -eq 0 ]]; then
        return
    fi

    echo "[ios] rebuilding third-party static archives: ${needs_rebuild[*]}"
    "${cmake_bin}" --build "${build_dir}" --target "${needs_rebuild[@]}"

    for spec in "${third_party_archive_specs[@]}"; do
        IFS='|' read -r target primary_rel fallback_rel <<< "${spec}"
        archive_path="$(resolve_existing_archive_path "${primary_rel}" "${fallback_rel}" || true)"
        if [[ -z "${archive_path}" || ! -s "${archive_path}" ]]; then
            echo "[ios] error: archive is still missing or empty after rebuild: ${build_dir}/${primary_rel}" >&2
            exit 1
        fi
    done
}

verify_required_artifacts() {
    if [[ -n "${preset}" ]]; then
        verify_or_rebuild_third_party_archives
    fi

    for lib in "${required_libs[@]}"; do
        if [[ ! -f "${build_dir}/${lib}" ]]; then
            echo "[ios] error: missing required archive ${build_dir}/${lib}" >&2
            exit 1
        fi
    done

    local core_archive="${build_dir}/libpscal_core_static.a"
    require_symbol_in_archive "${core_archive}" "nextvi_main_entry"
    require_symbol_in_archive "${core_archive}" "pscal_micro_main_entry"
    require_symbol_in_archive "${core_archive}" "pscal_micro_go_main_entry"
    require_symbol_in_archive "${core_archive}" "pscal_micro_go_hang_up"

    if /usr/bin/grep -q "nextvi" "${root_dir}/src/smallclue/src/micro_app.c"; then
        echo "[ios] error: src/smallclue/src/micro_app.c references nextvi; micro fallback is forbidden" >&2
        exit 1
    fi
}

build_preset() {
    echo "[ios] ensuring static libs for ${sdk_name} via preset ${preset}"
    "${cmake_bin}" -S "${root_dir}" --preset "${preset}"
    "${cmake_bin}" --build "${build_dir}" --target \
        pscal_core_static \
        pscal_exsh_static \
        pscal_pascal_static \
        pscal_clike_static \
        pscal_rea_static \
        pscal_aether_static \
        pscal_vm_static \
        pscal_json2bc_static \
        pscal_pscald_static \
        pscal_pscalasm_static \
        "$@"
    verify_required_artifacts
}

# Joins one archive of every architecture's build into link_dir, when any is newer than it.
# Usage: join_archive <name in link_dir> <path in each build directory>
join_archive() {
    local out="${link_dir}/$1" rel="$2" dir inputs=() stale=0
    for dir in "${mac_build_dirs[@]}"; do
        inputs+=("${dir}/${rel}")
        if [[ ! -f "${out}" || "${dir}/${rel}" -nt "${out}" ]]; then
            stale=1
        fi
    done
    # The set of architectures may have changed with no archive newer.
    if [[ "${stale}" -eq 0 && "$(/usr/bin/lipo -archs "${out}" | /usr/bin/wc -w)" -eq "${#inputs[@]}" ]]; then
        return
    fi
    /usr/bin/lipo -create "${inputs[@]}" -output "${out}.new"
    /bin/mv -f "${out}.new" "${out}"
}

if [[ -n "${link_dir}" ]]; then
    export PATH="${PATH}:/opt/homebrew/bin:/usr/local/bin"
    mac_build_dirs=()
    for arch in "${mac_archs[@]}"; do
        case "${arch}" in
            arm64) preset="macos-app-${config_variant}" ;;
            x86_64) preset="macos-app-${config_variant}-x86_64" ;;
            *)
                echo "[ios] error: unsupported Mac architecture '${arch}'" >&2
                exit 2
                ;;
        esac
        build_dir="${root_dir}/build/${preset}"
        mac_build_dirs+=("${build_dir}")
        build_preset "${third_party_archive_specs[@]%%|*}"
    done
    /bin/mkdir -p "${link_dir}"
    for lib in "${required_libs[@]}"; do
        join_archive "${lib}" "${lib}"
    done
    for spec in "${third_party_archive_specs[@]}"; do
        IFS='|' read -r _ debug_rel release_rel <<< "${spec}"
        rel="${release_rel}"
        if [[ -f "${build_dir}/${debug_rel}" ]]; then
            rel="${debug_rel}"
        fi
        join_archive "${release_rel##*/}" "${rel}"
    done
    # The generated headers are the same for every architecture.
    /usr/bin/rsync -a "${build_dir}/generated/" "${link_dir}/generated/"
else
    build_preset pscal_tool_runner
fi
