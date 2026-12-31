# CMakeLists.txt – top of your repo
cmake_minimum_required(VERSION 3.18)
project(pscal C)
if(APPLE)
    enable_language(OBJC)
endif()
enable_testing()

# Default to an optimised build that keeps its debug info. With nothing set,
# third-party/libgit2 forces Debug into the cache, and everything but pascal then
# compiles at -O0. The default is a cache value, so -DCMAKE_BUILD_TYPE=Debug (or any
# other) still wins, and a build directory configured before keeps the type it has.
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type (default RelWithDebInfo)" FORCE)
endif()
message(STATUS "PSCAL build type: ${CMAKE_BUILD_TYPE}")

option(PSCAL_FORCE_IOS "Force iOS mode (PSCAL_TARGET_IOS + vproc shims) on non-iOS hosts." OFF)
option(PSCAL_MAC_APP "Build the static libraries of the native macOS app (PSCAL_FORCE_IOS plus the app's vendored libraries)." OFF)
if(PSCAL_MAC_APP)
    set(PSCAL_FORCE_IOS ON CACHE BOOL "Force iOS mode (PSCAL_TARGET_IOS + vproc shims) on non-iOS hosts." FORCE)
endif()
option(VPROC_ENABLE_STUBS_FOR_TESTS "Build vproc with test stubs (host-only helpers)." OFF)

set(PSCAL_REAL_IOS OFF)
if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set(PSCAL_REAL_IOS ON)
elseif(APPLE AND CMAKE_OSX_SYSROOT)
    string(TOLOWER "${CMAKE_OSX_SYSROOT}" _pscal_sysroot_lower)
    if(_pscal_sysroot_lower MATCHES "iphoneos" OR _pscal_sysroot_lower MATCHES "iphonesimulator")
        set(PSCAL_REAL_IOS ON)
    endif()
endif()

if(PSCAL_MAC_APP AND (NOT APPLE OR PSCAL_REAL_IOS))
    message(FATAL_ERROR "PSCAL_MAC_APP=ON needs the macOS SDK.")
endif()
# An app bundle, on either platform: its libraries are the vendored ones, micro is real and
# the libraries it links are merged into one archive. The forced-iOS host tests are not one.
set(PSCAL_APP_BUILD OFF)
if(PSCAL_REAL_IOS OR PSCAL_MAC_APP)
    set(PSCAL_APP_BUILD ON)
endif()

set(PSCAL_PLATFORM_IOS ${PSCAL_REAL_IOS})
if(PSCAL_FORCE_IOS)
    set(PSCAL_PLATFORM_IOS ON)
endif()

if(NOT DEFINED PSCAL_USE_HOST_OPENSSL)
    set(PSCAL_USE_HOST_OPENSSL OFF)
    if(PSCAL_FORCE_IOS AND NOT PSCAL_APP_BUILD)
        set(PSCAL_USE_HOST_OPENSSL ON)
    endif()
endif()

if(NOT PSCAL_PLATFORM_IOS OR PSCAL_USE_HOST_OPENSSL)
    if(APPLE)
        set(_pscal_homebrew_openssl_root "/opt/homebrew/opt/openssl@3")
        if(EXISTS "${_pscal_homebrew_openssl_root}/lib/libssl.dylib" AND
           EXISTS "${_pscal_homebrew_openssl_root}/lib/libcrypto.dylib")
            if(DEFINED OpenSSL_DIR AND OpenSSL_DIR AND NOT EXISTS "${OpenSSL_DIR}")
                set(OpenSSL_DIR "${_pscal_homebrew_openssl_root}/lib/cmake/OpenSSL"
                    CACHE PATH "OpenSSL CMake package directory" FORCE)
            endif()
            if(DEFINED OPENSSL_INCLUDE_DIR AND OPENSSL_INCLUDE_DIR AND NOT EXISTS "${OPENSSL_INCLUDE_DIR}")
                set(OPENSSL_INCLUDE_DIR "${_pscal_homebrew_openssl_root}/include"
                    CACHE PATH "OpenSSL include directory" FORCE)
            endif()
            if(DEFINED OPENSSL_SSL_LIBRARY AND OPENSSL_SSL_LIBRARY AND NOT EXISTS "${OPENSSL_SSL_LIBRARY}")
                set(OPENSSL_SSL_LIBRARY "${_pscal_homebrew_openssl_root}/lib/libssl.dylib"
                    CACHE FILEPATH "OpenSSL SSL library" FORCE)
            endif()
            if(DEFINED OPENSSL_CRYPTO_LIBRARY AND OPENSSL_CRYPTO_LIBRARY AND NOT EXISTS "${OPENSSL_CRYPTO_LIBRARY}")
                set(OPENSSL_CRYPTO_LIBRARY "${_pscal_homebrew_openssl_root}/lib/libcrypto.dylib"
                    CACHE FILEPATH "OpenSSL Crypto library" FORCE)
            endif()
            if((NOT DEFINED OPENSSL_ROOT_DIR OR OPENSSL_ROOT_DIR STREQUAL "") OR
               (DEFINED OPENSSL_ROOT_DIR AND OPENSSL_ROOT_DIR AND NOT EXISTS "${OPENSSL_ROOT_DIR}/include"))
                set(OPENSSL_ROOT_DIR "${_pscal_homebrew_openssl_root}"
                    CACHE PATH "OpenSSL root directory" FORCE)
            endif()
        endif()
    endif()
    find_package(OpenSSL REQUIRED)
    # CMake's FindOpenSSL should provide imported targets, but some environments
    # (notably newer Homebrew/OpenSSL combos) occasionally omit them. Fall back
    # to raw library paths when the targets are missing so host builds keep working.
    if(TARGET OpenSSL::SSL AND TARGET OpenSSL::Crypto)
        set(PSCAL_OPENSSL_SSL_TARGET OpenSSL::SSL)
        set(PSCAL_OPENSSL_CRYPTO_TARGET OpenSSL::Crypto)
    else()
        set(PSCAL_OPENSSL_SSL_TARGET ${OPENSSL_SSL_LIBRARY})
        set(PSCAL_OPENSSL_CRYPTO_TARGET ${OPENSSL_CRYPTO_LIBRARY})
    endif()
endif()
if(PSCAL_MAC_APP)
    add_compile_definitions(PSCAL_MAC_APP=1)
endif()
if(PSCAL_PLATFORM_IOS)
    add_compile_definitions(PSCAL_TARGET_IOS __progname=pscal_progname __progname_full=pscal_progname_full)
    if(VPROC_ENABLE_STUBS_FOR_TESTS)
        add_compile_definitions(VPROC_ENABLE_STUBS_FOR_TESTS)
    endif()
    add_compile_options(-include ${CMAKE_SOURCE_DIR}/components/pscal-core/src/runtime/vproc/vproc_shim.h)
    if(PSCAL_MAC_APP)
        # The shim's macros rename messages too: SDL's Cocoa files sent [window vprocCloseShim].
        # No Objective-C here does a program's I/O.
        add_compile_definitions($<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:VPROC_SHIM_DISABLED=1>
                                $<$<COMPILE_LANGUAGE:OBJC,OBJCXX>:VPROC_SHIM_HARD_DISABLED=1>)
    endif()
    # vproc implementation compiles without the global shim overrides to avoid macro pollution.
    set_property(SOURCE components/pscal-core/src/runtime/vproc/vproc.c APPEND PROPERTY COMPILE_DEFINITIONS VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
    # path virtualization helpers must call the real syscalls to avoid recursion with vproc shim macros.
    set_property(SOURCE components/pscal-core/src/common/path_virtualization.c APPEND PROPERTY COMPILE_DEFINITIONS VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
    # path truncation helpers should bypass vproc shims to avoid recursive syscalls.
    set_property(SOURCE components/pscal-core/src/common/path_truncate.c APPEND PROPERTY COMPILE_DEFINITIONS VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
    # low-level tty/pty helpers must bypass vproc shim macros to avoid recursive interpose calls.
    set_property(SOURCE components/pscal-core/src/runtime/vproc/tty/pscal_fd.c APPEND PROPERTY COMPILE_DEFINITIONS VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
    set_property(SOURCE components/pscal-core/src/runtime/vproc/tty/pscal_pty.c APPEND PROPERTY COMPILE_DEFINITIONS VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
elseif(VPROC_ENABLE_STUBS_FOR_TESTS)
    add_compile_definitions(VPROC_ENABLE_STUBS_FOR_TESTS)
endif()

if(PSCAL_PLATFORM_IOS AND NOT TARGET pscal_common_frontend_shim)
    add_library(pscal_common_frontend_shim STATIC src/ios/common_frontend_shim.c)
    # This target is declared before the global C standard is set below, so
    # force C11 explicitly to keep inline/va_copy available in shim headers.
    target_compile_features(pscal_common_frontend_shim PRIVATE c_std_11)
endif()

# ---- Version Generation Logic ----
# The wall-clock build stamp is cached per build directory rather than recomputed
# on every configure. PROGRAM_VERSION below is a directory-scope compile
# definition applied to every target, so a stamp that changed with the clock
# changed the command line for the entire tree, and ninja rebuilt all of it.
# ios/Tools/ensure_static_libs.sh re-configures on every Xcode build, which made
# that a mass recompile roughly once a minute -- long enough that the Xcode phase
# looked hung. Caching makes repeat configures of the same build directory
# stable; a fresh build directory still gets a fresh stamp, and
# -DPSCAL_BUILD_STAMP=<value> overrides it (pass -UPSCAL_BUILD_STAMP to retake
# the current time).
if(NOT PSCAL_BUILD_STAMP)
    string(TIMESTAMP _pscal_build_stamp "%Y%m%d.%H%M")
    set(PSCAL_BUILD_STAMP "${_pscal_build_stamp}" CACHE STRING
        "Wall-clock stamp baked into PROGRAM_VERSION; fixed per build directory")
endif()
set(BASE_VERSION "${PSCAL_BUILD_STAMP}")
option(RELEASE_BUILD "Build as a release version (appends _REL)" OFF)
option(release "Enable the PSCAL release profile (all builtins, sans dascal)" OFF)
if(release)
    message(STATUS "Configuring PSCAL release profile: enabling all builtins and excluding dascal")
    set(RELEASE_BUILD ON CACHE BOOL "Build as a release version (appends _REL)" FORCE)
endif()
if(RELEASE_BUILD)
    set(VERSION_SUFFIX "_REL")
else()
    set(VERSION_SUFFIX "_DEV")
endif()
set(PROGRAM_VERSION_STRING "${BASE_VERSION}${VERSION_SUFFIX}")
message(STATUS "Building Pscal Version: ${PROGRAM_VERSION_STRING}")

# Discover the most recent annotated tag so `-v` can report it alongside the
# build identifier. Fall back to "untagged" when the repository has no tags or
# when `git` is unavailable (for example in source snapshots).
execute_process(
    COMMAND git describe --tags --abbrev=0
    WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
    OUTPUT_VARIABLE PSCAL_GIT_TAG
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET
    RESULT_VARIABLE GIT_DESCRIBE_RESULT
)
if(NOT GIT_DESCRIBE_RESULT EQUAL 0 OR PSCAL_GIT_TAG STREQUAL "")
    set(PSCAL_GIT_TAG "untagged")
endif()

# Versions. Each frontend, also as the apps' library, reports its component's VERSION
# (date of the last language-affecting change -- what its standalone and rootfs
# builds report too) plus the component commit it was built from, e.g.
# 2026-09-19-1+233cb06. VERSION is read at configure time and is a configure
# dependency. The commit is regenerated on every build, into a header that only
# that frontend's own sources include (core/build_info.h), so a new commit
# recompiles the files that print it -- not the tree, which is why the stamp
# above stays fixed per build directory. The programs that work on bytecode
# (pscalvm, pscald, pscalasm, pscaljson2bc) go by pscal-core, which has no VERSION:
# they print that stamp and pscal-core's commit.
set(PSCAL_BUILD_COMMIT_DIR "${CMAKE_BINARY_DIR}/generated/build_commit")
add_custom_target(pscal_build_commits
    COMMAND "${CMAKE_COMMAND}"
        "-DPSCAL_SOURCE_DIR=${CMAKE_SOURCE_DIR}"
        "-DOUT_DIR=${PSCAL_BUILD_COMMIT_DIR}"
        "-DCOMPONENTS=pascal,clike,rea,aether,exsh,pscal-core"
        -P "${CMAKE_SOURCE_DIR}/cmake/PscalBuildCommit.cmake"
    # Undeclared, Ninja would recompile the files that include them one build late.
    BYPRODUCTS
        "${PSCAL_BUILD_COMMIT_DIR}/pascal/pscal_build_commit.h"
        "${PSCAL_BUILD_COMMIT_DIR}/clike/pscal_build_commit.h"
        "${PSCAL_BUILD_COMMIT_DIR}/rea/pscal_build_commit.h"
        "${PSCAL_BUILD_COMMIT_DIR}/aether/pscal_build_commit.h"
        "${PSCAL_BUILD_COMMIT_DIR}/exsh/pscal_build_commit.h"
        "${PSCAL_BUILD_COMMIT_DIR}/pscal-core/pscal_build_commit.h"
    COMMENT "Recording frontend build commits"
    VERBATIM)

function(pscal_frontend_version target component)
    set(version_file "${CMAKE_SOURCE_DIR}/components/${component}/VERSION")
    if(EXISTS "${version_file}")
        file(STRINGS "${version_file}" component_version LIMIT_COUNT 1)
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${version_file}")
        if(component_version)
            target_compile_definitions(${target} PRIVATE
                PSCAL_PROGRAM_VERSION_OVERRIDE="${component_version}")
        endif()
    endif()
    add_dependencies(${target} pscal_build_commits)
    target_include_directories(${target} PRIVATE "${PSCAL_BUILD_COMMIT_DIR}/${component}")
    target_compile_definitions(${target} PRIVATE PSCAL_BUILD_COMMIT_HEADER=\"pscal_build_commit.h\")
endfunction()
# ---- End Version Generation Logic ----

set(CMAKE_C_STANDARD 11)
add_compile_options(-Wall)
if(CMAKE_C_COMPILER_ID MATCHES "Clang")
    # PSCAL_VALUE_FIELD (pscal-core core/types.h) keeps a `const Value`
    # _Generic branch for compilers that do not drop qualifiers during
    # lvalue conversion; clang does drop them and warns it is unreachable.
    add_compile_options(-Wno-unreachable-code-generic-assoc)
endif()

# VM 2.0 Phase 2a (plan Docs/pscal_vm2_plan.md §5.6, goal G2): mprotect(PROT_READ)
# a chunk's CODE buffer once it's prepared for execution, so any code path
# that still tries to write into it crashes loudly instead of silently
# succeeding -- proof the self-modifying-code migration actually happened.
# Defaults on for Debug builds (this is where build-asan lives), off otherwise.
if(CMAKE_BUILD_TYPE STREQUAL "Debug")
    option(PSCAL_VM_CODE_PROTECT "mprotect(PROT_READ) bytecode CODE after load (debug-only immutability enforcement)" ON)
else()
    option(PSCAL_VM_CODE_PROTECT "mprotect(PROT_READ) bytecode CODE after load (debug-only immutability enforcement)" OFF)
endif()

# VM 2.0 Phase 7 (plan Docs/pscal_vm2_plan.md §7.1): dlopen-based plugin
# loading (--ext/PSCAL_EXT_DIR). Deployment-level hard gate, independent of
# the runtime --deny ext / PSCAL_VM_DENY=ext sandbox control -- OFF compiles
# the real dlopen path out of ext_builtins/plugin_loader.c entirely, so no
# runtime flag/env var can re-enable it. Default ON; configure with
# -DPSCAL_ENABLE_EXT_PLUGINS=OFF for a build that should never have this
# capability at all.
option(PSCAL_ENABLE_EXT_PLUGINS "Enable dlopen-based plugin loading (--ext/PSCAL_EXT_DIR)" ON)

if(UNIX AND NOT APPLE)
    add_compile_definitions(_GNU_SOURCE _POSIX_C_SOURCE=200809L)
endif()

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)
add_compile_definitions(
    PROGRAM_VERSION="${PROGRAM_VERSION_STRING}"
    PSCAL_GIT_TAG="${PSCAL_GIT_TAG}"
)

# Derive the default install root from the selected CMake install prefix so a
# customised `-DCMAKE_INSTALL_PREFIX` keeps runtime assets colocated with the
# binaries unless users explicitly override `-DPSCAL_INSTALL_ROOT`.
set(_pscal_install_prefix "${CMAKE_INSTALL_PREFIX}")
if(NOT _pscal_install_prefix)
    set(_pscal_install_prefix "/usr/local")
endif()
string(REGEX REPLACE "/$" "" _pscal_install_prefix "${_pscal_install_prefix}")
if(_pscal_install_prefix MATCHES "/pscal$")
    set(_pscal_install_root_default "${_pscal_install_prefix}")
else()
    set(_pscal_install_root_default "${_pscal_install_prefix}/pscal")
endif()
set(PSCAL_INSTALL_ROOT "${_pscal_install_root_default}" CACHE PATH "Default PSCAL runtime asset directory")
string(REGEX REPLACE "/$" "" PSCAL_INSTALL_ROOT "${PSCAL_INSTALL_ROOT}")
file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/generated")
configure_file(components/pscal-core/src/core/pscal_paths.h.in "${CMAKE_BINARY_DIR}/generated/pscal_paths.h" @ONLY)
include_directories("${CMAKE_BINARY_DIR}/generated")

if(PSCAL_PLATFORM_IOS AND NOT PSCAL_USE_HOST_OPENSSL)
    set(PSCAL_OPENSSL_SOURCE_DIR "${CMAKE_SOURCE_DIR}/third-party/openssl-4.1.1")
    if(NOT EXISTS "${PSCAL_OPENSSL_SOURCE_DIR}/Configure")
        message(FATAL_ERROR "third-party/openssl-4.1.1 not found; please add the OpenSSL sources")
    endif()
    find_program(PSCAL_PERL_EXECUTABLE perl REQUIRED)
    find_program(PSCAL_MAKE_EXECUTABLE make REQUIRED)

    if(CMAKE_OSX_ARCHITECTURES)
        string(REPLACE ";" " " _pscal_openssl_arch "${CMAKE_OSX_ARCHITECTURES}")
    else()
        set(_pscal_openssl_arch "arm64")
    endif()
    set(_pscal_openssl_jobs "")
    if(PSCAL_MAC_APP)
        set(_pscal_openssl_jobs -j6)
        if(NOT _pscal_openssl_arch MATCHES "^(arm64|x86_64)$" OR NOT CMAKE_OSX_DEPLOYMENT_TARGET)
            message(FATAL_ERROR "The macOS app's libraries build for one architecture at a time, with a deployment target; "
                "ios/Tools/ensure_static_libs.sh joins the two.")
        endif()
        set(_pscal_openssl_platform "macOS app")
        set(_pscal_openssl_target "darwin64-${_pscal_openssl_arch}-cc")
        set(_pscal_openssl_version_flag "-mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}")
        set(_pscal_openssl_bitcode_flag "")
    else()
        set(_pscal_openssl_platform "iOS")
        if(CMAKE_OSX_SYSROOT MATCHES "Simulator")
            set(_pscal_openssl_target "iossimulator-xcrun")
        else()
            set(_pscal_openssl_target "ios64-cross")
        endif()
        get_filename_component(_pscal_sdk_dir "${CMAKE_OSX_SYSROOT}" DIRECTORY)
        get_filename_component(_pscal_cross_top "${_pscal_sdk_dir}" DIRECTORY)
        get_filename_component(_pscal_cross_sdk "${CMAKE_OSX_SYSROOT}" NAME)
        if(CMAKE_OSX_DEPLOYMENT_TARGET)
            set(_pscal_openssl_min_version "${CMAKE_OSX_DEPLOYMENT_TARGET}")
        else()
            set(_pscal_openssl_min_version "15.0")
        endif()
        if(PSCALI_IOS_PLATFORM STREQUAL "SIMULATOR")
            set(_pscal_openssl_version_flag "-mios-simulator-version-min=${_pscal_openssl_min_version}")
        else()
            set(_pscal_openssl_version_flag "-miphoneos-version-min=${_pscal_openssl_min_version}")
        endif()
        set(_pscal_openssl_bitcode_flag "-fembed-bitcode")
    endif()

    set(PSCAL_OPENSSL_BUILD_DIR "${CMAKE_BINARY_DIR}/third-party/openssl/build")
    set(PSCAL_OPENSSL_INSTALL_DIR "${CMAKE_BINARY_DIR}/third-party/openssl/install")
    set(_pscal_openssl_stamp_file "${PSCAL_OPENSSL_INSTALL_DIR}/.pscal_openssl_target")
    set(_pscal_openssl_stamp_value "${_pscal_openssl_platform};${_pscal_openssl_target};${_pscal_openssl_version_flag};${_pscal_openssl_arch}")
    if(EXISTS "${_pscal_openssl_stamp_file}")
        file(READ "${_pscal_openssl_stamp_file}" _pscal_openssl_stamp_content)
        string(STRIP "${_pscal_openssl_stamp_content}" _pscal_openssl_stamp_content)
        if(NOT _pscal_openssl_stamp_content STREQUAL _pscal_openssl_stamp_value)
            message(STATUS "OpenSSL deployment target changed; resetting cached build/install directories")
            file(REMOVE_RECURSE "${PSCAL_OPENSSL_BUILD_DIR}" "${PSCAL_OPENSSL_INSTALL_DIR}")
        endif()
    endif()
    file(MAKE_DIRECTORY "${PSCAL_OPENSSL_BUILD_DIR}")
    file(MAKE_DIRECTORY("${PSCAL_OPENSSL_INSTALL_DIR}"))
    file(MAKE_DIRECTORY("${PSCAL_OPENSSL_INSTALL_DIR}/include"))
    file(WRITE "${_pscal_openssl_stamp_file}" "${_pscal_openssl_stamp_value}\n")

    set(_pscal_openssl_configure
        ${PSCAL_PERL_EXECUTABLE} "${PSCAL_OPENSSL_SOURCE_DIR}/Configure"
        ${_pscal_openssl_target} no-shared no-dso no-tests
        --prefix=${PSCAL_OPENSSL_INSTALL_DIR} --openssldir=${PSCAL_OPENSSL_INSTALL_DIR}/ssl
    )

    set(_pscal_openssl_sysroot "${CMAKE_OSX_SYSROOT}")
    if(NOT IS_ABSOLUTE "${_pscal_openssl_sysroot}")
        execute_process(
            COMMAND xcrun --sdk ${CMAKE_OSX_SYSROOT} --show-sdk-path
            OUTPUT_VARIABLE _pscal_openssl_sysroot_resolved
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
            RESULT_VARIABLE _pscal_openssl_sysroot_status
        )
        if(_pscal_openssl_sysroot_status EQUAL 0 AND _pscal_openssl_sysroot_resolved)
            set(_pscal_openssl_sysroot "${_pscal_openssl_sysroot_resolved}")
        endif()
    endif()

    set(_pscal_openssl_extra_cflags "")
    if(NOT _pscal_openssl_version_flag STREQUAL "")
        list(APPEND _pscal_openssl_extra_cflags "${_pscal_openssl_version_flag}")
    endif()
    if(NOT _pscal_openssl_bitcode_flag STREQUAL "")
        list(APPEND _pscal_openssl_extra_cflags "${_pscal_openssl_bitcode_flag}")
    endif()
    string(REPLACE ";" " " _pscal_openssl_extra_cflags "${_pscal_openssl_extra_cflags}")

    set(_pscal_openssl_env
        "CC=${CMAKE_C_COMPILER}"
        "CFLAGS=${CMAKE_C_FLAGS} -arch ${_pscal_openssl_arch} -isysroot ${_pscal_openssl_sysroot} ${_pscal_openssl_extra_cflags}"
        "CXXFLAGS=${CMAKE_CXX_FLAGS} -arch ${_pscal_openssl_arch} -isysroot ${_pscal_openssl_sysroot} ${_pscal_openssl_extra_cflags}"
        "LDFLAGS=${CMAKE_EXE_LINKER_FLAGS}"
    )
    if(DEFINED _pscal_cross_top AND NOT _pscal_cross_top STREQUAL "")
        list(APPEND _pscal_openssl_env "CROSS_TOP=${_pscal_cross_top}")
    endif()
    if(DEFINED _pscal_cross_sdk AND NOT _pscal_cross_sdk STREQUAL "")
        list(APPEND _pscal_openssl_env "CROSS_SDK=${_pscal_cross_sdk}")
    endif()

    add_custom_command(
        OUTPUT "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libssl.a" "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libcrypto.a"
        COMMAND ${CMAKE_COMMAND} -E env ${_pscal_openssl_env} ${_pscal_openssl_configure}
        COMMAND ${CMAKE_COMMAND} -E env ${_pscal_openssl_env} ${PSCAL_MAKE_EXECUTABLE} ${_pscal_openssl_jobs} build_libs
        COMMAND ${CMAKE_COMMAND} -E env ${_pscal_openssl_env} ${PSCAL_MAKE_EXECUTABLE} install_dev
        WORKING_DIRECTORY "${PSCAL_OPENSSL_BUILD_DIR}"
        DEPENDS "${PSCAL_OPENSSL_SOURCE_DIR}/Configure"
        COMMENT "Building OpenSSL for ${_pscal_openssl_platform}"
        VERBATIM
    )

    add_custom_target(pscal_openssl ALL
        DEPENDS "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libssl.a" "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libcrypto.a")

    add_library(pscal_openssl_crypto STATIC IMPORTED)
    set_target_properties(pscal_openssl_crypto PROPERTIES
        IMPORTED_LOCATION "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libcrypto.a"
        INTERFACE_INCLUDE_DIRECTORIES "${PSCAL_OPENSSL_INSTALL_DIR}/include")
    add_dependencies(pscal_openssl_crypto pscal_openssl)

    add_library(pscal_openssl_ssl STATIC IMPORTED)
    set_target_properties(pscal_openssl_ssl PROPERTIES
        IMPORTED_LOCATION "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libssl.a"
        INTERFACE_INCLUDE_DIRECTORIES "${PSCAL_OPENSSL_INSTALL_DIR}/include"
        INTERFACE_LINK_LIBRARIES pscal_openssl_crypto)
    add_dependencies(pscal_openssl_ssl pscal_openssl)
    set(PSCAL_OPENSSL_SSL_TARGET pscal_openssl_ssl)
    set(PSCAL_OPENSSL_CRYPTO_TARGET pscal_openssl_crypto)
    if(NOT TARGET OpenSSL::Crypto)
        add_library(OpenSSL::Crypto ALIAS pscal_openssl_crypto)
    endif()
    if(NOT TARGET OpenSSL::SSL)
        add_library(OpenSSL::SSL ALIAS pscal_openssl_ssl)
    endif()
endif()
file(WRITE "${CMAKE_BINARY_DIR}/pscal_install_root.txt" "${PSCAL_INSTALL_ROOT}\n")

file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/generated/openssh")
configure_file(third-party/openssh-10.7p2/config_pscal_ios.h
    "${CMAKE_BINARY_DIR}/generated/openssh/config.h" COPYONLY)
file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/generated/openrsync")
configure_file(third-party/openrsync/config_pscal.h
    "${CMAKE_BINARY_DIR}/generated/openrsync/config.h" COPYONLY)
set(PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR "")
if(NOT PSCAL_PLATFORM_IOS)
    file(READ "${CMAKE_BINARY_DIR}/generated/openssh/config.h" _pscal_openssh_config_h)
    string(REGEX REPLACE "#define[ \t]+SOCK_HAS_LEN[ \t]+1" "/* #undef SOCK_HAS_LEN */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRUCT_PASSWD_PW_CHANGE[ \t]+1" "/* #undef HAVE_STRUCT_PASSWD_PW_CHANGE */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRUCT_PASSWD_PW_CLASS[ \t]+1" "/* #undef HAVE_STRUCT_PASSWD_PW_CLASS */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRUCT_PASSWD_PW_EXPIRE[ \t]+1" "/* #undef HAVE_STRUCT_PASSWD_PW_EXPIRE */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRTONUM[ \t]+1" "/* #undef HAVE_STRTONUM */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRLCPY[ \t]+1" "/* #undef HAVE_STRLCPY */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_STRLCAT[ \t]+1" "/* #undef HAVE_STRLCAT */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_UTIL_H[ \t]+1" "/* #undef HAVE_UTIL_H */"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")
    string(REGEX REPLACE "#define[ \t]+HAVE_DECL_UINT32_MAX[ \t]+1" "#define HAVE_DECL_UINT32_MAX 1"
        _pscal_openssh_config_h "${_pscal_openssh_config_h}")

    find_path(PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR
        NAMES rpc/types.h
        PATH_SUFFIXES "" tirpc)
    if(PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR)
        message(STATUS "OpenSSH: using rpc/types.h from ${PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR}")
    else()
        string(REPLACE "#define HAVE_RPC_TYPES_H 1" "/* #undef HAVE_RPC_TYPES_H */"
            _pscal_openssh_config_h "${_pscal_openssh_config_h}")
        message(STATUS "OpenSSH: rpc/types.h not found; disabling HAVE_RPC_TYPES_H")
    endif()
    file(WRITE "${CMAKE_BINARY_DIR}/generated/openssh/config.h" "${_pscal_openssh_config_h}")

    file(READ "${CMAKE_BINARY_DIR}/generated/openssh/config.h" _pscal_openssh_config_h_verify)
    if(_pscal_openssh_config_h_verify MATCHES "#define[ \t]+SOCK_HAS_LEN[ \t]+1")
        message(FATAL_ERROR "OpenSSH host config unexpectedly defines SOCK_HAS_LEN; expected it to be undefined off iOS.")
    endif()
    foreach(_pscal_bad_def IN ITEMS HAVE_STRUCT_PASSWD_PW_CHANGE HAVE_STRUCT_PASSWD_PW_CLASS HAVE_STRUCT_PASSWD_PW_EXPIRE HAVE_UTIL_H)
        if(_pscal_openssh_config_h_verify MATCHES "#define[ \t]+${_pscal_bad_def}[ \t]+1")
            message(FATAL_ERROR "OpenSSH host config unexpectedly defines ${_pscal_bad_def}; expected it to be undefined off iOS.")
        endif()
    endforeach()
endif()

# OpenSSH's configure writes shim headers so its sources can include headers a
# platform lacks without #ifdefs (COMPATINCLUDES in its configure.ac). Make the
# same set from the final config.h.
set(PSCAL_OPENSSH_COMPAT_INCLUDE_DIR "${CMAKE_BINARY_DIR}/generated/openssh/compat-include")
file(REMOVE_RECURSE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}")
file(MAKE_DIRECTORY "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/sys")
file(WRITE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/sys/queue.h" "#include \"openbsd-compat/sys-queue.h\"\n")
file(WRITE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/sys/tree.h" "#include \"openbsd-compat/sys-tree.h\"\n")
file(READ "${CMAKE_BINARY_DIR}/generated/openssh/config.h" _pscal_openssh_config_final)
if(_pscal_openssh_config_final MATCHES "#define[ \t]+BROKEN_GLOB[ \t]+1")
    file(WRITE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/glob.h" "#include \"openbsd-compat/glob.h\"\n")
endif()
foreach(_pscal_openssh_hdr IN ITEMS endian.h ifaddrs.h libgen.h paths.h netgroup.h nlist.h
        poll.h stdint.h sys/mman.h sys/stat.h sys/statvfs.h sys/time.h sys/un.h time.h util.h)
    string(TOUPPER "HAVE_${_pscal_openssh_hdr}" _pscal_openssh_have)
    string(REGEX REPLACE "[/.]" "_" _pscal_openssh_have "${_pscal_openssh_have}")
    if(NOT _pscal_openssh_config_final MATCHES "#define[ \t]+${_pscal_openssh_have}[ \t]+1")
        if(_pscal_openssh_hdr STREQUAL "poll.h")
            file(WRITE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/poll.h"
                "#ifdef HAVE_SYS_POLL_H\n#include <sys/poll.h>\n#endif\n")
        else()
            file(WRITE "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}/${_pscal_openssh_hdr}" "")
        endif()
    endif()
endforeach()

# Resolve the final runtime destination so install rules can write directly to
# either an absolute override or the default path under the chosen prefix.
set(PSCAL_INSTALL_ROOT_RESOLVED "${PSCAL_INSTALL_ROOT}")
if(NOT IS_ABSOLUTE "${PSCAL_INSTALL_ROOT_RESOLVED}")
    set(PSCAL_INSTALL_ROOT_RESOLVED "${CMAKE_INSTALL_PREFIX}/${PSCAL_INSTALL_ROOT_RESOLVED}")
endif()
string(REGEX REPLACE "/$" "" PSCAL_INSTALL_ROOT_RESOLVED "${PSCAL_INSTALL_ROOT_RESOLVED}")

set(_pscal_runtime_dest "${PSCAL_INSTALL_ROOT}")
if(IS_ABSOLUTE "${_pscal_runtime_dest}")
    file(RELATIVE_PATH _pscal_install_root_relative "${CMAKE_INSTALL_PREFIX}" "${PSCAL_INSTALL_ROOT_RESOLVED}")
    string(SUBSTRING "${_pscal_install_root_relative}" 0 2 _pscal_relative_prefix)
    if(_pscal_install_root_relative STREQUAL "")
        set(_pscal_runtime_dest ".")
    elseif(_pscal_relative_prefix STREQUAL "..")
        set(_pscal_runtime_dest "${PSCAL_INSTALL_ROOT_RESOLVED}")
    else()
        set(_pscal_runtime_dest "${_pscal_install_root_relative}")
    endif()
elseif(_pscal_runtime_dest STREQUAL "")
    set(_pscal_runtime_dest ".")
endif()

set(PSCAL_INSTALL_ROOT_DESTINATION "${_pscal_runtime_dest}")

# Optionally build additional binaries
option(BUILD_DASCAL "Build the dascal debugging binary" OFF)
# The dascal debugger is no longer shipped on any platform.
set(BUILD_DASCAL OFF CACHE BOOL "Build the dascal debugging binary" FORCE)
option(BUILD_PSCALD "Build the standalone bytecode decompiler" ON)
if(release)
    set(BUILD_PSCALD ON CACHE BOOL "Build the standalone bytecode decompiler" FORCE)
endif()

if(BUILD_DASCAL)
    add_compile_definitions(BUILD_DASCAL)
endif()
if(BUILD_PSCALD)
    add_compile_definitions(BUILD_PSCALD)
endif()

# Optionally emit static libraries (default when targeting iOS).
set(_PSCAL_BUILD_STATIC_LIBS_DEFAULT OFF)
if(PSCAL_PLATFORM_IOS)
    set(_PSCAL_BUILD_STATIC_LIBS_DEFAULT ON)
endif()
option(PSCAL_BUILD_STATIC_LIBS "Build PSCAL static libraries for embedding runners" ${_PSCAL_BUILD_STATIC_LIBS_DEFAULT})

# Optionally enable SDL-based features
set(_PSCAL_SDL_DEFAULT ON)
option(SDL "Enable SDL-based graphics and audio" ${_PSCAL_SDL_DEFAULT})
if(release)
    set(SDL ON CACHE BOOL "Enable SDL-based graphics and audio" FORCE)
endif()
option(PSCAL_USE_SDL3 "Prefer SDL3 over SDL2 when SDL support is enabled (falls back automatically)" OFF)
set(PSCAL_SDL_PLATFORM_LIBS "")

# ---- Extended builtin categories ----
option(ENABLE_EXT_BUILTIN_MATH "Enable extended math builtins" ON)
option(ENABLE_EXT_BUILTIN_STRINGS "Enable extended string builtins" ON)
option(ENABLE_EXT_BUILTIN_SYSTEM "Enable extended system builtins" ON)
option(ENABLE_EXT_BUILTIN_USER "Enable extended user builtins" ON)
option(ENABLE_EXT_BUILTIN_YYJSON "Enable extended yyjson builtins" ON)
option(ENABLE_EXT_BUILTIN_SQLITE "Enable extended sqlite builtins" ON)

# Default the 3D extended builtins to ON whenever SDL support is enabled so
# the bundled 3D demos (which rely on the physics helpers) continue to work
# out of the box.  Respect explicit cache values when users override the
# toggle on the command line.
set(_ENABLE_EXT_BUILTIN_3D_DEFAULT OFF)
if(SDL)
    set(_ENABLE_EXT_BUILTIN_3D_DEFAULT ON)
endif()
option(ENABLE_EXT_BUILTIN_3D "Enable extended 3D builtins" ${_ENABLE_EXT_BUILTIN_3D_DEFAULT})
option(ENABLE_EXT_BUILTIN_GRAPHICS "Enable extended graphics builtins" ON)
option(ENABLE_EXT_BUILTIN_OPENAI "Enable extended OpenAI builtins" ON)
if(PSCAL_PLATFORM_IOS AND SDL)
    # iOS builds ship SDL examples that depend on the 3D helper builtins.
    # Force-enable them so stale cache values cannot silently strip support.
    set(ENABLE_EXT_BUILTIN_3D ON CACHE BOOL "Enable extended 3D builtins" FORCE)
endif()
if(release)
    set(ENABLE_EXT_BUILTIN_MATH ON CACHE BOOL "Enable extended math builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_STRINGS ON CACHE BOOL "Enable extended string builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_SYSTEM ON CACHE BOOL "Enable extended system builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_USER ON CACHE BOOL "Enable extended user builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_YYJSON ON CACHE BOOL "Enable extended yyjson builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_SQLITE ON CACHE BOOL "Enable extended sqlite builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_3D ON CACHE BOOL "Enable extended 3D builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_GRAPHICS ON CACHE BOOL "Enable extended graphics builtins" FORCE)
    set(ENABLE_EXT_BUILTIN_OPENAI ON CACHE BOOL "Enable extended OpenAI builtins" FORCE)
endif()

if(ENABLE_EXT_BUILTIN_MATH)
    add_compile_definitions(ENABLE_EXT_BUILTIN_MATH)
endif()
if(ENABLE_EXT_BUILTIN_STRINGS)
    add_compile_definitions(ENABLE_EXT_BUILTIN_STRINGS)
endif()
if(ENABLE_EXT_BUILTIN_SYSTEM)
    add_compile_definitions(ENABLE_EXT_BUILTIN_SYSTEM)
endif()
if(ENABLE_EXT_BUILTIN_YYJSON)
    add_compile_definitions(ENABLE_EXT_BUILTIN_YYJSON)
endif()
if(ENABLE_EXT_BUILTIN_USER)
    add_compile_definitions(ENABLE_EXT_BUILTIN_USER)
endif()
if(ENABLE_EXT_BUILTIN_3D)
    add_compile_definitions(ENABLE_EXT_BUILTIN_3D)
endif()
if(ENABLE_EXT_BUILTIN_GRAPHICS)
    add_compile_definitions(ENABLE_EXT_BUILTIN_GRAPHICS)
endif()
set(PSCAL_SQLITE_LIBS "")
set(PSCAL_SQLITE_INCLUDE_DIRS "")
if(ENABLE_EXT_BUILTIN_SQLITE)
    if(DEFINED SQLite3_INCLUDE_DIR AND NOT EXISTS "${SQLite3_INCLUDE_DIR}/sqlite3.h")
        unset(SQLite3_INCLUDE_DIR CACHE)
    endif()
    if(DEFINED SQLite3_LIBRARY AND NOT EXISTS "${SQLite3_LIBRARY}")
        unset(SQLite3_LIBRARY CACHE)
    endif()

    if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
        set(_PSCAL_SQLITE_SYSROOT "${CMAKE_OSX_SYSROOT}")
        if(_PSCAL_SQLITE_SYSROOT STREQUAL "iphoneos" OR _PSCAL_SQLITE_SYSROOT STREQUAL "iphonesimulator")
            execute_process(
                COMMAND xcrun --sdk ${_PSCAL_SQLITE_SYSROOT} --show-sdk-path
                OUTPUT_VARIABLE _PSCAL_SQLITE_SYSROOT
                OUTPUT_STRIP_TRAILING_WHITESPACE
                ERROR_QUIET
            )
        endif()
        if(_PSCAL_SQLITE_SYSROOT AND EXISTS "${_PSCAL_SQLITE_SYSROOT}/usr/include/sqlite3.h")
            set(PSCAL_SQLITE_INCLUDE_DIRS "${_PSCAL_SQLITE_SYSROOT}/usr/include")
        endif()
        if(_PSCAL_SQLITE_SYSROOT AND EXISTS "${_PSCAL_SQLITE_SYSROOT}/usr/lib/libsqlite3.tbd")
            set(PSCAL_SQLITE_LIBS "${_PSCAL_SQLITE_SYSROOT}/usr/lib/libsqlite3.tbd")
        endif()
        unset(_PSCAL_SQLITE_SYSROOT)
    endif()

    if(PSCAL_SQLITE_LIBS AND PSCAL_SQLITE_INCLUDE_DIRS)
        add_compile_definitions(ENABLE_EXT_BUILTIN_SQLITE)
    else()
        find_package(SQLite3 QUIET)
        if(SQLite3_FOUND)
            add_compile_definitions(ENABLE_EXT_BUILTIN_SQLITE)
            if(SQLite3_LIBRARIES)
                set(PSCAL_SQLITE_LIBS ${SQLite3_LIBRARIES})
            endif()
            if(SQLite3_INCLUDE_DIRS)
                set(PSCAL_SQLITE_INCLUDE_DIRS ${SQLite3_INCLUDE_DIRS})
            endif()
        else()
            if(release)
                message(FATAL_ERROR "-Drelease requires SQLite3 development files so extended sqlite builtins can be enabled.")
            else()
                message(WARNING "SQLite3 development files not found; disabling sqlite extended builtins. Set -DENABLE_EXT_BUILTIN_SQLITE=OFF to silence this warning.")
                set(ENABLE_EXT_BUILTIN_SQLITE OFF CACHE BOOL "Enable extended sqlite builtins" FORCE)
            endif()
        endif()
    endif()
endif()
if(APPLE)
    set_property(SOURCE components/pscal-core/src/backend_ast/graphics_3d_metal_apple.m
        APPEND PROPERTY COMPILE_OPTIONS -fobjc-arc)
endif()

# ---- macOS SDK auto-detect (fixes stale MacOSX.sdk paths) ----
if(APPLE AND NOT DEFINED CMAKE_OSX_SYSROOT)
    execute_process(
        COMMAND xcrun --sdk macosx --show-sdk-path
        OUTPUT_VARIABLE _MACOSX_SDK_PATH
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET
    )
    if(_MACOSX_SDK_PATH AND EXISTS "${_MACOSX_SDK_PATH}/usr/include")
        set(CMAKE_OSX_SYSROOT "${_MACOSX_SDK_PATH}" CACHE PATH "Selected macOS SDK" FORCE)
        message(STATUS "Using macOS SDK: ${CMAKE_OSX_SYSROOT}")
    endif()
endif()

# ---- Include Directories (Project Structure) ----
include_directories(
    src
    components/pscal-core/src
    components/pscal-core/src/core
    components/pascal/src
    components/clike/src
    components/rea/src
    components/aether/src
    components/exsh/src
    components/pscal-core/src/symbol
    components/pscal-core/src/backend_ast
    components/pscal-core/src/compiler
    components/pscal-core/src/vm
    components/pscal-core/src/third_party/yyjson
    lib
    components/pscal-core/lib
)
if(PSCAL_PLATFORM_IOS)
    # -idirafter, not -I: searched after the SDK and every -I directory. As an
    # -I directory, smallclue's src/spawn.h (its fork-less spawn helper)
    # shadowed the SDK's <spawn.h>, and openssh's scp.c/sftp.c lost
    # posix_spawn*. (-iquote is no better: it puts smallclue's src/shell/lexer.h
    # ahead of exsh's for "shell/lexer.h".) smallclue's own files find their
    # headers beside them.
    add_compile_options("SHELL:-idirafter ${CMAKE_CURRENT_SOURCE_DIR}/src/smallclue/src")
endif()
include_directories(
    src/smallclue
)
if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_INCLUDE_DIRS)
    include_directories(${PSCAL_SQLITE_INCLUDE_DIRS})
endif()

# ---- Dependencies ----
set(PSCAL_OPENGL_TARGET "")

if(SDL)
    set(PSCAL_SDL_INCLUDE_DIRS "")
    set(PSCAL_SDL_LIBRARIES "")
    set(PSCAL_SDL_CORE_LINK_LIBS "")
    set(_PSCAL_SDL_PROVIDER "")
    set(_PSCAL_SDL_SELECTED_MAJOR "")

    if(PSCAL_PLATFORM_IOS)
        set(_PSCAL_SDL_SELECTED_MAJOR 2)
        set(_PSCAL_SDL_PROVIDER "vendored subprojects")
        set(_PSCAL_VENDORED_SDL2_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/third-party/SDL2")
        set(_PSCAL_VENDORED_SDL2_SRC "${_PSCAL_VENDORED_SDL2_ROOT}/SDL2-2.32.10")
        set(_PSCAL_VENDORED_SDL2_IMAGE_SRC "${_PSCAL_VENDORED_SDL2_ROOT}/SDL2_image-2.8.12")
        set(_PSCAL_VENDORED_SDL2_MIXER_SRC "${_PSCAL_VENDORED_SDL2_ROOT}/SDL2_mixer-2.8.2")
        set(_PSCAL_VENDORED_SDL2_TTF_SRC "${_PSCAL_VENDORED_SDL2_ROOT}/SDL2_ttf-2.24.0")
        set(CMAKE_POLICY_VERSION_MINIMUM 3.5)

        function(_pscal_check_vendored_component label path)
            if(NOT EXISTS "${path}/CMakeLists.txt")
                message(FATAL_ERROR "Missing vendored ${label} source directory at ${path}. Run the vendor sync or update the checkout.")
            endif()
        endfunction()

        function(_pscal_add_vendored_component label path)
            _pscal_check_vendored_component(${label} "${path}")
            add_subdirectory("${path}" "${CMAKE_BINARY_DIR}/third-party/${label}")
        endfunction()

        set(BUILD_SHARED_LIBS OFF CACHE BOOL "Build vendored SDL components as static libraries" FORCE)
        set(SDL_SHARED OFF CACHE BOOL "Disable SDL shared library for vendored build" FORCE)
        set(SDL_STATIC ON CACHE BOOL "Enable SDL static library for vendored build" FORCE)
        set(SDL_TEST OFF CACHE BOOL "Disable SDL test library for vendored build" FORCE)
        set(SDL_TESTS OFF CACHE BOOL "Disable SDL test programs for vendored build" FORCE)
        set(SDL_INSTALL_TESTS OFF CACHE BOOL "Disable SDL test install rules" FORCE)
        set(SDL2_DISABLE_INSTALL ON CACHE BOOL "Disable SDL2 install targets for vendored build" FORCE)

        set(SDL2IMAGE_INSTALL OFF CACHE BOOL "Disable SDL2_image installation" FORCE)
        set(SDL2IMAGE_SAMPLES OFF CACHE BOOL "Disable SDL2_image samples" FORCE)
        set(SDL2IMAGE_SAMPLES_INSTALL OFF CACHE BOOL "Disable SDL2_image sample install" FORCE)
        set(SDL2IMAGE_TESTS OFF CACHE BOOL "Disable SDL2_image tests" FORCE)
        set(SDL2IMAGE_TESTS_INSTALL OFF CACHE BOOL "Disable SDL2_image test install" FORCE)
        set(SDL2IMAGE_VENDORED ON CACHE BOOL "Use vendored dependencies for SDL2_image" FORCE)
        set(SDL2IMAGE_BUILD_SHARED_LIBS OFF CACHE BOOL "Build SDL2_image as a static library" FORCE)
        set(SDL2IMAGE_AVIF OFF CACHE BOOL "Disable AVIF loader to avoid missing vendored deps" FORCE)
        set(SDL2IMAGE_JXL OFF CACHE BOOL "Disable JXL loader to avoid missing vendored deps" FORCE)
        set(SDL2IMAGE_TIF OFF CACHE BOOL "Disable TIFF loader to avoid missing vendored deps" FORCE)
        set(SDL2IMAGE_WEBP OFF CACHE BOOL "Disable WEBP loader to avoid missing vendored deps" FORCE)

        set(SDL2MIXER_INSTALL OFF CACHE BOOL "Disable SDL2_mixer installation" FORCE)
        set(SDL2MIXER_SAMPLES OFF CACHE BOOL "Disable SDL2_mixer sample programs" FORCE)
        set(SDL2MIXER_SAMPLES_INSTALL OFF CACHE BOOL "Disable SDL2_mixer sample install" FORCE)
        set(SDL2MIXER_FLAC OFF CACHE BOOL "Disable FLAC support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_GME OFF CACHE BOOL "Disable GME support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_MOD OFF CACHE BOOL "Disable MOD support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_MIDI OFF CACHE BOOL "Disable MIDI support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_OPUS OFF CACHE BOOL "Disable Opus support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_WAVPACK OFF CACHE BOOL "Disable WavPack support in SDL2_mixer for iOS build" FORCE)
        set(SDL2MIXER_BUILD_SHARED_LIBS OFF CACHE BOOL "Build SDL2_mixer as a static library" FORCE)

        set(SDL2TTF_INSTALL OFF CACHE BOOL "Disable SDL2_ttf installation" FORCE)
        set(SDL2TTF_SAMPLES OFF CACHE BOOL "Disable SDL2_ttf samples" FORCE)
        set(SDL2TTF_VENDORED ON CACHE BOOL "Use vendored dependencies for SDL2_ttf" FORCE)
        set(SDL2TTF_BUILD_SHARED_LIBS OFF CACHE BOOL "Build SDL2_ttf as a static library" FORCE)

        set(_PSCAL_VENDORED_SDL_C_FLAGS_SAVE "${CMAKE_C_FLAGS}")
        set(_PSCAL_VENDORED_SDL_CXX_FLAGS_SAVE "${CMAKE_CXX_FLAGS}")
        set(_PSCAL_VENDORED_SDL_OBJC_FLAGS_SAVE "${CMAKE_OBJC_FLAGS}")
        set(_PSCAL_VENDORED_SDL_OBJCXX_FLAGS_SAVE "${CMAKE_OBJCXX_FLAGS}")
        set(_PSCAL_VENDORED_SDL_WARN_SILENCE
            "-Wno-deprecated-declarations -Wno-macro-redefined -Wno-unused-but-set-variable -DGLES_SILENCE_DEPRECATION")
        set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} ${_PSCAL_VENDORED_SDL_WARN_SILENCE}")
        set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} ${_PSCAL_VENDORED_SDL_WARN_SILENCE}")
        set(CMAKE_OBJC_FLAGS "${CMAKE_OBJC_FLAGS} ${_PSCAL_VENDORED_SDL_WARN_SILENCE}")
        set(CMAKE_OBJCXX_FLAGS "${CMAKE_OBJCXX_FLAGS} ${_PSCAL_VENDORED_SDL_WARN_SILENCE}")

        _pscal_add_vendored_component("SDL2" "${_PSCAL_VENDORED_SDL2_SRC}")
        _pscal_add_vendored_component("SDL2_image" "${_PSCAL_VENDORED_SDL2_IMAGE_SRC}")
        _pscal_add_vendored_component("SDL2_mixer" "${_PSCAL_VENDORED_SDL2_MIXER_SRC}")
        _pscal_add_vendored_component("SDL2_ttf" "${_PSCAL_VENDORED_SDL2_TTF_SRC}")

        set(CMAKE_C_FLAGS "${_PSCAL_VENDORED_SDL_C_FLAGS_SAVE}")
        set(CMAKE_CXX_FLAGS "${_PSCAL_VENDORED_SDL_CXX_FLAGS_SAVE}")
        set(CMAKE_OBJC_FLAGS "${_PSCAL_VENDORED_SDL_OBJC_FLAGS_SAVE}")
        set(CMAKE_OBJCXX_FLAGS "${_PSCAL_VENDORED_SDL_OBJCXX_FLAGS_SAVE}")

        function(_pscal_select_target out_target static_target fallback_target)
            if(TARGET ${static_target})
                set(${out_target} ${static_target} PARENT_SCOPE)
            elseif(TARGET ${fallback_target})
                set(${out_target} ${fallback_target} PARENT_SCOPE)
            else()
                message(FATAL_ERROR "Expected target ${fallback_target} (or ${static_target}) was not defined while configuring vendored SDL2.")
            endif()
        endfunction()

        _pscal_select_target(_PSCAL_VENDORED_SDL2_TARGET "SDL2::SDL2-static" "SDL2::SDL2")
        _pscal_select_target(_PSCAL_VENDORED_SDL2_IMAGE_TARGET "SDL2_image::SDL2_image-static" "SDL2_image::SDL2_image")
        _pscal_select_target(_PSCAL_VENDORED_SDL2_MIXER_TARGET "SDL2_mixer::SDL2_mixer-static" "SDL2_mixer::SDL2_mixer")
        _pscal_select_target(_PSCAL_VENDORED_SDL2_TTF_TARGET "SDL2_ttf::SDL2_ttf-static" "SDL2_ttf::SDL2_ttf")

        set(PSCAL_SDL_CORE_LINK_LIBS ${_PSCAL_VENDORED_SDL2_TARGET})
        set(PSCAL_SDL_INCLUDE_DIRS "${_PSCAL_VENDORED_SDL2_SRC}/include")

        set(PC_SDL_IMAGE_INCLUDE_DIRS "${_PSCAL_VENDORED_SDL2_IMAGE_SRC}/include")
        set(PC_SDL_IMAGE_LIBRARIES ${_PSCAL_VENDORED_SDL2_IMAGE_TARGET})
        set(PC_SDL_IMAGE_LIBRARY_DIRS "")
        set(PC_SDL_IMAGE_LDFLAGS_OTHER "")

        set(PC_SDL_MIXER_INCLUDE_DIRS "${_PSCAL_VENDORED_SDL2_MIXER_SRC}/include")
        set(PC_SDL_MIXER_LIBRARIES ${_PSCAL_VENDORED_SDL2_MIXER_TARGET})
        set(PC_SDL_MIXER_LIBRARY_DIRS "")
        set(PC_SDL_MIXER_LDFLAGS_OTHER "")

        set(PC_SDL_TTF_INCLUDE_DIRS "${_PSCAL_VENDORED_SDL2_TTF_SRC}")
        set(PC_SDL_TTF_LIBRARIES ${_PSCAL_VENDORED_SDL2_TTF_TARGET})
        set(PC_SDL_TTF_LIBRARY_DIRS "")
        set(PC_SDL_TTF_LDFLAGS_OTHER "")

        if(PSCAL_REAL_IOS)
            list(APPEND PSCAL_SDL_PLATFORM_LIBS "-framework ImageIO" "-framework MobileCoreServices")
        else()
            list(APPEND PSCAL_SDL_PLATFORM_LIBS "-framework ImageIO" "-framework CoreServices")
        endif()
    else()
        find_package(PkgConfig REQUIRED)
        set(_PSCAL_SDL_CANDIDATES "2")
        if(PSCAL_USE_SDL3)
            set(_PSCAL_SDL_CANDIDATES "3;2")
        endif()

        foreach(_PSCAL_SDL_MAJOR IN LISTS _PSCAL_SDL_CANDIDATES)
            set(_PSCAL_SDL_FOUND FALSE)
            set(_PSCAL_SDL_PROVIDER "")

            if(_PSCAL_SDL_MAJOR EQUAL 3)
                find_package(SDL3 QUIET CONFIG)
                if(TARGET SDL3::SDL3)
                    set(_PSCAL_SDL_FOUND TRUE)
                    set(_PSCAL_SDL_PROVIDER "CMake package")
                    set(PSCAL_SDL_CORE_LINK_LIBS SDL3::SDL3)
                    if(DEFINED SDL3_INCLUDE_DIRS)
                        set(PSCAL_SDL_INCLUDE_DIRS ${SDL3_INCLUDE_DIRS})
                    endif()
                endif()
                if(NOT _PSCAL_SDL_FOUND)
                    pkg_check_modules(PC_SDL_CORE QUIET sdl3)
                    if(PC_SDL_CORE_FOUND)
                        set(_PSCAL_SDL_FOUND TRUE)
                        set(_PSCAL_SDL_PROVIDER "pkg-config")
                        set(PSCAL_SDL_INCLUDE_DIRS ${PC_SDL_CORE_INCLUDE_DIRS})
                        set(PSCAL_SDL_CORE_LINK_LIBS ${PC_SDL_CORE_LIBRARIES})
                    endif()
                endif()
                if(_PSCAL_SDL_FOUND)
                    pkg_check_modules(PC_SDL_IMAGE QUIET SDL3_image)
                    pkg_check_modules(PC_SDL_MIXER QUIET SDL3_mixer)
                    pkg_check_modules(PC_SDL_TTF QUIET SDL3_ttf)
                    if(NOT (PC_SDL_IMAGE_FOUND AND PC_SDL_MIXER_FOUND AND PC_SDL_TTF_FOUND))
                        set(_PSCAL_SDL_FOUND FALSE)
                    endif()
                endif()
            else()
                find_package(SDL2 QUIET)
                if(SDL2_FOUND)
                    set(_PSCAL_SDL_FOUND TRUE)
                    set(_PSCAL_SDL_PROVIDER "CMake package")
                    if(TARGET SDL2::SDL2)
                        set(PSCAL_SDL_CORE_LINK_LIBS SDL2::SDL2)
                    endif()
                    if(DEFINED SDL2_INCLUDE_DIRS)
                        set(PSCAL_SDL_INCLUDE_DIRS ${SDL2_INCLUDE_DIRS})
                    endif()
                endif()
                if(NOT _PSCAL_SDL_FOUND)
                    pkg_check_modules(PC_SDL_CORE QUIET sdl2)
                    if(PC_SDL_CORE_FOUND)
                        set(_PSCAL_SDL_FOUND TRUE)
                        set(_PSCAL_SDL_PROVIDER "pkg-config")
                        set(PSCAL_SDL_INCLUDE_DIRS ${PC_SDL_CORE_INCLUDE_DIRS})
                        set(PSCAL_SDL_CORE_LINK_LIBS ${PC_SDL_CORE_LIBRARIES})
                    endif()
                endif()
                if(_PSCAL_SDL_FOUND)
                    # QUIET, not REQUIRED: SDL2 core can be installed without its
                    # satellites, and a hard failure here aborts configure instead of
                    # falling through to the "disable SDL" path below. This mirrors the
                    # SDL3 branch above. See issue #1335.
                    pkg_check_modules(PC_SDL_IMAGE QUIET SDL2_image)
                    pkg_check_modules(PC_SDL_MIXER QUIET SDL2_mixer)
                    pkg_check_modules(PC_SDL_TTF QUIET SDL2_ttf)
                    if(NOT (PC_SDL_IMAGE_FOUND AND PC_SDL_MIXER_FOUND AND PC_SDL_TTF_FOUND))
                        set(_PSCAL_SDL_MISSING_SATELLITES "")
                        if(NOT PC_SDL_IMAGE_FOUND)
                            list(APPEND _PSCAL_SDL_MISSING_SATELLITES SDL2_image)
                        endif()
                        if(NOT PC_SDL_MIXER_FOUND)
                            list(APPEND _PSCAL_SDL_MISSING_SATELLITES SDL2_mixer)
                        endif()
                        if(NOT PC_SDL_TTF_FOUND)
                            list(APPEND _PSCAL_SDL_MISSING_SATELLITES SDL2_ttf)
                        endif()
                        set(_PSCAL_SDL_FOUND FALSE)
                    endif()
                endif()
            endif()

            if(_PSCAL_SDL_FOUND)
                set(_PSCAL_SDL_SELECTED_MAJOR ${_PSCAL_SDL_MAJOR})
                break()
            elseif(_PSCAL_SDL_MAJOR EQUAL 3)
                message(WARNING "SDL3 development headers not found; falling back to SDL2.")
            endif()
        endforeach()
    endif()

    if(NOT _PSCAL_SDL_SELECTED_MAJOR)
        if(release)
            message(FATAL_ERROR "-Drelease requires SDL development files so SDL-dependent builtins can be enabled.")
        else()
            if(_PSCAL_SDL_MISSING_SATELLITES)
                string(REPLACE ";" " " _PSCAL_SDL_MISSING_PRETTY "${_PSCAL_SDL_MISSING_SATELLITES}")
                message(WARNING
                    "SDL core was found, but these companion libraries are missing: "
                    "${_PSCAL_SDL_MISSING_PRETTY}. Disabling SDL support.\n"
                    "  macOS:  brew install sdl2_image sdl2_mixer sdl2_ttf\n"
                    "  Debian: sudo apt install libsdl2-image-dev libsdl2-mixer-dev libsdl2-ttf-dev\n"
                    "Re-run with -DSDL=OFF to silence this warning.")
            else()
                message(WARNING "SDL development files not found; disabling SDL support. Re-run with -DSDL=OFF to silence this warning.")
            endif()
            set(SDL OFF)
            set(SDL OFF CACHE BOOL "Enable SDL-based graphics and audio" FORCE)
        endif()
    else()
        add_compile_definitions(SDL)
        if(_PSCAL_SDL_SELECTED_MAJOR EQUAL 3)
            add_compile_definitions(PSCALI_SDL3)
        endif()
        message(STATUS "SDL${_PSCAL_SDL_SELECTED_MAJOR} detected via ${_PSCAL_SDL_PROVIDER}")
        if(PSCAL_SDL_INCLUDE_DIRS)
            message(STATUS "SDL Include Dirs: ${PSCAL_SDL_INCLUDE_DIRS}")
        endif()

        if(UNIX AND NOT APPLE)
            find_package(X11)
            if(X11_FOUND)
                if(TARGET X11::X11)
                    list(APPEND PSCAL_SDL_PLATFORM_LIBS X11::X11)
                else()
                    list(APPEND PSCAL_SDL_PLATFORM_LIBS ${X11_LIBRARIES})
                endif()
                message(STATUS "Found X11 for SDL backend: ${PSCAL_SDL_PLATFORM_LIBS}")
            endif()
        endif()
        if(APPLE)
            list(APPEND PSCAL_SDL_PLATFORM_LIBS
                "-framework Metal"
                "-framework QuartzCore"
                "-framework Foundation")
        endif()

        if(NOT PSCAL_PLATFORM_IOS OR PSCAL_MAC_APP)
            find_package(OpenGL REQUIRED)
            if(TARGET OpenGL::GL)
                set(PSCAL_OPENGL_TARGET OpenGL::GL)
            elseif(TARGET OpenGL::OpenGL)
                set(PSCAL_OPENGL_TARGET OpenGL::OpenGL)
            elseif(OPENGL_LIBRARIES)
                set(PSCAL_OPENGL_TARGET ${OPENGL_LIBRARIES})
            endif()
        else()
            set(PSCAL_OPENGL_TARGET "")
        endif()

        if(PSCAL_SDL_INCLUDE_DIRS)
            include_directories(BEFORE ${PSCAL_SDL_INCLUDE_DIRS})
        endif()
        if(PC_SDL_IMAGE_INCLUDE_DIRS)
            include_directories(BEFORE ${PC_SDL_IMAGE_INCLUDE_DIRS})
        endif()
        if(PC_SDL_MIXER_INCLUDE_DIRS)
            include_directories(BEFORE ${PC_SDL_MIXER_INCLUDE_DIRS})
        endif()
        if(PC_SDL_TTF_INCLUDE_DIRS)
            include_directories(BEFORE ${PC_SDL_TTF_INCLUDE_DIRS})
        endif()

        # Provide backward-compatible variable names used elsewhere in the build.
    endif()
endif()

# ---- iOS SDK cache cleanup (Zlib) ----
if(PSCAL_REAL_IOS)
    if(DEFINED ZLIB_INCLUDE_DIR AND NOT EXISTS "${ZLIB_INCLUDE_DIR}/zlib.h")
        unset(ZLIB_INCLUDE_DIR CACHE)
    endif()
    if(DEFINED ZLIB_LIBRARY AND NOT EXISTS "${ZLIB_LIBRARY}")
        unset(ZLIB_LIBRARY CACHE)
    endif()
    if(DEFINED ZLIB_LIBRARY_RELEASE AND NOT EXISTS "${ZLIB_LIBRARY_RELEASE}")
        unset(ZLIB_LIBRARY_RELEASE CACHE)
    endif()
    if(DEFINED ZLIB_LIBRARY_DEBUG AND NOT EXISTS "${ZLIB_LIBRARY_DEBUG}")
        unset(ZLIB_LIBRARY_DEBUG CACHE)
    endif()

    set(_PSCAL_ZLIB_SYSROOT "${CMAKE_OSX_SYSROOT}")
    if(_PSCAL_ZLIB_SYSROOT STREQUAL "iphoneos" OR _PSCAL_ZLIB_SYSROOT STREQUAL "iphonesimulator")
        execute_process(
            COMMAND xcrun --sdk ${_PSCAL_ZLIB_SYSROOT} --show-sdk-path
            OUTPUT_VARIABLE _PSCAL_ZLIB_SYSROOT
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
        )
    endif()
    if(_PSCAL_ZLIB_SYSROOT AND EXISTS "${_PSCAL_ZLIB_SYSROOT}/usr/include/zlib.h")
        if(NOT ZLIB_INCLUDE_DIR)
            set(ZLIB_INCLUDE_DIR "${_PSCAL_ZLIB_SYSROOT}/usr/include" CACHE PATH "Zlib include directory")
        endif()
    endif()
    if(_PSCAL_ZLIB_SYSROOT AND EXISTS "${_PSCAL_ZLIB_SYSROOT}/usr/lib/libz.tbd")
        if(NOT ZLIB_LIBRARY_RELEASE)
            set(ZLIB_LIBRARY_RELEASE "${_PSCAL_ZLIB_SYSROOT}/usr/lib/libz.tbd" CACHE FILEPATH "Zlib release library")
        endif()
        if(NOT ZLIB_LIBRARY_DEBUG)
            set(ZLIB_LIBRARY_DEBUG "${_PSCAL_ZLIB_SYSROOT}/usr/lib/libz.tbd" CACHE FILEPATH "Zlib debug library")
        endif()
        if(NOT ZLIB_LIBRARY)
            set(ZLIB_LIBRARY "${_PSCAL_ZLIB_SYSROOT}/usr/lib/libz.tbd" CACHE FILEPATH "Zlib library")
        endif()
    endif()
    unset(_PSCAL_ZLIB_SYSROOT)
endif()

# --- Zlib (system) ---
find_package(ZLIB QUIET)
if(NOT ZLIB_FOUND)
    message(FATAL_ERROR "zlib is required but was not found. "
        "Install the development package (e.g. 'sudo apt install zlib1g-dev' on Debian/Ubuntu "
        "or 'sudo dnf install zlib-devel' on Fedora/RHEL) and re-run cmake.")
endif()

# --- CURL (system vs bundled) ---
# Option A: build against a bundled libcurl (default on iOS where the SDK does not provide one).
# Option B: rely on the system SDK via FindCURL (with optional Homebrew hints on macOS).
set(_PSCAL_DEFAULT_BUNDLED_CURL OFF)
if(PSCAL_APP_BUILD)
    set(_PSCAL_DEFAULT_BUNDLED_CURL ON)
endif()
option(PSCAL_USE_BUNDLED_CURL "Build libcurl from third-party/curl-8.24.0" ${_PSCAL_DEFAULT_BUNDLED_CURL})

if(PSCAL_USE_BUNDLED_CURL)
    message(STATUS "CURL: building bundled libcurl from third-party/curl-8.24.0")
    # Build a static-only libcurl without the command line tool, docs, or tests.
    set(BUILD_SHARED_LIBS OFF CACHE BOOL "Build shared libraries" FORCE)
    set(BUILD_STATIC_LIBS ON CACHE BOOL "Build static libraries" FORCE)
    set(BUILD_CURL_EXE OFF CACHE BOOL "Build curl executable" FORCE)
    set(BUILD_TESTING OFF CACHE BOOL "Build libcurl tests" FORCE)
    set(BUILD_LIBCURL_DOCS OFF CACHE BOOL "Build libcurl documentation" FORCE)
    set(BUILD_EXAMPLES OFF CACHE BOOL "Build libcurl examples" FORCE)
    set(CURL_DISABLE_LDAP ON CACHE BOOL "Disable LDAP support in libcurl" FORCE)
    set(CURL_DISABLE_LDAPS ON CACHE BOOL "Disable LDAPS support in libcurl" FORCE)
    set(CURL_DISABLE_TELNET ON CACHE BOOL "Disable TELNET support in libcurl" FORCE)
    set(CURL_DISABLE_TFTP ON CACHE BOOL "Disable TFTP support in libcurl" FORCE)
    set(CURL_DISABLE_SMTP ON CACHE BOOL "Disable SMTP support in libcurl" FORCE)
    set(CURL_USE_LIBPSL OFF CACHE BOOL "Disable libpsl dependency for bundled libcurl" FORCE)
    if(PSCAL_APP_BUILD)
        # Prefer OpenSSL with Apple SecTrust so we can rely on the system
        # certificate store instead of shipping our own CA bundle.
        set(CURL_USE_OPENSSL ON CACHE BOOL "Use OpenSSL for bundled libcurl" FORCE)
        set(USE_APPLE_SECTRUST ON CACHE BOOL "Enable Apple SecTrust validation on Apple platforms" FORCE)
        set(CURL_BROTLI OFF CACHE BOOL "Disable brotli to avoid extra dependencies on iOS" FORCE)
        set(CURL_ZSTD OFF CACHE BOOL "Disable zstd to avoid extra dependencies on iOS" FORCE)
        set(USE_NGHTTP2 OFF CACHE BOOL "Disable nghttp2 on iOS builds" FORCE)
        set(USE_LIBIDN2 OFF CACHE BOOL "Never link the build host's libidn2 into an app" FORCE)
        # curl 8.23 dropped HTTP_ONLY; switch off what it used to (SMB is gone upstream).
        foreach(_pscal_curl_proto DICT FILE FTP GOPHER IMAP IPFS LDAP LDAPS MQTT POP3 RTSP SMTP TELNET TFTP)
            set(CURL_DISABLE_${_pscal_curl_proto} ON CACHE BOOL "Limit libcurl to HTTP/HTTPS on iOS builds" FORCE)
        endforeach()
        set(CURL_USE_LIBSSH2 OFF CACHE BOOL "No libssh2 in bundled libcurl" FORCE)
        # No wakeup pipe in curl: the threaded resolver is polled instead, as upstream supports.
        # The pipe first hung because fcntl() on it bypassed the vproc shim (fixed in pscal-core
        # 269c521). With it back, curl_easy_cleanup once waited for good on the thread pool's lock
        # with no worker left holding it (smoke net_http_head, `curl -sI URL | head -1`,
        # 2026-12-15). A worker writes the wakeup byte while it holds that lock (thrdpool.c's
        # fn_return), and the vproc shim can deliver a signal pending on the task, such as that
        # SIGPIPE, at the write, so the likely cause is a worker ended there. Without the pipe the
        # worker makes no such call while it holds the lock. (Since then a kill no longer ends a
        # worker at all: PSCAL_VPROC_LIBRARY below.)
        set(CURL_DISABLE_SOCKETPAIR ON CACHE BOOL "No wakeup pipe in bundled libcurl on iOS" FORCE)
        # curl's check_symbol_exists() finds pipe2 when cross-compiling for iOS, but the
        # iOS SDK headers never declare it, so lib/socketpair.c fails to compile with
        # "call to undeclared function 'pipe2'". Same class of cross-compile false
        # positive the OpenSSH config.h rewrite above handles. Force it off.
        set(HAVE_PIPE2 OFF CACHE BOOL "iOS SDK does not declare pipe2" FORCE)
    else()
        set(CURL_USE_OPENSSL ON CACHE BOOL "Use OpenSSL for bundled libcurl" FORCE)
    endif()
    if(PSCAL_APP_BUILD)
        if(NOT DEFINED PSCAL_OPENSSL_INSTALL_DIR)
            message(FATAL_ERROR "Bundled libcurl on iOS requires PSCAL_OPENSSL_INSTALL_DIR (ensure PSCAL_PLATFORM_IOS OpenSSL logic runs first).")
        endif()
        set(_PSCAL_CURL_OPENSSL_ROOT "${PSCAL_OPENSSL_INSTALL_DIR}")
        set(OPENSSL_ROOT_DIR "${_PSCAL_CURL_OPENSSL_ROOT}" CACHE PATH "OpenSSL root used by bundled libcurl" FORCE)
        set(OPENSSL_INCLUDE_DIR "${_PSCAL_CURL_OPENSSL_ROOT}/include" CACHE PATH "OpenSSL include dir for bundled libcurl" FORCE)
        set(OPENSSL_CRYPTO_LIBRARY "${_PSCAL_CURL_OPENSSL_ROOT}/lib/libcrypto.a" CACHE FILEPATH "OpenSSL libcrypto for bundled libcurl" FORCE)
        set(OPENSSL_SSL_LIBRARY "${_PSCAL_CURL_OPENSSL_ROOT}/lib/libssl.a" CACHE FILEPATH "OpenSSL libssl for bundled libcurl" FORCE)
        set(OpenSSL_DIR "${_PSCAL_CURL_OPENSSL_ROOT}/lib/cmake/OpenSSL" CACHE PATH "OpenSSL config path for bundled libcurl" FORCE)
        set(OPENSSL_USE_STATIC_LIBS TRUE CACHE BOOL "Link bundled libcurl against static OpenSSL" FORCE)
        # OpenSSL is built at build time, so at configure time FindOpenSSL has no
        # opensslv.h to read and curl (8.24+) refuses an unknown version. Tell it.
        file(STRINGS "${PSCAL_OPENSSL_SOURCE_DIR}/VERSION.dat" _pscal_openssl_vdat REGEX "^(MAJOR|MINOR|PATCH)=")
        string(REGEX REPLACE "MAJOR=([0-9]+);MINOR=([0-9]+);PATCH=([0-9]+)" "\\1.\\2.\\3" OPENSSL_VERSION "${_pscal_openssl_vdat}")
        set(CURL_USE_SECTRANSPORT OFF CACHE BOOL "Disable SecureTransport when using bundled libcurl" FORCE)
        set(CURL_USE_SCHANNEL OFF CACHE BOOL "Disable Schannel when using bundled libcurl" FORCE)
        set(CURL_USE_MBEDTLS OFF CACHE BOOL "Disable mbedTLS when using bundled libcurl" FORCE)
        set(CURL_USE_WOLFSSL OFF CACHE BOOL "Disable wolfSSL when using bundled libcurl" FORCE)
        set(CURL_USE_GNUTLS OFF CACHE BOOL "Disable GnuTLS when using bundled libcurl" FORCE)
        set(CURL_USE_RUSTLS OFF CACHE BOOL "Disable Rustls when using bundled libcurl" FORCE)
    endif()
    add_subdirectory(third-party/curl-8.24.0 EXCLUDE_FROM_ALL)
    if(TARGET libcurl_static)
        set(_PSCAL_LIBCURL_TARGET libcurl_static)
    elseif(TARGET libcurl)
        set(_PSCAL_LIBCURL_TARGET libcurl)
    else()
        set(_PSCAL_LIBCURL_TARGET "")
    endif()
    if(_PSCAL_LIBCURL_TARGET STREQUAL "")
        message(FATAL_ERROR "Bundled libcurl target not found after configuring third-party/curl-8.24.0.")
    endif()
    if(PSCAL_APP_BUILD AND TARGET pscal_openssl)
        add_dependencies(${_PSCAL_LIBCURL_TARGET} pscal_openssl)
    endif()
    if(PSCAL_APP_BUILD)
        # curl waits for its resolver threads and shares their lock: a kill of the task that asked
        # must not end one half way (vprocPthreadCreateLibrary).
        target_compile_definitions(${_PSCAL_LIBCURL_TARGET} PRIVATE PSCAL_VPROC_LIBRARY=1)
    endif()
    if(APPLE)
        # curl 8.24 zeroes secrets with memset_s when configure finds it, but under
        # this project's strict -std=c11 Apple's string.h declares it only on request.
        target_compile_definitions(${_PSCAL_LIBCURL_TARGET} PRIVATE __STDC_WANT_LIB_EXT1__=1)
    endif()
    if(NOT TARGET CURL::libcurl)
        add_library(CURL::libcurl ALIAS ${_PSCAL_LIBCURL_TARGET})
    endif()
    get_target_property(_PSCAL_CURL_INTERFACE_DIRS ${_PSCAL_LIBCURL_TARGET} INTERFACE_INCLUDE_DIRECTORIES)
    if(_PSCAL_CURL_INTERFACE_DIRS)
        set(CURL_INCLUDE_DIRS ${_PSCAL_CURL_INTERFACE_DIRS})
    endif()
    if(NOT CURL_INCLUDE_DIRS)
        set(CURL_INCLUDE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}/third-party/curl-8.24.0/include")
    endif()
    set(CURL_INCLUDE_DIRS "${CURL_INCLUDE_DIRS}" CACHE STRING "libcurl include directories" FORCE)
    set(CURL_LIBRARIES CURL::libcurl)
    set(CURL_FOUND ON CACHE BOOL "Bundled libcurl configured" FORCE)
else()
    option(PSCAL_USE_BREW_CURL "Prefer Homebrew-provided curl over the macOS SDK one" OFF)
    if(APPLE AND PSCAL_USE_BREW_CURL)
        # Hint FindCURL using Homebrew prefix and pkg-config
        execute_process(
            COMMAND brew --prefix curl
            OUTPUT_VARIABLE _BREW_CURL_PREFIX
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
        )
        if(_BREW_CURL_PREFIX AND EXISTS "${_BREW_CURL_PREFIX}")
            list(PREPEND CMAKE_PREFIX_PATH "${_BREW_CURL_PREFIX}")
            # Propagate pkg-config hint for libcurl.pc
            if(DEFINED ENV{PKG_CONFIG_PATH})
                set(ENV{PKG_CONFIG_PATH} "${_BREW_CURL_PREFIX}/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
            else()
                set(ENV{PKG_CONFIG_PATH} "${_BREW_CURL_PREFIX}/lib/pkgconfig")
            endif()
            message(STATUS "Hinting CURL with Homebrew prefix: ${_BREW_CURL_PREFIX}")
        else()
            message(WARNING "PSCAL_USE_BREW_CURL=ON but Homebrew curl not found; falling back to system CURL.")
        endif()
    endif()

    set(_PSCAL_REQUIRE_CURL ON)
    if(PSCAL_PLATFORM_IOS)
        set(_PSCAL_REQUIRE_CURL OFF)
    endif()

    find_package(CURL QUIET)
    if(NOT CURL_FOUND)
        if(_PSCAL_REQUIRE_CURL)
            message(WARNING "libcurl is required for this configuration. Install libcurl dev headers or set PSCAL_USE_BUNDLED_CURL=ON. Proceeding without curl (network builtins disabled).")
        else()
            message(WARNING "libcurl not found; network builtins will be disabled for this build.")
        endif()
    else()
        if(TARGET CURL::libcurl)
            message(STATUS "CURL: using imported target CURL::libcurl")
        else()
            message(STATUS "CURL Include Dirs: ${CURL_INCLUDE_DIRS}")
            message(STATUS "CURL Libraries Variable: ${CURL_LIBRARIES}")
        endif()
    endif()
endif()

set(PSCAL_HAS_LIBCURL ${CURL_FOUND})
if(PSCAL_HAS_LIBCURL)
    add_compile_definitions(PSCAL_HAS_LIBCURL)
endif()
if(NOT PSCAL_HAS_LIBCURL AND ENABLE_EXT_BUILTIN_OPENAI)
    message(WARNING "Disabling OpenAI extended builtins: libcurl not available.")
    set(ENABLE_EXT_BUILTIN_OPENAI OFF CACHE BOOL "Enable extended OpenAI builtins" FORCE)
endif()

if(ENABLE_EXT_BUILTIN_OPENAI)
    add_compile_definitions(ENABLE_EXT_BUILTIN_OPENAI)
endif()

set(PSCAL_HAS_LIBGIT2 OFF)
set(PSCAL_LIBGIT2_TARGET "")
set(_PSCAL_DEFAULT_BUNDLED_LIBGIT2 OFF)
if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third-party/libgit2/CMakeLists.txt")
    set(_PSCAL_DEFAULT_BUNDLED_LIBGIT2 ON)
endif()
option(PSCAL_USE_BUNDLED_LIBGIT2 "Build libgit2 from third-party/libgit2" ${_PSCAL_DEFAULT_BUNDLED_LIBGIT2})
if(PSCAL_USE_BUNDLED_LIBGIT2)
    if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/third-party/libgit2/CMakeLists.txt")
        message(FATAL_ERROR "PSCAL_USE_BUNDLED_LIBGIT2=ON but third-party/libgit2 is missing.")
    endif()
    message(STATUS "libgit2: building bundled libgit2 from third-party/libgit2")
    # Keep the bundled build lean and deterministic across iOS/host/chroot.
    set(BUILD_SHARED_LIBS OFF CACHE BOOL "Build shared libraries" FORCE)
    set(BUILD_TESTS OFF CACHE BOOL "Build tests" FORCE)
    set(BUILD_BENCHMARKS OFF CACHE BOOL "Build benchmarks" FORCE)
    set(BUILD_CLI OFF CACHE BOOL "Build libgit2 CLI" FORCE)
    set(BUILD_EXAMPLES OFF CACHE BOOL "Build examples" FORCE)
    set(BUILD_FUZZERS OFF CACHE BOOL "Build fuzzers" FORCE)
    set(USE_THREADS ON CACHE STRING "libgit2 threading backend" FORCE)
    set(USE_SSH OFF CACHE STRING "libgit2 SSH backend" FORCE)
    # HTTPS must be enabled so `git clone https://...` works in PSCAL.
    # Use provider auto-selection (OpenSSL/SecureTransport/etc depending on platform/toolchain).
    set(USE_HTTPS ON CACHE STRING "libgit2 HTTPS backend" FORCE)
    if(PSCAL_PLATFORM_IOS)
        set(USE_SHA1 builtin CACHE STRING "libgit2 SHA1 backend" FORCE)
        set(USE_SHA256 builtin CACHE STRING "libgit2 SHA256 backend" FORCE)
    else()
        set(USE_SHA1 OpenSSL CACHE STRING "libgit2 SHA1 backend" FORCE)
        set(USE_SHA256 OpenSSL CACHE STRING "libgit2 SHA256 backend" FORCE)
    endif()
    set(USE_HTTP_PARSER builtin CACHE STRING "libgit2 HTTP parser backend" FORCE)
    set(USE_AUTH_NTLM OFF CACHE STRING "libgit2 NTLM auth backend" FORCE)
    set(USE_AUTH_NEGOTIATE OFF CACHE STRING "libgit2 Negotiate auth backend" FORCE)
    set(USE_REGEX builtin CACHE STRING "libgit2 regex backend" FORCE)
    # The system zlib, as everything else links: libgit2's bundled copy is built with
    # NO_GZIP and, being static, also answered libcurl's inflate calls, so gzip
    # responses failed (curl exit 61; 27 from curl 8.24 on).
    set(USE_COMPRESSION zlib CACHE STRING "libgit2 compression backend" FORCE)
    set(USE_I18N OFF CACHE STRING "libgit2 i18n backend" FORCE)
    set(ENABLE_WERROR OFF CACHE BOOL "Enable -Werror in libgit2" FORCE)
    # libgit2's own sources include short header names (eg: "util.h", "errors.h").
    # Keep PSCAL's global include dirs/defines from leaking into libgit2 or it may
    # resolve the wrong headers and fail to compile.
    get_directory_property(_pscal_saved_compile_definitions COMPILE_DEFINITIONS)
    get_directory_property(_pscal_saved_include_directories INCLUDE_DIRECTORIES)
    get_directory_property(_pscal_saved_compile_options COMPILE_OPTIONS)
    if(_pscal_saved_compile_definitions STREQUAL "NOTFOUND")
        set(_pscal_saved_compile_definitions "")
    endif()
    if(_pscal_saved_include_directories STREQUAL "NOTFOUND")
        set(_pscal_saved_include_directories "")
    endif()
    if(_pscal_saved_compile_options STREQUAL "NOTFOUND")
        set(_pscal_saved_compile_options "")
    endif()
    set_property(DIRECTORY PROPERTY COMPILE_DEFINITIONS "")
    set_property(DIRECTORY PROPERTY INCLUDE_DIRECTORIES "")
    set_property(DIRECTORY PROPERTY COMPILE_OPTIONS "")
    # libgit2 is kept unmodified, under its linking exception, so what it needs from
    # this build is done from out here. It rewrites its generated git2.h on every
    # configure, and every source in the library includes that, so a reconfigure would
    # rebuild all of it. Put the old file back, with its old time, if nothing changed.
    set(_pscal_git2_header "${CMAKE_CURRENT_BINARY_DIR}/third-party/libgit2/include/git2.h")
    if(EXISTS "${_pscal_git2_header}")
        file(RENAME "${_pscal_git2_header}" "${_pscal_git2_header}.keep")
    endif()
    add_subdirectory(third-party/libgit2 EXCLUDE_FROM_ALL)
    if(EXISTS "${_pscal_git2_header}.keep")
        file(SHA256 "${_pscal_git2_header}" _pscal_git2_header_new)
        file(SHA256 "${_pscal_git2_header}.keep" _pscal_git2_header_old)
        if(_pscal_git2_header_new STREQUAL _pscal_git2_header_old)
            file(RENAME "${_pscal_git2_header}.keep" "${_pscal_git2_header}")
        else()
            file(REMOVE "${_pscal_git2_header}.keep")
        endif()
    endif()
    unset(_pscal_git2_header)
    # On hosts libgit2's SHA code comes from OpenSSL, but it only adds OpenSSL's headers
    # and libraries when it also picks OpenSSL for HTTPS, and macOS picks SecureTransport.
    if(NOT PSCAL_PLATFORM_IOS)
        target_include_directories(util SYSTEM PRIVATE ${OPENSSL_INCLUDE_DIR})
        target_include_directories(libgit2 SYSTEM PRIVATE ${OPENSSL_INCLUDE_DIR})
        target_link_libraries(libgit2package PRIVATE ${OPENSSL_LIBRARIES})
    endif()
    set_property(DIRECTORY PROPERTY COMPILE_DEFINITIONS "${_pscal_saved_compile_definitions}")
    set_property(DIRECTORY PROPERTY INCLUDE_DIRECTORIES "${_pscal_saved_include_directories}")
    set_property(DIRECTORY PROPERTY COMPILE_OPTIONS "${_pscal_saved_compile_options}")
    unset(_pscal_saved_compile_definitions)
    unset(_pscal_saved_include_directories)
    unset(_pscal_saved_compile_options)
    if(PSCAL_PLATFORM_IOS)
        foreach(_pscal_git_target util libgit2)
            if(TARGET ${_pscal_git_target})
                target_compile_options(${_pscal_git_target} PRIVATE
                    -include ${CMAKE_SOURCE_DIR}/src/ios/libgit2_task_mask.h)
            endif()
        endforeach()
    endif()
    if(TARGET libgit2package)
        set(PSCAL_HAS_LIBGIT2 ON)
        set(PSCAL_LIBGIT2_TARGET libgit2package)
    else()
        message(FATAL_ERROR "Bundled libgit2 target 'libgit2package' not found after configuration.")
    endif()
endif()
if(PSCAL_HAS_LIBGIT2)
    add_compile_definitions(PSCAL_HAS_LIBGIT2)
endif()

if(PSCAL_PLATFORM_IOS)
    foreach(_pscal_ext_opt
            ENABLE_EXT_BUILTIN_MATH
            ENABLE_EXT_BUILTIN_STRINGS
            ENABLE_EXT_BUILTIN_SYSTEM
            ENABLE_EXT_BUILTIN_USER
            ENABLE_EXT_BUILTIN_YYJSON
            ENABLE_EXT_BUILTIN_SQLITE
            ENABLE_EXT_BUILTIN_3D
            ENABLE_EXT_BUILTIN_GRAPHICS
            ENABLE_EXT_BUILTIN_OPENAI)
        if(NOT ${_pscal_ext_opt})
            message(FATAL_ERROR "iOS builds require ${_pscal_ext_opt}=ON so all extended builtins remain available.")
        endif()
    endforeach()
endif()

find_package(Threads REQUIRED)

if(PSCAL_HAS_LIBCURL)
    set(PSCAL_NETWORK_IMPL_SOURCE components/pscal-core/src/backend_ast/builtin_network_api.c)
else()
    set(PSCAL_NETWORK_IMPL_SOURCE components/pscal-core/src/backend_ast/builtin_network_api_stub.c)
endif()

# ---- Source Files ----
set(PSCAL_CORE_SOURCES
    components/pscal-core/src/core/globals.c
    components/pscal-core/src/core/type_registry.c
    components/pscal-core/src/core/types.c components/pscal-core/src/core/utils.c components/pscal-core/src/core/list.c components/pscal-core/src/core/preproc.c components/pscal-core/src/core/version.c
    components/pscal-core/src/core/obj_header.c
    components/pscal-core/src/ast/ast.c components/pscal-core/src/ast/closure_registry.c
    components/pscal-core/src/symbol/symbol.c
    components/pscal-core/src/lexer/lexer.c
    components/pscal-core/src/backend_ast/builtin.c
    ${PSCAL_NETWORK_IMPL_SOURCE}
    components/pscal-core/src/backend_ast/shell_runtime_stub.c
    components/pscal-core/src/backend_ast/thread_wrappers.c
    components/pscal-core/src/compiler/bytecode.c components/pscal-core/src/compiler/bytecode_verify.c components/pscal-core/src/compiler/bytecode_link.c components/pscal-core/src/compiler/explore.c components/pscal-core/src/compiler/compiler.c
    components/pscal-core/src/core/cache.c
    components/pscal-core/src/core/bundle.c
    components/pscal-core/src/common/runtime_params.c
    components/pscal-core/src/common/runtime_tty.c
    components/pscal-core/src/common/runtime_clipboard.c
    components/pscal-core/src/common/env_snapshot.c
    components/pscal-core/src/common/pscal_hosts.c
    components/pscal-core/src/common/path_truncate.c
    components/pscal-core/src/common/net_snapshot.c
    components/pscal-core/src/common/path_virtualization.c
    components/pscal-core/src/common/pscal_terminal_host.c
    components/pscal-core/src/common/frontend_kind.c
    components/pscal-core/src/common/runtime_paths.c
    components/pscal-core/src/common/pascal_state.c
    components/pscal-core/src/common/stack_guard.c
    components/pscal-core/src/core/diagmap.c
    components/pscal-core/src/vm/vm.c components/pscal-core/src/vm/step.c
    components/pscal-core/src/vm/vm_fx_policy.c
    components/pscal-core/src/backend_ast/pscal_ext_api.c
    components/pscal-core/lib/noise/noise.c
    components/pscal-core/src/runtime/terrain/terrain_generator.c
    components/pscal-core/src/runtime/shaders/shader_common.c
    components/pscal-core/src/runtime/shaders/terrain/terrain_shader.c
    components/pscal-core/src/runtime/shaders/sky/sky_dome.c
    components/pscal-core/src/runtime/shaders/sky/cloud_layer.c
)

set(SMALLCLUE_SOURCES
    src/smallclue/src/core.c
    src/smallclue/src/shadow_ios.c
    src/smallclue/src/git_app.c
    src/smallclue/src/integration.c
    src/smallclue/src/dvtm_app.c
    src/smallclue/src/micro_app.c
    src/smallclue/src/micro_main_stub.c
    src/smallclue/src/nextvi_app.c
    src/smallclue/src/openssh_app.c
    src/smallclue/src/openrsync_app.c
    src/smallclue/src/vproc_test_app.c
    src/smallclue/src/awk_app.c
    src/smallclue/src/awk_interp.c
    src/smallclue/src/awk_lexer.c
    src/smallclue/src/awk_parser.c
    src/smallclue/src/awk_value.c
    src/smallclue/src/base64_app.c
    src/smallclue/src/checksum_app.c
    src/smallclue/src/chown_app.c
    src/smallclue/src/chroot_app.c
    src/smallclue/src/cmp_app.c
    src/smallclue/src/comm_app.c
    src/smallclue/src/dd_app.c
    src/smallclue/src/diff_app.c
    src/smallclue/src/expr_app.c
    src/smallclue/src/fmt_app.c
    src/smallclue/src/fold_app.c
    src/smallclue/src/gzip_app.c
    src/smallclue/src/nl_app.c
    src/smallclue/src/nohup_app.c
    src/smallclue/src/od_app.c
    src/smallclue/src/paste_app.c
    src/smallclue/src/patch_app.c
    src/smallclue/src/printf_app.c
    src/smallclue/src/readlink_app.c
    src/smallclue/src/rev_app.c
    src/smallclue/src/seq_app.c
    src/smallclue/src/split_app.c
    src/smallclue/src/tac_app.c
    src/smallclue/src/tar_app.c
    src/smallclue/src/spawn.c
    src/smallclue/src/sed_app.c
    src/smallclue/src/stty_app.c
    src/smallclue/src/ln_app.c
    src/smallclue/src/gnu_util.c
    src/smallclue/src/du_app.c
    src/smallclue/src/cat_app.c
    src/smallclue/src/rmdir_app.c
    src/smallclue/src/sum_app.c
    src/smallclue/src/column_app.c
    src/smallclue/src/expand_app.c
    src/smallclue/src/hexdump_app.c
    src/smallclue/src/join_app.c
    src/smallclue/src/number_apps.c
    src/smallclue/src/shuf_app.c
    src/smallclue/src/strings_app.c
    src/smallclue/src/temp_apps.c
    src/smallclue/src/tsort_app.c
    src/smallclue/src/xxd_app.c
    src/smallclue/src/env_app.c
    src/smallclue/src/stat_app.c
    src/smallclue/src/touch_app.c
    src/smallclue/src/tr_app.c
    src/smallclue/src/uniq_app.c
    src/smallclue/src/ls_app.c
    src/smallclue/src/chmod_app.c
    src/smallclue/src/date_app.c
    src/smallclue/src/cp_app.c
    src/smallclue/src/grep_app.c
    src/smallclue/src/find_app.c
    src/smallclue/src/xargs_app.c
    src/smallclue/src/sort_app.c
    src/smallclue/src/tail_app.c
    src/smallclue/src/head_app.c
    src/smallclue/src/rm_app.c
    src/smallclue/src/init_app.c
    src/smallclue/src/utmp_rec.c
    src/smallclue/src/ps_app.c
    src/smallclue/src/who_app.c
    src/smallclue/src/tput_app.c
    src/smallclue/src/free_app.c
    src/smallclue/src/ip_app.c
    src/smallclue/src/ifconfig_app.c
    src/smallclue/src/login_apps.c
    src/smallclue/src/mount_app.c
)

if(PSCAL_PLATFORM_IOS OR APPLE)
    list(APPEND PSCAL_CORE_SOURCES ${SMALLCLUE_SOURCES})
endif()
if(PSCAL_PLATFORM_IOS)
    # The applets are plain POSIX programs; app_hooks.h says what differs on iOS.
    set(SMALLCLUE_APPLET_SOURCES ${SMALLCLUE_SOURCES})
    list(FILTER SMALLCLUE_APPLET_SOURCES EXCLUDE REGEX "/(core|integration|micro_main_stub|spawn)\\.c$")
    set_property(SOURCE ${SMALLCLUE_APPLET_SOURCES} APPEND PROPERTY COMPILE_OPTIONS
        -include ${CMAKE_SOURCE_DIR}/src/smallclue/src/app_hooks.h)
endif()

set(PSCAL_OPENSSH_ROOT third-party/openssh-10.7p2)
# smallclue's bridge header includes this tree's hooks by this name, so it names no version.
set_property(SOURCE src/smallclue/src/openssh_app.c APPEND PROPERTY COMPILE_DEFINITIONS
    "PSCAL_OPENSSH_HOOKS_HEADER=\"${CMAKE_SOURCE_DIR}/${PSCAL_OPENSSH_ROOT}/pscal_runtime_hooks.h\"")
set(PSCAL_OPENSSH_COMMON_SOURCES
        ${PSCAL_OPENSSH_ROOT}/pscal_ios_shim.c
        ${PSCAL_OPENSSH_ROOT}/addr.c
        ${PSCAL_OPENSSH_ROOT}/addrmatch.c
        ${PSCAL_OPENSSH_ROOT}/atomicio.c
        ${PSCAL_OPENSSH_ROOT}/authfd.c
        ${PSCAL_OPENSSH_ROOT}/authfile.c
        ${PSCAL_OPENSSH_ROOT}/bitmap.c
        ${PSCAL_OPENSSH_ROOT}/canohost.c
        ${PSCAL_OPENSSH_ROOT}/channels.c
        ${PSCAL_OPENSSH_ROOT}/chacha.c
        ${PSCAL_OPENSSH_ROOT}/cipher.c
        ${PSCAL_OPENSSH_ROOT}/cipher-aes.c
        ${PSCAL_OPENSSH_ROOT}/cipher-aesctr.c
        ${PSCAL_OPENSSH_ROOT}/cipher-chachapoly.c
        ${PSCAL_OPENSSH_ROOT}/cipher-chachapoly-libcrypto.c
        ${PSCAL_OPENSSH_ROOT}/compat.c
        ${PSCAL_OPENSSH_ROOT}/digest-libc.c
        ${PSCAL_OPENSSH_ROOT}/digest-openssl.c
        ${PSCAL_OPENSSH_ROOT}/dispatch.c
        ${PSCAL_OPENSSH_ROOT}/dns.c
        ${PSCAL_OPENSSH_ROOT}/dh.c
        ${PSCAL_OPENSSH_ROOT}/ed25519.c
        ${PSCAL_OPENSSH_ROOT}/ed25519-openssl.c
        ${PSCAL_OPENSSH_ROOT}/entropy.c
        ${PSCAL_OPENSSH_ROOT}/fatal.c
        ${PSCAL_OPENSSH_ROOT}/hmac.c
        ${PSCAL_OPENSSH_ROOT}/kex.c
        ${PSCAL_OPENSSH_ROOT}/kex-names.c
        ${PSCAL_OPENSSH_ROOT}/kexc25519.c
        ${PSCAL_OPENSSH_ROOT}/kexdh.c
        ${PSCAL_OPENSSH_ROOT}/kexecdh.c
        ${PSCAL_OPENSSH_ROOT}/kexgen.c
        ${PSCAL_OPENSSH_ROOT}/kexgex.c
        ${PSCAL_OPENSSH_ROOT}/kexgexc.c
        ${PSCAL_OPENSSH_ROOT}/kexgexs.c
        ${PSCAL_OPENSSH_ROOT}/kexmlkem768ecdh.c
        ${PSCAL_OPENSSH_ROOT}/kexmlkem768x25519.c
        ${PSCAL_OPENSSH_ROOT}/kexsntrup761x25519.c
        ${PSCAL_OPENSSH_ROOT}/krl.c
        ${PSCAL_OPENSSH_ROOT}/libcrux-mlkem-mldsa.c
        ${PSCAL_OPENSSH_ROOT}/log.c
        ${PSCAL_OPENSSH_ROOT}/mac.c
        ${PSCAL_OPENSSH_ROOT}/match.c
        ${PSCAL_OPENSSH_ROOT}/misc.c
        ${PSCAL_OPENSSH_ROOT}/misc-agent.c
        ${PSCAL_OPENSSH_ROOT}/moduli.c
        ${PSCAL_OPENSSH_ROOT}/hostfile.c
        ${PSCAL_OPENSSH_ROOT}/monitor_fdpass.c
        ${PSCAL_OPENSSH_ROOT}/msg.c
        ${PSCAL_OPENSSH_ROOT}/nchan.c
        ${PSCAL_OPENSSH_ROOT}/packet.c
        ${PSCAL_OPENSSH_ROOT}/platform-misc.c
        ${PSCAL_OPENSSH_ROOT}/platform-pledge.c
        ${PSCAL_OPENSSH_ROOT}/platform-tracing.c
        ${PSCAL_OPENSSH_ROOT}/poly1305.c
        ${PSCAL_OPENSSH_ROOT}/progressmeter.c
        ${PSCAL_OPENSSH_ROOT}/readpass.c
        ${PSCAL_OPENSSH_ROOT}/rijndael.c
        ${PSCAL_OPENSSH_ROOT}/sftp-realpath.c
        ${PSCAL_OPENSSH_ROOT}/smult_curve25519_ref.c
        ${PSCAL_OPENSSH_ROOT}/sntrup761.c
        ${PSCAL_OPENSSH_ROOT}/ssh_api.c
        ${PSCAL_OPENSSH_ROOT}/ssh-ed25519.c
        ${PSCAL_OPENSSH_ROOT}/ssh-ecdsa.c
        ${PSCAL_OPENSSH_ROOT}/ssh-mldsa-eddsa.c
        ${PSCAL_OPENSSH_ROOT}/ssh-mldsa-ecdsa.c
        ${PSCAL_OPENSSH_ROOT}/ssh-sk.c
        ${PSCAL_OPENSSH_ROOT}/ssh-rsa.c
        ${PSCAL_OPENSSH_ROOT}/sshbuf.c
        ${PSCAL_OPENSSH_ROOT}/sshbuf-getput-basic.c
        ${PSCAL_OPENSSH_ROOT}/sshbuf-getput-crypto.c
        ${PSCAL_OPENSSH_ROOT}/sshbuf-io.c
        ${PSCAL_OPENSSH_ROOT}/sshbuf-misc.c
        ${PSCAL_OPENSSH_ROOT}/ssherr.c
        ${PSCAL_OPENSSH_ROOT}/ssherr-libcrypto.c
        ${PSCAL_OPENSSH_ROOT}/sshkey.c
        ${PSCAL_OPENSSH_ROOT}/sshsig.c
        ${PSCAL_OPENSSH_ROOT}/ssh-pkcs11-client.c
        ${PSCAL_OPENSSH_ROOT}/ssh-sk-client.c
        ${PSCAL_OPENSSH_ROOT}/ttymodes.c
        ${PSCAL_OPENSSH_ROOT}/umac.c
        ${PSCAL_OPENSSH_ROOT}/umac128.c
        ${PSCAL_OPENSSH_ROOT}/utf8.c
        ${PSCAL_OPENSSH_ROOT}/xmalloc.c
        ${PSCAL_OPENSSH_ROOT}/pscal_runtime_hooks.c
    )
    set(PSCAL_OPENSSH_CLIENT_SOURCES
        ${PSCAL_OPENSSH_ROOT}/clientloop.c
        ${PSCAL_OPENSSH_ROOT}/mux.c
        ${PSCAL_OPENSSH_ROOT}/readconf.c
        ${PSCAL_OPENSSH_ROOT}/ssh.c
        ${PSCAL_OPENSSH_ROOT}/sshconnect.c
        ${PSCAL_OPENSSH_ROOT}/sshconnect2.c
        ${PSCAL_OPENSSH_ROOT}/sshtty.c
    )
    set(PSCAL_OPENSSH_SCP_SOURCES ${PSCAL_OPENSSH_ROOT}/scp.c)
    set(PSCAL_OPENSSH_SFTP_SOURCES
        ${PSCAL_OPENSSH_ROOT}/sftp.c
        ${PSCAL_OPENSSH_ROOT}/sftp-client.c
        ${PSCAL_OPENSSH_ROOT}/sftp-common.c
        ${PSCAL_OPENSSH_ROOT}/sftp-glob.c
        ${PSCAL_OPENSSH_ROOT}/sftp-usergroup.c
    )
    set(PSCAL_OPENSSH_OPENBSD_COMPAT_SOURCES
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/arc4random.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/arc4random_uniform.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/base64.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/basename.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bcrypt_pbkdf.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bindresvport.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/blowfish.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/daemon.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/dirname.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/explicit_bzero.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/fmt_scaled.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/fnmatch.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/freezero.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/getcwd.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/getgrouplist.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/getopt_long.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/glob.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/inet_aton.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/inet_ntoa.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/inet_ntop.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/md5.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/memmem.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/mktemp.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/pwcache.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/readpassphrase.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/reallocarray.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/recallocarray.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/rresvport.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/setenv.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/setproctitle.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/sha1.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/sha2.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/sigact.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strcasestr.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strlcat.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strlcpy.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strmode.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strndup.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strnlen.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strptime.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strsep.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strtoll.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strtonum.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strtoul.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/strtoull.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/timingsafe_bcmp.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/vis.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-asprintf.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-closefrom.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-cygwin_util.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-err.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-flock.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-getentropy.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-getline.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-getpagesize.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-getpeereid.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-malloc.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-misc.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-nextstep.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-openpty.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-poll.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-pselect.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-setres_id.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-signal.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-snprintf.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-statvfs.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-timegm.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/bsd-waitpid.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/fake-rfc2553.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/kludge-fd_set.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/libressl-api-compat.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/openssl-compat.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-aix.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-irix.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-linux.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-net.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-prngd.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-solaris.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/port-uw.c
        ${PSCAL_OPENSSH_ROOT}/openbsd-compat/xcrypt.c
    )
    if(PSCAL_PLATFORM_IOS)
        list(APPEND PSCAL_OPENSSH_OPENBSD_COMPAT_SOURCES
            ${PSCAL_OPENSSH_ROOT}/pscal_getrrset_stub.c)
    else()
        list(APPEND PSCAL_OPENSSH_OPENBSD_COMPAT_SOURCES
            ${PSCAL_OPENSSH_ROOT}/openbsd-compat/getrrsetbyname.c)
    endif()

set(PSCAL_OPENSSH_SOURCES
    ${PSCAL_OPENSSH_COMMON_SOURCES}
    ${PSCAL_OPENSSH_CLIENT_SOURCES}
    ${PSCAL_OPENSSH_SCP_SOURCES}
    ${PSCAL_OPENSSH_SFTP_SOURCES}
    ${PSCAL_OPENSSH_ROOT}/ssh-keygen.c
    ${PSCAL_OPENSSH_OPENBSD_COMPAT_SOURCES}
)

if(PSCAL_PLATFORM_IOS OR APPLE)
    list(APPEND PSCAL_CORE_SOURCES ${PSCAL_OPENSSH_SOURCES})
endif()
set(_pscal_openssh_include_dirs
    "${CMAKE_BINARY_DIR}/generated/openssh"
    "${PSCAL_OPENSSH_COMPAT_INCLUDE_DIR}"
    "${CMAKE_SOURCE_DIR}/third-party/openssh-10.7p2"
    "${CMAKE_SOURCE_DIR}/third-party/openssh-10.7p2/openbsd-compat")
if(PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR)
    list(APPEND _pscal_openssh_include_dirs "${PSCAL_OPENSSH_RPC_TYPES_INCLUDE_DIR}")
endif()
set_property(SOURCE ${PSCAL_OPENSSH_SOURCES}
    APPEND PROPERTY INCLUDE_DIRECTORIES
    ${_pscal_openssh_include_dirs})
set_property(SOURCE ${PSCAL_OPENSSH_SOURCES}
    APPEND PROPERTY COMPILE_OPTIONS
    -Wno-deprecated-declarations
    -Wno-pointer-sign
    -Wno-unused-variable
    -Wno-unused-function
    -Wno-string-compare
    -U_FORTIFY_SOURCE
    -D_FORTIFY_SOURCE=0)
if(PSCAL_PLATFORM_IOS)
    set_property(SOURCE ${PSCAL_OPENSSH_SOURCES}
        APPEND PROPERTY COMPILE_DEFINITIONS HAVE_CONFIG_H;PSCAL_TARGET_IOS;__progname=pscal_progname;VPROC_SHIM_DISABLED=1;VPROC_SHIM_HARD_DISABLED=1)
else()
    set_property(SOURCE ${PSCAL_OPENSSH_SOURCES}
        APPEND PROPERTY COMPILE_DEFINITIONS HAVE_CONFIG_H)
endif()
set_property(SOURCE ${PSCAL_OPENSSH_ROOT}/ssh.c
    APPEND PROPERTY COMPILE_DEFINITIONS main=pscal_openssh_ssh_main)
set_property(SOURCE ${PSCAL_OPENSSH_ROOT}/scp.c
    APPEND PROPERTY COMPILE_DEFINITIONS main=pscal_openssh_scp_main)
set_property(SOURCE ${PSCAL_OPENSSH_ROOT}/sftp.c
    APPEND PROPERTY COMPILE_DEFINITIONS main=pscal_openssh_sftp_main)
set_property(SOURCE ${PSCAL_OPENSSH_ROOT}/ssh-keygen.c
    APPEND PROPERTY COMPILE_DEFINITIONS main=pscal_openssh_ssh_keygen_main)

set(PSCAL_OPENRSYNC_ROOT third-party/openrsync)
set(PSCAL_OPENRSYNC_SOURCES
    ${PSCAL_OPENRSYNC_ROOT}/blocks.c
    ${PSCAL_OPENRSYNC_ROOT}/client.c
    ${PSCAL_OPENRSYNC_ROOT}/compats.c
    ${PSCAL_OPENRSYNC_ROOT}/copy.c
    ${PSCAL_OPENRSYNC_ROOT}/downloader.c
    ${PSCAL_OPENRSYNC_ROOT}/fargs.c
    ${PSCAL_OPENRSYNC_ROOT}/flist.c
    ${PSCAL_OPENRSYNC_ROOT}/hash.c
    ${PSCAL_OPENRSYNC_ROOT}/ids.c
    ${PSCAL_OPENRSYNC_ROOT}/io.c
    ${PSCAL_OPENRSYNC_ROOT}/log.c
    ${PSCAL_OPENRSYNC_ROOT}/main.c
    ${PSCAL_OPENRSYNC_ROOT}/md4.c
    ${PSCAL_OPENRSYNC_ROOT}/misc.c
    ${PSCAL_OPENRSYNC_ROOT}/mkpath.c
    ${PSCAL_OPENRSYNC_ROOT}/mktemp.c
    ${PSCAL_OPENRSYNC_ROOT}/receiver.c
    ${PSCAL_OPENRSYNC_ROOT}/rmatch.c
    ${PSCAL_OPENRSYNC_ROOT}/rules.c
    ${PSCAL_OPENRSYNC_ROOT}/sender.c
    ${PSCAL_OPENRSYNC_ROOT}/server.c
    ${PSCAL_OPENRSYNC_ROOT}/session.c
    ${PSCAL_OPENRSYNC_ROOT}/socket.c
    ${PSCAL_OPENRSYNC_ROOT}/symlinks.c
    ${PSCAL_OPENRSYNC_ROOT}/uploader.c
    ${PSCAL_OPENRSYNC_ROOT}/zcompress.c
)

if(PSCAL_PLATFORM_IOS OR APPLE)
    list(APPEND PSCAL_CORE_SOURCES ${PSCAL_OPENRSYNC_SOURCES})
endif()

set_property(SOURCE ${PSCAL_OPENRSYNC_SOURCES}
    APPEND PROPERTY INCLUDE_DIRECTORIES
    "${CMAKE_BINARY_DIR}/generated/openrsync"
    "${CMAKE_SOURCE_DIR}/third-party/openrsync"
    "${CMAKE_SOURCE_DIR}/third-party/openssh-10.7p2")
set_property(SOURCE ${PSCAL_OPENRSYNC_SOURCES}
    APPEND PROPERTY COMPILE_OPTIONS
    "-include${CMAKE_BINARY_DIR}/generated/openrsync/config.h"
    "-include${CMAKE_SOURCE_DIR}/src/smallclue/src/openrsync_hooks.h")
if(PSCAL_PLATFORM_IOS)
set_property(SOURCE ${PSCAL_OPENRSYNC_SOURCES}
    APPEND PROPERTY COMPILE_OPTIONS
    "-include${CMAKE_SOURCE_DIR}/src/smallclue/src/openrsync_ios_shim.h")
endif()
set_property(SOURCE ${PSCAL_OPENRSYNC_SOURCES}
    APPEND PROPERTY COMPILE_DEFINITIONS
    err=pscal_openrsync_err
    errc=pscal_openrsync_errc
    errx=pscal_openrsync_errx
    warn=pscal_openrsync_warn
    warnc=pscal_openrsync_warnc
    warnx=pscal_openrsync_warnx
    exit=pscal_openrsync_request_exit
    getprogname=pscal_openrsync_getprogname)
set_property(SOURCE ${PSCAL_OPENRSYNC_ROOT}/main.c
    APPEND PROPERTY COMPILE_DEFINITIONS main=pscal_openrsync_main)
# --- Conditionally add SDL source files ---
if(SDL)
    list(APPEND PSCAL_CORE_SOURCES
        components/pscal-core/src/backend_ast/sdl.c
        components/pscal-core/src/backend_ast/sdl3d.c
        components/pscal-core/src/backend_ast/gl.c
        components/pscal-core/src/backend_ast/audio.c
    )
    if(PSCAL_PLATFORM_IOS OR APPLE)
        list(APPEND PSCAL_CORE_SOURCES
            components/pscal-core/src/backend_ast/graphics_3d_backend_ios.c
            components/pscal-core/src/backend_ast/graphics_3d_metal_apple.m
        )
    else()
        list(APPEND PSCAL_CORE_SOURCES
            components/pscal-core/src/backend_ast/graphics_3d_backend_gl.c
        )
    endif()
endif()

set(NEXTVI_CORE_SOURCES components/pscal-core/third-party/nextvi/vi.c)
list(APPEND PSCAL_CORE_SOURCES ${NEXTVI_CORE_SOURCES})
set_property(SOURCE components/pscal-core/third-party/nextvi/vi.c APPEND PROPERTY COMPILE_DEFINITIONS "main=nextvi_main_entry")
set_property(SOURCE components/pscal-core/third-party/nextvi/vi.c APPEND PROPERTY COMPILE_OPTIONS -Wno-gnu-folding-constant)

option(SMALLCLUE_WITH_DVTM "Enable the dvtm front end as the smallclue 'dvtm' applet (host builds)." OFF)
if(PSCAL_PLATFORM_IOS)
    if(SMALLCLUE_WITH_DVTM)
        message(STATUS "PSCAL_PLATFORM_IOS=ON: forcing SMALLCLUE_WITH_DVTM=OFF")
    endif()
    set(SMALLCLUE_WITH_DVTM OFF)
endif()
set(PSCAL_DVTM_ENABLED OFF)
if(SMALLCLUE_WITH_DVTM)
    set(_pscal_dvtm_extra_include_dir "")
    if(PSCAL_PLATFORM_IOS AND PSCAL_REAL_IOS)
        set(_pscal_dvtm_curses_lib "")
        set(_pscal_ios_sdk_root "")
        if(CMAKE_OSX_SYSROOT)
            if(IS_ABSOLUTE "${CMAKE_OSX_SYSROOT}")
                set(_pscal_ios_sdk_root "${CMAKE_OSX_SYSROOT}")
            else()
                execute_process(
                    COMMAND xcrun --sdk "${CMAKE_OSX_SYSROOT}" --show-sdk-path
                    OUTPUT_VARIABLE _pscal_ios_sdk_root
                    OUTPUT_STRIP_TRAILING_WHITESPACE
                    ERROR_QUIET
                )
            endif()
        endif()
        if(NOT _pscal_ios_sdk_root)
            execute_process(
                COMMAND xcrun --sdk iphoneos --show-sdk-path
                OUTPUT_VARIABLE _pscal_ios_sdk_root
                OUTPUT_STRIP_TRAILING_WHITESPACE
                ERROR_QUIET
            )
        endif()
        if(APPLE)
            execute_process(
                COMMAND xcrun --sdk macosx --show-sdk-path
                OUTPUT_VARIABLE _pscal_macosx_sdk
                OUTPUT_STRIP_TRAILING_WHITESPACE
                ERROR_QUIET
            )
            if(_pscal_macosx_sdk AND EXISTS "${_pscal_macosx_sdk}/usr/include/curses.h")
                set(_pscal_dvtm_extra_include_dir "${_pscal_macosx_sdk}/usr/include")
            endif()
        endif()
        if(NOT _pscal_dvtm_extra_include_dir)
            message(FATAL_ERROR
                "SMALLCLUE_WITH_DVTM requires curses headers on iOS builds. "
                "Unable to locate macOS SDK curses headers via xcrun.")
        endif()
        if(_pscal_ios_sdk_root AND EXISTS "${_pscal_ios_sdk_root}/usr/lib/libcurses.tbd")
            set(_pscal_dvtm_curses_lib "${_pscal_ios_sdk_root}/usr/lib/libcurses.tbd")
        elseif(_pscal_ios_sdk_root AND EXISTS "${_pscal_ios_sdk_root}/usr/lib/libncurses.tbd")
            set(_pscal_dvtm_curses_lib "${_pscal_ios_sdk_root}/usr/lib/libncurses.tbd")
        else()
            find_library(_pscal_dvtm_curses_lib NAMES curses ncurses
                PATHS "${_pscal_ios_sdk_root}/usr/lib"
                NO_DEFAULT_PATH)
        endif()
        if(NOT _pscal_dvtm_curses_lib)
            message(FATAL_ERROR
                "SMALLCLUE_WITH_DVTM requires lib(curses|ncurses) when PSCAL_PLATFORM_IOS is enabled.")
        endif()
        set(CURSES_LIBRARIES "${_pscal_dvtm_curses_lib}")
    else()
        find_package(Curses REQUIRED)
    endif()

    set(_pscal_dvtm_config_dir "${CMAKE_BINARY_DIR}/third-party/dvtm")
    file(MAKE_DIRECTORY "${_pscal_dvtm_config_dir}")
    configure_file(
        "${CMAKE_SOURCE_DIR}/third-party/dvtm/config.def.h"
        "${_pscal_dvtm_config_dir}/config.h"
        COPYONLY
    )
    add_library(pscal_dvtm_static STATIC
        third-party/dvtm/dvtm.c
        third-party/dvtm/vt.c
    )
    set_property(SOURCE third-party/dvtm/dvtm.c APPEND PROPERTY COMPILE_DEFINITIONS "main=dvtm_main_entry")
    target_compile_features(pscal_dvtm_static PRIVATE c_std_99)
    target_compile_definitions(pscal_dvtm_static PRIVATE
        _POSIX_C_SOURCE=200809L
        _XOPEN_SOURCE=700
        _XOPEN_SOURCE_EXTENDED
        VERSION="0.16-pscal"
        exit=pscalDvtmRequestExit
    )
    if(APPLE)
        target_compile_definitions(pscal_dvtm_static PRIVATE _DARWIN_C_SOURCE)
    endif()
    target_include_directories(pscal_dvtm_static PRIVATE
        "${_pscal_dvtm_config_dir}"
        "${CMAKE_SOURCE_DIR}/third-party/dvtm"
        "${CMAKE_SOURCE_DIR}/src/smallclue/src"
    )
    target_compile_options(pscal_dvtm_static PRIVATE
        "-include${CMAKE_SOURCE_DIR}/src/smallclue/src/dvtm_runtime_hooks.h"
    )
    if(_pscal_dvtm_extra_include_dir)
        target_include_directories(pscal_dvtm_static PRIVATE "${_pscal_dvtm_extra_include_dir}")
    endif()
    if(CURSES_LIBRARIES)
        target_link_libraries(pscal_dvtm_static PRIVATE ${CURSES_LIBRARIES})
    endif()
    find_library(PSCAL_LIB_UTIL util)
    if(PSCAL_LIB_UTIL)
        target_link_libraries(pscal_dvtm_static PRIVATE ${PSCAL_LIB_UTIL})
    endif()
    set(PSCAL_DVTM_ENABLED ON)
endif()

if(PSCAL_PLATFORM_IOS)
    set(_pscal_micro_embed_stub OFF)
    if(PSCAL_FORCE_IOS AND NOT PSCAL_APP_BUILD)
        set(_pscal_micro_embed_stub ON)
    endif()

    if(_pscal_micro_embed_stub)
        add_library(pscal_micro_embed STATIC src/smallclue/src/micro_embed_stub.c)
        message(STATUS "Using stub micro embed archive for forced-iOS host build")
    else()
        set(_pscal_micro_arch "${CMAKE_OSX_ARCHITECTURES}")
        if(_pscal_micro_arch MATCHES ";")
            message(FATAL_ERROR "Micro iOS embedding currently requires a single target arch, got '${_pscal_micro_arch}'")
        endif()
        if(NOT _pscal_micro_arch)
            if(CMAKE_SYSTEM_PROCESSOR)
                set(_pscal_micro_arch "${CMAKE_SYSTEM_PROCESSOR}")
            else()
                set(_pscal_micro_arch "arm64")
            endif()
        endif()
        if(_pscal_micro_arch STREQUAL "x86_64")
            set(_pscal_micro_goarch "amd64")
        elseif(_pscal_micro_arch STREQUAL "arm64" OR _pscal_micro_arch STREQUAL "aarch64")
            set(_pscal_micro_goarch "arm64")
            set(_pscal_micro_arch "arm64")
        else()
            message(FATAL_ERROR "Unsupported micro embed architecture '${_pscal_micro_arch}'")
        endif()

        string(TOLOWER "${CMAKE_OSX_SYSROOT}" _pscal_micro_sysroot)
        if(PSCAL_MAC_APP)
            set(_pscal_micro_goos "darwin")
            set(_pscal_micro_sdk "macosx")
            set(_pscal_micro_target "${_pscal_micro_arch}-apple-macos${CMAKE_OSX_DEPLOYMENT_TARGET}")
        elseif(_pscal_micro_sysroot MATCHES "iphoneos")
            set(_pscal_micro_goos "ios")
            set(_pscal_micro_sdk "iphoneos")
            set(_pscal_micro_deployment "${CMAKE_OSX_DEPLOYMENT_TARGET}")
            if(NOT _pscal_micro_deployment)
                set(_pscal_micro_deployment "15.0")
            endif()
            set(_pscal_micro_target "${_pscal_micro_arch}-apple-ios${_pscal_micro_deployment}")
        elseif(_pscal_micro_sysroot MATCHES "iphonesimulator")
            set(_pscal_micro_goos "ios")
            set(_pscal_micro_sdk "iphonesimulator")
            set(_pscal_micro_deployment "${CMAKE_OSX_DEPLOYMENT_TARGET}")
            if(NOT _pscal_micro_deployment)
                set(_pscal_micro_deployment "15.0")
            endif()
            set(_pscal_micro_target "${_pscal_micro_arch}-apple-ios${_pscal_micro_deployment}-simulator")
        else()
            message(FATAL_ERROR "Unable to resolve iOS micro embed target from CMAKE_OSX_SYSROOT='${CMAKE_OSX_SYSROOT}'")
        endif()

        if(NOT DEFINED PSCAL_GO_BIN)
            set(PSCAL_GO_BIN "")
        endif()
        if(PSCAL_GO_BIN)
            set(_pscal_go_bin "${PSCAL_GO_BIN}")
        else()
            find_program(_pscal_go_bin NAMES go HINTS /opt/homebrew/bin /usr/local/bin)
        endif()
        if(NOT _pscal_go_bin)
            message(FATAL_ERROR "Go toolchain is required for iOS micro embedding; set PSCAL_GO_BIN to a valid go binary")
        endif()

        set(_pscal_micro_embed_lib "${CMAKE_BINARY_DIR}/libpscal_micro_embed.a")
        set(_pscal_micro_embed_hdr "${CMAKE_BINARY_DIR}/libpscal_micro_embed.h")
        # Deliberately NOT CONFIGURE_DEPENDS. That option makes CMake emit a
        # VerifyGlobs rule whose input (VerifyGlobs.cmake_force) is a phony that
        # never exists, so the rule runs on every build, rewrites
        # CMakeFiles/cmake.verify_globs, and that in turn is an input to the
        # build.ninja regeneration rule -- so *every* build re-ran CMake and
        # then rebuilt an unstable subset of objects. It made the Xcode "Ensure
        # PSCAL Static Libs" phase alternate between a ~19s exsh/SDL rebuild and
        # a ~2.5s libgit2 rebuild forever, and since Xcode buffers script-phase
        # output the first device build of a preset looked like a hang.
        #
        # third-party/micro is a pinned submodule, so the file list only moves
        # when the gitlink does, which means a reconfigure anyway. Edits to
        # existing .go files still rebuild the archive; only added or removed
        # files go unnoticed until the next configure.
        file(GLOB_RECURSE _pscal_micro_embed_go_sources
            "${CMAKE_SOURCE_DIR}/third-party/micro/cmd/*.go"
            "${CMAKE_SOURCE_DIR}/third-party/micro/internal/*.go"
        )
        add_custom_command(
            OUTPUT "${_pscal_micro_embed_lib}" "${_pscal_micro_embed_hdr}"
            COMMAND /bin/bash "${CMAKE_SOURCE_DIR}/ios/Tools/build_micro_embed_archive.sh"
                --output-lib "${_pscal_micro_embed_lib}"
                --output-header "${_pscal_micro_embed_hdr}"
                --go-bin "${_pscal_go_bin}"
                --goos "${_pscal_micro_goos}"
                --goarch "${_pscal_micro_goarch}"
                --sdk "${_pscal_micro_sdk}"
                --target "${_pscal_micro_target}"
            DEPENDS
                "${CMAKE_SOURCE_DIR}/ios/Tools/build_micro_embed_archive.sh"
                "${CMAKE_SOURCE_DIR}/ios/Tools/go_archive_redirect_libc.py"
                "${CMAKE_SOURCE_DIR}/ios/Tools/go_patches/tcell_tscreen_unix.go"
                "${CMAKE_SOURCE_DIR}/ios/Tools/go_patches/tcell_tscreen_unix_darwin.go"
                "${CMAKE_SOURCE_DIR}/third-party/micro/go.mod"
                "${CMAKE_SOURCE_DIR}/third-party/micro/go.sum"
                ${_pscal_micro_embed_go_sources}
            VERBATIM
            COMMENT "Building embedded micro archive for ${_pscal_micro_sdk}/${_pscal_micro_arch}"
        )
        add_custom_target(pscal_micro_embed_archive DEPENDS "${_pscal_micro_embed_lib}" "${_pscal_micro_embed_hdr}")
        add_library(pscal_micro_embed STATIC IMPORTED GLOBAL)
        set_target_properties(pscal_micro_embed PROPERTIES IMPORTED_LOCATION "${_pscal_micro_embed_lib}")
        add_dependencies(pscal_micro_embed pscal_micro_embed_archive)
    endif()
endif()

if(PSCAL_PLATFORM_IOS)
    list(APPEND PSCAL_CORE_SOURCES
        src/ios/progname_stub.c
        src/ios/runtime_session_stub.c
    )
endif()

# The OpenSSH integration on real iOS requires interposing getaddrinfo so the
# container-scoped hosts file is honored. Forced-iOS host parity builds should
# not override the system resolver, so only the apps do.
if(PSCAL_APP_BUILD)
    list(APPEND PSCAL_CORE_SOURCES
        src/ios/hosts_override.c)
    # When using the custom resolver/interposer, suppress the portable wrapper
    # definitions in pscal_hosts.c to avoid duplicate symbols.
    set_property(SOURCE components/pscal-core/src/common/pscal_hosts.c APPEND PROPERTY COMPILE_DEFINITIONS PSCAL_HOSTS_CUSTOM_IMPL)
endif()

# ---- Extended builtins ----
# Allow selectively enabling categories of extended builtins.
add_subdirectory(components/pscal-core/src/ext_builtins)
list(APPEND PSCAL_CORE_SOURCES ${PSCAL_EXT_BUILTIN_SOURCES})
list(APPEND PSCAL_CORE_SOURCES components/pscal-core/src/third_party/yyjson/yyjson.c)
if(PSCAL_PLATFORM_IOS)
    list(APPEND PSCAL_CORE_SOURCES
        components/pscal-core/src/common/frontend_symbol_wrappers.c
        components/pscal-core/src/runtime/vproc/vproc.c
        components/pscal-core/src/runtime/vproc/vproc_tree.c
        components/pscal-core/src/runtime/vproc/tty/pscal_compat.c
        components/pscal-core/src/runtime/vproc/tty/pscal_fd.c
        components/pscal-core/src/runtime/vproc/tty/pscal_tty.c
        components/pscal-core/src/runtime/vproc/tty/pscal_pty.c
        components/pscal-core/src/runtime/vproc/tty/pscal_tty_host.c
    )
endif()

# Pascal front-end sources, consumed from the pascal submodule.
set(PASCAL_SRC components/pascal/src/Pascal)
set(PASCAL_FRONTEND_SOURCES
    ${PASCAL_SRC}/main.c
    ${PASCAL_SRC}/parser.c
    ${PASCAL_SRC}/semantic.c
    ${PASCAL_SRC}/opt.c
)

# ---- Toolchain feature detection ----
# Detect whether AddressSanitizer is usable before wiring it into dascal
set(PSCAL_CAN_ENABLE_ASAN OFF)
if(BUILD_DASCAL)
    if(PSCAL_PLATFORM_IOS)
        message(STATUS "AddressSanitizer disabled for iOS builds (runtime is unavailable on device/simulator targets).")
    else()
        include(CheckCSourceCompiles)
        set(_PSCAL_SAVED_REQUIRED_FLAGS "${CMAKE_REQUIRED_FLAGS}")
        if(_PSCAL_SAVED_REQUIRED_FLAGS)
            set(CMAKE_REQUIRED_FLAGS "${_PSCAL_SAVED_REQUIRED_FLAGS} -fsanitize=address")
        else()
            set(CMAKE_REQUIRED_FLAGS "-fsanitize=address")
        endif()
        check_c_source_compiles("#include <stdio.h>\nint main(void){return 0;}\n" PSCAL_HAS_ADDRESS_SANITIZER)
        set(CMAKE_REQUIRED_FLAGS "${_PSCAL_SAVED_REQUIRED_FLAGS}")
        if(PSCAL_HAS_ADDRESS_SANITIZER)
            set(PSCAL_CAN_ENABLE_ASAN ON)
        else()
            message(WARNING "AddressSanitizer (-fsanitize=address) is not available; building dascal without it.")
        endif()
    endif()
endif()


# ---- Executable Targets Function ----
function(pscal_apply_common_compilation_settings target_name)
    if(SDL)
        target_include_directories(${target_name} PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )
        target_compile_definitions(${target_name} PRIVATE SDL)
    endif()
    if(PSCAL_HAS_LIBCURL AND CURL_INCLUDE_DIRS)
        target_include_directories(${target_name} PRIVATE ${CURL_INCLUDE_DIRS})
    endif()
    if(CMAKE_C_COMPILER_ID STREQUAL "AppleClang")
        target_compile_options(${target_name} PRIVATE -Wno-nullability-completeness)
    endif()
endfunction()

add_library(pscal_core_static STATIC ${PSCAL_CORE_SOURCES})
pscal_apply_common_compilation_settings(pscal_core_static)
# Translated programs (--native, pscal-core/src/vm/vm_native.h): the
# generated C includes the VM's headers, so it is compiled with the include
# directories and definitions vm.c had. Desktop only.
if(NOT PSCAL_PLATFORM_IOS)
    set(PSCAL_NATIVE_CFLAGS_FILE "${CMAKE_BINARY_DIR}/generated/pscal_native_cflags.txt")
    set(_pscal_native_inc "$<TARGET_PROPERTY:pscal_core_static,INCLUDE_DIRECTORIES>")
    set(_pscal_native_def "$<TARGET_PROPERTY:pscal_core_static,COMPILE_DEFINITIONS>")
    file(GENERATE OUTPUT "${PSCAL_NATIVE_CFLAGS_FILE}"
         CONTENT "$<$<BOOL:${_pscal_native_inc}>:'-I$<JOIN:${_pscal_native_inc},' '-I>'> $<$<BOOL:${_pscal_native_def}>:'-D$<JOIN:${_pscal_native_def},' '-D>'>\n")
    target_compile_definitions(pscal_core_static PRIVATE PSCAL_NATIVE_CFLAGS_FILE="${PSCAL_NATIVE_CFLAGS_FILE}")
    # An installed copy keeps working without the build tree: its headers and
    # flags go to <prefix>/lib/pscal-native.
    install(CODE "set(PSCAL_NATIVE_CFLAGS_FILE \"${PSCAL_NATIVE_CFLAGS_FILE}\")
set(PSCAL_NATIVE_SRC_DIR \"${CMAKE_SOURCE_DIR}\")
set(PSCAL_NATIVE_BIN_DIR \"${CMAKE_BINARY_DIR}\")
include(\"${CMAKE_SOURCE_DIR}/cmake/PscalNativeInstall.cmake\")")
endif()
if(PSCAL_HAS_LIBCURL AND CURL_INCLUDE_DIRS)
    target_include_directories(pscal_core_static PRIVATE ${CURL_INCLUDE_DIRS})
endif()
if(PSCAL_HAS_LIBGIT2)
    target_include_directories(pscal_core_static PRIVATE
        "${CMAKE_SOURCE_DIR}/third-party/libgit2/include")
endif()
if(PSCAL_HAS_LIBCURL)
    if(TARGET CURL::libcurl)
        target_link_libraries(pscal_core_static PUBLIC CURL::libcurl)
    elseif(CURL_LIBRARIES)
        target_link_libraries(pscal_core_static PUBLIC ${CURL_LIBRARIES})
    endif()
endif()
if(PSCAL_HAS_LIBGIT2 AND PSCAL_LIBGIT2_TARGET)
    target_link_libraries(pscal_core_static PUBLIC ${PSCAL_LIBGIT2_TARGET})
endif()
target_compile_definitions(pscal_core_static PRIVATE PSCAL_NO_CLI_ENTRYPOINTS)
if(APPLE)
    # smallclue weakly references hooks that only iSH-AOK defines: `version`
    # calls copyBuildVersion(), and `init` calls smallclueHostWasRestored().
    # ELF linkers leave an absent weak symbol NULL; ld64 rejects it unless
    # told it may stay undefined.
    target_link_options(pscal_core_static INTERFACE
        "LINKER:-U,_copyBuildVersion"
        "LINKER:-U,_smallclueHostWasRestored")
endif()
if(PSCAL_VM_CODE_PROTECT)
    target_compile_definitions(pscal_core_static PRIVATE PSCAL_VM_CODE_PROTECT)
    message(STATUS "pscal-core: VM CODE-section mprotect ENABLED")
endif()
if(NOT PSCAL_ENABLE_EXT_PLUGINS)
    target_compile_definitions(pscal_core_static PRIVATE PSCAL_EXT_PLUGINS_DISABLED)
    message(STATUS "pscal-core: dlopen plugin loading DISABLED at build time")
endif()
if(NOT PSCAL_PLATFORM_IOS OR PSCAL_USE_HOST_OPENSSL)
    if(OPENSSL_INCLUDE_DIR)
        target_include_directories(pscal_core_static PRIVATE ${OPENSSL_INCLUDE_DIR})
    endif()
endif()
target_link_libraries(pscal_core_static PUBLIC
    ${PSCAL_OPENSSL_SSL_TARGET}
    ${PSCAL_OPENSSL_CRYPTO_TARGET}
    z resolv
    m
    Threads::Threads)
if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
    target_link_libraries(pscal_core_static PUBLIC ${PSCAL_SQLITE_LIBS})
endif()

if(PSCAL_PLATFORM_IOS AND NOT PSCAL_USE_HOST_OPENSSL)
    add_dependencies(pscal_core_static pscal_openssl)
    target_include_directories(pscal_core_static PUBLIC
        "${PSCAL_OPENSSL_INSTALL_DIR}/include")
endif()
if(PSCAL_PLATFORM_IOS)
    set(_pscal_core_embed_archives
        "$<TARGET_FILE:pscal_core_static>"
        "$<TARGET_FILE:pscal_micro_embed>"
    )
    if(PSCAL_DVTM_ENABLED)
        list(APPEND _pscal_core_embed_archives
            "$<TARGET_FILE:pscal_dvtm_static>"
        )
    endif()
    if(PSCAL_HAS_LIBGIT2 AND PSCAL_LIBGIT2_TARGET)
        list(APPEND _pscal_core_embed_archives
            "$<TARGET_FILE:${PSCAL_LIBGIT2_TARGET}>"
        )
    endif()
    if(PSCAL_APP_BUILD)
        target_compile_definitions(pscal_core_static PRIVATE __progname=pscal_progname __progname_full=pscal_progname_full)
        list(APPEND _pscal_core_embed_archives
            "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libssl.a"
            "${PSCAL_OPENSSL_INSTALL_DIR}/lib/libcrypto.a"
        )
        if(PSCAL_HAS_LIBCURL)
            if(TARGET CURL::libcurl)
                list(APPEND _pscal_core_embed_archives "$<TARGET_FILE:CURL::libcurl>")
            elseif(CURL_LIBRARIES)
                list(APPEND _pscal_core_embed_archives ${CURL_LIBRARIES})
            endif()
        endif()
    endif()
    add_custom_command(TARGET pscal_core_static POST_BUILD
        COMMAND /usr/bin/libtool -static
            -o "$<TARGET_FILE:pscal_core_static>.merged"
            ${_pscal_core_embed_archives}
        COMMAND ${CMAKE_COMMAND} -E copy
            "$<TARGET_FILE:pscal_core_static>.merged"
            "$<TARGET_FILE:pscal_core_static>"
        COMMAND ${CMAKE_COMMAND} -E remove
            "$<TARGET_FILE:pscal_core_static>.merged"
        COMMENT "Embedding required static archives into libpscal_core_static.a for iOS")
endif()
target_include_directories(pscal_core_static BEFORE PRIVATE
    components/pscal-core/third-party/nextvi
)
if(PSCAL_DVTM_ENABLED)
    add_dependencies(pscal_core_static pscal_dvtm_static)
    target_include_directories(pscal_core_static BEFORE PRIVATE
        third-party/dvtm
        "${_pscal_dvtm_config_dir}"
    )
    target_compile_definitions(pscal_core_static PUBLIC SMALLCLUE_WITH_DVTM)
    target_link_libraries(pscal_core_static PUBLIC pscal_dvtm_static)
    if(CURSES_LIBRARIES)
        target_link_libraries(pscal_core_static PUBLIC ${CURSES_LIBRARIES})
    endif()
    if(PSCAL_LIB_UTIL)
        target_link_libraries(pscal_core_static PUBLIC ${PSCAL_LIB_UTIL})
    endif()
endif()
if(PSCAL_PLATFORM_IOS)
    target_link_libraries(pscal_core_static PUBLIC pscal_common_frontend_shim)
    # pscal_micro_embed is merged into libpscal_core_static.a via libtool above.
    # Keep linkage private to avoid duplicate symbols when exsh links both.
    target_link_libraries(pscal_core_static PRIVATE pscal_micro_embed)
    target_link_libraries(pscal_core_static PUBLIC "-framework CoreFoundation" "-framework Security")
endif()


function(add_pscal_executable target_name)
    set(exec_sources ${ARGN})
    add_executable(${target_name} ${exec_sources})
    pscal_apply_common_compilation_settings(${target_name})
    # A translated program's library calls back into the binary (--native).
    if(NOT PSCAL_PLATFORM_IOS)
        set_target_properties(${target_name} PROPERTIES ENABLE_EXPORTS ON)
    endif()

    if(SDL)
        # Add library search paths from pkg-config
        target_link_directories(${target_name} PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )
    endif()

    # Construct the list of libraries and flags to link
    set(TARGET_LINK_LIBS "")
    list(APPEND TARGET_LINK_LIBS pscal_core_static)

    if(SDL)
        # Core SDL
        list(APPEND TARGET_LINK_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})

        # SDL Extensions - using the library names from pkg-config
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_IMAGE_LIBRARIES})
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_MIXER_LIBRARIES})
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_TTF_LIBRARIES})

        # Add other linker flags from pkg-config (these might include rpath, etc.)
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_IMAGE_LDFLAGS_OTHER})
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_MIXER_LDFLAGS_OTHER})
        list(APPEND TARGET_LINK_LIBS ${PC_SDL_TTF_LDFLAGS_OTHER})
        if(PSCAL_OPENGL_TARGET)
            list(APPEND TARGET_LINK_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND TARGET_LINK_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND TARGET_LINK_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
    endif()

    # CURL
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            list(APPEND TARGET_LINK_LIBS CURL::libcurl)
        else()
            list(APPEND TARGET_LINK_LIBS ${CURL_LIBRARIES})
        endif()
    endif()

    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        list(APPEND TARGET_LINK_LIBS ${PSCAL_SQLITE_LIBS})
    endif()

    list(APPEND TARGET_LINK_LIBS m) # Math library
    list(APPEND TARGET_LINK_LIBS Threads::Threads)

    # Specific options for dascal (ASan)
    if(${target_name} STREQUAL "dascal" AND PSCAL_CAN_ENABLE_ASAN)
        list(APPEND TARGET_LINK_LIBS "-fsanitize=address")
    endif()

    # Optional: Remove duplicate library names from the list before linking
    if(TARGET_LINK_LIBS)
        list(REMOVE_DUPLICATES TARGET_LINK_LIBS)
    endif()

    message(STATUS "Linking ${target_name} with: ${TARGET_LINK_LIBS}")
    target_link_libraries(${target_name} PRIVATE ${TARGET_LINK_LIBS})

    if(SDL)
        target_compile_definitions(${target_name} PRIVATE SDL)
    endif()

    # Specific compile definitions and options
    if(${target_name} STREQUAL "pascal")
        target_compile_options(${target_name} PRIVATE -O3)
        if(RELEASE_BUILD)
            target_compile_definitions(${target_name} PRIVATE RELEASE)
        else()
            target_compile_definitions(${target_name} PRIVATE DEBUGNOT)
        endif()
    elseif(${target_name} STREQUAL "dascal")
        target_compile_definitions(${target_name} PRIVATE DEBUG)
        if(PSCAL_CAN_ENABLE_ASAN)
            target_compile_options(${target_name} PRIVATE -fsanitize=address -g)
        else()
            target_compile_options(${target_name} PRIVATE -g)
        endif()
    elseif(${target_name} STREQUAL "hscal")
        target_compile_definitions(${target_name} PRIVATE DEBUG SUPPRESS_EXIT)
        target_compile_options(${target_name} PRIVATE -g)
    endif()
endfunction()

function(pscal_add_static_library target_name)
    set(options)
    set(oneValueArgs FRONTEND KIND)
    set(multiValueArgs SOURCES)
    cmake_parse_arguments(PSLIB "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
    if(NOT PSLIB_SOURCES)
        message(FATAL_ERROR "pscal_add_static_library(${target_name}) requires SOURCES")
    endif()

    add_library(${target_name} STATIC ${PSLIB_SOURCES})
    pscal_apply_common_compilation_settings(${target_name})
    target_compile_definitions(${target_name} PRIVATE PSCAL_NO_CLI_ENTRYPOINTS)

    if(PSLIB_FRONTEND)
        target_compile_definitions(${target_name} PRIVATE ${PSLIB_FRONTEND})
    endif()

    if(PSLIB_KIND STREQUAL "pascal")
        target_compile_options(${target_name} PRIVATE -O3)
        if(RELEASE_BUILD)
            target_compile_definitions(${target_name} PRIVATE RELEASE)
        else()
            target_compile_definitions(${target_name} PRIVATE DEBUGNOT)
        endif()
        if(PSCAL_PLATFORM_IOS)
            target_compile_definitions(${target_name} PRIVATE SUPPRESS_EXIT)
        endif()
    elseif(PSLIB_KIND STREQUAL "dascal")
        target_compile_definitions(${target_name} PRIVATE DEBUG)
        if(PSCAL_CAN_ENABLE_ASAN)
            target_compile_options(${target_name} PRIVATE -fsanitize=address -g)
        else()
            target_compile_options(${target_name} PRIVATE -g)
        endif()
    elseif(PSLIB_KIND STREQUAL "hscal")
        target_compile_definitions(${target_name} PRIVATE DEBUG SUPPRESS_EXIT)
        target_compile_options(${target_name} PRIVATE -g)
    endif()
endfunction()

if(NOT PSCAL_PLATFORM_IOS)
    add_pscal_executable(pascal ${PASCAL_FRONTEND_SOURCES})
    target_compile_definitions(pascal PRIVATE FRONTEND_PASCAL)
    pscal_frontend_version(pascal pascal)
endif()
pscal_add_static_library(pscal_pascal_static
    FRONTEND FRONTEND_PASCAL
    KIND pascal
    SOURCES ${PASCAL_FRONTEND_SOURCES})
pscal_frontend_version(pscal_pascal_static pascal)
target_link_libraries(pscal_pascal_static PUBLIC pscal_core_static)
if(NOT PSCAL_PLATFORM_IOS AND BUILD_DASCAL)
    add_pscal_executable(dascal ${PASCAL_FRONTEND_SOURCES})
    pscal_frontend_version(dascal pascal)
endif()
if(PSCAL_BUILD_STATIC_LIBS AND BUILD_DASCAL)
    add_library(pscal_dascal_static STATIC src/dascal/shim.c)
    pscal_apply_common_compilation_settings(pscal_dascal_static)
    target_link_libraries(pscal_dascal_static PUBLIC pscal_pascal_static)
endif()
# add_pscal_executable(hscal) // Lets not build this normally

# Standalone VM binary
set(PSCAL_VM_SOURCES components/pscal-core/src/vm/vm_main.c)
if(NOT PSCAL_PLATFORM_IOS)
    add_pscal_executable(pscalvm ${PSCAL_VM_SOURCES})
    pscal_frontend_version(pscalvm pscal-core)
endif()
if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_vm_static
        SOURCES ${PSCAL_VM_SOURCES})
    pscal_frontend_version(pscal_vm_static pscal-core)
    target_link_libraries(pscal_vm_static PUBLIC pscal_core_static)
endif()

if(BUILD_PSCALD)
    set(DISASSEMBLER_SOURCES
        src/disassembler/main.c
        src/disassembler/opcode_meta.c)
    set(ASSEMBLER_SOURCES
        src/disassembler/assembler_main.c
        src/tools/ast_json_loader.c
        src/disassembler/opcode_meta.c)
    if(NOT PSCAL_PLATFORM_IOS)
        add_pscal_executable(pscald ${DISASSEMBLER_SOURCES})
        add_pscal_executable(pscalasm ${ASSEMBLER_SOURCES})
        pscal_frontend_version(pscald pscal-core)
        pscal_frontend_version(pscalasm pscal-core)
    endif()
    if(PSCAL_BUILD_STATIC_LIBS)
        pscal_add_static_library(pscal_pscald_static
            SOURCES ${DISASSEMBLER_SOURCES})
        pscal_frontend_version(pscal_pscald_static pscal-core)
        target_link_libraries(pscal_pscald_static PUBLIC pscal_core_static)
        pscal_add_static_library(pscal_pscalasm_static
            SOURCES ${ASSEMBLER_SOURCES})
        pscal_frontend_version(pscal_pscalasm_static pscal-core)
        target_link_libraries(pscal_pscalasm_static PUBLIC pscal_core_static)
    endif()
endif()

# exsh front-end executable
# exsh front-end sources, consumed from the exsh submodule. The shared shell
# pieces (backend shell.c, common ast/builtin helpers) live in pscal-core.
set(EXSH_SRC components/exsh/src/shell)
# exsh's release, MAJOR.MINOR.PATCH (components/exsh/VERSION): `exsh --version`, $EXSH_VERSION
# and EXSH_VERSINFO, in the executable and in the static library the app links alike.
file(STRINGS "${CMAKE_SOURCE_DIR}/components/exsh/VERSION" EXSH_RELEASE_VERSION LIMIT_COUNT 1)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${CMAKE_SOURCE_DIR}/components/exsh/VERSION")
if(NOT EXSH_RELEASE_VERSION)
    set(EXSH_RELEASE_VERSION "unknown")
endif()
set(SHELL_SOURCES
    ${EXSH_SRC}/main.c
    ${EXSH_SRC}/lexer.c
    ${EXSH_SRC}/parser.c
    ${EXSH_SRC}/ast.c
    ${EXSH_SRC}/semantics.c
    ${EXSH_SRC}/codegen.c
    ${EXSH_SRC}/printer.c
    ${EXSH_SRC}/builtins.c
    ${EXSH_SRC}/runner.c
    ${EXSH_SRC}/opt.c
    ${EXSH_SRC}/stubs.c
    components/pscal-core/src/backend_ast/shell.c
)

list(APPEND SHELL_SOURCES
    components/pscal-core/src/common/ast_shared.c
    components/pscal-core/src/common/builtin_shared.c
)

list(APPEND SHELL_SOURCES ${EXSH_EXT_BUILTIN_SOURCES})

# On real iOS builds we do not ship CLI entrypoints, but for host-based iOS
# parity testing (PSCAL_FORCE_IOS=ON) we still build exsh so vproc/job-control
# behavior can be exercised on macOS.
if(NOT PSCAL_PLATFORM_IOS OR PSCAL_FORCE_IOS)
    add_executable(exsh ${SHELL_SOURCES})
    set_target_properties(exsh PROPERTIES ENABLE_EXPORTS ON)  # --native (vm_native.h)
    pscal_frontend_version(exsh exsh)
    target_link_libraries(exsh PRIVATE pscal_core_static)
    target_compile_definitions(exsh PRIVATE FRONTEND_SHELL EXSH_RELEASE_VERSION="${EXSH_RELEASE_VERSION}")
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(exsh PRIVATE CURL::libcurl)
        else()
            target_link_libraries(exsh PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(exsh PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(exsh PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()

    target_include_directories(exsh PRIVATE src)

    if(SDL)
        target_include_directories(exsh PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )

        target_link_directories(exsh PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )

        set(EXSH_SDL_LIBS "")
        list(APPEND EXSH_SDL_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND EXSH_SDL_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND EXSH_SDL_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND EXSH_SDL_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND EXSH_SDL_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
        list(REMOVE_DUPLICATES EXSH_SDL_LIBS)
        target_link_libraries(exsh PRIVATE ${EXSH_SDL_LIBS})
        target_compile_definitions(exsh PRIVATE SDL)
    endif()
endif()

if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_exsh_static
        FRONTEND FRONTEND_SHELL
        SOURCES ${SHELL_SOURCES})
    pscal_frontend_version(pscal_exsh_static exsh)
    target_link_libraries(pscal_exsh_static PUBLIC pscal_core_static)
    target_compile_definitions(pscal_exsh_static PRIVATE EXSH_RELEASE_VERSION="${EXSH_RELEASE_VERSION}")
endif()
if(SMALLCLUE_WITH_EXSH AND NOT TARGET pscal_exsh_static)
    pscal_add_static_library(pscal_exsh_static
        FRONTEND FRONTEND_SHELL
        SOURCES ${SHELL_SOURCES})
    pscal_frontend_version(pscal_exsh_static exsh)
    target_link_libraries(pscal_exsh_static PUBLIC pscal_core_static)
    target_compile_definitions(pscal_exsh_static PRIVATE EXSH_RELEASE_VERSION="${EXSH_RELEASE_VERSION}")
endif()

# Tiny C front-end executable (sources consumed from the clike submodule)
set(CLIKE_SRC components/clike/src/clike)
set(CLIKE_SOURCES
    ${CLIKE_SRC}/main.c
    ${CLIKE_SRC}/lexer.c
    ${CLIKE_SRC}/parser.c
    ${CLIKE_SRC}/ast.c
    ${CLIKE_SRC}/builtins.c
    ${CLIKE_SRC}/builtins/thread.c
    ${CLIKE_SRC}/semantics.c
    ${CLIKE_SRC}/translate.c
    ${CLIKE_SRC}/opt.c
    ${CLIKE_SRC}/preproc.c
    ${CLIKE_SRC}/macros.c
    ${CLIKE_SRC}/library.c
    ${CLIKE_SRC}/state.c
)

set(CLIKE_REPL_SOURCES ${CLIKE_SOURCES})
list(REMOVE_ITEM CLIKE_REPL_SOURCES ${CLIKE_SRC}/main.c)
list(APPEND CLIKE_REPL_SOURCES ${CLIKE_SRC}/repl.c)

if(NOT PSCAL_PLATFORM_IOS)
    add_executable(clike ${CLIKE_SOURCES})
    set_target_properties(clike PROPERTIES ENABLE_EXPORTS ON)  # --native (vm_native.h)
    pscal_frontend_version(clike clike)
    target_link_libraries(clike PRIVATE pscal_core_static)
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(clike PRIVATE CURL::libcurl)
        else()
            target_link_libraries(clike PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(clike PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(clike PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()

    add_executable(clike-repl ${CLIKE_REPL_SOURCES})
    pscal_frontend_version(clike-repl clike)
    target_link_libraries(clike-repl PRIVATE pscal_core_static)
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(clike-repl PRIVATE CURL::libcurl)
        else()
            target_link_libraries(clike-repl PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(clike-repl PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(clike-repl PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()

    # When SDL support is enabled, clike needs the same SDL include paths,
    # library directories, and libraries as the other executables to compile
    # headers that reference SDL types.
    if(SDL)
        target_include_directories(clike PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )

        target_link_directories(clike PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )

        set(CLIKE_SDL_LIBS "")
        list(APPEND CLIKE_SDL_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND CLIKE_SDL_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND CLIKE_SDL_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND CLIKE_SDL_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND CLIKE_SDL_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
        list(REMOVE_DUPLICATES CLIKE_SDL_LIBS)
        target_link_libraries(clike PRIVATE ${CLIKE_SDL_LIBS})
        target_compile_definitions(clike PRIVATE SDL)

        target_include_directories(clike-repl PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )

        target_link_directories(clike-repl PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )

        target_link_libraries(clike-repl PRIVATE ${CLIKE_SDL_LIBS})
        target_compile_definitions(clike-repl PRIVATE SDL)

    endif()
endif()

if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_clike_static
        SOURCES ${CLIKE_SOURCES})
    pscal_frontend_version(pscal_clike_static clike)
    target_link_libraries(pscal_clike_static PUBLIC pscal_core_static)
endif()
if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_clike_repl_static
        FRONTEND FRONTEND_CLIKE
        SOURCES ${CLIKE_REPL_SOURCES})
    pscal_frontend_version(pscal_clike_repl_static clike)
    target_link_libraries(pscal_clike_repl_static PUBLIC pscal_core_static)
endif()

# Rea front-end executable (placeholder)
# Rea front-end engine sources, consumed from the rea submodule. Aether reuses
# these (AETHER_SOURCES below) and installs its overrides via the hook seam.
set(REA_SRC components/rea/src/rea)
set(REA_SOURCES
    ${REA_SRC}/main.c
    ${REA_SRC}/lexer.c
    ${REA_SRC}/parser.c
    ${REA_SRC}/semantic.c
    ${REA_SRC}/state.c
    ${REA_SRC}/builtins/thread.c
    ${REA_SRC}/type_stubs.c
    ${REA_SRC}/frontend_hooks.c
)

if(NOT PSCAL_PLATFORM_IOS)
    add_executable(rea ${REA_SOURCES})
    set_target_properties(rea PROPERTIES ENABLE_EXPORTS ON)  # --native (vm_native.h)
    target_compile_definitions(rea PRIVATE FRONTEND_REA)
    pscal_frontend_version(rea rea)
    target_link_libraries(rea PRIVATE pscal_core_static)
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(rea PRIVATE CURL::libcurl)
        else()
            target_link_libraries(rea PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(rea PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(rea PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()

    if(SDL)
        target_include_directories(rea PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )

        target_link_directories(rea PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )

        set(REA_SDL_LIBS "")
        list(APPEND REA_SDL_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND REA_SDL_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND REA_SDL_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND REA_SDL_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND REA_SDL_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
        list(REMOVE_DUPLICATES REA_SDL_LIBS)
        target_link_libraries(rea PRIVATE ${REA_SDL_LIBS})
        target_compile_definitions(rea PRIVATE SDL)
    endif()
endif()

if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_rea_static
        FRONTEND FRONTEND_REA
        SOURCES ${REA_SOURCES})
    pscal_frontend_version(pscal_rea_static rea)
    target_link_libraries(pscal_rea_static PUBLIC pscal_core_static)
endif()

# Aether front-end executable (bootstrapped on the shared Rea implementation)
# Aether overrides, consumed from the aether submodule; layered on the shared
# Rea engine (REA_SOURCES) and installed at startup via the frontend-hook seam.
#
# Aether tracks its own language version (VERSION file, YYYY-MM-DD-N, bumped
# only on language-affecting changes) independently of PBuild's generic
# PROGRAM_VERSION wall-clock/_DEV scheme above -- that scheme only says when a
# binary was compiled, not what language semantics it has, which makes it
# useless for telling two Aether builds apart. Fed to the aether targets below
# via PSCAL_PROGRAM_VERSION_OVERRIDE (pscal-core's build_info.h honors it ahead
# of PROGRAM_VERSION) rather than redefining PROGRAM_VERSION itself: CMake's
# directory-scope compile definitions always win over a same-named
# target-level override added later in the same directory, so redefining
# PROGRAM_VERSION at target scope here would silently lose to the umbrella's
# blanket definition above. This makes `aether --version` report the real
# language version, matching the standalone components/aether build
# (components/aether/CMakeLists.txt) instead of PBuild's default.
file(STRINGS "${CMAKE_SOURCE_DIR}/components/aether/VERSION" AETHER_LANG_VERSION LIMIT_COUNT 1)
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
    "${CMAKE_SOURCE_DIR}/components/aether/VERSION")
if(NOT AETHER_LANG_VERSION)
    set(AETHER_LANG_VERSION "unknown")
endif()
message(STATUS "Aether language version: ${AETHER_LANG_VERSION}")
set(AETHER_SRC components/aether/src/aether)
# Every front-end source in the pinned aether, not a list kept by hand: aether
# 6659679 split ast_parser.c into four files and a hand list broke the link.
file(GLOB AETHER_FRONTEND_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_SOURCE_DIR}/${AETHER_SRC}/*.c")
list(SORT AETHER_FRONTEND_SOURCES)
set(AETHER_SOURCES
    ${REA_SOURCES}
    ${AETHER_FRONTEND_SOURCES}
)

if(NOT PSCAL_PLATFORM_IOS)
    add_executable(aether ${AETHER_SOURCES})
    set_target_properties(aether PROPERTIES ENABLE_EXPORTS ON)  # --native (vm_native.h)
    target_compile_definitions(aether PRIVATE
        FRONTEND_REA
        PSCAL_FRONTEND_MAIN_NAME=aether_main
        PSCAL_FRONTEND_KIND=FRONTEND_KIND_AETHER
        PSCAL_FRONTEND_DISPLAY_NAME=\"Aether\"
        PSCAL_FRONTEND_USAGE_NAME=\"aether\"
        PSCAL_FRONTEND_COMPILER_ID=\"aether\"
        PSCAL_FRONTEND_INSTALL_HOOKS=aetherInstallFrontendHooks)
    pscal_frontend_version(aether aether)
    # Aether's release label (D75, components/aether/RELEASE) follows the date
    # version in `aether --version`, as in the standalone build.
    if(EXISTS "${CMAKE_SOURCE_DIR}/components/aether/RELEASE")
        file(STRINGS "${CMAKE_SOURCE_DIR}/components/aether/RELEASE" AETHER_RELEASE_LABEL LIMIT_COUNT 1)
        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
            "${CMAKE_SOURCE_DIR}/components/aether/RELEASE")
        if(AETHER_RELEASE_LABEL)
            target_compile_definitions(aether PRIVATE PSCAL_RELEASE_LABEL="${AETHER_RELEASE_LABEL}")
        endif()
    endif()
    # Aether installs its parse/semantic/module + diagnostic hooks at startup via
    # reaSetFrontendHooks() (src/aether/state.c); main() calls the installer named
    # here, which also forces that TU to link inside the static library.
    target_link_libraries(aether PRIVATE pscal_core_static)
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(aether PRIVATE CURL::libcurl)
        else()
            target_link_libraries(aether PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(aether PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(aether PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()

    if(SDL)
        target_include_directories(aether PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )

        target_link_directories(aether PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )

        set(AETHER_SDL_LIBS "")
        list(APPEND AETHER_SDL_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND AETHER_SDL_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND AETHER_SDL_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND AETHER_SDL_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND AETHER_SDL_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
        list(REMOVE_DUPLICATES AETHER_SDL_LIBS)
        target_link_libraries(aether PRIVATE ${AETHER_SDL_LIBS})
        target_compile_definitions(aether PRIVATE SDL)
    endif()
endif()

# ---- VM 2.0 Phase 7 (Docs/pscal_vm2_plan.md §7.1): sqlite-as-plugin proof ----
# A standalone .dylib/.so build of the sqlite category, loadable via --ext,
# proving the pscal_ext_api.h ABI end-to-end. Desktop/server only (no dlopen
# culture on iOS, matching plugin_loader.c's own PSCAL_TARGET_IOS gate); the
# in-tree static sqlite category (src/ext_builtins/sqlite/sqlite_builtins.c)
# is untouched and still ships by default -- this is a proof of mechanism,
# not a replacement.
if(NOT PSCAL_PLATFORM_IOS AND ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_INCLUDE_DIRS)
    add_library(sqlite_ext_plugin MODULE
        components/pscal-core/plugins/sqlite/sqlite_ext_plugin.c)
    set_target_properties(sqlite_ext_plugin PROPERTIES
        PREFIX ""
        OUTPUT_NAME "sqlite_ext_plugin")
    if(APPLE)
        # Match plugin_loader.c's PSCAL_EXT_DIR directory-scan suffix
        # (".dylib" on Apple) -- CMake's default MODULE suffix is ".so" even
        # on macOS, which dlopen() itself doesn't care about but the scan
        # filter does.
        set_target_properties(sqlite_ext_plugin PROPERTIES SUFFIX ".dylib")
    endif()
    if(CMAKE_C_COMPILER_ID STREQUAL "AppleClang")
        target_compile_options(sqlite_ext_plugin PRIVATE -Wno-nullability-completeness)
    endif()
    target_include_directories(sqlite_ext_plugin PRIVATE
        components/pscal-core/src
        ${PSCAL_SQLITE_INCLUDE_DIRS})
    if(PSCAL_SQLITE_LIBS)
        target_link_libraries(sqlite_ext_plugin PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()
endif()

if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_aether_static
        FRONTEND FRONTEND_REA
        SOURCES ${AETHER_SOURCES})
    target_compile_definitions(pscal_aether_static PRIVATE
        FRONTEND_REA
        PSCAL_FRONTEND_MAIN_NAME=aether_main
        PSCAL_FRONTEND_KIND=FRONTEND_KIND_AETHER
        PSCAL_FRONTEND_DISPLAY_NAME=\"Aether\"
        PSCAL_FRONTEND_USAGE_NAME=\"aether\"
        PSCAL_FRONTEND_COMPILER_ID=\"aether\"
        PSCAL_FRONTEND_INSTALL_HOOKS=aetherInstallFrontendHooks)
    # VERSION, plus "+<commit>" naming the exact aether source, as the
    # executable prints it.
    pscal_frontend_version(pscal_aether_static aether)
    # The app ships a released language, so its label is that release's, not
    # RELEASE's between-release dev label (`1.01-dev` names a release that
    # does not exist yet). The release is the nearest tag whose VERSION is
    # still this tree's: the language has not changed since it, and the
    # commit after the date version says which build of it this is. With no
    # such tag (a language change since, or a checkout without tags) the
    # label stays RELEASE's.
    set(_aether_dir "${CMAKE_SOURCE_DIR}/components/aether")
    set(AETHER_APP_RELEASE_LABEL "")
    if(EXISTS "${_aether_dir}/RELEASE")
        file(STRINGS "${_aether_dir}/RELEASE" AETHER_APP_RELEASE_LABEL LIMIT_COUNT 1)
    endif()
    execute_process(
        COMMAND git -C "${_aether_dir}" describe --tags --abbrev=0 --match "[0-9]*"
        OUTPUT_VARIABLE _aether_tag
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET
        RESULT_VARIABLE _aether_tag_result)
    if(_aether_tag_result EQUAL 0 AND NOT _aether_tag STREQUAL "")
        execute_process(
            COMMAND git -C "${_aether_dir}" show "${_aether_tag}:VERSION"
            OUTPUT_VARIABLE _aether_tag_version
            OUTPUT_STRIP_TRAILING_WHITESPACE
            ERROR_QUIET
            RESULT_VARIABLE _aether_tag_version_result)
        if(_aether_tag_version_result EQUAL 0 AND _aether_tag_version STREQUAL AETHER_LANG_VERSION)
            set(AETHER_APP_RELEASE_LABEL "${_aether_tag}")
        endif()
    endif()
    if(AETHER_APP_RELEASE_LABEL)
        message(STATUS "Aether release label in the app: ${AETHER_APP_RELEASE_LABEL}")
        target_compile_definitions(pscal_aether_static PRIVATE PSCAL_RELEASE_LABEL="${AETHER_APP_RELEASE_LABEL}")
    endif()
    # Aether installs its parse/semantic/module + diagnostic hooks at startup via
    # reaSetFrontendHooks() (src/aether/state.c); main() calls the installer named
    # here, which also forces that TU to link inside the static library.
    target_link_libraries(pscal_aether_static PUBLIC pscal_core_static)
endif()

# ---- Examples ----
if(NOT PSCAL_PLATFORM_IOS)
    add_subdirectory(Examples)

    # Example programs live in each component submodule's examples/ dir
    # (moved there during the repo split); the root Examples/ tree is
    # legacy/stale except for Examples/tiny, which has no component home.
    set(PSCAL_EXAMPLE_COMPONENTS pascal clike rea aether exsh)

    file(GLOB_RECURSE PSCAL_ALL_EXAMPLE_FILES
        LIST_DIRECTORIES false
        RELATIVE "${CMAKE_SOURCE_DIR}"
        "Examples/tiny/*")
    foreach(_pscal_ex_comp IN LISTS PSCAL_EXAMPLE_COMPONENTS)
        if(EXISTS "${CMAKE_SOURCE_DIR}/components/${_pscal_ex_comp}/examples")
            file(GLOB_RECURSE _pscal_comp_example_files
                LIST_DIRECTORIES false
                RELATIVE "${CMAKE_SOURCE_DIR}"
                "components/${_pscal_ex_comp}/examples/*")
            list(APPEND PSCAL_ALL_EXAMPLE_FILES ${_pscal_comp_example_files})
        endif()
    endforeach()

    set(PSCAL_CONFIGURED_EXAMPLES)
    foreach(example IN LISTS PSCAL_ALL_EXAMPLE_FILES)
        unset(PSCAL_CONFIG_MARKER)
        file(STRINGS "${CMAKE_SOURCE_DIR}/${example}" PSCAL_CONFIG_MARKER
            REGEX "@PSCAL_INSTALL_ROOT")
        if(PSCAL_CONFIG_MARKER)
            list(APPEND PSCAL_CONFIGURED_EXAMPLES "${example}")
        endif()
    endforeach()

    list(REMOVE_DUPLICATES PSCAL_CONFIGURED_EXAMPLES)
    list(SORT PSCAL_CONFIGURED_EXAMPLES)
    set(PSCAL_CONFIGURED_EXAMPLES_DIR "${CMAKE_BINARY_DIR}/configured_examples")
    set(PSCAL_CONFIGURE_EXAMPLE_SCRIPT "${CMAKE_SOURCE_DIR}/cmake/ConfigureExampleFile.cmake")
    set(PSCAL_CONFIGURED_EXAMPLE_OUTPUTS)
    foreach(example IN LISTS PSCAL_CONFIGURED_EXAMPLES)
        set(src "${CMAKE_SOURCE_DIR}/${example}")
        set(dst "${PSCAL_CONFIGURED_EXAMPLES_DIR}/${example}")
        get_filename_component(dst_dir "${dst}" DIRECTORY)
        add_custom_command(
            OUTPUT "${dst}"
            COMMAND ${CMAKE_COMMAND} -E make_directory "${dst_dir}"
            COMMAND ${CMAKE_COMMAND}
                -DINPUT_FILE=${src}
                -DOUTPUT_FILE=${dst}
                -DPSCAL_INSTALL_ROOT_RESOLVED=${PSCAL_INSTALL_ROOT_RESOLVED}
                -P ${PSCAL_CONFIGURE_EXAMPLE_SCRIPT}
            DEPENDS "${src}" "${PSCAL_CONFIGURE_EXAMPLE_SCRIPT}"
            COMMENT "Configuring example ${example}"
            VERBATIM
        )
        list(APPEND PSCAL_CONFIGURED_EXAMPLE_OUTPUTS "${dst}")
    endforeach()
add_custom_target(configured_examples ALL
        DEPENDS ${PSCAL_CONFIGURED_EXAMPLE_OUTPUTS})

# Precompile tiny (clike) to bytecode for runtime use (iOS/shell wrappers)
add_custom_command(
    OUTPUT ${CMAKE_BINARY_DIR}/bin/tiny.pbc
    COMMAND ${CMAKE_BINARY_DIR}/bin/clike --emit-bytecode ${CMAKE_BINARY_DIR}/bin/tiny.pbc ${CMAKE_SOURCE_DIR}/bin/tiny.clike
    DEPENDS clike ${CMAKE_SOURCE_DIR}/bin/tiny.clike
    COMMENT "Building tiny.pbc"
    VERBATIM)
add_custom_target(tiny_pbc ALL DEPENDS ${CMAKE_BINARY_DIR}/bin/tiny.pbc)
endif()

if(NOT PSCAL_PLATFORM_IOS)
    # ---- optional install ----
    include(GNUInstallDirs)
    set(_pscal_runtime_root "${PSCAL_INSTALL_ROOT_DESTINATION}")

    # cmake_install.cmake only defines CMAKE_INSTALL_PREFIX,
    # CMAKE_INSTALL_CONFIG_NAME, CMAKE_INSTALL_COMPONENT and a few others;
    # configure-time variables (CMAKE_BINARY_DIR, CMAKE_INSTALL_FULL_BINDIR,
    # CMAKE_CONFIGURATION_TYPES, PSCAL_INSTALL_ROOT_DESTINATION, ...) are
    # undefined there. The install(CODE [[...]]) blocks below are bracket-quoted,
    # so nothing in them expands at configure time either, and each such
    # variable silently reads as "". Bake the values they need in here, in a
    # quoted install(CODE) where expansion does happen, and have the blocks use
    # these names. Relative destinations stay relative so --prefix still applies.
    get_property(_pscal_generator_multi_config GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
    install(CODE "set(_pscal_binary_dir [==[${CMAKE_BINARY_DIR}]==])
set(_pscal_multi_config [==[${_pscal_generator_multi_config}]==])
set(_pscal_install_bindir [==[${CMAKE_INSTALL_BINDIR}]==])
set(_pscal_install_root_destination [==[${PSCAL_INSTALL_ROOT_DESTINATION}]==])")

    install(TARGETS pascal pscalvm clike clike-repl rea aether
            RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
    if(BUILD_DASCAL)
        install(TARGETS dascal
                RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
    endif()
    if(BUILD_PSCALD)
        install(TARGETS pscald pscalasm
                RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
    endif()

    # Ensure we can replace a running exsh binary (for example when users have it as
    # their login shell) by renaming the existing executable before installing the
    # new build. The backup is overwritten on subsequent installs.
    install(CODE [[
        if(IS_ABSOLUTE "${_pscal_install_bindir}")
            set(exsh_path "$ENV{DESTDIR}${_pscal_install_bindir}/exsh")
        else()
            set(exsh_path "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/${_pscal_install_bindir}/exsh")
        endif()
        if(EXISTS "${exsh_path}" OR IS_SYMLINK "${exsh_path}")
            set(exsh_backup "${exsh_path}.previous")
            if(EXISTS "${exsh_backup}" OR IS_SYMLINK "${exsh_backup}")
                file(REMOVE "${exsh_backup}")
            endif()
            message(STATUS "Backing up existing exsh to ${exsh_backup}")
            file(RENAME "${exsh_path}" "${exsh_backup}")
        endif()
    ]])
    install(TARGETS exsh
            RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

    install(DIRECTORY lib/
            DESTINATION "${_pscal_runtime_root}/lib"
            USE_SOURCE_PERMISSIONS)
    install(DIRECTORY fonts/
            DESTINATION "${_pscal_runtime_root}/fonts"
            USE_SOURCE_PERMISSIONS)
    # shadow and sudoers are the iOS app's accounts, for its own /etc, and mean nothing on a host.
    install(DIRECTORY etc/
            DESTINATION "${_pscal_runtime_root}/etc"
            USE_SOURCE_PERMISSIONS
            PATTERN "shadow" EXCLUDE
            PATTERN "sudoers" EXCLUDE)
    install(DIRECTORY Examples/tiny/
            DESTINATION "${_pscal_runtime_root}/Examples/tiny"
            USE_SOURCE_PERMISSIONS)
    foreach(_pscal_ex_comp IN LISTS PSCAL_EXAMPLE_COMPONENTS)
        if(EXISTS "${CMAKE_SOURCE_DIR}/components/${_pscal_ex_comp}/examples")
            install(DIRECTORY components/${_pscal_ex_comp}/examples/
                    DESTINATION "${_pscal_runtime_root}/Examples/${_pscal_ex_comp}"
                    USE_SOURCE_PERMISSIONS)
        endif()
    endforeach()
    # _pscal_binary_dir and _pscal_multi_config come from the baked-in
    # install(CODE) at the top of this section. (An unexpanded
    # `--build "${CMAKE_BINARY_DIR}"` used to become `--build ""`, which falls
    # back to the current working directory and failed outside the build tree.)
    if(PSCAL_CONFIGURED_EXAMPLES)
        install(CODE [[
            set(_pscal_build_cmd "${CMAKE_COMMAND}" --build "${_pscal_binary_dir}" --target configured_examples)
            if(_pscal_multi_config)
                list(APPEND _pscal_build_cmd --config "${CMAKE_INSTALL_CONFIG_NAME}")
            endif()
            execute_process(COMMAND ${_pscal_build_cmd}
                RESULT_VARIABLE _pscal_configured_examples_result)
            if(NOT _pscal_configured_examples_result EQUAL 0)
                message(FATAL_ERROR "Failed to generate configured example files (configured_examples target)")
            endif()
        ]])
    endif()
    foreach(example IN LISTS PSCAL_CONFIGURED_EXAMPLES)
        if(example MATCHES "^Examples/")
            string(REGEX REPLACE "^Examples/" "" example_relative "${example}")
        else()
            string(REGEX REPLACE "^components/([^/]+)/examples/" "\\1/" example_relative "${example}")
        endif()
        get_filename_component(example_dir "${example_relative}" DIRECTORY)
        install(FILES "${PSCAL_CONFIGURED_EXAMPLES_DIR}/${example}"
                DESTINATION "${_pscal_runtime_root}/Examples/${example_dir}"
                PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                           GROUP_READ GROUP_EXECUTE
                           WORLD_READ WORLD_EXECUTE)
    endforeach()
    install(DIRECTORY Docs/
            DESTINATION "${_pscal_runtime_root}/docs")
    # tiny.pbc is a precompiled-bytecode fast path for the tiny.clike
    # mini-compiler; bin/tiny already falls back to interpreting
    # tiny.clike directly when tiny.pbc is absent, so treat this as
    # best-effort rather than install-blocking.
    install(CODE [[
        set(_pscal_build_cmd "${CMAKE_COMMAND}" --build "${_pscal_binary_dir}" --target tiny_pbc)
        if(_pscal_multi_config)
            list(APPEND _pscal_build_cmd --config "${CMAKE_INSTALL_CONFIG_NAME}")
        endif()
        execute_process(COMMAND ${_pscal_build_cmd}
            RESULT_VARIABLE _pscal_tiny_pbc_result)
        if(NOT _pscal_tiny_pbc_result EQUAL 0 OR NOT EXISTS "${_pscal_binary_dir}/bin/tiny.pbc")
            message(WARNING "tiny.pbc was not produced (tiny_pbc target); bin/tiny will fall back to interpreting tiny.clike directly")
        endif()
    ]])
    # Next to bin/tiny, which looks for it there.
    install(FILES "${CMAKE_BINARY_DIR}/bin/tiny.pbc"
            DESTINATION "${_pscal_runtime_root}/bin"
            OPTIONAL)
    # Tiny compiler runtime assets: install script plus minimal headers it loads.
    # ios/Tools/bundle_tiny_assets.sh stages the same files into the iOS app
    # bundle; keep the two lists in step.
    install(PROGRAMS bin/tiny
            DESTINATION "${_pscal_runtime_root}/bin"
            PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE
                        GROUP_READ GROUP_EXECUTE
                        WORLD_READ WORLD_EXECUTE)
    install(FILES components/pscal-core/src/compiler/bytecode.h
                  components/pscal-core/src/compiler/opcodes.def
            DESTINATION "${_pscal_runtime_root}/src/compiler")
    install(FILES components/pscal-core/src/core/version.h
                  components/pscal-core/src/core/var_type.h
            DESTINATION "${_pscal_runtime_root}/src/core")
    install(DIRECTORY Tests/libs/
            DESTINATION "${_pscal_runtime_root}/etc/tests"
            USE_SOURCE_PERMISSIONS)
    install(DIRECTORY lib/rea/
            DESTINATION "${CMAKE_INSTALL_LIBDIR}/rea"
            USE_SOURCE_PERMISSIONS)

    # Legacy per-language layout (the pre-2025-09 install.sh put the libraries
    # there), which the runtime still uses: pscal_paths.h / runtime_paths.c
    # point PSCAL_PASCAL_LIB_DIR and PSCAL_CLIKE_LIB_DIR at <root>/pascal/lib
    # and <root>/clike/lib, and Pascal's unit lookup and clike's import lookup
    # fall back to them when PASCAL_LIB_DIR / CLIKE_LIB_DIR are unset. rea/lib
    # and misc mirror PSCAL_REA_LIB_DIR / PSCAL_MISC_DIR for older scripts. The
    # link targets are relative so the links stay valid under DESTDIR staging.
    install(CODE [[
        if(_pscal_install_root_destination STREQUAL "."
           OR _pscal_install_root_destination STREQUAL "")
            set(ps_root "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}")
        elseif(IS_ABSOLUTE "${_pscal_install_root_destination}")
            set(ps_root "$ENV{DESTDIR}${_pscal_install_root_destination}")
        else()
            set(ps_root "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/${_pscal_install_root_destination}")
        endif()

        set(compat_links   pascal/lib clike/lib rea/lib misc)
        set(compat_targets lib/pascal lib/clike lib/rea lib/misc)
        foreach(compat_link_rel compat_target_rel IN ZIP_LISTS compat_links compat_targets)
            set(compat_link "${ps_root}/${compat_link_rel}")
            set(compat_target "${ps_root}/${compat_target_rel}")

            if(NOT EXISTS "${compat_target}" AND NOT IS_SYMLINK "${compat_target}")
                continue()
            endif()
            if(EXISTS "${compat_link}" OR IS_SYMLINK "${compat_link}")
                continue()
            endif()

            get_filename_component(compat_parent "${compat_link}" DIRECTORY)
            file(MAKE_DIRECTORY "${compat_parent}")
            file(RELATIVE_PATH compat_value "${compat_parent}" "${compat_target}")
            message(STATUS "Linking: ${compat_link} -> ${compat_value}")
            file(CREATE_LINK "${compat_value}" "${compat_link}" SYMBOLIC)
        endforeach()
    ]])
endif()

if(NOT PSCAL_PLATFORM_IOS)
    # Every suite that needs no more than the host's build. `ctest --parallel N` runs them side by side: each has a
    # home and a temporary folder of its own. Exit status 77 means that the suite has nothing to test here.
    set(PSCAL_SUITE_TIMEOUT 1500 CACHE STRING "Seconds that ctest gives each suite; more for a slow build")
    function(pscal_add_suite name)
        add_test(NAME ${name} COMMAND bash ${CMAKE_SOURCE_DIR}/Tests/tools/in_own_home.sh ${ARGN}
            WORKING_DIRECTORY ${CMAKE_SOURCE_DIR})
        set_tests_properties(${name} PROPERTIES SKIP_RETURN_CODE 77 TIMEOUT ${PSCAL_SUITE_TIMEOUT})
    endfunction()
    set(_tests ${CMAKE_SOURCE_DIR}/Tests)

    # The front ends' own suites.
    pscal_add_suite(pascal_tests bash ${_tests}/run_pascal_tests.sh)
    pscal_add_suite(clike_tests bash ${_tests}/run_clike_tests.sh)
    pscal_add_suite(rea_tests bash ${_tests}/run_rea_tests.sh)
    pscal_add_suite(aether_tests bash ${_tests}/run_aether_tests.sh)
    pscal_add_suite(exsh_tests bash ${_tests}/run_exsh_tests.sh --jobs 4)
    pscal_add_suite(exsh_env_snapshot bash ${_tests}/run_exsh_env_snapshot_tests.sh)
    foreach(_lang clike pascal rea)
        pscal_add_suite(lib_${_lang} python3 ${_tests}/libs/${_lang}/run_tests.py)
    endforeach()
    foreach(_lang clike exsh pascal rea)
        pscal_add_suite(scope_${_lang} python3 ${_tests}/scope_verify/${_lang}/${_lang}_scope_test_harness.py
            --manifest ${_tests}/scope_verify/${_lang}/tests/manifest.json)
    endforeach()

    # The options of every program: in its source, in its help and in its manual.
    pscal_add_suite(cli_options python3 ${_tests}/cli_options/run.py)

    # The VM, the bytecode's files and the tools that read and write them.
    pscal_add_suite(pscalvm_frontend_tests bash ${_tests}/run_pscalvm_frontend_tests.sh)
    pscal_add_suite(explore_tests bash ${_tests}/run_explore_tests.sh)
    pscal_add_suite(json2bc_tests bash ${_tests}/run_json2bc_tests.sh)
    pscal_add_suite(pscalasm_tests bash ${_tests}/run_pscalasm_tests.sh)
    pscal_add_suite(tiny_tests bash ${_tests}/run_tiny_tests.sh)
    pscal_add_suite(cache_tests bash ${_tests}/run_cache_tests.sh)
    pscal_add_suite(native_cache python3 ${_tests}/native_cache/run.py)
    pscal_add_suite(vm2_phase4 bash ${_tests}/run_vm2_phase4_tests.sh)
    pscal_add_suite(vm_fx_policy bash ${_tests}/vm_fx_policy/run.sh)
    pscal_add_suite(vm_verify_corpus bash ${_tests}/vm_verify_corpus/run.sh)
    pscal_add_suite(vm_thread_stress bash ${_tests}/vm_thread_stress/run.sh)
    pscal_add_suite(vm_stack_growth bash ${_tests}/vm_stack_growth_stress/run.sh)
    pscal_add_suite(vm_ext_plugin bash ${_tests}/vm_ext_plugin/run.sh)
    pscal_add_suite(vm_bench python3 ${_tests}/vm_bench/run_vm_bench.py --no-record --runs 1)
    pscal_add_suite(value_copies python3 ${_tests}/value_copies/run.py $<TARGET_FILE:pascal> --programs 1000 --jobs 4)
    pscal_add_suite(value_places python3 ${_tests}/value_places/run.py $<TARGET_FILE:pascal> --every 3 --jobs 4)
    pscal_add_suite(robustness python3 ${_tests}/robustness/run.py --patience 3 --jobs 4)
    pscal_add_suite(http_tls python3 ${_tests}/http_tls/run.py)
    pscal_add_suite(landscape_gl_context bash ${_tests}/run_landscape_gl_context_test.sh)

    # The terminal: read in the languages, and the shell on one. With arguments, exsh_tests leaves the latter out.
    pscal_add_suite(terminal_input python3 ${_tests}/terminal_input/run.py)
    pscal_add_suite(exsh_terminal python3 ${CMAKE_SOURCE_DIR}/components/exsh/tests/exsh_interactive_test_harness.py
        --executable $<TARGET_FILE:exsh> --jobs 4)
    pscal_add_suite(exsh_terminal_sessions python3 ${CMAKE_SOURCE_DIR}/components/exsh/tests/tools/terminal_sessions.py
        $<TARGET_FILE:exsh> ${CMAKE_SOURCE_DIR}/components/exsh/tests/tests/terminal_sessions.txt)

    # The example programs.
    pscal_add_suite(examples_run python3 ${_tests}/examples/run_examples.py)
    pscal_add_suite(examples_discovery bash ${_tests}/examples/test_compile_all_examples_discovery.sh)
    set(_examples_lib_clike CLIKE_LIB_DIR=${CMAKE_SOURCE_DIR}/components/clike/examples)
    set(_examples_lib_pascal PASCAL_LIB_DIR=${CMAKE_SOURCE_DIR}/lib/pascal)
    set(_examples_lib_rea REA_LIB_DIR=${CMAKE_SOURCE_DIR}/lib/rea PASCAL_LIB_DIR=${CMAKE_SOURCE_DIR}/lib/pascal)
    foreach(_lang clike exsh pascal rea)
        pscal_add_suite(examples_compile_${_lang} env SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy
            ${_examples_lib_${_lang}}
            python3 ${_tests}/examples/compile_all_examples.py --languages ${_lang} --fail-on-empty)
    endforeach()

    # The tools (ls, git, rsync and so on): what they say about themselves, and where they are one program, what they do.
    pscal_add_suite(tools_help python3 ${_tests}/smallclue/test_help_coverage.py)
    if(APPLE)
        pscal_add_suite(tools_output python3 ${CMAKE_SOURCE_DIR}/src/smallclue/tests/run_tools.py $<TARGET_FILE:smallclue>)
        foreach(_suite clone_regressions phase_a_parity mutation_parity remote_parity)
            pscal_add_suite(tools_git_${_suite} python3 ${_tests}/smallclue/run_git_${_suite}.py
                --smallclue $<TARGET_FILE:smallclue>)
        endforeach()
        pscal_add_suite(tools_rsync env SMALLCLUE=$<TARGET_FILE:smallclue>
            bash ${_tests}/run_smallclue_rsync_regression.sh)
        pscal_add_suite(tools_scp env SMALLCLUE=$<TARGET_FILE:smallclue> bash ${_tests}/run_scp_recursive_regression.sh)
    endif()

    # The files that .github/workflows names.
    pscal_add_suite(workflow_paths python3 ${_tests}/tools/verify_workflow_paths.py)
    # The documents of all the repositories: files, headings and commits that they name are there.
    pscal_add_suite(docs_checked python3 ${_tests}/docs/run.py)
    pscal_add_suite(docs_commits python3 ${_tests}/docs/commits.py)

    # These run several programs at a time themselves.
    set_tests_properties(exsh_tests robustness native_cache value_copies value_places PROPERTIES PROCESSORS 4)
    # The long ones first, or the last of them runs alone at the end.
    set_tests_properties(exsh_tests PROPERTIES COST 100)
    set_tests_properties(aether_tests pascal_tests clike_tests exsh_terminal robustness PROPERTIES COST 50)
endif()

# ---- AST JSON to Bytecode tool ----
set(JSON2BC_SOURCES
    src/tools/json2bc.c
    src/tools/ast_json_loader.c
    ${REA_SRC}/type_stubs.c
)
if(NOT PSCAL_PLATFORM_IOS)
    add_executable(pscaljson2bc ${JSON2BC_SOURCES})
    pscal_frontend_version(pscaljson2bc pscal-core)
    target_link_libraries(pscaljson2bc PRIVATE pscal_core_static)
    if(PSCAL_HAS_LIBCURL)
        if(TARGET CURL::libcurl)
            target_link_libraries(pscaljson2bc PRIVATE CURL::libcurl)
        else()
            target_link_libraries(pscaljson2bc PRIVATE ${CURL_LIBRARIES})
        endif()
    endif()
    target_link_libraries(pscaljson2bc PRIVATE m Threads::Threads)
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        target_link_libraries(pscaljson2bc PRIVATE ${PSCAL_SQLITE_LIBS})
    endif()
    if(SDL)
        target_include_directories(pscaljson2bc PRIVATE
            ${PSCAL_SDL_INCLUDE_DIRS}
            ${PC_SDL_IMAGE_INCLUDE_DIRS}
            ${PC_SDL_MIXER_INCLUDE_DIRS}
            ${PC_SDL_TTF_INCLUDE_DIRS}
        )
        target_link_directories(pscaljson2bc PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )
        set(JSON2BC_SDL_LIBS "")
        list(APPEND JSON2BC_SDL_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND JSON2BC_SDL_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND JSON2BC_SDL_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND JSON2BC_SDL_LIBS ${OPENGL_LIBRARIES})
        endif()
        list(APPEND JSON2BC_SDL_LIBS ${PSCAL_SDL_PLATFORM_LIBS})
        list(REMOVE_DUPLICATES JSON2BC_SDL_LIBS)
        target_link_libraries(pscaljson2bc PRIVATE ${JSON2BC_SDL_LIBS})
        target_compile_definitions(pscaljson2bc PRIVATE SDL)
    endif()
endif()

if(PSCAL_BUILD_STATIC_LIBS)
    pscal_add_static_library(pscal_json2bc_static
        SOURCES ${JSON2BC_SOURCES})
    pscal_frontend_version(pscal_json2bc_static pscal-core)
    target_link_libraries(pscal_json2bc_static PUBLIC pscal_core_static)
endif()

# Host-based iOS parity builds link tool entrypoints directly into exsh so
# `pascal`, `clike`, `rea`, etc. can run without spawning external processes.
if(TARGET exsh AND PSCAL_FORCE_IOS)
    if(TARGET pscal_pascal_static)
        target_link_libraries(exsh PRIVATE pscal_pascal_static)
    endif()
    if(TARGET pscal_aether_static)
        target_link_libraries(exsh PRIVATE pscal_aether_static)
    endif()
    if(TARGET pscal_vm_static)
        target_link_libraries(exsh PRIVATE pscal_vm_static)
    endif()
    if(TARGET pscal_pscald_static)
        target_link_libraries(exsh PRIVATE pscal_pscald_static)
    endif()
    if(TARGET pscal_pscalasm_static)
        target_link_libraries(exsh PRIVATE pscal_pscalasm_static)
    endif()
    if(TARGET pscal_json2bc_static)
        target_link_libraries(exsh PRIVATE pscal_json2bc_static)
    endif()
    if(TARGET pscal_clike_static)
        target_link_libraries(exsh PRIVATE pscal_clike_static)
    endif()
    if(TARGET pscal_rea_static)
        target_link_libraries(exsh PRIVATE pscal_rea_static)
    endif()
endif()

# Optional smallclue extras
option(SMALLCLUE_WITH_EXSH "Enable the exsh front end as the smallclue 'sh' applet" OFF)
if(NOT PSCAL_PLATFORM_IOS AND SMALLCLUE_WITH_EXSH)
    message(WARNING "SMALLCLUE_WITH_EXSH is ignored on non-iOS builds; disabling for host toolchains.")
    set(SMALLCLUE_WITH_EXSH OFF CACHE BOOL "Enable the exsh front end as the smallclue 'sh' applet" FORCE)
endif()
if(PSCAL_PLATFORM_IOS AND SMALLCLUE_WITH_EXSH)
    target_compile_definitions(pscal_core_static PUBLIC SMALLCLUE_WITH_EXSH)
endif()

if(PSCAL_PLATFORM_IOS OR APPLE)
    add_executable(smallclue
        src/smallclue/src/main.c
    )
    set(_SMALLCLUE_LINK_LIBS m Threads::Threads)
    if(PSCAL_HAS_LIBCURL AND TARGET CURL::libcurl)
        list(APPEND _SMALLCLUE_LINK_LIBS CURL::libcurl)
    endif()
    if(SMALLCLUE_WITH_EXSH AND TARGET pscal_exsh_static)
        list(APPEND _SMALLCLUE_LINK_LIBS pscal_exsh_static)
        target_compile_definitions(smallclue PRIVATE SMALLCLUE_WITH_EXSH)
    elseif(SMALLCLUE_WITH_EXSH AND NOT TARGET pscal_exsh_static)
        message(FATAL_ERROR "SMALLCLUE_WITH_EXSH=ON but pscal_exsh_static is not available. Enable PSCAL_BUILD_STATIC_LIBS or ensure exsh static target is built.")
    else()
        list(APPEND _SMALLCLUE_LINK_LIBS pscal_core_static)
    endif()
    if(ENABLE_EXT_BUILTIN_SQLITE AND PSCAL_SQLITE_LIBS)
        list(APPEND _SMALLCLUE_LINK_LIBS ${PSCAL_SQLITE_LIBS})
    endif()
    if(SDL)
        target_link_directories(smallclue PRIVATE
            ${PC_SDL_IMAGE_LIBRARY_DIRS}
            ${PC_SDL_MIXER_LIBRARY_DIRS}
            ${PC_SDL_TTF_LIBRARY_DIRS}
        )
        list(APPEND _SMALLCLUE_LINK_LIBS ${PSCAL_SDL_CORE_LINK_LIBS})
        list(APPEND _SMALLCLUE_LINK_LIBS
            ${PC_SDL_IMAGE_LIBRARIES}
            ${PC_SDL_MIXER_LIBRARIES}
            ${PC_SDL_TTF_LIBRARIES}
            ${PC_SDL_IMAGE_LDFLAGS_OTHER}
            ${PC_SDL_MIXER_LDFLAGS_OTHER}
            ${PC_SDL_TTF_LDFLAGS_OTHER}
            ${PSCAL_SDL_PLATFORM_LIBS}
        )
        if(PSCAL_OPENGL_TARGET)
            list(APPEND _SMALLCLUE_LINK_LIBS ${PSCAL_OPENGL_TARGET})
        elseif(OPENGL_LIBRARIES)
            list(APPEND _SMALLCLUE_LINK_LIBS ${OPENGL_LIBRARIES})
        endif()
    endif()
    list(REMOVE_DUPLICATES _SMALLCLUE_LINK_LIBS)
    target_link_libraries(smallclue PRIVATE ${_SMALLCLUE_LINK_LIBS})
endif()

if(PSCAL_PLATFORM_IOS)
    add_executable(pscal_tool_runner src/ios/tool_runner_main.c)
    set(_tool_runner_libs
        pscal_clike_static
        pscal_rea_static
        pscal_aether_static
        pscal_pascal_static
        pscal_vm_static
        pscal_json2bc_static
        pscal_core_static
        pscal_common_frontend_shim
    )
    if(TARGET pscal_dascal_static)
        list(APPEND _tool_runner_libs pscal_dascal_static)
    endif()
    if(TARGET pscal_pscald_static)
        list(APPEND _tool_runner_libs pscal_pscald_static)
    endif()
    if(TARGET pscal_pscalasm_static)
        list(APPEND _tool_runner_libs pscal_pscalasm_static)
    endif()
    list(REMOVE_DUPLICATES _tool_runner_libs)
    set(_tool_runner_sdl_libs ${PSCAL_SDL_CORE_LINK_LIBS})
    list(APPEND _tool_runner_sdl_libs
        ${PC_SDL_IMAGE_LIBRARIES}
        ${PC_SDL_MIXER_LIBRARIES}
        ${PC_SDL_TTF_LIBRARIES}
        ${PC_SDL_IMAGE_LDFLAGS_OTHER}
        ${PC_SDL_MIXER_LDFLAGS_OTHER}
        ${PC_SDL_TTF_LDFLAGS_OTHER}
        ${PSCAL_SDL_PLATFORM_LIBS}
    )
    if(PSCAL_OPENGL_TARGET)
        list(APPEND _tool_runner_sdl_libs ${PSCAL_OPENGL_TARGET})
    elseif(OPENGL_LIBRARIES)
        list(APPEND _tool_runner_sdl_libs ${OPENGL_LIBRARIES})
    endif()
    list(REMOVE_DUPLICATES _tool_runner_sdl_libs)
    target_link_libraries(pscal_tool_runner PRIVATE ${_tool_runner_libs} ${_tool_runner_sdl_libs} "-lsqlite3")
    target_link_options(pscal_tool_runner PRIVATE "-Wl,-no_warn_duplicate_libraries")
endif()

# Install the JSON→Bytecode tool alongside other binaries
if(NOT PSCAL_PLATFORM_IOS)
    install(TARGETS pscaljson2bc RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

    # ---- Optional shell completions ----
    option(PSCAL_INSTALL_COMPLETIONS "Install shell completion scripts for pscaljson2bc" ON)
    if(PSCAL_INSTALL_COMPLETIONS)
        # Bash completion (standard location). Rename to the program name without extension
        install(FILES tools/completions/pscaljson2bc.bash
                DESTINATION "${CMAKE_INSTALL_DATADIR}/bash-completion/completions"
                RENAME pscaljson2bc)
        # Zsh completion (site-functions). Ensure the filename begins with an underscore
        install(FILES tools/completions/_pscaljson2bc
                DESTINATION "${CMAKE_INSTALL_DATADIR}/zsh/site-functions")
    endif()
endif()

if(PSCAL_PLATFORM_IOS)
endif()
