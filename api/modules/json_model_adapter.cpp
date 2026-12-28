// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "ModApi.h"
#include "Vfs.h"   // v44: the game pack
#include <nlohmann/json.hpp>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <unordered_map>
#include <unordered_set>

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)
using json = nlohmann::json;

namespace {

bool is_bedrock_like(const json& j) {
    if (!j.is_object()) return false;
    if (j.contains("minecraft:geometry") && j["minecraft:geometry"].is_array() && !j["minecraft:geometry"].empty()) {
        return true;
    }
    for (auto it = j.begin(); it != j.end(); ++it) {
        if (it.key().rfind("geometry.", 0) == 0 && it->is_object()) {
            return true;
        }
    }
    return false;
}

void normalize_uv_face(json& face) {
    if (!face.is_object()) return;
    if (face.contains("uv") && face["uv"].is_array() && face["uv"].size() >= 2) {
        face["uv"][0] = std::round(face["uv"][0].get<double>() * 4.0) / 4.0;
        face["uv"][1] = std::round(face["uv"][1].get<double>() * 4.0) / 4.0;
    }
    if (face.contains("uv_size") && face["uv_size"].is_array() && face["uv_size"].size() >= 2) {
        face["uv_size"][0] = std::round(face["uv_size"][0].get<double>() * 4.0) / 4.0;
        face["uv_size"][1] = std::round(face["uv_size"][1].get<double>() * 4.0) / 4.0;
    }
}

struct AdaptOpts {
    std::unordered_set<std::string> unflip_bones;   // bones whose 180-degree Y turn is cancelled
    std::unordered_set<std::string> drop_bones;     // bones removed (their children lose the parent)
    bool snap_uv = true;                            // UVs rounded to quarter pixels
    double scale = 1.0;
    double offset[3] = {0, 0, 0};
    bool transform() const { return scale != 1.0 || offset[0] != 0 || offset[1] != 0 || offset[2] != 0; }
};

void transform_vec(json& v, const AdaptOpts& o) {
    if (!v.is_array() || v.size() < 3) return;
    for (int i = 0; i < 3; ++i) if (v[i].is_number()) v[i] = v[i].get<double>() * o.scale + o.offset[i];
}

json sanitize_bones(const json& bones_in_all, const AdaptOpts& opt) {
    json bones_in = json::array();
    if (bones_in_all.is_array()) {
        for (const auto& b : bones_in_all) {
            if (b.is_object() && b.contains("name") && b["name"].is_string() &&
                opt.drop_bones.count(b["name"].get<std::string>())) continue;
            bones_in.push_back(b);
        }
    }
    if (!bones_in.is_array()) return json::array();
    std::unordered_map<std::string, std::string> parent_of;
    for (const auto& b : bones_in) {
        if (!b.is_object() || !b.contains("name") || !b["name"].is_string()) continue;
        std::string name = b["name"].get<std::string>();
        std::string parent = (b.contains("parent") && b["parent"].is_string()) ? b["parent"].get<std::string>() : "";
        if (!parent.empty() && parent != name) {
            parent_of[name] = parent;
        }
    }

    json bones_out = json::array();
    for (const auto& b : bones_in) {
        if (!b.is_object() || !b.contains("name") || !b["name"].is_string()) continue;
        json clean = b;
        std::string name = clean["name"].get<std::string>();

        if (clean.contains("parent") && clean["parent"].is_string()) {
            if (opt.drop_bones.count(clean["parent"].get<std::string>())) clean.erase("parent");
        }
        if (clean.contains("parent") && clean["parent"].is_string()) {
            std::unordered_set<std::string> visited{name};
            std::string cur = clean["parent"].get<std::string>();
            bool cycle = false;
            while (!cur.empty()) {
                if (!visited.insert(cur).second) {
                    cycle = true;
                    break;
                }
                auto it = parent_of.find(cur);
                cur = (it == parent_of.end()) ? "" : it->second;
            }
            if (cycle) {
                clean.erase("parent");
            }
        }

        if (opt.unflip_bones.count(name) && clean.contains("rotation") &&
            clean["rotation"].is_array() && clean["rotation"].size() >= 3) {
            double ry = clean["rotation"][1].get<double>();
            if (std::abs(std::fmod(std::abs(ry), 360.0) - 180.0) < 0.01) {
                clean["rotation"][1] = 0.0;
            }
        }

        if (!clean.contains("pivot") || !clean["pivot"].is_array() || clean["pivot"].size() < 3) {
            clean["pivot"] = json::array({0.0, 0.0, 0.0});
        }
        if (opt.transform()) transform_vec(clean["pivot"], opt);
        if (clean.contains("cubes") && clean["cubes"].is_array()) {
            for (auto& cube : clean["cubes"]) {
                if (!cube.is_object()) continue;
                if (opt.transform()) {
                    if (cube.contains("origin")) transform_vec(cube["origin"], opt);
                    if (cube.contains("pivot")) transform_vec(cube["pivot"], opt);
                    if (cube.contains("size") && cube["size"].is_array())
                        for (auto& c : cube["size"]) if (c.is_number()) c = c.get<double>() * opt.scale;
                }
                if (!opt.snap_uv || !cube.contains("uv") || !cube["uv"].is_object()) continue;
                for (auto& [face_key, face_val] : cube["uv"].items()) {
                    (void)face_key;
                    normalize_uv_face(face_val);
                }
            }
        } else {
            clean["cubes"] = json::array();
        }

        bones_out.push_back(std::move(clean));
    }
    return bones_out;
}


AdaptOpts read_opts(const sol::optional<sol::table>& t, bool legacy_unflip = false) {
    AdaptOpts o;
    if (legacy_unflip) o.unflip_bones.insert("keyboard");
    if (!t) return o;
    auto names = [&](const char* key, std::unordered_set<std::string>& into) {
        sol::object v = (*t)[key];
        if (v.get_type() == sol::type::string) into.insert(v.as<std::string>());
        else if (v.get_type() == sol::type::table) for (auto& kv : v.as<sol::table>()) if (kv.second.is<std::string>()) into.insert(kv.second.as<std::string>());
    };
    names("unflip_bones", o.unflip_bones);
    names("drop_bones", o.drop_bones);
    o.snap_uv = (*t)["snap_uv"].get_or(true);
    o.scale = (*t)["scale"].get_or(1.0);
    sol::object off = (*t)["offset"];
    if (off.get_type() == sol::type::table) {
        sol::table ot = off.as<sol::table>();
        for (int i = 0; i < 3; ++i) {
            sol::object c = ot[i + 1];
            if (!c.valid() || c.get_type() != sol::type::number) c = ot[i == 0 ? "x" : i == 1 ? "y" : "z"];
            if (c.valid() && c.get_type() == sol::type::number) o.offset[i] = c.as<double>();
        }
    }
    return o;
}

// "models/x.json" is looked for as given, then in the calling mod's own folder
std::string resolve_src(const std::string& src, modapi::Host& host) {
    std::error_code ec;
    if (fs::exists(src, ec)) return src;
    std::string mod_path = host.lua ? (*host.lua)["g_CurrentModPath"].get_or(std::string()) : std::string();
    if (!mod_path.empty()) {
        for (const fs::path& c : { fs::path(mod_path) / src, fs::path(mod_path) / "models" / fs::path(src).filename() })
            if (fs::is_regular_file(c, ec)) return c.generic_string();
    }
    return src;
}

// A model from a file path, or from JSON text written in the code ("{ ... }")
bool load_model(const std::string& src_in, modapi::Host& host, json& out, std::string& err) {
    const size_t first = src_in.find_first_not_of(" \t\r\n");
    if (first != std::string::npos && src_in[first] == '{') {
        out = json::parse(src_in, nullptr, false, true);
    } else {
        bsvfs::ifstream in(resolve_src(src_in, host));
        if (!in.is_open()) { err = "cannot open '" + src_in + "'"; return false; }
        std::string text((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
        if (text.size() >= 3 && (unsigned char)text[0] == 0xEF) text.erase(0, 3);   // BOM
        out = json::parse(text, nullptr, false, true);
    }
    if (out.is_discarded()) { err = "'" + src_in + "' is not valid JSON"; return false; }
    return true;
}

// Cleans a Bedrock-style model: broken parent loops, missing pivots/cubes, UV snapping, optional scale/offset,
// and bones removed or un-flipped by name. Models in other formats (Java block, Blockbench) pass through untouched.
json adapt_model(json j, const AdaptOpts& o) {
    if (!is_bedrock_like(j)) return j;
    if (j.contains("minecraft:geometry") && j["minecraft:geometry"].is_array()) {
        for (auto& g : j["minecraft:geometry"])
            if (g.is_object() && g.contains("bones")) g["bones"] = sanitize_bones(g["bones"], o);
    }
    for (auto it = j.begin(); it != j.end(); ++it)
        if (it.key().rfind("geometry.", 0) == 0 && it->is_object() && it->contains("bones"))
            (*it)["bones"] = sanitize_bones((*it)["bones"], o);
    return j;
}

sol::object to_lua(sol::state_view lua, const json& j) {
    switch (j.type()) {
        case json::value_t::object: {
            sol::table t = lua.create_table();
            for (auto it = j.begin(); it != j.end(); ++it) t[it.key()] = to_lua(lua, it.value());
            return sol::make_object(lua, t);
        }
        case json::value_t::array: {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& v : j) t[i++] = to_lua(lua, v);
            return sol::make_object(lua, t);
        }
        case json::value_t::string: return sol::make_object(lua, j.get<std::string>());
        case json::value_t::boolean: return sol::make_object(lua, j.get<bool>());
        case json::value_t::number_integer:
        case json::value_t::number_unsigned:
        case json::value_t::number_float: return sol::make_object(lua, j.get<double>());
        default: return sol::lua_nil;
    }
}

std::string cache_file_for(const json& j) {
    const size_t h = std::hash<std::string>{}(j.dump());
    char buf[32];
    std::snprintf(buf, sizeof buf, "%016zx", h);
    return (fs::path("cache") / "models" / (std::string(buf) + ".json")).generic_string();
}

} // namespace

// ------------------------------------------------------------------------------------------------------------
// Model adapter API - works on any model from any mod/game:
//   engine.model_adapt(src, opts)       -> model table (nothing is written to disk), or nil, error
//   engine.model_adapt_file(src, opts)  -> path of a cleaned copy (kept in cache/models, never inside a mod folder)
//   engine.adapt_json_model(src, out, unflip_keyboard)   (older form, kept working)
// ------------------------------------------------------------------------------------------------------------
MODAPI_MODULE(json_model_adapter, [](sol::table& engine, modapi::Host& host) {
    engine["model_adapt"] = [&host, engine](const std::string& src, sol::optional<sol::table> opts, sol::this_state ts)
            -> std::tuple<sol::object, sol::object> {
        sol::state_view lua(ts);
        json j; std::string err;
        if (!load_model(src, host, j, err)) {
            std::cerr << "[ModelAdapter] " << err << std::endl;
            return { sol::lua_nil, sol::make_object(lua, err) };
        }
        return { to_lua(lua, adapt_model(std::move(j), read_opts(opts))), sol::lua_nil };
    };
    modapi::describe("model_adapt",
        "engine.model_adapt(src, opts) -> table | nil, error\n"
        "  Cleans up a model and returns it as a Lua table (nothing is written to disk). Use it straight in a block:\n"
        "      engine.register_block{ name = 'x:tv', model = engine.model_adapt('models/tv.json', { unflip_bones = 'screen' }) }\n"
        "  src: a path (as given, or inside the calling mod's folder) or JSON text starting with '{'.\n"
        "  opts (all optional): unflip_bones = 'name' | {names} (cancel a 180-degree Y turn), drop_bones = 'name' | {names},\n"
        "       scale = number, offset = {x, y, z} (model units), snap_uv = true (round UVs to quarter pixels).\n"
        "  Always: parent loops are cut, missing pivots/cubes are filled in. Only Bedrock-style models are changed; Java and\n"
        "  Blockbench models are returned as they are (the engine reads those itself).");

    engine["model_adapt_file"] = [&host](const std::string& src, sol::optional<sol::table> opts) -> std::tuple<sol::optional<std::string>, sol::optional<std::string>> {
        json j; std::string err;
        if (!load_model(src, host, j, err)) { std::cerr << "[ModelAdapter] " << err << std::endl; return { sol::nullopt, err }; }
        j = adapt_model(std::move(j), read_opts(opts));
        const std::string path = cache_file_for(j);
        std::error_code ec;
        fs::create_directories(fs::path(path).parent_path(), ec);
        std::ofstream out(path);
        if (!out.is_open()) return { sol::nullopt, std::string("cannot write ") + path };
        out << j.dump(2);
        return { path, sol::nullopt };
    };
    modapi::describe("model_adapt_file",
        "engine.model_adapt_file(src, opts) -> path | nil, error\n"
        "  Same cleaning as engine.model_adapt, but writes a copy and returns its path (for code that wants a file, e.g.\n"
        "  engine.load_model or an entity). The copy lives in cache/models/ next to the game - never inside a mods folder.");

    // older form: engine.adapt_json_model(src, out_path, unflip_keyboard) -> path
    engine["adapt_json_model"] = [&host](const std::string& src, sol::optional<std::string>, sol::optional<bool> unflip_keyboard) -> std::string {
        json j; std::string err;
        if (!load_model(src, host, j, err)) { std::cerr << "[ModelAdapter] " << err << std::endl; return src; }
        if (!is_bedrock_like(j)) return resolve_src(src, host);
        j = adapt_model(std::move(j), read_opts(sol::nullopt, unflip_keyboard.value_or(false)));
        const std::string path = cache_file_for(j);
        std::error_code ec;
        fs::create_directories(fs::path(path).parent_path(), ec);
        std::ofstream out(path);
        if (out.is_open()) { out << j.dump(2); return path; }
        return resolve_src(src, host);
    };
    modapi::describe("adapt_json_model",
        "engine.adapt_json_model(src, ignored, unflip_keyboard) -> path   (older form; use engine.model_adapt / model_adapt_file)");
});
