// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// world.set_terrain{...}: what the engine does under a game's generator, for the main world.
//
//   world.set_height(-64, 319)
//   world.set_terrain{
//       fill = "stone",                       -- everything below y 0 starts as this
//       bedrock = "bedrock", bedrock_layers = 5,   -- the ragged floor of the world
//       deep = { full = 0, top = 8,           -- at y <= full every block in `map` is swapped, fading out up to `top`
//                map = { stone = "deepslate", coal_ore = "deepslate_coal_ore" } },
//       noise_caves = { max_y = 320, lava_level = -54, lava = "lava", water = "water",
//                       cheese = 1, spaghetti = 1, noodles = 1, aquifers = 1,
//                       carves = { "stone", "dirt", "grass" } },
//       ores = { { block = "coal_ore", count = 20, size = 17, min = 0, max = 192, shape = "triangle",
//                  -- chunk:set_terrain_ore_scale(x) gives a chunk more or fewer
//                  chance = 1, buried = 0, tag = nil, replaces = { "stone", "deepslate" } } },
//       veins = { { ore = "copper_ore", raw = "raw_copper_block", filler = "granite", min = 0, max = 50 } },
//       -- new chunks next to land saved by an older terrain_version ease their height into it over `range` blocks
//       blend = { range = 24, ground = { "stone", "dirt", "grass", "sand" }, water = "water", sea_level = 62 },
//   }
//
// The generator can tell a chunk to be left alone (chunk:skip_terrain_passes(), for flat worlds) or name what it
// is (chunk:set_terrain_tag("mountains"), for ores with that `tag`).
//
// Order: generate_chunk, then fill, noise caves, the carvers (CaveGenerator), deep swap, veins, ores, bedrock,
// then structure.register_on_generated. Everything is worked out from the seed and world positions, so chunks
// join up whatever order they are made in.
#include "Block.h"
#include "ChunkData.h"
#include "Types.h"
#include "WorldHeight.h"
#include <sol/sol.hpp>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace terrain {

struct Ore {
    std::string block, tag;
    std::vector<std::string> replaces;
    int count = 1, size = 8, minY = 0, maxY = 64;
    bool triangle = false;
    float chance = 1.0f, buried = 0.0f;   // buried: chance a cell touching air is left out
};
struct Vein { std::string ore, raw, filler; int minY = 0, maxY = 50; };
struct Config {
    std::string fill, bedrock;
    int bedrockLayers = 5;
    int deepFull = 0, deepTop = 8;
    std::vector<std::pair<std::string, std::string>> deep;
    bool noise = false;
    int cavesMaxY = 320, lavaLevel = -54;
    std::string lava = "lava", water = "water";
    float cheese = 1, spaghetti = 1, noodles = 1, aquifers = 1;
    std::vector<std::string> carves;
    std::vector<Ore> ores;
    std::vector<Vein> veins;
    int blendRange = 0, seaLevel = 62;
    std::vector<std::string> blendGround;
    std::string blendWater = "water";
};

inline std::mutex& mutex_() { static std::mutex m; return m; }
inline std::shared_ptr<const Config>& slot() { static std::shared_ptr<const Config> c; return c; }
inline std::shared_ptr<const Config> get() { std::lock_guard<std::mutex> l(mutex_()); return slot(); }
inline void reset() { std::lock_guard<std::mutex> l(mutex_()); slot().reset(); }

inline std::vector<std::string> names(const sol::object& o) {
    std::vector<std::string> out;
    if (o.get_type() != sol::type::table) return out;
    sol::table t = o.as<sol::table>();
    for (size_t i = 1; i <= t.size(); ++i) { sol::optional<std::string> s = t[i]; if (s) out.push_back(*s); }
    return out;
}

inline void set(const sol::table& t) {
    auto c = std::make_shared<Config>();
    if (sol::optional<sol::table> b = t["blend"]) {
        c->blendRange = std::clamp(b->get_or("range", 24), 0, 48);
        c->seaLevel = b->get_or("sea_level", 62);
        c->blendWater = b->get_or<std::string>("water", "water");
        const sol::object g = (*b)["ground"];
        c->blendGround = names(g);
    }
    c->fill = t.get_or<std::string>("fill", "stone");
    c->bedrock = t.get_or<std::string>("bedrock", "");
    c->bedrockLayers = std::clamp(t.get_or("bedrock_layers", 5), 0, 16);
    if (sol::optional<sol::table> d = t["deep"]) {
        c->deepFull = d->get_or("full", 0);
        c->deepTop = std::max(c->deepFull, d->get_or("top", c->deepFull + 8));
        if (sol::optional<sol::table> m = (*d)["map"])
            for (auto& kv : *m) if (kv.first.is<std::string>() && kv.second.is<std::string>())
                c->deep.emplace_back(kv.first.as<std::string>(), kv.second.as<std::string>());
        std::sort(c->deep.begin(), c->deep.end());
    }
    if (sol::optional<sol::table> n = t["noise_caves"]) {
        c->noise = true;
        c->cavesMaxY = n->get_or("max_y", 320);
        c->lavaLevel = n->get_or("lava_level", -54);
        c->lava = n->get_or<std::string>("lava", "lava");
        c->water = n->get_or<std::string>("water", "water");
        c->cheese = n->get_or("cheese", 1.0f); c->spaghetti = n->get_or("spaghetti", 1.0f);
        c->noodles = n->get_or("noodles", 1.0f); c->aquifers = n->get_or("aquifers", 1.0f);
        c->carves = names((*n)["carves"]);
    }
    if (sol::optional<sol::table> list = t["ores"]) {
        for (size_t i = 1; i <= list->size(); ++i) {
            sol::table e = (*list)[i];
            Ore o;
            o.block = e.get_or<std::string>("block", "");
            o.tag = e.get_or<std::string>("tag", "");
            o.replaces = names(e["replaces"]);
            o.count = std::clamp(e.get_or("count", 1), 0, 256);
            o.size = std::clamp(e.get_or("size", 8), 1, 64);
            o.minY = e.get_or("min", 0); o.maxY = std::max(o.minY, e.get_or("max", 64));
            o.triangle = e.get_or<std::string>("shape", "uniform") == "triangle";
            o.chance = e.get_or("chance", 1.0f); o.buried = e.get_or("buried", 0.0f);
            if (!o.block.empty()) c->ores.push_back(o);
        }
    }
    if (sol::optional<sol::table> list = t["veins"]) {
        for (size_t i = 1; i <= list->size(); ++i) {
            sol::table e = (*list)[i];
            c->veins.push_back(Vein{ e.get_or<std::string>("ore", ""), e.get_or<std::string>("raw", ""),
                                     e.get_or<std::string>("filler", ""), e.get_or("min", 0), e.get_or("max", 50) });
        }
    }
    std::lock_guard<std::mutex> l(mutex_());
    slot() = std::move(c);
}

// ---- noise and dice (by world position, so neighbouring chunks agree) ----
inline uint32_t mix(uint32_t a) { a ^= a >> 16; a *= 0x7feb352dU; a ^= a >> 15; a *= 0x846ca68bU; a ^= a >> 16; return a; }
inline uint32_t hash3(int x, int y, int z, uint32_t s) {
    return mix(static_cast<uint32_t>(x) * 374761393U ^ mix(static_cast<uint32_t>(y) * 668265263U ^ mix(static_cast<uint32_t>(z) * 2246822519U ^ s)));
}
struct Dice {
    uint32_t state;
    float next() { state = mix(state + 0x9e3779b9U); return static_cast<float>(state >> 8) / 16777216.0f; }
    int range(int lo, int hi) { return lo + std::min(hi - lo, static_cast<int>(next() * static_cast<float>(hi - lo + 1))); }
};
inline float fade(float t) { return t * t * (3.0f - 2.0f * t); }
inline float noise(float x, float y, float z, uint32_t s) {   // -1..1, smooth
    const int xi = static_cast<int>(std::floor(x)), yi = static_cast<int>(std::floor(y)), zi = static_cast<int>(std::floor(z));
    const float fx = fade(x - xi), fy = fade(y - yi), fz = fade(z - zi);
    auto v = [&](int dx, int dy, int dz) { return static_cast<float>(hash3(xi + dx, yi + dy, zi + dz, s) >> 8) / 16777216.0f; };
    auto lerp = [](float a, float b, float t) { return a + (b - a) * t; };
    const float low = lerp(lerp(v(0, 0, 0), v(1, 0, 0), fx), lerp(v(0, 0, 1), v(1, 0, 1), fx), fz);
    const float high = lerp(lerp(v(0, 1, 0), v(1, 1, 0), fx), lerp(v(0, 1, 1), v(1, 1, 1), fx), fz);
    return lerp(low, high, fy) * 2.0f - 1.0f;
}

// ---- aquifers: the world in boxes of 48 x 20 x 48; some hold water (deep down, some lava) to a level ----
struct Pool { bool wet = false, lava = false; int level = 0; };
inline Pool pool(int x, int y, int z, uint32_t seed, float amount) {
    auto div = [](int a, int b) { return a >= 0 ? a / b : -((-a + b - 1) / b); };
    const int gx = div(x, 48), gy = div(y, 20), gz = div(z, 48);
    Dice d{ hash3(gx, gy, gz, seed ^ 0xA0F1U) };
    Pool p;
    if (d.next() >= 0.22f * amount) return p;
    p.wet = true;
    p.level = gy * 20 + d.range(4, 17);
    p.lava = p.level < 0 && d.next() < 0.3f;
    return p;
}

inline BlockId idOf(const std::string& n) { return n.empty() ? BlockId(0) : BlockRegistry::getInstance().getBlockId(n); }

// ---- blending new land into old ----
// The world says where old land is: fill `old` and return true if chunk cx, cz is saved, was made by an older
// terrain version and is being kept as it is. Called from generator threads.
using OldChunkSource = std::function<bool(int cx, int cz, ChunkData& old)>;
struct OldSurface {
    int16_t ground[CHUNK_WIDTH][CHUNK_WIDTH];
    bool wet[CHUNK_WIDTH][CHUNK_WIDTH];
    BlockId top[CHUNK_WIDTH][CHUNK_WIDTH], under[CHUNK_WIDTH][CHUNK_WIDTH];       // what the old ground was made of
    uint32_t tint[ChunkData::kTintChannels][CHUNK_WIDTH][CHUNK_WIDTH];            // and its biome colours
    std::map<BlockId, int> groundCount, coverCount;                                 // for world.get_old_terrain
    int waterColumns = 0, meanHeight = 0;
};
struct BlendState {
    std::mutex lock;
    OldChunkSource source;
    std::map<std::pair<int, int>, std::shared_ptr<const OldSurface>> seen;   // (null: no old land there)
};
inline BlendState& blendState() { static BlendState s; return s; }
inline void setBlendSource(OldChunkSource f) {
    BlendState& s = blendState();
    std::lock_guard<std::mutex> l(s.lock);
    s.source = std::move(f);
    s.seen.clear();
}

inline std::vector<bool> idSet(const std::vector<std::string>& list) {
    std::vector<bool> out(65536, false);
    for (const auto& n : list) if (const BlockId id = idOf(n)) out[id] = true;
    return out;
}
inline int groundAt(const ChunkData& d, int x, int z, const std::vector<bool>& ground) {
    for (int y = worldheight::overworld().hi; y >= 0; --y) if (ground[d.getLocalBlock(x, y, z)]) return y;
    return -1;
}

inline std::shared_ptr<const OldSurface> oldSurface(int cx, int cz, const std::vector<bool>& ground, BlockId water, int seaLevel) {
    BlendState& s = blendState();
    std::lock_guard<std::mutex> l(s.lock);
    if (!s.source) return nullptr;
    const auto it = s.seen.find({cx, cz});
    if (it != s.seen.end()) return it->second;
    std::shared_ptr<OldSurface> out;
    auto old = std::make_unique<ChunkData>();
    if (s.source(cx, cz, *old)) {
        out = std::make_shared<OldSurface>();
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z) {
                out->ground[x][z] = static_cast<int16_t>(groundAt(*old, x, z, ground));
                out->wet[x][z] = water != 0 && old->getLocalBlock(x, seaLevel, z) == water;
                const int g = out->ground[x][z];
                out->top[x][z] = g >= 0 ? old->getLocalBlock(x, g, z) : BlockId(0);
                const BlockId below = g >= 1 ? old->getLocalBlock(x, g - 1, z) : BlockId(0);
                out->under[x][z] = ground[below] ? below : out->top[x][z];
                for (int c = 0; c < ChunkData::kTintChannels; ++c) out->tint[c][x][z] = old->getColumnTint(x, z, c);
                if (out->wet[x][z]) ++out->waterColumns;
                if (g >= 0) {
                    ++out->groundCount[out->top[x][z]];
                    for (int y = g + 1; y <= std::min(g + 40, worldheight::overworld().hi); ++y)    // what grows or lies on it
                        if (const BlockId id = old->getLocalBlock(x, y, z)) ++out->coverCount[id];
                }
            }
    }
    if (out) {
        int sum = 0, n = 0;
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z) if (out->ground[x][z] >= 0) { sum += out->ground[x][z]; ++n; }
        out->meanHeight = n ? sum / n : 0;
    }
    s.seen.emplace(std::make_pair(cx, cz), out);
    return out;
}

struct Near { std::shared_ptr<const OldSurface> s; int ox, oz; };
inline std::vector<Near> nearOld(int cx, int cz, int reach, const std::vector<bool>& ground, BlockId water, int sea) {
    std::vector<Near> oldNear;
    for (int dx = -reach; dx <= reach; ++dx)
        for (int dz = -reach; dz <= reach; ++dz) {
            if (dx == 0 && dz == 0) continue;
            if (auto s = oldSurface(cx + dx, cz + dz, ground, water, sea)) oldNear.push_back({ s, dx * CHUNK_WIDTH, dz * CHUNK_WIDTH });
        }
    return oldNear;
}

// world.get_old_terrain(cx, cz): what a chunk that an older terrain version made holds, so a generator can carry its
// biomes on into new land. A table { ground = {block = columns}, cover = {block = count}, water = columns,
// height = mean ground y, grass = {r,g,b} };
// nil: not old land; false: this state can't know (no saved world here, e.g. a multiplayer guest).
inline sol::object oldTerrain(int cx, int cz, sol::this_state ts) {
    sol::state_view lua(ts);
    const auto c = get();
    if (!c || c->blendRange <= 0) return sol::make_object(lua, false);
    {
        BlendState& s = blendState();
        std::lock_guard<std::mutex> l(s.lock);
        if (!s.source) return sol::make_object(lua, false);
    }
    const auto old = oldSurface(cx, cz, idSet(c->blendGround), idOf(c->blendWater), std::clamp(c->seaLevel, 0, CHUNK_HEIGHT - 1));
    if (!old) return sol::make_object(lua, sol::lua_nil);
    auto counts = [&](const std::map<BlockId, int>& from) {
        sol::table t = lua.create_table();
        for (const auto& [id, n] : from) t[BlockRegistry::getInstance().getBlock(id).name] = n;
        return t;
    };
    sol::table out = lua.create_table();
    out["ground"] = counts(old->groundCount);
    out["cover"] = counts(old->coverCount);
    out["water"] = old->waterColumns;
    out["height"] = old->meanHeight;
    const uint32_t tint = old->tint[0][8][8];
    if (tint != ChunkData::kNoTint) {
        sol::table g = lua.create_table();
        g[1] = (tint >> 16) & 0xFFu; g[2] = (tint >> 8) & 0xFFu; g[3] = tint & 0xFFu;
        out["grass"] = g;
    }
    return sol::make_object(lua, out);
}

// After the chunk's biome colours are worked out: fade them from the old land's, so grass doesn't change shade on a line
inline void blendTint(ChunkData& chunk, int cx, int cz) {
    const auto c = get();
    if (!c || c->blendRange <= 0 || chunk.skipTerrainPasses) return;
    const int range = std::min(c->blendRange, 48), reach = (range + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
    const std::vector<Near> oldNear = nearOld(cx, cz, reach, idSet(c->blendGround), idOf(c->blendWater),
                                           std::clamp(c->seaLevel, 0, CHUNK_HEIGHT - 1));
    if (oldNear.empty()) return;
    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int z = 0; z < CHUNK_WIDTH; ++z) {
            float closest = 1e9f;
            const Near* nearest = nullptr;
            int ox = 0, oz = 0;
            for (const Near& n : oldNear) {
                const int ex = std::clamp(x, n.ox, n.ox + CHUNK_WIDTH - 1), ez = std::clamp(z, n.oz, n.oz + CHUNK_WIDTH - 1);
                const float d = std::sqrt(static_cast<float>((ex - x) * (ex - x) + (ez - z) * (ez - z)));
                if (d < closest) { closest = d; nearest = &n; ox = ex - n.ox; oz = ez - n.oz; }
            }
            if (!nearest || closest >= static_cast<float>(range)) continue;
            const float k = std::clamp(1.0f - (closest - 1.0f) / static_cast<float>(range), 0.0f, 1.0f);
            for (int ch = 0; ch < ChunkData::kTintChannels; ++ch) {
                const uint32_t was = nearest->s->tint[ch][ox][oz], now = chunk.getColumnTint(x, z, ch);
                if (was == ChunkData::kNoTint || now == ChunkData::kNoTint) continue;
                uint32_t mixed = 0;
                for (int shift = 0; shift <= 16; shift += 8) {
                    const float a = static_cast<float>((now >> shift) & 0xFFu), b = static_cast<float>((was >> shift) & 0xFFu);
                    mixed |= static_cast<uint32_t>(std::lround(a + (b - a) * k)) << shift;
                }
                chunk.setColumnTint(x, z, mixed, ch);
            }
        }
}

// After the passes: raise or lower each column near old land, so the two meet
inline void blend(ChunkData& chunk, int cx, int cz) {
    const auto c = get();
    if (!c || c->blendRange <= 0 || chunk.skipTerrainPasses) return;
    const int range = std::min(c->blendRange, 48), reach = (range + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
    const std::vector<bool> ground = idSet(c->blendGround);
    const BlockId water = idOf(c->blendWater);
    const int sea = std::clamp(c->seaLevel, 0, CHUNK_HEIGHT - 1);
    const int ceiling = worldheight::overworld().hi;
    const std::vector<Near> oldNear = nearOld(cx, cz, reach, ground, water, sea);
    if (oldNear.empty()) return;

    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int z = 0; z < CHUNK_WIDTH; ++z) {
            float sum = 0.0f, weights = 0.0f, closest = 1e9f;
            bool oldWet = false;
            const Near* nearest = nullptr;
            int nx = 0, nz = 0;
            for (const Near& n : oldNear) {
                const int ex = std::clamp(x, n.ox, n.ox + CHUNK_WIDTH - 1), ez = std::clamp(z, n.oz, n.oz + CHUNK_WIDTH - 1);
                const int h = n.s->ground[ex - n.ox][ez - n.oz];
                if (h < 0) continue;
                const float d = std::max(1.0f, std::sqrt(static_cast<float>((ex - x) * (ex - x) + (ez - z) * (ez - z))));
                const float w = 1.0f / (d * d);
                sum += w * static_cast<float>(h);
                weights += w;
                if (d < closest) { closest = d; oldWet = n.s->wet[ex - n.ox][ez - n.oz]; nearest = &n; nx = ex; nz = ez; }
            }
            if (weights <= 0.0f || closest >= static_cast<float>(range)) continue;
            const int g = groundAt(chunk, x, z, ground);
            if (g < 4) continue;
            float k = 1.0f - (closest - 1.0f) / static_cast<float>(range);
            k = k * k * (3.0f - 2.0f * k);
            const float want = static_cast<float>(g) + (sum / weights - static_cast<float>(g)) * k;
            const int t = std::clamp(static_cast<int>(std::lround(want)), 4, ceiling - 4);
            const int delta = t - g;
            auto copy = [&](int from, int to) { chunk.setBlockWithMeta(x, to, z, chunk.getLocalBlock(x, from, z), chunk.getLocalMetadata(x, from, z)); };
            const bool wetHere = water != 0 && g < ceiling && chunk.getLocalBlock(x, g + 1, z) == water;
            if (delta != 0) {
                if (wetHere) {                       // the sea keeps its level: only its floor moves
                    if (delta > 0) {
                        copy(g, t);
                        for (int y = g; y < t; ++y) copy(g - 1, y);
                    } else {
                        copy(g, t);
                        for (int y = t + 1; y <= g; ++y) chunk.setBlock(x, y, z, y <= sea ? water : BlockId(0));
                    }
                } else {                             // dry land moves as a column, with what grows on it
                    const int base = std::max(1, std::min(g, t) - 3);
                    const int from = std::max(1, g - 3);
                    if (delta > 0) {
                        for (int y = ceiling - delta; y >= from; --y) copy(y, y + delta);
                        for (int y = from; y < from + delta; ++y) copy(from - 1, y);
                    } else {
                        for (int y = base; y <= ceiling; ++y) {
                            if (y - delta <= ceiling) copy(y - delta, y);
                            else chunk.setBlock(x, y, z, BlockId(0));
                        }
                    }
                }
            }
            // The old ground's own blocks, in patches that thin out away from it (the edge itself wanders, so no straight stripes)
            if (nearest && !wetHere && !oldWet) {
                const int wx = cx * CHUNK_WIDTH + x, wz = cz * CHUNK_WIDTH + z;
                const float grain = noise(wx / 7.0f, 0.0f, wz / 7.0f, 0x7EAU) * 0.9f       // (-1..1)
                                  + (static_cast<float>(hash3(wx, 0, wz, 0x51DU) % 1000U) / 1000.0f - 0.5f) * 0.5f;
                if (0.5f + grain * 0.6f < k) {
                    const int jx = static_cast<int>(hash3(wx, 1, wz, 0x51DU) % 7U) - 3, jz = static_cast<int>(hash3(wx, 2, wz, 0x51DU) % 7U) - 3;
                    const int ox = std::clamp(nx - nearest->ox + jx, 0, CHUNK_WIDTH - 1), oz = std::clamp(nz - nearest->oz + jz, 0, CHUNK_WIDTH - 1);
                    const BlockId top = nearest->s->top[ox][oz], under = nearest->s->under[ox][oz];
                    if (top != 0 && ground[chunk.getLocalBlock(x, t, z)]) {
                        chunk.setBlock(x, t, z, top);
                        for (int y = t - 1; y >= t - 3 && y > 0; --y) if (ground[chunk.getLocalBlock(x, y, z)]) chunk.setBlock(x, y, z, under);
                    }
                }
            }
            if (oldWet && water != 0)                // old sea beside: no dry pit, and no wall of water
                for (int y = t + 1; y <= sea; ++y) if (chunk.getLocalBlock(x, y, z) == 0) chunk.setBlock(x, y, z, water);
        }
}

// ---- the passes before the carvers: the deep fill and the noise caves ----
inline void fillAndHollow(ChunkData& chunk, int cx, int cz, uint32_t seed) {
    const auto c = get();
    if (!c || chunk.skipTerrainPasses) return;
    const int lo = worldheight::overworld().lo;
    const BlockId fill = idOf(c->fill), bed = idOf(c->bedrock);
    if (lo < 0 && fill != 0) {
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z) {
                const BlockId at0 = chunk.getLocalBlock(x, 0, z);
                if (at0 == 0) continue;                       // (nothing here: a hole to the void stays one)
                if (at0 == bed) chunk.setBlock(x, 0, z, fill);
                for (int y = lo; y < 0; ++y) if (chunk.getLocalBlock(x, y, z) == 0) chunk.setBlock(x, y, z, fill);   // (what the generator put there stays)
            }
    }
    if (!c->noise || chunk.terrainTags.count("no_caves")) return;

    std::vector<uint8_t> carvable(std::max<size_t>(256, BlockRegistry::getInstance().getAllBlocks().size()), 0);
    for (const auto& n : c->carves) { const BlockId id = idOf(n); if (id != 0 && id < carvable.size()) carvable[id] = 1; }
    if (fill != 0 && fill < carvable.size()) carvable[fill] = 1;
    const BlockId water = idOf(c->water), lava = idOf(c->lava);

    int surface[CHUNK_WIDTH][CHUNK_WIDTH];
    bool sea[CHUNK_WIDTH][CHUNK_WIDTH];
    int top = lo;
    const int ceiling = std::min(c->cavesMaxY, worldheight::overworld().hi);
    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int z = 0; z < CHUNK_WIDTH; ++z) {
            int y = ceiling;
            while (y > lo && chunk.getLocalBlock(x, y, z) == 0) --y;
            sea[x][z] = water != 0 && chunk.getLocalBlock(x, y, z) == water;
            while (y > lo && (chunk.getLocalBlock(x, y, z) == 0 || chunk.getLocalBlock(x, y, z) == water)) --y;
            surface[x][z] = y;
            top = std::max(top, y);
        }

    // noise on a grid of 4 cells (the same grid in every chunk), smoothed between
    constexpr int S = 4, N = CHUNK_WIDTH / S + 1;
    const int y0 = (lo >= 0 ? lo / S : -((-lo + S - 1) / S)) * S;
    const int ny = (top - y0) / S + 2;
    enum { kCheese, kSpagA, kSpagB, kNoodA, kNoodB, kThick, kFields };
    std::vector<float> f(static_cast<size_t>(N) * ny * N * kFields);
    auto at = [&](int ix, int iy, int iz, int k) -> float& { return f[((static_cast<size_t>(ix) * ny + iy) * N + iz) * kFields + k]; };
    for (int ix = 0; ix < N; ++ix)
        for (int iy = 0; iy < ny; ++iy)
            for (int iz = 0; iz < N; ++iz) {
                const float x = static_cast<float>(cx * CHUNK_WIDTH + ix * S), y = static_cast<float>(y0 + iy * S), z = static_cast<float>(cz * CHUNK_WIDTH + iz * S);
                at(ix, iy, iz, kCheese) = noise(x / 46, y / 26, z / 46, seed ^ 11U) * 0.72f + noise(x / 19, y / 14, z / 19, seed ^ 12U) * 0.28f;
                at(ix, iy, iz, kSpagA) = noise(x / 52, y / 34, z / 52, seed ^ 21U);
                at(ix, iy, iz, kSpagB) = noise(x / 52, y / 34, z / 52, seed ^ 22U);
                at(ix, iy, iz, kNoodA) = noise(x / 29, y / 25, z / 29, seed ^ 31U);
                at(ix, iy, iz, kNoodB) = noise(x / 29, y / 25, z / 29, seed ^ 32U);
                at(ix, iy, iz, kThick) = noise(x / 90, y / 60, z / 90, seed ^ 41U);
            }

    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int z = 0; z < CHUNK_WIDTH; ++z) {
            const int wx = cx * CHUNK_WIDTH + x, wz = cz * CHUNK_WIDTH + z;
            const int high = surface[x][z] - (sea[x][z] ? 7 : 0);
            for (int y = std::max(lo, y0); y <= high; ++y) {
                const BlockId id = chunk.getLocalBlock(x, y, z);
                if (id == 0 || id >= carvable.size() || !carvable[id]) continue;
                const int ix = x / S, iy = (y - y0) / S, iz = z / S;
                const float tx = static_cast<float>(x % S) / S, ty = static_cast<float>((y - y0) % S) / S, tz = static_cast<float>(z % S) / S;
                auto sample = [&](int k) {
                    auto lerp = [](float a, float b, float t) { return a + (b - a) * t; };
                    const float a = lerp(lerp(at(ix, iy, iz, k), at(ix + 1, iy, iz, k), tx), lerp(at(ix, iy, iz + 1, k), at(ix + 1, iy, iz + 1, k), tx), tz);
                    const float b = lerp(lerp(at(ix, iy + 1, iz, k), at(ix + 1, iy + 1, iz, k), tx), lerp(at(ix, iy + 1, iz + 1, k), at(ix + 1, iy + 1, iz + 1, k), tx), tz);
                    return lerp(a, b, ty);
                };
                const int under = surface[x][z] - y;
                // cheese: big open rooms, fewer near the surface
                bool carve = c->cheese > 0 && under > 10 && sample(kCheese) > 0.46f / c->cheese + (y > 40 ? (y - 40) * 0.004f : 0.0f);
                const float thick = sample(kThick);
                if (!carve && c->spaghetti > 0) {   // long winding tunnels: where two noises are both near 0
                    const float a = sample(kSpagA), b = sample(kSpagB);
                    const float w = (0.085f + 0.035f * thick) * c->spaghetti * (under < 8 ? 0.7f : 1.0f);
                    carve = a * a + b * b < w * w;
                }
                if (!carve && c->noodles > 0 && thick > 0.1f && y < 100 && under > 6) {   // thin ones, in places
                    const float a = sample(kNoodA), b = sample(kNoodB);
                    const float w = 0.062f * c->noodles;
                    carve = a * a + b * b < w * w;
                }
                if (!carve) continue;
                BlockId into = 0;
                if (y <= c->lavaLevel && lava != 0) into = lava;
                else if (c->aquifers > 0) {
                    const Pool p = pool(wx, y, wz, seed, c->aquifers);
                    if (p.wet && y <= p.level) into = p.lava ? lava : water;
                    else {   // a dry cell beside or under a pool stays solid: the pool's wall
                        const int around[5][3] = { {1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}, {0, 1, 0} };
                        bool wall = false;
                        for (const auto& d : around) {
                            const Pool q = pool(wx + d[0], y + d[1], wz + d[2], seed, c->aquifers);
                            if (q.wet && y + d[1] <= q.level && y + d[1] > c->lavaLevel) { wall = true; break; }
                        }
                        if (wall) continue;
                    }
                }
                chunk.setBlockWithMeta(x, y, z, into, 0);
            }
        }
}

// ---- after the carvers: the deep swap, veins, ores and the bedrock floor ----
inline void finish(ChunkData& chunk, int cx, int cz, uint32_t seed) {
    const auto c = get();
    if (!c || chunk.skipTerrainPasses) return;
    const int lo = worldheight::overworld().lo, hi = worldheight::overworld().hi;
    const size_t n = std::max<size_t>(256, BlockRegistry::getInstance().getAllBlocks().size());

    std::vector<BlockId> deep(n, 0);
    for (const auto& kv : c->deep) { const BlockId a = idOf(kv.first), b = idOf(kv.second); if (a != 0 && b != 0 && a < n) deep[a] = b; }
    if (!c->deep.empty()) {
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z)
                for (int y = lo; y <= std::min(c->deepTop, hi); ++y) {
                    const BlockId id = chunk.getLocalBlock(x, y, z);
                    if (id == 0 || id >= n || deep[id] == 0) continue;
                    if (y > c->deepFull) {   // the band where the two mix
                        const float share = static_cast<float>(c->deepTop - y + 1) / static_cast<float>(c->deepTop - c->deepFull + 1);
                        if (static_cast<float>(hash3(cx * CHUNK_WIDTH + x, y, cz * CHUNK_WIDTH + z, seed ^ 51U) >> 8) / 16777216.0f >= share) continue;
                    }
                    chunk.setBlock(x, y, z, deep[id]);
                }
    }

    // veins: long ribbons of ore, its raw block and the stone they sit in
    for (size_t v = 0; v < c->veins.size(); ++v) {
        const Vein& vein = c->veins[v];
        const BlockId ore = idOf(vein.ore), raw = idOf(vein.raw), filler = idOf(vein.filler);
        if (ore == 0 || filler == 0) continue;
        const BlockId deepOre = ore < n && deep[ore] != 0 ? deep[ore] : ore;
        const uint32_t s = seed ^ static_cast<uint32_t>(0x7E1 + v * 977);
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z) {
                const int wx = cx * CHUNK_WIDTH + x, wz = cz * CHUNK_WIDTH + z;
                if (noise(wx / 190.0f, static_cast<float>(v) * 7.3f, wz / 190.0f, s) < 0.34f) continue;   // only some districts
                for (int y = std::max(lo, vein.minY); y <= std::min(hi, vein.maxY); ++y) {
                    const BlockId id = chunk.getLocalBlock(x, y, z);
                    if (id == 0) continue;
                    const float a = noise(wx / 22.0f, y / 22.0f, wz / 22.0f, s ^ 1U), b = noise(wx / 22.0f, y / 22.0f, wz / 22.0f, s ^ 2U);
                    if (a * a + b * b > 0.016f) continue;
                    // only rock is turned into vein
                    bool rock = id == idOf(c->fill) || (id < n && deep[id] != 0);
                    for (const auto& kv : c->deep) if (!rock && id == idOf(kv.second)) rock = true;
                    if (!rock) continue;
                    const uint32_t r = hash3(wx, y, wz, s ^ 3U) % 1000;
                    BlockId put = filler;
                    if (r < 210) put = y <= c->deepFull ? deepOre : ore;
                    else if (r < 216 && raw != 0) put = raw;
                    else if (r < 480) continue;
                    chunk.setBlock(x, y, z, put);
                }
            }
    }

    // ores: blobs, from this chunk and the eight round it (so they cross edges)
    std::vector<uint8_t> host(n, 0);
    for (size_t k = 0; k < c->ores.size(); ++k) {
        const Ore& o = c->ores[k];
        if (!o.tag.empty() && !chunk.terrainTags.count(o.tag)) continue;
        const BlockId block = idOf(o.block);
        if (block == 0) continue;
        std::fill(host.begin(), host.end(), uint8_t(0));
        for (const auto& r : o.replaces) { const BlockId id = idOf(r); if (id != 0 && id < n) host[id] = 1; }
        for (int ox = cx - 1; ox <= cx + 1; ++ox)
            for (int oz = cz - 1; oz <= cz + 1; ++oz) {
                Dice d{ hash3(ox, static_cast<int>(k), oz, seed ^ 0x0E5U) };
                for (int t = 0, many = static_cast<int>(std::lround(o.count * chunk.terrainOreScale)); t < many; ++t) {
                    Dice e{ d.state ^ mix(static_cast<uint32_t>(t) + 1U) };
                    d.next();
                    if (o.chance < 1.0f && e.next() >= o.chance) continue;
                    const float px = static_cast<float>(ox * CHUNK_WIDTH) + e.next() * CHUNK_WIDTH;
                    const float pz = static_cast<float>(oz * CHUNK_WIDTH) + e.next() * CHUNK_WIDTH;
                    const float u = o.triangle ? (e.next() + e.next()) * 0.5f : e.next();
                    const float py = static_cast<float>(o.minY) + u * static_cast<float>(o.maxY - o.minY);
                    // a short thick line: longer and fatter with `size`
                    const float angle = e.next() * 3.14159265f, len = static_cast<float>(o.size) / 8.0f;
                    const float reach = len + static_cast<float>(o.size) / 16.0f + 2.0f;
                    if (px + reach < cx * CHUNK_WIDTH || px - reach > (cx + 1) * CHUNK_WIDTH ||
                        pz + reach < cz * CHUNK_WIDTH || pz - reach > (cz + 1) * CHUNK_WIDTH) continue;
                    const float ax = std::cos(angle) * len, az = std::sin(angle) * len;
                    const float ay = static_cast<float>(e.range(-2, 1)), by = static_cast<float>(e.range(-2, 1));
                    const int steps = std::max(1, o.size);
                    for (int i = 0; i <= steps; ++i) {
                        const float q = static_cast<float>(i) / steps;
                        const float sx = px + ax * (1 - 2 * q), sy = py + ay + (by - ay) * q, sz = pz + az * (1 - 2 * q);
                        const float rad = ((std::sin(3.14159265f * q) + 1.0f) * e.next() * o.size / 32.0f) + 0.35f;
                        for (int x = static_cast<int>(std::floor(sx - rad)); x <= static_cast<int>(std::floor(sx + rad)); ++x) {
                            const int lx = x - cx * CHUNK_WIDTH;
                            if (lx < 0 || lx >= CHUNK_WIDTH) continue;
                            for (int z = static_cast<int>(std::floor(sz - rad)); z <= static_cast<int>(std::floor(sz + rad)); ++z) {
                                const int lz = z - cz * CHUNK_WIDTH;
                                if (lz < 0 || lz >= CHUNK_WIDTH) continue;
                                for (int y = static_cast<int>(std::floor(sy - rad)); y <= static_cast<int>(std::floor(sy + rad)); ++y) {
                                    if (y < lo || y > hi) continue;
                                    const float dx = (x + 0.5f - sx) / rad, dy = (y + 0.5f - sy) / rad, dz = (z + 0.5f - sz) / rad;
                                    if (dx * dx + dy * dy + dz * dz >= 1.0f) continue;
                                    const BlockId id = chunk.getLocalBlock(lx, y, lz);
                                    if (id == 0 || id >= n || !host[id]) continue;
                                    if (o.buried > 0 && (chunk.getLocalBlock(lx, y + 1, lz) == 0 || chunk.getLocalBlock(lx, y - 1, lz) == 0 ||
                                        (lx > 0 && chunk.getLocalBlock(lx - 1, y, lz) == 0) || (lx < 15 && chunk.getLocalBlock(lx + 1, y, lz) == 0) ||
                                        (lz > 0 && chunk.getLocalBlock(lx, y, lz - 1) == 0) || (lz < 15 && chunk.getLocalBlock(lx, y, lz + 1) == 0)) &&
                                        e.next() < o.buried) continue;
                                    // in the deep rock an ore takes its deep look
                                    bool below = false;
                                    for (const auto& kv : c->deep) if (id == idOf(kv.second)) { below = true; break; }
                                    chunk.setBlock(lx, y, lz, below && block < n && deep[block] != 0 ? deep[block] : block);
                                }
                            }
                        }
                    }
                }
            }
    }

    const BlockId bed = idOf(c->bedrock);
    if (bed != 0 && lo < 0) {
        for (int x = 0; x < CHUNK_WIDTH; ++x)
            for (int z = 0; z < CHUNK_WIDTH; ++z) {
                if (chunk.getLocalBlock(x, 0, z) == 0 && chunk.getLocalBlock(x, lo, z) == 0) continue;
                for (int k = 0; k < c->bedrockLayers; ++k)
                    if (k == 0 || static_cast<int>(hash3(cx * CHUNK_WIDTH + x, lo + k, cz * CHUNK_WIDTH + z, seed ^ 61U) % static_cast<uint32_t>(c->bedrockLayers)) >= k)
                        chunk.setBlock(x, lo + k, z, bed);
            }
    }
}

// An old chunk saved before the world went deeper: give it the depth `fresh` (the same place, made now) has,
// and turn its old floor into the fill. False: nothing to do.
inline bool upgrade(ChunkData& old, const ChunkData& fresh) {
    const auto c = get();
    const int lo = worldheight::overworld().lo;
    if (!c || lo >= 0 || !fresh.bandAt(-1)) return false;
    const BlockId bed = idOf(c->bedrock), fill = idOf(c->fill);
    BlockId deepFill = fill;
    for (const auto& kv : c->deep) if (kv.first == c->fill) deepFill = idOf(kv.second);
    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int z = 0; z < CHUNK_WIDTH; ++z) {
            for (int y = lo; y < 0; ++y) old.setBlockWithMeta(x, y, z, fresh.getLocalBlock(x, y, z), fresh.getLocalMetadata(x, y, z));
            if (bed != 0) for (int y = 0; y < 5; ++y) if (old.getLocalBlock(x, y, z) == bed) old.setBlock(x, y, z, deepFill);
        }
    return true;
}

} // namespace terrain
