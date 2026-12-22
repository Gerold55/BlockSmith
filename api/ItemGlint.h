// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// ItemGlint: the enchantment shimmer (Minecraft's "glint") - a moving, coloured sheen over an item's picture. The ENGINE draws it
// (in the hotbar, in the inventory icons, on the item in your hand); WHICH items shimmer is the game's decision, in Lua:
//
//   engine.set_item_glint("golden_apple", true)          every golden apple shimmers (false turns it off again)
//   engine.add_glint_rule(function(name, meta)           also these stacks: called with the item's name and its data text (meta,
//       return meta ~= nil and meta:find("enchant") ~= nil   "" when it has none). Return true to shimmer. Add as many as you like.
//   end)
//   engine.item_has_glint(name [, meta])                 -> true/false: what the engine will draw for that stack
//   engine.set_glint{ color = {0.55, 0.25, 1.0}, strength = 0.4, speed = 1.0 }   the look (all optional; these are the defaults)
//   ui.draw_block_icon(name, x, y, size [, glint])       glint: true/false, or the stack's meta text (the rules decide)
//
// Rules are asked once per (name, meta) and remembered, so they must depend only on those two (not on the time or the world).

#include <glad/glad.h>
#include "../source/rhi/Rhi.h"
#include <sol/sol.hpp>
#include <functional>
#include <iostream>
#include <string>
#include <unordered_map>
#include <vector>

namespace itemglint {

struct State {
    std::unordered_map<std::string, bool> items;           // name -> always shimmers (false = explicitly not)
    lua_State* L = nullptr;                                 // the Lua state of this session (the rules live in it, in engine.__glint_eval)
    std::unordered_map<std::string, bool> cache;           // "name\n meta" -> result
    float color[3] = { 0.55f, 0.25f, 1.0f };
    float strength = 0.4f;
    float speed = 1.0f;
    // The owner (main.cpp) says what the stack in a hotbar slot is: its meta text ("" = none)
    std::function<std::string(int slot0)> slotMeta;
    std::function<std::string(BlockId blockId)> nameOf;
};
inline State& state() { static State s; return s; }

inline bool has(const std::string& name, const std::string& meta) {
    State& s = state();
    if (name.empty() || name == "air") return false;
    auto it = s.items.find(name);
    if (it != s.items.end() && it->second) return true;
    const std::string key = name + "\n" + meta;
    auto c = s.cache.find(key);
    if (c != s.cache.end()) return c->second;
    bool result = false;
    if ((it == s.items.end() || it->second) && s.L) {   // (an item set to false stays off whatever the rules say)
        sol::state_view lv(s.L);                         // (made and dropped here: nothing is kept that a reload could leave dangling)
        sol::object ev = lv["engine"]["__glint_eval"];
        if (ev.is<sol::protected_function>()) {
            sol::protected_function_result r = ev.as<sol::protected_function>()(name, meta);
            if (r.valid() && r.return_count() > 0 && r.get_type(0) == sol::type::boolean) result = r.get<bool>();
        }
    }
    if (s.cache.size() > 4096) s.cache.clear();
    s.cache[key] = result;
    return result;
}

// A hotbar slot (0-based) holding block `id`
inline bool forSlot(int slot0, BlockId id) {
    State& s = state();
    if (id == 0 || !s.nameOf) return false;
    const std::string name = s.nameOf(id);
    const std::string meta = s.slotMeta ? s.slotMeta(slot0) : std::string();
    return has(name, meta);
}

inline void install(sol::table engine, sol::state_view lua, std::function<std::string(BlockId)> nameOf) {
    State& s = state();
    // A new session (the game reloads its Lua state when it joins a server): forget everything of the old one.
    // Nothing here holds a Lua reference across sessions (a reference into a freed state cannot be dropped safely).
    s.L = lua.lua_state();
    s.items.clear();
    s.cache.clear();
    s.color[0] = 0.55f; s.color[1] = 0.25f; s.color[2] = 1.0f; s.strength = 0.4f; s.speed = 1.0f;
    s.nameOf = std::move(nameOf);
    lua_State* L = s.L;
    s.slotMeta = [L](int slot0) -> std::string {
        sol::state_view lv(L);
        sol::object hb = lv["hotbar"];
        if (!hb.is<sol::table>()) return std::string();
        sol::object f = hb.as<sol::table>()["get_slot_meta"];
        if (!f.is<sol::protected_function>()) return std::string();
        sol::protected_function_result r = f.as<sol::protected_function>()(slot0 + 1);
        if (r.valid() && r.return_count() > 0 && r.get_type(0) == sol::type::string) return r.get<std::string>();
        return std::string();
    };
    engine["set_item_glint"] = [](const std::string& name, sol::optional<bool> on) {
        State& st = state();
        st.items[name] = on.value_or(true);
        st.cache.clear();
    };
    engine["__glint_changed"] = []() { state().cache.clear(); };
    // the rules are kept in Lua (they go when the Lua state goes); C++ asks engine.__glint_eval(name, meta)
    sol::load_result chunk = lua.load(R"LUA(
        local engine = ...
        local rules = {}
        function engine.add_glint_rule(fn)
            if type(fn) ~= "function" then error("engine.add_glint_rule needs a function(name, meta)") end
            rules[#rules + 1] = fn
            engine.__glint_changed()
        end
        function engine.__glint_eval(name, meta)
            for _, rule in ipairs(rules) do
                local ok, v = pcall(rule, name, meta)
                if ok and v == true then return true end
                if not ok then print("[Glint] rule: " .. tostring(v)) end
            end
            return false
        end
    )LUA");
    if (chunk.valid()) { sol::protected_function run = chunk; run(engine); }
    else { sol::error e = chunk; std::cerr << "[Glint] " << e.what() << std::endl; }
    engine["item_has_glint"] = [](const std::string& name, sol::optional<std::string> meta) {
        return has(name, meta.value_or(std::string()));
    };
    engine["set_glint"] = [](sol::table t) {
        State& st = state();
        if (sol::optional<sol::table> c = t["color"]) {
            for (int i = 0; i < 3; ++i) {
                sol::optional<float> v = (*c)[i + 1];
                if (v) st.color[i] = std::max(0.0f, std::min(2.0f, *v));
            }
        }
        if (sol::optional<float> v = t["strength"]) st.strength = std::max(0.0f, std::min(2.0f, *v));
        if (sol::optional<float> v = t["speed"]) st.speed = std::max(0.0f, std::min(8.0f, *v));
    };
}

// Sets the glint uniforms of a program that has them (the world shader: u_Glint ...)
inline void setUniforms(GLuint program, bool on) {
    const State& s = state();
    const rhi::ProgramView p(program);
    p.setInt("u_Glint", on ? 1 : 0);   // (a program without the uniform ignores it)
    if (!on) return;
    p.setVec3("u_GlintColor", s.color[0], s.color[1], s.color[2]);
    p.setFloat("u_GlintStrength", s.strength);
    p.setFloat("u_GlintSpeed", s.speed);
}

} // namespace itemglint
