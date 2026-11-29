# wolfboot/cmake/vs2022_config.cmake
#
# Copyright (C) 2026 wolfSSL Inc.
#
# This file is part of wolfBoot.
#
# wolfBoot is free software; you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation; either version 3 of the License, or
# (at your option) any later version.
#
# wolfBoot is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program; if not, write to the Free Software
# Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1335, USA
#

# Ensure this file is only included and initialized once
if(CMAKE_VERSION VERSION_LESS 3.10)
    # Fallback path for older CMake
    if(DEFINED VS2022_CONFIG_CMAKE_INCLUDED)
        return()
    endif()
else()
    include_guard(GLOBAL)
endif()

# See cmake/config_defaults.cmake for environment config and detection preferences.
if(DETECT_VS2022)

# Use the current Developer Prompt environment instead of a captured PATH,
# INCLUDE and LIB from a particular developer machine or toolset version.
# The caller is responsible for initializing the desired VS architecture.
set(WIN_DEV_PATH_RAW "$ENV{PATH}")
set(WIN_DEV_INCLUDE_RAW "$ENV{INCLUDE}")
set(WIN_DEV_LIB_RAW "$ENV{LIB}")

# Normalize a raw path token: strip quotes/whitespace, convert to CMake-style slashes
function(_normalize_path _out _in)
    set(_p "${_in}")
    string(REPLACE "\"" "" _p "${_p}")
    string(STRIP "${_p}" _p)

    # Convert backslashes to forward slashes for CMake
    file(TO_CMAKE_PATH "${_p}" _p)

    # Drop a single trailing slash to stabilize dedupe
    if(_p MATCHES ".+/$")
        string(REGEX REPLACE "/$" "" _p "${_p}")
    endif()
    set(${_out} "${_p}" PARENT_SCOPE)
endfunction()

# Build a clean env-style variable from a raw ;-separated list
# Usage:
#   build_env_from_dirs(PATH     <raw list...>)
#   build_env_from_dirs(INCLUDE  <raw list...>)
#   build_env_from_dirs(LIB      <raw list...>)
#
# Produces:
#   <NAME>_LIST   -> CMake list of existing, deduplicated, normalized dirs
#   <NAME>_STRING -> Same, joined with ';' suitable for an env var
function(build_env_from_dirs NAME)
    set(_seen  )
    set(_final )
    set(_ok_to_add false)
    message(STATUS "[${NAME}] build_env_from_dirs; USE_32BIT_LIBS=${USE_32BIT_LIBS}, USE_64BIT_LIBS=${USE_64BIT_LIBS}")
    foreach(_raw IN LISTS ARGN)
        if(_raw STREQUAL "")
            continue()
        endif()

        _normalize_path(_p "${_raw}")
        if(_p STREQUAL "")
            continue()
        endif()

        if(IS_DIRECTORY "${_p}")
            list(FIND _seen "${_p}" _idx)
            if(_idx EQUAL -1)
                # Not seen, check for x86 exclusions
                string(FIND "${_p}" "/x86" _pos)
                if(_pos GREATER -1)
                    # Known 32 bit names
                    if(USE_32BIT_LIBS)
                        set(_ok_to_add true)
                    else()
                        message(STATUS "-- [${NAME}] skipping 32 bit lib search path: ${_p}")
                        set(_ok_to_add false)
                    endif()
                else()
                    # If not a known 32 bit name, it must be 64 bit
                    if(USE_64BIT_LIBS)
                        set(_ok_to_add true)
                    else()
                        message(STATUS "-- [${NAME}] skipping non-32 bit lib search path: ${_p}")
                        set(_ok_to_add false)
                    endif()
                endif()
                if(_ok_to_add)
                    message(STATUS "-- [${NAME}] appending search path: ${_p}")

                    list(APPEND _final "${_p}")
                    list(APPEND _seen  "${_p}")
                endif()
            endif()
        else()
            # Uncomment for troubleshooting
            # message(STATUS "[${NAME}] Skipping missing: ${_p}")
        endif()
    endforeach()

    list(JOIN _final ";" _joined)
    set(${NAME}_LIST   "${_final}"  PARENT_SCOPE)
    set(${NAME}_STRING "${_joined}" PARENT_SCOPE)
endfunction() # build_env_from_dirs

# Only useful when the developer environment is initialized.
if(DEFINED ENV{VCINSTALLDIR} AND IS_DIRECTORY "$ENV{VCINSTALLDIR}")
    message(STATUS "Using Visual Studio developer environment: $ENV{VCINSTALLDIR}")
    # Build the CMake equivalents
    build_env_from_dirs(PATH    ${WIN_DEV_PATH_RAW})
    build_env_from_dirs(INCLUDE ${WIN_DEV_INCLUDE_RAW})
    build_env_from_dirs(LIB     ${WIN_DEV_LIB_RAW})
else()
    message(STATUS "Visual Studio developer environment not initialized, skipping vs2022_config.cmake")
endif()

# Results:
#   PATH_LIST / PATH_STRING
#   INCLUDE_LIST / INCLUDE_STRING
#   LIB_LIST / LIB_STRING

# Optional: export to the environment for tools launched by CMake
# set(ENV{Path}    "${PATH_STRING}")
# set(ENV{INCLUDE} "${INCLUDE_STRING}")
# set(ENV{LIB}     "${LIB_STRING}")

# Optional: integrate with CMake search variables
# list(PREPEND CMAKE_PREFIX_PATH ${PATH_LIST})
# list(PREPEND CMAKE_PROGRAM_PATH ${PATH_LIST})
# list(PREPEND CMAKE_INCLUDE_PATH ${INCLUDE_LIST})
# list(PREPEND CMAKE_LIBRARY_PATH ${LIB_LIST})

endif() # DETECT_VS2022

set(VS2022_CONFIG_CMAKE_INCLUDED true)
