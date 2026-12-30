// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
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
#include "RandomRotation.h"
#include "SignShape.h"
#include "MirrorShape.h"
#include "GraphicsOptions.h"
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <vector>

#include "RenderProfile.h"
#include <cstring>
#include <mutex>
#include <unordered_map>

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
static constexpr int kSortGlassMaxQuads = 3000;   // see uploadMesh: see-through lists up to this many quads are drawn far to near
inline void pushDoubleSided(std::vector<Vertex>& buf, const Vertex (&q)[4]) {
    pushQuad(buf, q);
    buf.push_back(q[0]); buf.push_back(q[2]); buf.push_back(q[1]);
    buf.push_back(q[0]); buf.push_back(q[3]); buf.push_back(q[2]);
}

// A two-sided card made of TWO quads, each wound one way only (back-face culling shows one of them): the front as given, and
// a back quad on the same plane whose picture is turned round (left and right swapped), so the picture reads the right way
// round from behind instead of mirrored. Used for the crossed panels of plants (4 faces per plant, 2 visible at a time).
inline void pushCardBothSides(std::vector<Vertex>& buf, const Vertex (&q)[4]) {
    pushQuad(buf, q);
    Vertex b[4] = { q[0], q[1], q[2], q[3] };
    b[0].texCoordX = q[1].texCoordX; b[0].texCoordY = q[1].texCoordY;
    b[1].texCoordX = q[0].texCoordX; b[1].texCoordY = q[0].texCoordY;
    b[2].texCoordX = q[3].texCoordX; b[2].texCoordY = q[3].texCoordY;
    b[3].texCoordX = q[2].texCoordX; b[3].texCoordY = q[2].texCoordY;
    buf.push_back(b[0]); buf.push_back(b[2]); buf.push_back(b[1]);     // (reversed winding: the other side)
    buf.push_back(b[0]); buf.push_back(b[3]); buf.push_back(b[2]);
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

// What goes to the GPU: 32 bytes per vertex instead of the 68 of the CPU-side Vertex.
//   position    3 floats (exact: chunk meshes, falling blocks, items and particles all use it)
//   uv          2 x half float (exact for multiples of 1/64 up to 16: a merged quad's picture repeats up to 16 times)
//   layers      2 x int16 (texture array layers: base, overlay; -1 = none, below -1 = a mirror)
//   tint, shade 4 x uint8, normalised (0..1)
//   light       4 x uint8, normalised: sky, red, green, blue
//   tint flags  2 x uint8 (base tinted, overlay tinted / a stalk's depth)
// The vertex shader needs no change: the GPU widens halves, bytes and shorts to the floats it declares.
struct PackedVertex {
    float x, y, z;
    uint16_t u, v;          // half floats
    int16_t base, overlay;
    uint8_t tint[3], shade;
    uint8_t light[4];
    uint8_t tintBase, tintOverlay;
    uint16_t slot;          // batched drawing: the chunk's row in the data texture (attribute 9); 0 otherwise
};
static_assert(sizeof(PackedVertex) == 32, "PackedVertex is 32 bytes");

// (hot loop: every vertex of every uploaded chunk goes through here, so no lround / glm::packHalf1x16 per value)
inline uint8_t unorm8(float v) { v = v < 0.0f ? 0.0f : (v > 1.0f ? 1.0f : v); return static_cast<uint8_t>(v * 255.0f + 0.5f); }
inline int16_t snorm16(float v) { v += v < 0.0f ? -0.5f : 0.5f; return static_cast<int16_t>(v < -32768.0f ? -32768.0f : (v > 32767.0f ? 32767.0f : v)); }
// float -> IEEE half bits, round to nearest; picture coordinates are nearly always 0, 1 or a small whole number
inline uint16_t toHalf(float f) {
    static thread_local float lastIn = 0.0f; static thread_local uint16_t lastOut = 0;
    if (f == lastIn) return lastOut;
    uint32_t x; std::memcpy(&x, &f, 4);
    const uint32_t sign = (x >> 16) & 0x8000u;
    int32_t e = static_cast<int32_t>((x >> 23) & 0xFF) - 127 + 15;
    uint32_t m = x & 0x7FFFFFu;
    uint16_t h;
    if (e <= 0) {                         // tiny or zero (denormals flushed: a picture coordinate that small is 0)
        h = static_cast<uint16_t>(sign);
    } else if (e >= 31) {
        h = static_cast<uint16_t>(sign | 0x7BFFu);   // clamp to the largest half (never inf)
    } else {
        uint32_t r = (static_cast<uint32_t>(e) << 10) | (m >> 13);
        if (m & 0x1000u) ++r;             // round to nearest
        h = static_cast<uint16_t>(sign | r);
    }
    lastIn = f; lastOut = h;
    return h;
}

inline PackedVertex packVertex(const Vertex& v, uint16_t slot = 0) {
    PackedVertex p;
    p.x = v.posX; p.y = v.posY; p.z = v.posZ;
    p.u = toHalf(v.texCoordX); p.v = toHalf(v.texCoordY);
    p.base = snorm16(v.baseLayer); p.overlay = snorm16(v.overlayLayer);
    p.tint[0] = unorm8(v.tintR); p.tint[1] = unorm8(v.tintG); p.tint[2] = unorm8(v.tintB);
    p.shade = unorm8(v.faceShading);
    p.light[0] = unorm8(v.lightSky); p.light[1] = unorm8(v.lightR); p.light[2] = unorm8(v.lightG); p.light[3] = unorm8(v.lightB);
    // (tintBase is a yes or no: the sunlight's colour rides above it, 2 x the code - see the vertex shader)
    p.tintBase = static_cast<uint8_t>((v.tintBase > 0.5f ? 1 : 0) + 2 * static_cast<int>(v.sunTint));
    p.tintOverlay = static_cast<uint8_t>(v.tintOverlay <= 0.0f ? 0.0f : (v.tintOverlay >= 255.0f ? 255.0f : v.tintOverlay + 0.5f));
    p.slot = slot;
    return p;
}

// The packed vertex layout (attribute 9, the batching slot, is only turned on in an arena: everywhere else it stays off and reads 0)
void setPackedLayout(rhi::VertexBuffer& buf, bool withSlot) {
    using T = rhi::AttrType;
    const int stride = static_cast<int>(sizeof(PackedVertex));
    if (withSlot)
        buf.setLayoutBytes(stride, {
            { 0, 3, T::Float,  false, offsetof(PackedVertex, x) },
            { 1, 3, T::UByte,  true,  offsetof(PackedVertex, tint) },
            { 2, 2, T::Half,   false, offsetof(PackedVertex, u) },
            { 3, 1, T::Short,  false, offsetof(PackedVertex, base) },
            { 4, 1, T::Short,  false, offsetof(PackedVertex, overlay) },
            { 5, 1, T::UByte,  false, offsetof(PackedVertex, tintBase) },
            { 6, 1, T::UByte,  false, offsetof(PackedVertex, tintOverlay) },
            { 7, 1, T::UByte,  true,  offsetof(PackedVertex, shade) },
            { 8, 4, T::UByte,  true,  offsetof(PackedVertex, light) },
            { 9, 1, T::UShort, false, offsetof(PackedVertex, slot) } });
    else
        buf.setLayoutBytes(stride, {
            { 0, 3, T::Float,  false, offsetof(PackedVertex, x) },
            { 1, 3, T::UByte,  true,  offsetof(PackedVertex, tint) },
            { 2, 2, T::Half,   false, offsetof(PackedVertex, u) },
            { 3, 1, T::Short,  false, offsetof(PackedVertex, base) },
            { 4, 1, T::Short,  false, offsetof(PackedVertex, overlay) },
            { 5, 1, T::UByte,  false, offsetof(PackedVertex, tintBase) },
            { 6, 1, T::UByte,  false, offsetof(PackedVertex, tintOverlay) },
            { 7, 1, T::UByte,  true,  offsetof(PackedVertex, shade) },
            { 8, 4, T::UByte,  true,  offsetof(PackedVertex, light) } });
}

void uploadBuffer(rhi::VertexBuffer& buf, const std::vector<Vertex>& verts) {
    if (!buf.valid()) setPackedLayout(buf, false);
    static thread_local std::vector<PackedVertex> packed;
    packed.resize(verts.size());
    for (size_t i = 0; i < verts.size(); ++i) packed[i] = packVertex(verts[i]);
    buf.setDataBytes(packed.empty() ? nullptr : packed.data(), packed.size() * sizeof(PackedVertex));
    if (renderprof::enabled()) renderprof::c().bytesUploaded += packed.size() * sizeof(PackedVertex);
}


} // namespace (anonymous)

// ---- Batched chunk drawing: shared vertex arenas + a per-chunk data texture ---------------------------------
namespace chunkarena {
bool enabled = !(std::getenv("BS_NO_BATCH") && *std::getenv("BS_NO_BATCH") && *std::getenv("BS_NO_BATCH") != '0');
namespace {
constexpr int kArenaVerts = 1 << 19;      // 16 MB per arena (524,288 PackedVertex). Smaller than before: the graphics driver stalls for a
                                          // moment each time it hands out a block, and a smaller block stalls for less
constexpr size_t kMaxArenas = 32;         // 512 MB at most; after that chunks draw on their own
struct Arena {
    rhi::VertexBuffer buffer;
    std::vector<std::pair<int, int>> freeList;   // (first, count), sorted by first, neighbours merged
    std::vector<int> firsts; std::vector<int> counts;
};
std::vector<Arena> g_arenas;
std::vector<int> g_freeSlots;
int g_nextSlot = 0;
std::vector<float> g_slotData(static_cast<size_t>(kMaxSlots) * 4, 0.0f);
rhi::Texture2D g_dataTex;

bool takeRange(Arena& a, int count, int& first) {
    for (size_t i = 0; i < a.freeList.size(); ++i) {
        if (a.freeList[i].second < count) continue;
        first = a.freeList[i].first;
        a.freeList[i].first += count; a.freeList[i].second -= count;
        if (a.freeList[i].second == 0) a.freeList.erase(a.freeList.begin() + static_cast<long>(i));
        return true;
    }
    return false;
}
void giveRange(Arena& a, int first, int count) {
    size_t i = 0;
    while (i < a.freeList.size() && a.freeList[i].first < first) ++i;
    a.freeList.insert(a.freeList.begin() + static_cast<long>(i), {first, count});
    if (i + 1 < a.freeList.size() && a.freeList[i].first + a.freeList[i].second == a.freeList[i + 1].first) {
        a.freeList[i].second += a.freeList[i + 1].second; a.freeList.erase(a.freeList.begin() + static_cast<long>(i) + 1);
    }
    if (i > 0 && a.freeList[i - 1].first + a.freeList[i - 1].second == a.freeList[i].first) {
        a.freeList[i - 1].second += a.freeList[i].second; a.freeList.erase(a.freeList.begin() + static_cast<long>(i));
    }
}
bool makeArena() {
    if (g_arenas.size() >= kMaxArenas) return false;
    Arena a;
    setPackedLayout(a.buffer, true);
    a.buffer.allocateBytes(static_cast<size_t>(kArenaVerts) * sizeof(PackedVertex));
    a.freeList.push_back({0, kArenaVerts});
    g_arenas.push_back(std::move(a));
    return true;
}
} // namespace

int acquireSlot() {
    if (!g_freeSlots.empty()) { const int s = g_freeSlots.back(); g_freeSlots.pop_back(); return s; }
    return g_nextSlot < kMaxSlots ? g_nextSlot++ : -1;
}
void releaseSlot(int slot) { if (slot >= 0) g_freeSlots.push_back(slot); }
void setSlot(int slot, float ox, float oy, float oz, float fade) {
    float* d = &g_slotData[static_cast<size_t>(slot) * 4];
    d[0] = ox; d[1] = oy; d[2] = oz; d[3] = fade;
}
void beginFrame() { for (Arena& a : g_arenas) { a.firsts.clear(); a.counts.clear(); } }
void add(int arena, int first, int count) {
    Arena& a = g_arenas[static_cast<size_t>(arena)];
    a.firsts.push_back(first); a.counts.push_back(count);
}
int drawAll(int unit, int& rangesDrawn) {
    rangesDrawn = 0;
    if (!g_dataTex.valid()) g_dataTex.uploadRGBA32F(kMaxSlots, 1, g_slotData.data());
    g_dataTex.bind(unit);
    // (64 KB: the whole table, every frame; simpler than tracking which chunks moved or faded)
    g_dataTex.updateRGBA32F(kMaxSlots, 1, g_slotData.data());
    rhi::selectTextureUnit(0);
    int calls = 0;
    for (Arena& a : g_arenas) {
        if (a.firsts.empty()) continue;
        a.buffer.drawTrianglesMulti(a.firsts.data(), a.counts.data(), static_cast<int>(a.firsts.size()));
        rangesDrawn += static_cast<int>(a.firsts.size());
        ++calls;
    }
    return calls;
}
size_t arenaCount() { return g_arenas.size(); }
size_t arenaBytes() { return g_arenas.size() * static_cast<size_t>(kArenaVerts) * sizeof(PackedVertex); }

// Puts a chunk's opaque vertices in an arena (returns false: no room / not batchable -> the caller uses its own VAO)
bool store(ChunkMesh& m, const std::vector<Vertex>& verts) {
    const int n = static_cast<int>(verts.size());
    if (n == 0 || n > kArenaVerts) return false;
    int arena = -1, first = 0;
    for (size_t i = 0; i < g_arenas.size() && arena < 0; ++i) if (takeRange(g_arenas[i], n, first)) arena = static_cast<int>(i);
    if (arena < 0) {
        const auto t0 = renderprof::enabled() ? renderprof::Clock::now() : renderprof::Clock::time_point();
        const bool made = makeArena();
        if (renderprof::enabled() && made) renderprof::c().arenaMs.add(renderprof::msSince(t0));
        if (made && takeRange(g_arenas.back(), n, first)) arena = static_cast<int>(g_arenas.size()) - 1;
    }
    if (arena < 0) return false;
    static thread_local std::vector<PackedVertex> packed;
    packed.resize(verts.size());
    const uint16_t slot = static_cast<uint16_t>(m.batchSlot);
    for (size_t i = 0; i < verts.size(); ++i) packed[i] = packVertex(verts[i], slot);
    g_arenas[static_cast<size_t>(arena)].buffer.updateBytes(static_cast<size_t>(first) * sizeof(PackedVertex), packed.data(),
                                                            static_cast<size_t>(n) * sizeof(PackedVertex));
    if (renderprof::enabled()) renderprof::c().bytesUploaded += static_cast<uint64_t>(n) * sizeof(PackedVertex);
    m.arenaId = arena; m.arenaFirst = first; m.arenaCount = n;
    return true;
}
void drop(ChunkMesh& m) {
    if (m.arenaId >= 0 && static_cast<size_t>(m.arenaId) < g_arenas.size()) giveRange(g_arenas[static_cast<size_t>(m.arenaId)], m.arenaFirst, m.arenaCount);
    m.arenaId = -1; m.arenaFirst = m.arenaCount = 0;
}
} // namespace chunkarena

namespace {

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
        && p.pattern != "mirror" && !p.waterlog && !p.alwaysWet      // (those two: bit 7, BlockShape.h)
        && p.rotation == 0 && p.waterloggable      // (a block that turns keeps its facing there; `waterloggable = false`)
        && !shape::isPartial(p);   // (slabs and stairs use bit 7: BlockShape.h)
}
// Does the block hold water: a waterlogged plant (bit 0) or slab / stairs (bit 7)?
inline bool holdsWater(const BlockProperty& p, uint8_t meta) {
    return (shape::g_plantWaterlogging && canWaterlog(p) && (meta & 1) != 0) || shape::isWaterlogged(p, meta);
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

void ChunkMesh::uploadVertices(rhi::VertexBuffer& buffer, const std::vector<Vertex>& verts) {
    uploadBuffer(buffer, verts);
}

bool ChunkMesh::smoothLighting = true;
bool ChunkMesh::ambientOcclusion = true;
// Greedy meshing (see generateMeshData). BS_NO_GREEDY=1 switches it off, for comparing.
bool ChunkMesh::greedyMeshing = !(std::getenv("BS_NO_GREEDY") && *std::getenv("BS_NO_GREEDY") && *std::getenv("BS_NO_GREEDY") != '0');

ChunkMesh::~ChunkMesh() {
    chunkarena::drop(*this);
    chunkarena::releaseSlot(batchSlot);
}

void ChunkMesh::generateMeshData(const ChunkData& data, bool onWorker, int lod) {
    const bool smoothOn = smoothLighting && lod == 0;
    const bool aoOn = ambientOcclusion && lod == 0;
    cpuOpaqueVertices.clear();
    cpuTransparentVertices.clear();
    cpuLiquidVertices.clear();
    cpuTintVertices.clear();
    cpuMirrors.clear();
    cpuModelBlocks.clear();

    auto& registry = BlockRegistry::getInstance();
    if (!onWorker) FluidRegistry::get().refresh();   // block ids by name: never stale (a worker's caller did this on the main thread)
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
            // A block that gives off light is lit by itself, in white: its picture shows as drawn (lava is not tinted orange twice;
            // the colour of its light still goes out to the neighbours through the light map)
            const float glow = std::max(own.emit[0], std::max(own.emit[1], own.emit[2])) / 15.0f;
            verts[i].sunTint = data.getSunTint(x, y, z);
            setLight(verts[i], light::sky(l) / 15.0f,
                     std::max(light::red(l) / 15.0f, glow),
                     std::max(light::green(l) / 15.0f, glow),
                     std::max(light::blue(l) / 15.0f, glow));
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
            int glass[3] = {0, 0, 0};          // the colour of the sunlight in the cells round the corner (0..4 each)
            auto add = [&](const int* p) {
                const uint16_t l = data.getLight(p[0], p[1], p[2]);
                sum[0] += light::sky(l); sum[1] += light::red(l); sum[2] += light::green(l); sum[3] += light::blue(l);
                const int tint = 124 - data.getSunTint(p[0], p[1], p[2]);
                glass[0] += tint / 25; glass[1] += (tint / 5) % 5; glass[2] += tint % 5;
                ++n;
            };
            add(base);
            if (smoothOn && !frontSolid) {
                if (!s1) add(c1);
                if (!s2) add(c2);
                if (!sc && !(s1 && s2)) add(cc);
            }
            const float k = 1.0f / (15.0f * static_cast<float>(n));
            const float glow = std::max(own.emit[0], std::max(own.emit[1], own.emit[2])) / 15.0f;   // self-lit in white (see lightCell)
            // (the corner takes the colour between its cells, so one glass's colour fades into the next)
            v.sunTint = static_cast<float>(124 - (((glass[0] + n / 2) / n) * 25 + ((glass[1] + n / 2) / n) * 5 + (glass[2] + n / 2) / n));
            setLight(v, sum[0] * k,
                     std::max(sum[1] * k, glow),
                     std::max(sum[2] * k, glow),
                     std::max(sum[3] * k, glow));
            if (aoOn && !frontSolid) {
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
        if (lod > 0) {                // distant detail: one colour for the whole face (the average), so the faces can be merged
            float r = 0, g = 0, b = 0;
            for (int i = 0; i < count; ++i) { r += verts[i].tintR; g += verts[i].tintG; b += verts[i].tintB; }
            for (int i = 0; i < count; ++i) { verts[i].tintR = r / count; verts[i].tintG = g / count; verts[i].tintB = b / count; }
        }
    };

    // ---- Greedy meshing ----
    // Full cube faces that look the same all over (same picture, tint, shade and light at all four corners) are collected
    // here instead of being drawn one by one. After the loop, neighbouring faces of one kind that line up in a flat
    // plane are merged into one large quad whose picture repeats (the texture array wraps). The picture is the same;
    // the vertex count is not. Faces whose corners differ (smooth light and ambient occlusion at edges, biome colour
    // changes) stay single quads, so nothing about the look changes. Waving plants/leaves are never merged.
    struct GreedyAttr {
        float tint[3]; float base, overlay, tintBase, tintOverlay, shade; float light[4]; float sun;
        bool operator==(const GreedyAttr& o) const { return std::memcmp(this, &o, sizeof(GreedyAttr)) == 0; }
    };
    struct GreedyHash {
        size_t operator()(const GreedyAttr& a) const {
            const unsigned char* p = reinterpret_cast<const unsigned char*>(&a);
            uint64_t h = 1469598103934665603ull;
            for (size_t i = 0; i < sizeof(GreedyAttr); ++i) { h ^= p[i]; h *= 1099511628211ull; }
            return static_cast<size_t>(h);
        }
    };
    struct GreedyCell { uint8_t x, z, f; uint16_t y; uint32_t attr; };
    std::vector<GreedyAttr> gAttrs;
    std::unordered_map<GreedyAttr, uint32_t, GreedyHash> gAttrIds;
    std::vector<GreedyCell> gCells;
    uint64_t statCubeFaces = 0, statQuads = 0, statDiffer = 0, statWave = 0, statMerged = 0;
    const bool greedyOn = greedyMeshing;

    // can this face be merged? (all four corners identical, and nothing about the picture moves with the vertex)
    auto greedyAttrOf = [&](const Vertex (&q)[4], GreedyAttr& out) -> bool {
        for (int i = 1; i < 4; ++i) {
            if (q[i].tintR != q[0].tintR || q[i].tintG != q[0].tintG || q[i].tintB != q[0].tintB ||
                q[i].baseLayer != q[0].baseLayer || q[i].overlayLayer != q[0].overlayLayer ||
                q[i].tintBase != q[0].tintBase || q[i].tintOverlay != q[0].tintOverlay || q[i].faceShading != q[0].faceShading ||
                q[i].lightSky != q[0].lightSky || q[i].lightR != q[0].lightR || q[i].lightG != q[0].lightG || q[i].lightB != q[0].lightB ||
                q[i].sunTint != q[0].sunTint)
                { ++statDiffer; return false; }
        }
        const int l = static_cast<int>(q[0].baseLayer);
        const auto& waves = layerWaves();
        if (l >= 0 && l < static_cast<int>(waves.size()) && waves[l] != 0) { ++statWave; return false; }   // (waving: each corner sways on its own)
        const auto& fl = layerFluids();
        if (l >= 0 && l < static_cast<int>(fl.size()) && fl[l] != 0) { ++statWave; return false; }          // (water look moves with the surface)
        std::memset(&out, 0, sizeof(out));
        out.tint[0] = q[0].tintR; out.tint[1] = q[0].tintG; out.tint[2] = q[0].tintB;
        out.base = q[0].baseLayer; out.overlay = q[0].overlayLayer; out.tintBase = q[0].tintBase; out.tintOverlay = q[0].tintOverlay;
        out.shade = q[0].faceShading;
        out.light[0] = q[0].lightSky; out.light[1] = q[0].lightR; out.light[2] = q[0].lightG; out.light[3] = q[0].lightB;
        out.sun = q[0].sunTint;
        return true;
    };
    int gLastId = -1;
    auto greedyAdd = [&](int f, int x, int y, int z, const GreedyAttr& a) {
        uint32_t id;
        if (gLastId >= 0 && gAttrs[gLastId] == a) id = static_cast<uint32_t>(gLastId);
        else {
            auto it = gAttrIds.find(a);
            if (it == gAttrIds.end()) { it = gAttrIds.emplace(a, static_cast<uint32_t>(gAttrs.size())).first; gAttrs.push_back(a); }
            id = it->second;
        }
        gLastId = static_cast<int>(id);
        gCells.push_back({ static_cast<uint8_t>(x), static_cast<uint8_t>(z), static_cast<uint8_t>(f), static_cast<uint16_t>(y), id });
    };

    // after every block has been visited: merge and emit
    auto greedyFlush = [&]() {
        if (gCells.empty()) return;
        // bucket the cells by face direction and slice (the layer of blocks the face lies in)
        auto sliceOf = [](const GreedyCell& c) { return c.f < 2 ? c.x : c.f < 4 ? c.y : c.z; };
        std::vector<uint32_t> start(6 * 256 + 1, 0);
        for (const GreedyCell& c : gCells) ++start[c.f * 256 + sliceOf(c) + 1];
        for (size_t i = 1; i < start.size(); ++i) start[i] += start[i - 1];
        std::vector<GreedyCell> sorted(gCells.size());
        { std::vector<uint32_t> fill(start.begin(), start.end() - 1);
          for (const GreedyCell& c : gCells) sorted[fill[c.f * 256 + sliceOf(c)]++] = c; }

        constexpr int A = CHUNK_WIDTH;                 // the in-plane axes: a (always 16 wide) and b (16 or 256)
        std::vector<int32_t> grid(static_cast<size_t>(A) * CHUNK_HEIGHT, -1);
        for (int f = 0; f < 6; ++f) {
            const int aAxis = f < 2 ? 2 : 0;           // x faces: a = z, b = y; y faces: a = x, b = z; z faces: a = x, b = y
            const int bAxis = f < 2 ? 1 : f < 4 ? 2 : 1;
            const int B = (f >= 2 && f < 4) ? CHUNK_WIDTH : CHUNK_HEIGHT;
            for (int s = 0; s < 256; ++s) {
                const uint32_t lo = start[f * 256 + s], hi = start[f * 256 + s + 1];
                if (lo == hi) continue;
                int bMin = B, bMax = -1;
                for (uint32_t i = lo; i < hi; ++i) {
                    const GreedyCell& c = sorted[i];
                    const int pos[3] = { c.x, c.y, c.z };
                    const int a = pos[aAxis], b = pos[bAxis];
                    grid[static_cast<size_t>(b) * A + a] = static_cast<int32_t>(c.attr);
                    bMin = std::min(bMin, b); bMax = std::max(bMax, b);
                }
                for (int b = bMin; b <= bMax; ++b) {
                    for (int a = 0; a < A; ++a) {
                        const int32_t id = grid[static_cast<size_t>(b) * A + a];
                        if (id < 0) continue;
                        int w = 1;
                        while (a + w < A && grid[static_cast<size_t>(b) * A + a + w] == id) ++w;
                        int h = 1;
                        for (; b + h <= bMax; ++h) {
                            bool full = true;
                            for (int k = 0; k < w; ++k) if (grid[static_cast<size_t>(b + h) * A + a + k] != id) { full = false; break; }
                            if (!full) break;
                        }
                        for (int j = 0; j < h; ++j) for (int k = 0; k < w; ++k) grid[static_cast<size_t>(b + j) * A + a + k] = -1;

                        // the quad: the corners of the first cell's face, stretched over w x h cells
                        int base[3] = { 0, 0, 0 };
                        base[f < 2 ? 0 : f < 4 ? 1 : 2] = s;
                        base[aAxis] = a; base[bAxis] = b;
                        float fv[4][3];
                        faceCorners(f, static_cast<float>(base[0]), static_cast<float>(base[1]), static_cast<float>(base[2]),
                                    static_cast<float>(base[1]) + 1.0f, fv);
                        // the picture's two directions follow corners 0->1 (u) and 1->2 (v)
                        int axU = 0, axV = 0;
                        for (int k = 0; k < 3; ++k) {
                            if (std::fabs(fv[1][k] - fv[0][k]) > 0.5f) axU = k;
                            if (std::fabs(fv[2][k] - fv[1][k]) > 0.5f) axV = k;
                        }
                        const float extA = static_cast<float>(w), extB = static_cast<float>(h);
                        const float extU = axU == aAxis ? extA : extB;
                        const float extV = axV == aAxis ? extA : extB;
                        static const float kU[4] = { 0.0f, 1.0f, 1.0f, 0.0f };
                        static const float kV[4] = { 1.0f, 1.0f, 0.0f, 0.0f };
                        const GreedyAttr& at = gAttrs[static_cast<size_t>(id)];
                        Vertex q[4];
                        for (int i = 0; i < 4; ++i) {
                            float p[3] = { fv[i][0], fv[i][1], fv[i][2] };
                            if (p[aAxis] > static_cast<float>(base[aAxis]) + 0.5f) p[aAxis] += extA - 1.0f;
                            if (p[bAxis] > static_cast<float>(base[bAxis]) + 0.5f) p[bAxis] += extB - 1.0f;
                            Vertex v{};
                            v.posX = p[0]; v.posY = p[1]; v.posZ = p[2];
                            v.texCoordX = kU[i] * extU; v.texCoordY = kV[i] * extV;
                            v.tintR = at.tint[0]; v.tintG = at.tint[1]; v.tintB = at.tint[2];
                            v.baseLayer = at.base; v.overlayLayer = at.overlay; v.tintBase = at.tintBase; v.tintOverlay = at.tintOverlay;
                            v.faceShading = at.shade;
                            v.lightSky = at.light[0]; v.lightR = at.light[1]; v.lightG = at.light[2]; v.lightB = at.light[3];
                            v.sunTint = at.sun;
                            q[i] = v;
                        }
                        pushQuad(cpuOpaqueVertices, q);
                        ++statQuads;
                    }
                }
            }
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
        // random_offset: stands a little to one side of its cell
        float shiftX = 0.0f, shiftZ = 0.0f;
        if (prop.randomOffset) {
            const glm::vec3 shift = shape::plantShift(data.chunkX * CHUNK_WIDTH + x, data.chunkZ * CHUNK_WIDTH + z);
            shiftX = shift.x; shiftZ = shift.z;
        }
        const float minX = fx + kPlantInset + shiftX, maxX = fx + 1.0f - kPlantInset + shiftX;
        const float minZ = fz + kPlantInset + shiftZ, maxZ = fz + 1.0f - kPlantInset + shiftZ;
        const float minY = fy, maxY = fy + 1.0f;

        // (not 0: the picture repeats, so the very top edge would show the bottom row - a floating cross over every plant)
        const float topV = 0.03f;
        Vertex p1[4] = {
            makeVertex(minX, minY, minZ, 0.0f, 1.0f, style),
            makeVertex(maxX, minY, maxZ, 1.0f, 1.0f, style),
            makeVertex(maxX, maxY, maxZ, 1.0f, topV, style),
            makeVertex(minX, maxY, minZ, 0.0f, topV, style),
        };
        Vertex p2[4] = {
            makeVertex(minX, minY, maxZ, 0.0f, 1.0f, style),
            makeVertex(maxX, minY, minZ, 1.0f, 1.0f, style),
            makeVertex(maxX, maxY, minZ, 1.0f, topV, style),
            makeVertex(minX, maxY, maxZ, 0.0f, topV, style),
        };

        applyBiomeTint(p1, 4, prop.biomeTint);
        applyBiomeTint(p2, 4, prop.biomeTint);
        lightCell(p1, 4, x, y, z);
        lightCell(p2, 4, x, y, z);
        pushCardBothSides(cpuOpaqueVertices, p1);
        pushCardBothSides(cpuOpaqueVertices, p2);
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
    auto emitSign = [&](int x, int y, int z, const BlockProperty& prop) {
        const bool wall = sign::isWall(prop.pattern), hanging = sign::isHanging(prop.pattern);
        int layer = prop.faces[4].baseLayer;
        for (int f : { 0, 2, 1, 5, 3 }) if (layer < 0) layer = prop.faces[f].baseLayer;
        if (layer < 0) return;
        const uint8_t meta = data.getLocalMetadata(x, y, z);
        const sign::Board b = sign::board(prop.pattern, meta);
        const int chainLayer = hanging && prop.faces[2].baseLayer >= 0 ? prop.faces[2].baseLayer : layer;
        // one box, oriented: centre, its three half-axes, and the picture's area for each face
        auto box = [&](const glm::vec3& c, const glm::vec3& ax, const glm::vec3& ay, const glm::vec3& az,
                       float u0, float v0, float u1, float v1, int picture) {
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
                                       static_cast<float>(picture), -1.0f, 0.0f, 0.0f, shades[f] };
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
        box(b.center, b.right * (b.width * 0.5f), b.up * (b.height * 0.5f), b.normal * (b.thickness * 0.5f),
            0.0f, 0.0f, 1.0f, hanging ? 1.0f : 0.5f, layer);
        if (hanging) {
            const float h = (1.0f - b.height) * 0.5f;
            // two flat chains, crossed so they show from any side: the left three columns of the chain's picture
            for (const float side : { -0.3f, 0.3f }) {
                const glm::vec3 at = glm::vec3(0.5f, b.height + h, 0.5f) + b.right * side;
                box(at, b.right * 0.094f, glm::vec3(0, h, 0), b.normal * 0.002f, 0.0f, 0.0f, 0.1875f, h * 2.0f, chainLayer);
                box(at, b.normal * 0.094f, glm::vec3(0, h, 0), b.right * 0.002f, 0.1875f, 0.0f, 0.375f, h * 2.0f, chainLayer);
            }
            if (prop.pattern == "wall_hanging_sign")
                box(glm::vec3(0.5f, 0.9375f, 0.5f), b.right * 0.5f, glm::vec3(0, 0.0625f, 0), b.normal * 0.125f, 0.0f, 0.0f, 1.0f, 0.25f, layer);
        } else if (!wall) {
            const float h = sign::kPostTop * 0.5f;
            box(glm::vec3(0.5f, h, 0.5f), b.right * (sign::kPostWidth * 0.5f), glm::vec3(0, h, 0),
                b.normal * (sign::kPostWidth * 0.5f), 0.45f, 0.5f, 0.55f, 1.0f, layer);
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
        // Where the shell touches the edge of its cell and the block next door is see-through too (glass, another tank, the
        // liquid in a smeltery), both draw a face on the very same plane and they flicker: pull this side in by a hair.
        glm::vec3 smn = mn, smx = mx;
        constexpr float kEps = 0.003f;
        auto seeThrough = [&](int dx, int dy, int dz) {
            const BlockId nid = data.getBlock(x + dx, y + dy, z + dz);
            if (nid == 0) return false;
            const BlockProperty& np = registry.getBlock(nid);
            return !isOpaqueSolid(np);
        };
        if (smx.x >= 1.0f && seeThrough(1, 0, 0)) smx.x -= kEps;
        if (smn.x <= 0.0f && seeThrough(-1, 0, 0)) smn.x += kEps;
        if (smx.y >= 1.0f && seeThrough(0, 1, 0)) smx.y -= kEps;
        if (smn.y <= 0.0f && seeThrough(0, -1, 0)) smn.y += kEps;
        if (smx.z >= 1.0f && seeThrough(0, 0, 1)) smx.z -= kEps;
        if (smn.z <= 0.0f && seeThrough(0, 0, -1)) smn.z += kEps;
        emitBox(x, y, z, smn, smx, prop, false, true, blended ? cpuTransparentVertices : cpuOpaqueVertices,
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
            // Distant detail, player outdoors (lod 2): a solid face that only looks into air with no sky light (a cave, the
            // inside of a roofed room) can't be seen from out here, so it is not built. Open air at the chunk's edge counts as sky.
            if (lod >= 2 && !renderingWater && !renderProp.isTransparent && light::sky(data.getLight(nx, ny, nz)) == 0) continue;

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
            // texture_variants: this face may show another look of its picture, always the same one here
            if (!renderingWater && !g_LayerVariants.empty()) {
                if (auto it = g_LayerVariants.find(faceProp.baseLayer); it != g_LayerVariants.end()) {
                    uint32_t h = static_cast<uint32_t>(data.chunkX * CHUNK_WIDTH + x) * 73856093u
                               ^ static_cast<uint32_t>(y) * 19349663u
                               ^ static_cast<uint32_t>(data.chunkZ * CHUNK_WIDTH + z) * 83492791u;
                    h ^= h >> 13; h *= 0x5bd1e995u; h ^= h >> 15;
                    const size_t pick = h % (it->second.size() + 1);
                    if (pick > 0) baseLayerF = static_cast<float>(it->second[pick - 1]);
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

            // random_rotation: the picture turned a quarter turn chosen from the block's position (turned faces are not merged below)
            bool rotatedPicture = false;
            if (renderProp.randomRotate && !renderingWater && !turned && randrot::applies(renderProp.randomRotate, f)) {
                const int rt = randrot::turn(data.chunkX * CHUNK_WIDTH + x, y, data.chunkZ * CHUNK_WIDTH + z, f);
                if (rt) {
                    float ru[4], rv[4];
                    for (int i = 0; i < 4; ++i) { ru[i] = q[i].texCoordX; rv[i] = q[i].texCoordY; }
                    randrot::rotateUV(ru, rv, rt);
                    for (int i = 0; i < 4; ++i) { q[i].texCoordX = ru[i]; q[i].texCoordY = rv[i]; }
                    rotatedPicture = true;
                }
            }
            const bool blended = renderProp.isTransparent && !isCutout(renderProp);
            auto& buf = blended ? cpuTransparentVertices : cpuOpaqueVertices;
            if (!renderingWater || renderProp.biomeTint == 2) applyBiomeTint(q, 4, renderProp.biomeTint);
            if (selfProp.pattern == "cube" || renderingWater) lightFace(q, f, x, y, z);
            else lightCell(q, 4, x, y, z);
            // See-through blocks are drawn with the faces turned away culled (WorldRenderer), so
            // a block's far side can't paint over its near one. Liquids keep both sides: their
            // surface shows from underneath too.
            if (!blended && !renderingWater) ++statCubeFaces;
            if (greedyOn && !blended && !renderingWater && !turned && !rotatedPicture && selfProp.pattern == "cube") {
                GreedyAttr ga;
                if (greedyAttrOf(q, ga)) { greedyAdd(f, x, y, z, ga); continue; }
            }
            if (blended && renderingWater) pushDoubleSided(cpuLiquidVertices, q);
            else { pushQuad(buf, q); if (!blended && !renderingWater) ++statQuads; }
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
                    if (!waterlogged) continue;          // (waterlogged: its water below)
                    emitCube(x, y, z, blockId, prop, waterFluid && waterFluid->sourceId != 0 ? registry.getBlock(waterFluid->sourceId) : prop, waterFluid);
                    continue;
                }
                if (waterlogged && sign::isSign(prop.pattern)) {
                    emitSign(x, y, z, prop);
                    emitCube(x, y, z, blockId, prop, waterFluid && waterFluid->sourceId != 0 ? registry.getBlock(waterFluid->sourceId) : prop, waterFluid);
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
                if (sign::isSign(prop.pattern)) {
                    emitSign(x, y, z, prop);
                    continue;
                }
                if (shape::isPartial(prop)) {
                    emitShape(x, y, z, prop);
                    if (!waterlogged) continue;          // (waterlogged: its water below)
                }
                if (isPlantLike(prop)) {
                    if (lod > 0 && !waterlogged) continue;   // distant detail: grass tufts and flowers are too small to see from here
                    if (lod == 0 || waterlogged) emitPlant(x, y, z, prop);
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

    greedyFlush();
    if (renderprof::enabled()) {
        static std::mutex statLock;               // (several worker threads add to the same counters)
        std::lock_guard<std::mutex> hold(statLock);
        auto& k = renderprof::c();
        k.cubeFaces += statCubeFaces; k.quadsOut += statQuads; k.facesDiffer += statDiffer; k.facesWave += statWave;
        k.vertsOut += cpuOpaqueVertices.size() + cpuTransparentVertices.size() + cpuLiquidVertices.size();
    }
    meshReadyForUpload = true;
}

void ChunkMesh::takeMeshData(ChunkMesh& from) {
    cpuOpaqueVertices.swap(from.cpuOpaqueVertices);
    cpuTransparentVertices.swap(from.cpuTransparentVertices);
    cpuLiquidVertices.swap(from.cpuLiquidVertices);
    cpuTintVertices.swap(from.cpuTintVertices);
    cpuMirrors.swap(from.cpuMirrors);
    cpuModelBlocks.swap(from.cpuModelBlocks);
    meshReadyForUpload = true;
}

void ChunkMesh::uploadMesh() {
    if (!meshReadyForUpload) return;

    opaqueVertexCount      = static_cast<int>(cpuOpaqueVertices.size());
    transparentVertexCount = static_cast<int>(cpuTransparentVertices.size());
    liquidVertexCount      = static_cast<int>(cpuLiquidVertices.size());
    tintVertexCount        = static_cast<int>(cpuTintVertices.size());

    // Water, or water together with ice / glass: one list that is drawn sorted (drawBlendSorted)
    blendCpu.clear();
    blendCount = 0;
    // (A chunk whose see-through faces have no water in them is sorted too, when there are several quads and not too many: glass, a portal's light
    // sheet and a ring of glass tiles drawn in the order the mesher met them show the wrong one in front from some sides. A long list is not
    // re-sorted every half block, see drawBlendSorted.)
    const bool glassOnlySortable = liquidVertexCount == 0 && transparentVertexCount > 6 && transparentVertexCount <= 6 * kSortGlassMaxQuads && transparentVertexCount % 6 == 0;
    // (Water on its own is sorted as well: faces drawn in the order the mesher met them blend differently in one chunk
    // than in the next, which showed as a line along the chunk border.)
    const bool waterOnlySortable = transparentVertexCount == 0 && liquidVertexCount > 6 && liquidVertexCount <= 6 * kSortGlassMaxQuads && liquidVertexCount % 6 == 0;
    if ((liquidVertexCount > 0 && transparentVertexCount > 0 && liquidVertexCount % 6 == 0 && transparentVertexCount % 6 == 0) || glassOnlySortable || waterOnlySortable) {
        blendCpu.reserve(cpuLiquidVertices.size() + cpuTransparentVertices.size());
        blendCpu.insert(blendCpu.end(), cpuLiquidVertices.begin(), cpuLiquidVertices.end());
        blendCpu.insert(blendCpu.end(), cpuTransparentVertices.begin(), cpuTransparentVertices.end());
        blendCount = static_cast<int>(blendCpu.size());
        blendEye = glm::vec3(1e9f);        // sorted the first time it is drawn
        uploadBuffer(blend, blendCpu);
    } else {
        std::vector<Vertex>().swap(blendCpu);
    }

    // Opaque geometry of the world's chunks goes into the shared arena (batched drawing); anything else, or a
    // full arena, keeps its own VAO as before.
    chunkarena::drop(*this);
    bool inArena = false;
    if (chunkarena::enabled && batchSlot >= 0) {
        if (cpuOpaqueVertices.empty()) inArena = true;                    // nothing to draw (and nothing to keep)
        else inArena = chunkarena::store(*this, cpuOpaqueVertices);
        if (inArena && opaque.valid()) opaque.release();                  // (was drawn on its own before)
    }
    if (!inArena) uploadBuffer(opaque, cpuOpaqueVertices);
    uploadBuffer(transparent, cpuTransparentVertices);
    if (liquidVertexCount > 0 || liquid.valid()) uploadBuffer(liquid, cpuLiquidVertices);
    if (tintVertexCount > 0 || tint.valid()) uploadBuffer(tint, cpuTintVertices);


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
    if (opaqueVertexCount == 0 || !opaque.valid()) return;   // (arena chunks are drawn by WorldRenderer in one batch)
    opaque.drawTriangles(0, opaqueVertexCount);
}

void ChunkMesh::drawTint() const {
    if (tintVertexCount == 0 || !tint.valid()) return;
    tint.drawTriangles(0, tintVertexCount);
}

void ChunkMesh::drawLiquid() const {
    if (liquidVertexCount == 0 || !liquid.valid()) return;
    liquid.drawTriangles(0, liquidVertexCount);
}

void ChunkMesh::drawTransparent() const {
    if (transparentVertexCount == 0 || !transparent.valid()) return;
    transparent.drawTriangles(0, transparentVertexCount);
}

bool ChunkMesh::drawBlendSorted(const glm::vec3& eyeLocal, bool allowSort) {
    if (blendCount == 0 || !blend.valid()) return false;
    bool sorted = false;
    const glm::vec3 d = eyeLocal - blendEye;
    const bool first = blendEye.x > 1e8f;
    // (a long list - a roofed cavern's sun shafts, a forest's leaves - costs a sort and an upload: it is re-sorted when you have moved a few blocks, not half a block)
    const float moved2 = blendCount > 6 * kSortGlassMaxQuads ? 36.0f : 0.25f;
    if ((first || glm::dot(d, d) > moved2) && (allowSort || first)) {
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
        std::vector<PackedVertex> packed(blendCpu.size());
        for (size_t i = 0; i < blendCpu.size(); ++i) packed[i] = packVertex(blendCpu[i]);
        blend.updateBytes(0, packed.data(), packed.size() * sizeof(PackedVertex));
        blendEye = eyeLocal;
        sorted = true;
    }
    blend.drawTriangles(0, blendCount);
    return sorted;
}
