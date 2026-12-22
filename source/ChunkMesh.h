// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Client-side drawable mesh for one chunk, built from its ChunkData.
// Holds no block data itself - the world (ChunkData) is the single source of truth.

#include "rhi/Rhi.h"
#include <vector>
#include <glm/glm.hpp>
#include "Types.h"

class ChunkData;

// Batched chunk drawing (ChunkMesh.cpp). The opaque geometry of the world's chunks lives in a few big
// shared vertex buffers ("arenas"); a frame draws each arena with ONE glMultiDrawArrays instead of one
// VAO bind + uniform change + draw per chunk. What differs per chunk (its position and fade-in) is not
// a uniform any more: it is a row in a small data texture, found by the chunk's "slot", which every vertex
// of the chunk carries (attribute 9). BS_NO_BATCH=1 switches it off (the old per-chunk drawing).
namespace chunkarena {
    constexpr int kMaxSlots = 4096;            // chunks that can be batched at once (more fall back to per-chunk drawing)
    extern bool enabled;
    int  acquireSlot();                        // -1 = none free
    void releaseSlot(int slot);
    // Fills this frame's per-chunk data (call before drawing); ox,oy,oz = the chunk's origin, fade 0..1
    void setSlot(int slot, float ox, float oy, float oz, float fade);
    // Per arena: the ranges to draw. Reset with beginFrame().
    void beginFrame();
    void add(int arena, int first, int count);
    // Uploads the data texture and draws every arena's ranges. `unit` = texture unit the data texture uses.
    // Returns the number of multi-draw calls made.
    int  drawAll(int unit, int& rangesDrawn);
    size_t arenaCount();
    size_t arenaBytes();                       // GPU memory held by the arenas
}

class ChunkMesh {
public:
    ChunkMesh() = default;
    ~ChunkMesh();
    ChunkMesh(const ChunkMesh&) = delete;
    ChunkMesh& operator=(const ChunkMesh&) = delete;

    // Builds vertex lists on the CPU (needs the chunk's neighbours linked for border faces).
    // onWorker: called from a MeshWorker thread (MeshWorker.h) - touches no OpenGL and no shared mutable state.
    // lod 0 = full detail. lod 1 = "distant detail" (Settings > Video > Distant Detail), for chunks far from the player:
    // flat lighting and no corner shading (so far more faces merge into big quads), one biome colour per face, and no
    // small plants. lod 2 (used while the player is outdoors) also leaves out solid faces that only face dark, roofed-over air
    // (caves, insides of buildings), which is most of a far chunk's vertices. The blocks' shapes are the same, so a far
    // chunk lines up with its nearer neighbours.
    void generateMeshData(const ChunkData& data, bool onWorker = false, int lod = 0);
    int lodLevel = 0;                  // the detail this mesh was last asked to be built with (WorldRenderer)
    // Takes the vertex lists another mesh built (on a worker) and marks this one ready for uploadMesh()
    void takeMeshData(ChunkMesh& from);
    // Sends the last built vertex lists to the GPU. Needs the GL context.
    void uploadMesh();

    // Smooth lighting and ambient occlusion (soft shadows in corners). Changing these needs
    // every chunk rebuilt (World::markAllDirty).
    static bool smoothLighting;
    static bool ambientOcclusion;
    // Greedy meshing: neighbouring full-cube faces of the same look (picture, tint, light, shade) are drawn as one big quad
    // with the picture repeated. Fewer vertices, same picture. Needs no rebuild switch: it only changes how new meshes are made.
    static bool greedyMeshing;

    void drawOpaque() const;
    void drawTransparent() const;
    // See-through liquids (water...), kept apart so they're drawn before other see-through
    // blocks: ice on a lake, glass in a tank, are then never covered by the water under them
    void drawLiquid() const;
    // A chunk with BOTH water and other see-through blocks (ice on a lake, glass in a pool): their
    // faces together, sorted far to near from the eye (eye in this chunk's own coordinates), so
    // water in front of ice and ice in front of water both blend the right way round. Re-sorted
    // only when the eye has moved; returns true if it had to re-sort (the caller budgets that).
    bool hasBlend() const { return blendCount > 0; }
    bool drawBlendSorted(const glm::vec3& eyeLocal, bool allowSort);
    // See-through blocks that tint the view (stained glass, tintView): their faces again, for
    // the colour-filter pass (WorldRenderer multiplies what's behind them by their colour)
    void drawTint() const;

    // One whole block on its own, as a cube from (0,0,0) to (1,1,1) in this mesh's vertex
    // format, textured like the same block in the world, with an even light (0..1: sky, then
    // red, green, blue block light). For blocks drawn outside chunks, e.g. falling sand.
    static void buildSingleBlock(BlockId id, const float light[4], std::vector<Vertex>& out);

    // Puts vertices in a VAO/VBO with this mesh's attribute layout (made the first time)
    static void uploadVertices(rhi::VertexBuffer& buffer, const std::vector<Vertex>& verts);

    rhi::VertexBuffer opaque;
    int opaqueVertexCount = 0;
    // Batched drawing: the slot this chunk has in the data texture (-1 = not batched: drawn on its own),
    // and where its opaque vertices are in the shared arena (arenaId -1 = in opaqueVAO instead).
    // Set by WorldRenderer for the world's chunks only; falling blocks and other meshes draw as before.
    int batchSlot = -1;
    int arenaId = -1, arenaFirst = 0, arenaCount = 0;
    rhi::VertexBuffer transparent;
    int transparentVertexCount = 0;
    rhi::VertexBuffer liquid;
    int liquidVertexCount = 0;
    rhi::VertexBuffer blend;
    int blendCount = 0;
    rhi::VertexBuffer tint;
    int tintVertexCount = 0;

    // Mirrors in this chunk (MirrorShape.h): x, y, z inside the chunk, and the block's metadata.
    // Updated with the mesh (when it reaches the GPU).
    std::vector<glm::ivec4> mirrors;
    // Blocks drawn from a model file/JSON (register_block `model`): x, y, z inside the chunk, and metadata.
    // The chunk mesh leaves them out; the world renderer draws their models.
    std::vector<glm::ivec4> modelBlocks;

    bool meshReadyForUpload = false;   // built on the CPU, not yet on the GPU
    bool everUploaded = false;         // has reached the GPU at least once

private:
    std::vector<Vertex> cpuOpaqueVertices;
    std::vector<Vertex> cpuTransparentVertices;
    std::vector<Vertex> cpuLiquidVertices;
    std::vector<Vertex> cpuTintVertices;
    std::vector<Vertex> blendCpu;        // water + see-through faces of a mixed chunk (kept for re-sorting)
    glm::vec3 blendEye{1e9f};            // where the eye was at the last sort
    std::vector<glm::ivec4> cpuMirrors;
    std::vector<glm::ivec4> cpuModelBlocks;
};
