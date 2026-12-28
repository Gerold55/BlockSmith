// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A "product build": the engine built to run ONE game, with features switched off for good. The values come from a
// product.conf given to CMake (-DBS_PRODUCT=path); without one everything here is the normal BlockSmith.
// See docs/guides/product_build.md.
#include <cstdlib>
#include <filesystem>
#include <string>
#include <system_error>

#if defined(BS_PRODUCT_BUILD)
#include "ProductConfig.h"       // written by CMake from the product.conf
#else
namespace product {
inline constexpr bool kBuild = false;
inline constexpr const char* kGame = "";
inline constexpr const char* kTitle = "BlockSmith";
inline constexpr const char* kId = "";
inline constexpr const char* kVersion = "";
inline constexpr bool kMods = true, kClientMods = true, kOnline = true, kTexturePacks = true, kShaderPacks = true,
                      kMultiplayer = true;
}
#endif

namespace product {

// What two copies must share to talk to each other ("" for BlockSmith itself)
inline std::string networkTag() {
    if (!kBuild) return std::string();
    return std::string(kId) + ":" + kVersion;
}

// A product runs from the folder its .exe is in, wherever it was started from
inline void enterExeFolder(const char* argv0) {
    if (!kBuild) return;
    std::error_code ec;
    std::filesystem::path exe;
#if !defined(_WIN32)
    exe = std::filesystem::read_symlink("/proc/self/exe", ec);
#endif
    if (exe.empty() && argv0) exe = std::filesystem::absolute(std::filesystem::path(argv0), ec);
    if (!exe.empty()) std::filesystem::current_path(exe.parent_path(), ec);
}

// Folders a product reads only from inside its own .exe: a loose copy beside it is ignored
inline bool sealedFolder(const std::string& top) {
    if (!kBuild) return false;
    return top == "games" || top == "lualib" || (!kMods && top == "mods") || (!kClientMods && top == "clientmods") ||
           (!kTexturePacks && top == "texturepacks") || (!kShaderPacks && top == "shaderpacks");
}

}  // namespace product
