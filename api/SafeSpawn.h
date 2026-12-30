// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Safe spawn: a player who would appear in water, lava, a lake's bed, on a tree top or in a hazard is put on the nearest safe piece of land instead.
//
//   safespawn::find(world, x, z, radius, ensure) -> Result{ found, x, y, z }
//   engine.set_safe_spawn(true|false)   engine.get_safe_spawn()      (this game / singleplayer; a dedicated server: environment BS_SAFE_SPAWN=0 turns it off)
//
// A column is safe when the topmost solid thing is a walkable block that is not a fluid, not a leaf canopy and not a hazard (lava, fire, cactus, magma),
// with two free cells above it. The wanted cell must also have safe columns two blocks around it, so a player does not appear on a one-block island or
// the very rim of a lake. If the wanted column is already safe nothing moves (normal worlds spawn exactly as before). Otherwise rings grow outwards from
// the wanted place and the nearest safe cell wins; with `ensure` the search asks for chunks to be loaded as it reaches them (a server), without it only
// loaded chunks count (a client still loading: the caller tries again next frame).

#include "World.h"
#include "Block.h"
#include "Types.h"
#include "Fluids.h"
#include <cstdlib>
#include <cmath>
#include <functional>
#include <string>

namespace safespawn {

inline bool& enabled() {
    static bool e = !(std::getenv("BS_SAFE_SPAWN") && std::string(std::getenv("BS_SAFE_SPAWN")) == "0");
    return e;
}
struct Result { bool found = false; int x = 0, y = 0, z = 0; };

inline bool hazardName(const std::string& n) {
    for (const char* bad : { "lava", "fire", "cactus", "magma", "campfire", "sweet_berry", "trap", "spike" })
        if (n.find(bad) != std::string::npos) return true;
    return false;
}
inline bool isFluidName(const std::string& n) {          // (a block named like a fluid: water, lava, water_flowing, lava_source ...; not watermelon)
    for (const char* f : { "water", "lava" }) { const std::string s(f); if (n == s || n.rfind(s + "_", 0) == 0 || n.find("_" + s) != std::string::npos) return true; }
    return false;
}
// the feet height of a safe standing place in column x, z (-1: none)
inline int safeFeet(const World& w, int x, int z) {
    auto& reg = BlockRegistry::getInstance();
    auto& fl = FluidRegistry::get();
    fl.ensureFresh();                                                     // (a dedicated server never meshes: the fluids' block ids may not be read yet)
    for (int y = w.maxY(); y >= 0; --y) {   // (a safe spawn is above 0: -1 means none)
        const BlockId id = w.getBlockAt(glm::ivec3(x, y, z));
        if (id == 0) continue;
        if (fl.forBlock(id) || isFluidName(reg.getBlock(id).name)) return -1;   // water, lava, any fluid: the surface or what lies under it
        const BlockProperty& p = reg.getBlock(id);
        if (!p.isWalkable) continue;                                      // plants, torches, snow layers... stand "in" them
        if (hazardName(p.name) || p.name.find("leaves") != std::string::npos || p.name.find("leaf") != std::string::npos) return -1;
        for (int up = 1; up <= 2; ++up) {                                 // two free cells above
            const BlockId a = w.getBlockAt(glm::ivec3(x, y + up, z));
            if (a == 0) continue;
            if (fl.forBlock(a) || isFluidName(reg.getBlock(a).name)) return -1;
            if (reg.getBlock(a).isWalkable) return -1;
        }
        return y + 1;
    }
    return -1;
}
inline bool roomy(const World& w, int x, int z) {                         // this column and the ones two blocks around it are safe
    if (safeFeet(w, x, z) < 0) return false;
    static const int d[4][2] = { {2, 0}, {-2, 0}, {0, 2}, {0, -2} };
    for (auto& o : d) if (safeFeet(w, x + o[0], z + o[1]) < 0) return false;
    return true;
}
inline Result find(const World& w, int x0, int z0, int radius, const std::function<void(int, int)>& ensure = nullptr) {
    Result nearBest;                                                          // the nearest merely-safe cell (when none is roomy)
    if (ensure) ensure(x0, z0);
    if (roomy(w, x0, z0)) return { true, x0, safeFeet(w, x0, z0), z0 };
    for (int r = 1; r <= radius; ++r) {
        const int step = r <= 24 ? 1 : 3;                                  // far out, look at every third cell
        for (int dx = -r; dx <= r; dx += step) {
            for (int dz = -r; dz <= r; dz += step) {
                if (std::max(std::abs(dx), std::abs(dz)) != r && !(step > 1 && std::max(std::abs(dx), std::abs(dz)) > r - step)) continue;
                const int x = x0 + dx, z = z0 + dz;
                if (ensure) { ensure(x, z); ensure(x + 2, z + 2); ensure(x - 2, z - 2); }
                if (roomy(w, x, z)) return { true, x, safeFeet(w, x, z), z };
                if (!nearBest.found) { const int f = safeFeet(w, x, z); if (f >= 0) nearBest = { true, x, f, z }; }
            }
        }
        if (nearBest.found && r >= 12) break;                                  // a lone safe cell is good enough once the roomy ones did not show up nearby
    }
    return nearBest;
}

}  // namespace safespawn
