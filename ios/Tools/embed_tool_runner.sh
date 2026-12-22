#!/usr/bin/env bash
set -euo pipefail

bundle_root="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
/bin/mkdir -p "${bundle_root}"
configuration="${CONFIGURATION:-Debug}"
config_variant="$(printf '%s' "${configuration}" | /usr/bin/tr '[:upper:]' '[:lower:]')"

raw_dest="${bundle_root}/pscal_tool_runner"
compressed_dest="${bundle_root}/pscal_tool_runner.deflate"

runner_src=""
case "${PLATFORM_NAME:-}" in
    iphoneos*)
        for candidate in "${PROJECT_DIR}/../build/ios-device-${config_variant}/bin/pscal_tool_runner.app/pscal_tool_runner" \
                         "${PROJECT_DIR}/../build/ios-device-${config_variant}/bin/pscal_tool_runner"; do
            if [ -f "${candidate}" ]; then
                runner_src="${candidate}"
                break
            fi
        done
        ;;
    iphonesimulator*)
        for candidate in "${PROJECT_DIR}/../build/ios-simulator-${config_variant}/bin/pscal_tool_runner.app/pscal_tool_runner" \
                         "${PROJECT_DIR}/../build/ios-simulator-${config_variant}/bin/pscal_tool_runner"; do
            if [ -f "${candidate}" ]; then
                runner_src="${candidate}"
                break
            fi
        done
        ;;
    *)
        for candidate in "${PROJECT_DIR}/../build/ios-maccatalyst-arm64/bin/pscal_tool_runner" \
                         "${PROJECT_DIR}/../build/ios-maccatalyst/bin/pscal_tool_runner"; do
            if [ -f "${candidate}" ]; then
                runner_src="${candidate}"
                break
            fi
        done
        ;;
esac

# Do not bundle the raw runner executable (App Store rejects extra binaries).
/bin/rm -f "${raw_dest}"

if [ -n "${runner_src}" ]; then
    /usr/bin/ruby -rzlib -e 'src, dst = ARGV; data = File.binread(src); File.binwrite(dst, Zlib::Deflate.deflate(data, Zlib::BEST_COMPRESSION))' "${runner_src}" "${compressed_dest}"
    echo "[pscal_tool_runner] compressed ${runner_src} -> ${compressed_dest}"
else
    echo "[pscal_tool_runner] error: missing pscal_tool_runner binary for ${PLATFORM_NAME:-unknown}" 1>&2
    exit 1
fi

if [ ! -s "${compressed_dest}" ]; then
    echo "[pscal_tool_runner] error: failed to write compressed payload ${compressed_dest}" 1>&2
    exit 1
fi

/bin/bash "${PROJECT_DIR}/Tools/bundle_licenses.sh" "${bundle_root}"
