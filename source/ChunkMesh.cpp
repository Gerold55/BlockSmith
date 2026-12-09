#if defined(_WIN32) && !defined(NOMINMAX)
#define NOMINMAX   // (windows.h's min/max macros would break std::max and glm::max below)
#endif
#include "BlockShape.h"
#include "TextureAnim.h"
#include "ChunkMesh.h"
#include "ChunkData.h"
#include "Block.h"
#include "Types.h"
#include "Fluids.h"
#include "Light.h"
#include "DoorShape.h"
#include "SignShape.h"
#include "MirrorShape.h"
#include "GraphicsOptions.h"
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>

namespace {

constexpr float kPlantInset = 0.15f;

// Water surface height for source water and waterlogged plants: 8/9 of a block, and each
// flow level 1/9 lower, the same heights as Minecraft.
constexpr float kWaterSurfaceY = 8.0f / 9.0f;

// Face order matches the neighbor slots: 0=+X, 1=-X, 2=+Y, 3=-Y, 4=+Z, 5=-Z.
constexpr float kFaceShading[6] = { 0.8f, 0.8f, 1.0f, 0.5f, 0.7f, 0.7f };
constexpr int   kFaceOffset[6][3] = {
    { 1,  0,  0}, {-1,  0,  0},
    { 0,  1,  0}, { 0, -1,  0},
    { 0,  0,  1}, { 0,  0, -1}
};

struct FaceStyle {
    float r, g, b;
    float baseLayer;
    float overlayLayer;
    float tintBase;
    float tintOverlay;
    float shade;
};

inline float tintFlag(bool on) { return on ? 1.0f : 0.0f; }

inline Vertex makeVertex(float x, float y, float z, float u, float v, const FaceStyle& s) {
    Vertex out{x, y, z, s.r, s.g, s.b, u, v,
               s.baseLayer, s.overlayLayer, s.tintBase, s.tintOverlay, s.shade};
    return out;
}

inline void setLight(Vertex& v, float s, float r, float g, float b) {
    v.lightSky = s; v.lightR = r; v.lightG = g; v.lightB = b;
}

// How dark a corner is with 0..3 solid blocks around it (Minecraft-style ambient occlusion)
constexpr float kAoLevels[4] = { 0.50f, 0.68f, 0.84f, 1.0f };

// Two triangles: (0,1,2) and (0,2,3).
inline void pushQuad(std::vector<Vertex>& buf, const Vertex (&q)[4]) {
    buf.push_back(q[0]); buf.push_back(q[1]); buf.push_back(q[2]);
    buf.push_back(q[0]); buf.push_back(q[2]); buf.push_back(q[3]);
}

// Same quad, wound both ways, so plants are visible from either side.
inline void pushDoubleSided(std::vector<Vertex>& buf, const Vertex (&q)[4]) {
    pushQuad(buf, q);
    buf.push_back(q[0]); buf.push_back(q[2]); buf.push_back(q[1]);
    buf.push_back(q[0]); buf.push_back(q[3]); buf.push_back(q[2]);
}

// Corner positions for a cube face. Corners go in the same order as the UVs
// (0,1), (1,1), (1,0), (0,0).
void faceCorners(int f, float x, float y, float z, float topY, float out[4][3]) {
    auto set = [&](int i, float px, float py, float pz) {
        out[i][0] = px; out[i][1] = py; out[i][2] = pz;
    };
    switch (f) {
    case 0: // +X
        set(0, x + 1, y,    z + 1);
        set(1, x + 1, y,    z);
        set(2, x + 1, topY, z);
        set(3, x + 1, topY, z + 1);
        break;
    case 1: // -X
        set(0, x, y,    z);
        set(1, x, y,    z + 1);
        set(2, x, topY, z + 1);
        set(3, x, topY, z);
        break;
    case 2: // +Y (top)
        set(0, x,     topY, z + 1);
        set(1, x + 1, topY, z + 1);
        set(2, x + 1, topY, z);
        set(3, x,     topY, z);
        break;
    case 3: // -Y (bottom)
        set(0, x,     y, z);
        set(1, x + 1, y, z);
        set(2, x + 1, y, z + 1);
        set(3, x,     y, z + 1);
        break;
    case 4: // +Z
        set(0, x,     y,    z + 1);
        set(1, x + 1, y,    z + 1);
        set(2, x + 1, topY, z + 1);
        set(3, x,     topY, z + 1);
        break;
    default: // -Z
        set(0, x + 1, y,    z);
        set(1, x,     y,    z);
        set(2, x,     topY, z);
        set(3, x + 1, topY, z);
        break;
    }
}

void setupVertexAttributes() {
    const GLsizei stride = sizeof(Vertex);
    glVertexAttribPointer(0, 3, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, posX));          glEnableVertexAttribArray(0);
    glVertexAttribPointer(1, 3, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, tintR));         glEnableVertexAttribArray(1);
    glVertexAttribPointer(2, 2, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, texCoordX));     glEnableVertexAttribArray(2);
    glVertexAttribPointer(3, 1, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, baseLayer));     glEnableVertexAttribArray(3);
    glVertexAttribPointer(4, 1, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, overlayLayer));  glEnableVertexAttribArray(4);
    glVertexAttribPointer(5, 1, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, tintBase));      glEnableVertexAttribArray(5);
    glVertexAttribPointer(6, 1, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, tintOverlay));   glEnableVertexAttribArray(6);
    glVertexAttribPointer(7, 1, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, faceShading));   glEnableVertexAttribArray(7);
    glVertexAttribPointer(8, 4, GL_FLOAT, GL_FALSE, stride, (void*)offsetof(Vertex, lightSky));      glEnableVertexAttribArray(8);
}

void uploadBuffer(GLuint& vao, GLuint& vbo, const std::vector<Vertex>& verts) {
    if (vao == 0) {
        glGenVertexArrays(1, &vao);
        glGenBuffers(1, &vbo);
    }
    glBindVertexArray(vao);
    glBindBuffer(GL_ARRAY_BUFFER, vbo);
    glBufferData(GL_ARRAY_BUFFER,
                 verts.size() * sizeof(Vertex),
                 verts.empty() ? nullptr : verts.data(),
                 GL_STATIC_DRAW);
    setupVertexAttributes();
}

// The fluid a block belongs to (water, lava, modded fluids), or nullptr. See Fluids.h.
inline const FluidDef* fluidOf(BlockId id) {

    return FluidRegistry::get().forBlock(id);
}

inline bool isPlantLike(const BlockProperty& p) {
    return p.pattern == "plantlike";
}

inline bool isCutout(const BlockProperty& p) {
    return p.isCutout;
}

inline bool canWaterlog(const BlockProperty& p) {
    // Doors use their metadata for facing/open, not for "waterlogged"
    // (doors, tanks and mirrors use their metadata for other things: facing, how full; a mirror
    // facing east or west has bit 0 set, which isn't water)
    return (isPlantLike(p) || p.isTransparent) && !fluidOf(p.id) && p.pattern != "door" && p.pattern != "tank"
        && p.pattern != "mirror"
        && !shape::isPartial(p);   // (slabs and stairs use bit 7: BlockShape.h)
}
// Does the block hold water: a waterlogged plant (bit 0) or slab / stairs (bit 7)?
inline bool holdsWater(const BlockProperty& p, uint8_t meta) {
    return (canWaterlog(p) && (meta & 1) != 0) || shape::isWaterlogged(p, meta);
}

// Fluids never hide what's next to them (even opaque ones like lava: their surface is
// lower than a full block, so the faces behind must still be drawn)
inline bool isOpaqueSolid(const BlockProperty& p) {
    // (slabs and stairs don't fill their cell: what's next to them still shows)
    return !p.isTransparent && !isPlantLike(p) && !isCutout(p) && !fluidOf(p.id) && !shape::isPartial(p) && p.pattern != "chisel";
}

// A cell of `fluid` (local coords, may be in a neighbouring chunk): is it that fluid, and
// how high is its surface (0..1)? Waterlogged plants count as water sources.
bool fluidSurfaceAt(const ChunkData& data, const BlockRegistry& registry, const FluidDef& fluid,
                    int x, int y, int z, float& height, bool& source) {
    const BlockId id = data.getBlock(x, y, z);

    if (id == 0) return false;
    const uint8_t meta = data.getMetadata(x, y, z);
    if (const FluidDef* f = fluidOf(id)) {
        if (f->name != fluid.name) return false;
        const FluidCell c = FluidRegistry::get().cell(id, meta);
        height = FluidRegistry::surfaceHeight(c);
        source = c.source || c.falling;   // falling weighs like a source in the corner average
        return true;
    }
    if (fluid.name == "water" && holdsWater(registry.getBlock(id), meta)) {
        height = kWaterSurfaceY;
        source = true;
        return true;
    }
    return false;
}

// Height (0..1 above the block) of one top corner of a fluid block. Corner (cx, cz) is
// shared by the 4 cells around it; their surfaces are averaged, sources weighted 10x and
// open space pulling the corner down, as in Minecraft. Same fluid above any: full height.
float fluidCornerHeight(const ChunkData& data, const BlockRegistry& registry, const FluidDef& fluid,
                        int x, int y, int z, int cx, int cz) {
    float sum = 0.0f, weight = 0.0f;
    for (int dx = cx - 1; dx <= cx; ++dx) {
        for (int dz = cz - 1; dz <= cz; ++dz) {
            // A chunk that isn't loaded yet tells us nothing (it would read as air and make
            // the surface dip); the corner is redrawn when it loads
            if (!data.hasColumn(x + dx, z + dz)) continue;
            float h = 0.0f, hAbove = 0.0f;
            bool src = false, srcAbove = false;
            if (fluidSurfaceAt(data, registry, fluid, x + dx, y + 1, z + dz, hAbove, srcAbove)) return 1.0f;
            if (fluidSurfaceAt(data, registry, fluid, x + dx, y, z + dz, h, src)) {
                const float w = src ? 10.0f : 1.0f;
                sum += h * w;
                weight += w;
            } else if (data.getBlock(x + dx, y, z + dz) == 0) {
                weight += 1.0f;   // open air beside it: the surface slopes down (shores, edges)
            }
            // Anything else (solid ground, a plant or other block standing in the water,
            // another fluid) doesn't pull the surface down
        }
    }
    return weight > 0.0f ? sum / weight : kWaterSurfaceY;
}

// Face culling rules preventing clipping artifacts between water and waterlogged foliage
bool isFaceHidden(const BlockProperty& self, BlockId selfId, const FluidDef* renderingFluid,

                  const BlockProperty& nb, BlockId nbId, bool nbWaterlogged) {

    if (isPlantLike(nb) && !nbWaterlogged) return false; // dry plants do not occlude

    if (renderingFluid) {
        // Hidden against the same fluid (one surface) and solid blocks; a different fluid
        // (water next to lava) shows its face
        const FluidDef* nf = fluidOf(nbId);
        return (nf && nf->name == renderingFluid->name)
            || (nbWaterlogged && renderingFluid->name == "water")
            || isOpaqueSolid(nb);
    }
    if (isCutout(self)) {
        // Fast leaves (Settings > Video): the face between two leaf blocks is never seen from outside
        if (g_FastLeaves && self.isLeaves && nb.isLeaves) return true;
        return isOpaqueSolid(nb);
    }
    if (self.isTransparent) {
        return isOpaqueSolid(nb) || nbId == selfId;
    }
    return isOpaqueSolid(nb);
}

} // namespace

void ChunkMesh::buildSingleBlock(BlockId id, const float light[4], std::vector<Vertex>& out) {

    out.clear();
    if (id == 0) return;
    const auto& prop = BlockRegistry::getInstance().getBlock(id);
    if (!prop.modelPath.empty()) return;
    // Its shape: slabs as a bottom slab, stairs as a flight going up to the east (BlockShape.h)
    shape::Box bs[shape::kMaxBoxes];
    auto none = [](int, int, int, BlockId&, uint8_t&) { return false; };

    const int nb = shape::isPartial(prop) ? shape::boxes(prop, shape::isStairs(prop) ? 1 : 0, none, bs) : 1;
    if (!shape::isPartial(prop)) bs[0] = { glm::vec3(0.0f), glm::vec3(1.0f) };
    for (int bi = 0; bi < nb; ++bi)
    for (int f = 0; f < 6; ++f) {
        // A face with no texture of its own uses another's, as chunks do
        int texFace = f;
        if (prop.faces[texFace].baseLayer < 0) {
            for (int g : { 2, 4, 0, 1, 5, 3 }) if (prop.faces[g].baseLayer >= 0) { texFace = g; break; }
        }
        const auto& faceProp = prop.faces[texFace];
        const FaceStyle style{
            prop.defaultTint.r, prop.defaultTint.g, prop.defaultTint.b,
            static_cast<float>(faceProp.baseLayer),
            faceProp.overlayLayer >= 0 ? static_cast<float>(faceProp.overlayLayer) : -1.0f,
            tintFlag(faceProp.tintBase),
            tintFlag(faceProp.tintOverlay),
            kFaceShading[f]
        };
        float fv[4][3];
        faceCorners(f, 0.0f, 0.0f, 0.0f, 1.0f, fv);
        Vertex q[4];
        for (int i = 0; i < 4; ++i) {
            // the unit face's corner, moved onto this box; the picture lined up as in the world
            const glm::vec3 p = bs[bi].mn + glm::vec3(fv[i][0], fv[i][1], fv[i][2]) * (bs[bi].mx - bs[bi].mn);
            const glm::vec2 uv = shape::faceUV(f, p);
            q[i] = makeVertex(p.x, p.y, p.z, uv.x, uv.y, style);
        }
        for (Vertex& v : q) setLight(v, light[0], light[1], light[2], light[3]);
        pushQuad(out, q);
    }
}

void ChunkMesh::uploadVertices(GLuint& vao, GLuint& vbo, const std::vector<Vertex>& verts) {
    uploadBuffer(vao, vbo, verts);
}

bool ChunkMesh::smoothLighting = true;
bool ChunkMesh::ambientOcclusion = true;

ChunkMesh::~ChunkMesh() {
    if (opaqueVAO != 0)      glDeleteVertexArrays(1, &opaqueVAO);
    if (opaqueVBO != 0)      glDeleteBuffers(1, &opaqueVBO);
    if (transparentVAO != 0) glDeleteVertexArrays(1, &transparentVAO);
    if (transparentVBO != 0) glDeleteBuffers(1, &transparentVBO);
    if (liquidVAO != 0)      glDeleteVertexArrays(1, &liquidVAO);
    if (liquidVBO != 0)      glDeleteBuffers(1, &liquidVBO);
    if (blendVAO != 0)       glDeleteVertexArrays(1, &blendVAO);
    if (blendVBO != 0)       glDeleteBuffers(1, &blendVBO);
    if (tintVAO != 0)        glDeleteVertexArrays(1, &tintVAO);
    if (tintVBO != 0)        glDeleteBuffers(1, &tintVBO);
}

void ChunkMesh::generateMeshData(const ChunkData& data) {
    cpuOpaqueVertices.clear();
    cpuTransparentVertices.clear();
    cpuLiquidVertices.clear();
    cpuTintVertices.clear();
    cpuMirrors.clear();
    cpuModelBlocks.clear();

    auto& registry = BlockRegistry::getInstance();
    FluidRegistry::get().refresh();   // block ids by name: never stale
    const FluidDef* waterFluid = FluidRegistry::get().byName("water");

    // ---- Light (Light.h) ----
    auto opaqueAt = [&](int x, int y, int z) {
        const BlockId id = data.getBlock(x, y, z);

        return id != 0 && light::blockLight(id).opaque;
    };
    // Plants and other see-through shapes: the light of their own cell
    auto lightCell = [&](Vertex* verts, int count, int x, int y, int z) {
        const uint16_t l = data.getLight(x, y, z);
        const light::BlockLight& own = light::blockLight(data.getLocalBlock(x, y, z));
        for (int i = 0; i < count; ++i) {
            setLight(verts[i], light::sky(l) / 15.0f,
                     std::max(light::red(l), (int)own.emit[0]) / 15.0f,
                     std::max(light::green(l), (int)own.emit[1]) / 15.0f,
                     std::max(light::blue(l), (int)own.emit[2]) / 15.0f);
        }
    };
    // Cube faces: each corner averages the light of the (up to) 4 cells in front of the face
    // that touch it, and is darkened by solid blocks around it (ambient occlusion)
    auto lightFace = [&](Vertex (&q)[4], int f, int x, int y, int z) {
        const int axis = (f < 2) ? 0 : (f < 4) ? 1 : 2;
        const int t1 = (axis == 0) ? 1 : 0;
        const int t2 = (axis == 2) ? 1 : 2;
        int front[3] = { x + kFaceOffset[f][0], y + kFaceOffset[f][1], z + kFaceOffset[f][2] };
        const int self[3] = { x, y, z };
        const bool frontSolid = opaqueAt(front[0], front[1], front[2]);
        const light::BlockLight& own = light::blockLight(data.getLocalBlock(x, y, z));
        // Faces that touch a solid block (rare: only shown for see-through blocks) use their own cell
        const int* base = frontSolid ? self : front;
        for (Vertex& v : q) {
            const float pos[3] = { v.posX, v.posY, v.posZ };
            int d1 = (pos[t1] - self[t1] > 0.5f) ? 1 : -1;
            int d2 = (pos[t2] - self[t2] > 0.5f) ? 1 : -1;
            int c1[3] = { base[0], base[1], base[2] }; c1[t1] += d1;
            int c2[3] = { base[0], base[1], base[2] }; c2[t2] += d2;
            int cc[3] = { base[0], base[1], base[2] }; cc[t1] += d1; cc[t2] += d2;

            const bool s1 = opaqueAt(c1[0], c1[1], c1[2]);
            const bool s2 = opaqueAt(c2[0], c2[1], c2[2]);
            const bool sc = opaqueAt(cc[0], cc[1], cc[2]);

            float sum[4] = {0, 0, 0, 0};
            int n = 0;
            auto add = [&](const int* p) {
                const uint16_t l = data.getLight(p[0], p[1], p[2]);
                sum[0] += light::sky(l); sum[1] += light::red(l); sum[2] += light::green(l); sum[3] += light::blue(l);
                ++n;
            };
            add(base);
            if (smoothLighting && !frontSolid) {
                if (!s1) add(c1);
                if (!s2) add(c2);
                if (!sc && !(s1 && s2)) add(cc);
            }
            const float k = 1.0f / (15.0f * static_cast<float>(n));
            setLight(v, sum[0] * k,
                     std::max(sum[1] * k, own.emit[0] / 15.0f),
                     std::max(sum[2] * k, own.emit[1] / 15.0f),
                     std::max(sum[3] * k, own.emit[2] / 15.0f));
            if (ambientOcclusion && !frontSolid) {
                const int level = (s1 && s2) ? 0 : 3 - (int(s1) + int(s2) + int(sc));
                v.faceShading *= kAoLevels[level];
            }
        }
    };

    // Biome colours (ChunkData's column tints): a vertex takes the average colour of the up to
    // 4 columns around its corner, so colours blend smoothly from block to block
    auto applyBiomeTint = [&](Vertex* verts, int count, int channel) {
        if (channel < 0 || !data.hasTint(channel)) return;
        for (int i = 0; i < count; ++i) {
            const int cx = static_cast<int>(std::lround(verts[i].posX));
            const int cz = static_cast<int>(std::lround(verts[i].posZ));
            float r = 0, g = 0, b = 0;
            int n = 0;
            for (int dx = -1; dx <= 0; ++dx) {
                for (int dz = -1; dz <= 0; ++dz) {
                    const uint32_t t = data.getColumnTint(cx + dx, cz + dz, channel);
                    if (t == ChunkData::kNoTint) continue;
                    r += static_cast<float>((t >> 16) & 0xFF);
                    g += static_cast<float>((t >> 8) & 0xFF);
                    b += static_cast<float>(t & 0xFF);
                    ++n;
                }
            }
            if (n == 0) continue;
            const float k = 1.0f / (255.0f * static_cast<float>(n));
            verts[i].tintR = r * k;
            verts[i].tintG = g * k;
            verts[i].tintB = b * k;
        }
    };

    auto emitPlant = [&](int x, int y, int z, const BlockProperty& prop) {
        FaceStyle style{
            prop.defaultTint.r, prop.defaultTint.g, prop.defaultTint.b,
            static_cast<float>(prop.faces[0].baseLayer >= 0 ? prop.faces[0].baseLayer
                                                            : prop.faces[2].baseLayer),
            prop.faces[0].overlayLayer >= 0 ? static_cast<float>(prop.faces[0].overlayLayer) : -1.0f,
            tintFlag(prop.faces[0].tintBase),
            tintFlag(prop.faces[0].tintOverlay),
            1.0f
        };
        // A stalk (wave kind 4): how many stalk blocks stand under this one. The shader bends the whole stack as
        // one plant, so a block's bottom must start exactly where the block under it ends. The count travels in
        // the overlay tint, which plants without an overlay picture never read.
        {
            auto isStalk = [](const BlockProperty& q) {
                const int l = q.faces[0].baseLayer >= 0 ? q.faces[0].baseLayer : q.faces[2].baseLayer;
                const auto& w = layerWaves();
                return q.pattern == "plantlike" && l >= 0 && l < static_cast<int>(w.size()) && w[l] == 4;
            };
            if (style.overlayLayer < 0.0f && isStalk(prop)) {
                int depth = 0;
                const auto& reg = BlockRegistry::getInstance();
                while (depth < 8 && isStalk(reg.getBlock(data.getBlock(x, y - 1 - depth, z)))) ++depth;
                style.tintOverlay = static_cast<float>(depth);
            }
        }

        const float fx = static_cast<float>(x);
        const float fy = static_cast<float>(y);
        const float fz = static_cast<float>(z);
        if (prop.name == "lily_pad") {
            const float minX = fx + kPlantInset, maxX = fx + 1.0f - kPlantInset;
            const float minZ = fz + kPlantInset, maxZ = fz + 1.0f - kPlantInset;
            const float padY = fy + kWaterSurfaceY;
            Vertex pad[4] = {
                makeVertex(minX, padY, maxZ, 0.0f, 1.0f, style),
                makeVertex(maxX, padY, maxZ, 1.0f, 1.0f, style),
                makeVertex(maxX, padY, minZ, 1.0f, 0.0f, style),
                makeVertex(minX, padY, minZ, 0.0f, 0.0f, style),
            };
            applyBiomeTint(pad, 4, prop.biomeTint);
            lightCell(pad, 4, x, y, z);
            pushDoubleSided(cpuOpaqueVertices, pad);
            return;
        }
        const float minX = fx + kPlantInset, maxX = fx + 1.0f - kPlantInset;
        const float minZ = fz + kPlantInset, maxZ = fz + 1.0f - kPlantInset;
        const float minY = fy, maxY = fy + 1.0f;

        Vertex p1[4] = {
            makeVertex(minX, minY, minZ, 0.0f, 1.0f, style),
            makeVertex(maxX, minY, maxZ, 1.0f, 1.0f, style),
            makeVertex(maxX, maxY, maxZ, 1.0f, 0.0f, style),
            makeVertex(minX, maxY, minZ, 0.0f, 0.0f, style),
        };
        Vertex p2[4] = {
            makeVertex(minX, minY, maxZ, 0.0f, 1.0f, style),
            makeVertex(maxX, minY, minZ, 1.0f, 1.0f, style),
            makeVertex(maxX, maxY, minZ, 1.0f, 0.0f, style),
            makeVertex(minX, maxY, maxZ, 0.0f, 0.0f, style),
        };

        applyBiomeTint(p1, 4, prop.biomeTint);
        applyBiomeTint(p2, 4, prop.biomeTint);
        lightCell(p1, 4, x, y, z);
        lightCell(p2, 4, x, y, z);
        pushDoubleSided(cpuOpaqueVertices, p1);
        pushDoubleSided(cpuOpaqueVertices, p2);
    };

    // Doors: a thin panel along one side (DoorShape.h), every face drawn. The upper half uses
    // the block's top texture, the lower half its bottom texture; the thin edges show a strip
    // of the same picture. Across the panel the picture is measured from the hinge edge, so the
    // handle side of the picture is always the edge away from the hinges, like a real door: seen
    // from the back it's mirrored, and it stays right when the door swings open or is hinged on
    // the other side.
    auto emitDoor = [&](int x, int y, int z, const BlockProperty& prop) {
        const uint8_t meta = data.getLocalMetadata(x, y, z);
        const bool upper = (meta & door::kUpper) != 0;
        int layer = upper ? prop.faces[2].baseLayer : prop.faces[3].baseLayer;
        for (int f : { 3, 2, 4, 0, 1, 5 }) if (layer < 0) layer = prop.faces[f].baseLayer;
        if (layer < 0) return;
        glm::vec3 mn, mx;
        door::box(meta, mn, mx);

        // Where the hinges are (x, z inside the block): the placer's left or right edge of the
        // closed position, which stays put when the door opens
        const glm::ivec2 fd = door::facingDir(meta & door::kFacingMask);
        const glm::ivec2 left(fd.y, -fd.x);
        const glm::ivec2 hingeSide = (meta & door::kHingeRight) ? -left : left;
        const float hingeX = 0.5f - 0.5f * fd.x + 0.5f * hingeSide.x;
        const float hingeZ = 0.5f - 0.5f * fd.y + 0.5f * hingeSide.y;
        const bool alongX = (mx.x - mn.x) > (mx.z - mn.z);   // the panel's long side runs along x

        const FaceStyle style{ prop.defaultTint.r, prop.defaultTint.g, prop.defaultTint.b,
                               static_cast<float>(layer), -1.0f, 0.0f, 0.0f, 1.0f };
        for (int f = 0; f < 6; ++f) {
            float unit[4][3];
            faceCorners(f, 0.0f, 0.0f, 0.0f, 1.0f, unit);
            const bool bigFace = alongX ? (f == 4 || f == 5) : (f == 0 || f == 1);
            Vertex q[4];
            for (int i = 0; i < 4; ++i) {
                const float px = mn.x + unit[i][0] * (mx.x - mn.x);
                const float py = mn.y + unit[i][1] * (mx.y - mn.y);
                const float pz = mn.z + unit[i][2] * (mx.z - mn.z);
                float u, v;
                if (bigFace) {
                    u = alongX ? std::fabs(px - hingeX) : std::fabs(pz - hingeZ);   // 0 at the hinges
                    v = 1.0f - py;
                } else {
                    switch (f) {
                    case 0:  u = 1.0f - pz; v = 1.0f - py; break;   // +X edge
                    case 1:  u = pz;        v = 1.0f - py; break;   // -X edge
                    case 4:  u = px;        v = 1.0f - py; break;   // +Z edge
                    case 5:  u = 1.0f - px; v = 1.0f - py; break;   // -Z edge
                    case 2:  u = px;        v = pz;        break;   // top
                    default: u = px;        v = 1.0f - pz; break;   // bottom
                    }
                }
                FaceStyle st = style;
                st.shade = kFaceShading[f];
                q[i] = makeVertex(x + px, y + py, z + pz, u, v, st);
            }
            lightCell(q, 4, x, y, z);
            pushQuad(cpuOpaqueVertices, q);
        }
    };

    // A box (block coordinates inside the cell, 0..1), textured like a pixel-exact cut of the
    // block's pictures (as Minecraft draws non-cube blocks): each face shows the part of the
    // picture its position covers. `texProp` gives the pictures; `allTop` uses its top picture on
    // every face (liquids look like their surface all round). Faces on the cell's edge next to a
    // solid block are skipped; `doubleSided` also draws the inside (the far glass of a tank).
    auto emitBox = [&](int x, int y, int z, const glm::vec3& mn, const glm::vec3& mx, const BlockProperty& texProp,
                       bool allTop, bool doubleSided, std::vector<Vertex>& buf, bool tintView, bool skipTop, bool skipBottom,
                       int onlyFace = -1) {
        for (int f = 0; f < 6; ++f) {
            if (onlyFace >= 0 && f != onlyFace) continue;
            if ((f == 2 && skipTop) || (f == 3 && skipBottom)) continue;
            // on the cell's edge, against a solid block: hidden
            const bool onEdge = (f == 0 && mx.x >= 1.0f) || (f == 1 && mn.x <= 0.0f) || (f == 2 && mx.y >= 1.0f) ||
                                (f == 3 && mn.y <= 0.0f) || (f == 4 && mx.z >= 1.0f) || (f == 5 && mn.z <= 0.0f);
            if (onEdge) {
                const BlockId nid = data.getBlock(x + kFaceOffset[f][0], y + kFaceOffset[f][1], z + kFaceOffset[f][2]);

                if (nid != 0 && isOpaqueSolid(registry.getBlock(nid))) continue;
            }
            int texFace = allTop ? 2 : f;
            if (texProp.faces[texFace].baseLayer < 0) {
                for (int g : { 2, 4, 0, 1, 5, 3 }) if (texProp.faces[g].baseLayer >= 0) { texFace = g; break; }
            }
            if (!texProp.modelPath.empty()) continue;
            const auto& fp = texProp.faces[texFace];
            if (fp.baseLayer < 0) continue;
            const FaceStyle style{ texProp.defaultTint.r, texProp.defaultTint.g, texProp.defaultTint.b,
                                   static_cast<float>(fp.baseLayer),
                                   fp.overlayLayer >= 0 ? static_cast<float>(fp.overlayLayer) : -1.0f,
                                   tintFlag(fp.tintBase), tintFlag(fp.tintOverlay), kFaceShading[f] };
            float unit[4][3];
            faceCorners(f, 0.0f, 0.0f, 0.0f, 1.0f, unit);
            Vertex q[4];
            for (int i = 0; i < 4; ++i) {
                const float px = mn.x + unit[i][0] * (mx.x - mn.x);
                const float py = mn.y + unit[i][1] * (mx.y - mn.y);
                const float pz = mn.z + unit[i][2] * (mx.z - mn.z);
                float u, v;
                switch (f) {
                case 0:  u = 1.0f - pz; v = 1.0f - py; break;   // +X
                case 1:  u = pz;        v = 1.0f - py; break;   // -X
                case 4:  u = px;        v = 1.0f - py; break;   // +Z
                case 5:  u = 1.0f - px; v = 1.0f - py; break;   // -Z
                case 2:  u = px;        v = pz;        break;   // top
                default: u = px;        v = 1.0f - pz; break;   // bottom
                }
                q[i] = makeVertex(x + px, y + py, z + pz, u, v, style);
            }
            applyBiomeTint(q, 4, texProp.biomeTint);
            lightCell(q, 4, x, y, z);
            if (doubleSided) pushDoubleSided(buf, q); else pushQuad(buf, q);
            if (tintView) pushQuad(cpuTintVertices, q);
        }
    };

    // Chiseled blocks (pattern "chisel", ChiselShape.h): the shape is in the block's text; each exposed face of the bits
    // (merged into rectangles) is drawn with its material's pictures. A block with no shape yet is a plain cube.
    auto emitChisel = [&](int x, int y, int z, const BlockProperty& prop) {
        chisel::Grid g;
        if (!chisel::parse(data.getText(x, y, z), g)) {
            emitBox(x, y, z, glm::vec3(0.0f), glm::vec3(1.0f), prop, false, false, cpuOpaqueVertices, false, false, false);
            return;
        }
        std::vector<const BlockProperty*> mats(g.palette.size() + 1, &prop);
        for (size_t i = 0; i < g.palette.size(); ++i) {
            const BlockId mid = registry.getBlockId(g.palette[i]);
            if (mid != 0) mats[i + 1] = &registry.getBlock(mid);
        }
        std::vector<chisel::Quad> quads;
        chisel::quads(g, [&](int m) { const BlockProperty& mp = *mats[std::min<size_t>(m, mats.size() - 1)]; return isOpaqueSolid(mp); }, quads);
        for (const chisel::Quad& q : quads) {
            const BlockProperty& mp = *mats[std::min<size_t>(q.material, mats.size() - 1)];
            const bool blended = mp.isTransparent && !isCutout(mp);
            emitBox(x, y, z, q.mn, q.mx, mp, false, false, blended ? cpuTransparentVertices : cpuOpaqueVertices, false, false, false, q.face);
        }
    };

    // Signs (patterns "sign" and "wall_sign", SignShape.h): the board, turned to its rotation, and
    // a standing sign's post. Textured with the block's picture: the board shows its top half
    // (its sides and edges a thin strip), the post a strip from the middle. The text is drawn
    // separately (it changes without the chunk being meshed again).
    auto emitSign = [&](int x, int y, int z, const BlockProperty& prop, bool wall) {
        int layer = prop.faces[4].baseLayer;
        for (int f : { 0, 2, 1, 5, 3 }) if (layer < 0) layer = prop.faces[f].baseLayer;
        if (layer < 0) return;
        const uint8_t meta = data.getLocalMetadata(x, y, z);
        const sign::Board b = sign::board(wall, meta);
        // one box, oriented: centre, its three half-axes, and the picture's area for each face
        auto box = [&](const glm::vec3& c, const glm::vec3& ax, const glm::vec3& ay, const glm::vec3& az,
                       float u0, float v0, float u1, float v1) {
            // faces: +az (front), -az (back), +ay (top), -ay (bottom), +ax, -ax
            const glm::vec3 faces[6][4] = {
                { c - ax - ay + az, c + ax - ay + az, c + ax + ay + az, c - ax + ay + az },
                { c + ax - ay - az, c - ax - ay - az, c - ax + ay - az, c + ax + ay - az },
                { c - ax + ay + az, c + ax + ay + az, c + ax + ay - az, c - ax + ay - az },
                { c - ax - ay - az, c + ax - ay - az, c + ax - ay + az, c - ax - ay + az },
                { c + ax - ay + az, c + ax - ay - az, c + ax + ay - az, c + ax + ay + az },
                { c - ax - ay - az, c - ax - ay + az, c - ax + ay + az, c - ax + ay - az },
            };
            const float shades[6] = { 1.0f, 0.75f, 1.0f, 0.5f, 0.8f, 0.8f };
            for (int f = 0; f < 6; ++f) {
                const FaceStyle style{ prop.defaultTint.r, prop.defaultTint.g, prop.defaultTint.b,
                                       static_cast<float>(layer), -1.0f, 0.0f, 0.0f, shades[f] };
                // big faces get the whole area; edges a thin strip of it
                const bool big = f < 2;
                const float uv[4][2] = { { u0, v1 }, { u1, v1 }, { u1, big ? v0 : v1 - (v1 - v0) * 0.15f }, { u0, big ? v0 : v1 - (v1 - v0) * 0.15f } };
                Vertex q[4];
                for (int i = 0; i < 4; ++i) {
                    const glm::vec3& p = faces[f][i];
                    q[i] = makeVertex(x + p.x, y + p.y, z + p.z, uv[i][0], uv[i][1], style);
                }
                lightCell(q, 4, x, y, z);
                pushDoubleSided(cpuOpaqueVertices, q);
            }
        };
        box(b.center, b.right * (sign::kWidth * 0.5f), b.up * (sign::kHeight * 0.5f), b.normal * (sign::kThickness * 0.5f),
            0.0f, 0.0f, 1.0f, 0.5f);
        if (!wall) {
            const float h = sign::kPostTop * 0.5f;
            box(glm::vec3(0.5f, h, 0.5f), b.right * (sign::kPostWidth * 0.5f), glm::vec3(0, h, 0),
                b.normal * (sign::kPostWidth * 0.5f), 0.45f, 0.5f, 0.55f, 1.0f);
        }
    };

    // Sheets (pattern "sheet"): a thin see-through panel standing in the middle of the cell, like a glass pane
    // without arms: its picture (which can be an animated strip) on both big faces. Meta bit 2 (value 4) turns it
    // along z instead of along x; meta 2 lays it flat (horizontal). Used by the Rift portal. Both faces blend like glass.
    auto emitSheet = [&](int x, int y, int z, const BlockProperty& prop) {
        int layer = prop.faces[4].baseLayer;
        for (int f : { 0, 2, 1, 5, 3 }) if (layer < 0) layer = prop.faces[f].baseLayer;
        if (layer < 0) return;
        const uint8_t sheetMeta = data.getLocalMetadata(x, y, z);
        const bool alongZ = (sheetMeta & 4) != 0;
        // Meta 2 (and not 4): lying FLAT, like a pool surface (the Light-Weaving Portal): a horizontal panel a little below the top of the cell
        const bool flat = (sheetMeta & 2) != 0 && !alongZ;
        const float mid = flat ? 0.8125f : 0.5f;
        const float t0 = mid - 0.0625f, t1 = mid + 0.0625f;
        const FaceStyle style{ prop.defaultTint.r, prop.defaultTint.g, prop.defaultTint.b,
                               static_cast<float>(layer), -1.0f, 0.0f, 0.0f, 1.0f };
        for (int side = 0; side < 2; ++side) {
            const float o = side ? t1 : t0;
            glm::vec3 c[4];     // bottom-left, bottom-right, top-right, top-left as seen from the +normal side
            if (flat)         { c[0] = { 0, o, 1 }; c[1] = { 1, o, 1 }; c[2] = { 1, o, 0 }; c[3] = { 0, o, 0 }; }
            else if (!alongZ) { c[0] = { 0, 0, o }; c[1] = { 1, 0, o }; c[2] = { 1, 1, o }; c[3] = { 0, 1, o }; }
            else         { c[0] = { o, 0, 1 }; c[1] = { o, 0, 0 }; c[2] = { o, 1, 0 }; c[3] = { o, 1, 1 }; }
            if (!side) std::swap(c[0], c[1]), std::swap(c[2], c[3]);      // the other face looks the other way (UVs mirrored)
            const float uv[4][2] = { { 0, 1 }, { 1, 1 }, { 1, 0 }, { 0, 0 } };
            Vertex q[4];
            for (int i = 0; i < 4; ++i) q[i] = makeVertex(x + c[i].x, y + c[i].y, z + c[i].z, uv[i][0], uv[i][1], style);
            lightCell(q, 4, x, y, z);
            pushDoubleSided(cpuTransparentVertices, q);
        }
    };

    // Mirrors (pattern "mirror", MirrorShape.h): a thin panel against the back of the block. Its
    // front is marked as glass (overlay layer -2): the shader shows the reflection where the
    // picture is see-through, the picture (the frame) where it isn't. The edges and back are a
    // thin strip of the picture.
    auto emitMirror = [&](int x, int y, int z, const BlockProperty& prop) {
        const uint8_t meta = data.getLocalMetadata(x, y, z);
        const int facing = meta & 3;
        const int front = facing == 0 ? 5 : facing == 1 ? 0 : facing == 2 ? 4 : 1;   // face index of the front
        const int back = front ^ 1;
        glm::vec3 mn, mx;
        mirror::bounds(meta, mn, mx);
        // mirrors carrying on beside it (the frame joins up; no edges between them)
        const int joined = mirror::joinedSides(glm::ivec3(x, y, z), facing, [&](const glm::ivec3& p, int fc) {
            const BlockId id = data.getBlock(p.x, p.y, p.z);

            return id != 0 && registry.getBlock(id).pattern == "mirror" && (data.getMetadata(p.x, p.y, p.z) & 3) == fc;
        });
        const glm::ivec3 nrm = mirror::normalOf(facing);
        const glm::ivec3 rightDir(nrm.z, 0, -nrm.x);
        for (int f = 0; f < 6; ++f) {
            // (an edge against a joined mirror: hidden)
            {
                const glm::ivec3 fo(kFaceOffset[f][0], kFaceOffset[f][1], kFaceOffset[f][2]);
                if (((joined & 1) && fo == -rightDir) || ((joined & 2) && fo == rightDir) ||
                    ((joined & 4) && fo.y < 0) || ((joined & 8) && fo.y > 0)) continue;
            }
            const FaceDefinition& fp = prop.faces[f == front || f == back ? 4 : f];
            int layer = fp.baseLayer;
            if (layer < 0) layer = prop.faces[4].baseLayer;
            if (layer < 0) continue;
            const bool isFront = f == front;
            // (the front carries the glass's colour, for where nothing is reflected)
            const glm::vec3 col = isFront ? prop.mirrorGlass : prop.defaultTint;
            const FaceStyle style{ col.r, col.g, col.b, static_cast<float>(layer),
                                   isFront ? -2.0f - static_cast<float>(joined) : -1.0f,
                                   isFront ? 0.0f : tintFlag(fp.tintBase), 0.0f, kFaceShading[f] };
            float corners[4][3];
            faceCorners(f, 0.0f, 0.0f, 0.0f, 1.0f, corners);
            Vertex q[4];
            for (int i = 0; i < 4; ++i) {
                // the unit face squeezed onto the panel's box
                const float px = corners[i][0] > 0.5f ? mx.x : mn.x;
                const float py = corners[i][1] > 0.5f ? mx.y : mn.y;
                const float pz = corners[i][2] > 0.5f ? mx.z : mn.z;
                const float uvs[4][2] = { { 0, 1 }, { 1, 1 }, { 1, 0 }, { 0, 0 } };
                float u = uvs[i][0], v = uvs[i][1];
                if (!isFront && f != back) {
                    // an edge: a thin strip from the picture's border
                    if ((f == 2 || f == 3) && (facing == 0 || facing == 2)) v = v * (1.0f / 16.0f);
                    else u = u * (1.0f / 16.0f);
                }
                q[i] = makeVertex(x + px, y + py, z + pz, u, v, style);
            }
            lightCell(q, 4, x, y, z);
            pushQuad(cpuOpaqueVertices, q);
        }
        cpuMirrors.push_back(glm::ivec4(x, y, z, meta));
    };

    // Tanks (pattern "tank"): the liquid inside first, as full as the metadata says (0..16),
    // drawn with the liquid block's own pictures; then the see-through shell around it. A spout
    // (tank.stream) also has a thin stream falling out of its bottom.
    auto emitTank = [&](int x, int y, int z, const BlockProperty& prop) {
        const glm::vec3 mn(prop.tankBox[0], prop.tankBox[1], prop.tankBox[2]);
        const glm::vec3 mx(prop.tankBox[3], prop.tankBox[4], prop.tankBox[5]);
        const uint8_t meta = data.getLocalMetadata(x, y, z);
        const BlockId fluidId = prop.tankFluid.empty() ? 0 : registry.getBlockId(prop.tankFluid);

        const BlockId fluid2Id = prop.tankFluid2.empty() ? 0 : registry.getBlockId(prop.tankFluid2);
        auto bufFor = [&](const BlockProperty& liquid) -> std::vector<Vertex>& {
            return (liquid.isTransparent && !isCutout(liquid)) ? cpuLiquidVertices : cpuOpaqueVertices;
        };
        if (fluidId != 0) {
            const BlockProperty& liquid = registry.getBlock(fluidId);
            auto& lbuf = bufFor(liquid);
            const float in = prop.tankInset;
            const float floorY = mn.y + (prop.tankFloor >= 0.0f ? prop.tankFloor : in);
            const glm::vec3 lmn(mn.x + in, floorY, mn.z + in);
            const glm::vec3 top(mx.x - in, mx.y - in, mx.z - in);
            if (lmn.x < top.x && lmn.y < top.y && lmn.z < top.z) {
                if (fluid2Id != 0) {
                    // Two layers: heights in 16ths of the block (see BlockProperty::tankFluid2)
                    const float lowTop = std::max(lmn.y, std::min(top.y, static_cast<float>(meta & 15) / 16.0f));
                    const float highTop = std::max(lowTop, std::min(top.y, static_cast<float>((meta >> 4) + 1) / 16.0f));
                    if (lowTop > lmn.y)
                        emitBox(x, y, z, lmn, glm::vec3(top.x, lowTop, top.z), liquid, true, false, lbuf, false, false, true);
                    if (highTop > lowTop) {
                        const BlockProperty& upper = registry.getBlock(fluid2Id);
                        emitBox(x, y, z, glm::vec3(lmn.x, lowTop, lmn.z), glm::vec3(top.x, highTop, top.z), upper, true,
                                false, bufFor(upper), false, false, lowTop > lmn.y);
                    }
                } else {
                    const int level = std::min(16, static_cast<int>(meta & 0x1F));
                    if (level > 0) {
                        const glm::vec3 lmx(top.x, lmn.y + (top.y - lmn.y) * (static_cast<float>(level) / 16.0f), top.z);
                        emitBox(x, y, z, lmn, lmx, liquid, true, false, lbuf, false, false, false);
                    }
                }
            }
            if (prop.tankStream && mn.y > 0.0f) {
                const float c0 = (mn.x + mx.x) * 0.5f, c1 = (mn.z + mx.z) * 0.5f, w = 1.5f / 16.0f;
                emitBox(x, y, z, glm::vec3(c0 - w, 0.0f, c1 - w), glm::vec3(c0 + w, mn.y, c1 + w), liquid, true, false,
                        lbuf, false, true, true);
            }
        }
        if (!prop.tankShell) return;
        const bool blended = !isCutout(prop);
        emitBox(x, y, z, mn, mx, prop, false, true, blended ? cpuTransparentVertices : cpuOpaqueVertices,
                blended && prop.tintView, false, false);
    };

    // Slabs and stairs (BlockShape.h): their boxes, each face textured like the block's own
    // face on that side and lined up with the world (so a stair's step continues the wall)
    auto emitShape = [&](int x, int y, int z, const BlockProperty& prop) {
        shape::Box bs[shape::kMaxBoxes];
        auto get = [&](int dx, int dy, int dz, BlockId& id, uint8_t& m) {

            id = data.getBlock(x + dx, y + dy, z + dz);
            m = data.getMetadata(x + dx, y + dy, z + dz);
            return true;
        };
        const int n = shape::boxes(prop, data.getLocalMetadata(x, y, z), get, bs);
        const bool blended = prop.isTransparent && !isCutout(prop);
        auto& buf = blended ? cpuTransparentVertices : cpuOpaqueVertices;
        for (int i = 0; i < n; ++i) emitBox(x, y, z, bs[i].mn, bs[i].mx, prop, false, false, buf, false, false, false);
    };

    auto emitCube = [&](int x, int y, int z, BlockId blockId, const BlockProperty& selfProp,

                        const BlockProperty& renderProp, const FluidDef* renderingFluid) {
        const bool renderingWater = renderingFluid != nullptr;   // any fluid
        const float fx = static_cast<float>(x);
        const float fy = static_cast<float>(y);
        const float fz = static_cast<float>(z);

        // Water top height. Source water and waterlogged plants sit 1 pixel below the
        // block top. Flowing water (levels 1-7) is lower. Each top corner is the average of
        // the water around that corner (sources count most), so neighbouring water blocks
        // join into smooth slopes, like Minecraft. Water under water reaches the top.
        float topY = fy + 1.0f;
        float cornerTop[2][2] = {{0, 0}, {0, 0}};   // [x side][z side], 0..1 above fy
        if (renderingWater) {
            topY = fy + kWaterSurfaceY;
            for (int cx = 0; cx < 2; ++cx)
                for (int cz = 0; cz < 2; ++cz)
                    cornerTop[cx][cz] = fluidCornerHeight(data, registry, *renderingFluid, x, y, z, cx, cz);
        }

        // A turned block (rotation = facing / facing_all / axis): each world face shows the
        // block's own face that's turned to it, its picture turned with it (BlockShape.h)
        const uint8_t selfMeta = (!renderingWater && renderProp.rotation != 0) ? data.getLocalMetadata(x, y, z) : 0;
        const bool turned = !renderingWater && shape::isTurned(renderProp.rotation, selfMeta);
        const glm::mat3 turn = turned ? shape::rotationMatrix(renderProp.rotation, selfMeta) : glm::mat3(1.0f);

        for (int f = 0; f < 6; ++f) {
            const int nx = x + kFaceOffset[f][0];
            const int ny = y + kFaceOffset[f][1];
            const int nz = z + kFaceOffset[f][2];

            const BlockId neighborId = data.getBlock(nx, ny, nz);

            if (neighborId != 0) {
                const auto& nProp = registry.getBlock(neighborId);
                const uint8_t neighborMeta = data.getMetadata(nx, ny, nz);   // looks across chunk borders
                const bool nWaterlogged = holdsWater(nProp, neighborMeta);

                if (isFaceHidden(selfProp, blockId, renderingFluid, nProp, neighborId, nWaterlogged)) {
                    continue;
                }
            }

            // A face with no texture of its own uses the top's (or any face that has one),
            // e.g. water whose game only gave it a top texture: its sides show in holes
            // and waterfalls, and would otherwise be black
            int texFace = turned ? shape::ownFace(turn, f) : f;
            // Water: every face looks like the surface (as in Minecraft). A game's water
            // side/bottom faces may have no texture, an overlay or a tint meant only for
            // underwater views - those drew black in holes, waterfalls and along shores.
            if (renderingWater && renderProp.faces[2].baseLayer >= 0) texFace = 2;
            if (renderProp.faces[texFace].baseLayer < 0) {
                for (int g : { 2, 4, 0, 1, 5, 3 }) {
                    if (renderProp.faces[g].baseLayer >= 0) { texFace = g; break; }
                }
            }
            const auto& faceProp = renderProp.faces[texFace];
            float baseLayerF = static_cast<float>(faceProp.baseLayer);
            if (g_ConnectedGlass && renderProp.connectedTexture && !renderingWater && !turned) {
                // Connected glass: which of the four neighbours in this face's plane are the same glass
                // (picture sides: 1 left, 2 right, 4 top, 8 bottom; see GraphicsOptions.h)
                static const int kSide[6][4][3] = {   // [face][left, right, top, bottom] -> neighbour offset
                    { {0,0,1}, {0,0,-1}, {0,1,0}, {0,-1,0} },    // +X
                    { {0,0,-1}, {0,0,1}, {0,1,0}, {0,-1,0} },    // -X
                    { {-1,0,0}, {1,0,0}, {0,0,-1}, {0,0,1} },    // +Y
                    { {-1,0,0}, {1,0,0}, {0,0,1}, {0,0,-1} },    // -Y
                    { {-1,0,0}, {1,0,0}, {0,1,0}, {0,-1,0} },    // +Z
                    { {1,0,0}, {-1,0,0}, {0,1,0}, {0,-1,0} },    // -Z
                };
                int mask = 0;
                for (int k = 0; k < 4; ++k) {
                    const BlockId oid = data.getBlock(x + kSide[f][k][0], y + kSide[f][k][1], z + kSide[f][k][2]);
                    if (oid == 0) continue;
                    if (oid == blockId || registry.getBlock(oid).connectedTexture) mask |= 1 << k;
                }
                if (mask) {
                    if (auto it = g_ConnectedBase.find(faceProp.baseLayer); it != g_ConnectedBase.end())
                        baseLayerF = static_cast<float>(it->second + mask);
                }
            }
            const FaceStyle style{
                renderProp.defaultTint.r, renderProp.defaultTint.g, renderProp.defaultTint.b,
                baseLayerF,
                faceProp.overlayLayer >= 0 ? static_cast<float>(faceProp.overlayLayer) : -1.0f,
                tintFlag(faceProp.tintBase),
                tintFlag(faceProp.tintOverlay),
                kFaceShading[f]
            };

            float fv[4][3];
            faceCorners(f, fx, fy, fz, topY, fv);
            if (renderingWater) {
                for (auto& v : fv) {
                    if (v[1] != topY) continue;   // bottom corner
                    v[1] = fy + cornerTop[v[0] > fx ? 1 : 0][v[2] > fz ? 1 : 0];
                }
            }

            Vertex q[4] = {
                makeVertex(fv[0][0], fv[0][1], fv[0][2], 0.0f, 1.0f, style),
                makeVertex(fv[1][0], fv[1][1], fv[1][2], 1.0f, 1.0f, style),
                makeVertex(fv[2][0], fv[2][1], fv[2][2], 1.0f, 0.0f, style),
                makeVertex(fv[3][0], fv[3][1], fv[3][2], 0.0f, 0.0f, style),
            };
            if (turned) {
                for (int i = 0; i < 4; ++i) {
                    const glm::vec2 uv = shape::turnedUV(turn, texFace, glm::vec3(fv[i][0] - fx, fv[i][1] - fy, fv[i][2] - fz));
                    q[i] = makeVertex(fv[i][0], fv[i][1], fv[i][2], uv.x, uv.y, style);
                }
            }

            const bool blended = renderProp.isTransparent && !isCutout(renderProp);
            auto& buf = blended ? cpuTransparentVertices : cpuOpaqueVertices;
            if (!renderingWater) applyBiomeTint(q, 4, renderProp.biomeTint);
            if (selfProp.pattern == "cube" || renderingWater) lightFace(q, f, x, y, z);
            else lightCell(q, 4, x, y, z);
            // See-through blocks are drawn with the faces turned away culled (WorldRenderer), so
            // a block's far side can't paint over its near one. Liquids keep both sides: their
            // surface shows from underneath too.
            if (blended && renderingWater) pushDoubleSided(cpuLiquidVertices, q);
            else pushQuad(buf, q);
            if (blended && renderProp.tintView && !renderingWater) pushQuad(cpuTintVertices, q);
        }
    };

    for (int x = 0; x < CHUNK_WIDTH; ++x) {
        for (int y = 0; y < CHUNK_HEIGHT; ++y) {
            for (int z = 0; z < CHUNK_WIDTH; ++z) {
                const BlockId blockId = data.getLocalBlock(x, y, z);

                if (blockId == 0) continue;

                const auto& prop = registry.getBlock(blockId);
                const bool waterlogged = holdsWater(prop, data.getLocalMetadata(x, y, z));

                // A skinned block (ChunkData.h skinName): drawn as the plain block it wears, so it blends into the wall
                if (prop.pattern.empty() || prop.pattern == "cube") {
                    const std::string skin = skinName(data.getText(x, y, z));
                    if (!skin.empty()) {
                        const BlockId skinId = registry.getBlockId(skin);
                        if (skinId != 0) {
                            const auto& sp = registry.getBlock(skinId);
                            if (sp.modelPath.empty() && (sp.pattern.empty() || sp.pattern == "cube") && sp.rotation == 0 && isOpaqueSolid(sp)) {
                                emitCube(x, y, z, skinId, sp, sp, nullptr);
                                continue;
                            }
                        }
                    }
                }
                if (!prop.modelPath.empty()) {   // a model block: no cube here, the model is drawn on its own
                    cpuModelBlocks.push_back(glm::ivec4(x, y, z, data.getLocalMetadata(x, y, z)));
                    continue;
                }
                if (prop.pattern == "door") {
                    emitDoor(x, y, z, prop);
                    continue;
                }
                if (prop.pattern == "tank") {
                    emitTank(x, y, z, prop);
                    continue;
                }
                if (prop.pattern == "mirror") {
                    emitMirror(x, y, z, prop);
                    continue;
                }
                if (prop.pattern == "sheet") {
                    emitSheet(x, y, z, prop);
                    continue;
                }
                if (prop.pattern == "chisel") {
                    emitChisel(x, y, z, prop);
                    continue;
                }
                if (prop.pattern == "sign" || prop.pattern == "wall_sign") {
                    emitSign(x, y, z, prop, prop.pattern == "wall_sign");
                    continue;
                }
                if (shape::isPartial(prop)) {
                    emitShape(x, y, z, prop);
                    if (!waterlogged) continue;          // (waterlogged: its water below)
                }
                if (isPlantLike(prop)) {
                    emitPlant(x, y, z, prop);
                    if (!waterlogged) continue;
                }

                // Fluids are drawn with their source block's textures (games often give the
                // flowing block none of its own); waterlogged plants with water's
                const FluidDef* fluid = fluidOf(blockId);
                if (!fluid && waterlogged) fluid = waterFluid;
                const BlockProperty& renderProp = (fluid && fluid->sourceId != 0) ? registry.getBlock(fluid->sourceId) : prop;
                emitCube(x, y, z, blockId, prop, renderProp, fluid);
            }
        }
    }

    meshReadyForUpload = true;
}

void ChunkMesh::uploadMesh() {
    if (!meshReadyForUpload) return;

    opaqueVertexCount      = static_cast<GLsizei>(cpuOpaqueVertices.size());
    transparentVertexCount = static_cast<GLsizei>(cpuTransparentVertices.size());
    liquidVertexCount      = static_cast<GLsizei>(cpuLiquidVertices.size());
    tintVertexCount        = static_cast<GLsizei>(cpuTintVertices.size());

    // Water together with ice / glass: one list that is drawn sorted (drawBlendSorted)
    blendCpu.clear();
    blendCount = 0;
    if (liquidVertexCount > 0 && transparentVertexCount > 0 && liquidVertexCount % 6 == 0 && transparentVertexCount % 6 == 0) {
        blendCpu.reserve(cpuLiquidVertices.size() + cpuTransparentVertices.size());
        blendCpu.insert(blendCpu.end(), cpuLiquidVertices.begin(), cpuLiquidVertices.end());
        blendCpu.insert(blendCpu.end(), cpuTransparentVertices.begin(), cpuTransparentVertices.end());
        blendCount = static_cast<GLsizei>(blendCpu.size());
        blendEye = glm::vec3(1e9f);        // sorted the first time it is drawn
        uploadBuffer(blendVAO, blendVBO, blendCpu);
    } else {
        std::vector<Vertex>().swap(blendCpu);
    }

    uploadBuffer(opaqueVAO,      opaqueVBO,      cpuOpaqueVertices);
    uploadBuffer(transparentVAO, transparentVBO, cpuTransparentVertices);
    if (liquidVertexCount > 0 || liquidVAO != 0) uploadBuffer(liquidVAO, liquidVBO, cpuLiquidVertices);
    if (tintVertexCount > 0 || tintVAO != 0) uploadBuffer(tintVAO, tintVBO, cpuTintVertices);

    glBindBuffer(GL_ARRAY_BUFFER, 0);
    glBindVertexArray(0);

    // The GPU has its own copy now; free the CPU-side vertices
    std::vector<Vertex>().swap(cpuOpaqueVertices);
    std::vector<Vertex>().swap(cpuTransparentVertices);
    std::vector<Vertex>().swap(cpuLiquidVertices);
    std::vector<Vertex>().swap(cpuTintVertices);
    mirrors.swap(cpuMirrors);
    cpuMirrors.clear();
    modelBlocks.swap(cpuModelBlocks);
    cpuModelBlocks.clear();

    meshReadyForUpload = false;
    everUploaded = true;
}

void ChunkMesh::drawOpaque() const {
    if (opaqueVertexCount == 0 || opaqueVAO == 0) return;
    glBindVertexArray(opaqueVAO);
    glDrawArrays(GL_TRIANGLES, 0, opaqueVertexCount);
    glBindVertexArray(0);
}

void ChunkMesh::drawTint() const {
    if (tintVertexCount == 0 || tintVAO == 0) return;
    glBindVertexArray(tintVAO);
    glDrawArrays(GL_TRIANGLES, 0, tintVertexCount);
    glBindVertexArray(0);
}

void ChunkMesh::drawLiquid() const {
    if (liquidVertexCount == 0 || liquidVAO == 0) return;
    glBindVertexArray(liquidVAO);
    glDrawArrays(GL_TRIANGLES, 0, liquidVertexCount);
    glBindVertexArray(0);
}

void ChunkMesh::drawTransparent() const {
    if (transparentVertexCount == 0 || transparentVAO == 0) return;
    glBindVertexArray(transparentVAO);
    glDrawArrays(GL_TRIANGLES, 0, transparentVertexCount);
    glBindVertexArray(0);
}

bool ChunkMesh::drawBlendSorted(const glm::vec3& eyeLocal, bool allowSort) {
    if (blendCount == 0 || blendVAO == 0) return false;
    bool sorted = false;
    const glm::vec3 d = eyeLocal - blendEye;
    const bool first = blendEye.x > 1e8f;
    if ((first || glm::dot(d, d) > 0.25f) && (allowSort || first)) {
        // groups of 6 vertices (a quad = 2 triangles; a two-sided quad is 2 groups): far to near
        const size_t groups = blendCpu.size() / 6;
        std::vector<std::pair<float, uint32_t>> order(groups);
        for (size_t g = 0; g < groups; ++g) {
            glm::vec3 c(0.0f);
            for (int k = 0; k < 6; ++k) { const Vertex& v = blendCpu[g * 6 + k]; c += glm::vec3(v.posX, v.posY, v.posZ); }
            c /= 6.0f;
            const glm::vec3 e = c - eyeLocal;
            order[g] = { glm::dot(e, e), static_cast<uint32_t>(g) };
        }
        std::stable_sort(order.begin(), order.end(), [](const auto& a, const auto& b) { return a.first > b.first; });
        std::vector<Vertex> out;
        out.reserve(blendCpu.size());
        for (const auto& o : order) out.insert(out.end(), blendCpu.begin() + o.second * 6, blendCpu.begin() + o.second * 6 + 6);
        blendCpu.swap(out);
        glBindBuffer(GL_ARRAY_BUFFER, blendVBO);
        glBufferSubData(GL_ARRAY_BUFFER, 0, blendCpu.size() * sizeof(Vertex), blendCpu.data());
        blendEye = eyeLocal;
        sorted = true;
    }
    glBindVertexArray(blendVAO);
    glDrawArrays(GL_TRIANGLES, 0, blendCount);
    glBindVertexArray(0);
    return sorted;
}
