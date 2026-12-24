// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The Lua side of BlockRules.h: what the engine assumes about a block the game left unsaid is a table a game can edit.
//
//   engine.add_block_rule{ id = "mygame:crystals", words = { "crystal", "gem" }, priority = 10,
//                          hardness = 4, tool = "pick", needs_tool = true, light = 9, light_color = { 0.6, 0.4, 1 } }  -> id
//   engine.remove_block_rule(id)  -> bool          engine.list_block_rules() -> { { id, builtin, priority, words, ... }, ... }
//   engine.clear_block_rules()                     no guessing at all: only what a block says itself counts
//   engine.reset_block_rules()                     the engine's starting rules again
//   engine.explain_block(name [, pattern])         -> { hardness, tool, needs_tool, light, light_color, light_absorb, tint, waving }
//
// A rule matches a block by name:  words (the name contains one), exact (the name is one), patterns (the block's shape is one:
// "plantlike", "cube"...), and can narrow it:  except (the name contains none of these), only_patterns, cutout = true/false.
// Properties it can say: hardness (seconds by hand, -1 = unbreakable), tool, needs_tool, light (0..15) with light_color
// ({r,g,b} 0..1), light_absorb (0..15), tint ("grass" | "foliage" | "none"), tinted (takes a biome colour), waving
// ("water" | "leaves" | "plant" | "none"). A property a block sets itself in register_block always wins over a rule.
// Rules you add go before the engine's (priority 10, the engine's are 0). Hardness, tool and light are looked up when needed, so
// rules can come any time; tint and waving are decided when a block is registered, so add those rules before the blocks.
// Existing functions are untouched: this only adds.
#include <array>
#include <string>
#include <vector>
#include <sol/sol.hpp>
#include "BlockRules.h"

namespace blockrules_lua {

inline std::vector<std::string> strings(const sol::table& t, const char* key) {
    std::vector<std::string> out;
    sol::object o = t[key];
    if (o.is<std::string>()) out.push_back(o.as<std::string>());
    else if (o.is<sol::table>()) { sol::table l = o.as<sol::table>(); for (size_t i = 1; i <= l.size(); ++i) { sol::optional<std::string> s = l[i]; if (s) out.push_back(*s); } }
    return out;
}

inline sol::table describe(sol::state_view lv, const blockrules::Rule& r) {
    sol::table t = lv.create_table();
    t["id"] = r.id; t["builtin"] = r.builtin; t["priority"] = r.priority;
    auto list = [&](const char* k, const std::vector<std::string>& v) {
        if (v.empty()) return; sol::table l = lv.create_table(); for (size_t i = 0; i < v.size(); ++i) l[i + 1] = v[i]; t[k] = l; };
    list("words", r.words); list("exact", r.exact); list("patterns", r.patterns); list("except", r.except); list("only_patterns", r.onlyPatterns);
    if (r.cutout) t["cutout"] = *r.cutout;
    if (r.hardness) t["hardness"] = *r.hardness;
    if (r.tool) t["tool"] = *r.tool;
    if (r.needsTool) t["needs_tool"] = *r.needsTool;
    if (r.lightLevel) { t["light"] = *r.lightLevel; sol::table c = lv.create_table(); for (int i = 0; i < 3; ++i) c[i + 1] = r.lightColor[i]; t["light_color"] = c; }
    if (r.lightAbsorb) t["light_absorb"] = *r.lightAbsorb;
    if (r.tint) t["tint"] = *r.tint;
    if (r.tinted) t["tinted"] = *r.tinted;
    if (r.waving) t["waving"] = *r.waving;
    return t;
}

inline void install(sol::table engine) {
    engine["add_block_rule"] = [](sol::table d, sol::this_state ts) -> std::string {
        using namespace blockrules;
        Rule r;
        sol::optional<std::string> id = d["id"];
        static int made = 0;
        r.id = id && !id->empty() ? *id : "rule:" + std::to_string(++made);
        r.priority = d.get_or("priority", 10);
        r.words = strings(d, "words"); r.exact = strings(d, "exact"); r.patterns = strings(d, "patterns");
        r.except = strings(d, "except"); r.onlyPatterns = strings(d, "only_patterns");
        if (r.words.empty() && r.exact.empty() && r.patterns.empty())
            luaL_error(ts.L, "engine.add_block_rule: give it words = { ... }, exact = { ... } or patterns = { ... } to match blocks by");
        if (sol::optional<bool> c = d["cutout"]) r.cutout = *c;
        if (sol::optional<float> h = d["hardness"]) r.hardness = *h;
        if (sol::optional<std::string> t = d["tool"]) r.tool = *t;
        if (sol::optional<bool> n = d["needs_tool"]) r.needsTool = *n;
        if (sol::optional<int> l = d["light"]) r.lightLevel = std::clamp(*l, 0, 15);
        if (sol::optional<sol::table> c = d["light_color"]) for (int i = 0; i < 3; ++i) { sol::optional<float> v = (*c)[i + 1]; if (v) r.lightColor[i] = std::clamp(*v, 0.0f, 1.0f); }
        if (sol::optional<int> a = d["light_absorb"]) r.lightAbsorb = std::clamp(*a, 0, 15);
        if (sol::optional<std::string> t = d["tint"]) r.tint = *t;
        if (sol::optional<bool> t = d["tinted"]) r.tinted = *t;
        if (sol::optional<std::string> w = d["waving"]) r.waving = *w;
        const std::string out = r.id;
        add(std::move(r));
        return out;
    };
    engine["remove_block_rule"] = [](const std::string& id) { return blockrules::remove(id); };
    engine["clear_block_rules"] = []() { blockrules::clear(); };
    engine["reset_block_rules"] = []() { blockrules::reset(); };
    engine["list_block_rules"] = [](sol::this_state ts) {
        sol::state_view lv(ts); sol::table out = lv.create_table(); int i = 1;
        for (const auto& r : blockrules::all()) out[i++] = describe(lv, r);
        return out;
    };
    engine["explain_block"] = [](const std::string& name, sol::optional<std::string> pattern, sol::this_state ts) {
        sol::state_view lv(ts);
        const std::string pat = pattern.value_or("cube");
        blockrules::Query q{ name, pat, name.find("leaves") != std::string::npos };
        sol::table t = lv.create_table();
        if (auto v = blockrules::hardness(q)) t["hardness"] = *v;
        if (auto v = blockrules::tool(q)) t["tool"] = *v;
        if (auto v = blockrules::needsTool(q)) t["needs_tool"] = *v;
        if (auto l = blockrules::light(q)) { t["light"] = *l->lightLevel; sol::table c = lv.create_table(); for (int i = 0; i < 3; ++i) c[i + 1] = l->lightColor[i]; t["light_color"] = c; }
        if (auto v = blockrules::lightAbsorb(q)) t["light_absorb"] = *v;
        if (auto v = blockrules::tint(q)) t["tint"] = *v;
        if (blockrules::tinted(q)) t["tinted"] = true;
        if (auto v = blockrules::waving(q)) t["waving"] = *v;
        return t;
    };
}

} // namespace blockrules_lua
