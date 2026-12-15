# Script mode (cmake -P), run by the pscal_build_commits target on every build.
#
# Writes <OUT_DIR>/<component>/pscal_build_commit.h for each entry in
# COMPONENTS, defining PSCAL_BUILD_COMMIT as that component checkout's short
# commit, with "-dirty" when tracked files have uncommitted changes, followed
# by pscal-core's (the VM and bytecode compiler) as "-core<commit>". Frontends
# append it to their VERSION (core/build_info.h), so `-v` names the exact
# source a binary was built from.
#
# Each header also defines PSCAL_SUITE_COMMIT, the umbrella's own short commit
# ("-dirty" when its tracked files or a submodule's commit differ from it):
# a frontend's -v changes with every new build of the suite, also when only
# pscal-core or another component moved and its own commit did not.
#
# A header is only rewritten when its content changes: an unchanged commit
# must not recompile anything, since this runs on every build.
#
# Inputs: PSCAL_SOURCE_DIR, OUT_DIR, COMPONENTS (comma-separated names under
# components/; commas because a ;-list does not survive a custom command).

string(REPLACE "," ";" COMPONENTS "${COMPONENTS}")

set(suite "")
execute_process(
    COMMAND git -C "${PSCAL_SOURCE_DIR}" rev-parse --short=8 HEAD
    OUTPUT_VARIABLE suite
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET
    RESULT_VARIABLE suite_result)
if(suite_result EQUAL 0 AND NOT suite STREQUAL "")
    # A submodule at another commit than the umbrella records counts; changes
    # inside a submodule's own tree are its commit's "-dirty", not this one's.
    execute_process(
        COMMAND git -C "${PSCAL_SOURCE_DIR}" status --porcelain --untracked-files=no --ignore-submodules=dirty
        OUTPUT_VARIABLE suite_changes
        ERROR_QUIET)
    if(NOT suite_changes STREQUAL "")
        string(APPEND suite "-dirty")
    endif()
    # A staged build that merges branches into the pins names itself
    # (PSCAL_SUITE_LABEL, e.g. <umbrella>-ct<branch>) instead of "-dirty".
    if(NOT "$ENV{PSCAL_SUITE_LABEL}" STREQUAL "")
        set(suite "$ENV{PSCAL_SUITE_LABEL}")
    endif()
    set(suite_line "#define PSCAL_SUITE_COMMIT \"${suite}\"\n")
else()
    set(suite_line "")
endif()

# The VM and bytecode compiler live in pscal-core, so a frontend's commit alone
# does not name what it runs: every other component's PSCAL_BUILD_COMMIT also
# carries pscal-core's ("3c4e056-core7d1e439"), and -v changes with the VM.
set(core_commit "")
execute_process(
    COMMAND git -C "${PSCAL_SOURCE_DIR}/components/pscal-core" rev-parse --short=7 HEAD
    OUTPUT_VARIABLE core_commit
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET
    RESULT_VARIABLE core_result)
if(core_result EQUAL 0 AND NOT core_commit STREQUAL "")
    execute_process(
        COMMAND git -C "${PSCAL_SOURCE_DIR}/components/pscal-core" status --porcelain --untracked-files=no
        OUTPUT_VARIABLE core_changes
        ERROR_QUIET)
    if(NOT core_changes STREQUAL "")
        string(APPEND core_commit "-dirty")
    endif()
else()
    set(core_commit "")
endif()

foreach(component IN LISTS COMPONENTS)
    set(dir "${PSCAL_SOURCE_DIR}/components/${component}")
    set(commit "")
    execute_process(
        COMMAND git -C "${dir}" rev-parse --short=7 HEAD
        OUTPUT_VARIABLE commit
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET
        RESULT_VARIABLE rev_result)
    if(rev_result EQUAL 0 AND NOT commit STREQUAL "")
        execute_process(
            COMMAND git -C "${dir}" status --porcelain --untracked-files=no
            OUTPUT_VARIABLE changes
            ERROR_QUIET)
        if(NOT changes STREQUAL "")
            string(APPEND commit "-dirty")
        endif()
        if(NOT component STREQUAL "pscal-core" AND NOT core_commit STREQUAL "")
            string(APPEND commit "-core${core_commit}")
        endif()
        set(content "#define PSCAL_BUILD_COMMIT \"${commit}\"\n${suite_line}")
    else()
        # Source snapshot without git: report the VERSION alone.
        set(content "/* no git checkout: build commit unknown */\n${suite_line}")
    endif()

    set(header "${OUT_DIR}/${component}/pscal_build_commit.h")
    file(WRITE "${header}.tmp" "${content}")
    execute_process(COMMAND "${CMAKE_COMMAND}" -E copy_if_different "${header}.tmp" "${header}")
    file(REMOVE "${header}.tmp")
endforeach()
