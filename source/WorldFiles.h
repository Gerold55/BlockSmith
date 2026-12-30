// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// WorldFiles.h - files a world carries with it, for mods to read: everything under <world>/data/.
//   engine.read_world_data("functions/custom/hello.mcfunction") -> text  (or nil, why)
//   engine.list_world_data("functions")  -> { "functions/custom/hello.mcfunction", ... }  (every file below it)
// A .zip in there is also a folder: the files inside are listed and read as "packs/one.zip/sounds/list.json".
//   engine.decompress(bytes) -> the bytes unpacked (gzip, zlib or raw deflate; 8 MB at most), or nil, why
// Read only, and only inside that folder. Where the world runs; a joined game gets nil / an empty list.
#pragma once

#include "ModPackage.h"   // the zip and deflate readers
#include <sol/sol.hpp>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <tuple>
#include <vector>

namespace worldfiles {

// a plain relative path: no drive, no leading slash, no "." or ".." parts
inline bool safe(const std::string& name) {
    if (name.size() > 240 || name.find('\\') != std::string::npos || name.find(':') != std::string::npos) return false;
    std::stringstream parts(name);
    std::string part;
    while (std::getline(parts, part, '/'))
        if (part.empty() || part == "." || part == "..") return false;
    return name.empty() || name.back() != '/';
}

// An opened zip, kept until the file changes. null = too big or not a zip.
inline const modpkg::Zip* zipAt(const std::filesystem::path& file) {
    struct Kept { std::filesystem::file_time_type when; uintmax_t size = 0; std::unique_ptr<modpkg::Zip> zip; };
    static thread_local std::map<std::string, Kept> kept;   // (generator threads read too)
    std::error_code ec;
    const auto size = std::filesystem::file_size(file, ec);
    if (ec || size > 32u * 1024u * 1024u) return nullptr;
    const auto when = std::filesystem::last_write_time(file, ec);
    if (ec) return nullptr;
    Kept& k = kept[file.string()];
    if (!k.zip || k.size != size || k.when != when) {
        std::ifstream in(file, std::ios::binary);
        if (!in) return nullptr;
        std::ostringstream bytes;
        bytes << in.rdbuf();
        k.zip = std::make_unique<modpkg::Zip>(modpkg::openZip(bytes.str()));
        k.size = size; k.when = when;
    }
    return k.zip->error.empty() ? k.zip.get() : nullptr;
}

// gzip, zlib or bare deflate data, unpacked. Throws std::runtime_error.
inline std::string decompress(const std::string& in) {
    const auto* d = reinterpret_cast<const uint8_t*>(in.data());
    const size_t n = in.size(), limit = 8u * 1024u * 1024u;
    size_t at = 0;
    if (n > 18 && d[0] == 0x1f && d[1] == 0x8b && d[2] == 8) {          // gzip: a header of 10 bytes and optional parts
        const uint8_t flags = d[3];
        at = 10;
        if (flags & 4 && at + 2 <= n) at += 2u + d[at] + (static_cast<size_t>(d[at + 1]) << 8);
        for (const int bit : { 8, 16 }) if (flags & bit) { while (at < n && d[at]) ++at; ++at; }
        if (flags & 2) at += 2;
    } else if (n > 6 && (d[0] & 0x0f) == 8 && ((d[0] << 8) | d[1]) % 31 == 0) at = 2;   // zlib
    if (at >= n) throw std::runtime_error("damaged compressed data");
    return modpkg::inflate(d + at, n - at, limit);
}

inline void install(sol::table& engine, std::function<std::string()> worldDir) {
    engine["decompress"] = [](const std::string& bytes, sol::this_state ts) -> std::tuple<sol::object, sol::object> {
        sol::state_view lua(ts);
        try { return std::make_tuple(sol::make_object(lua, decompress(bytes)), sol::make_object(lua, sol::lua_nil)); }
        catch (const std::exception& e) { return std::make_tuple(sol::make_object(lua, sol::lua_nil), sol::make_object(lua, std::string(e.what()))); }
    };
    engine["read_world_data"] = [worldDir](const std::string& name, sol::this_state ts) -> std::tuple<sol::object, sol::object> {
        sol::state_view lua(ts);
        const auto fail = [&lua](const char* why) {
            return std::make_tuple(sol::make_object(lua, sol::lua_nil), sol::make_object(lua, why));
        };
        const std::string dir = worldDir();
        if (dir.empty()) return fail("no world is open here");
        if (name.empty() || !safe(name)) return fail("not a file name inside the world's data folder");
        std::error_code ec;
        const size_t inZip = name.find(".zip/");
        if (inZip != std::string::npos) {
            const std::filesystem::path pack = std::filesystem::path(dir) / "data" / name.substr(0, inZip + 4);
            if (std::filesystem::is_regular_file(pack, ec)) {
                const modpkg::Zip* z = zipAt(pack);
                if (!z) return fail("the zip cannot be read");
                const std::string want = name.substr(inZip + 5);
                for (const auto& e : z->entries) {
                    if (e.name != want) continue;
                    if (e.usize > 1024u * 1024u) return fail("too big (1 MB at most)");
                    try { return std::make_tuple(sol::make_object(lua, modpkg::extractEntry(*z, e)), sol::make_object(lua, sol::lua_nil)); }
                    catch (const std::exception&) { return fail("the zip is damaged"); }
                }
                return fail("no such file");
            }
        }
        const std::filesystem::path file = std::filesystem::path(dir) / "data" / name;
        if (!std::filesystem::is_regular_file(file, ec)) return fail("no such file");
        if (std::filesystem::file_size(file, ec) > 1024u * 1024u || ec) return fail("too big (1 MB at most)");
        std::ifstream in(file, std::ios::binary);
        if (!in) return fail("could not read the file");
        std::ostringstream text;
        text << in.rdbuf();
        return std::make_tuple(sol::make_object(lua, text.str()), sol::make_object(lua, sol::lua_nil));
    };
    engine["list_world_data"] = [worldDir](sol::optional<std::string> under, sol::this_state ts) {
        sol::state_view lua(ts);
        sol::table out = lua.create_table();
        const std::string dir = worldDir(), sub = under.value_or("");
        if (dir.empty() || !safe(sub)) return out;
        const std::filesystem::path root = std::filesystem::path(dir) / "data";
        std::error_code ec;
        std::vector<std::string> names;
        for (std::filesystem::recursive_directory_iterator it(root / sub, ec), end; !ec && it != end; it.increment(ec)) {
            if (it->is_regular_file(ec)) {
                const std::string rel = it->path().lexically_relative(root).generic_string();
                names.push_back(rel);
                if (it->path().extension() == ".zip") {
                    if (const modpkg::Zip* z = zipAt(it->path())) {
                        for (const auto& e : z->entries) {
                            if (names.size() >= 4096) break;
                            if (safe(e.name)) names.push_back(rel + "/" + e.name);
                        }
                    }
                }
            }
            if (names.size() >= 4096) break;
        }
        std::sort(names.begin(), names.end());
        for (size_t i = 0; i < names.size(); ++i) out[i + 1] = names[i];
        return out;
    };
}

} // namespace worldfiles
