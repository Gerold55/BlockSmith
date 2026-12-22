// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// Random texture rotation: engine.get_random_rotation / engine.get_texture_turn (see api/RandomRotation.h).
// (register_block and override_block read `random_rotation` themselves.)
#include "ModApi.h"
#include "../RandomRotation.h"
#include "Block.h"
#include "Types.h"

MODAPI_MODULE(random_rotation, [](sol::table& engine, modapi::Host&) {
    engine["get_random_rotation"] = [](const std::string& blockName) {
        auto& reg = BlockRegistry::getInstance();
        const BlockId id = reg.getBlockId(blockName);
        return std::string(id == 0 ? "none" : randrot::name(reg.getBlock(id).randomRotate));
    };
    engine["get_texture_turn"] = [](int x, int y, int z, const std::string& face) -> int {
        int f = face == "east" ? 0 : face == "west" ? 1 : face == "top" ? 2 : face == "bottom" ? 3 : face == "south" ? 4 : face == "north" ? 5 : -1;
        if (f < 0) throw sol::error("engine.get_texture_turn: face must be top, bottom, north, east, south or west");
        return randrot::turn(x, y, z, f);
    };
});
