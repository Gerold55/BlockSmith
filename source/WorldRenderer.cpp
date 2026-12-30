// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "WorldRenderer.h"
#include "../api/BandView.h"
#include "RenderProfile.h"
#include "ChunkMesh.h"
#include "MeshWorker.h"
#include "Fluids.h"
#include "ChunkData.h"
#include "Types.h"
#include "GraphicsOptions.h"
#include "Light.h"
#include <glm/gtc/matrix_transform.hpp>
#include <glm/gtc/type_ptr.hpp>
#include <algorithm>
#include <climits>
#include <cmath>

namespace {

using Clock = std::chrono::steady_clock;

constexpr float kChunkFadeSeconds = 0.6f;   // how long a new chunk takes to fully appear

float elapsedMs(Clock::time_point start) {
    return std::chrono::duration<float, std::milli>(Clock::now() - start).count();
}

inline int floorDiv(int a, int b) {
    int q = a / b;
    if ((a % b != 0) && ((a < 0) != (b < 0))) --q;
    return q;
}

int chunkDist2(const World::ChunkCoord& a, const World::ChunkCoord& b) {
    const int dx = a.first - b.first;
    const int dz = a.second - b.second;
    return dx * dx + dz * dz;
}

glm::vec3 originOf(const World::ChunkCoord& c) {
    return glm::vec3(static_cast<float>(c.first * CHUNK_WIDTH), 0.0f,
                     static_cast<float>(c.second * CHUNK_WIDTH));
}

// Gribb-Hartmann frustum extraction from a combined projection * view matrix.
struct Frustum {
    glm::vec4 planes[6];
};

Frustum makeFrustum(const glm::mat4& m) {
    const glm::vec4 row0(m[0][0], m[1][0], m[2][0], m[3][0]);
    const glm::vec4 row1(m[0][1], m[1][1], m[2][1], m[3][1]);
    const glm::vec4 row2(m[0][2], m[1][2], m[2][2], m[3][2]);
    const glm::vec4 row3(m[0][3], m[1][3], m[2][3], m[3][3]);

    Frustum f;
    f.planes[0] = row3 + row0;  // left
    f.planes[1] = row3 - row0;  // right
    f.planes[2] = row3 + row1;  // bottom
    f.planes[3] = row3 - row1;  // top
    f.planes[4] = row3 + row2;  // near
    f.planes[5] = row3 - row2;  // far
    for (auto& p : f.planes) {
        const float len = glm::length(glm::vec3(p));
        if (len > 0.0f) p /= len;
    }
    return f;
}

bool boxInFrustum(const Frustum& f, const glm::vec3& boxMin, const glm::vec3& boxMax) {
    for (const auto& p : f.planes) {
        const glm::vec3 n(p);
        const glm::vec3 positive(n.x >= 0.0f ? boxMax.x : boxMin.x,
                                 n.y >= 0.0f ? boxMax.y : boxMin.y,
                                 n.z >= 0.0f ? boxMax.z : boxMin.z);
        if (glm::dot(n, positive) + p.w < 0.0f) return false;
    }
    return true;
}

} // namespace

WorldRenderer::WorldRenderer() = default;
WorldRenderer::~WorldRenderer() = default;

void WorldRenderer::clear(bool forceRebuild) {
    if (m_worker) { m_worker->drain(); m_inFlight.clear(); }   // (nothing may still read the registries and textures that are about to change)
    m_meshes.clear();
    m_bandMeshes.clear();
    m_bandDirty.clear();
    m_bandInFlight.clear();
    m_bandUpload.clear();
    m_needsMesh.clear();
    m_needsUpload.clear();
    m_firstUpload.clear();
    m_forceRebuild = forceRebuild;
    m_visible.clear();
}

void WorldRenderer::update(World& world, const glm::vec3& playerPos) {
    // World was reset (new world / quit to menu): drop everything we had.
    if (world.resetCount() != m_seenResetCount) {
        m_seenResetCount = world.resetCount();
        clear();
    }

    // clear(true): mesh every chunk that's still loaded again (nothing else would ask for it)
    if (m_forceRebuild) {
        m_forceRebuild = false;
        for (const auto& entry : world.chunks) { m_needsMesh.insert(entry.first); m_bandDirty.insert(entry.first); }
    }

    for (const ChunkCoord& c : world.takeUnloadedChunks()) {
        m_meshes.erase(c);
        m_needsMesh.erase(c);
        m_needsUpload.erase(c);
        m_firstUpload.erase(c);
        dropBandMeshes(c);
        m_bandDirty.erase(c);
    }
    for (const ChunkCoord& c : world.takeDirtyChunks()) {
        m_needsMesh.insert(c);
        m_bandDirty.insert(c);
    }

    retargetLod(world, playerPos);
    rebuildMeshes(world, playerPos);
    uploadMeshes();
    rebuildBands(world, playerPos);
    g_ChunkBacklog = static_cast<int>(m_needsMesh.size() + m_inFlight.size() + m_needsUpload.size() + m_bandDirty.size() + m_bandUpload.size());
}

void WorldRenderer::dropBandMeshes(const ChunkCoord& c) {
    auto it = m_bandMeshes.lower_bound(std::make_tuple(c.first, c.second, INT_MIN));
    while (it != m_bandMeshes.end() && std::get<0>(it->first) == c.first && std::get<1>(it->first) == c.second) it = m_bandMeshes.erase(it);
}

// Infinite height (api/BandView.h): the blocks of a column above y=255 / below y=0 are meshed band by band, each as a copy of the column with
// that band's blocks in the normal range, and drawn moved up by band*256. Nearest columns first, on the mesh workers.
void WorldRenderer::rebuildBands(const World& world, const glm::vec3& playerPos) {
    // uploads first, within the same pace as the columns'
    const auto upStart = Clock::now();
    for (auto it = m_bandUpload.begin(); it != m_bandUpload.end();) {
        if (elapsedMs(upStart) >= m_uploadBudgetMs) break;
        const auto mIt = m_bandMeshes.find(*it);
        if (mIt != m_bandMeshes.end() && mIt->second->meshReadyForUpload) mIt->second->uploadMesh();
        it = m_bandUpload.erase(it);
    }
    if (m_bandDirty.empty()) return;
    const ChunkCoord p{floorDiv(static_cast<int>(std::floor(playerPos.x)), CHUNK_WIDTH),
                       floorDiv(static_cast<int>(std::floor(playerPos.z)), CHUNK_WIDTH)};
    std::vector<ChunkCoord> order(m_bandDirty.begin(), m_bandDirty.end());
    std::sort(order.begin(), order.end(), [p](const ChunkCoord& a, const ChunkCoord& b) { return chunkDist2(a, p) < chunkDist2(b, p); });
    FluidRegistry::get().refresh();
    const auto start = Clock::now();
    const float budget = m_worker ? m_snapshotBudgetMs : m_meshBudgetMs;
    for (const ChunkCoord& c : order) {
        if (m_worker && m_bandInFlight.size() >= static_cast<size_t>(m_worker->threadCount()) * 2) break;
        const ChunkData* data = world.chunkData(c);
        if (!data || !data->hasExtraBands()) { dropBandMeshes(c); m_bandDirty.erase(c); continue; }
        const auto busy = m_bandInFlight.lower_bound(std::make_tuple(c.first, c.second, INT_MIN));
        if (busy != m_bandInFlight.end() && std::get<0>(*busy) == c.first && std::get<1>(*busy) == c.second) continue;   // again when done
        m_bandDirty.erase(c);
        const int column = lodFor(c, p, world.renderDistance(), 0);
        for (const auto& kv : data->extraBands()) {
            const auto key = std::make_tuple(c.first, c.second, kv.first);
            auto& mesh = m_bandMeshes[key];
            if (!mesh) {
                mesh = std::make_unique<ChunkMesh>();
                mesh->batchSlot = chunkarena::enabled ? chunkarena::acquireSlot() : -1;
            }
            mesh->lodLevel = column;
            auto snap = bandview::snapshot(*data, kv.first);
            if (m_worker) {
                auto job = std::make_unique<MeshWorker::Snapshot>();
                for (int i = 0; i < 9; ++i) job->cell[i] = std::move(snap->cell[i]);
                m_worker->submit(c, std::move(job), column, kv.first);
                m_bandInFlight.insert(key);
            } else {
                mesh->generateMeshData(*snap->cell[4], false, column);
                m_bandUpload.insert(key);
            }
        }
        if (elapsedMs(start) >= budget) break;
    }
}

int WorldRenderer::lodFor(const ChunkCoord& c, const ChunkCoord& player, int renderDistance, int currentLod) const {
    if (!g_DistantDetail) return 0;
    const float start = static_cast<float>(g_PerfLodStart);   // 8 chunks, less when Auto Performance has to save frame time
    const float d = std::sqrt(static_cast<float>(chunkDist2(c, player)));
    const int farLod = m_outdoors ? 2 : 1;
    if (currentLod > 0) return d > start - 0.5f ? farLod : 0;     // already far: stays far until it is just inside `start`
    return d >= start + 0.5f ? farLod : 0;                     // near: goes far just beyond `start`
}

// When the player changes chunk (or the setting / view distance changes), chunks that crossed the line are meshed again
void WorldRenderer::retargetLod(const World& world, const glm::vec3& playerPos) {
    const ChunkCoord p{floorDiv(static_cast<int>(std::floor(playerPos.x)), CHUNK_WIDTH),
                       floorDiv(static_cast<int>(std::floor(playerPos.z)), CHUNK_WIDTH)};
    const int rd = world.renderDistance();
    // Outdoors = sky light at the eye (with a gap, so the edge of a cave mouth doesn't flip it back and forth)
    const int skyHere = light::sky(world.getLightAt(glm::ivec3(static_cast<int>(std::floor(playerPos.x)), static_cast<int>(std::floor(playerPos.y)),
                                                                static_cast<int>(std::floor(playerPos.z)))));
    const bool outdoors = m_outdoors ? skyHere > 3 : skyHere >= 8;
    if (p == m_lodPlayer && rd == m_lodRD && g_DistantDetail == m_lodOn && outdoors == m_outdoors && g_PerfLodStart == m_lodStart) return;
    m_lodPlayer = p; m_lodRD = rd; m_lodOn = g_DistantDetail; m_outdoors = outdoors; m_lodStart = g_PerfLodStart;
    for (auto& entry : m_meshes) {
        if (!entry.second || !entry.second->everUploaded) continue;      // (not built yet: it gets the right detail when it is)
        if (lodFor(entry.first, p, rd, entry.second->lodLevel) != entry.second->lodLevel) { m_needsMesh.insert(entry.first); m_bandDirty.insert(entry.first); }
    }
}

// Meshes on worker threads (MeshWorker.h): the main thread copies a chunk and its neighbours (cheap) and, a few
// frames later, takes the finished vertex lists and uploads them. A chunk that changes while it is being built
// stays in m_needsMesh and is built again as soon as the first result is in.
void WorldRenderer::rebuildMeshesAsync(const World& world, const glm::vec3& playerPos) {
    for (MeshWorker::Result& r : m_worker->takeFinished()) {
        if (r.band != 0) {
            const auto key = std::make_tuple(r.coord.first, r.coord.second, r.band);
            m_bandInFlight.erase(key);
            const auto b = m_bandMeshes.find(key);
            if (b != m_bandMeshes.end()) { b->second->takeMeshData(*r.mesh); m_bandUpload.insert(key); }
            continue;
        }
        m_inFlight.erase(r.coord);
        const auto it = m_meshes.find(r.coord);
        if (it == m_meshes.end()) continue;               // unloaded meanwhile
        it->second->takeMeshData(*r.mesh);
        m_needsUpload.insert(r.coord);
        m_meshed.push_back(r.coord);
    }
    if (m_needsMesh.empty()) return;

    FluidRegistry::get().refresh();                       // (block ids by name; the workers must not do this)
    const ChunkCoord p{floorDiv(static_cast<int>(std::floor(playerPos.x)), CHUNK_WIDTH),
                       floorDiv(static_cast<int>(std::floor(playerPos.z)), CHUNK_WIDTH)};
    std::vector<ChunkCoord> order(m_needsMesh.begin(), m_needsMesh.end());
    std::sort(order.begin(), order.end(), [p](const ChunkCoord& a, const ChunkCoord& b) {
        return chunkDist2(a, p) < chunkDist2(b, p);
    });
    const size_t maxInFlight = static_cast<size_t>(m_worker->threadCount()) * 3;   // (each waiting job holds ~3 MB of copies)
    const auto start = Clock::now();
    for (const ChunkCoord& c : order) {
        if (m_inFlight.size() >= maxInFlight) break;
        if (m_inFlight.count(c)) continue;                // built again when the running job is done
        const ChunkData* data = world.chunkData(c);
        m_needsMesh.erase(c);
        if (!data) { m_meshes.erase(c); continue; }       // unloaded meanwhile
        auto& mesh = m_meshes[c];
        if (!mesh) {
            mesh = std::make_unique<ChunkMesh>();
            mesh->batchSlot = chunkarena::enabled ? chunkarena::acquireSlot() : -1;
        }
        const int lod = lodFor(c, p, world.renderDistance(), mesh->lodLevel);
        mesh->lodLevel = lod;
        m_worker->submit(c, MeshWorker::snapshot(*data), lod);
        m_inFlight.insert(c);
        if (elapsedMs(start) >= m_snapshotBudgetMs) break;
    }
    if (renderprof::enabled()) renderprof::c().meshThisFrame += elapsedMs(start);
}

// Rebuilds meshes nearest-first until the mesh budget runs out.
void WorldRenderer::rebuildMeshes(const World& world, const glm::vec3& playerPos) {
    if (!m_workerInit) {
        m_workerInit = true;
        const int n = MeshWorker::defaultThreads();
        if (n > 0) m_worker = std::make_unique<MeshWorker>(n);
    }
    if (m_worker) { rebuildMeshesAsync(world, playerPos); return; }
    if (m_needsMesh.empty()) return;

    const ChunkCoord p{floorDiv(static_cast<int>(std::floor(playerPos.x)), CHUNK_WIDTH),
                       floorDiv(static_cast<int>(std::floor(playerPos.z)), CHUNK_WIDTH)};
    std::vector<ChunkCoord> order(m_needsMesh.begin(), m_needsMesh.end());
    std::sort(order.begin(), order.end(), [p](const ChunkCoord& a, const ChunkCoord& b) {
        return chunkDist2(a, p) < chunkDist2(b, p);
    });

    const auto start = Clock::now();
    for (const ChunkCoord& c : order) {
        m_needsMesh.erase(c);
        const ChunkData* data = world.chunkData(c);
        if (!data) {                       // unloaded meanwhile
            m_meshes.erase(c);
            continue;
        }
        auto& mesh = m_meshes[c];
        if (!mesh) {
            mesh = std::make_unique<ChunkMesh>();
            mesh->batchSlot = chunkarena::enabled ? chunkarena::acquireSlot() : -1;   // (-1: no slot left, drawn on its own)
        }
        const auto t0 = Clock::now();
        mesh->lodLevel = lodFor(c, p, world.renderDistance(), mesh->lodLevel);
        mesh->generateMeshData(*data, false, mesh->lodLevel);
        if (renderprof::enabled()) {
            const double ms = renderprof::msSince(t0);
            auto& k = renderprof::c();
            k.meshMs.add(ms); ++k.chunksMeshed; k.meshThisFrame += ms;
        }
        m_needsUpload.insert(c);
        m_meshed.push_back(c);
        if (elapsedMs(start) >= m_meshBudgetMs) break;
    }
}

void WorldRenderer::uploadMeshes() {
    // Uploads are paced with a debt: one upload that ran long (a driver stall) is paid back by skipping uploads on the next frames, so
    // a hitch is one frame and not several in a row, and the average stays at the budget. At least one upload per frame still goes
    // through when there is no debt, so loading never starves.
    if (m_uploadDebtMs > 0.0) { m_uploadDebtMs = std::max(0.0, m_uploadDebtMs - m_uploadBudgetMs); if (m_uploadDebtMs > 0.0) return; }
    const auto start = Clock::now();
    for (auto it = m_needsUpload.begin(); it != m_needsUpload.end();) {
        if (elapsedMs(start) >= m_uploadBudgetMs) break;
        auto mIt = m_meshes.find(*it);
        if (mIt != m_meshes.end() && mIt->second->meshReadyForUpload) {
            const auto t0 = Clock::now();
            mIt->second->uploadMesh();
            const double ms = elapsedMs(t0);
            if (ms > m_uploadBudgetMs * 3.0) m_uploadDebtMs += std::min(ms, 60.0);
            if (renderprof::enabled()) {
                renderprof::c().uploadMs.add(ms); renderprof::c().meshThisFrame += ms;
            }
            // Start the fade-in the first time this chunk's mesh reaches the GPU.
            m_firstUpload.emplace(*it, Clock::now());
        }
        it = m_needsUpload.erase(it);
    }
}

// 0 at the moment a chunk first appears, rising to 1 over kChunkFadeSeconds.
float WorldRenderer::chunkFade(const ChunkCoord& c) const {
    const auto it = m_firstUpload.find(c);
    if (it == m_firstUpload.end()) return 1.0f;
    return std::clamp(elapsedMs(it->second) / (kChunkFadeSeconds * 1000.0f), 0.0f, 1.0f);
}

namespace {
void setChunkUniforms(const rhi::Uniform& modelLoc, const rhi::Uniform& fadeLoc, const glm::vec3& origin, float fade) {
    const glm::mat4 model = glm::translate(glm::mat4(1.0f), origin);
    modelLoc.setMat4(glm::value_ptr(model));
    fadeLoc.setFloat(fade);
}
} // namespace

// Opaque pass nearest-first (early depth rejection).
// Chunks whose opaque vertices live in a shared arena (ChunkMesh.h, chunkarena) are drawn in a few
// glMultiDrawArrays calls: their position and fade come from the data texture, so nothing changes between
// chunks. Chunks that don't (arena full, or a program without u_Batched) are drawn one by one as before.
void WorldRenderer::drawOpaque(const rhi::ProgramView& shaderProgram, std::vector<Visible>& list) const {
    std::sort(list.begin(), list.end(),
              [](const Visible& a, const Visible& b) { return a.dist2 < b.dist2; });
    const rhi::Uniform modelLoc = shaderProgram.find("model");
    const rhi::Uniform fadeLoc  = shaderProgram.find("u_ChunkFade");
    const rhi::Uniform batchedLoc = shaderProgram.find("u_Batched");
    rhi::setDepthTest(true);
    rhi::setDepthWrite(true);
    rhi::setBlend(rhi::Blend::None);
    const auto t0 = renderprof::enabled() ? renderprof::Clock::now() : renderprof::Clock::time_point();
    uint64_t calls = 0;
    int batchedChunks = 0;
    if (chunkarena::enabled && batchedLoc.valid()) {
        chunkarena::beginFrame();
        for (const Visible& v : list) {
            const ChunkMesh& m = *v.mesh;
            if (m.arenaId < 0 || m.arenaCount == 0 || m.batchSlot < 0) continue;
            chunkarena::setSlot(m.batchSlot, v.origin.x, v.origin.y, v.origin.z, v.fade);
            chunkarena::add(m.arenaId, m.arenaFirst, m.arenaCount);
            ++batchedChunks;
        }
        if (batchedChunks > 0) {
            constexpr int kDataUnit = 15;
            const glm::mat4 identity(1.0f);
            modelLoc.setMat4(glm::value_ptr(identity));
            batchedLoc.setInt(1);
            shaderProgram.setInt("u_ChunkData", kDataUnit);
            int ranges = 0;
            calls += static_cast<uint64_t>(chunkarena::drawAll(kDataUnit, ranges));
            batchedLoc.setInt(0);
        }
    }
    for (const Visible& v : list) {
        const ChunkMesh& m = *v.mesh;
        if (m.arenaId >= 0 && chunkarena::enabled && batchedLoc.valid()) continue;   // (drawn above)
        if (m.opaqueVertexCount > 0 && m.opaque.valid()) {
            setChunkUniforms(modelLoc, fadeLoc, v.origin, v.fade);
            m.drawOpaque();
            ++calls;
        }
    }
    if (renderprof::enabled()) {
        auto& k = renderprof::c();
        k.drawCalls = calls; k.batchedChunks = static_cast<uint64_t>(batchedChunks);
        k.submitMs.add(renderprof::msSince(t0));
    }
}

// Transparent pass farthest-first, blended, not writing depth (list sorted nearest-first).
// Faces turned away are culled: the faces inside a chunk aren't sorted, so without it a block's
// far side (an ice block's bottom, lit from below) could be drawn after its near side and cover
// it - ice came out dark, with bright strips where the near face showed past the far one.
// Liquids are meshed with both sides (ChunkMesh), so their surface still shows from underwater.
// Chunks go far to near; inside a chunk water and ice/glass are sorted together (ChunkMesh::drawBlendSorted). Before: liquids first, then the other see-through blocks, since faces were not sorted by
// depth, so water drawn after the ice on top of it covered the ice in lines and patches.
void WorldRenderer::drawTransparent(const rhi::ProgramView& shaderProgram, const std::vector<Visible>& list) const {
    const rhi::Uniform modelLoc = shaderProgram.find("model");
    const rhi::Uniform fadeLoc  = shaderProgram.find("u_ChunkFade");
    rhi::setDepthTest(true);
    rhi::setDepthWrite(false);
    rhi::setBlend(rhi::Blend::Alpha);
    const rhi::CullState cullWas = rhi::saveCull();
    // chunk faces are wound counter-clockwise outside (counter-clockwise as set now: a mirror's reflection (Mirrors.h) has it the other way round)
    rhi::cullBackFaces(cullWas);
    // Far chunks first. In each chunk the water and the other see-through blocks go together: a chunk that
    // has both draws one list sorted by distance (water in front of ice and ice in front of water both
    // blend the right way round); the others draw their water, then their glass. A few re-sorts a frame.
    int sortBudget = 4;
    for (auto it = list.rbegin(); it != list.rend(); ++it) {
        ChunkMesh* mesh = it->mesh;
        setChunkUniforms(modelLoc, fadeLoc, it->origin, it->fade);
        if (mesh->hasBlend()) {
            const bool closeEnough = it->dist2 < 96.0f * 96.0f;
            if (mesh->drawBlendSorted(m_eye - it->origin, closeEnough && sortBudget > 0)) --sortBudget;
            continue;
        }
        if (mesh->liquidVertexCount > 0 && mesh->liquid.valid()) mesh->drawLiquid();
        if (mesh->transparentVertexCount > 0 && mesh->transparent.valid()) mesh->drawTransparent();
    }
    rhi::restoreCull(cullWas);
    rhi::setDepthWrite(true);
}

// Tinting glass (BlockProperty::tintView): its faces drawn with multiply blending - the shader's
// u_TintPass gives each pixel the glass's colour as a filter (white where it's clear) - so the
// world, mobs and sky seen through it take its colour, at any time of day. Several blocks in a
// row multiply, like real glass.
//  - Only the faces turned toward you filter (back faces culled): light passes through a block
//    once, not once at the face it enters and again at the one it leaves. With both, ice and
//    tinted glass came out twice as dark, and darker still in stripes where faces overlapped.
//  - Drawn before the see-through blocks themselves (renderTransparent), so the glass's own
//    surface (and the water under ice) isn't darkened by its own filter.
void WorldRenderer::drawTint(const rhi::ProgramView& shaderProgram, const std::vector<Visible>& list) const {
    bool any = false;
    for (const auto& v : list) if (v.mesh->tintVertexCount > 0) { any = true; break; }
    if (!any) return;
    const rhi::Uniform modelLoc = shaderProgram.find("model");
    const rhi::Uniform fadeLoc  = shaderProgram.find("u_ChunkFade");
    const rhi::Uniform tintLoc  = shaderProgram.find("u_TintPass");
    rhi::setDepthTest(true);
    rhi::setDepthWrite(false);
    rhi::setBlend(rhi::Blend::Multiply);             // result = what's there x the glass colour
    const rhi::CullState cullWas = rhi::saveCull();
    rhi::cullBackFaces(cullWas);                     // (chunk faces are wound counter-clockwise outside; a mirror's reflection has it the other way)
    if (tintLoc.valid()) tintLoc.setInt(1);
    for (const auto& v : list) {
        if (v.mesh->tintVertexCount > 0 && v.mesh->tint.valid()) {
            setChunkUniforms(modelLoc, fadeLoc, v.origin, v.fade);
            v.mesh->drawTint();
        }
    }
    if (tintLoc.valid()) tintLoc.setInt(0);
    rhi::restoreCull(cullWas);
    rhi::setBlend(rhi::Blend::Alpha);
    rhi::setDepthWrite(true);
}

void WorldRenderer::drawList(const rhi::ProgramView& shaderProgram, std::vector<Visible>& list) const {
    drawOpaque(shaderProgram, list);
    drawTint(shaderProgram, list);          // (before the glass itself: see drawTint)
    drawTransparent(shaderProgram, list);
}

void WorldRenderer::collectVisible(const glm::mat4& viewProj, const glm::vec3& eye, std::vector<Visible>& list) {
    m_eye = eye;
    const Frustum frustum = makeFrustum(viewProj);
    list.clear();
    list.reserve(m_meshes.size());
    for (const auto& entry : m_meshes) {
        ChunkMesh* mesh = entry.second.get();
        if (mesh->opaqueVertexCount == 0 && mesh->transparentVertexCount == 0 && mesh->liquidVertexCount == 0) continue;

        const glm::vec3 boxMin = originOf(entry.first);
        const glm::vec3 boxMax = boxMin + glm::vec3(static_cast<float>(CHUNK_WIDTH),
                                                    static_cast<float>(CHUNK_HEIGHT),
                                                    static_cast<float>(CHUNK_WIDTH));
        if (!boxInFrustum(frustum, boxMin, boxMax)) continue;

        const glm::vec3 d = (boxMin + boxMax) * 0.5f - eye;
        if (g_PerfDrawScale < 0.999f && m_lodRD > 0) {       // Auto Performance: only part of the view distance is drawn (the fog closes in with it)
            const float reach = m_lodRD * static_cast<float>(CHUNK_WIDTH) * g_PerfDrawScale + 24.0f;
            if (d.x * d.x + d.z * d.z > reach * reach) continue;
        }
        list.push_back(Visible{mesh, boxMin, glm::dot(d, d), chunkFade(entry.first)});
    }
    for (const auto& entry : m_bandMeshes) {
        ChunkMesh* mesh = entry.second.get();
        if (mesh->opaqueVertexCount == 0 && mesh->transparentVertexCount == 0 && mesh->liquidVertexCount == 0 && mesh->tintVertexCount == 0) continue;
        const glm::vec3 boxMin(static_cast<float>(std::get<0>(entry.first) * CHUNK_WIDTH),
                               static_cast<float>(std::get<2>(entry.first)) * static_cast<float>(CHUNK_HEIGHT),
                               static_cast<float>(std::get<1>(entry.first) * CHUNK_WIDTH));
        const glm::vec3 boxMax = boxMin + glm::vec3(static_cast<float>(CHUNK_WIDTH), static_cast<float>(CHUNK_HEIGHT), static_cast<float>(CHUNK_WIDTH));
        if (!boxInFrustum(frustum, boxMin, boxMax)) continue;
        const glm::vec3 d = (boxMin + boxMax) * 0.5f - eye;
        {   // Phase 3: bands beyond the view distance (sideways OR up/down) are not drawn: a tower far above or below costs nothing
            const float reach = (m_lodRD > 0 ? static_cast<float>(m_lodRD) * static_cast<float>(CHUNK_WIDTH) : 256.0f) * g_PerfDrawScale + 24.0f + 0.5f * static_cast<float>(CHUNK_HEIGHT);
            if (glm::dot(d, d) > reach * reach) continue;
        }
        list.push_back(Visible{mesh, boxMin, glm::dot(d, d), 1.0f});
    }
}

void WorldRenderer::render(const rhi::ProgramView& shaderProgram, const glm::mat4& viewProj, const glm::vec3& eye) {
    std::vector<Visible> list;
    collectVisible(viewProj, eye, list);
    drawList(shaderProgram, list);
}

void WorldRenderer::renderOpaque(const rhi::ProgramView& shaderProgram, const glm::mat4& viewProj, const glm::vec3& eye) {
    collectVisible(viewProj, eye, m_visible);
    if (!renderprof::enabled()) { drawOpaque(shaderProgram, m_visible); return; }
    static renderprof::GpuTimer timer;
    int vp[4]; rhi::getViewport(vp);
    const float s = renderprof::fillScale();
    m_probeQuarter = s < 1.0f;
    if (m_probeQuarter) rhi::setViewportRect(vp[0], vp[1], static_cast<int>(vp[2] * s), static_cast<int>(vp[3] * s));
    timer.begin();
    drawOpaque(shaderProgram, m_visible);
    const double ms = timer.end();
    if (m_probeQuarter) rhi::setViewportRect(vp[0], vp[1], vp[2], vp[3]);
    if (ms >= 0.0) (m_probeQuarterAtSample ? renderprof::c().gpuOpaqueQuarter : renderprof::c().gpuOpaqueFull).add(ms);
    m_probeQuarterAtSample = m_probeQuarter;
    uint64_t verts = 0;
    for (const Visible& v : m_visible) verts += v.mesh->opaqueVertexCount;
    renderprof::c().drawVerts = verts; renderprof::c().drawChunks = m_visible.size();
}

void WorldRenderer::renderTransparent(const rhi::ProgramView& shaderProgram) {
    static renderprof::GpuTimer timer;
    timer.begin();
    drawTint(shaderProgram, m_visible);     // (before the glass itself: see drawTint)
    drawTransparent(shaderProgram, m_visible);
    { const double ms = timer.end(); if (ms >= 0.0) renderprof::c().gpuTransFull.add(ms); }
    m_visible.clear();     // (meshes may be thrown away before the next frame)
}

float WorldRenderer::areaReadyProgress(const World& world, const glm::vec3& pos, int radius) const {
    const int pcx = floorDiv(static_cast<int>(std::floor(pos.x)), CHUNK_WIDTH);
    const int pcz = floorDiv(static_cast<int>(std::floor(pos.z)), CHUNK_WIDTH);

    int total = 0, done = 0;
    for (int dx = -radius; dx <= radius; ++dx) {
        for (int dz = -radius; dz <= radius; ++dz) {
            ++total;
            const ChunkCoord c{pcx + dx, pcz + dz};
            if (!world.chunkData(c)) continue;                    // not generated yet
            if (m_needsMesh.count(c) || m_needsUpload.count(c) || m_inFlight.count(c)) continue;
            const auto it = m_meshes.find(c);
            if (it == m_meshes.end() || !it->second->everUploaded) continue;
            ++done;
        }
    }
    return total > 0 ? static_cast<float>(done) / static_cast<float>(total) : 1.0f;
}

void WorldRenderer::collectModelBlocks(const glm::vec3& pos, float radius, std::vector<glm::ivec4>& out, const glm::mat4* viewProj, float margin) const {
    out.clear();
    const float r2 = radius * radius;
    // the six frustum planes (Gribb / Hartmann), normalised so a plane's value is a distance in blocks
    glm::vec4 pl[6];
    if (viewProj) {
        const glm::mat4& m = *viewProj;
        auto row = [&](int i) { return glm::vec4(m[0][i], m[1][i], m[2][i], m[3][i]); };
        pl[0] = row(3) + row(0); pl[1] = row(3) - row(0); pl[2] = row(3) + row(1);
        pl[3] = row(3) - row(1); pl[4] = row(3) + row(2); pl[5] = row(3) - row(2);
        for (auto& p : pl) { const float l = glm::length(glm::vec3(p)); if (l > 0.0f) p /= l; }
    }
    auto visible = [&](const glm::vec3& c, float rad) {
        for (const auto& p : pl) if (p.x * c.x + p.y * c.y + p.z * c.z + p.w < -rad) return false;
        return true;
    };
    for (const auto& entry : m_meshes) {
        const ChunkMesh* mesh = entry.second.get();
        if (mesh->modelBlocks.empty()) continue;
        const glm::vec3 o = originOf(entry.first);
        const glm::vec3 nearest = glm::clamp(pos, o, o + glm::vec3(CHUNK_WIDTH, CHUNK_HEIGHT, CHUNK_WIDTH));
        if (glm::dot(nearest - pos, nearest - pos) > r2) continue;
        if (viewProj) {   // (the whole chunk is out of view: none of its models are seen)
            const glm::vec3 half(CHUNK_WIDTH * 0.5f, CHUNK_HEIGHT * 0.5f, CHUNK_WIDTH * 0.5f);
            if (!visible(o + half, glm::length(half) + margin)) continue;
        }
        for (const glm::ivec4& m : mesh->modelBlocks) {
            const glm::ivec3 c(static_cast<int>(o.x) + m.x, m.y, static_cast<int>(o.z) + m.z);
            const glm::vec3 d = glm::vec3(c) + glm::vec3(0.5f) - pos;
            if (glm::dot(d, d) > r2) continue;
            if (viewProj && glm::dot(d, d) > margin * margin && !visible(glm::vec3(c) + glm::vec3(0.5f), margin)) continue;
            out.push_back(glm::ivec4(c, m.w));
        }
    }
    for (const auto& entry : m_bandMeshes) {   // (blocks with models above 255 and below 0)
        const ChunkMesh* mesh = entry.second.get();
        if (mesh->modelBlocks.empty()) continue;
        const int ox = std::get<0>(entry.first) * CHUNK_WIDTH, oy = std::get<2>(entry.first) * CHUNK_HEIGHT, oz = std::get<1>(entry.first) * CHUNK_WIDTH;
        for (const glm::ivec4& m : mesh->modelBlocks) {
            const glm::ivec3 c(ox + m.x, oy + m.y, oz + m.z);
            const glm::vec3 d = glm::vec3(c) + glm::vec3(0.5f) - pos;
            if (glm::dot(d, d) > r2) continue;
            if (viewProj && glm::dot(d, d) > margin * margin && !visible(glm::vec3(c) + glm::vec3(0.5f), margin)) continue;
            out.push_back(glm::ivec4(c, m.w));
        }
    }
}

void WorldRenderer::collectMirrors(const glm::vec3& pos, float radius, std::vector<glm::ivec4>& out) const {
    out.clear();
    const float r2 = radius * radius;
    for (const auto& entry : m_meshes) {
        const ChunkMesh* mesh = entry.second.get();
        if (mesh->mirrors.empty()) continue;
        const glm::vec3 o = originOf(entry.first);
        // (the chunk's nearest point to pos is too far: none of its mirrors are near)
        const glm::vec3 nearest = glm::clamp(pos, o, o + glm::vec3(CHUNK_WIDTH, CHUNK_HEIGHT, CHUNK_WIDTH));
        if (glm::dot(nearest - pos, nearest - pos) > r2) continue;
        for (const glm::ivec4& m : mesh->mirrors) {
            const glm::ivec3 c(static_cast<int>(o.x) + m.x, m.y, static_cast<int>(o.z) + m.z);
            const glm::vec3 d = glm::vec3(c) + glm::vec3(0.5f) - pos;
            if (glm::dot(d, d) <= r2) out.push_back(glm::ivec4(c, m.w));
        }
    }
    for (const auto& entry : m_bandMeshes) {
        const int ox = std::get<0>(entry.first) * CHUNK_WIDTH, oy = std::get<2>(entry.first) * CHUNK_HEIGHT, oz = std::get<1>(entry.first) * CHUNK_WIDTH;
        for (const glm::ivec4& m : entry.second->mirrors) {
            const glm::ivec3 c(ox + m.x, oy + m.y, oz + m.z);
            const glm::vec3 d = glm::vec3(c) + glm::vec3(0.5f) - pos;
            if (glm::dot(d, d) <= r2) out.push_back(glm::ivec4(c, m.w));
        }
    }
}
