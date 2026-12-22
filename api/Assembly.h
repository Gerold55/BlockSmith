// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Assemblies: a group of blocks that moves as one thing (a boat, an aircraft, a rocket, a lift, a train).
//
// An assembly is a Region (the blocks, already turned) at a position in a world. It is solid: players, and anything that
// asks World-level collision (stepMovement), stand on it and bump into it; it carries the players standing on it; it is
// drawn by the client like a moving build; and it is one thing in the world's eyes until it is "docked" (its blocks are
// written back into the world) or removed.
//
// It turns in quarter turns (Region::rotated keeps stairs, doors and logs facing the right way) and moves freely in all three directions.
// v2 adds FREE ROTATION: an orientation (any angle about any axis), a pivot it turns about, and a continuous spin (a windmill, a bearing,
// a turntable). While it is turned, collision uses world-aligned boxes cut from its blocks in halves (so a turned block's corners stick
// out by less than a fifth of a block): good enough to stand on, be carried by and be pushed by, not exact. At rest on a quarter turn the
// boxes are exact. See docs/guides/assembly_rotation.md.
//
// This header is the whole core (no graphics, no network): Set holds a world's assemblies, Body is one. The Lua API is
// AssemblyLua.h, the network messages are in Net.cpp (S_ASM_CREATE / S_ASM_POSE / S_ASM_REMOVE), the drawing is in main.cpp.
// A Set lives per world, found by assembly::of(world); a remote world's Set (a joined game) only mirrors what the server sent.

#include "BlockShape.h"
#include "Fluids.h"
#include "Region.h"
#include <glm/glm.hpp>
#include <glm/gtc/quaternion.hpp>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

class World;

namespace assembly {

using shape::Box;

constexpr size_t kMaxCells = 262144;      // (a 64 x 64 x 64 box, as World::kMaxMoveCells)
constexpr size_t kMaxBodies = 64;         // per world
constexpr float  kMaxSpeed = 120.0f;      // blocks per second a body may be asked to move at

// A Region seen as a tiny world, so the engine's own box code (slabs, stairs, doors, chiselled blocks, tall fences) works inside it.
struct RegionWorld {
    const Region& r;
    BlockId getBlockAt(const glm::ivec3& p) const { return r.inside(p.x, p.y, p.z) ? r.ids[r.index(p.x, p.y, p.z)] : 0; }
    uint8_t getMetadataAt(const glm::ivec3& p) const { return r.inside(p.x, p.y, p.z) ? r.metas[r.index(p.x, p.y, p.z)] : 0; }
    const BlockText* getBlockTextAt(const glm::ivec3& p) const {
        if (!r.inside(p.x, p.y, p.z)) return nullptr;
        const auto it = r.texts.find(static_cast<uint32_t>(r.index(p.x, p.y, p.z)));
        return it == r.texts.end() ? nullptr : &it->second;
    }
};

inline bool isFluidBlock(BlockId id) { return FluidRegistry::get().forBlock(id) != nullptr; }

// What a game decides about its assemblies (the engine only provides the mechanism). Each body has its own; Set::defaults is what new ones start with.
struct Rules {
    bool solid = true;             // players and mobs stand on it and bump into it (false: they pass through)
    bool carries = true;           // a player standing on it is carried along (false: it slides out from under them)
    bool pushes = true;            // it pushes players out of its way when it moves into them (false: it passes over/through them)
    bool collides = true;          // it stops on the world's blocks (false: it passes through terrain, a ghost ship)
    float gravity = 0.0f;          // blocks/s^2 pulling it down while it moves by itself (0: none; a game sets planet or ship gravity)
    float drag = 0.0f;             // fraction of its speed lost per second (0: none)
    float maxSpeed = 120.0f;       // blocks/s (never above kMaxSpeed)
};

struct Body {
    uint32_t id = 0;
    Rules rules;                   // what it does (a game's choice)
    std::map<std::string, std::string> data;   // a game's own notes about it (kept with it when saved)
    Region region;                 // the blocks, in the body's own space (turned already), cell (0,0,0) at `pos`
    int turns = 0;                 // quarter turns clockwise applied since it was created (for the API)
    glm::vec3 pos{ 0.0f };         // where its (0,0,0) corner is
    glm::vec3 vel{ 0.0f };         // blocks per second (set by a game, or on a client: the server's)
    float pitch = 0.0f, roll = 0.0f;   // (degrees) how it is tipped: about the world X and Z axes through its centre. Drawn only: it still collides as upright blocks
    float tPitch = 0.0f, tRoll = 0.0f; // (a client) what the server says
    glm::quat orient{ 1.0f, 0.0f, 0.0f, 0.0f };    // free rotation (v2): how the body is turned about its pivot. Collides, carries and pushes
    glm::quat tOrient{ 1.0f, 0.0f, 0.0f, 0.0f };   // (a client) what the server says
    bool hasPivot = false;         // false: it turns about its centre
    glm::vec3 pivot{ 0.0f };       // the point it turns about, in body space (blocks from its corner)
    glm::vec3 spinAxis{ 0.0f, 1.0f, 0.0f };        // (world axis, unit) it spins about this through the pivot...
    float spinRate = 0.0f;         // ...this many degrees per second (0: not spinning). Positive = right-handed about the axis
    float spinClock = 0.0f;        // (server) time since the pose was last sent while spinning
    mutable std::vector<Box> rotCache;   // hull boxes for the present orientation (rebuilt when it changes)
    mutable glm::quat rotCacheQ{ 1.0f, 0.0f, 0.0f, 0.0f };
    mutable bool rotValid = false;
    glm::vec3 target{ 0.0f };      // (a client) where the server says it is: pos eases toward it
    uint32_t revision = 1;         // grows when its blocks change: the network sends them again
    std::string tag;               // a game's label ("boat", "rocket")
    std::vector<Box> hull;         // collision boxes (body space) of the cells with a side open to the air: all a sweep needs
    int solidCells = 0;
    glm::ivec2 anchor{ 0 };        // (drawing) the world column its biome colours are taken from: where it was made
    std::vector<uint16_t> light;   // (drawing) the light around it, a block bigger all round, x-major as World::MoveView::light: full sky

    glm::vec3 size() const { return glm::vec3(region.size); }
    glm::vec3 centre() const { return pos + size() * 0.5f; }

    // ---- free rotation (v2) ----
    bool turned() const { return std::fabs(orient.w) < 0.9999995f; }
    glm::vec3 pivotLocal() const { return hasPivot ? pivot : size() * 0.5f; }
    glm::vec3 pivotWorld() const { return pos + pivotLocal(); }
    glm::vec3 toWorld(const glm::vec3& local) const { return pivotWorld() + orient * (local - pivotLocal()); }       // a point of its blocks, where it is now
    glm::vec3 toLocal(const glm::vec3& world) const { return pivotLocal() + glm::inverse(orient) * (world - pivotWorld()); }
    // how far any of its corners is from the pivot (it stays inside a ball of this size about the pivot while it turns)
    float radius() const {
        const glm::vec3 p = pivotLocal(), s = size();
        float r2 = 0.0f;
        for (int i = 0; i < 8; ++i) { const glm::vec3 c((i & 1) ? s.x : 0.0f, (i & 2) ? s.y : 0.0f, (i & 4) ? s.z : 0.0f); r2 = std::max(r2, glm::dot(c - p, c - p)); }
        return std::sqrt(r2);
    }

    // Rebuilds what is worked out from the blocks (call after the region changes)
    void rebuild() {
        hull.clear();
        rotValid = false;
        solidCells = 0;
        light.assign(static_cast<size_t>(region.size.x + 2) * (region.size.y + 2) * (region.size.z + 2), ChunkData::kFullSky);
        const RegionWorld rw{ region };
        for (int x = 0; x < region.size.x; ++x)
            for (int y = 0; y < region.size.y; ++y)
                for (int z = 0; z < region.size.z; ++z) {
                    const size_t i = region.index(x, y, z);
                    if (region.ids[i] == 0) continue;
                    ++solidCells;
                    const bool open = rw.getBlockAt({ x + 1, y, z }) == 0 || rw.getBlockAt({ x - 1, y, z }) == 0 ||
                                      rw.getBlockAt({ x, y + 1, z }) == 0 || rw.getBlockAt({ x, y - 1, z }) == 0 ||
                                      rw.getBlockAt({ x, y, z + 1 }) == 0 || rw.getBlockAt({ x, y, z - 1 }) == 0 ||
                                      !region.inside(x + 1, y, z) || !region.inside(x - 1, y, z) || !region.inside(x, y + 1, z) ||
                                      !region.inside(x, y - 1, z) || !region.inside(x, y, z + 1) || !region.inside(x, y, z - 1);
                    if (!open) continue;
                    Box bs[shape::kMaxBoxes];
                    const int n = shape::worldBoxes(rw, x, y, z, isFluidBlock, bs);
                    for (int k = 0; k < n; ++k) hull.push_back(bs[k]);
                }
    }

    // Does the world point (wx, wy, wz) lie inside one of its blocks? Gives the cell in body space.
    bool cellAt(float wx, float wy, float wz, glm::ivec3& cell) const {
        const glm::vec3 l = turned() ? toLocal(glm::vec3(wx, wy, wz)) : glm::vec3(wx, wy, wz) - pos;
        const glm::ivec3 c(static_cast<int>(std::floor(l.x)), static_cast<int>(std::floor(l.y)), static_cast<int>(std::floor(l.z)));
        if (!region.inside(c.x, c.y, c.z) || region.ids[region.index(c.x, c.y, c.z)] == 0) return false;
        cell = c;
        return true;
    }
};

// The hull boxes of `b` if it were turned to `q` about its pivot: world-aligned boxes (relative to its `pos`), each block cut in halves
// so the corners of a turned block stick out by little. (Many pieces on a big body: whole boxes are used past 6000 pieces.)
inline void buildRotHull(const Body& b, const glm::quat& q, std::vector<Box>& out) {
    out.clear();
    const glm::mat3 R = glm::mat3_cast(q);
    glm::mat3 A;
    for (int c = 0; c < 3; ++c) for (int r = 0; r < 3; ++r) A[c][r] = std::fabs(R[c][r]);
    const glm::vec3 pv = b.pivotLocal();
    const bool fine = b.hull.size() * 8 <= 6000;
    for (const Box& hb : b.hull) {
        const glm::vec3 ext = hb.mx - hb.mn;
        const int nx = fine ? std::max(1, static_cast<int>(std::ceil(ext.x / 0.5f - 1e-4f))) : 1;
        const int ny = fine ? std::max(1, static_cast<int>(std::ceil(ext.y / 0.5f - 1e-4f))) : 1;
        const int nz = fine ? std::max(1, static_cast<int>(std::ceil(ext.z / 0.5f - 1e-4f))) : 1;
        const glm::vec3 step(ext.x / nx, ext.y / ny, ext.z / nz), half = step * 0.5f;
        for (int ix = 0; ix < nx; ++ix)
            for (int iy = 0; iy < ny; ++iy)
                for (int iz = 0; iz < nz; ++iz) {
                    const glm::vec3 c = hb.mn + glm::vec3((ix + 0.5f) * step.x, (iy + 0.5f) * step.y, (iz + 0.5f) * step.z);
                    const glm::vec3 wc = pv + R * (c - pv);
                    const glm::vec3 hw = A * half;
                    out.push_back({ wc - hw, wc + hw });
                }
    }
}

// The boxes that are `b` right now (relative to its pos): its blocks' own, or the turned ones
inline const std::vector<Box>& hullOf(const Body& b) {
    if (!b.turned()) return b.hull;
    if (!b.rotValid || b.rotCacheQ != b.orient) { buildRotHull(b, b.orient, b.rotCache); b.rotCacheQ = b.orient; b.rotValid = true; }
    return b.rotCache;
}

// Orientation from angles in degrees: yaw clockwise seen from above (as the quarter turns count) about Y, then pitch about X, then roll about Z (as tilt)
inline glm::quat quatFromAngles(float yaw, float pitch, float roll) {
    const glm::quat qy = glm::angleAxis(glm::radians(-yaw), glm::vec3(0, 1, 0));
    const glm::quat qx = glm::angleAxis(glm::radians(pitch), glm::vec3(1, 0, 0));
    const glm::quat qz = glm::angleAxis(glm::radians(roll), glm::vec3(0, 0, 1));
    return glm::normalize(qy * qx * qz);
}
// ...and back (yaw, pitch, roll in degrees; pitch within -90..90, yaw and roll within -180..180)
inline void anglesFromQuat(const glm::quat& q, float& yaw, float& pitch, float& roll) {
    const glm::mat3 R = glm::mat3_cast(q);          // R = Ry(-yaw) Rx(pitch) Rz(roll); R[col][row]
    const float sp = std::clamp(-R[2][1], -1.0f, 1.0f);   // element (row 1, col 2) = -sin(pitch)
    const float p = std::asin(sp);
    float y, r;
    if (std::fabs(sp) < 0.99999f) { y = std::atan2(R[2][0], R[2][2]); r = std::atan2(R[0][1], R[1][1]); }
    else { y = std::atan2(-R[0][2], R[0][0]); r = 0.0f; }
    yaw = -glm::degrees(y); pitch = glm::degrees(p); roll = glm::degrees(r);
}
// Is it turned level (no pitch, no roll) by a whole number of quarter turns, within `tol` degrees? Gives the quarter turns clockwise.
inline bool isQuarterTurns(const glm::quat& q, float tolDeg, int& quarter) {
    float y, p, r;
    anglesFromQuat(q, y, p, r);
    if (std::fabs(p) > tolDeg || std::fabs(r) > tolDeg) return false;
    const float k = std::round(y / 90.0f);
    if (std::fabs(y - k * 90.0f) > tolDeg) return false;
    quarter = ((static_cast<int>(k) % 4) + 4) % 4;
    return true;
}

// Where `b` would be if it were at `p`: do any of its hull boxes overlap a solid box of the world? (Touching is fine.)
template <class WorldT>
bool overlapsBoxes(const WorldT& world, const std::vector<Box>& boxes, const glm::vec3& p, glm::ivec3* where = nullptr) {
    constexpr float kEps = 0.003f;
    for (const Box& hb : boxes) {
        const glm::vec3 mn = hb.mn + p, mx = hb.mx + p;
        for (int x = static_cast<int>(std::floor(mn.x + kEps)); x <= static_cast<int>(std::floor(mx.x - kEps)); ++x)
            for (int y = static_cast<int>(std::floor(mn.y + kEps)); y <= static_cast<int>(std::floor(mx.y - kEps)); ++y)
                for (int z = static_cast<int>(std::floor(mn.z + kEps)); z <= static_cast<int>(std::floor(mx.z - kEps)); ++z) {
                    Box wb[shape::kMaxBoxes];
                    const int n = shape::worldBoxes(world, x, y, z, isFluidBlock, wb);
                    for (int k = 0; k < n; ++k) {
                        if (mn.x + kEps < wb[k].mx.x && mx.x - kEps > wb[k].mn.x && mn.y + kEps < wb[k].mx.y && mx.y - kEps > wb[k].mn.y &&
                            mn.z + kEps < wb[k].mx.z && mx.z - kEps > wb[k].mn.z) {
                            if (where) *where = glm::ivec3(x, y, z);
                            return true;
                        }
                    }
                }
    }
    return false;
}
template <class WorldT>
bool overlapsWorld(const WorldT& world, const Body& b, const glm::vec3& p, glm::ivec3* where = nullptr) { return overlapsBoxes(world, hullOf(b), p, where); }

// How far `b` (at `p`) can move along one axis (0 x, 1 y, 2 z) by `d` before a hull box meets a solid box of the world.
// Returns the allowed move (same sign, smaller or equal); `hit` = it was cut short.
template <class WorldT>
float sweepAxis(const WorldT& world, const Body& b, const glm::vec3& p, int axis, float d, bool& hit) {
    hit = false;
    if (d == 0.0f) return 0.0f;
    constexpr float kEps = 0.003f;
    float allowed = d;
    for (const Box& hb : hullOf(b)) {
        glm::vec3 mn = hb.mn + p, mx = hb.mx + p;
        float lo[3] = { mn.x + kEps, mn.y + kEps, mn.z + kEps }, hi[3] = { mx.x - kEps, mx.y - kEps, mx.z - kEps };
        const float bmn[3] = { mn.x, mn.y, mn.z }, bmx[3] = { mx.x, mx.y, mx.z };
        lo[axis] = d > 0.0f ? bmx[axis] - kEps : bmn[axis] + d;
        hi[axis] = d > 0.0f ? bmx[axis] + d : bmn[axis] + kEps;
        for (int x = static_cast<int>(std::floor(lo[0])); x <= static_cast<int>(std::floor(hi[0])); ++x)
            for (int y = static_cast<int>(std::floor(lo[1])); y <= static_cast<int>(std::floor(hi[1])); ++y)
                for (int z = static_cast<int>(std::floor(lo[2])); z <= static_cast<int>(std::floor(hi[2])); ++z) {
                    Box wb[shape::kMaxBoxes];
                    const int n = shape::worldBoxes(world, x, y, z, isFluidBlock, wb);
                    for (int k = 0; k < n; ++k) {
                        const float wmn[3] = { wb[k].mn.x, wb[k].mn.y, wb[k].mn.z }, wmx[3] = { wb[k].mx.x, wb[k].mx.y, wb[k].mx.z };
                        bool across = true;
                        for (int a = 0; a < 3 && across; ++a)
                            if (a != axis) across = bmn[a] + kEps < wmx[a] && bmx[a] - kEps > wmn[a];
                        if (!across) continue;
                        if (d > 0.0f) {
                            const float gap = wmn[axis] - bmx[axis];
                            if (gap < -kEps) continue;                 // already inside it: free to leave
                            const float stop = std::max(0.0f, gap);
                            if (stop < allowed) { allowed = stop; hit = true; }
                        } else {
                            const float gap = bmn[axis] - wmx[axis];
                            if (gap < -kEps) continue;
                            const float stop = -std::max(0.0f, gap);
                            if (stop > allowed) { allowed = stop; hit = true; }
                        }
                    }
                }
    }
    return allowed;
}

struct MoveResult {
    glm::vec3 moved{ 0.0f };
    bool blocked[3] = { false, false, false };
};

struct Event {                     // what happened to a body: a game listens through assembly.poll / lualib/assembly_events.lua
    std::string kind;              // "created" "removed" "docked" "blocked"
    uint32_t id = 0;
    int axis = -1;                 // blocked: 0 x, 1 y, 2 z
};

class Set {
public:
    bool remote = false;           // a joined game's copy: shows what the server says, decides nothing
    Rules defaults;                // what a new body starts with
    void note(const char* kind, uint32_t id, int axis = -1) { if (!remote && m_events.size() < 2048) m_events.push_back({ kind, id, axis }); }
    std::vector<Event> takeEvents() { std::vector<Event> v; v.swap(m_events); return v; }
    void resend(Body& b) { ++b.revision; m_changed.push_back(b.id); }   // its rules changed: a joined game needs to hear

    Body* get(uint32_t id) {
        for (auto& b : m_bodies) if (b->id == id) return b.get();
        return nullptr;
    }
    const Body* get(uint32_t id) const {
        for (const auto& b : m_bodies) if (b->id == id) return b.get();
        return nullptr;
    }
    const std::vector<std::unique_ptr<Body>>& all() const { return m_bodies; }
    size_t size() const { return m_bodies.size(); }
    bool pushes() const { for (const auto& b : m_bodies) if (b->rules.solid && b->rules.pushes) return true; return false; }

    // A new body. `id` 0 = pick one (the server); a remote copy is made with the server's id.
    Body* create(Region region, const glm::vec3& pos, std::string& why, uint32_t id = 0) {
        if (!region.valid()) { why = "the structure is not valid"; return nullptr; }
        if (region.cells() > kMaxCells) { why = "too big for an assembly (" + std::to_string(kMaxCells) + " blocks at most)"; return nullptr; }
        if (m_bodies.size() >= kMaxBodies) { why = "too many assemblies in this world"; return nullptr; }
        if (!std::isfinite(pos.x + pos.y + pos.z)) { why = "that position is not a number"; return nullptr; }
        if (id != 0 && get(id)) { why = "that id is taken"; return nullptr; }
        auto b = std::make_unique<Body>();
        b->id = id ? id : m_next++;
        b->rules = defaults;
        if (id >= m_next) m_next = id + 1;
        b->region = std::move(region);
        b->pos = b->target = pos;
        b->anchor = glm::ivec2(static_cast<int>(std::floor(pos.x)), static_cast<int>(std::floor(pos.z)));
        b->rebuild();
        m_bodies.push_back(std::move(b));
        m_created.push_back(m_bodies.back()->id);
        note("created", m_bodies.back()->id);
        return m_bodies.back().get();
    }

    bool remove(uint32_t id) {
        for (size_t i = 0; i < m_bodies.size(); ++i)
            if (m_bodies[i]->id == id) {
                m_bodies.erase(m_bodies.begin() + i);
                m_removed.push_back(id);
                note("removed", id);
                return true;
            }
        return false;
    }
    void clear() {
        for (const auto& b : m_bodies) m_removed.push_back(b->id);
        m_bodies.clear();
    }

    // Tips it (degrees; drawn only). A joined game eases to it.
    void tilt(Body& b, float pitchDeg, float rollDeg) {
        b.pitch = b.tPitch = std::clamp(pitchDeg, -180.0f, 180.0f);
        b.roll = b.tRoll = std::clamp(rollDeg, -180.0f, 180.0f);
        m_posed.push_back(b.id);
    }

    // ---- Free rotation (v2) ----
    // Turns it to the orientation `q` about its pivot if it fits there (force: whatever is in the way). A joined game eases to it.
    template <class WorldT>
    bool setOrientation(const WorldT& world, Body& b, const glm::quat& q, bool force, std::string& why) {
        const glm::quat nq = glm::normalize(q);
        if (!(std::isfinite(nq.w + nq.x + nq.y + nq.z))) { why = "that turn is not a number"; return false; }
        if (!force && b.rules.collides) {
            Body t;
            t.region.size = b.region.size; t.hull = b.hull; t.hasPivot = b.hasPivot; t.pivot = b.pivot; t.orient = nq;
            std::vector<Box> boxes;
            if (std::fabs(nq.w) < 0.9999995f) buildRotHull(t, nq, boxes); else boxes = b.hull;
            glm::ivec3 where;
            if (overlapsBoxes(world, boxes, b.pos, &where)) { why = "no room to turn: something solid is at " + std::to_string(where.x) + ", " + std::to_string(where.y) + ", " + std::to_string(where.z); return false; }
        }
        b.orient = b.tOrient = nq;
        b.rotValid = false;
        m_posed.push_back(b.id);
        m_snap.push_back(b.id);
        return true;
    }
    // Moves the pivot (body space) and keeps the picture where it was, so changing it never makes the body jump
    void setPivot(Body& b, const glm::vec3* p) {
        const glm::vec3 oldP = b.pivotLocal();
        const glm::vec3 newP = p ? *p : b.size() * 0.5f;
        const glm::mat3 R = glm::mat3_cast(b.orient);
        b.pos += (oldP - newP) + R * (newP - oldP);
        b.target = b.pos;
        b.hasPivot = p != nullptr;
        if (p) b.pivot = *p;
        b.rotValid = false;
        m_posed.push_back(b.id);
        m_snap.push_back(b.id);
    }
    // Spins it: degrees per second about the world axis (x, y, z) through the pivot (0 stops it). A joined game keeps it turning on its own.
    void setSpin(Body& b, const glm::vec3& axis, float degPerSec) {
        const float len = glm::length(axis);
        if (len > 1e-6f) b.spinAxis = axis / len;
        b.spinRate = len > 1e-6f ? std::clamp(degPerSec, -3600.0f, 3600.0f) : 0.0f;
        b.spinClock = 0.0f;
        m_posed.push_back(b.id);
    }

    // The blocks of a body changed
    void touch(Body& b) { b.rebuild(); ++b.revision; m_changed.push_back(b.id); }

    // ---- Collision: boxes of every body in one world cell, for stepMovement and anyone who asks. ----
    int collect(int x, int y, int z, Box* out, int room) const {
        if (m_bodies.empty() || room <= 0) return 0;
        int n = 0;
        const float cx0 = static_cast<float>(x), cy0 = static_cast<float>(y), cz0 = static_cast<float>(z);
        for (const auto& bp : m_bodies) {
            const Body& b = *bp;
            if (!b.rules.solid) continue;
            if (b.turned()) {                                           // free rotation: the cut-up boxes, in a ball about the pivot
                const glm::vec3 pw = b.pivotWorld();
                const float r = b.radius();
                if (cx0 + 1.0f <= pw.x - r || cx0 >= pw.x + r || cy0 + 1.0f <= pw.y - r || cy0 >= pw.y + r || cz0 + 1.0f <= pw.z - r || cz0 >= pw.z + r) continue;
                for (const Box& rb : hullOf(b)) {
                    const glm::vec3 wmn = rb.mn + b.pos, wmx = rb.mx + b.pos;
                    if (cx0 + 1.0f <= wmn.x || cx0 >= wmx.x || cy0 + 1.0f <= wmn.y || cy0 >= wmx.y || cz0 + 1.0f <= wmn.z || cz0 >= wmx.z) continue;
                    if (n < room) out[n++] = { wmn, wmx };
                }
                continue;
            }
            const glm::vec3 mn = b.pos, mx = b.pos + b.size();
            if (cx0 + 1.0f <= mn.x || cx0 >= mx.x || cy0 + 1.0f <= mn.y || cy0 >= mx.y || cz0 + 1.0f <= mn.z || cz0 >= mx.z) continue;
            const RegionWorld rw{ b.region };
            const glm::vec3 l0 = glm::vec3(cx0, cy0, cz0) - b.pos;
            for (int lx = static_cast<int>(std::floor(l0.x)); lx <= static_cast<int>(std::floor(l0.x + 1.0f - 1e-4f)); ++lx)
                for (int ly = static_cast<int>(std::floor(l0.y)); ly <= static_cast<int>(std::floor(l0.y + 1.0f - 1e-4f)); ++ly)
                    for (int lz = static_cast<int>(std::floor(l0.z)); lz <= static_cast<int>(std::floor(l0.z + 1.0f - 1e-4f)); ++lz) {
                        if (!b.region.inside(lx, ly, lz) || b.region.ids[b.region.index(lx, ly, lz)] == 0) continue;
                        Box bs[shape::kMaxBoxes];
                        const int k = shape::worldBoxes(rw, lx, ly, lz, isFluidBlock, bs);
                        for (int i = 0; i < k && n < room; ++i) out[n++] = { bs[i].mn + b.pos, bs[i].mx + b.pos };
                    }
        }
        return n;
    }

    // The body (if any) a player standing with `feet` at (x, y, z) and the given half width is standing on
    uint32_t supporting(const glm::vec3& feet, float halfWidth) const {
        for (const auto& bp : m_bodies) {
            const Body& b = *bp;
            if (!b.rules.solid) continue;
            glm::vec3 mn = b.pos, mx = b.pos + b.size();
            if (b.turned()) { const glm::vec3 pw = b.pivotWorld(); const float r = b.radius(); mn = pw - glm::vec3(r); mx = pw + glm::vec3(r); }
            if (feet.x + halfWidth <= mn.x || feet.x - halfWidth >= mx.x || feet.z + halfWidth <= mn.z || feet.z - halfWidth >= mx.z) continue;
            if (feet.y < mn.y - 0.1f || feet.y > mx.y + 0.2f) continue;
            for (const Box& hb : hullOf(b)) {
                const glm::vec3 bmn = hb.mn + b.pos, bmx = hb.mx + b.pos;
                if (feet.x + halfWidth > bmn.x && feet.x - halfWidth < bmx.x && feet.z + halfWidth > bmn.z && feet.z - halfWidth < bmx.z &&
                    std::fabs(feet.y - bmx.y) < 0.06f)
                    return b.id;
            }
        }
        return 0;
    }

    // ---- Moving (where the world runs) ----
    template <class WorldT>
    MoveResult move(const WorldT& world, Body& b, glm::vec3 delta) {
        MoveResult r;
        if (!b.rules.collides) { r.moved = delta; b.pos += delta; if (delta != glm::vec3(0.0f)) m_posed.push_back(b.id); return r; }     // a ghost: nothing stops it
        for (int axis = 0; axis < 3; ++axis) {
            bool hit = false;
            const float d = sweepAxis(world, b, b.pos + r.moved, axis, delta[axis], hit);
            r.moved[axis] = d;
            r.blocked[axis] = hit;
        }
        b.pos += r.moved;
        if (r.moved != glm::vec3(0.0f)) m_posed.push_back(b.id);
        return r;
    }

    // Puts it at `p` if it fits there
    template <class WorldT>
    bool teleport(const WorldT& world, Body& b, const glm::vec3& p, std::string& why) {
        if (!std::isfinite(p.x + p.y + p.z)) { why = "that position is not a number"; return false; }
        glm::ivec3 where;
        if (b.rules.collides && overlapsWorld(world, b, p, &where)) { why = "something solid is in the way at " + std::to_string(where.x) + ", " + std::to_string(where.y) + ", " + std::to_string(where.z); return false; }
        b.pos = b.target = p;
        m_posed.push_back(b.id);
        m_snap.push_back(b.id);
        return true;
    }

    // Turns it by quarter turns clockwise (seen from above) about its own centre, if it still fits
    template <class WorldT>
    bool rotate(const WorldT& world, Body& b, int quarterTurns, std::string& why) {
        const int q = ((quarterTurns % 4) + 4) % 4;
        if (q == 0) return true;
        if (b.turned() || b.spinRate != 0.0f) { why = "it is turned freely: set_rotation(0, 0, 0) and stop its spin first (quarter turns are for resting bodies)"; return false; }
        Body t;
        t.region = b.region.rotated(q);
        t.rebuild();
        const glm::vec3 c = b.centre();
        const glm::vec3 np(c.x - t.size().x * 0.5f, b.pos.y, c.z - t.size().z * 0.5f);
        glm::ivec3 where;
        if (overlapsWorld(world, t, np, &where)) { why = "no room to turn: something solid is at " + std::to_string(where.x) + ", " + std::to_string(where.y) + ", " + std::to_string(where.z); return false; }
        b.region = std::move(t.region);
        b.hull = std::move(t.hull);
        b.solidCells = t.solidCells;
        b.pos = b.target = np;
        b.turns = (b.turns + q) % 4;
        ++b.revision;
        m_changed.push_back(b.id);
        m_snap.push_back(b.id);
        return true;
    }

    // Moves every body by its velocity (the server's tick). A body stops on the axes it hits something.
    template <class WorldT>
    void step(const WorldT& world, float dt) {
        if (remote || dt <= 0.0f) return;
        dt = std::min(dt, 0.1f);
        for (auto& bp : m_bodies) {
            Body& b = *bp;
            if (b.spinRate != 0.0f) {
                const glm::quat nq = glm::normalize(glm::angleAxis(glm::radians(b.spinRate * dt), b.spinAxis) * b.orient);
                std::vector<Box> boxes;
                Body t; t.region.size = b.region.size; t.hull = b.hull; t.hasPivot = b.hasPivot; t.pivot = b.pivot; t.orient = nq;
                buildRotHull(t, nq, boxes);
                glm::ivec3 where;
                if (b.rules.collides && overlapsBoxes(world, boxes, b.pos, &where)) {
                    b.spinRate = 0.0f; m_posed.push_back(b.id); note("blocked", b.id, 3);        // stalled against the world: stops
                } else {
                    b.orient = b.tOrient = nq; b.rotValid = false;
                    b.spinClock += dt;
                    if (b.spinClock >= 1.0f) { b.spinClock = 0.0f; m_posed.push_back(b.id); }   // a joined game turns it itself: a pose a second keeps it true
                }
            }
            if (b.vel == glm::vec3(0.0f) && b.rules.gravity == 0.0f) continue;
            b.vel.y -= b.rules.gravity * dt;
            if (b.rules.drag > 0.0f) b.vel *= std::max(0.0f, 1.0f - b.rules.drag * dt);
            const float cap = std::min(b.rules.maxSpeed, kMaxSpeed), len = glm::length(b.vel);
            if (len > cap && len > 0.0f) b.vel *= cap / len;
            if (b.vel == glm::vec3(0.0f)) continue;
            const MoveResult r = move(world, b, b.vel * dt);
            for (int a = 0; a < 3; ++a)
                if (r.blocked[a]) { if (std::fabs(b.vel[a]) > 0.5f) note("blocked", b.id, a); b.vel[a] = 0.0f; }
        }
    }

    // (a joined game) ease toward the server's pose, a little ahead by its velocity; riders are carried by what this moves
    void smooth(float dt) {
        for (auto& bp : m_bodies) {
            Body& b = *bp;
            b.target += b.vel * dt;
            const glm::vec3 diff = b.target - b.pos;
            if (glm::dot(diff, diff) > 64.0f) b.pos = b.target;                  // far off (a teleport): snap
            else b.pos += diff * std::min(1.0f, dt * 12.0f);
            b.pitch += (b.tPitch - b.pitch) * std::min(1.0f, dt * 10.0f);
            b.roll += (b.tRoll - b.roll) * std::min(1.0f, dt * 10.0f);
            if (b.spinRate != 0.0f) {                                              // it keeps turning on its own between poses...
                const glm::quat dq = glm::angleAxis(glm::radians(b.spinRate * dt), b.spinAxis);
                b.tOrient = glm::normalize(dq * b.tOrient);
                b.orient = glm::normalize(dq * b.orient);
            }
            if (b.orient != b.tOrient) {                                           // ...and eases toward the server's word
                glm::quat q = glm::slerp(b.orient, b.tOrient, std::min(1.0f, dt * 10.0f));
                if (glm::dot(q, b.tOrient) > 0.99999f) q = b.tOrient;
                b.orient = glm::normalize(q);
            }
            b.rotValid = false;
        }
    }

    // ---- What the network needs to know (the server sends these) ----
    std::vector<uint32_t> takeCreated() { std::vector<uint32_t> v; v.swap(m_created); return v; }
    std::vector<uint32_t> takeRemoved() { std::vector<uint32_t> v; v.swap(m_removed); return v; }
    std::vector<uint32_t> takeChanged() { std::vector<uint32_t> v; v.swap(m_changed); return v; }     // blocks changed: send again
    std::vector<uint32_t> takePosed() {
        std::vector<uint32_t> v;
        v.swap(m_posed);
        std::sort(v.begin(), v.end());
        v.erase(std::unique(v.begin(), v.end()), v.end());
        return v;
    }
    std::vector<uint32_t> takeSnaps() { std::vector<uint32_t> v; v.swap(m_snap); return v; }          // teleported: do not ease

private:
    std::vector<std::unique_ptr<Body>> m_bodies;
    uint32_t m_next = 1;
    std::vector<uint32_t> m_created, m_removed, m_changed, m_posed, m_snap;
    std::vector<Event> m_events;
};

// One Set per world (a dimension's world has its own). `of` makes it; `peek` only looks (null when the world has no assemblies,
// which is nearly always: the collision code asks on every cell, so it must cost next to nothing).
inline std::unordered_map<const void*, std::unique_ptr<Set>>& registry() {
    static std::unordered_map<const void*, std::unique_ptr<Set>> sets;
    return sets;
}
inline Set& of(const void* world) {
    auto& s = registry()[world];
    if (!s) s = std::make_unique<Set>();
    return *s;
}
inline const Set* peek(const void* world) {
    auto& r = registry();
    if (r.empty()) return nullptr;
    const auto it = r.find(world);
    return (it == r.end() || it->second->size() == 0) ? nullptr : it->second.get();
}
// ---- on the wire: twelve numbers after the tilt in S_ASM_CREATE and S_ASM_POSE (the server writes them, a joined game reads them) ----
constexpr int kTurnFloats = 12;
inline void turnToWire(const Body& b, float out[kTurnFloats]) {
    out[0] = b.orient.w; out[1] = b.orient.x; out[2] = b.orient.y; out[3] = b.orient.z;
    out[4] = b.pivot.x; out[5] = b.pivot.y; out[6] = b.pivot.z; out[7] = b.hasPivot ? 1.0f : 0.0f;
    out[8] = b.spinAxis.x; out[9] = b.spinAxis.y; out[10] = b.spinAxis.z; out[11] = b.spinRate;
}
inline void turnFromWire(Body& b, const float in[kTurnFloats], bool snap) {
    glm::quat q(in[0], in[1], in[2], in[3]);
    if (!(std::isfinite(q.w + q.x + q.y + q.z)) || glm::dot(q, q) < 1e-6f) q = glm::quat(1.0f, 0.0f, 0.0f, 0.0f);
    q = glm::normalize(q);
    b.tOrient = q;
    b.hasPivot = in[7] > 0.5f; b.pivot = glm::vec3(in[4], in[5], in[6]);
    const glm::vec3 ax(in[8], in[9], in[10]);
    b.spinAxis = glm::length(ax) > 1e-6f ? glm::normalize(ax) : glm::vec3(0.0f, 1.0f, 0.0f);
    b.spinRate = in[11];
    if (snap || (glm::dot(b.orient, q) < 0.5f)) b.orient = q;     // (a teleport, or far off: no easing)
    b.rotValid = false;
}

// A world is going away (or its address may be reused): forget its assemblies
inline void drop(const void* world) { registry().erase(world); }

}  // namespace assembly
