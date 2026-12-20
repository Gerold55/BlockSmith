// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Band views: how the mesher draws the parts of the world above y=255 and below y=0 (infinite height, see docs/guides/infinite_height.md).
//
// A column's blocks outside 0..255 live in "bands" of 256 (ChunkData::extraBands). The chunk mesher only knows one 256-tall chunk, so for band N
// it is handed a *view*: a copy of the column whose own blocks are band N's, whose band +1 / -1 are the real bands N+1 / N-1 (so faces on the
// seam between two bands are culled like any other), and whose light is flat (open sky in bands 0 and up, dark below). The finished mesh is drawn
// with its origin moved up by N*256. Nothing about shaders or vertex formats changes.
#include "ChunkData.h"
#include <cstring>
#include <memory>

namespace bandview {

inline constexpr int kBandHeight = CHUNK_HEIGHT;

// Copies one band (index 0 = the column's own blocks) into plain arrays.
inline void copyBandInto(const ChunkData& src, int band, BlockId (&blocks)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH],
                         uint8_t (&meta)[CHUNK_WIDTH][CHUNK_HEIGHT][CHUNK_WIDTH]) {
    if (band == 0) {
        src.exportOwnBand(blocks, meta);
        return;
    }
    const auto& m = src.extraBands();
    const auto it = m.find(band);
    if (it == m.end() || !it->second) {
        std::memset(blocks, 0, sizeof(blocks));
        std::memset(meta, 0, sizeof(meta));
        return;
    }
    std::memcpy(blocks, it->second->blocks, sizeof(blocks));
    std::memcpy(meta, it->second->metadata, sizeof(meta));
}

inline bool bandExists(const ChunkData& src, int band) {
    if (band == 0) return true;
    const auto& m = src.extraBands();
    return m.find(band) != m.end();
}

// The column as the mesher should see band `band`. Neighbour links are cleared (the caller links the views it makes).
inline std::unique_ptr<ChunkData> make(const ChunkData& src, int band) {
    auto v = std::make_unique<ChunkData>(src);
    for (int i = 0; i < 6; ++i) v->neighbors[i] = nullptr;
    {
        auto tmp = std::make_unique<ChunkBand>();
        copyBandInto(src, band, tmp->blocks, tmp->metadata);
        v->importOwnBand(tmp->blocks, tmp->metadata);
    }
    // the seam bands: the real ones above and below, shown to the view as its own +1 and -1
    v->clearExtraBands();
    for (int d = -1; d <= 1; d += 2) {
        if (!bandExists(src, band + d)) continue;
        ChunkBand& nb = v->bandForWrite(d);
        copyBandInto(src, band + d, nb.blocks, nb.metadata);
    }
    // flat light (bands are not lit by the world's light engine yet)
    v->enableLight();
    const uint16_t flat = band >= 0 ? ChunkData::kFullSky : uint16_t(0);
    for (int x = 0; x < CHUNK_WIDTH; ++x)
        for (int y = 0; y < CHUNK_HEIGHT; ++y)
            for (int z = 0; z < CHUNK_WIDTH; ++z) v->setLocalLight(x, y, z, flat);
    return v;
}

// The column and the eight around it as band views, linked to each other (like MeshWorker::snapshot, but for one band).
struct Snapshot {
    std::unique_ptr<ChunkData> cell[9];       // index (dx+1) + (dz+1)*3; 4 is the column itself
};

inline std::unique_ptr<Snapshot> snapshot(const ChunkData& c, int band) {
    auto s = std::make_unique<Snapshot>();
    for (int dz = -1; dz <= 1; ++dz) for (int dx = -1; dx <= 1; ++dx) {
        const ChunkData* real = &c;
        if (dx < 0) real = real->neighbors[1]; else if (dx > 0) real = real->neighbors[0];
        if (real && dz < 0) real = real->neighbors[5]; else if (real && dz > 0) real = real->neighbors[4];
        if (!real) continue;
        s->cell[(dx + 1) + (dz + 1) * 3] = make(*real, band);
    }
    for (int dz = 0; dz < 3; ++dz) for (int dx = 0; dx < 3; ++dx) {
        ChunkData* d = s->cell[dx + dz * 3].get();
        if (!d) continue;
        if (dx < 2) d->neighbors[0] = s->cell[dx + 1 + dz * 3].get();
        if (dx > 0) d->neighbors[1] = s->cell[dx - 1 + dz * 3].get();
        if (dz < 2) d->neighbors[4] = s->cell[dx + (dz + 1) * 3].get();
        if (dz > 0) d->neighbors[5] = s->cell[dx + (dz - 1) * 3].get();
    }
    return s;
}

} // namespace bandview
