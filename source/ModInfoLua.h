// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// What Lua can ask about the mods that are running:  engine._mod_info() -> array of
//   { name, path, layer = "base"|"game"|"mod", version, title, author, description, order,
//     depends = { {name=, constraint=, required=}, ... }, problems = { "text", ... } }
// lualib/registry.lua wraps it as the `mods` table (mods.get / list / version / loaded).
// The same code runs in the game and on the dedicated server (ModOrder.h is shared too).
//
// notifyModsLoaded() runs once after every mod file has run: this is the moment a mod that loads BEFORE
// another (a global mod before the game's mods) can finally change what that other mod registered.

#include <filesystem>
#include <iostream>
#include <map>
#include <set>
#include <string>
#include <vector>
#include <sol/sol.hpp>
#include "ModOrder.h"

namespace modinfo {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

struct Info {
    std::string name, path, layer, version, title, author, description;
    std::vector<modorder::Dep> deps;
    std::vector<std::string> problems;
};

inline std::string readKey(const fs::path& folder, const std::string& key) {
    bsvfs::ifstream in(folder / "mod.conf");
    std::string line;
    while (std::getline(in, line)) {
        const auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        if (modorder::trimStr(line.substr(0, eq)) == key) return modorder::trimStr(line.substr(eq + 1));
    }
    return "";
}

// `modFiles` is the final run order (as built by findModFiles / the game's loader)
inline std::vector<Info> collect(const std::vector<fs::path>& modFiles, bool quiet = false) {
    std::vector<Info> out;
    std::set<std::string> seen, initFolders;
    for (const auto& f : modFiles) if (f.filename() == "init.lua") initFolders.insert(f.parent_path().string());
    for (const auto& f : modFiles) {
        const fs::path folder = f.parent_path();
        Info m;
        std::error_code ec;
        const bool hasConf = fs::exists(folder / "mod.conf", ec);
        if (f.filename() == "init.lua") m.name = folder.filename().string();
        else if (initFolders.count(folder.string())) continue;                 // a file inside a mod
        else if (hasConf) m.name = folder.filename().string();
        else m.name = f.stem().string();                                        // single-file mod
        if (!seen.insert(m.name).second) continue;
        m.path = folder.generic_string();
        const std::string gp = fs::absolute(folder, ec).generic_string();
        m.layer = m.name == "base" ? "base" : (gp.find("/games/") != std::string::npos ? "game" : "mod");
        if (readKey(folder, "layer") == "world") m.layer = "world";     // mod.conf: layer = world  (a world pack: overrides win over every other mod)
        m.version = readKey(folder, "version");
        m.title = readKey(folder, "title");
        m.author = readKey(folder, "author");
        m.description = readKey(folder, "description");
        m.deps = modorder::readDepList(folder);
        out.push_back(std::move(m));
    }
    // version problems, now that every mod's version is known
    std::map<std::string, size_t> byName;
    for (size_t i = 0; i < out.size(); ++i) byName[out[i].name] = i;
    for (const auto& [old, by] : modorder::replaced()) { const auto it = byName.find(by); if (it != byName.end()) byName[old] = it->second; }
    for (auto& m : out) {
        for (const auto& d : m.deps) {
            if (d.name == "engine") {                  // the engine's own version
                const std::string ev = modorder::engineVersionNumber();
                if (!d.constraint.empty() && !modorder::versionSatisfies(ev, d.constraint)) m.problems.push_back("wants engine " + d.constraint + ", this is " + ev);
                continue;
            }
            const auto it = byName.find(d.name);
            if (it == byName.end()) {
                if (d.required) m.problems.push_back("needs '" + d.name + "', which is not installed (or is switched off)");
                continue;
            }
            const std::string& have = out[it->second].version;
            if (d.constraint.empty()) continue;
            if (have.empty()) {
                m.problems.push_back("wants " + d.name + " " + d.constraint + ", but " + d.name + " has no version in its mod.conf");
            } else if (!modorder::versionSatisfies(have, d.constraint)) {
                m.problems.push_back("wants " + d.name + " " + d.constraint + ", found " + have);
            }
        }
        if (!quiet) for (const auto& p : m.problems) std::cout << "[Mod] " << m.name << " " << p << std::endl;
    }
    return out;
}

inline void install(sol::state& lua, const std::vector<fs::path>& modFiles, bool quiet = false) {
    auto infos = std::make_shared<std::vector<Info>>(collect(modFiles, quiet));
    sol::table engine = lua["engine"];
    engine["_mod_info"] = [&lua, infos]() {
        sol::table list = lua.create_table();
        int order = 0;
        for (const auto& m : *infos) {
            sol::table t = lua.create_table();
            t["name"] = m.name; t["path"] = m.path; t["layer"] = m.layer; t["version"] = m.version;
            t["title"] = m.title; t["author"] = m.author; t["replaces"] = modorder::confValue(fs::path(m.path), "replaces"); t["description"] = m.description; t["order"] = ++order;
            sol::table deps = lua.create_table();
            for (const auto& d : m.deps) {
                sol::table dt = lua.create_table();
                dt["name"] = d.name; dt["constraint"] = d.constraint; dt["required"] = d.required;
                deps.add(dt);
            }
            t["depends"] = deps;
            sol::table pr = lua.create_table();
            for (const auto& p : m.problems) pr.add(p);
            t["problems"] = pr;
            list.add(t);
        }
        return list;
    };
}

// After the last mod file ran
inline void notifyModsLoaded(sol::state& lua) {
    try {
        sol::object reg = lua["registry"];
        if (reg.is<sol::table>()) {
            sol::function f = reg.as<sol::table>()["_mods_loaded"];
            if (f.valid()) f();
        }
        sol::object g = lua["on_mods_loaded"];
        if (g.is<sol::function>()) g.as<sol::function>()();
    } catch (const std::exception& e) {
        std::cerr << "[Mod] on_mods_loaded failed: " << e.what() << std::endl;
        try {   // (the game shows it on the loading screen; the server has no such function)
            sol::object r = lua["engine"]["report_load_problem"];
            if (r.is<sol::function>()) r.as<sol::function>()("on_mods_loaded", e.what());
        } catch (...) {}
    }
}

}  // namespace modinfo
