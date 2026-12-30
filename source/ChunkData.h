// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A chunk's blocks and metadata - no graphics. Used by the world, saving, world generation
// and (later) the server and networking. The client builds a ChunkMesh from it to draw it.

#include <set>
#include <cstdint>
#include <cstring>
#include <memory>
#include <map>
#include <string>
#include <vector>
#include <algorithm>
#include "Types.h"

// Text kept with a block (signs, labels, books on a lectern...): a front and a back side, each
// with its lines, colour and glow, and whether it's locked against editing ("waxed"). Saved with
// the chunk and sent to players with it; it goes when the block there changes.
struct BlockTextSide {
    std::vector<std::string> lines;
    uint32_t color = 0x000000;    // 0xRRGGBB
    bool glowing = false;         // drawn at full brightness, with an outline
    bool empty() const { for (const auto& l : lines) if (!l.empty()) return false; return true; }
};
struct BlockText {
    BlockTextSide front, back;
    bool waxed = false;           // nobody can edit it any more (a mod may still change it)
    static constexpr size_t kMaxLines = 8;
    static constexpr size_t kMaxLineBytes = 96;
};

// What a block remembers (BlockDataLua.h): text values and lists of item stacks (a chest's slots, a furnace's fuel).
struct BlockDataSlot {
    std::string item;                 // "" = empty
    int count = 0;
    std::string meta;                 // the stack's own metadata (tool wear...)
    bool empty() const { return item.empty() || count <= 0; }
};
// Block skins ("camouflage"): a block whose text starts with "@skin=<block name>" on the first front line is drawn as that
// block (a plain full block) while it stays what it is, so a lamp or sensor can look like the wall around it.
inline std::string skinName(const BlockText* t) {
    static const std::string kTag = "@skin=";
    if (!t || t->front.lines.empty() || t->front.lines[0].compare(0, kTag.size(), kTag) != 0) return std::string();
    return t->front.lines[0].substr(kTag.size());
}

struct BlockData {
    std::map<std::string, std::string> values;
    std::map<std::string, std::vector<BlockDataSlot>> lists;
    static constexpr size_t kMaxValues = 24, kMaxLists = 6, kMaxSlots = 64, kMaxKey = 32, kMaxValue = 256, kMaxItem = 64, kMaxMeta = 128;
    static constexpr int kMaxCount = 4096;
    bool empty() const { return values.empty() && lists.empty(); }
};

// Infinite height (v65): the chunk's own 256 cells (y 0..255) are "band 0" and stay exactly as they were. Any other y lives in a band of 256 cells
// (band 1 = y 256..511, band -1 = y -256..-1, ...) that is only allocated when something non-air is put there. Reading where no band exists gives air.
struct ChunkBand {
    BlockId blocks[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH];
    uint8_t metadata[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH];
    std::vector<uint16_t> light;     // like ChunkData's; empty until the light engine lights this band (inside the world's height)
    std::vector<uint8_t> sunTint;
    ChunkBand() { std::memset(blocks, 0, sizeof(blocks)); std::memset(metadata, 0, sizeof(metadata)); }
};
// The bands other than band 0, by band index. Copies are deep (a chunk can be copied for a worker thread).
struct ChunkBandMap {
    std::map<int, std::unique_ptr<ChunkBand>> m;
    ChunkBandMap() = default;
    ChunkBandMap(const ChunkBandMap& o) { for (const auto& [k, v] : o.m) m[k] = std::make_unique<ChunkBand>(*v); }
    ChunkBandMap& operator=(const ChunkBandMap& o) { if (this != &o) { m.clear(); for (const auto& [k, v] : o.m) m[k] = std::make_unique<ChunkBand>(*v); } return *this; }
    ChunkBandMap(ChunkBandMap&&) = default;
    ChunkBandMap& operator=(ChunkBandMap&&) = default;
};

class ChunkData {
public:
    ChunkData();

    // Which band a world y is in (floor division), and its y inside that band (0..255)
    static int bandOf(int y) { return y >= 0 ? y / CHUNK_HEIGHT : -((-(y + 1)) / CHUNK_HEIGHT) - 1; }
    static int bandY(int y) { return y - bandOf(y) * CHUNK_HEIGHT; }
    // The bands other than 0 that hold something (for saving and sending); nullptr data never appears
    const std::map<int, std::unique_ptr<ChunkBand>>& extraBands() const { return bands.m; }
    bool hasExtraBands() const { return !bands.m.empty(); }
    // Direct band access for the loader: creates the band
    void clearExtraBands() { bands.m.clear(); }   // (band views for the mesher: api/BandView.h)
    void exportOwnBand(BlockId (&b)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH], uint8_t (&m)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH]) const {
        std::memcpy(b, blocks, sizeof(b)); std::memcpy(m, metadata, sizeof(m));
    }
    void importOwnBand(const BlockId (&b)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH], const uint8_t (&m)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH]) {
        std::memcpy(blocks, b, sizeof(blocks)); std::memcpy(metadata, m, sizeof(metadata));
    }
    ChunkBand& bandForWrite(int band) { auto& p = bands.m[band]; if (!p) p = std::make_unique<ChunkBand>(); return *p; }

    // Terrain versions (World.h): the world generator's terrain_version this chunk was made with,
    // and whether anything but nature changed it since (a player, a bucket, a mod's structure...).
    // A chunk nobody built in, from an older terrain_version, is made again when it loads, so a
    // changed world generator doesn't leave old terrain standing next to new.
    uint16_t terrainVersion = 0;
    bool terrainKnown = false;   // false: saved before this was recorded (always kept as it is)
    bool built = false;

    // chunk:keep_caves_out(x1, y1, z1, x2, y2, z2): cells the cave carver must leave alone (a generator's walls and
    // floors). Only used while the chunk is being made; never saved or sent. Coordinates local to the chunk; clipped.
    std::vector<bool> caveProof;
    // world.set_terrain (api/TerrainPasses.h), while the chunk is being made: chunk:skip_terrain_passes() and
    // chunk:set_terrain_tag(name). Never saved or sent.
    bool skipTerrainPasses = false;
    // chunk:keep(): save this new chunk even if nobody changes it (it holds something to be found again later,
    // as world.find_block does). Only used while the chunk is being made.
    bool keepWhenMade = false;
    void keep() { keepWhenMade = true; }
    std::set<std::string> terrainTags;
    void skipPasses() { skipTerrainPasses = true; }
    void setTerrainTag(const std::string& t) { terrainTags.insert(t); }   // ("no_caves" leaves the noise caves out)
    float terrainOreScale = 1.0f;                                          // chunk:set_terrain_ore_scale(x): x times the ores
    void setOreScale(float s) { terrainOreScale = s < 0 ? 0 : (s > 8 ? 8 : s); }
    static int caveProofIndex(int x, int y, int z) { return (x * CHUNK_HEIGHT + y) * CHUNK_WIDTH + z; }
    void keepCavesOut(int x1, int y1, int z1, int x2, int y2, int z2) {
        const int ax = std::max(std::min(x1, x2), 0), bx = std::min(std::max(x1, x2), CHUNK_WIDTH - 1);
        const int ay = std::max(std::min(y1, y2), 0), by = std::min(std::max(y1, y2), CHUNK_HEIGHT - 1);
        const int az = std::max(std::min(z1, z2), 0), bz = std::min(std::max(z1, z2), CHUNK_WIDTH - 1);
        if (ax > bx || ay > by || az > bz) return;
        if (caveProof.empty()) caveProof.assign(static_cast<size_t>(CHUNK_WIDTH) * CHUNK_HEIGHT * CHUNK_WIDTH, false);
        for (int x = ax; x <= bx; ++x)
            for (int y = ay; y <= by; ++y)
                for (int z = az; z <= bz; ++z) caveProof[caveProofIndex(x, y, z)] = true;
    }

    // Coordinates are local to the chunk (0..15, 0..255, 0..15).
    void setBlock(int x, int y, int z, BlockId blockId);

    void setBlockWithMeta(int x, int y, int z, BlockId blockId, uint8_t meta);

    void setMetadata(int x, int y, int z, uint8_t meta);

    // getBlock / getMetadata also look into neighbouring chunks when x or z is just outside
    // this chunk (returns 0 if that neighbour isn't loaded). getLocal* never does.
    BlockId getBlock(int x, int y, int z) const;

    // Whether (x, z) - possibly in a neighbouring chunk - is loaded, i.e. getBlock there
    // means something (an unloaded chunk reads as air)
    bool hasColumn(int x, int z) const { return resolve(x, z) != nullptr; }
    uint8_t getMetadata(int x, int y, int z) const;
    BlockId getLocalBlock(int x, int y, int z) const;

    uint8_t getLocalMetadata(int x, int y, int z) const;

    // Biome colours per column (0xRRGGBB), for blocks with biome_tint (Minecraft's grass and
    // foliage colours). Channel 0 = grass, 1 = foliage, 2 = water. Set when the chunk is generated
    // (World::computeBiomeTint); saved and sent to players with the chunk.
    static constexpr int kTintChannels = 3;
    static constexpr uint32_t kNoTint = 0xFFFFFFFFu;
    void setColumnTint(int x, int z, uint32_t rgb, int channel = 0);
    // Looks into neighbouring chunks like getBlock; kNoTint if there's no colour there
    uint32_t getColumnTint(int x, int z, int channel = 0) const;
    bool hasTint(int channel = 0) const { return channel >= 0 && channel < kTintChannels && tintSet[channel]; }

    // ---- Light (see Light.h). Only kept when the world has lighting on (the game, not the
    //      dedicated server). Each cell: 4 bits sunlight, then 4 bits each red, green, blue.
    //      Worked out by the client from the blocks; never saved or sent. ----
    static constexpr uint16_t kFullSky = 0xF000;   // open sky, no block light
    bool hasLight() const { return !light.empty(); }
    void enableLight(bool colouredSun = false) {
        if (light.empty()) light.assign(CHUNK_WIDTH * CHUNK_HEIGHT * CHUNK_WIDTH, 0);
        if (colouredSun && sunTint.empty()) sunTint.assign(CHUNK_WIDTH * CHUNK_HEIGHT * CHUNK_WIDTH, 0);
    }
    void clearLight() {
        std::fill(light.begin(), light.end(), uint16_t(0)); std::fill(sunTint.begin(), sunTint.end(), uint8_t(0));
        for (auto& kv : bands.m) { kv.second->light.clear(); kv.second->sunTint.clear(); }
    }
    // Lights a band (world.set_height): made if needed, every cell `fill`
    void enableBandLight(int band, uint16_t fill) {
        ChunkBand& b = bandForWrite(band);
        const size_t n = static_cast<size_t>(CHUNK_WIDTH) * CHUNK_HEIGHT * CHUNK_WIDTH;
        b.light.assign(n, fill);
        if (!sunTint.empty()) b.sunTint.assign(n, 0);
    }
    // Is there a light value to read and write at this height?
    bool hasLightAt(int y) const {
        if (static_cast<unsigned>(y) < static_cast<unsigned>(CHUNK_HEIGHT)) return !light.empty();
        const ChunkBand* b = bandAt(bandOf(y));
        return b && !b->light.empty();
    }
    const ChunkBand* bandAt(int band) const { const auto it = bands.m.find(band); return it == bands.m.end() ? nullptr : it->second.get(); }
    ChunkBand* bandAt(int band) { const auto it = bands.m.find(band); return it == bands.m.end() ? nullptr : it->second.get(); }
    // The colour of each cell's sunlight (0 = white; see light::sunColour). Only kept when some block filters sunlight.
    bool hasSunTint() const { return !sunTint.empty(); }
    uint8_t getLocalSunTint(int x, int y, int z) const {
        if (static_cast<unsigned>(y) < static_cast<unsigned>(CHUNK_HEIGHT)) return sunTint.empty() ? 0 : sunTint[lightIndex(x, y, z)];
        const ChunkBand* b = bandAt(bandOf(y));
        return !b || b->sunTint.empty() ? 0 : b->sunTint[lightIndex(x, bandY(y), z)];
    }
    void setLocalSunTint(int x, int y, int z, uint8_t v) {
        if (static_cast<unsigned>(y) < static_cast<unsigned>(CHUNK_HEIGHT)) { if (!sunTint.empty()) sunTint[lightIndex(x, y, z)] = v; return; }
        ChunkBand* b = bandAt(bandOf(y));
        if (b && !b->sunTint.empty()) b->sunTint[lightIndex(x, bandY(y), z)] = v;
    }
    uint8_t getSunTint(int x, int y, int z) const;   // looks into neighbouring chunks like getLight
    static int lightIndex(int x, int y, int z) { return (x * CHUNK_HEIGHT + y) * CHUNK_WIDTH + z; }
    uint16_t getLocalLight(int x, int y, int z) const {
        if (static_cast<unsigned>(y) < static_cast<unsigned>(CHUNK_HEIGHT)) return light[lightIndex(x, y, z)];
        const ChunkBand* b = bandAt(bandOf(y));
        if (!b || b->light.empty()) return y < 0 ? uint16_t(0) : kFullSky;
        return b->light[lightIndex(x, bandY(y), z)];
    }
    void setLocalLight(int x, int y, int z, uint16_t v) {
        if (static_cast<unsigned>(y) < static_cast<unsigned>(CHUNK_HEIGHT)) { light[lightIndex(x, y, z)] = v; return; }
        ChunkBand* b = bandAt(bandOf(y));
        if (b && !b->light.empty()) b->light[lightIndex(x, bandY(y), z)] = v;
    }
    // The column as the mesher sees band `band` (api/BandView.h): that band's cells as its own 0..255, the bands above and
    // below as its +1 and -1. `lit`: whether the band had light to copy (if not, the caller works some out).
    std::unique_ptr<ChunkData> viewOfBand(int band, bool& lit) const;
    // Looks into neighbouring chunks like getBlock. Above the world: open sky; below: dark;
    // a chunk that isn't loaded (or has no light): open sky, so borders never go black
    uint16_t getLight(int x, int y, int z) const;

    // ---- Block text (BlockText above), by local position ----
    // Keys: y 0..255 as always; any other height sets bit 31 and carries the band (15 bits) above the local y.
    static uint32_t textKey(int x, int y, int z) {
        const uint32_t xz = (static_cast<uint32_t>(z) << 4) | static_cast<uint32_t>(x);
        if (y >= 0 && y < CHUNK_HEIGHT) return (static_cast<uint32_t>(y) << 8) | xz;
        return 0x80000000u | ((static_cast<uint32_t>(bandOf(y)) & 0x7FFFu) << 16) | (static_cast<uint32_t>(bandY(y)) << 8) | xz;
    }
    static int textBand(uint32_t key) {   // 0 for the normal height
        if (!(key & 0x80000000u)) return 0;
        int b = static_cast<int>((key >> 16) & 0x7FFFu);
        return (b & 0x4000) ? b - 0x8000 : b;
    }
    // y is the full world height (band * 256 + local)
    static void textPos(uint32_t key, int& x, int& y, int& z) {
        x = key & 15; z = (key >> 4) & 15;
        y = static_cast<int>((key >> 8) & 0xFFu) + textBand(key) * CHUNK_HEIGHT;
    }
    const BlockText* getText(int x, int y, int z) const {
        if (!insideXZ(x, z) || texts.empty()) return nullptr;
        const auto it = texts.find(textKey(x, y, z));
        return it == texts.end() ? nullptr : &it->second;
    }
    void setText(int x, int y, int z, const BlockText& t) { if (insideXZ(x, z)) texts[textKey(x, y, z)] = t; }
    void clearText(int x, int y, int z) { if (insideXZ(x, z) && !texts.empty()) texts.erase(textKey(x, y, z)); }
    const std::map<uint32_t, BlockText>& allTexts() const { return texts; }

    // ---- Block data (BlockData above), by local position; goes when the block there changes ----
    const BlockData* getData(int x, int y, int z) const {
        if (!insideXZ(x, z) || datas.empty()) return nullptr;
        const auto it = datas.find(textKey(x, y, z));
        return it == datas.end() ? nullptr : &it->second;
    }
    void setData(int x, int y, int z, const BlockData& d) { if (insideXZ(x, z)) datas[textKey(x, y, z)] = d; }
    void clearData(int x, int y, int z) { if (insideXZ(x, z) && !datas.empty()) datas.erase(textKey(x, y, z)); }
    const std::map<uint32_t, BlockData>& allData() const { return datas; }

    // Scheduled block ticks that wait in this chunk (BlockUpdates.h). Only filled while the chunk is being written (World::saveChunkToDisk
    // asks BlockUpdates) and just after it was read (BlockUpdates takes them); the live ticks are kept by BlockUpdates itself.
    struct PendingTick { int x = 0, y = 0, z = 0; uint32_t remaining = 0; int priority = 0; std::string block; };
    mutable std::vector<PendingTick> pendingTicks;

    // Neighbour slots: 0 = +X, 1 = -X, 4 = +Z, 5 = -Z (2/3 unused). Managed by World.
    ChunkData* neighbors[6];
    // This chunk's coordinates (set by World when it's added)
    int chunkX = 0, chunkZ = 0;

private:
    ChunkBandMap bands;
    static bool insideXZ(int x, int z) { return x >= 0 && x < CHUNK_WIDTH && z >= 0 && z < CHUNK_WIDTH; }
    static bool inside(int x, int y, int z) {
        return x >= 0 && x < CHUNK_WIDTH && y >= 0 && y < CHUNK_HEIGHT && z >= 0 && z < CHUNK_WIDTH;
    }
    // Resolves an out-of-range x/z to (chunk, local x, local z). Returns nullptr if not loaded.
    const ChunkData* resolve(int& x, int& z) const;

    BlockId blocks[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH];

    uint8_t metadata[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH];
    uint32_t tint[kTintChannels][CHUNK_WIDTH][CHUNK_WIDTH] = {};
    bool tintSet[kTintChannels] = {};
    std::vector<uint16_t> light;   // empty = no light kept
    std::vector<uint8_t> sunTint;
    std::map<uint32_t, BlockText> texts;   // (by textKey)
    std::map<uint32_t, BlockData> datas;   // (by textKey)
};
