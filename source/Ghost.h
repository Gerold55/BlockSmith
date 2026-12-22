// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Ghosts: a region of blocks (Region.h) drawn see-through at a place of your choice, in this game only.
// For placing a build: you see it follow your aim, turn, and sit where it will go before anything is changed.
//
//   engine.set_ghost(key, region)                      show this region (replaces the one with that key; meshed once)
//   engine.move_ghost(key, x, y, z [, alpha [, r, g, b]])   where its lowest corner is (can be fractions: it glides), how see-through
//                                                      (0..1, default 0.5) and the colour it leans toward (default blue-white; red: "can't go here")
//   engine.show_ghost(key, on)                         hide it (or show it again) without losing it
//   engine.clear_ghost(key)   engine.clear_ghosts()   engine.has_ghost(key)
//
// The picture is made like a build moving (World::movingRegions): the world's own chunk mesher, so doors, slabs, stairs, glass and plants
// look as they will. It is drawn in the world's pass with the voxel shader's u_Ghost = (r, g, b, alpha). Turn a ghost by giving it a turned
// region (region:rotate(90)); a new region is meshed once and then only moved. Nothing here touches the world or other players.
// Limits: 64 ghosts, each at most Region::kMaxCells cells; blocks above the world's height are left out.

#include "Region.h"
#include <glm/glm.hpp>
#include <map>
#include <memory>
#include <string>
#include <vector>

struct GhostVisual {
    Region region;
    std::vector<MovingVisual::Piece> pieces;
    bool built = false;
    bool shown = false;                 // move_ghost has been called: nothing is drawn before it knows where
    const World* world = nullptr;       // the world it was meshed for (a new world: meshed again)
    glm::vec3 corner{ 0.0f };
    float alpha = 0.5f;
    glm::vec3 tint{ 0.6f, 0.8f, 1.0f };
    glm::ivec3 tintFrom{ 0 };           // where the biome colours were taken from when it was meshed
};
inline std::map<std::string, GhostVisual> g_Ghosts;

// Builds the pieces (one ChunkData + mesh for each 16 x 16 column of the region); needs the graphics thread
inline void buildGhostMeshes(GhostVisual& g, const World& world, const glm::ivec3& tintAt) {
    g.pieces.clear();
    g.world = &world;
    g.tintFrom = tintAt;
    auto& breg = BlockRegistry::getInstance();
    const Region& r = g.region;
    const int px = (r.size.x + CHUNK_WIDTH - 1) / CHUNK_WIDTH, pz = (r.size.z + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
    g.pieces.resize(static_cast<size_t>(px) * pz);
    for (int i = 0; i < px; ++i)
        for (int j = 0; j < pz; ++j) {
            auto& piece = g.pieces[static_cast<size_t>(i) * pz + j];
            piece.at = glm::ivec3(i * CHUNK_WIDTH, 0, j * CHUNK_WIDTH);
            piece.data = std::make_unique<ChunkData>();
            ChunkData& d = *piece.data;
            d.enableLight();
            for (int lx = 0; lx < CHUNK_WIDTH; ++lx)
                for (int lz = 0; lz < CHUNK_WIDTH; ++lz) {
                    const int rx = piece.at.x + lx, rz = piece.at.z + lz;
                    for (int y = 0; y < CHUNK_HEIGHT; ++y) d.setLocalLight(lx, y, lz, ChunkData::kFullSky);
                    // the biome colours of the place it was first shown (grass keeps a grass colour)
                    if (const ChunkData* src = world.chunkData(World::ChunkCoord{
                            static_cast<int>(std::floor(static_cast<float>(tintAt.x + rx) / CHUNK_WIDTH)),
                            static_cast<int>(std::floor(static_cast<float>(tintAt.z + rz) / CHUNK_WIDTH)) })) {
                        const int sx = ((tintAt.x + rx) % CHUNK_WIDTH + CHUNK_WIDTH) % CHUNK_WIDTH;
                        const int sz = ((tintAt.z + rz) % CHUNK_WIDTH + CHUNK_WIDTH) % CHUNK_WIDTH;
                        for (int ch = 0; ch < ChunkData::kTintChannels; ++ch)
                            if (src->hasTint(ch)) d.setColumnTint(lx, lz, src->getColumnTint(sx, sz, ch), ch);
                    }
                    if (rx >= r.size.x || rz >= r.size.z) continue;
                    for (int y = 0; y < r.size.y && y < CHUNK_HEIGHT; ++y) {
                        const size_t idx = r.index(rx, y, rz);
                        if (r.ids[idx] != 0 && breg.getBlock(r.ids[idx]).id == r.ids[idx]) d.setBlockWithMeta(lx, y, lz, r.ids[idx], r.metas[idx]);
                    }
                }
        }
    // linked to each other, so faces between the pieces are left out as in the world
    for (int i = 0; i < px; ++i)
        for (int j = 0; j < pz; ++j) {
            ChunkData& d = *g.pieces[static_cast<size_t>(i) * pz + j].data;
            if (i + 1 < px) d.neighbors[0] = g.pieces[static_cast<size_t>(i + 1) * pz + j].data.get();
            if (i > 0)      d.neighbors[1] = g.pieces[static_cast<size_t>(i - 1) * pz + j].data.get();
            if (j + 1 < pz) d.neighbors[4] = g.pieces[static_cast<size_t>(i) * pz + j + 1].data.get();
            if (j > 0)      d.neighbors[5] = g.pieces[static_cast<size_t>(i) * pz + j - 1].data.get();
        }
    for (auto& piece : g.pieces) {
        piece.mesh = std::make_unique<ChunkMesh>();
        piece.mesh->generateMeshData(*piece.data);
        piece.mesh->uploadMesh();
    }
    g.built = true;
}

// Draws every ghost (called by the frame, with the voxel program in use and its view / projection set)
inline void drawGhosts(rhi::ProgramView prog, const World& world) {
    if (g_Ghosts.empty()) return;
    const rhi::Uniform modelLoc = prog.find("model");
    bool any = false;
    for (auto& kv : g_Ghosts) {
        GhostVisual& g = kv.second;
        if (!g.shown) continue;
        if (!g.built || g.world != &world) buildGhostMeshes(g, world, glm::ivec3(glm::floor(g.corner)));
        if (!any) {
            prog.setFloat("u_ChunkFade", 1.0f);
            prog.setInt("u_Detached", 1);
            rhi::setBlend(rhi::Blend::Alpha);
            rhi::setDepthWrite(false);
            any = true;
        }
        prog.setVec4("u_Ghost", g.tint.r, g.tint.g, g.tint.b, g.alpha);
        for (const auto& piece : g.pieces) {
            const glm::mat4 model = glm::translate(glm::mat4(1.0f), g.corner + glm::vec3(piece.at));
            modelLoc.setMat4(glm::value_ptr(model));
            piece.mesh->drawOpaque();
            piece.mesh->drawLiquid();
            piece.mesh->drawTransparent();
        }
    }
    if (any) {
        prog.setVec4("u_Ghost", 0.0f, 0.0f, 0.0f, 0.0f);
        prog.setInt("u_Detached", 0);
        rhi::setDepthWrite(true);
        rhi::setBlend(rhi::Blend::Alpha);
    }
}
