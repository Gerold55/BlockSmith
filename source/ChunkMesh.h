#pragma once
// Client-side drawable mesh for one chunk, built from its ChunkData.
// Holds no block data itself - the world (ChunkData) is the single source of truth.

#include <glad/glad.h>
#include <vector>
#include <glm/glm.hpp>
#include "Types.h"

class ChunkData;

class ChunkMesh {
public:
    ChunkMesh() = default;
    ~ChunkMesh();
    ChunkMesh(const ChunkMesh&) = delete;
    ChunkMesh& operator=(const ChunkMesh&) = delete;

    // Builds vertex lists on the CPU (needs the chunk's neighbours linked for border faces).
    void generateMeshData(const ChunkData& data);
    // Sends the last built vertex lists to the GPU. Needs the GL context.
    void uploadMesh();

    // Smooth lighting and ambient occlusion (soft shadows in corners). Changing these needs
    // every chunk rebuilt (World::markAllDirty).
    static bool smoothLighting;
    static bool ambientOcclusion;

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
    static void uploadVertices(GLuint& vao, GLuint& vbo, const std::vector<Vertex>& verts);

    GLuint opaqueVAO = 0, opaqueVBO = 0;
    GLsizei opaqueVertexCount = 0;
    GLuint transparentVAO = 0, transparentVBO = 0;
    GLsizei transparentVertexCount = 0;
    GLuint liquidVAO = 0, liquidVBO = 0;
    GLsizei liquidVertexCount = 0;
    GLuint blendVAO = 0, blendVBO = 0;
    GLsizei blendCount = 0;
    GLuint tintVAO = 0, tintVBO = 0;
    GLsizei tintVertexCount = 0;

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
