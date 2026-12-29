// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Player skins: the pictures in the game folder's skins/ folder, the one picked (settings.txt: ui_skin = <name>), importing a PNG
// from anywhere on the computer (a window drop, or engine.import_skin(path)), and a counter that goes up each time the pick changes
// (the game then re-sends the skin to the server and makes a new picture for the model).
// A skin is a small PNG (net::validSkinPng: at most 40000 bytes, 8..256 pixels a side).
#include "EngineCore.h"
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <string>
#include <vector>

namespace skins {

inline int& revision() { static int r = 0; return r; }
inline const char* folder() { return "skins"; }

inline bool nameOk(const std::string& n) {
    if (n.empty() || n.size() > 40) return false;
    for (char ch : n) if (!(std::isalnum(static_cast<unsigned char>(ch)) || ch == '_' || ch == '-')) return false;
    return true;
}
inline std::string current() {
    const auto it = g_Settings.find("ui_skin");
    return it == g_Settings.end() ? std::string() : it->second;
}
// the valid skins in skins/ (names without .png), sorted
inline std::vector<std::string> list() {
    namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
    std::vector<std::string> out;
    std::error_code ec;
    for (const auto& e : fs::directory_iterator(folder(), ec)) {
        if (ec || !e.is_regular_file() || e.path().extension() != ".png") continue;
        const std::string name = e.path().stem().string();
        if (!nameOk(name)) continue;
        bsvfs::ifstream in(e.path(), std::ios::binary);
        std::string bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
        if (net::validSkinPng(bytes)) out.push_back(name);
    }
    std::sort(out.begin(), out.end());
    return out;
}
// pick a skin by name ("" = the game's own). false when there is no such skin.
inline bool select(const std::string& name) {
    if (!name.empty()) {
        const auto all = list();
        if (std::find(all.begin(), all.end(), name) == all.end()) return false;
        g_Settings["ui_skin"] = name;
    } else {
        g_Settings.erase("ui_skin");
    }
    saveSettings();
    ++revision();
    return true;
}
// copy a PNG from `path` into skins/ (named after the file) and return its name; "" and `err` when it is not a usable skin
inline std::string import(const std::string& path, std::string& err) {
    namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
    std::error_code ec;
    bsvfs::ifstream in(fs::path(path), std::ios::binary);
    if (!in) { err = "can't read that file"; return {}; }
    std::string bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    if (!net::validSkinPng(bytes)) { err = "not a usable skin: it must be a PNG of at most 40000 bytes, 8 to 256 pixels a side"; return {}; }
    std::string base;
    for (char ch : fs::path(path).stem().string()) base += (std::isalnum(static_cast<unsigned char>(ch)) || ch == '-') ? ch : '_';
    if (base.empty()) base = "skin";
    if (base.size() > 32) base.resize(32);
    fs::create_directories(folder(), ec);
    std::string name = base;
    for (int i = 2; fs::exists(fs::path(folder()) / (name + ".png"), ec); ++i) name = base + "_" + std::to_string(i);
    std::ofstream out(fs::path(folder()) / (name + ".png"), std::ios::binary);
    if (!out) { err = "can't write into the skins folder"; return {}; }
    out.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
    return name;
}

}   // namespace skins

// set by the window's file drop (main.cpp), read once a frame to call the mods' on_skin_imported(name, err)
inline std::pair<std::string, std::string> g_PendingSkinNotice;
inline bool g_HasSkinNotice = false;
inline std::string g_PendingModPackage;     // a .bsmod dropped on the window (main.cpp), taken by engine.take_dropped_package()
