// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "ModApi.h"
#include "Vfs.h"   // v44: the game pack
#include <filesystem>
#include <iostream>
#include <string>
#include <vector>

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

namespace {

std::string resolve_existing_model(const std::string& raw, const std::string& mod_path) {
    if (raw.empty()) return raw;

    std::vector<fs::path> candidates;
    if (!mod_path.empty()) {
        candidates.push_back(fs::path(mod_path) / raw);
        candidates.push_back(fs::path(mod_path) / "models" / fs::path(raw).filename());
    }
    candidates.push_back(fs::path(raw));

    for (const auto& p : candidates) {
        std::error_code ec;
        if (fs::exists(p, ec) && fs::is_regular_file(p, ec)) {
            return p.generic_string();
        }
    }

    std::cerr << "[ModelApi] Model file not found for '" << raw << "'" << std::endl;
    return raw;
}

} // namespace

MODAPI_MODULE(model_api, [](sol::table& engine, modapi::Host& host) {
    engine["translate_block_model"] = [&host, engine](sol::optional<sol::table> opts) -> sol::table {
        sol::state_view lua(engine.lua_state());
        sol::table out = lua.create_table();
        if (!opts) return out;

        sol::table t = *opts;
        std::string mod_path;
        if (host.lua) {
            mod_path = (*host.lua)["g_CurrentModPath"].get_or(std::string());
        }

        std::string model = t["model"].get_or(std::string());
        if (model.empty()) {
            model = t["json_model"].get_or(std::string());
        }
        if (!model.empty()) {
            out["model"] = resolve_existing_model(model, mod_path);
            // adapt = { ...engine.model_adapt options... }: the cleaned model is put in the block itself
            sol::object adapt = t["adapt"];
            if (adapt.get_type() == sol::type::table || (adapt.get_type() == sol::type::boolean && adapt.as<bool>())) {
                sol::object f = engine["model_adapt"];
                if (f.is<sol::protected_function>()) {
                    sol::protected_function fn = f.as<sol::protected_function>();
                    sol::optional<sol::table> o = adapt.get_type() == sol::type::table ? sol::optional<sol::table>(adapt.as<sol::table>()) : sol::nullopt;
                    auto r = fn(model, o);
                    if (r.valid() && r.get_type() == sol::type::table) out["model"] = r.get<sol::table>();
                }
            }
        }

        if (t["pattern"].valid()) out["pattern"] = t["pattern"];
        if (t["geometry_id"].valid()) out["geometry_id"] = t["geometry_id"];
        else if (t["geometry"].valid()) out["geometry_id"] = t["geometry"];
        if (t["bones"].valid()) out["bones"] = t["bones"];
        if (t["model_offset"].valid()) out["model_offset"] = t["model_offset"];
        if (t["bone_offset"].valid()) out["bone_offset"] = t["bone_offset"];
        return out;
    };
});