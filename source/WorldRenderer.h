// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Client-side drawing of a World: keeps one ChunkMesh per loaded chunk, rebuilds meshes
// when the world reports a chunk changed, uploads them, fades new chunks in and draws
// what's inside the view. The World itself knows nothing about this.

#include "rhi/Rhi.h"
#include <glad/glad.h>
#include <glm/glm.hpp>
#include <chrono>
#include <map>
#include <memory>
#include <set>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include "World.h"

class ChunkMesh;

class MeshWorker;
class WorldRenderer {
public:
    using ChunkCoord = World::ChunkCoord;

    WorldRenderer();
    ~WorldRenderer();

    // Call once per frame after world.update(): picks up changes, rebuilds and uploads meshes.
    void update(World& world, const glm::vec3& playerPos);

    // Draws all visible chunk meshes (opaque then transparent).
    void render(const rhi::ProgramView& shaderProgram, const glm::mat4& viewProj, const glm::vec3& eye);
    // The same in two halves, so everything else in the world (mobs, items, players,
    // particles...) can be drawn between them: solid blocks and plants first, then - after
    // everything else - water, glass and other see-through blocks, so what's under the water
    // is seen through it instead of drawn over it. renderTransparent uses the chunks
    // renderOpaque found visible this frame.
    void renderOpaque(const rhi::ProgramView& shaderProgram, const glm::mat4& viewProj, const glm::vec3& eye);
    void renderTransparent(const rhi::ProgramView& shaderProgram);

    // Fraction (0..1) of chunks within `radius` of pos that are loaded, meshed and on the GPU.
    float areaReadyProgress(const World& world, const glm::vec3& pos, int radius) const;

    // Time per frame spent building meshes / uploading them, in milliseconds.
    // Chunks meshed (their blocks changed, or they loaded) since the last call (VoxelVolume)
    std::vector<ChunkCoord> takeMeshedChunks() { std::vector<ChunkCoord> out; out.swap(m_meshed); return out; }
    void setMeshBudgetMs(float ms) { m_meshBudgetMs = ms; }
    void setUploadBudgetMs(float ms) { m_uploadBudgetMs = ms; }

    // Throws away every mesh (e.g. after textures change size or when leaving a world).
    // forceRebuild = true: on the next update, every chunk still loaded is meshed again (the
    // world won't report them as changed by itself). Plain clear() keeps working as before.
    void clear(bool forceRebuild = false);

    // Mirrors (MirrorShape.h) in the meshes within `radius` blocks of pos: x, y, z in the world
    // and the block's metadata
    // Model blocks (register_block `model`) in chunks within `radius` of pos: world x, y, z and metadata
    // Model blocks (vines, pylons, crystals, ...) within `radius` of `pos`. With `viewProj`, only those the camera can see (a sphere of
    // `margin` blocks round each cell against the view frustum): each one costs a draw call, so the ones behind you are not drawn.
    void collectModelBlocks(const glm::vec3& pos, float radius, std::vector<glm::ivec4>& out, const glm::mat4* viewProj = nullptr, float margin = 4.0f) const;
    void collectMirrors(const glm::vec3& pos, float radius, std::vector<glm::ivec4>& out) const;

    size_t meshCount() const { return m_meshes.size(); }
    // Infinite height: meshes for the bands above y=255 / below y=0 (api/BandView.h)
    size_t bandMeshCount() const { return m_bandMeshes.size(); }

private:
    std::vector<ChunkCoord> m_meshed;
    using Clock = std::chrono::steady_clock;

    struct Visible {
        ChunkMesh* mesh;
        glm::vec3 origin;
        float dist2;
        float fade;
    };

    // Distant Detail (Settings > Video): 1 (2 outdoors) for a chunk far enough from the player to be meshed with fewer vertices, else 0.
    // Chunks switch at g_PerfLodStart chunks away (8; PerfGovernor.h lowers it when frames run long) with a one chunk gap, so one
    // standing on the line is not re-meshed back and forth.
    int lodFor(const ChunkCoord& c, const ChunkCoord& player, int renderDistance, int currentLod) const;
    void retargetLod(const World& world, const glm::vec3& playerPos);
    ChunkCoord m_lodPlayer{1 << 30, 1 << 30};      // the chunk the player was in at the last retarget
    int m_lodRD = -1; bool m_lodOn = true;         // ... and the settings it used
    int m_lodStart = 8;
    bool m_outdoors = true;                        // the player has sky overhead (far chunks then also drop their cave faces: lod 2)
    void rebuildMeshes(const World& world, const glm::vec3& playerPos);
    void rebuildMeshesAsync(const World& world, const glm::vec3& playerPos);
    void uploadMeshes();
    float chunkFade(const ChunkCoord& c) const;
    void drawList(const rhi::ProgramView& shaderProgram, std::vector<Visible>& list) const;
    void collectVisible(const glm::mat4& viewProj, const glm::vec3& eye, std::vector<Visible>& list);
    void drawOpaque(const rhi::ProgramView& shaderProgram, std::vector<Visible>& list) const;
    void drawTransparent(const rhi::ProgramView& shaderProgram, const std::vector<Visible>& list) const;
    // Stained glass seen through: what's already drawn behind it is multiplied by its colour
    void drawTint(const rhi::ProgramView& shaderProgram, const std::vector<Visible>& list) const;
    glm::vec3 m_eye{0.0f};              // the eye of this frame (sorting see-through faces)
    std::vector<Visible> m_visible;     // this frame's chunks (renderOpaque -> renderTransparent)

    std::unordered_map<ChunkCoord, std::unique_ptr<ChunkMesh>, PairHash> m_meshes;
    // One mesh per (column x, column z, band) for blocks outside y 0..255, built by the same workers as the columns
    // (a world with its floor below 0 has one under every column).
    std::map<std::tuple<int, int, int>, std::unique_ptr<ChunkMesh>> m_bandMeshes;
    std::set<ChunkCoord> m_bandDirty;                         // columns whose bands must be meshed again
    void dropBandMeshes(const ChunkCoord& c);
    void rebuildBands(const World& world, const glm::vec3& playerPos);
    std::set<std::tuple<int, int, int>> m_bandInFlight, m_bandUpload;
    std::unordered_set<ChunkCoord, PairHash> m_needsMesh;     // waiting to be (re)built
    std::unordered_set<ChunkCoord, PairHash> m_needsUpload;   // built, waiting for the GPU
    std::unordered_set<ChunkCoord, PairHash> m_inFlight;      // on a mesh worker right now (MeshWorker.h)
    std::unique_ptr<MeshWorker> m_worker;                     // null: mesh on the main thread (BS_MESH_THREADS=0)
    bool m_workerInit = false;
    float m_snapshotBudgetMs = 1.5f;                          // main-thread time per frame spent copying chunks for the workers
    std::unordered_map<ChunkCoord, Clock::time_point, PairHash> m_firstUpload;

    unsigned m_seenResetCount = 0;
    bool m_forceRebuild = false;   // set by clear(true): re-mesh every loaded chunk on the next update
    bool m_probeQuarter = false, m_probeQuarterAtSample = false;   // RenderProfile.h fill probe
    float m_meshBudgetMs = 4.0f;
    float m_uploadBudgetMs = 3.0f;
    double m_uploadDebtMs = 0.0;          // time a long upload still owes (see uploadMeshes)
};
