// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The Lua side of GameModes.h. One function installs it on the `engine` table, on the client and on the server:
//
//   engine.register_game_mode(name, { title = "Ghost", from = "survival", ["break"] = false, noclip = true, invisible = true, ... })
//   engine.get_game_mode_def(name) -> { name, title, ["break"] = bool, place, interact, attack, pickup, drop, fly, noclip,
//                                       invulnerable, invisible, creative, flagged_break, flagged_place, spectate, builtin } | nil
//   engine.list_game_modes() -> { "adventure", "creative", ... }
//   engine.set_game_mode_blocks{ break = { "glass", "flower_red" }, place = { "torch" } }   what adventure-style modes may dig / place
//   engine.set_game_mode_block_allowed("break" | "place", block, on)
//   engine.game_mode_allows(mode, "break" | "place" | "interact" | ..., block)  -> bool   (what a given mode may do)
//   engine.get_game_mode() / engine.set_game_mode(name)    the local player's own mode (client only; see GameModesLua in EngineLua.cpp)
//   engine.game_mode_can("fly")                            shorthand for the local player's mode
//
// The functions that touch the local player (get/set) need the game's state, so the caller hands them in.

#include <functional>
#include <string>
#include <vector>
#include <sol/sol.hpp>
#include "GameModes.h"

namespace gamemodes_lua {

inline sol::table defTable(sol::state_view lv, const gamemodes::Mode& m) {
    sol::table t = lv.create_table();
    t["name"] = m.name; t["title"] = m.title; t["builtin"] = m.builtin;
    for (const auto& f : gamemodes::flags()) t[f.name] = m.*(f.member);
    return t;
}

// `applyLocal(name)` makes the local player's game follow a mode (false = refused, e.g. a server decides); `local()` is its name.
inline void install(sol::table engine, std::function<bool(const std::string&)> applyLocal = nullptr,
                    std::function<std::string()> local = nullptr) {
    using namespace gamemodes;
    // Kept in statics, not captured: sol names a lambda's userdata type by its parameter list, so stateful lambdas that share a
    // parameter list with another lambda in this function would share a destructor (a crash when the Lua state closes).
    static std::function<bool(const std::string&)> s_apply;
    static std::function<std::string()> s_local;
    if (applyLocal) s_apply = applyLocal;
    if (local) s_local = local;
    engine["register_game_mode"] = [](const std::string& name, sol::optional<sol::table> def, sol::this_state ts) -> bool {
        Mode m = exists(name) ? get(name) : Mode{};
        m.name = name;
        if (def) {
            sol::table d = *def;
            sol::optional<std::string> from = d["from"];
            if (from) { if (!exists(*from)) luaL_error(ts.L, "engine.register_game_mode: there is no mode called '%s' to start from", from->c_str()); m = get(*from); m.name = name; m.builtin = false; }
            if (sol::optional<std::string> title = d["title"]) m.title = *title;
            for (const auto& f : flags()) {
                sol::object v = d[f.name];
                if (v.get_type() == sol::type::boolean) m.*(f.member) = v.as<bool>();
                else if (v.get_type() != sol::type::lua_nil) luaL_error(ts.L, "engine.register_game_mode: '%s' is true or false", f.name);
            }
        }
        std::string err;
        if (!registerMode(m, err)) luaL_error(ts.L, "engine.register_game_mode: %s", err.c_str());
        return true;
    };
    engine["get_game_mode_def"] = [](const std::string& name, sol::this_state ts) -> sol::object {
        if (!exists(name)) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, defTable(sol::state_view(ts), get(name)));
    };
    engine["list_game_modes"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table t = lv.create_table();
        int i = 1;
        for (const std::string& n : names()) t[i++] = n;
        return t;
    };
    engine["set_game_mode_blocks"] = [](sol::table t) {
        auto fill = [&](const char* key, bool place) {
            sol::object o = t[key];
            if (o.get_type() != sol::type::table) return;
            for (auto& kv : o.as<sol::table>()) if (kv.second.get_type() == sol::type::string) (place ? allowPlace : allowBreak)(kv.second.as<std::string>(), true);
        };
        fill("break", false); fill("place", true);
    };
    engine["set_game_mode_block_allowed"] = [](const std::string& what, const std::string& block, sol::optional<bool> on, sol::this_state ts) {
        if (what != "break" && what != "place") luaL_error(ts.L, "engine.set_game_mode_block_allowed(\"break\" | \"place\", block, on)");
        (what == "place" ? allowPlace : allowBreak)(block, on.value_or(true));
    };
    engine["game_mode_allows"] = [](const std::string& mode, const std::string& what, sol::optional<std::string> block, sol::this_state ts) -> bool {
        if (what == "break") return mayBreak(mode, block.value_or(""));
        if (what == "place") return mayPlace(mode, block.value_or(""));
        const Mode& m = get(mode);
        for (const auto& f : flags()) if (what == f.name) return m.*(f.member);
        luaL_error(ts.L, "engine.game_mode_allows: unknown ability '%s'", what.c_str());
        return false;
    };
    engine["game_mode_can"] = [](const std::string& what, sol::optional<std::string> block, sol::this_state ts) -> bool {
        const std::string mode = s_local ? s_local() : localMode();
        if (what == "break") return mayBreak(mode, block.value_or(""));
        if (what == "place") return mayPlace(mode, block.value_or(""));
        const Mode& m = get(mode);
        for (const auto& f : flags()) if (what == f.name) return m.*(f.member);
        luaL_error(ts.L, "engine.game_mode_can: unknown ability '%s'", what.c_str());
        return false;
    };
    engine["get_game_mode"] = []() { return s_local ? s_local() : localMode(); };
    engine["set_game_mode"] = [](const std::string& name, sol::this_state ts) -> bool {
        if (!exists(name)) luaL_error(ts.L, "engine.set_game_mode: no game mode called '%s' (engine.list_game_modes() lists them)", name.c_str());
        return s_apply ? s_apply(name) : false;
    };
}

}   // namespace gamemodes_lua
