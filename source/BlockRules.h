// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Block rules: what the engine guesses about a block when a game did not say.
//
// A block registered without `hardness`, `tool`, `light`, `tint` or `waving` used to be judged by pieces of its NAME inside the
// engine's code ("stone" -> 1.5 seconds and a pickaxe, "torch" -> light 14, "leaves" -> sways). That is one game's habits written
// into the engine. Now the guesses are DATA: this table of rules. The engine starts with a set that gives the same answers as
// before, and a game adds to it, removes from it, or empties it (engine.add_block_rule and the rest, BlockRulesLua.h), so
// BlockSmith itself assumes no particular game. A property a block sets itself (register_block's `hardness = ...`) always wins.
//
// A rule: WHEN it matches a block, it says some properties. Matching:
//   words / exact    the block's name contains one of `words`, or is one of `exact`
//   patterns         ... OR the block's pattern ("plantlike", "cube", "slab"...) is one of these
//   except           AND the name contains none of these
//   only_patterns    AND the pattern is one of these ("" = no pattern given)
//   cutout           AND the block is (true) / is not (false) a cutout block
// Properties (each optional): hardness, tool, needs_tool, light_level + light_color, light_absorb, tint, tinted, waving.
// For each property the first matching rule that says it wins: higher `priority` first, then the one added first.
#include <algorithm>
#include <array>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

namespace blockrules {

struct Rule {
    std::string id;
    bool builtin = false;
    int priority = 0;
    std::vector<std::string> words, exact, patterns, except, onlyPatterns;
    std::optional<bool> cutout;
    std::optional<float> hardness;
    std::optional<std::string> tool;
    std::optional<bool> needsTool;
    std::optional<int> lightLevel;
    std::array<float, 3> lightColor{ 1.0f, 1.0f, 1.0f };
    std::optional<int> lightAbsorb;
    std::optional<std::string> tint;      // "grass" | "foliage" | "none": the biome colour the block follows
    std::optional<bool> tinted;           // takes a biome tint at all, without the game saying so
    std::optional<std::string> waving;    // "water" | "leaves" | "plant" | "none"
    std::vector<std::string> keys;        // which properties are set, in the order given (for list / explain)
};

// What is known about a block when asking
struct Query {
    const std::string& name;
    const std::string& pattern;
    bool cutout = false;
};

struct State {
    std::mutex m;
    std::vector<Rule> rules;
    unsigned version = 1;      // up with every change, so caches (the light table) know to look again
    unsigned seq = 0;
    bool seeded = false;
};
inline State& state() { static State s; return s; }

inline bool contains(const std::string& s, const std::string& part) { return !part.empty() && s.find(part) != std::string::npos; }

inline bool matches(const Rule& r, const Query& q) {
    bool hit = false;
    for (const auto& w : r.words) if (contains(q.name, w)) { hit = true; break; }
    if (!hit) for (const auto& e : r.exact) if (q.name == e) { hit = true; break; }
    if (!hit) for (const auto& p : r.patterns) if (q.pattern == p) { hit = true; break; }
    if (!hit) return false;
    for (const auto& x : r.except) if (contains(q.name, x)) return false;
    if (!r.onlyPatterns.empty() && std::find(r.onlyPatterns.begin(), r.onlyPatterns.end(), q.pattern) == r.onlyPatterns.end()) return false;
    if (r.cutout && *r.cutout != q.cutout) return false;
    return true;
}

inline void sortRules(std::vector<Rule>& v) {   // priority high -> low, stable (so the first added stays first)
    std::stable_sort(v.begin(), v.end(), [](const Rule& a, const Rule& b) { return a.priority > b.priority; });
}

inline Rule make(const char* id, std::initializer_list<const char*> words) {
    Rule r; r.id = id; r.builtin = true;
    for (const char* w : words) r.words.push_back(w);
    return r;
}

// The rules the engine starts with: the same answers the name checks in BlockDefs.cpp and Light.cpp gave.
inline void seed(std::vector<Rule>& v) {
    auto dig = [&](const char* id, std::initializer_list<const char*> words, float hardness, const char* tool = nullptr) {
        Rule r = make(id, words); r.hardness = hardness; r.keys.push_back("hardness");
        if (tool) { r.tool = tool; r.keys.push_back("tool"); }
        v.push_back(r);
    };
    dig("engine:unbreakable", { "bedrock", "barrier" }, -1.0f);
    { Rule r = make("engine:plants", { "flower", "short_grass", "sapling", "mushroom", "torch" }); r.patterns = { "plantlike" };
      r.hardness = 0.0f; r.keys = { "hardness" }; v.push_back(r); }
    dig("engine:leaves_dig", { "leaves" }, 0.0f);
    dig("engine:glass_ice", { "glass", "ice" }, 0.45f);
    dig("engine:obsidian", { "obsidian" }, 50.0f, "pickaxe");
    dig("engine:ore", { "ore" }, 3.0f, "pickaxe");
    dig("engine:stone", { "stone", "cobble", "brick", "andesite", "granite", "diorite", "deepslate" }, 1.5f, "pickaxe");
    dig("engine:wood", { "log", "wood", "planks", "plank" }, 2.0f, "axe");
    dig("engine:soil", { "sand", "gravel", "dirt", "grass", "clay", "snow", "farmland" }, 0.6f, "shovel");

    struct Glow { const char* word; int level; float r, g, b; };
    static const Glow glows[] = {   // order matters ("sea_lantern" is caught by "lantern", as it always was)
        { "lava", 15, 1.00f, 0.60f, 0.25f }, { "torch", 14, 1.00f, 0.85f, 0.60f }, { "lantern", 15, 1.00f, 0.88f, 0.65f },
        { "glowstone", 15, 1.00f, 0.90f, 0.70f }, { "fire", 15, 1.00f, 0.70f, 0.35f }, { "sea_lantern", 15, 0.80f, 0.95f, 1.00f },
    };
    for (const Glow& g : glows) {
        Rule r = make((std::string("engine:light_") + g.word).c_str(), { g.word });
        r.id = std::string("engine:light_") + g.word;
        r.lightLevel = g.level; r.lightColor = { g.r, g.g, g.b }; r.keys = { "light" };
        v.push_back(r);
    }
    { Rule r = make("engine:leaves_absorb", { "leaves" }); r.cutout = true; r.lightAbsorb = 1; r.keys = { "light_absorb" }; v.push_back(r); }

    { Rule r = make("engine:tinted", {}); r.exact = { "grass", "short_grass" }; r.tinted = true; r.keys = { "tinted" }; v.push_back(r); }
    { Rule r = make("engine:tint_grass", { "grass" }); r.tint = "grass"; r.keys = { "tint" }; v.push_back(r); }
    { Rule r = make("engine:tint_foliage", { "leaves" }); r.tint = "foliage"; r.keys = { "tint" }; v.push_back(r); }

    { Rule r = make("engine:wave_water", {}); r.exact = { "lily_pad" }; r.waving = "water"; r.keys = { "waving" }; v.push_back(r); }
    { Rule r = make("engine:wave_leaves", { "leaves" }); r.onlyPatterns = { "", "cube" }; r.waving = "leaves"; r.keys = { "waving" }; v.push_back(r); }
    { Rule r = make("engine:wave_plants", {}); r.patterns = { "plantlike" }; r.except = { "torch", "lantern", "sign" };
      r.waving = "plant"; r.keys = { "waving" }; v.push_back(r); }
}

inline void ensureSeeded(State& s) {
    if (s.seeded) return;
    s.seeded = true;
    seed(s.rules);
}

// First matching rule that says the property (`says` picks which one)
template <class F>
inline std::optional<Rule> first(const Query& q, F says) {
    State& s = state();
    std::lock_guard<std::mutex> lock(s.m);
    ensureSeeded(s);
    for (const Rule& r : s.rules) if (says(r) && matches(r, q)) return r;
    return std::nullopt;
}

inline std::optional<float> hardness(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.hardness.has_value(); });
    return r ? r->hardness : std::nullopt;
}
inline std::optional<std::string> tool(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.tool.has_value(); });
    return r ? r->tool : std::nullopt;
}
inline std::optional<bool> needsTool(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.needsTool.has_value(); });
    return r ? r->needsTool : std::nullopt;
}
inline std::optional<Rule> light(const Query& q) {
    return first(q, [](const Rule& x) { return x.lightLevel.has_value(); });
}
inline std::optional<int> lightAbsorb(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.lightAbsorb.has_value(); });
    return r ? r->lightAbsorb : std::nullopt;
}
inline std::optional<std::string> tint(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.tint.has_value(); });
    return r ? r->tint : std::nullopt;
}
inline bool tinted(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.tinted.has_value(); });
    return r && *r->tinted;
}
inline std::optional<std::string> waving(const Query& q) {
    auto r = first(q, [](const Rule& x) { return x.waving.has_value(); });
    return r ? r->waving : std::nullopt;
}

// ---- changing the table (BlockRulesLua.h) ----
inline unsigned version() { std::lock_guard<std::mutex> l(state().m); return state().version; }
inline void add(Rule r) {
    State& s = state(); std::lock_guard<std::mutex> l(s.m); ensureSeeded(s);
    s.rules.erase(std::remove_if(s.rules.begin(), s.rules.end(), [&](const Rule& x) { return x.id == r.id; }), s.rules.end());   // same id: replaced
    s.rules.push_back(std::move(r)); sortRules(s.rules); ++s.version;
}
inline bool remove(const std::string& id) {
    State& s = state(); std::lock_guard<std::mutex> l(s.m); ensureSeeded(s);
    const size_t before = s.rules.size();
    s.rules.erase(std::remove_if(s.rules.begin(), s.rules.end(), [&](const Rule& x) { return x.id == id; }), s.rules.end());
    if (s.rules.size() != before) ++s.version;
    return s.rules.size() != before;
}
inline void clear() { State& s = state(); std::lock_guard<std::mutex> l(s.m); s.seeded = true; s.rules.clear(); ++s.version; }
inline void reset() { State& s = state(); std::lock_guard<std::mutex> l(s.m); s.rules.clear(); s.seeded = false; ensureSeeded(s); ++s.version; }
inline std::vector<Rule> all() { State& s = state(); std::lock_guard<std::mutex> l(s.m); ensureSeeded(s); return s.rules; }

} // namespace blockrules
