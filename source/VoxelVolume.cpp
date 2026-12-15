// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "VoxelVolume.h"
#include "Block.h"
#include "BlockShape.h"
#include "ChunkData.h"
#include "Fluids.h"
#include <algorithm>
#include <cmath>

namespace {

inline int floorDivV(int a, int b) { return (a >= 0) ? a / b : -((-a + b - 1) / b); }

// How much light each block stops, worked out once per registry change
std::vector<uint8_t> g_opacity;   // indexed by block id
size_t g_opacityBlocks = 0;
int g_opacityRevision = 0;

void buildOpacity() {
    auto& reg = BlockRegistry::getInstance();
    const auto& all = reg.getAllBlocks();
    if (g_opacityBlocks == all.size() && g_opacityRevision == g_blockShapeRevision) return;
    g_opacityBlocks = all.size(); g_opacityRevision = g_blockShapeRevision;
    g_opacity.assign(std::max<size_t>(256, all.size()), 0);
    for (const BlockProperty& p : all) {
        if (p.id == 0) continue;
        uint8_t o = 0;
        if (const FluidDef* fl = FluidRegistry::get().forBlock(p.id)) {
            // water (and other clear liquids): light gets through, a little dimmer; glowing or
            // thick ones (lava) stop it
            o = (fl->name.find("water") != std::string::npos || (p.isTransparent && p.name.find("lava") == std::string::npos &&
                 p.lightEmit[0] + p.lightEmit[1] + p.lightEmit[2] == 0))
                ? VoxelVolume::kWater : 255;
        }
        else if (p.pattern == "plantlike" || p.pattern == "sign" || p.pattern == "wall_sign" || p.pattern == "mirror") o = 0;
        else if (p.pattern == "door") o = 0;                           // (a thin panel: let light past)
        else if (shape::isLayers(p)) o = 40;                           // (snow layers: the light gets nearly all the way through)
        else if (shape::isPartial(p)) o = 200;                         // slabs, stairs: mostly solid (201 waterlogged: fillColumn)
        else if (!p.modelPath.empty() && p.hasSelectionBox && !p.isTransparent) {
            // a model that fills only part of its cell (a wire, a pipe, a lamp on a stalk): its shadow is as big as what it fills, not
            // a full block's. The box is the model's measured (or the mod's selection_box) size.
            const glm::vec3 d = glm::max(p.selMax - p.selMin, glm::vec3(0.0f));
            const float vol = std::min(1.0f, d.x * d.y * d.z);
            o = static_cast<uint8_t>(std::clamp(vol * 380.0f, 0.0f, 255.0f));
            if (o == VoxelVolume::kWater || o == VoxelVolume::kFoliage) ++o;          // (those values mean water and leaves)
            if (o == VoxelVolume::kWaterlogged) --o;
        }
        else if (p.isCutout) o = VoxelVolume::kFoliage;                          // leaves: holes the light gets through
        else if (p.isTransparent) {
            // glass: clear lets nearly everything through; coloured glass less
            const float f = (p.lightFilter[0] + p.lightFilter[1] + p.lightFilter[2]) / 3.0f;
            o = static_cast<uint8_t>(std::clamp(10.0f + (1.0f - f) * 120.0f, 0.0f, 255.0f));
            if (o == VoxelVolume::kWater) o = VoxelVolume::kWater + 1;   // (that value means water)
        }
        else if (p.pattern == "cube") o = 255;
        else o = 127;                                                  // other shapes: half
        g_opacity[p.id] = o;
    }
}

} // namespace

void VoxelVolume::invalidateOpacity() { g_opacityBlocks = static_cast<size_t>(-1); }

uint8_t VoxelVolume::opacityOf(BlockId blockId) {
    buildOpacity();
    return blockId < g_opacity.size() ? g_opacity[blockId] : 0;
}

// (No GL calls here: the global volume is destroyed after the window and its GL context are
// gone, and the texture goes with the context anyway)
VoxelVolume::~VoxelVolume() { m_tex.abandon(); }

void VoxelVolume::clear() {
    m_haveOrigin = false;
    m_dirty.clear();
    std::fill(m_cells.begin(), m_cells.end(), 0);
}

void VoxelVolume::markAll() {
    const int cx0 = floorDivV(m_origin.x, CHUNK_WIDTH), cz0 = floorDivV(m_origin.z, CHUNK_WIDTH);
    const int n = m_activeSize / CHUNK_WIDTH;
    for (int i = 0; i < n; ++i)
        for (int k = 0; k < n; ++k) m_dirty.insert({ cx0 + i, cz0 + k });
}

void VoxelVolume::update(const World& world, const glm::vec3& camera, const std::vector<std::pair<int, int>>& changed,
                         bool extendedRange) {
    if (!m_tex.valid()) {
        m_cells.assign(static_cast<size_t>(kSize) * kHeight * kSize, 0);
        m_tex.allocateR8(kSize, kHeight, kSize, m_cells.data());
    }
    buildOpacity();

    // Where the volume is: centred on the camera across (on chunk lines); the whole height
    const int cx = floorDivV(static_cast<int>(std::floor(camera.x)), CHUNK_WIDTH) * CHUNK_WIDTH;
    const int cz = floorDivV(static_cast<int>(std::floor(camera.z)), CHUNK_WIDTH) * CHUNK_WIDTH;
    const int desiredSize = extendedRange ? kSize : kStandardSize;
    const int previousSize = m_activeSize;
    const glm::ivec3 want(cx - desiredSize / 2, 0, cz - desiredSize / 2);
    if (!m_haveOrigin) {
        // the first time: every column
        m_activeSize = desiredSize;
        m_origin = want;
        m_haveOrigin = true;
        m_dirty.clear();
        markAll();
    } else if (want != m_origin || desiredSize != m_activeSize) {
        // moved sideways: the columns that came into range
        const glm::ivec3 old = m_origin;
        m_activeSize = desiredSize;
        m_origin = want;
        const int oldN = previousSize / CHUNK_WIDTH;
        const int n = m_activeSize / CHUNK_WIDTH;
        const int ox0 = floorDivV(old.x, CHUNK_WIDTH), oz0 = floorDivV(old.z, CHUNK_WIDTH);
        const int nx0 = floorDivV(m_origin.x, CHUNK_WIDTH), nz0 = floorDivV(m_origin.z, CHUNK_WIDTH);
        for (int i = 0; i < n; ++i)
            for (int k = 0; k < n; ++k) {
                const int x = nx0 + i, z = nz0 + k;
                if (x < ox0 || x >= ox0 + oldN || z < oz0 || z >= oz0 + oldN) m_dirty.insert({ x, z });
            }
        // (columns that left the range are dropped)
        for (auto it = m_dirty.begin(); it != m_dirty.end();) {
            if (it->first < nx0 || it->first >= nx0 + n || it->second < nz0 || it->second >= nz0 + n) it = m_dirty.erase(it);
            else ++it;
        }
    }
    for (const auto& c : changed) m_dirty.insert(c);

    // Fill some columns now, nearest the camera first (the rest next frames)
    if (m_dirty.empty()) return;
    const int pcx = floorDivV(cx, CHUNK_WIDTH), pcz = floorDivV(cz, CHUNK_WIDTH);
    std::vector<std::pair<int, int>> order(m_dirty.begin(), m_dirty.end());
    std::sort(order.begin(), order.end(), [&](const auto& a, const auto& b) {
        const int da = (a.first - pcx) * (a.first - pcx) + (a.second - pcz) * (a.second - pcz);
        const int db = (b.first - pcx) * (b.first - pcx) + (b.second - pcz) * (b.second - pcz);
        return da < db;
    });
    // (a handful a frame normally; many more right after joining or a teleport, so the traced
    // lighting is there within a few frames instead of filling in slowly)
    const int kColumnsPerFrame = order.size() > 16 ? 32 : 8;
    int done = 0;
    for (const auto& c : order) {
        if (done >= kColumnsPerFrame) break;
        if (!world.chunkData(c)) continue;          // not loaded yet: stays to fill later
        fillColumn(world, c.first, c.second);
        m_dirty.erase(c);
        ++done;
    }
    // columns out of range or long unloaded are kept until they load; give up on far ones
}

void VoxelVolume::fillColumn(const World& world, int ccx, int ccz) {
    const ChunkData* data = world.chunkData({ ccx, ccz });
    if (!data) return;
    const int n = m_activeSize / CHUNK_WIDTH;
    const int nx0 = floorDivV(m_origin.x, CHUNK_WIDTH), nz0 = floorDivV(m_origin.z, CHUNK_WIDTH);
    if (ccx < nx0 || ccx >= nx0 + n || ccz < nz0 || ccz >= nz0 + n) return;
    const int baseX = ccx * CHUNK_WIDTH, baseZ = ccz * CHUNK_WIDTH;
    const int tx0 = baseX & (kSize - 1), tz0 = baseZ & (kSize - 1);
    // the texture's layout is x + y*S + z*S*S, each world cell at (cell & 255)
    for (int lz = 0; lz < CHUNK_WIDTH; ++lz) {
        for (int wy = 0; wy < kHeight; ++wy) {
            uint8_t* row = &m_cells[static_cast<size_t>(tx0) + static_cast<size_t>(wy) * kSize +
                                    static_cast<size_t>(tz0 + lz) * kSize * kHeight];
            for (int lx = 0; lx < CHUNK_WIDTH; ++lx) {
                const BlockId id = data->getLocalBlock(lx, wy, lz);

                uint8_t o = g_opacity[id];
                // a waterlogged slab or stairs: the shaders treat the cell as water too
                if (o == 200 && (data->getLocalMetadata(lx, wy, lz) & shape::kWaterlogged) &&
                    shape::isWaterlogged(BlockRegistry::getInstance().getBlock(id), data->getLocalMetadata(lx, wy, lz)))
                    o = kWaterlogged;
                row[lx] = o;
            }
        }
    }
    // Upload that 16 x 256 x 16 box
    m_tex.updateR8(tx0, 0, tz0, CHUNK_WIDTH, kHeight, CHUNK_WIDTH,
                   &m_cells[static_cast<size_t>(tx0) + static_cast<size_t>(tz0) * kSize * kHeight], kSize, kHeight);
}

void VoxelVolume::bind(const rhi::ProgramView& program, int unit, bool enabled) const {
    m_tex.bind(unit);
    program.setInt("u_Voxels", unit);
    program.setIVec3("u_VoxOrigin", m_origin.x, m_origin.y, m_origin.z);
    program.setInt("u_VoxSize", m_activeSize);
    program.setInt("u_VoxEnabled", (enabled && m_tex.valid() && m_haveOrigin) ? 1 : 0);
    // Which chunk columns hold the blocks that are there now (not ones waiting to be filled)
    int valid[256] = {};
    const int n = m_activeSize / CHUNK_WIDTH;
    const int nx0 = floorDivV(m_origin.x, CHUNK_WIDTH), nz0 = floorDivV(m_origin.z, CHUNK_WIDTH);
    for (int i = 0; i < n; ++i)
        for (int k = 0; k < n; ++k) {
            const int cx = nx0 + i, cz = nz0 + k;
            if (m_dirty.count({ cx, cz })) continue;
            valid[(cx & 15) + (cz & 15) * 16] = 1;
        }
    program.setIntArray("u_VoxColValid", valid, 256);
}
