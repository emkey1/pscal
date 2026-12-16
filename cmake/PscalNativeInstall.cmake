# Run by `cmake --install` (install(CODE) in CMakeLists.txt): give an installed
# copy what --native needs once the build tree is gone. The generated C
# includes the VM's headers, so every include directory inside the source or
# build tree has its headers (.h, .def) copied to <prefix>/lib/pscal-native/include/<n>,
# and <prefix>/lib/pscal-native/cflags.txt names those copies (directories
# outside the trees, such as the SDK's, stay as they are). vm_native.inc reads
# that file when the build's own flags file is missing.
#
# In: PSCAL_NATIVE_CFLAGS_FILE, PSCAL_NATIVE_SRC_DIR, PSCAL_NATIVE_BIN_DIR.
# An install script runs under CMake 2.x policies, where `if(x IN_LIST y)` is an error.
cmake_policy(SET CMP0057 NEW)
if(NOT EXISTS "${PSCAL_NATIVE_CFLAGS_FILE}")
    message(STATUS "pscal-native: no ${PSCAL_NATIVE_CFLAGS_FILE}, nothing installed")
    return()
endif()
file(READ "${PSCAL_NATIVE_CFLAGS_FILE}" _flags)
string(STRIP "${_flags}" _flags)
separate_arguments(_args UNIX_COMMAND "${_flags}")
set(_root "${CMAKE_INSTALL_PREFIX}/lib/pscal-native")
set(_dest "$ENV{DESTDIR}${_root}")
file(REMOVE_RECURSE "${_dest}/include")
set(_out "")
set(_seen "")
set(_n 0)
foreach(_a IN LISTS _args)
    if(_a MATCHES "^-DPSCAL_NATIVE_CFLAGS_FILE=")
        continue()
    endif()
    if(_a MATCHES "^-I(.*)$")
        set(_dir "${CMAKE_MATCH_1}")
        if(_dir IN_LIST _seen)
            continue()
        endif()
        list(APPEND _seen "${_dir}")
        string(FIND "${_dir}/" "${PSCAL_NATIVE_SRC_DIR}/" _in_src)
        string(FIND "${_dir}/" "${PSCAL_NATIVE_BIN_DIR}/" _in_bin)
        if((_in_src EQUAL 0 OR _in_bin EQUAL 0) AND IS_DIRECTORY "${_dir}")
            file(GLOB_RECURSE _hdrs RELATIVE "${_dir}" "${_dir}/*.h" "${_dir}/*.def")
            foreach(_h IN LISTS _hdrs)
                get_filename_component(_hd "${_h}" DIRECTORY)
                file(COPY "${_dir}/${_h}" DESTINATION "${_dest}/include/${_n}/${_hd}")
            endforeach()
            set(_a "-I${_root}/include/${_n}")
            math(EXPR _n "${_n} + 1")
        endif()
    endif()
    string(APPEND _out "'${_a}' ")
endforeach()
string(STRIP "${_out}" _out)
file(WRITE "${_dest}/cflags.txt" "${_out}\n")
message(STATUS "pscal-native: ${_n} include directories copied to ${_dest}")
