// World queries for mods: what the crosshair is on, rays, searching an area.
//   engine.get_pointed_block([range])                -> { x, y, z, nx, ny, nz, name, meta, distance } or nil
//   engine.raycast(ox, oy, oz, dx, dy, dz [, range]) -> the same table for any ray (the direction needn't be unit length)
//   engine.find_blocks(x1, y1, z1, x2, y2, z2, name [, max]) -> { {x,y,z}, ... }   in a box of at most 32768 blocks;
//                                                    name may be "air" or any block name; "*" = anything but air
#include "ModApi.h"
#include "World.h"
#include "Player.h"
#include "Raycast.h"
#include "Block.h"
#include <algorithm>
#include <cmath>

namespace {
sol::object hitTable(sol::state_view lv, World& w, const glm::vec3& origin, const glm::vec3& dir, float range) {
    const RaycastResult hit = raycastBlock(origin, dir, range, w);
    if (!hit.hit) return sol::make_object(lv, sol::lua_nil);
    const BlockId id = w.getBlockAt(hit.blockPos);
    if (id == 0) return sol::make_object(lv, sol::lua_nil);
    sol::table t = lv.create_table();
    t["x"] = hit.blockPos.x; t["y"] = hit.blockPos.y; t["z"] = hit.blockPos.z;
    t["nx"] = hit.faceNormal.x; t["ny"] = hit.faceNormal.y; t["nz"] = hit.faceNormal.z;
    t["name"] = BlockRegistry::getInstance().getBlock(id).name;
    t["meta"] = static_cast<int>(w.getMetadataAt(hit.blockPos));
    t["distance"] = glm::distance(origin, hit.hitPoint);
    return sol::make_object(lv, t);
}
}   // namespace

MODAPI_MODULE(world_query, [](sol::table& engine, modapi::Host& host) {
    engine["get_pointed_block"] = [&host](sol::optional<float> range, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        World* w = host.world ? host.world() : nullptr;
        Player* p = host.player ? host.player() : nullptr;
        if (!w || !p) return sol::make_object(lv, sol::lua_nil);
        const float yaw = glm::radians(p->yaw), pitch = glm::radians(p->pitch);
        const glm::vec3 d = glm::normalize(glm::vec3(std::cos(yaw) * std::cos(pitch), std::sin(pitch), std::sin(yaw) * std::cos(pitch)));
        return hitTable(lv, *w, p->eyePosition(), d, std::clamp(range.value_or(6.0f), 1.0f, 16.0f));
    };
    engine["raycast"] = [&host](float ox, float oy, float oz, float dx, float dy, float dz, sol::optional<float> range,
                                sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        World* w = host.world ? host.world() : nullptr;
        glm::vec3 d(dx, dy, dz);
        if (!w || !std::isfinite(glm::length(d)) || glm::length(d) < 1e-6f) return sol::make_object(lv, sol::lua_nil);
        return hitTable(lv, *w, glm::vec3(ox, oy, oz), glm::normalize(d), std::clamp(range.value_or(16.0f), 1.0f, 128.0f));
    };
    engine["find_blocks"] = [&host](int x1, int y1, int z1, int x2, int y2, int z2, const std::string& name,
                                    sol::optional<int> maxCount, sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        World* w = host.world ? host.world() : nullptr;
        if (!w) return out;
        if (x1 > x2) std::swap(x1, x2);
        if (y1 > y2) std::swap(y1, y2);
        if (z1 > z2) std::swap(z1, z2);
        const long long volume = static_cast<long long>(x2 - x1 + 1) * (y2 - y1 + 1) * (z2 - z1 + 1);
        if (volume > 32768) throw sol::error("engine.find_blocks: at most 32768 blocks in the box");
        const int limit = std::clamp(maxCount.value_or(4096), 1, 32768);
        const bool any = name == "*";
        const BlockId want = any ? 0 : BlockRegistry::getInstance().getBlockId(name);
        if (!any && want == 0 && name != "air") return out;
        int n = 0;
        for (int x = x1; x <= x2 && n < limit; ++x)
            for (int y = y1; y <= y2 && n < limit; ++y)
                for (int z = z1; z <= z2 && n < limit; ++z) {
                    const BlockId id = w->getBlockAt(glm::ivec3(x, y, z));
                    if (any ? id != 0 : id == want) { sol::table c = lv.create_table(); c["x"] = x; c["y"] = y; c["z"] = z; out[++n] = c; }
                }
        return out;
    };
});
