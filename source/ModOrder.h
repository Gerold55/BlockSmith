// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
#include "Version.h"   // v59: depends = engine >= 0.1
// The order mods run in, the same in the game and on the dedicated server:
//   1. global mods (mods/) before the game's mods (games/<game>/mods/)
//   2. inside each, alphabetically by folder name (any capitals), not in whatever order the
//      file system happens to list them
//   3. a mod whose mod.conf says `depends = a, b` (or `optional_depends = ...`) runs after
//      those mods, wherever they are
// Mods chain hooks (local previous = on_update ...), so a fixed order means the same mod
// always gets the last word, on every PC.

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <vector>

namespace modorder {

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

inline std::string lower(std::string s) {
    for (char& c : s) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return s;
}

// Sorts the files found in one mods folder (from `start` to the end) alphabetically.
inline void sortRoot(std::vector<fs::path>& files, size_t start) {
    if (start >= files.size()) return;
    std::stable_sort(files.begin() + static_cast<std::ptrdiff_t>(start), files.end(),
                     [](const fs::path& a, const fs::path& b) {
                         return lower(a.generic_string()) < lower(b.generic_string());
                     });
}

// One entry of a depends / optional_depends list: a mod name, and (optionally) the versions it needs.
//   depends = base >= 1.2, farming, doors < 3        (commas separate mods; a version test follows the name)
//   depends = a b c                                  (Luanti style: spaces separate names when there is no version test)
struct Dep {
    std::string name;
    std::string constraint;   // "" or e.g. ">= 1.2" or ">= 1.2 < 2"
    bool required = false;
};

inline std::string trimStr(std::string s) {
    const auto a = s.find_first_not_of(" \t\r\n");
    if (a == std::string::npos) return "";
    const auto b = s.find_last_not_of(" \t\r\n");
    return s.substr(a, b - a + 1);
}

// "base >= 1.2, a b" -> { {base, ">= 1.2"}, {a}, {b} }.  A trailing '?' on a name is accepted and ignored.
inline std::vector<Dep> parseDeps(const std::string& s, bool required) {
    std::vector<Dep> out;
    std::stringstream parts(s);
    std::string piece;
    while (std::getline(parts, piece, ',')) {
        piece = trimStr(piece);
        if (piece.empty()) continue;
        const bool hasTest = piece.find_first_of("<>=") != std::string::npos;
        if (!hasTest) {                               // plain names, space separated
            std::stringstream names(piece);
            std::string n;
            while (names >> n) {
                while (!n.empty() && n.back() == '?') n.pop_back();
                if (!n.empty()) out.push_back({ n, "", required });
            }
            continue;
        }
        const auto cut = piece.find_first_of(" \t<>=");
        Dep d;
        d.name = piece.substr(0, cut);
        d.constraint = trimStr(piece.substr(cut));
        d.required = required;
        while (!d.name.empty() && d.name.back() == '?') d.name.pop_back();
        if (!d.name.empty()) out.push_back(d);
    }
    return out;
}

// "a, b c" -> { "a", "b", "c" }   (names only)
inline std::vector<std::string> splitList(const std::string& s) {
    std::vector<std::string> out;
    for (const auto& d : parseDeps(s, false)) out.push_back(d.name);
    return out;
}

// Compares dotted versions numerically: 1.10 > 1.9, 1.2 == 1.2.0. Non-numeric parts compare as text.
inline int compareVersions(const std::string& a, const std::string& b) {
    auto split = [](const std::string& v) {
        std::vector<std::string> p;
        std::stringstream ss(v);
        std::string x;
        while (std::getline(ss, x, '.')) p.push_back(x);
        while (!p.empty() && (p.back() == "0" || p.back().empty())) p.pop_back();
        return p;
    };
    const auto pa = split(a), pb = split(b);
    for (size_t i = 0; i < std::max(pa.size(), pb.size()); ++i) {
        const std::string x = i < pa.size() ? pa[i] : "0", y = i < pb.size() ? pb[i] : "0";
        const bool nx = !x.empty() && std::all_of(x.begin(), x.end(), ::isdigit);
        const bool ny = !y.empty() && std::all_of(y.begin(), y.end(), ::isdigit);
        int c;
        if (nx && ny) { const long long lx = std::stoll(x), ly = std::stoll(y); c = lx < ly ? -1 : (lx > ly ? 1 : 0); }
        else c = x < y ? -1 : (x > y ? 1 : 0);
        if (c) return c;
    }
    return 0;
}

// Does `have` meet ">= 1.2 < 2" ?  (every test must hold; an empty constraint always holds)
inline bool versionSatisfies(const std::string& have, const std::string& constraint) {
    std::stringstream ss(constraint);
    std::string tok;
    std::vector<std::string> toks;
    while (ss >> tok) toks.push_back(tok);
    for (size_t i = 0; i < toks.size(); ++i) {
        std::string op = toks[i], ver;
        size_t k = 0;
        while (k < op.size() && (op[k] == '<' || op[k] == '>' || op[k] == '=')) ++k;
        ver = op.substr(k);
        op = op.substr(0, k);
        if (ver.empty() && i + 1 < toks.size()) ver = toks[++i];
        if (op.empty()) op = "=";
        if (ver.empty()) continue;
        const int c = compareVersions(have, ver);
        const bool ok = (op == ">=" && c >= 0) || (op == "<=" && c <= 0) || (op == ">" && c > 0) ||
                        (op == "<" && c < 0) || ((op == "=" || op == "==") && c == 0);
        if (!ok) return false;
    }
    return true;
}

// Every dependency a mod folder's mod.conf lists, with version tests
inline std::vector<Dep> readDepList(const fs::path& modFolder) {
    std::vector<Dep> all;
    bsvfs::ifstream in(modFolder / "mod.conf");
    std::string line;
    while (std::getline(in, line)) {
        const auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        const std::string key = trimStr(line.substr(0, eq));
        if (key != "depends" && key != "optional_depends") continue;
        for (const auto& d : parseDeps(line.substr(eq + 1), key == "depends")) all.push_back(d);
    }
    return all;
}

// depends + optional_depends from a mod folder's mod.conf (names only)
inline std::vector<std::string> readDepends(const fs::path& modFolder, std::vector<std::string>* required = nullptr) {
    std::vector<std::string> all;
    for (const auto& d : readDepList(modFolder)) {
        all.push_back(d.name);
        if (required && d.required) required->push_back(d.name);
    }
    return all;
}

// A mod that says `strict_depends = true` in its mod.conf is not run when something it needs (depends = ..., with its version tests, or
// `engine >= x`) is missing or too old; mods that are strict and need THAT mod go too. Mods without strict_depends load as before.
inline std::string confValue(const fs::path& folder, const std::string& key) {
    bsvfs::ifstream in(folder / "mod.conf");
    std::string line;
    while (std::getline(in, line)) {
        const auto eq = line.find('=');
        if (eq == std::string::npos) continue;
        if (trimStr(line.substr(0, eq)) == key) return trimStr(line.substr(eq + 1));
    }
    return "";
}

// The running engine's version as numbers ("0.1-alpha" -> "0.1"), for `depends = engine >= 0.1`
inline std::string engineVersionNumber() {
    std::string v = BLOCKSMITH_VERSION, out;
    for (char c : v) { if (std::isdigit(static_cast<unsigned char>(c)) || c == '.') out += c; else break; }
    return out;
}

inline std::map<std::string, std::string>& replaced() {     // the replaced mod -> the mod standing in for it
    static std::map<std::string, std::string> r;
    return r;
}

inline void dropUnmet(std::vector<fs::path>& files) {
    for (int round = 0; round < 64; ++round) {
        std::map<std::string, std::string> have;             // installed mod -> version
        for (const auto& f : files)
            if (f.filename() == "init.lua") have.emplace(f.parent_path().filename().string(), confValue(f.parent_path(), "version"));
        for (const auto& [old, by] : replaced()) { const auto it = have.find(by); if (it != have.end()) have[old] = it->second; }
        bool changed = false;
        for (size_t i = 0; i < files.size(); ++i) {
            if (files[i].filename() != "init.lua") continue;
            const fs::path folder = files[i].parent_path();
            const std::string v = lower(confValue(folder, "strict_depends"));
            if (v != "true" && v != "yes" && v != "1") continue;
            std::string why;
            for (const auto& d : readDepList(folder)) {
                if (!d.required) continue;
                std::string got;
                if (d.name == "engine") got = engineVersionNumber();
                else {
                    const auto it = have.find(d.name);
                    if (it == have.end()) { why = "needs '" + d.name + "', which is not installed (or is switched off)"; break; }
                    got = it->second;
                }
                if (d.constraint.empty()) continue;
                if (got.empty()) { why = "wants " + d.name + " " + d.constraint + ", but " + d.name + " has no version in its mod.conf"; break; }
                if (!versionSatisfies(got, d.constraint)) { why = "wants " + d.name + " " + d.constraint + ", found " + got; break; }
            }
            if (why.empty()) continue;
            std::cout << "[Mod] " << folder.filename().string() << " is not loaded: it " << why << std::endl;
            files.erase(files.begin() + static_cast<std::ptrdiff_t>(i));
            changed = true;
            break;                                           // (the others may have needed it: look again)
        }
        if (!changed) return;
    }
}

// A mod that says `replaces = mcl_inventory` (a comma list) in its mod.conf stands in for those mods: they are not run, it runs
// where they would have, and whoever depends on them depends on it. So an add-on in mods/ can replace any part of a game.
// (`base`, the engine's own screens and libraries, can't be replaced.)
inline bool insideFolder(const fs::path& file, const fs::path& folder) {
    for (fs::path p = file.parent_path(); !p.empty(); p = p.parent_path()) {
        if (p == folder) return true;
        if (p == p.parent_path()) break;
    }
    return false;
}
inline void applyReplaces(std::vector<fs::path>& files) {
    replaced().clear();
    std::vector<std::pair<fs::path, std::vector<std::string>>> claims;      // (the replacing mod's folder, what it replaces)
    for (const auto& f : files) {
        if (f.filename() != "init.lua") continue;
        const auto names = splitList(confValue(f.parent_path(), "replaces"));
        if (!names.empty()) claims.emplace_back(f.parent_path(), names);
    }
    for (const auto& [folder, names] : claims) {
        const std::string mine = folder.filename().string();
        for (const auto& name : names) {
            if (name == "base") { std::cout << "[Mod] " << mine << ": 'base' can't be replaced" << std::endl; continue; }
            if (name == mine) continue;
            const auto taken = replaced().find(name);
            if (taken != replaced().end()) {
                std::cout << "[Mod] " << mine << " also replaces '" << name << "', but " << taken->second << " already does" << std::endl;
                continue;
            }
            fs::path target;
            for (const auto& f : files)
                if (f.filename() == "init.lua" && f.parent_path().filename().string() == name) { target = f.parent_path(); break; }
            if (target.empty()) { std::cout << "[Mod] " << mine << " replaces '" << name << "', which isn't here" << std::endl; continue; }
            // take the replacing mod's files out, and put them where the replaced mod's were
            std::vector<fs::path> moved, rest;
            for (const auto& f : files) (insideFolder(f, folder) ? moved : rest).push_back(f);
            files.clear();
            bool placed = false;
            for (const auto& f : rest) {
                if (!insideFolder(f, target)) { files.push_back(f); continue; }
                if (!placed) { files.insert(files.end(), moved.begin(), moved.end()); placed = true; }
            }
            replaced()[name] = mine;
            std::cout << "[Mod] " << mine << " replaces " << name << std::endl;
        }
    }
}

// Moves each mod's init.lua after the init.lua of the mods it depends on. Mods with no
// dependencies keep their place; loose .lua files are not moved. Missing dependencies and
// loops are reported in the console. A loop (b needs c, c needs b) can't be ordered: its
// members load together, in their usual order, as soon as everything else they need has
// loaded - and mods that depend on the loop (a needs b) still load after it.
inline void applyDepends(std::vector<fs::path>& files) {
    std::vector<size_t> slots;                 // where the init.lua files are in `files`
    std::vector<fs::path> inits;
    for (size_t i = 0; i < files.size(); ++i) {
        if (files[i].filename() == "init.lua") { slots.push_back(i); inits.push_back(files[i]); }
    }
    if (inits.size() < 2) return;

    std::map<std::string, size_t> byName;      // mod name -> index in inits (first one wins)
    for (size_t i = 0; i < inits.size(); ++i) byName.emplace(inits[i].parent_path().filename().string(), i);
    for (const auto& [old, by] : replaced()) { const auto it = byName.find(by); if (it != byName.end()) byName[old] = it->second; }

    std::vector<std::vector<size_t>> needs(inits.size());       // depends + optional_depends
    std::vector<std::vector<size_t>> requires_(inits.size());   // depends only
    for (size_t i = 0; i < inits.size(); ++i) {
        std::vector<std::string> required;
        for (const auto& d : readDepends(inits[i].parent_path(), &required)) {
            if (d == "engine") continue;               // (the engine itself: checked with its version)
            const auto it = byName.find(d);
            if (it != byName.end()) {
                if (it->second != i) {
                    needs[i].push_back(it->second);
                    if (std::find(required.begin(), required.end(), d) != required.end()) requires_[i].push_back(it->second);
                }
                continue;
            }
            if (std::find(required.begin(), required.end(), d) != required.end()) {
                std::cout << "[Mod] " << inits[i].parent_path().filename().string() << " depends on '" << d
                          << "', which isn't installed (or is switched off)" << std::endl;
            }
        }
    }

    std::vector<fs::path> ordered;
    std::vector<bool> done(inits.size(), false);
    while (ordered.size() < inits.size()) {
        bool progress = false;
        for (size_t i = 0; i < inits.size(); ++i) {
            if (done[i]) continue;
            bool ready = true;
            for (size_t n : needs[i]) if (!done[n]) { ready = false; break; }
            if (!ready) continue;
            done[i] = true;
            ordered.push_back(inits[i]);
            progress = true;
            break;                              // restart: keeps the alphabetical order otherwise
        }
        if (!progress) {
            // Stuck: every unfinished mod waits for another unfinished one, so there is a loop.
            // Load one whole loop - and only a loop whose members need nothing else that's still
            // unfinished (one always exists: follow the dependencies far enough and you reach a
            // loop that depends only on finished mods and itself). Mods that merely depend on a
            // loop, or loops that depend on other loops, wait their turn as usual.
            const size_t n = inits.size();
            // reach[i][j]: unfinished mod i needs unfinished mod j, directly or through others
            std::vector<std::vector<char>> reach(n, std::vector<char>(n, 0));
            for (size_t i = 0; i < n; ++i) {
                if (done[i]) continue;
                std::vector<size_t> stack;
                for (size_t d : needs[i]) if (!done[d]) stack.push_back(d);
                while (!stack.empty()) {
                    const size_t x = stack.back();
                    stack.pop_back();
                    if (reach[i][x]) continue;
                    reach[i][x] = 1;
                    for (size_t d : needs[x]) if (!done[d] && !reach[i][d]) stack.push_back(d);
                }
            }
            std::vector<size_t> cycle;
            for (size_t i = 0; i < n && cycle.empty(); ++i) {
                if (done[i] || !reach[i][i]) continue;            // not in a loop
                std::vector<size_t> group;                        // i's loop: mods it needs that need it back
                for (size_t j = 0; j < n; ++j) if (!done[j] && (j == i || (reach[i][j] && reach[j][i]))) group.push_back(j);
                bool waitsOnOthers = false;                       // anything outside the loop still pending?
                for (size_t g : group) {
                    for (size_t d : needs[g]) {
                        if (!done[d] && std::find(group.begin(), group.end(), d) == group.end()) { waitsOnOthers = true; break; }
                    }
                    if (waitsOnOthers) break;
                }
                if (!waitsOnOthers) cycle = group;                // already in their usual order
            }
            if (cycle.empty()) {                                  // can't happen; never loop forever
                for (size_t i = 0; i < n; ++i) if (!done[i]) { cycle.push_back(i); break; }
            }
            std::string names;
            for (size_t k : cycle) names += (names.empty() ? "" : ", ") + inits[k].parent_path().filename().string();
            // Inside the loop, keep what `depends` asks for: optional links are what gets dropped
            // to break it. Repeatedly the first member (usual order) whose REQUIRED dependencies in
            // the loop have loaded goes next. Only if required links alone go round (that can't be
            // honoured) is the first remaining member taken anyway - always the same one.
            bool requiredLoop = false;
            std::vector<size_t> rest = cycle;
            while (!rest.empty()) {
                size_t pick = rest.size();
                for (size_t r = 0; r < rest.size() && pick == rest.size(); ++r) {
                    bool ready = true;
                    for (size_t d : requires_[rest[r]]) {
                        if (!done[d] && std::find(rest.begin(), rest.end(), d) != rest.end()) { ready = false; break; }
                    }
                    if (ready) pick = r;
                }
                if (pick == rest.size()) { pick = 0; requiredLoop = true; }
                done[rest[pick]] = true;
                ordered.push_back(inits[rest[pick]]);
                rest.erase(rest.begin() + static_cast<std::ptrdiff_t>(pick));
            }
            std::cout << "[Mod] Dependency loop between " << names
                      << (requiredLoop ? " - their required dependencies go round in a loop too, so they load "
                                         "together in their usual order where it can't be kept"
                                       : " - loading them together: required dependencies kept, an optional one dropped")
                      << std::endl;
        }
    }
    for (size_t k = 0; k < slots.size(); ++k) files[slots[k]] = ordered[k];
}

} // namespace modorder
