// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Animated block models: a model block (a block with a "model") that turns about an axis through its middle, drawn by the client.
// One draw call as before, no entity per block: a shaft, a cogwheel, a fan or a water wheel that spins costs what a still one costs.
//
//   engine.set_block_spin(x, y, z, ax, ay, az, degrees_per_second [, offset_degrees])   it turns about the world axis (ax,ay,az) through the block's middle
//   engine.clear_block_spin(x, y, z)       engine.clear_block_spins()
//   engine.get_block_spin(x, y, z) -> ax, ay, az, rate, offset | nil
//
// It is what THIS game draws (the client's picture; nothing is saved or sent). A server tells its players with lualib/blockanim.lua, which also
// sends it to whoever joins and stops it when the block goes. The angle is a function of the clock (not stepped per frame), so a block drawn twice in
// a frame (reflections) turns at the right speed, a rate change carries on from the angle it had, and two blocks given the same rate stay in step.
// A spin belongs to the model block that was there when it was first drawn: if that cell becomes another block the spin is dropped.

#include <glm/glm.hpp>
#include <glm/gtc/matrix_transform.hpp>
#include <sol/sol.hpp>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <string>
#include <unordered_map>

namespace blockspin {

struct Spin {
    glm::vec3 axis{ 0.0f, 1.0f, 0.0f };
    float rate = 0.0f;       // degrees per second
    float offset = 0.0f;     // degrees added (cogs that mesh are half a tooth apart)
    float base = 0.0f;       // the angle it had when the rate last changed
    double t0 = 0.0;         // ...and when
    std::string name;        // the block it was first drawn as ("" until then)
};

inline double now() {
    static const auto start = std::chrono::steady_clock::now();
    return std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
}
inline uint64_t key(int x, int y, int z) {
    return (static_cast<uint64_t>(static_cast<uint32_t>(x) & 0x3FFFFFu) << 42) | (static_cast<uint64_t>(static_cast<uint32_t>(z) & 0x3FFFFFu) << 20) |
           static_cast<uint64_t>(static_cast<uint32_t>(y) & 0xFFFFFu);
}
inline std::unordered_map<uint64_t, Spin>& all() { static std::unordered_map<uint64_t, Spin> m; return m; }
inline bool active() { return !all().empty(); }
inline float angleOf(const Spin& s, double t) {
    return static_cast<float>(std::fmod(static_cast<double>(s.base) + static_cast<double>(s.rate) * (t - s.t0), 360.0)) + s.offset;
}

inline void set(int x, int y, int z, glm::vec3 axis, float rate, float offset) {
    const float len = glm::length(axis);
    if (!(len > 1e-6f) || !std::isfinite(rate + offset)) return;
    auto& m = all();
    if (m.size() >= 20000 && !m.count(key(x, y, z))) return;       // (a runaway mod)
    const bool had = m.count(key(x, y, z)) > 0;
    Spin& s = m[key(x, y, z)];
    const double t = now();
    s.base = had ? static_cast<float>(std::fmod(angleOf(s, t) - s.offset, 360.0)) : 0.0f;       // (a rate change carries on from the angle it had)
    s.axis = axis / len; s.rate = rate; s.offset = offset; s.t0 = t;
}

// Turns `world` (already at the block's foot, centre of its base) about the spin's axis through the middle of the cell
inline void apply(glm::mat4& world, int x, int y, int z, const std::string& blockName) {
    auto& m = all();
    const auto it = m.find(key(x, y, z));
    if (it == m.end()) return;
    Spin& s = it->second;
    if (s.name.empty()) s.name = blockName;
    else if (s.name != blockName) { m.erase(it); return; }
    world = glm::translate(world, glm::vec3(0.0f, 0.5f, 0.0f));
    world = glm::rotate(world, glm::radians(angleOf(s, now())), s.axis);
    world = glm::translate(world, glm::vec3(0.0f, -0.5f, 0.0f));
}

inline void install(sol::table& engineTable) {
    engineTable["set_block_spin"] = [](int x, int y, int z, double ax, double ay, double az, double rate, sol::optional<double> offset) {
        if (!std::isfinite(ax + ay + az + rate)) throw sol::error("engine.set_block_spin: a number is not finite");
        if (rate == 0.0 && !offset) { all().erase(key(x, y, z)); return; }
        set(x, y, z, glm::vec3(static_cast<float>(ax), static_cast<float>(ay), static_cast<float>(az)), static_cast<float>(rate), static_cast<float>(offset.value_or(0.0)));
    };
    engineTable["clear_block_spin"] = [](int x, int y, int z) { all().erase(key(x, y, z)); };
    engineTable["clear_block_spins"] = []() { all().clear(); };
    engineTable["get_block_spin"] = [](int x, int y, int z, sol::this_state ts) {
        sol::state_view lv(ts);
        const auto it = all().find(key(x, y, z));
        if (it == all().end()) return std::make_tuple(sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil), sol::make_object(lv, sol::lua_nil));
        const Spin& s = it->second;
        return std::make_tuple(sol::make_object(lv, s.axis.x), sol::make_object(lv, s.axis.y), sol::make_object(lv, s.axis.z), sol::make_object(lv, s.rate), sol::make_object(lv, s.offset));
    };
}

}  // namespace blockspin
