# SPDX-License-Identifier: LGPL-2.1-or-later
# Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
# Cross-compiling BlockSmith for 64-bit ARM Linux (Raspberry Pi 5 / 4 / 400 / CM5, with a 64-bit OS) from an x86-64 Linux PC.
# See docs/guides/building.md ("Raspberry Pi 5").
#   cmake -S . -B build-arm64 -DCMAKE_TOOLCHAIN_FILE=cmake/toolchain-aarch64-linux.cmake -DCMAKE_BUILD_TYPE=Release
set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR aarch64)
set(CMAKE_C_COMPILER   aarch64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER aarch64-linux-gnu-g++)
# Pi 5 = Cortex-A76, Pi 4 = Cortex-A72: both are happy with generic ARMv8-A code (add -mcpu=cortex-a76 for the Pi 5 only)
set(CMAKE_FIND_ROOT_PATH /usr/aarch64-linux-gnu /usr/lib/aarch64-linux-gnu /usr /usr/local)
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE BOTH)
set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE BOTH)   # (header-only packages - glm, sol2, nlohmann_json - come from the PC's own folders)
set(CMAKE_LIBRARY_ARCHITECTURE aarch64-linux-gnu)
