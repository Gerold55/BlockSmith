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
#include "Light.h"
#include <vector>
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
    auto tmp = std::make_unique<ChunkBand>();
    copyBandInto(src, band, tmp->blocks, tmp->metadata);
    v->importOwnBand(tmp->blocks, tmp->metadata);
    // the seam bands: the real ones above and below, shown to the view as its own +1 and -1
    v->clearExtraBands();
    for (int d = -1; d <= 1; d += 2) {
        if (!bandExists(src, band + d)) continue;
        ChunkBand& nb = v->bandForWrite(d);
        copyBandInto(src, band + d, nb.blocks, nb.metadata);
    }
    // Light (Phase 3): worked out for this band alone. Sky light falls straight down through the band (only where the band is at/above 0 and no band
    // above holds an opaque block in that column), then sky and the three block-light colours spread sideways/down losing 1 per block, like Light.h.
    // Light does not cross column borders between band views (a seam of one block of dimness at the edge of a column's band is accepted).
    v->enableLight();
    {
        const auto& B = tmp->blocks;
        bool covered[CHUNK_WIDTH][CHUNK_WIDTH] = {};
        if (band < 0) { for (auto& r : covered) for (auto& c : r) c = true; }
        else {
            for (const auto& kv : src.extraBands()) {
                if (kv.first <= band || !kv.second) continue;
                for (int x = 0; x < CHUNK_WIDTH; ++x) for (int z = 0; z < CHUNK_WIDTH; ++z) {
                    if (covered[x][z]) continue;
                    for (int y = 0; y < CHUNK_HEIGHT; ++y)
                        if (kv.second->blocks[x][y][z] != 0 && light::blockLight(kv.second->blocks[x][y][z]).opaque) { covered[x][z] = true; break; }
                }
            }
        }
        // levels[c][cell]: 0 sky, 1..3 block light
        std::vector<uint8_t> lv[4];
        for (auto& l : lv) l.assign(size_t(CHUNK_WIDTH) * CHUNK_HEIGHT * CHUNK_WIDTH, 0);
        auto idx = [](int x, int y, int z) { return (x * CHUNK_HEIGHT + y) * CHUNK_WIDTH + z; };
        std::vector<int> q[4];
        for (int x = 0; x < CHUNK_WIDTH; ++x) for (int z = 0; z < CHUNK_WIDTH; ++z) {
            int s = covered[x][z] ? 0 : 15;
            for (int y = CHUNK_HEIGHT - 1; y >= 0; --y) {
                const BlockId id = B[x][y][z];
                if (id != 0) {
                    const light::BlockLight& bl = light::blockLight(id);
                    if (bl.opaque) s = 0;
                    else if (bl.absorb > 0) s = std::max(0, s - int(bl.absorb));
                    for (int c = 0; c < 3; ++c) if (bl.emit[c]) { lv[c + 1][idx(x, y, z)] = bl.emit[c]; q[c + 1].push_back(idx(x, y, z)); }
                }
                if (s > 0 && !(id != 0 && light::blockLight(id).opaque)) { lv[0][idx(x, y, z)] = uint8_t(s); q[0].push_back(idx(x, y, z)); }
            }
        }
        const int dx[6] = {1, -1, 0, 0, 0, 0}, dy[6] = {0, 0, 1, -1, 0, 0}, dz[6] = {0, 0, 0, 0, 1, -1};
        for (int c = 0; c < 4; ++c) {
            for (size_t h = 0; h < q[c].size(); ++h) {
                const int i = q[c][h];
                const int z = i % CHUNK_WIDTH, y = (i / CHUNK_WIDTH) % CHUNK_HEIGHT, x = i / (CHUNK_WIDTH * CHUNK_HEIGHT);
                const int l = lv[c][i];
                if (l <= 1) continue;
                for (int d = 0; d < 6; ++d) {
                    const int nx = x + dx[d], ny = y + dy[d], nz = z + dz[d];
                    if (nx < 0 || nx >= CHUNK_WIDTH || ny < 0 || ny >= CHUNK_HEIGHT || nz < 0 || nz >= CHUNK_WIDTH) continue;
                    const BlockId nid = B[nx][ny][nz];
                    if (nid != 0 && light::blockLight(nid).opaque) continue;
                    const int ni = idx(nx, ny, nz);
                    if (lv[c][ni] < l - 1) { lv[c][ni] = uint8_t(l - 1); q[c].push_back(ni); }
                }
            }
        }
        for (int x = 0; x < CHUNK_WIDTH; ++x) for (int y = 0; y < CHUNK_HEIGHT; ++y) for (int z = 0; z < CHUNK_WIDTH; ++z) {
            const int i = idx(x, y, z);
            v->setLocalLight(x, y, z, light::pack(lv[0][i], lv[1][i], lv[2][i], lv[3][i]));
        }
    }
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
