// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// ProjectRoot.h: make the game find its folders (games/, mods/, saves/, settings.txt) wherever it is started from.
//
// The engine reads games/, mods/, saves/ and settings.txt relative to the folder it was started in. That is the BlockSmith folder when you
// run ./build/BlockSmith from there, and build/Release on Windows (the code also tries ../../). On Linux and macOS a build lands in build/,
// and starting it from build/ (cd build && ./BlockSmith, or double-clicking it) found mods in ../mods but NOT the games, so the title
// screen listed "Craft & Ruin" (a fallback entry) and Play said "The selected game ('craft_and_ruin') isn't installed."
//
// enterProjectRoot() looks for the folder that holds games/ and mods/, starting where the program was started and where its file is, going up
// at most 4 levels, and makes it the current folder before anything else reads a file. Nothing changes when you already start it from the
// right folder. BLOCKSMITH_ROOT=<folder> forces one.
#pragma once
#include "Vfs.h"   // v44: the game pack
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <string>
#include <vector>

namespace projectroot {

inline bool looksLikeRoot(const std::filesystem::path& dir) {
    std::error_code ec;
    return (bsvfs::active() || vfsfs::is_directory(dir / "games", ec)) && vfsfs::is_directory(dir / "mods", ec);   // (a packed game has no games/ folder on disk)
}

// -> the folder to work in, or empty when none was found (then nothing is changed)
inline std::filesystem::path find(const std::filesystem::path& cwd, const std::filesystem::path& exeDir, const char* forced = nullptr) {
    namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
    std::error_code ec;
    if (forced && *forced) {
        fs::path f = fs::absolute(fs::path(forced), ec);
        return looksLikeRoot(f) ? f.lexically_normal() : fs::path();
    }
    std::vector<fs::path> starts;
    if (!cwd.empty()) starts.push_back(cwd);
    if (!exeDir.empty()) starts.push_back(exeDir);
    for (const fs::path& s : starts) {                  // (each start folder, then its parents: the folder we are in comes first)
        fs::path p = s;
        for (int up = 0; up <= 4; ++up) {
            if (looksLikeRoot(p)) return p.lexically_normal();
            if (!p.has_parent_path() || p.parent_path() == p) break;
            p = p.parent_path();
        }
    }
    return fs::path();
}

inline void enter(const std::filesystem::path& exeDir) {
    namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
    std::error_code ec;
    const fs::path cwd = fs::current_path(ec);
    const fs::path root = find(cwd, exeDir, std::getenv("BLOCKSMITH_ROOT"));
    if (root.empty()) {
        std::cerr << "[Root] Could not find a folder with games/ and mods/ near " << cwd.string()
                  << ": start BlockSmith from its own folder (or set BLOCKSMITH_ROOT)." << std::endl;
        return;
    }
    if (fs::equivalent(root, cwd, ec)) return;
    fs::current_path(root, ec);
    if (ec) { std::cerr << "[Root] Could not enter " << root.string() << ": " << ec.message() << std::endl; return; }
    std::cout << "[Root] Working in " << root.string() << " (started in " << cwd.string() << ")" << std::endl;
}

}  // namespace projectroot
