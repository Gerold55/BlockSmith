// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Item cooldowns: an item that was just used cannot be used again for a while (ender pearls, shields, wands, grenades).
// The cooldown belongs to the ITEM NAME (every stack of it, like Minecraft), shows as a grey sweep over its hotbar slot,
// and blocks right-click use and placing of that item while it runs.
//   itemcd::start("magic:wand", 3.0)      itemcd::remaining(name) -> seconds left (0 = ready)
//   itemcd::fraction(name) -> 1 just started ... 0 ready          itemcd::clear(name) / clearAll()
// Lua (EngineLua.cpp):  hotbar.set_cooldown(item, seconds)  hotbar.get_cooldown(item) -> left, total
//                       hotbar.clear_cooldown(item)         engine.register_item_use(item, fn, { cooldown = 3 })  (starts after a use that returned true)
#include <chrono>
#include <string>
#include <unordered_map>

namespace itemcd {

struct Entry { double endAt = 0, total = 0; };
inline double now() {
    using namespace std::chrono;
    return duration_cast<duration<double>>(steady_clock::now().time_since_epoch()).count();
}
inline std::unordered_map<std::string, Entry>& table() { static std::unordered_map<std::string, Entry> t; return t; }
// seconds a use of the item costs, set by engine.register_item_use(item, fn, { cooldown = s })
inline std::unordered_map<std::string, double>& useCost() { static std::unordered_map<std::string, double> t; return t; }

inline void start(const std::string& item, double seconds) {
    if (item.empty() || item == "air") return;
    if (seconds <= 0) { table().erase(item); return; }
    table()[item] = Entry{ now() + seconds, seconds };
}
inline double remaining(const std::string& item) {
    auto it = table().find(item);
    if (it == table().end()) return 0.0;
    const double left = it->second.endAt - now();
    if (left <= 0) { table().erase(it); return 0.0; }
    return left;
}
inline double total(const std::string& item) {
    auto it = table().find(item);
    return it == table().end() ? 0.0 : it->second.total;
}
inline bool active(const std::string& item) { return !table().empty() && remaining(item) > 0.0; }
inline float fraction(const std::string& item) {
    const double left = remaining(item), tot = total(item);
    return (left > 0 && tot > 0) ? static_cast<float>(left / tot) : 0.0f;
}
inline void clear(const std::string& item) { table().erase(item); }
inline void clearAll() { table().clear(); }

}  // namespace itemcd
