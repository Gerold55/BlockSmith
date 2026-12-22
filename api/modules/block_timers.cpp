// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Node timers, like Luanti's minetest.get_node_timer: a block runs its on_timer(pos, elapsed) callback some seconds from now.
//   engine.start_block_timer(x, y, z, seconds)    (re)starts the timer of the block there
//   engine.stop_block_timer(x, y, z)
//   engine.get_block_timer(x, y, z)               -> { timeout, elapsed } or nil
// The block's definition has `on_timer = function(pos, elapsed) ... return true end` (true: run again after the same wait).
// Timers run while the world is open on this computer (singleplayer or hosting) and are not saved with the world: a block that
// needs one after a reload starts it again from on_construct / an LBM.
#include "ModApi.h"
#include "World.h"
#include "Block.h"
#include "../../source/BlockCallbacks.h"
#include <map>
#include <tuple>
#include <vector>

namespace {
struct Timer { float timeout = 0, elapsed = 0; };
using Key = std::tuple<int, int, int>;
std::map<Key, Timer>& timers() { static std::map<Key, Timer> t; return t; }
World* lastWorld = nullptr;
}   // namespace

MODAPI_MODULE(block_timers, [](sol::table& engine, modapi::Host& host) {
    engine["start_block_timer"] = [](int x, int y, int z, float seconds) {
        if (seconds <= 0) { timers().erase({ x, y, z }); return; }
        timers()[{ x, y, z }] = Timer{ seconds, 0 };
    };
    engine["stop_block_timer"] = [](int x, int y, int z) { timers().erase({ x, y, z }); };
    engine["get_block_timer"] = [&host](int x, int y, int z) -> sol::object {
        sol::state_view lv(*host.lua);
        auto it = timers().find({ x, y, z });
        if (it == timers().end()) return sol::make_object(lv, sol::lua_nil);
        sol::table t = lv.create_table();
        t["timeout"] = it->second.timeout; t["elapsed"] = it->second.elapsed;
        return sol::make_object(lv, t);
    };
    modapi::addFrameHook([&host](float dt) {
        World* w = host.world ? host.world() : nullptr;
        if (w != lastWorld) { timers().clear(); lastWorld = w; }
        if (!w || timers().empty() || !host.lua) return;
        std::vector<std::pair<Key, Timer>> due;
        for (auto& [k, t] : timers()) { t.elapsed += dt; if (t.elapsed >= t.timeout) due.push_back({ k, t }); }
        for (auto& [k, t] : due) {
            timers().erase(k);
            const glm::ivec3 pos(std::get<0>(k), std::get<1>(k), std::get<2>(k));
            const BlockId id = w->getBlockAt(pos);
            if (id == 0) continue;                                    // the block is gone
            const std::string name = BlockRegistry::getInstance().getBlock(id).name;
            sol::protected_function f = blockcb::find(*host.lua, name, "on_timer");
            if (!f.valid()) continue;
            sol::protected_function_result r = f(blockcb::posTable(*host.lua, pos), t.elapsed);
            if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] " << name << ".on_timer: " << err.what() << std::endl; continue; }
            if (r.get_type() == sol::type::boolean && r.get<bool>() && !timers().count(k)) timers()[k] = Timer{ t.timeout, 0 };
        }
    });
});
