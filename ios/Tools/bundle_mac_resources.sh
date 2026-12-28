#!/usr/bin/env bash
#
# What the iOS target's "Bundle Toolchain Data" phase does, for the Mac app, whose resources
# sit in Contents/Resources. Run by the PscalMac target.
set -euo pipefail

bundle_root="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}"
repo_root="${PROJECT_DIR}/.."
mkdir -p "${bundle_root}"

copy_dir() {
    local src="$1" name="$2"
    if [ ! -d "${src}" ]; then
        echo "[bundle mac] error: missing ${src}" >&2
        exit 1
    fi
    /usr/bin/rsync -a --delete "${src}/" "${bundle_root}/${name}/"
}

copy_dir "${repo_root}/lib" lib
copy_dir "${repo_root}/fonts" fonts
copy_dir "${repo_root}/etc" etc
copy_dir "${repo_root}/Tests/libs" TestsLibs
copy_dir "${repo_root}/Examples" Examples
copy_dir "${PROJECT_DIR}/Sources/App/TerminalWeb" TerminalWeb
# Empties Docs, so it goes before the two that add to it.
/bin/bash "${PROJECT_DIR}/Tools/bundle_docs.sh" "${bundle_root}"
/bin/bash "${PROJECT_DIR}/Tools/bundle_aether_docs.sh" "${bundle_root}"
/bin/bash "${PROJECT_DIR}/Tools/bundle_examples.sh" "${bundle_root}"
/bin/bash "${PROJECT_DIR}/Tools/bundle_tiny_assets.sh" "${bundle_root}"
/bin/bash "${PROJECT_DIR}/Tools/bundle_licences.sh" "${bundle_root}"
# codesign refuses a bundle holding a link that leads out of it.
/usr/bin/find "${bundle_root}" -type l ! -exec /bin/test -e {} \; -print -delete
