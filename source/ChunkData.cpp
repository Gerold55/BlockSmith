// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "ChunkData.h"
#include <algorithm>
#include <cstring>

ChunkData::ChunkData() {
    std::memset(blocks, 0, sizeof(blocks));
    std::memset(metadata, 0, sizeof(metadata));
    for (int i = 0; i < 6; ++i) neighbors[i] = nullptr;
}

void ChunkData::setBlock(int x, int y, int z, BlockId blockId) {
    if (insideXZ(x, z) && (y < 0 || y >= CHUNK_HEIGHT)) {                  // another band (v65)
        const int b = bandOf(y);
        auto it = bands.m.find(b);
        if (it == bands.m.end()) { if (blockId == 0) return; it = bands.m.emplace(b, std::make_unique<ChunkBand>()).first; }
        const BlockId was = it->second->blocks[x][bandY(y)][z];
        if (was != 0 && was != blockId) {   // (another block: its text and data go)
            if (!texts.empty()) texts.erase(textKey(x, y, z));
            if (!datas.empty()) datas.erase(textKey(x, y, z));
        }
        it->second->blocks[x][bandY(y)][z] = blockId;
        return;
    }
    if (inside(x, y, z)) {
        if (!texts.empty() && blocks[x][y][z] != blockId) texts.erase(textKey(x, y, z));   // (another block: its text goes)
        if (!datas.empty() && blocks[x][y][z] != blockId) datas.erase(textKey(x, y, z));   // (and its data)
        blocks[x][y][z] = blockId;
    }
}

void ChunkData::setBlockWithMeta(int x, int y, int z, BlockId blockId, uint8_t meta) {
    if (insideXZ(x, z) && (y < 0 || y >= CHUNK_HEIGHT)) {                  // another band (v65)
        const int b = bandOf(y);
        auto it = bands.m.find(b);
        if (it == bands.m.end()) { if (blockId == 0 && meta == 0) return; it = bands.m.emplace(b, std::make_unique<ChunkBand>()).first; }
        const BlockId was = it->second->blocks[x][bandY(y)][z];
        if (was != 0 && was != blockId) {
            if (!texts.empty()) texts.erase(textKey(x, y, z));
            if (!datas.empty()) datas.erase(textKey(x, y, z));
        }
        it->second->blocks[x][bandY(y)][z] = blockId;
        it->second->metadata[x][bandY(y)][z] = meta;
        return;
    }
    if (inside(x, y, z)) {
        if (!texts.empty() && blocks[x][y][z] != blockId) texts.erase(textKey(x, y, z));
        if (!datas.empty() && blocks[x][y][z] != blockId) datas.erase(textKey(x, y, z));
        blocks[x][y][z] = blockId;
        metadata[x][y][z] = meta;
    }
}

void ChunkData::setMetadata(int x, int y, int z, uint8_t meta) {
    if (insideXZ(x, z) && (y < 0 || y >= CHUNK_HEIGHT)) {
        const auto it = bands.m.find(bandOf(y));
        if (it != bands.m.end()) it->second->metadata[x][bandY(y)][z] = meta;
        return;
    }
    if (inside(x, y, z)) metadata[x][y][z] = meta;
}

BlockId ChunkData::getLocalBlock(int x, int y, int z) const {
    if (insideXZ(x, z) && (y < 0 || y >= CHUNK_HEIGHT)) {
        if (bands.m.empty()) return 0;
        const auto it = bands.m.find(bandOf(y));
        return it == bands.m.end() ? 0 : it->second->blocks[x][bandY(y)][z];
    }
    return inside(x, y, z) ? blocks[x][y][z] : 0;
}

uint8_t ChunkData::getLocalMetadata(int x, int y, int z) const {
    if (insideXZ(x, z) && (y < 0 || y >= CHUNK_HEIGHT)) {
        if (bands.m.empty()) return 0;
        const auto it = bands.m.find(bandOf(y));
        return it == bands.m.end() ? 0 : it->second->metadata[x][bandY(y)][z];
    }
    return inside(x, y, z) ? metadata[x][y][z] : 0;
}

// Steps through neighbours until (x, z) is inside a chunk, so diagonal cells
// (e.g. x = -1 and z = -1) work too.
const ChunkData* ChunkData::resolve(int& x, int& z) const {
    const ChunkData* c = this;
    while (c) {
        if (x < 0)                 { x += CHUNK_WIDTH; c = c->neighbors[1]; }
        else if (x >= CHUNK_WIDTH) { x -= CHUNK_WIDTH; c = c->neighbors[0]; }
        else if (z < 0)            { z += CHUNK_WIDTH; c = c->neighbors[5]; }
        else if (z >= CHUNK_WIDTH) { z -= CHUNK_WIDTH; c = c->neighbors[4]; }
        else return c;
    }
    return nullptr;
}

BlockId ChunkData::getBlock(int x, int y, int z) const {
    const ChunkData* c = resolve(x, z);
    return c ? c->getLocalBlock(x, y, z) : 0;
}

uint8_t ChunkData::getMetadata(int x, int y, int z) const {
    const ChunkData* c = resolve(x, z);
    return c ? c->getLocalMetadata(x, y, z) : 0;
}

void ChunkData::setColumnTint(int x, int z, uint32_t rgb, int channel) {
    if (channel < 0 || channel >= kTintChannels || x < 0 || x >= CHUNK_WIDTH || z < 0 || z >= CHUNK_WIDTH) return;
    tint[channel][x][z] = rgb & 0xFFFFFFu;
    tintSet[channel] = true;
}

uint32_t ChunkData::getColumnTint(int x, int z, int channel) const {
    if (channel < 0 || channel >= kTintChannels) return kNoTint;
    const ChunkData* c = resolve(x, z);
    if (!c || !c->tintSet[channel]) return kNoTint;
    return c->tint[channel][x][z];
}

uint8_t ChunkData::getSunTint(int x, int y, int z) const {
    const ChunkData* c = resolve(x, z);
    if (!c || !c->hasLight()) return 0;
    return c->getLocalSunTint(x, y, z);
}

uint16_t ChunkData::getLight(int x, int y, int z) const {
    const ChunkData* c = resolve(x, z);
    if (!c || !c->hasLight()) return y < 0 ? uint16_t(0) : kFullSky;
    return c->getLocalLight(x, y, z);   // (outside 0..255: the band's light, else open sky above and dark below)
}

std::unique_ptr<ChunkData> ChunkData::viewOfBand(int band, bool& lit) const {
    auto v = std::make_unique<ChunkData>();
    v->chunkX = chunkX; v->chunkZ = chunkZ;
    std::memcpy(v->tint, tint, sizeof(tint));
    std::memcpy(v->tintSet, tintSet, sizeof(tintSet));
    const ChunkBand* own = band == 0 ? nullptr : bandAt(band);
    lit = false;
    if (band == 0) {
        std::memcpy(v->blocks, blocks, sizeof(blocks));
        std::memcpy(v->metadata, metadata, sizeof(metadata));
        v->light = light; v->sunTint = sunTint;
        lit = !light.empty();
    } else if (own) {
        std::memcpy(v->blocks, own->blocks, sizeof(blocks));
        std::memcpy(v->metadata, own->metadata, sizeof(metadata));
        v->light = own->light; v->sunTint = own->sunTint;
        lit = !own->light.empty();
    }
    for (int d = -1; d <= 1; d += 2) {
        const int b = band + d;
        if (b == 0) {
            ChunkBand& nb = v->bandForWrite(d);
            std::memcpy(nb.blocks, blocks, sizeof(blocks));
            std::memcpy(nb.metadata, metadata, sizeof(metadata));
            nb.light = light; nb.sunTint = sunTint;
        } else if (const ChunkBand* src = bandAt(b)) {
            v->bandForWrite(d) = *src;
        }
    }
    // signs, skins and chiselled shapes of this band, at their local heights
    for (const auto& kv : texts) {
        int x, y, z; textPos(kv.first, x, y, z);
        if (bandOf(y) == band) v->texts[textKey(x, bandY(y), z)] = kv.second;
    }
    return v;
}
