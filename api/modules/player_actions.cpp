// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// The player, for mods.
//   engine.dig_block(x, y, z)   dug in the next frame the way the player's own digging does it: drops, tool wear
//                               (on_block_broken), hunger (on_dig_block), particles and sound. Creative: it just breaks.
//                               can_dig_block(x, y, z, block, item) may refuse it.
//   engine.get_held_item()      -> { name, count, slot } or nil (slot counts from 1)
#include "ModApi.h"
#include "World.h"
#include "Hotbar.h"
#include "Block.h"

MODAPI_MODULE(player, [](sol::table& engine, modapi::Host& host) {
    engine["dig_block"] = [&host](int x, int y, int z) {
        if (!host.world || !host.world()) return;
        if (modapi::digQueue().size() > 4096) return;
        modapi::digQueue().emplace_back(x, y, z);
    };
    engine["get_held_item"] = [&host](sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        Hotbar* h = host.hotbar ? host.hotbar() : nullptr;
        if (!h) return sol::make_object(lv, sol::lua_nil);
        const HotbarSlot s = h->getSlot(h->activeSlot);
        if (s.blockId == 0) return sol::make_object(lv, sol::lua_nil);
        sol::table t = lv.create_table();
        t["name"] = BlockRegistry::getInstance().getBlock(s.blockId).name;
        t["count"] = s.count;
        t["slot"] = h->activeSlot + 1;
        return sol::make_object(lv, t);
    };
});
