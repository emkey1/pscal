#!/usr/bin/env bash
#
# License texts for the in-app viewer. Usage: bundle_licenses.sh <bundle_root>
set -euo pipefail

license_dest="${1:?usage: bundle_licenses.sh <bundle_root>}/Docs/Licenses"
/bin/mkdir -p "${license_dest}"
/bin/cp -f "${PROJECT_DIR}/../LICENSE" "${license_dest}/pscal_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/openssl-4.1.1/LICENSE.txt" "${license_dest}/openssl_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/curl-8.24.0/COPYING" "${license_dest}/curl_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/SDL2/SDL2-2.32.10/LICENSE.txt" "${license_dest}/sdl_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/nextvi/LICENSE" "${license_dest}/nextvi_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/micro/LICENSE" "${license_dest}/micro_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/openssh-10.6p2/LICENCE" "${license_dest}/openssh_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/libgit2/COPYING" "${license_dest}/libgit2_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../src/third_party/yyjson/LICENSE" "${license_dest}/yyjson_LICENSE.txt" || true
/bin/cp -f "${PROJECT_DIR}/../third-party/hterm/LICENSE" "${license_dest}/hterm_LICENSE.txt" || true
