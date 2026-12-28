// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// An attack cooldown any game may turn on: engine.set_attack_speed(item, hits_per_second). After an attack (or
// changing what is held) a hit is weak until the charge has come back. The charge (0..1) goes with each hit: the
// 4th argument of entities.get_attack_damage and info.charge in on_player_hit. A bar under the crosshair shows it.
#pragma once
#include <algorithm>
#include <string>
#include <unordered_map>

namespace attackcharge {
    inline std::unordered_map<std::string, float> speeds;   // item ("" = an empty hand) -> attacks a second
    inline float current = 1.0f;       // the charge of the hit being handled now
    inline float since = 100.0f;       // seconds since this game's own player last attacked or changed item
    inline std::string held;

    inline bool on() { return !speeds.empty(); }
    inline float seconds() {
        auto it = speeds.find(held);
        if (it == speeds.end()) it = speeds.find("");
        return it == speeds.end() || it->second <= 0.0f ? 0.0f : 1.0f / it->second;
    }
    inline float charge() {
        const float t = seconds();
        return t <= 0.0f ? 1.0f : std::clamp(since / t, 0.0f, 1.0f);
    }
    inline void update(float dt, const std::string& item) {
        if (item != held) { held = item; since = 0.0f; }
        since = std::min(100.0f, since + dt);
    }
    inline void attacked() { current = charge(); since = 0.0f; }
}
