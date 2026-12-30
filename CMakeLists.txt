# 3.24+: the ENet and OpenAL downloads below use FetchContent's DOWNLOAD_EXTRACT_TIMESTAMP (new
# in 3.24), and FindLua knows Lua 5.4. Visual Studio 2022 and current vcpkg ship a newer CMake.
cmake_minimum_required(VERSION 3.24)

# Release by default. Visual Studio / Xcode (several configurations in one build folder): Release
# is listed first, so the IDE starts on it - but `cmake --build` still needs `--config Release`
# (without it, CMake builds Debug there). Ninja / Makefiles: CMAKE_BUILD_TYPE is Release unless
# you say otherwise (-DCMAKE_BUILD_TYPE=Debug). Applies to a new build folder (these are cached).
if (NOT DEFINED CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_CONFIGURATION_TYPES "Release;RelWithDebInfo;Debug;MinSizeRel" CACHE STRING "Build configurations (Release first)")
endif()
if (NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type (Release, Debug, RelWithDebInfo, MinSizeRel)" FORCE)
endif()

project(BlockSmith C CXX)   # the BlockSmith engine

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_STANDARD 11)

# source/main.cpp and source/EngineLua.cpp have thousands of sol2 bindings; MSVC needs /bigobj for that many sections
if (MSVC)
    add_compile_options($<$<COMPILE_LANGUAGE:CXX>:/bigobj>)
endif()

# Server-only builds (e.g. a headless Linux box): only BlockSmithServer, without the game's
# graphics, window, sound and JSON libraries. Off by default: both targets, as before.
#   cmake -B build -DBLOCKSMITH_SERVER_ONLY=ON
#   cmake --build build --config Release --target BlockSmithServer
option(BLOCKSMITH_SERVER_ONLY "Build only the dedicated server (no OpenGL/glfw3/OpenAL needed)" OFF)
if (BLOCKSMITH_SERVER_ONLY)
    message(STATUS "BlockSmith: server-only build (BlockSmithServer only; the game is not built)")
endif()

# Find vcpkg packages (the game alone needs OpenGL, glfw3 and nlohmann_json)
if (NOT BLOCKSMITH_SERVER_ONLY)
    find_package(OpenGL REQUIRED)
    find_package(glfw3 CONFIG REQUIRED)
    find_package(nlohmann_json CONFIG REQUIRED)
endif()
find_package(glm CONFIG REQUIRED)
find_package(sol2 CONFIG REQUIRED)
find_package(unofficial-sodium CONFIG QUIET)
if (TARGET unofficial-sodium::sodium)
    set(BLOCKSMITH_SODIUM_TARGET unofficial-sodium::sodium)
else()
    find_path(SODIUM_INCLUDE_DIR sodium.h REQUIRED)
    find_library(SODIUM_LIBRARY NAMES sodium libsodium REQUIRED)
    add_library(blocksmith_sodium UNKNOWN IMPORTED)
    set_target_properties(blocksmith_sodium PROPERTIES
        IMPORTED_LOCATION "${SODIUM_LIBRARY}"
        INTERFACE_INCLUDE_DIRECTORIES "${SODIUM_INCLUDE_DIR}"
    )
    set(BLOCKSMITH_SODIUM_TARGET blocksmith_sodium)
endif()

# Lua: BlockSmith is built on Lua 5.4. sol2, which binds the engine to Lua, doesn't support 5.5, and
# mods written for 5.4 can fail to load there. vcpkg's "lua" package has moved on to 5.5, so on Windows
# the engine downloads Lua 5.4.8 and builds it itself (the same way as ENet below). Linux and macOS use
# the system's 5.4 if there is one; -DBLOCKSMITH_BUNDLED_LUA=ON builds the engine's own there as well.
if (WIN32)
    set(BLOCKSMITH_BUNDLED_LUA_DEFAULT ON)
else()
    set(BLOCKSMITH_BUNDLED_LUA_DEFAULT OFF)
endif()
option(BLOCKSMITH_BUNDLED_LUA "Build Lua 5.4 as part of BlockSmith" ${BLOCKSMITH_BUNDLED_LUA_DEFAULT})
if (NOT BLOCKSMITH_BUNDLED_LUA)
    find_package(Lua 5.4 QUIET)
endif()
if (NOT BLOCKSMITH_BUNDLED_LUA AND Lua_FOUND AND LUA_VERSION_STRING MATCHES "^5\\.4")
    add_library(voxel_lua IMPORTED INTERFACE)
    target_include_directories(voxel_lua INTERFACE ${LUA_INCLUDE_DIR})
    target_link_libraries(voxel_lua INTERFACE ${LUA_LIBRARIES})
    set(VOXEL_LUA_TARGET voxel_lua)
else()
    include(FetchContent)
    FetchContent_Declare(blocksmith_lua54
        URL https://codeload.github.com/lua/lua/tar.gz/refs/tags/v5.4.8
        URL_HASH SHA256=d85b70a65f43c5d2254944d58d625e822c8e2e10d9c6a3bd9b5b657e46376a19
        DOWNLOAD_NAME lua-5.4.8.tar.gz
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE)
    FetchContent_MakeAvailable(blocksmith_lua54)     # (Lua has no CMakeLists.txt: this only unpacks it)
    file(GLOB BLOCKSMITH_LUA_SOURCES "${blocksmith_lua54_SOURCE_DIR}/*.c")
    list(FILTER BLOCKSMITH_LUA_SOURCES EXCLUDE REGEX "/(lua|onelua|ltests)\\.c$")
    # The headers on their own, with the C++ wrapper the release archive would have (lua.hpp)
    set(BLOCKSMITH_LUA_INCLUDE "${CMAKE_BINARY_DIR}/lua54/include")
    foreach(header lua.h luaconf.h lualib.h lauxlib.h)
        configure_file("${blocksmith_lua54_SOURCE_DIR}/${header}" "${BLOCKSMITH_LUA_INCLUDE}/${header}" COPYONLY)
    endforeach()
    file(WRITE "${BLOCKSMITH_LUA_INCLUDE}/lua.hpp"
         "extern \"C\" {\n#include \"lua.h\"\n#include \"lualib.h\"\n#include \"lauxlib.h\"\n}\n")
    add_library(blocksmith_lua STATIC ${BLOCKSMITH_LUA_SOURCES})
    # BEFORE: ahead of any other lua.h on the include path (vcpkg's installed 5.5, say)
    target_include_directories(blocksmith_lua BEFORE PUBLIC "${BLOCKSMITH_LUA_INCLUDE}")
    if (UNIX)
        if (APPLE)
            target_compile_definitions(blocksmith_lua PRIVATE LUA_USE_MACOSX)
        else()
            target_compile_definitions(blocksmith_lua PRIVATE LUA_USE_LINUX)
        endif()
        target_link_libraries(blocksmith_lua PUBLIC m ${CMAKE_DL_LIBS})
    endif()
    set(VOXEL_LUA_TARGET blocksmith_lua)
    message(STATUS "BlockSmith: building its own Lua 5.4.8")
endif()

# ENet (multiplayer networking) - downloaded and built automatically the first time
# CMake configures. ENet's own CMakeLists is old, so tell newer CMake versions to accept it.
include(FetchContent)
set(CMAKE_POLICY_VERSION_MINIMUM 3.5)
FetchContent_Declare(enet
    URL https://github.com/lsalzman/enet/archive/refs/tags/v1.3.18.tar.gz
    DOWNLOAD_EXTRACT_TIMESTAMP TRUE
)
FetchContent_MakeAvailable(enet)

# ---------------------------------------------------------------------------
# BlockSmith: the game (skipped in server-only builds)
# ---------------------------------------------------------------------------
if (NOT BLOCKSMITH_SERVER_ONLY)

# OpenAL Soft (sound), the first of:
#   1. vcpkg's openal-soft (Windows)
#   2. the system's OpenAL (Linux / BSD package, e.g. libopenal-dev, openal-soft, openal)
#   3. downloaded and built the first time CMake configures, like ENet
# -DBLOCKSMITH_BUNDLED_OPENAL=ON skips 2 and always builds it.
option(BLOCKSMITH_BUNDLED_OPENAL "Always download and build OpenAL Soft, even if the system has OpenAL" OFF)
find_package(OpenAL CONFIG QUIET)
if (NOT TARGET OpenAL::OpenAL AND NOT BLOCKSMITH_BUNDLED_OPENAL AND NOT WIN32 AND NOT APPLE)
    # (not on macOS: its OpenAL.framework has <OpenAL/al.h>, the game includes <AL/al.h>)
    find_package(OpenAL MODULE QUIET)
    if (OPENAL_FOUND)
        if (NOT TARGET OpenAL::OpenAL)        # (CMake older than 3.25 makes no target)
            add_library(OpenAL::OpenAL INTERFACE IMPORTED)
            set_target_properties(OpenAL::OpenAL PROPERTIES
                INTERFACE_LINK_LIBRARIES "${OPENAL_LIBRARY}"
                INTERFACE_INCLUDE_DIRECTORIES "${OPENAL_INCLUDE_DIR}")
        endif()
        # OPENAL_INCLUDE_DIR is usually .../include/AL; the game includes <AL/al.h>, so the
        # folder above it is needed too (/usr/local/include on the BSDs isn't searched by default)
        get_filename_component(_openal_parent "${OPENAL_INCLUDE_DIR}" DIRECTORY)
        set_property(TARGET OpenAL::OpenAL APPEND PROPERTY INTERFACE_INCLUDE_DIRECTORIES "${_openal_parent}")
        message(STATUS "Sound: the system's OpenAL (${OPENAL_LIBRARY})")
    endif()
endif()
if (TARGET OpenAL::OpenAL)
    if (NOT OPENAL_FOUND)
        message(STATUS "Sound: OpenAL from vcpkg")
    endif()
else()
    message(STATUS "Sound: downloading OpenAL Soft")
    # No built-in HRTF data: the game doesn't use HRTF, and its rule depends on a file with a
    # space in its name ("Default HRTF.mhr") that BSD make can't handle
    set(ALSOFT_EMBED_HRTF_DATA OFF CACHE BOOL "" FORCE)
    set(ALSOFT_UTILS OFF CACHE BOOL "" FORCE)
    set(ALSOFT_EXAMPLES OFF CACHE BOOL "" FORCE)
    set(ALSOFT_TESTS OFF CACHE BOOL "" FORCE)
    set(ALSOFT_INSTALL OFF CACHE BOOL "" FORCE)
    set(ALSOFT_INSTALL_CONFIG OFF CACHE BOOL "" FORCE)
    set(ALSOFT_INSTALL_HRTF_DATA OFF CACHE BOOL "" FORCE)
    set(ALSOFT_INSTALL_AMBDEC_PRESETS OFF CACHE BOOL "" FORCE)
    FetchContent_Declare(openal
        URL https://github.com/kcat/openal-soft/archive/refs/tags/1.24.3.tar.gz
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
    FetchContent_MakeAvailable(openal)
endif()

add_library(stb IMPORTED INTERFACE)
add_library(unofficial::stb ALIAS stb)

target_include_directories(stb INTERFACE "${CMAKE_CURRENT_LIST_DIR}/libs")

# Engine modules: every api/modules/*.cpp registers its own Lua functions (api/ModApi.h)
file(GLOB BLOCKSMITH_API_MODULES CONFIGURE_DEPENDS "${CMAKE_CURRENT_LIST_DIR}/api/modules/*.cpp")

add_executable(BlockSmith
    source/main.cpp
    source/EngineLua.cpp
    api/Region.cpp
    api/ModApi.cpp
    ${BLOCKSMITH_API_MODULES}
    source/Diagnostics.cpp
    source/Player.cpp
    source/World.cpp
    source/ChunkMesh.cpp
    source/Block.cpp
    source/Hotbar.cpp
    source/PauseMenu.cpp
    source/FontRenderer.cpp
    source/ParticleSystem.cpp
    source/Lighting.cpp
    source/Lighting.h
    source/Skybox.cpp
    source/Skybox.h
    source/CaveGenerator.cpp
    source/CaveGenerator.h
    source/Model.cpp
    source/VoxelVolume.cpp
    source/Spotlights.cpp
    api/Mirrors.cpp
    source/GpuCheck.cpp
    source/Bloom.cpp
    source/BlockSmithShaders.cpp
    source/ShaderCompile.cpp
    source/SunShafts.cpp
    source/UdpInput.cpp
    source/Model.h
    source/ChatSystem.cpp
    source/WebLink.cpp
    source/WebLink.h
    source/ChatSystem.h
    source/MainMenu.cpp
    source/MainMenu.h
    source/Clouds.cpp
    source/Clouds.h
    source/Fog.h
    source/Fog.cpp
    source/Inventory.cpp
    source/Inventory.h
    source/WorldRenderer.cpp
    source/WorldRenderer.h
    source/ChunkData.cpp
    source/ChunkData.h
    source/Light.cpp
    source/Light.h
    source/FirstPerson.cpp
    source/FirstPerson.h
    api/ClientMods.cpp
    api/ClientMods.h
    source/ClientModRules.h
    source/ChunkGenerator.cpp
    source/ChunkGenerator.h
    api/Fluids.cpp
    api/Fluids.h
    source/WeatherEffects.cpp
    source/WeatherEffects.h
    server/Firewall.cpp
    source/Audio.cpp
    source/Audio.h
    source/StbVorbis.cpp
    source/Net.cpp
    source/Entities.cpp
    source/BlockModifiers.cpp
    source/BlockModifiers.h
    source/Entities.h
    source/EntityLua.h
    source/Net.h
    source/RemoteContent.cpp
    source/RemoteContent.h
    source/PlayerMovement.cpp
    source/PlayerMovement.h
    source/BlockDefs.cpp
    source/BlockDefs.h
    source/PlayerAvatars.cpp
    source/PlayerAvatars.h
    deps/glad.c
)

target_include_directories(BlockSmith PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/source
    ${CMAKE_CURRENT_SOURCE_DIR}/api
    ${CMAKE_CURRENT_SOURCE_DIR}/deps
    ${enet_SOURCE_DIR}/include
)

# glslang (Khronos' shader compiler): compiles shader packs for the Vulkan renderer while the game runs.
# Downloaded and built the first time CMake configures, like ENet. -DBLOCKSMITH_SHADER_COMPILER=OFF leaves
# it out: shader packs then work on OpenGL only.
option(BLOCKSMITH_SHADER_COMPILER "Build glslang in, so shader packs work on Vulkan" ON)
if (BLOCKSMITH_SHADER_COMPILER)
    set(ENABLE_OPT OFF CACHE BOOL "" FORCE)
    set(ENABLE_HLSL OFF CACHE BOOL "" FORCE)
    set(ENABLE_SPVREMAPPER OFF CACHE BOOL "" FORCE)
    set(ENABLE_GLSLANG_BINARIES OFF CACHE BOOL "" FORCE)
    set(GLSLANG_TESTS OFF CACHE BOOL "" FORCE)
    set(GLSLANG_ENABLE_INSTALL OFF CACHE BOOL "" FORCE)
    set(BUILD_EXTERNAL OFF CACHE BOOL "" FORCE)
    set(_bs_shared ${BUILD_SHARED_LIBS})
    set(BUILD_SHARED_LIBS OFF)
    FetchContent_Declare(glslang
        URL https://github.com/KhronosGroup/glslang/archive/refs/tags/16.0.0.tar.gz
        URL_HASH SHA256=172385478520335147d3b03a1587424af0935398184095f24beab128a254ecc7
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
    FetchContent_MakeAvailable(glslang)
    set(BUILD_SHARED_LIBS ${_bs_shared})
    target_link_libraries(BlockSmith PRIVATE glslang::glslang glslang::SPIRV glslang::glslang-default-resource-limits)
    target_compile_definitions(BlockSmith PRIVATE BLOCKSMITH_HAS_GLSLANG=1)
endif()

target_link_libraries(BlockSmith PRIVATE
    glfw
    glm::glm
    sol2::sol2
    nlohmann_json::nlohmann_json
    OpenGL::GL
    ${CMAKE_DL_LIBS}
    unofficial::stb
    ${VOXEL_LUA_TARGET}
    enet
    ${BLOCKSMITH_SODIUM_TARGET}
    OpenAL::OpenAL
)

# The BlockSmith icon on the .exe files (icons/blocksmith.ico, via BlockSmith.rc)
if (WIN32)
    target_sources(BlockSmith PRIVATE BlockSmith.rc)
endif()

# OpenAL Soft is a DLL on Windows: put it next to BlockSmith.exe so the game finds it
if (WIN32 AND TARGET OpenAL)
    add_custom_command(TARGET BlockSmith POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different $<TARGET_FILE:OpenAL> $<TARGET_FILE_DIR:BlockSmith>)
endif()

# ENet needs the Windows socket and timer libraries
if (WIN32)
    target_link_libraries(BlockSmith PRIVATE ws2_32 winmm shell32)
endif()


endif()   # NOT BLOCKSMITH_SERVER_ONLY (the game)

# ---------------------------------------------------------------------------
# BlockSmithServer: the dedicated (headless) server. No window, no graphics -
# just the world, the mods and the networking.
# Build it with:  cmake --build build --config Release --target BlockSmithServer
# ---------------------------------------------------------------------------
# ---------------------------------------------------------------------------
# Build info: the git commit, stamped into generated/BuildInfo.h on every build (Version.h reads
# it; the server prints it). Override with -DBLOCKSMITH_COMMIT=<hash> or the environment variable.
# ---------------------------------------------------------------------------
set(BLOCKSMITH_COMMIT "" CACHE STRING "Commit hash to stamp into the build (empty: ask git)")
set(BLOCKSMITH_GENERATED_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated")
# The stamping script is written into the build folder from here, so nothing outside this file is
# needed. It runs on every build (so the hash is never stale) and only rewrites BuildInfo.h when
# the commit changed (so nothing recompiles needlessly). No git, or not a git checkout: "unknown".
#   cmake -DSRC=<source dir> -DOUT=<header> [-DCOMMIT=<hash>] -P BuildInfo.cmake
set(BLOCKSMITH_BUILDINFO_SCRIPT "${CMAKE_CURRENT_BINARY_DIR}/BuildInfo.cmake")
file(WRITE "${BLOCKSMITH_BUILDINFO_SCRIPT}" [==[
set(commit "${COMMIT}")
if (commit STREQUAL "" AND DEFINED ENV{BLOCKSMITH_COMMIT})
    set(commit "$ENV{BLOCKSMITH_COMMIT}")
endif()
set(dirty "")
if (commit STREQUAL "")
    find_package(Git QUIET)
    if (GIT_FOUND)
        execute_process(COMMAND "${GIT_EXECUTABLE}" rev-parse --short=10 HEAD
                        WORKING_DIRECTORY "${SRC}" OUTPUT_VARIABLE commit
                        OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET RESULT_VARIABLE rc)
        if (NOT rc EQUAL 0)
            set(commit "")
        else()
            # uncommitted changes in tracked files: "-dirty"
            execute_process(COMMAND "${GIT_EXECUTABLE}" diff --quiet HEAD --
                            WORKING_DIRECTORY "${SRC}" RESULT_VARIABLE drc ERROR_QUIET)
            if (drc EQUAL 1)
                set(dirty "-dirty")
            endif()
        endif()
    endif()
endif()
if (commit STREQUAL "")
    set(commit "unknown")
endif()
# Only letters, digits, '-' and '.' go into the header
string(REGEX REPLACE "[^A-Za-z0-9.-]" "" commit "${commit}")

set(text "// Generated on each build (CMakeLists.txt: blocksmith_buildinfo) - don't edit.\n#pragma once\n#define BLOCKSMITH_COMMIT \"${commit}${dirty}\"\n")
set(old "")
if (EXISTS "${OUT}")
    file(READ "${OUT}" old)
endif()
if (NOT old STREQUAL text)
    file(WRITE "${OUT}" "${text}")
endif()
]==])
add_custom_target(blocksmith_buildinfo ALL
    COMMAND ${CMAKE_COMMAND} -DSRC=${CMAKE_CURRENT_SOURCE_DIR}
            -DOUT=${BLOCKSMITH_GENERATED_DIR}/BuildInfo.h -DCOMMIT=${BLOCKSMITH_COMMIT}
            -P ${BLOCKSMITH_BUILDINFO_SCRIPT}
    BYPRODUCTS ${BLOCKSMITH_GENERATED_DIR}/BuildInfo.h
    COMMENT "Stamping the git commit into BuildInfo.h"
    VERBATIM)

add_executable(BlockSmithServer
    server/ServerMain.cpp
    server/ServerLua.cpp                 # the server's Lua setup (split from ServerMain.cpp: each part compiles in less memory)
    server/ServerGlue.cpp                # glue to the heaviest Lua-binding headers (voice chat, mod info, simple map generator)
    api/Region.cpp
    api/ModApi.cpp                       # engine.register_api / has_api / model helpers (the modules that need no window)
    api/modules/mod_apis.cpp
    api/modules/introspection.cpp
    api/modules/model_api.cpp
    source/Diagnostics.cpp
    source/ChunkGenerator.cpp
    api/Fluids.cpp
    source/World.cpp
    source/ChunkData.cpp
    source/Light.cpp
    source/CaveGenerator.cpp
    source/Block.cpp
    source/BlockDefs.cpp
    source/Net.cpp
    source/Entities.cpp
    source/BlockModifiers.cpp
    source/BlockModifiers.h
    source/Entities.h
    source/EntityLua.h
    source/RemoteContent.cpp
    source/PlayerMovement.cpp
)

if (WIN32)
    target_sources(BlockSmithServer PRIVATE BlockSmith.rc)   # same icon for the server .exe
endif()

add_dependencies(BlockSmithServer blocksmith_buildinfo)

# Memory while compiling (small machines: about 4 GB, or a per-process cap such as OpenBSD's 1.5 GB).
# The two biggest files (the Lua bindings make them template-heavy) cost, measured on Linux:
#   server/ServerMain.cpp  GCC 2.4 GB -> 1.8 GB with the settings below; clang about 1.5 GB (no setting needed)
# GCC is told to collect its garbage earlier for these files (a little slower, same code). Other compilers: nothing to set here.
# Building fewer files at once also helps:  cmake --build build -j1   (MSBuild: -- /m:1 /p:CL_MPCount=1)
if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    set_source_files_properties(server/ServerMain.cpp server/ServerLua.cpp server/ServerGlue.cpp source/main.cpp PROPERTIES
        COMPILE_OPTIONS "--param=ggc-min-expand=20;--param=ggc-min-heapsize=131072")
endif()
target_include_directories(BlockSmithServer PRIVATE
    ${BLOCKSMITH_GENERATED_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}
    ${CMAKE_CURRENT_SOURCE_DIR}/source
    ${CMAKE_CURRENT_SOURCE_DIR}/api
    ${CMAKE_CURRENT_SOURCE_DIR}/deps
    ${enet_SOURCE_DIR}/include
)

target_link_libraries(BlockSmithServer PRIVATE
    glm::glm
    sol2::sol2
    ${VOXEL_LUA_TARGET}
    enet
    ${BLOCKSMITH_SODIUM_TARGET}
)

if (WIN32 AND TARGET unofficial-sodium::sodium)
    get_target_property(BLOCKSMITH_SODIUM_LIBRARY unofficial-sodium::sodium IMPORTED_LOCATION_RELEASE)
    if (BLOCKSMITH_SODIUM_LIBRARY)
        get_filename_component(BLOCKSMITH_SODIUM_LIB_DIR "${BLOCKSMITH_SODIUM_LIBRARY}" DIRECTORY)
        get_filename_component(BLOCKSMITH_VCPKG_ROOT "${BLOCKSMITH_SODIUM_LIB_DIR}" DIRECTORY)
        set(BLOCKSMITH_SODIUM_DLL "${BLOCKSMITH_VCPKG_ROOT}/bin/libsodium.dll")
        if (EXISTS "${BLOCKSMITH_SODIUM_DLL}")
            foreach(target BlockSmith BlockSmithServer)
                if (TARGET ${target})
                    add_custom_command(TARGET ${target} POST_BUILD
                        COMMAND ${CMAKE_COMMAND} -E copy_if_different
                            "${BLOCKSMITH_SODIUM_DLL}" "$<TARGET_FILE_DIR:${target}>")
                endif()
            endforeach()
        endif()
    endif()
endif()

if (WIN32)
    target_link_libraries(BlockSmithServer PRIVATE ws2_32 winmm)
endif()

if (NOT WIN32)
    find_package(Threads REQUIRED)
    target_link_libraries(BlockSmithServer PRIVATE Threads::Threads)
endif()

# ---------------------------------------------------------------------------
# Online mod content (RemoteContent.cpp): HTTPS downloads of DATA (JSON, text, pictures, sounds)
# from GitHub and approved sites. Windows: WinHTTP (built in). Elsewhere: libcurl if installed;
# without it the game still builds and remote.* says downloads aren't available.
# ---------------------------------------------------------------------------
# Debug info in release builds too, so traces and crash reports can be turned into file:line
# (addr2line -e <program> <offset>, or a debugger). GCC / Clang: line tables only (-g1, small);
# MSVC: a .pdb next to the .exe, which the Windows traces read by themselves. No effect on speed.
option(BLOCKSMITH_DEBUG_INFO "Keep debug info (file and line numbers) in release builds" ON)
if (BLOCKSMITH_DEBUG_INFO)
    foreach(target BlockSmith BlockSmithServer)
        if (TARGET ${target})
            if (MSVC)
                # /Z7, not /Zi: the debug info goes in each .obj (no shared vc*.pdb that files
                # compiled at the same time fight over - error C1041); the linker still writes
                # the program's .pdb
                target_compile_options(${target} PRIVATE $<$<CONFIG:Release>:/Z7>)
                target_link_options(${target} PRIVATE $<$<CONFIG:Release>:/DEBUG /OPT:REF /OPT:ICF>)
            else()
                target_compile_options(${target} PRIVATE $<$<CONFIG:Release>:-g1>)
            endif()
        endif()
    endforeach()
endif()

# Diagnostics.cpp: warning traces and crash reports name the functions on the stack.
#   Windows: DbgHelp (part of Windows) walks and names the stack.
#   Elsewhere: backtrace() from execinfo.h - in the C library on glibc Linux and macOS, in a
#   separate libexecinfo on musl (Alpine) and the BSDs (FindBacktrace links what's needed). The
#   program's symbols are exported so the frames get names, and dladdr's library linked. With
#   no backtrace() at all the build still works: traces just have no stack.
if (NOT WIN32)
    find_package(Backtrace)
    if (Backtrace_FOUND)
        message(STATUS "BlockSmith: stack traces with ${Backtrace_HEADER}")
    else()
        message(STATUS "BlockSmith: no backtrace() on this system (execinfo.h) - warning traces and crash reports won't show the call stack")
    endif()
endif()
foreach(target BlockSmith BlockSmithServer)
    if (TARGET ${target})
        if (WIN32)
            target_link_libraries(${target} PRIVATE dbghelp)
        else()
            set_target_properties(${target} PROPERTIES ENABLE_EXPORTS ON)
            target_link_libraries(${target} PRIVATE ${CMAKE_DL_LIBS})
            if (Backtrace_FOUND)
                target_include_directories(${target} PRIVATE ${Backtrace_INCLUDE_DIRS})
                target_link_libraries(${target} PRIVATE ${Backtrace_LIBRARIES})
                target_compile_definitions(${target} PRIVATE BLOCKSMITH_BACKTRACE=1)
            else()
                target_compile_definitions(${target} PRIVATE BLOCKSMITH_BACKTRACE=0)
            endif()
        endif()
    endif()
endforeach()

if (TARGET BlockSmith)
    add_dependencies(BlockSmith blocksmith_buildinfo)
    target_include_directories(BlockSmith PRIVATE ${BLOCKSMITH_GENERATED_DIR})
endif()

if (WIN32)
    if (TARGET BlockSmith)
        target_link_libraries(BlockSmith PRIVATE winhttp)
    endif()
    target_link_libraries(BlockSmithServer PRIVATE winhttp)
else()
    find_package(CURL QUIET)
    if (CURL_FOUND)
        message(STATUS "BlockSmith: online mod content uses libcurl")
        foreach(target BlockSmith BlockSmithServer)
            if (TARGET ${target})
                target_link_libraries(${target} PRIVATE CURL::libcurl)
                target_compile_definitions(${target} PRIVATE BLOCKSMITH_HAS_CURL=1)
            endif()
        endforeach()
    else()
        message(STATUS "BlockSmith: libcurl not found - online mod content (remote.*) is disabled in this build")
    endif()
endif()

# Windows: <windows.h> defines min() and max() as macros, which breaks std::max / glm::max in
# any file that ends up including it (through GLFW, the console code...). NOMINMAX turns them off.
if (WIN32)
    foreach(_bs_target BlockSmith BlockSmithServer)
        if (TARGET ${_bs_target})
            target_compile_definitions(${_bs_target} PRIVATE NOMINMAX)
        endif()
    endforeach()
endif()

# A single-game build of the engine: -DBS_PRODUCT=product.conf (cmake/Product.cmake)
include(cmake/Product.cmake)
