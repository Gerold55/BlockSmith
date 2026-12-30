// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Dimensions.h"
#include "Vfs.h"   // v44: the game pack
// Entities.cpp: see Entities.h
#include "Entities.h"
#include "World.h"
#include "Block.h"
#include "Fluids.h"
#include "DoorShape.h"
#include "BlockShape.h"
#include "Light.h"
#include "Types.h"

#include <algorithm>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <queue>
#include <unordered_map>

namespace fs = vfsfs;   // (Vfs.h: sees the game pack too)

namespace {

// A block's collision boxes (world coordinates); none = nothing to bump into. Slabs, stairs and
// doors are their parts (BlockShape.h), the same as for players.
int solidBoxes(const World& world, int x, int y, int z, shape::Box out[shape::kMaxBoxes]) {
    if (!world.inHeight(y)) return 0;
    return shape::worldBoxes(world, x, y, z, [](BlockId id) { return FluidRegistry::get().forBlock(id) != nullptr; }, out);

}

// How far the box [mn, mx] can move along `axis` by `d` before touching a block. Boxes it
// already overlaps are ignored, so something stuck inside a block can still get out.
float sweep(const World& world, const glm::vec3& mn, const glm::vec3& mx, int axis, float d) {
    if (d == 0.0f) return 0.0f;
    constexpr float kEps = 1e-4f;
    glm::vec3 lo = mn, hi = mx;
    if (d > 0.0f) hi[axis] += d; else lo[axis] += d;
    float allowed = d;
    for (int x = static_cast<int>(std::floor(lo.x)); x <= static_cast<int>(std::floor(hi.x - kEps)); ++x) {
        for (int y = static_cast<int>(std::floor(lo.y)); y <= static_cast<int>(std::floor(hi.y - kEps)); ++y) {
            for (int z = static_cast<int>(std::floor(lo.z)); z <= static_cast<int>(std::floor(hi.z - kEps)); ++z) {
                shape::Box bs[shape::kMaxBoxes];
                const int nb = solidBoxes(world, x, y, z, bs);
                for (int bi = 0; bi < nb; ++bi) {
                    const glm::vec3 bmn = bs[bi].mn, bmx = bs[bi].mx;
                    bool across = true;
                    for (int k = 0; k < 3 && across; ++k) {
                        if (k == axis) continue;
                        across = mn[k] < bmx[k] - kEps && mx[k] > bmn[k] + kEps;
                    }
                    if (!across) continue;
                    if (d > 0.0f) {
                        if (bmn[axis] < mx[axis] - kEps) continue;             // already inside it
                        allowed = std::min(allowed, std::max(0.0f, bmn[axis] - mx[axis] - (axis == 1 ? 0.0f : kEps)));
                    } else {
                        if (bmx[axis] > mn[axis] + kEps) continue;
                        allowed = std::max(allowed, std::min(0.0f, bmx[axis] - mn[axis] + (axis == 1 ? 0.0f : kEps)));
                    }
                }
            }
        }
    }
    return allowed;
}

bool boxFree(const World& world, const glm::vec3& mn, const glm::vec3& mx) {
    for (int x = static_cast<int>(std::floor(mn.x)); x <= static_cast<int>(std::floor(mx.x - 1e-4f)); ++x)
        for (int y = static_cast<int>(std::floor(mn.y)); y <= static_cast<int>(std::floor(mx.y - 1e-4f)); ++y)
            for (int z = static_cast<int>(std::floor(mn.z)); z <= static_cast<int>(std::floor(mx.z - 1e-4f)); ++z) {
                shape::Box bs[shape::kMaxBoxes];
                const int nb = solidBoxes(world, x, y, z, bs);
                for (int bi = 0; bi < nb; ++bi) {
                    const glm::vec3 bmn = bs[bi].mn, bmx = bs[bi].mx;
                    if (mn.x < bmx.x && mx.x > bmn.x && mn.y < bmx.y && mx.y > bmn.y && mn.z < bmx.z && mx.z > bmn.z) return false;
                }
            }
    return true;
}

// ---- Finding the way: what a body can be in, and stand on ----
int bodyCells(float height) { return std::max(1, static_cast<int>(std::ceil(height - 0.01f))); }

bool dangerousBlock(BlockId id) {

    if (id == 0) return false;
    if (const FluidDef* f = FluidRegistry::get().forBlock(id)) {
        return f->name.find("lava") != std::string::npos || !f->swimmable;
    }
    const std::string& n = BlockRegistry::getInstance().getBlock(id).name;
    return n.find("lava") != std::string::npos || n.find("fire") != std::string::npos ||
           n.find("cactus") != std::string::npos || BlockRegistry::getInstance().getBlock(id).hazard;
}

// Can a body be in this cell? (air, plants, water - not solid blocks, not lava)
// while a path is being planned for a mob that opens things: what it may go through
thread_local const std::unordered_set<uint16_t>* g_pathThrough = nullptr;

bool passable(const World& world, int x, int y, int z) {
    if (!world.inHeight(y)) return false;
    if (!world.isLoaded({x, y, z})) return false;
    const BlockId id = world.getBlockAt({x, y, z});

    if (id == 0) return true;
    if (g_pathThrough && g_pathThrough->count(static_cast<uint16_t>(id))) return true;
    if (dangerousBlock(id)) return false;
    if (FluidRegistry::get().forBlock(id)) return true;
    return !BlockRegistry::getInstance().getBlock(id).isWalkable;
}

bool columnClear(const World& world, int x, int y, int z, int cells) {
    for (int k = 0; k < cells; ++k) if (!passable(world, x, y + k, z)) return false;
    return true;
}

bool isWaterAt(const World& world, int x, int y, int z) {
    const BlockId id = world.getBlockAt({x, y, z});

    const FluidDef* f = FluidRegistry::get().cell(id, world.getMetadataAt({x, y, z})).fluid;     // (waterlogged too)
    return f && !dangerousBlock(id);
}

int64_t cellKey(int x, int y, int z) {
    return (static_cast<int64_t>(x) & 0x1FFFFF) | ((static_cast<int64_t>(z) & 0x1FFFFF) << 21) |
           ((static_cast<int64_t>(y) & 0x3FFFF) << 42);
}

std::string escapeField(const std::string& s) {
    std::string out;
    for (char c : s) {
        if (c == '\\') out += "\\\\";
        else if (c == '\t') out += "\\t";
        else if (c == '\n') out += "\\n";
        else if (c == '\r') out += "\\r";
        else out += c;
    }
    return out;
}
std::string unescapeField(const std::string& s) {
    std::string out;
    for (size_t i = 0; i < s.size(); ++i) {
        if (s[i] == '\\' && i + 1 < s.size()) {
            const char n = s[++i];
            out += n == 't' ? '\t' : n == 'n' ? '\n' : n == 'r' ? '\r' : n;
        } else {
            out += s[i];
        }
    }
    return out;
}

// which way, and how fast, the fluid in this cell carries a body: downhill along its levels
glm::vec3 fluidPush(const World& world, const glm::ivec3& at) {
    auto& fluids = FluidRegistry::get();
    const FluidCell here = fluids.cell(world.getBlockAt(at), world.getMetadataAt(at));
    if (!here.fluid) return glm::vec3(0.0f);
    float speed = here.fluid->push;
    if (const auto it = here.fluid->pushIn.find(dims::current()); it != here.fluid->pushIn.end()) speed = it->second;
    if (speed <= 0.0f) return glm::vec3(0.0f);
    const int level = here.falling ? 0 : here.level;
    glm::vec2 dir(0.0f);
    const glm::ivec3 sides[4] = {{1, 0, 0}, {-1, 0, 0}, {0, 0, 1}, {0, 0, -1}};
    for (const glm::ivec3& s : sides) {
        const glm::ivec3 n = at + s;
        const BlockId id = world.getBlockAt(n);
        const FluidCell there = fluids.cell(id, world.getMetadataAt(n));
        float drop = 0.0f;
        if (there.fluid == here.fluid) drop = static_cast<float>((there.falling ? 0 : there.level) - level);
        else if (id == 0) {                              // over an edge: towards the fall
            const glm::ivec3 under = n + glm::ivec3(0, -1, 0);
            const FluidCell below = fluids.cell(world.getBlockAt(under), world.getMetadataAt(under));
            if (below.fluid == here.fluid) drop = static_cast<float>(8 - level);
        }
        dir += glm::vec2(static_cast<float>(s.x), static_cast<float>(s.z)) * drop;
    }
    const float len = glm::length(dir);
    if (len < 1e-4f) return glm::vec3(0.0f);
    dir /= len;
    return glm::vec3(dir.x, 0.0f, dir.y) * speed;
}

} // namespace

void EntityManager::clear() {
    m_entities.clear();
    m_removedIds.clear();
    m_unknownLines.clear();
    m_spawnTimers.clear();
}

const EntityType* EntityManager::type(const std::string& name) const {
    auto it = m_types.find(name);
    if (it != m_types.end()) return &it->second;
    if (name == kItemType) {
        static const EntityType item = [] {
            EntityType t;
            t.name = kItemType;
            t.width = 0.25f; t.height = 0.25f;
            t.maxHealth = 5.0f;
            t.stepHeight = 0.0f;
            t.autoJump = false;
            t.pushable = false;
            t.isItem = true;
            return t;
        }();
        return &item;
    }
    return nullptr;
}

float EntityManager::random01() {
    m_rng ^= m_rng << 13; m_rng ^= m_rng >> 17; m_rng ^= m_rng << 5;
    return static_cast<float>(m_rng & 0xFFFFFF) / static_cast<float>(0x1000000);
}

uint32_t EntityManager::spawn(const std::string& typeName, const glm::vec3& pos) {
    const EntityType* t = type(typeName);
    if (!t || m_entities.size() >= static_cast<size_t>(kMaxEntities)) return 0;
    if (!std::isfinite(pos.x) || !std::isfinite(pos.y) || !std::isfinite(pos.z)) return 0;
    Entity e;
    e.id = m_nextId++;
    if (m_nextId == 0) m_nextId = 1;
    e.type = typeName;
    e.pos = pos;
    e.health = t->maxHealth;
    e.dimension = dims::current();   // made in the dimension the code runs in (Dimensions.h)
    m_entities[e.id] = e;
    return e.id;
}

Entity* EntityManager::get(uint32_t id) {
    auto it = m_entities.find(id);
    return (it == m_entities.end() || it->second.removed) ? nullptr : &it->second;
}
const Entity* EntityManager::get(uint32_t id) const {
    auto it = m_entities.find(id);
    return (it == m_entities.end() || it->second.removed) ? nullptr : &it->second;
}

void EntityManager::remove(uint32_t id) {
    auto it = m_entities.find(id);
    if (it != m_entities.end()) it->second.removed = true;
}

uint32_t EntityManager::dropItem(const std::string& item, int count, const glm::vec3& pos, const glm::vec3& vel) {
    if (item.empty() || count <= 0) return 0;
    const uint32_t id = spawn(kItemType, pos);
    if (Entity* e = get(id)) {
        e->item = item;
        e->itemCount = count;
        e->vel = vel;
        e->yaw = random01() * 360.0f;
        e->pickupDelay = 0.5f;
    }
    return id;
}

const EntityType& EntityManager::effective(const Entity& e, const EntityType& base, EntityType& tmp) const {
    if (e.hitScale == 1.0f && e.maxDrop < 0 && !e.pathThrough) return base;
    tmp = base;
    tmp.pathThrough = e.pathThrough;
    if (e.maxDrop >= 0) tmp.maxDrop = e.maxDrop;
    tmp.width = std::max(0.05f, base.width * e.hitScale);
    tmp.height = std::max(0.05f, base.height * e.hitScale);
    tmp.stepHeight = base.stepHeight * e.hitScale;
    return tmp;
}

bool EntityManager::attach(uint32_t child, uint32_t parent, const glm::vec3& offset, bool followYaw) {
    Entity* c = get(child);
    const Entity* p = get(parent);
    if (!c || !p || c->removed || p->removed || child == parent) return false;
    for (const Entity* q = p; q; q = q->attachedTo ? get(q->attachedTo) : nullptr)    // no loops
        if (q->id == child) return false;
    c->attachedTo = parent; c->attachOffset = offset; c->attachFollowYaw = followYaw;
    c->pathing = false; c->path.clear(); c->walking = false; c->walk = glm::vec2(0.0f);
    c->touch();
    return true;
}

void EntityManager::detach(uint32_t child) {
    Entity* c = get(child);
    if (c && c->attachedTo) { c->attachedTo = 0; c->touch(); }
}

bool EntityManager::damage(Entity& e, float amount, const glm::vec3* from, float knockback) {
    const EntityType* t = type(e.type);
    if (amount > 0.0f) {
        amount *= e.damageScale;
        const float soaked = std::min(e.absorption, amount);
        e.absorption -= soaked;
        amount -= soaked;
    }
    e.health -= amount;
    e.hurtTimer = 0.5f;
    ++e.hurtCount;
    e.touch();
    if (from && t && t->pushable && knockback > 0.0f) {
        glm::vec2 away(e.pos.x - from->x, e.pos.z - from->z);
        const float len = glm::length(away);
        away = len > 1e-3f ? away / len : glm::vec2(1.0f, 0.0f);
        e.vel.x = away.x * 6.0f * knockback;
        e.vel.z = away.y * 6.0f * knockback;
        e.vel.y = std::max(e.vel.y, 5.0f * std::min(knockback, 1.5f));
        e.onGround = false;
    }
    return e.health <= 0.0f;
}

void EntityManager::moveAndCollide(Entity& e, const EntityType& t, float dt, const World& world) {
    // Water (and other fluids) around its body: how deep it is in. The surface is the top of
    // the water in its column; `submerged` = how much of its height is under it.
    float submerged = 0.0f;
    {
        const int cx = static_cast<int>(std::floor(e.pos.x)), cz = static_cast<int>(std::floor(e.pos.z));
        const int feet = static_cast<int>(std::floor(e.pos.y));
        auto fluidAt = [&](int y) { return FluidRegistry::get().cell(world.getBlockAt({cx, y, cz}), world.getMetadataAt({cx, y, cz})).fluid != nullptr; };
        int y = feet;
        if (!fluidAt(y) && fluidAt(y - 1) && e.pos.y - feet < 0.05f) y = feet - 1;   // (feet right on the surface)
        if (fluidAt(y)) {
            while (y < feet + 8 && fluidAt(y + 1)) ++y;
            submerged = std::clamp(static_cast<float>(y + 1) - e.pos.y, 0.0f, t.height);
        }
        e.inWater = submerged > 0.05f;
    }
    // Water that carries things (a block's `current`)
    float current = 0.0f;
    {
        const BlockId at = world.getBlockAt({static_cast<int>(std::floor(e.pos.x)), static_cast<int>(std::floor(e.pos.y + 0.1f)), static_cast<int>(std::floor(e.pos.z))});
        if (at != 0) current = BlockRegistry::getInstance().getBlock(at).current;
    }

    // Walking: the speed it wants, reached quickly on the ground and slowly in the air
    const glm::vec2 horiz(e.vel.x, e.vel.z);
    if (e.walking) {
        const float k = e.onGround || e.inWater ? 12.0f : 2.0f;
        // swimming is slower than walking (legs in the water)
        glm::vec2 want = e.inWater && submerged > t.height * 0.3f ? e.walk * 0.55f : e.walk;
        want *= e.speedFactor;
        if (e.onGround && t.gravity) {                       // (register_block's speed_factor)
            const BlockId on = world.getBlockAt({static_cast<int>(std::floor(e.pos.x)),
                static_cast<int>(std::floor(e.pos.y - 0.05f)), static_cast<int>(std::floor(e.pos.z))});
            if (on != 0) want *= BlockRegistry::getInstance().getBlock(on).speedFactor;
        }
        const glm::vec2 v = horiz + (want - horiz) * std::min(1.0f, k * dt);
        e.vel.x = v.x; e.vel.z = v.y;
    } else {
        const float friction = e.onGround ? (t.isItem ? 8.0f : 10.0f) : (e.inWater ? 3.0f : 0.5f);
        const float f = std::exp(-friction * dt);
        e.vel.x *= f; e.vel.z *= f;
    }

    if (t.gravity) {
        if (e.inWater && t.sinks) {      // heavy: it drifts down and stands on the bottom
            e.vel.y += (-3.0f - e.vel.y) * std::min(1.0f, 3.0f * dt);
        } else if (e.inWater) {
            // Floats with about half its body under the water (legs down, head and back out),
            // like Minecraft's animals; dropped items float on top. In water shallower than that
            // it just stands on the bottom.
            const float floatDepth = t.floatDepth >= 0.0f ? t.floatDepth
                : t.isItem ? t.height * 0.4f : std::min(t.height * 0.55f, 1.0f);
            const float target = std::clamp((submerged - floatDepth) * 4.0f, -2.0f, 2.5f);
            e.vel.y += ((current != 0.0f ? current : target) - e.vel.y) * std::min(1.0f, 5.0f * dt);
        } else {
            e.vel.y -= 24.0f * world.dimensionType().gravity * dt;   // (a dimension's own gravity)
            e.vel.y = std::clamp(e.vel.y, -50.0f, 50.0f);
        }
    }

    const float hw = t.width * 0.5f;
    auto boxMin = [&](const glm::vec3& p) { return glm::vec3(p.x - hw, p.y, p.z - hw); };
    auto boxMax = [&](const glm::vec3& p) { return glm::vec3(p.x + hw, p.y + t.height, p.z + hw); };

    if (!t.collides) {
        e.pos += e.vel * dt;
        e.onGround = false;
        return;
    }

    // In small pieces so nothing tunnels through a block
    glm::vec3 move = e.vel * dt;
    if (submerged > 0.0f) {   // (engine.set_fluid_push: a flowing fluid carries what stands in it)
        const glm::vec3 carried = fluidPush(world, {static_cast<int>(std::floor(e.pos.x)),
            static_cast<int>(std::floor(e.pos.y + 0.05f)), static_cast<int>(std::floor(e.pos.z))});
        move += carried * dt;
    }
    const int pieces = std::max(1, static_cast<int>(std::ceil(glm::length(move) / 0.4f)));
    move /= static_cast<float>(pieces);
    const bool wasOnGround = e.onGround;
    bool hitWall = false;
    e.onGround = false;
    for (int i = 0; i < pieces; ++i) {
        // Up/down first
        const float dy = sweep(world, boxMin(e.pos), boxMax(e.pos), 1, move.y);
        if (dy != move.y) {
            float spring = 0.0f;
            if (move.y < 0.0f) {
                e.onGround = true;
                // (register_block's bounce: what falls on it springs back)
                if (e.vel.y < -3.0f) {
                    const BlockId under = world.getBlockAt({static_cast<int>(std::floor(e.pos.x)),
                        static_cast<int>(std::floor(e.pos.y + dy - 0.05f)), static_cast<int>(std::floor(e.pos.z))});
                    if (under != 0) spring = BlockRegistry::getInstance().getBlock(under).bounce;
                }
            }
            e.vel.y = spring > 0.0f ? -e.vel.y * spring : 0.0f;
            if (spring > 0.0f) e.onGround = false;
        }
        e.pos.y += dy;
        // Then across, each way; a low ledge is stepped up onto
        for (int axis : {0, 2}) {
            const float d = move[axis];
            if (d == 0.0f) continue;
            const float allowed = sweep(world, boxMin(e.pos), boxMax(e.pos), axis, d);
            if (allowed != d && (e.onGround || wasOnGround) && t.stepHeight > 0.0f) {
                glm::vec3 up = e.pos;
                up.y += t.stepHeight;
                if (boxFree(world, boxMin(up), boxMax(up))) {
                    const float a2 = sweep(world, boxMin(up), boxMax(up), axis, d);
                    if (std::fabs(a2) > std::fabs(allowed) + 1e-3f) {
                        up[axis] += a2;
                        // settle back down onto the ledge
                        up.y += sweep(world, boxMin(up), boxMax(up), 1, -t.stepHeight);
                        e.pos = up;
                        continue;
                    }
                }
            }
            if (allowed != d) {
                hitWall = true;
                e.vel[axis] = 0.0f;
            }
            e.pos[axis] += allowed;
        }
    }
    // Still on the ground? (standing still: the downward sweep above didn't run into anything
    // because nothing moved; check just under the feet)
    if (!e.onGround && e.vel.y <= 0.0f) {
        const float below = sweep(world, boxMin(e.pos), boxMax(e.pos), 1, -0.05f);
        if (below > -0.05f) e.onGround = true;
    }
    // Walking into a block too high to step: jump it - but only when that works: a single
    // block in the way, with room for the whole body on top of it and room to jump here.
    // (No jumping at a 1-block-high gap a 2-block mob can't fit through, or at a tree trunk.)
    e.blocked = false;
    if (hitWall && e.walking && !e.inWater) {
        glm::vec2 dir = e.walk;
        if (glm::length(dir) < 1e-4f) dir = glm::vec2(std::cos(glm::radians(e.yaw)), std::sin(glm::radians(e.yaw)));
        dir = glm::normalize(dir);
        const int ax = static_cast<int>(std::floor(e.pos.x + dir.x * (hw + 0.35f)));
        const int az = static_cast<int>(std::floor(e.pos.z + dir.y * (hw + 0.35f)));
        const int fy = static_cast<int>(std::floor(e.pos.y + 0.01f));
        const int h = bodyCells(t.height);
        const bool canJump = t.autoJump && e.onGround && !passable(world, ax, fy, az) &&
                             columnClear(world, ax, fy + 1, az, h) &&
                             columnClear(world, static_cast<int>(std::floor(e.pos.x)), fy + h, static_cast<int>(std::floor(e.pos.z)), 1);
        if (canJump) {
            e.vel.y = 8.2f;
            e.onGround = false;
        } else {
            e.blocked = true;
        }
    }
    if (hitWall && e.walking && e.inWater) e.vel.y = std::max(e.vel.y, 3.0f);   // climb out of water
}

void EntityManager::step(float dt, const World& world, const std::vector<glm::vec3>& players) {
    if (dt <= 0.0f) return;
    dt = std::min(dt, 0.1f);
    FluidRegistry::get().ensureFresh();
    std::vector<Entity*> active;     // moved this step (for pushing each other apart, below)
    for (auto& [id, e] : m_entities) {
        if (e.removed || !here(e)) continue;
        const EntityType* t = type(e.type);
        if (!t) continue;
        e.age += dt;
        if (e.hurtTimer > 0.0f) e.hurtTimer -= dt;
        if (e.pickupDelay > 0.0f) e.pickupDelay -= dt;

        float nearest = 1e9f;
        for (const auto& p : players) nearest = std::min(nearest, glm::distance(p, e.pos));

        // Despawning (mobs that don't stay, and items left lying around for 5 minutes)
        if (t->despawn && !e.persistent) {
            if (nearest > t->despawnDistance) { e.removed = true; continue; }
            if (nearest > 32.0f) {
                e.noPlayerTime += dt;
                if (e.noPlayerTime > 30.0f && random01() < dt / 20.0f) { e.removed = true; continue; }
            } else {
                e.noPlayerTime = 0.0f;
            }
        }
        if (t->isItem && e.age > 300.0f) { e.removed = true; continue; }
        if (e.pos.y < world.minY() - 64.0f) { e.removed = true; continue; }      // fell out of the world

        // Frozen when its chunk (or the one under it) isn't loaded, or nobody is near
        const glm::ivec3 cell(glm::floor(e.pos));
        if (nearest > kActiveRange || !world.isLoaded(cell)) continue;

        if (e.attachedTo) continue;      // carried by its parent (below), not walking by itself
        if (e.repathCooldown > 0.0f) e.repathCooldown -= dt;
        EntityType scaledType;
        const EntityType& et = effective(e, *t, scaledType);
        followPath(e, et, dt, world);
        moveAndCollide(e, et, dt, world);
        active.push_back(&e);
    }
    // Attached entities ride along with their parents (parents first: a chain of any length settles within a few passes)
    for (int pass = 0; pass < 4; ++pass) {
        bool any = false;
        for (auto& [id, e] : m_entities) {
            if (e.removed || !e.attachedTo || !here(e)) continue;
            const Entity* par = get(e.attachedTo);
            if (!par || par->removed) { e.attachedTo = 0; e.touch(); continue; }   // the parent is gone: free again
            any = true;
            const float a = glm::radians(par->yaw);
            const glm::vec3 o = e.attachOffset;
            // offset x = forwards (the parent's facing: yaw 0 = +x), z = to its right, y = up
            const glm::vec3 np = par->pos + (e.attachFollowYaw
                ? glm::vec3(o.x * std::cos(a) - o.z * std::sin(a), o.y, o.x * std::sin(a) + o.z * std::cos(a)) : o);
            if (glm::distance(np, e.pos) > 0.001f) { e.pos = np; }
            e.vel = glm::vec3(0.0f); e.onGround = par->onGround; e.dimension = par->dimension;
            if (e.attachFollowYaw) e.yaw = par->yaw;
        }
        if (!any) break;
    }
    pushApart(dt, world, players, active);

    // Dropped items next to each other become one stack
    std::vector<Entity*> items;
    for (auto& [id, e] : m_entities) if (!e.removed && here(e) && e.type == kItemType && e.age > 0.5f) items.push_back(&e);
    if (items.size() > 1 && items.size() < 400) {
        for (size_t i = 0; i < items.size(); ++i) {
            Entity* a = items[i];
            if (a->removed) continue;
            for (size_t j = i + 1; j < items.size(); ++j) {
                Entity* b = items[j];
                if (b->removed || b->item != a->item || a->itemCount + b->itemCount > 64) continue;
                if (glm::distance(a->pos, b->pos) > 0.8f) continue;
                a->itemCount += b->itemCount;
                a->age = std::min(a->age, b->age);
                a->touch();
                b->removed = true;
            }
        }
    }

    for (auto it = m_entities.begin(); it != m_entities.end();) {
        if (it->second.removed) {
            m_removedIds.push_back(it->first);
            it = m_entities.erase(it);
        } else {
            ++it;
        }
    }
}

// Minecraft's entity pushing: mobs don't walk through each other or through players. Each step,
// any two solid bodies whose boxes overlap are moved apart along the line between their centres
// (sideways only), a good part of the overlap at a time, so crowds shuffle and spread out smoothly
// instead of snapping. The heavier one (bigger box) moves less; players and entities that can't
// be pushed (knockback = false) don't move at all - the other one gets out of the way. The moves
// go through block collision, so nothing is pushed into a wall. Dropped items aren't solid.
void EntityManager::pushApart(float dt, const World& world, const std::vector<glm::vec3>& players,
                              const std::vector<Entity*>& active) {
    struct Body { Entity* e; const EntityType* t; glm::vec3 pos; float hw, h, weight; bool movable; glm::vec2 push{0.0f}; };
    std::vector<Body> bodies;
    bodies.reserve(active.size() + players.size());
    const float hs = 1.0f;
    for (Entity* e : active) {
        const EntityType* t = type(e->type);
        if (!t || t->isItem || !t->solid || !t->collides || e->removed) continue;
        const float k = e->hitScale * hs;
        bodies.push_back(Body{e, t, e->pos, t->width * k * 0.5f, t->height * k, t->width * t->width * t->height * k * k * k, t->pushable && !e->noPush});
    }
    if (bodies.empty()) return;
    for (const auto& p : players) bodies.push_back(Body{nullptr, nullptr, p, 0.3f, 1.8f, 1.0f, false});

    // Neighbours through a grid of 2-block cells (no n^2 over every entity)
    auto cellKey = [](int cx, int cz) { return (static_cast<int64_t>(cx) << 32) ^ static_cast<uint32_t>(cz); };
    std::unordered_map<int64_t, std::vector<size_t>> grid;
    for (size_t i = 0; i < bodies.size(); ++i) {
        grid[cellKey(static_cast<int>(std::floor(bodies[i].pos.x / 2.0f)), static_cast<int>(std::floor(bodies[i].pos.z / 2.0f)))].push_back(i);
    }
    const float rate = std::min(1.0f, 12.0f * dt);   // share of the overlap undone this step
    for (size_t i = 0; i < bodies.size(); ++i) {
        Body& a = bodies[i];
        const int cx = static_cast<int>(std::floor(a.pos.x / 2.0f)), cz = static_cast<int>(std::floor(a.pos.z / 2.0f));
        for (int dx = -1; dx <= 1; ++dx) for (int dz = -1; dz <= 1; ++dz) {
            auto it = grid.find(cellKey(cx + dx, cz + dz));
            if (it == grid.end()) continue;
            for (size_t j : it->second) {
                if (j <= i) continue;
                Body& b = bodies[j];
                if (!a.movable && !b.movable) continue;
                const auto allows = [](const Entity* me, const Entity* other) {       // (set_push_rule)
                    if (!me || me->pushRule == 0) return true;
                    const bool same = other && !me->pushGroup.empty() && other->pushGroup == me->pushGroup;
                    return me->pushRule == 2 ? same : me->pushRule == 3 ? !same : false;
                };
                if (!allows(a.e, b.e) || !allows(b.e, a.e)) continue;
                // overlapping in height?
                if (a.pos.y >= b.pos.y + b.h || b.pos.y >= a.pos.y + a.h) continue;
                // ...and across (boxes): how far they overlap on x and on z
                const float ox = a.hw + b.hw - std::fabs(b.pos.x - a.pos.x);
                const float oz = a.hw + b.hw - std::fabs(b.pos.z - a.pos.z);
                if (ox <= 0.0f || oz <= 0.0f) continue;
                glm::vec2 n(b.pos.x - a.pos.x, b.pos.z - a.pos.z);
                float len = glm::length(n);
                if (len < 1e-4f) {                        // exactly on top of each other: any way
                    const float ang = random01() * 6.2831853f;
                    n = glm::vec2(std::cos(ang), std::sin(ang));
                } else {
                    n /= len;
                }
                const float overlap = std::min(std::min(ox, oz), 0.6f) * rate;
                float shareA = 0.5f, shareB = 0.5f;
                if (!a.movable) { shareA = 0.0f; shareB = 1.0f; }
                else if (!b.movable) { shareA = 1.0f; shareB = 0.0f; }
                else { shareA = b.weight / (a.weight + b.weight); shareB = 1.0f - shareA; }
                a.push -= n * (overlap * shareA);
                b.push += n * (overlap * shareB);
            }
        }
    }
    for (Body& b : bodies) {
        if (!b.e || !b.movable || (b.push.x == 0.0f && b.push.y == 0.0f)) continue;
        Entity& e = *b.e;
        const glm::vec3 mn0(-b.hw, 0.0f, -b.hw), mx0(b.hw, b.h, b.hw);
        const float px = sweep(world, e.pos + mn0, e.pos + mx0, 0, b.push.x);
        e.pos.x += px;
        const float pz = sweep(world, e.pos + mn0, e.pos + mx0, 2, b.push.y);
        e.pos.z += pz;
        // ...and a little of it as speed, so walking into each other doesn't keep re-overlapping
        if (dt > 0.0f) { e.vel.x += px / dt * 0.15f; e.vel.z += pz / dt * 0.15f; }
    }
}

uint32_t EntityManager::raycast(const glm::vec3& o, const glm::vec3& d, float maxDist, float* dist) const {
    uint32_t best = 0;
    float bestT = maxDist;
    for (const auto& [id, e] : m_entities) {
        if (e.removed || e.dimension != dims::current()) continue;   // (only this dimension's)
        const EntityType* t = type(e.type);
        if (!t || t->isItem) continue;       // items can't be hit (walk over them)
        const float hw = t->width * e.hitScale * 0.5f + 0.05f;
        const glm::vec3 mn(e.pos.x - hw, e.pos.y, e.pos.z - hw), mx(e.pos.x + hw, e.pos.y + t->height * e.hitScale + 0.05f, e.pos.z + hw);
        float t0 = 0.0f, t1 = bestT;
        bool hit = true;
        for (int a = 0; a < 3 && hit; ++a) {
            if (std::fabs(d[a]) < 1e-8f) { if (o[a] < mn[a] || o[a] > mx[a]) hit = false; continue; }
            float ta = (mn[a] - o[a]) / d[a], tb = (mx[a] - o[a]) / d[a];
            if (ta > tb) std::swap(ta, tb);
            t0 = std::max(t0, ta);
            t1 = std::min(t1, tb);
            if (t0 > t1) hit = false;
        }
        if (hit && t0 < bestT) { bestT = t0; best = id; }
    }
    if (dist) *dist = bestT;
    return best;
}

bool EntityManager::standable(const World& world, const EntityType& t, int x, int y, int z) const {
    if (!columnClear(world, x, y, z, bodyCells(t.height))) return false;
    // Wider than a block (1.4): it reaches into the cells beside it, so it needs room on at least one side each way
    if (t.width > 1.0f) {
        const int h = bodyCells(t.height);
        if (!columnClear(world, x + 1, y, z, h) && !columnClear(world, x - 1, y, z, h)) return false;
        if (!columnClear(world, x, y, z + 1, h) && !columnClear(world, x, y, z - 1, h)) return false;
    }
    // Swimming: at the surface only (the top water block, with no water above it). The air
    // over the water isn't somewhere to stand - that was mobs walking on lakes.
    if (isWaterAt(world, x, y, z)) return !isWaterAt(world, x, y + 1, z);
    if (!world.isLoaded({x, y - 1, z})) return false;
    const BlockId below = world.getBlockAt({x, y - 1, z});

    if (below == 0 || dangerousBlock(below) || FluidRegistry::get().forBlock(below)) return false;
    const BlockProperty& bp = BlockRegistry::getInstance().getBlock(below);
    return bp.isWalkable && bp.collisionHeight <= 1.0f;   // (a fence is too tall to get on top of: don't plan a way over it)
}

namespace {
struct PathNode { int x, y, z; float g, f; int64_t parent; };
}

std::vector<glm::vec3> EntityManager::findPath(const World& world, const EntityType& t, const glm::vec3& from,
                                               const glm::vec3& to, bool* reached, int maxNodes) const {
    if (reached) *reached = false;
    struct Through { explicit Through(const std::unordered_set<uint16_t>* s) { g_pathThrough = s; } ~Through() { g_pathThrough = nullptr; } }
        through(t.pathThrough.get());
    const int h = bodyCells(t.height);
    auto findStand = [&](const glm::vec3& p, int range) -> glm::ivec3 {
        const glm::ivec3 c(glm::floor(p + glm::vec3(0.0f, 0.01f, 0.0f)));
        if (standable(world, t, c.x, c.y, c.z)) return c;
        // A wide body at an edge stands on a block beside the one its middle is over: start from that one,
        // not from the floor below (it walked back and forth between the two)
        if (t.width > 1.0f) {
            glm::ivec3 spot(0);
            float best = t.width * 0.5f + 0.5f;
            for (int dx = -1; dx <= 1; ++dx)
                for (int dz = -1; dz <= 1; ++dz) {
                    const float d = std::max(std::fabs(c.x + dx + 0.5f - p.x), std::fabs(c.z + dz + 0.5f - p.z));
                    if (d < best && standable(world, t, c.x + dx, c.y, c.z + dz)) { best = d; spot = {c.x + dx, c.y, c.z + dz}; }
                }
            if (best < t.width * 0.5f + 0.5f) return spot;
        }
        for (int d = 1; d <= range; ++d) {
            if (standable(world, t, c.x, c.y - d, c.z)) return {c.x, c.y - d, c.z};
            if (standable(world, t, c.x, c.y + d, c.z)) return {c.x, c.y + d, c.z};
        }
        return glm::ivec3(c.x, -9999, c.z);
    };
    glm::ivec3 start = findStand(from, 2);
    if (start.y == -9999) start = glm::ivec3(glm::floor(from + glm::vec3(0.0f, 0.01f, 0.0f)));   // in the air: from here
    const glm::ivec3 goal = findStand(to, 4);
    const glm::vec3 goalF = goal.y == -9999 ? glm::floor(to) : glm::vec3(goal);

    std::unordered_map<int64_t, PathNode> nodes;
    auto cmp = [](const std::pair<float, int64_t>& a, const std::pair<float, int64_t>& b) { return a.first > b.first; };
    std::priority_queue<std::pair<float, int64_t>, std::vector<std::pair<float, int64_t>>, decltype(cmp)> open(cmp);
    auto heur = [&](int x, int y, int z) { return glm::distance(glm::vec3(x, y, z), goalF); };
    const int64_t startKey = cellKey(start.x, start.y, start.z);
    nodes[startKey] = {start.x, start.y, start.z, 0.0f, heur(start.x, start.y, start.z), -1};
    open.push({nodes[startKey].f, startKey});
    std::unordered_map<int64_t, bool> closed;
    int64_t bestKey = startKey;
    float bestH = heur(start.x, start.y, start.z);
    int expanded = 0;
    bool found = false;

    static const int kDirs[8][2] = {{1,0},{-1,0},{0,1},{0,-1},{1,1},{1,-1},{-1,1},{-1,-1}};
    while (!open.empty() && expanded < maxNodes) {
        const int64_t key = open.top().second;
        open.pop();
        if (closed[key]) continue;
        closed[key] = true;
        ++expanded;
        const PathNode cur = nodes[key];
        const float hcur = heur(cur.x, cur.y, cur.z);
        if (hcur < bestH) { bestH = hcur; bestKey = key; }
        if (goal.y != -9999 && cur.x == goal.x && cur.y == goal.y && cur.z == goal.z) { found = true; bestKey = key; break; }
        const bool inWater = isWaterAt(world, cur.x, cur.y, cur.z);

        for (const auto& d : kDirs) {
            const int nx = cur.x + d[0], nz = cur.z + d[1];
            const bool diag = d[0] != 0 && d[1] != 0;
            // no cutting corners: both sides of a diagonal step must be open for the whole body
            if (diag && (!columnClear(world, cur.x + d[0], cur.y, cur.z, h) || !columnClear(world, cur.x, cur.y, cur.z + d[1], h))) continue;
            const float base = diag ? 1.414f : 1.0f;
            auto consider = [&](int y, float cost) {
                const int64_t k = cellKey(nx, y, nz);
                if (closed.count(k) && closed[k]) return;
                // swimming costs a lot more than walking: land routes win (round a lake, not across)
                const float g = cur.g + cost + (isWaterAt(world, nx, y, nz) ? 4.0f : 0.0f);
                auto it = nodes.find(k);
                if (it != nodes.end() && it->second.g <= g) return;
                nodes[k] = {nx, y, nz, g, g + heur(nx, y, nz), key};
                open.push({g + heur(nx, y, nz), k});
            };
            if (standable(world, t, nx, cur.y, nz)) { consider(cur.y, base); continue; }
            // one block up: a jump, so only straight (not diagonal) and with headroom here
            if (!diag && standable(world, t, nx, cur.y + 1, nz) &&
                columnClear(world, cur.x, cur.y + h, cur.z, 1) && (t.autoJump || t.stepHeight >= 1.0f || inWater)) {
                consider(cur.y + 1, base + 0.8f);
                continue;
            }
            // walking off an edge: the body fits over it, then the first floor within 3 blocks
            if (columnClear(world, nx, cur.y, nz, h)) {
                for (int drop = 1; drop <= t.maxDrop; ++drop) {
                    if (standable(world, t, nx, cur.y - drop, nz)) { consider(cur.y - drop, base + 0.4f * drop); break; }
                    if (!passable(world, nx, cur.y - drop, nz)) break;
                }
            }
        }
    }
    if (reached) *reached = found;
    if (bestKey == startKey && !found) return {};

    std::vector<glm::vec3> cells;
    for (int64_t k = bestKey; k != -1; k = nodes[k].parent) {
        const PathNode& n = nodes[k];
        cells.push_back(glm::vec3(n.x + 0.5f, static_cast<float>(n.y), n.z + 0.5f));
    }
    std::reverse(cells.begin(), cells.end());

    // Smoothing: skip waypoints when the straight line between two on the same level is
    // walkable for the whole width of the body (no zig-zag along the grid)
    const float hw = t.width * 0.5f;
    auto straightOk = [&](const glm::vec3& a, const glm::vec3& b) {
        if (std::fabs(a.y - b.y) > 0.01f) return false;
        const int y = static_cast<int>(a.y);
        const float len = glm::distance(glm::vec2(a.x, a.z), glm::vec2(b.x, b.z));
        const int steps = std::max(1, static_cast<int>(len / 0.25f));
        for (int i = 0; i <= steps; ++i) {
            const glm::vec3 p = glm::mix(a, b, static_cast<float>(i) / steps);
            for (float ox : {-hw, hw}) for (float oz : {-hw, hw}) {
                if (!standable(world, t, static_cast<int>(std::floor(p.x + ox * 0.95f)), y,
                               static_cast<int>(std::floor(p.z + oz * 0.95f)))) return false;
            }
        }
        return true;
    };
    std::vector<glm::vec3> out;
    size_t i = 0;
    out.push_back(cells[0]);
    while (i + 1 < cells.size()) {
        size_t j = i + 1;
        for (size_t k = cells.size() - 1; k > i + 1; --k) {
            if (k - i > 12) continue;                 // (don't look too far: cheap enough)
            bool sameLevel = true;
            for (size_t m = i; m <= k && sameLevel; ++m) sameLevel = cells[m].y == cells[i].y;
            if (sameLevel && straightOk(cells[i], cells[k])) { j = k; break; }
        }
        out.push_back(cells[j]);
        i = j;
    }
    // A wide body keeps off the walls beside each point, or it scrapes along them and catches on corners
    if (t.width > 1.0f) {
        const float spill = t.width * 0.5f - 0.5f + 0.02f;
        for (glm::vec3& w : out) {
            const int x = static_cast<int>(std::floor(w.x)), y = static_cast<int>(w.y), z = static_cast<int>(std::floor(w.z));
            // (diagonals too: the corner of a wall is what a wide body catches on)
            auto wall = [&](int dx, int dz) { return !columnClear(world, x + dx, y, z + dz, h); };
            float sx = 0.0f, sz = 0.0f;
            if (wall(1, 0) || wall(1, 1) || wall(1, -1)) sx -= spill;
            if (wall(-1, 0) || wall(-1, 1) || wall(-1, -1)) sx += spill;
            if (wall(0, 1) || wall(1, 1) || wall(-1, 1)) sz -= spill;
            if (wall(0, -1) || wall(1, -1) || wall(-1, -1)) sz += spill;
            w.x += sx; w.z += sz;
        }
    }
    return out;
}

bool EntityManager::goTo(Entity& e, const World& world, const glm::vec3& goal, float speed) {
    const EntityType* t = type(e.type);
    if (!t) return false;
    e.pathSpeed = speed;
    // The same goal (within a block) while already on the way: keep going. Just got as near as
    // it can (or stuck): don't search again straight away.
    if (glm::distance(goal, e.pathGoal) < 1.0f) {
        if (e.pathing) return true;
        if (e.pathState == "arrived" && glm::distance(goal, e.pos) < 1.2f) return true;   // already there
        if (e.repathCooldown > 0.0f) return e.pathState != "none";
    }
    if (e.pathing && e.repathCooldown > 0.0f) return true;     // (chasing: not every tick)
    bool reached = false;
    EntityType scaledT;
    std::vector<glm::vec3> path = findPath(world, effective(e, *t, scaledT), e.pos, goal, &reached);
    e.repathCooldown = 0.35f;
    if (path.empty()) { stopPath(e); e.walking = false; e.walk = glm::vec2(0.0f); return false; }
    e.path = std::move(path);
    e.pathIndex = 0;
    // the first waypoint is where it stands now: aim for the next
    if (e.path.size() > 1 && glm::distance(glm::vec2(e.path[0].x, e.path[0].z), glm::vec2(e.pos.x, e.pos.z)) < 0.9f) e.pathIndex = 1;
    e.pathGoal = goal;
    e.pathing = true;
    e.pathState = "following";
    e.pathReaches = reached;
    e.stuckTimer = 0.0f;
    e.progressPos = e.pos;
    e.progressIndex = e.pathIndex;
    e.repaths = 0;
    return true;
}

void EntityManager::followPath(Entity& e, const EntityType& t, float dt, const World& world) {
    if (!e.pathing) return;
    // Next waypoint (passing the ones already reached)
    while (e.pathIndex < e.path.size()) {
        const glm::vec3& w = e.path[e.pathIndex];
        const float d = glm::distance(glm::vec2(w.x, w.z), glm::vec2(e.pos.x, e.pos.z));
        // (swimming: only across counts - it bobs up and down in the water)
        // (one going through doorways keeps closer to the line, or a shoulder catches on the frame)
        if (d < (e.inWater ? 0.5f : t.pathThrough ? 0.15f : 0.3f) && (e.inWater || std::fabs(w.y - e.pos.y) < 1.1f)) ++e.pathIndex;
        else break;
    }
    if (e.pathIndex >= e.path.size()) {
        e.pathing = false;
        e.walking = false;
        e.walk = glm::vec2(0.0f);
        e.pathState = e.pathReaches ? "arrived" : "partial";
        if (!e.pathReaches) e.repathCooldown = 1.0f;
        return;
    }
    const glm::vec3 w = e.path[e.pathIndex];
    glm::vec2 d(w.x - e.pos.x, w.z - e.pos.z);
    const float dist = glm::length(d);
    if (dist > 1e-4f) {
        d /= dist;
        // turn towards it smoothly (fast enough to follow a path round corners)
        const float want = glm::degrees(std::atan2(d.y, d.x));
        float diff = std::fmod(want - e.yaw + 540.0f, 360.0f) - 180.0f;
        const float maxTurn = 720.0f * dt;
        diff = std::clamp(diff, -maxTurn, maxTurn);
        e.yaw = std::fmod(e.yaw + diff + 360.0f, 360.0f);
        // slow down for the last waypoint so it doesn't overshoot
        const bool last = e.pathIndex + 1 == e.path.size();
        const float speed = last ? std::min(e.pathSpeed, std::max(0.6f, dist * 3.0f)) : e.pathSpeed;
        e.walk = d * speed;
        e.walking = true;
    }
    // The next waypoint is a block up: jump when close to it
    if (w.y > e.pos.y + 0.55f && e.onGround && !e.inWater && dist < 1.4f) {
        e.vel.y = 8.2f;
        e.onGround = false;
    }
    if (w.y > e.pos.y + 0.3f && e.inWater) e.vel.y = std::max(e.vel.y, 3.0f);
    // Stuck (pushed, or the world changed): look again, then give up
    e.stuckTimer += dt;
    if (e.stuckTimer > 1.2f) {
        // progress = getting closer to the waypoint (sliding along a wall doesn't count)
        const glm::vec2 wp(w.x, w.z);
        const float before = glm::distance(glm::vec2(e.progressPos.x, e.progressPos.z), wp);
        const bool moved = before - dist > 0.25f || e.pathIndex != e.progressIndex;
        e.stuckTimer = 0.0f;
        e.progressPos = e.pos;
        e.progressIndex = e.pathIndex;
        if (!moved) {
            if (e.repaths < 2) {
                ++e.repaths;
                const int saved = e.repaths;
                bool reached = false;
                std::vector<glm::vec3> path = findPath(world, t, e.pos, e.pathGoal, &reached);
                if (!path.empty()) {
                    e.path = std::move(path);
                    e.pathIndex = e.path.size() > 1 ? 1 : 0;
                    e.pathState = "following";
                    e.pathReaches = reached;
                    e.repaths = saved;
                    return;
                }
            }
            e.pathing = false;
            e.walking = false;
            e.walk = glm::vec2(0.0f);
            e.pathState = "stuck";
            e.repathCooldown = 1.0f;
        }
    }
}

bool EntityManager::findLand(const World& world, const Entity& e, float radius, glm::vec3& out) {
    const EntityType* t = type(e.type);
    if (!t) return false;
    EntityType scaledT;
    const int x0 = static_cast<int>(std::floor(e.pos.x)), z0 = static_cast<int>(std::floor(e.pos.z));
    const int y0 = static_cast<int>(std::floor(e.pos.y + 0.01f));
    int searches = 0;
    const int maxR = std::clamp(static_cast<int>(radius), 2, 32);
    for (int r = 1; r <= maxR; ++r) {
        // the land cells on this ring, nearest first
        std::vector<std::pair<float, glm::ivec3>> ring;
        for (int dx = -r; dx <= r; ++dx) for (int dz = -r; dz <= r; ++dz) {
            if (std::max(std::abs(dx), std::abs(dz)) != r) continue;
            for (int dy : {1, 0, 2, -1, 3}) {
                const int x = x0 + dx, y = y0 + dy, z = z0 + dz;
                if (isWaterAt(world, x, y, z) || !standable(world, effective(e, *t, scaledT), x, y, z)) continue;
                ring.push_back({static_cast<float>(dx * dx + dz * dz), glm::ivec3(x, y, z)});
                break;
            }
        }
        std::sort(ring.begin(), ring.end(), [](const auto& a, const auto& b) { return a.first < b.first; });
        for (const auto& [d, c] : ring) {
            if (++searches > 8) return false;
            const glm::vec3 target(c.x + 0.5f, static_cast<float>(c.y), c.z + 0.5f);
            bool reached = false;
            if (!findPath(world, effective(e, *t, scaledT), e.pos, target, &reached, 900).empty() && reached) { out = target; return true; }
        }
    }
    return false;
}

bool EntityManager::randomDestination(const World& world, const Entity& e, float radius, glm::vec3& out) {
    const EntityType* t = type(e.type);
    if (!t) return false;
    EntityType scaledT;
    if (e.inWater && findLand(world, e, std::max(radius, 16.0f), out)) return true;   // swimming: get out first
    for (int attempt = 0; attempt < 10; ++attempt) {
        const float a = random01() * 6.2831853f;
        const float r = 2.0f + random01() * std::max(0.0f, radius - 2.0f);
        const int x = static_cast<int>(std::floor(e.pos.x + std::cos(a) * r));
        const int z = static_cast<int>(std::floor(e.pos.z + std::sin(a) * r));
        const int y0 = static_cast<int>(std::floor(e.pos.y + 0.01f));
        for (int dy : {0, 1, -1, 2, -2, 3, -3}) {
            if (!standable(world, effective(e, *t, scaledT), x, y0 + dy, z)) continue;
            if (isWaterAt(world, x, y0 + dy, z)) break;           // land animals don't go for a swim
            bool reached = false;
            const glm::vec3 target(x + 0.5f, static_cast<float>(y0 + dy), z + 0.5f);
            if (!findPath(world, effective(e, *t, scaledT), e.pos, target, &reached, 400).empty() && reached) { out = target; return true; }
            break;
        }
    }
    return false;
}

EntityManager::BoxMove EntityManager::moveBox(const World& world, glm::vec3 pos, float width, float height, glm::vec3 delta, float step) {
    BoxMove r;
    r.pos = pos;
    width = std::clamp(width, 0.05f, 16.0f);
    height = std::clamp(height, 0.05f, 16.0f);
    if (!std::isfinite(pos.x + pos.y + pos.z + delta.x + delta.y + delta.z)) return r;
    if (pos.y < world.minY() - 256.0f || pos.y >= world.maxY() + 257.0f) { r.pos = pos + delta; return r; }
    if (!world.isLoaded(glm::ivec3(glm::floor(pos)))) { r.unloaded = true; return r; }
    delta = glm::clamp(delta, glm::vec3(-64.0f), glm::vec3(64.0f));
    FluidRegistry::get().ensureFresh();
    const float hw = width * 0.5f;
    auto mn = [&](const glm::vec3& p) { return glm::vec3(p.x - hw, p.y, p.z - hw); };
    auto mx = [&](const glm::vec3& p) { return glm::vec3(p.x + hw, p.y + height, p.z + hw); };
    const int pieces = std::max(1, std::min(160, static_cast<int>(std::ceil(glm::length(delta) / 0.4f))));
    const glm::vec3 move = delta / static_cast<float>(pieces);
    bool grounded = false;
    for (int i = 0; i < pieces; ++i) {
        const float dy = sweep(world, mn(r.pos), mx(r.pos), 1, move.y);
        if (dy != move.y) { r.hit[1] = true; if (move.y < 0.0f) grounded = true; }
        r.pos.y += dy;
        for (int axis : {0, 2}) {
            const float d = move[axis];
            if (d == 0.0f) continue;
            const float allowed = sweep(world, mn(r.pos), mx(r.pos), axis, d);
            if (allowed != d && step > 0.0f && grounded) {
                glm::vec3 up = r.pos;
                up.y += step;
                if (boxFree(world, mn(up), mx(up))) {
                    const float a2 = sweep(world, mn(up), mx(up), axis, d);
                    if (std::fabs(a2) > std::fabs(allowed) + 1e-3f) {
                        up[axis] += a2;
                        up.y += sweep(world, mn(up), mx(up), 1, -step);
                        r.pos = up;
                        continue;
                    }
                }
            }
            if (allowed != d) r.hit[axis] = true;
            r.pos[axis] += allowed;
        }
    }
    if (!grounded && delta.y <= 0.0f) grounded = sweep(world, mn(r.pos), mx(r.pos), 1, -0.05f) > -0.05f;
    r.onGround = grounded;
    // How deep in a fluid: sample the column through the box's middle
    {
        const int cx = static_cast<int>(std::floor(r.pos.x)), cz = static_cast<int>(std::floor(r.pos.z));
        int wet = 0, total = 0;
        for (float y = r.pos.y + 0.05f; y < r.pos.y + height; y += 0.25f) {
            ++total;
            const int cy = static_cast<int>(std::floor(y));
            if (world.inHeight(cy) && FluidRegistry::get().forBlock(world.getBlockAt({cx, cy, cz}))) ++wet;
        }
        r.submerged = total ? static_cast<float>(wet) / total : 0.0f;
    }
    return r;
}

// A ray through the blocks (Amanatides & Woo): anything solid stops it (leaves, glass and
// doors too); plants, water and air don't
bool EntityManager::lineOfSight(const World& world, const glm::vec3& a, const glm::vec3& b) {
    const glm::vec3 d = b - a;
    const float len = glm::length(d);
    if (len < 1e-4f) return true;
    if (len > 128.0f) return false;
    const glm::vec3 dir = d / len;
    glm::ivec3 cell(glm::floor(a));
    const glm::ivec3 end(glm::floor(b));
    const glm::ivec3 step(dir.x > 0 ? 1 : -1, dir.y > 0 ? 1 : -1, dir.z > 0 ? 1 : -1);
    glm::vec3 tMax, tDelta;
    for (int i = 0; i < 3; ++i) {
        if (std::fabs(dir[i]) < 1e-8f) { tMax[i] = 1e30f; tDelta[i] = 1e30f; continue; }
        const float next = dir[i] > 0 ? std::floor(a[i]) + 1.0f : std::floor(a[i]);
        tMax[i] = (next - a[i]) / dir[i];
        tDelta[i] = std::fabs(1.0f / dir[i]);
    }
    for (int n = 0; n < 512; ++n) {
        if (cell == end) return true;
        int axis = tMax.x < tMax.y ? (tMax.x < tMax.z ? 0 : 2) : (tMax.y < tMax.z ? 1 : 2);
        if (tMax[axis] > len) return true;
        cell[axis] += step[axis];
        tMax[axis] += tDelta[axis];
        if (!world.inHeight(cell.y)) continue;
        const BlockId id = world.getBlockAt(cell);

        if (id == 0 || FluidRegistry::get().forBlock(id)) continue;
        if (BlockRegistry::getInstance().getBlock(id).isWalkable) return false;
    }
    return true;
}

std::vector<std::pair<uint32_t, size_t>> EntityManager::itemsInReach(const std::vector<glm::vec3>& players) const {
    std::vector<std::pair<uint32_t, size_t>> out;
    for (const auto& [id, e] : m_entities) {
        if (e.removed || !here(e) || e.type != kItemType || e.pickupDelay > 0.0f) continue;
        for (size_t i = 0; i < players.size(); ++i) {
            const glm::vec3& p = players[i];
            const float dx = e.pos.x - p.x, dz = e.pos.z - p.z;
            if (dx * dx + dz * dz < 1.5f * 1.5f && e.pos.y > p.y - 0.75f && e.pos.y < p.y + 2.0f) {
                out.push_back({id, i});
                break;
            }
        }
    }
    return out;
}

EntityView EntityManager::view(const Entity& e) const {
    EntityView v;
    v.id = e.id;
    v.type = e.type;
    v.pos = e.pos;
    v.yaw = e.yaw;
    v.anim = e.anim;
    v.animSpeed = e.animSpeed;
    v.bones = e.bones;
    v.worn = e.worn;
    v.held = e.held;
    v.offhand = e.offhand;
    v.animLoop = e.animLoop;
    v.nametag = e.nametag;
    v.item = e.item;
    v.itemCount = e.itemCount;
    v.hurtCount = e.hurtCount;
    v.tint = e.tint;
    v.glowing = e.glowing;
    v.scale = e.scale; v.pitch = e.pitch; v.roll = e.roll;
    v.model = e.model; v.texture = e.texture;
    v.health = e.health;
    v.version = e.version;
    if (const EntityType* t = type(e.type)) {
        v.fullBright = t->fullBright;
        v.width = t->width * e.hitScale;
        v.height = t->height * e.hitScale;
        v.maxHealth = e.maxHealthOwn > 0.0f ? e.maxHealthOwn : t->maxHealth;
    }
    return v;
}

// entities.txt: a header line, then one entity per line, tab-separated:
//   type  x  y  z  yaw  health  nametag  item  count  saved
bool EntityManager::save(const std::string& worldDir, const std::function<void(Entity&)>& saveData) {
    if (worldDir.empty()) return false;
    const fs::path file = fs::path(worldDir) / "entities.txt";
    const fs::path tmp = fs::path(worldDir) / "entities.txt.tmp";
    {
        std::ofstream f(tmp, std::ios::binary | std::ios::trunc);
        if (!f) return false;
        f << "# BlockSmith entities 1\n";
        char buf[160];
        for (auto& [id, e] : m_entities) {
            if (e.removed) continue;
            const EntityType* t = type(e.type);
            if (t && t->despawn && !e.persistent) continue;          // mobs that come and go aren't kept (Minecraft)
            if (saveData && t && !t->isItem) saveData(e);
            std::snprintf(buf, sizeof(buf), "%.3f\t%.3f\t%.3f\t%.1f\t%.2f", e.pos.x, e.pos.y, e.pos.z, e.yaw, e.health);
            f << escapeField(e.type) << '\t' << buf << '\t' << escapeField(e.nametag) << '\t'
              << escapeField(e.item) << '\t' << e.itemCount << '\t' << escapeField(e.saved);
            // (older games read the first 10 or 11 columns and ignore the rest)
            char look[96];
            std::snprintf(look, sizeof(look), "%.3f\t%.3f", e.scale, e.hitScale);
            f << '\t' << escapeField(e.dimension) << '\t' << look << '\t' << escapeField(e.model) << '\t' << escapeField(e.texture);
            f << '\n';
        }
        for (const auto& line : m_unknownLines) f << line << '\n';
        if (!f) return false;
    }
    std::error_code ec;
    fs::rename(tmp, file, ec);
    if (ec) {
        fs::remove(file, ec);
        fs::rename(tmp, file, ec);
    }
    return !ec;
}

int EntityManager::load(const std::string& worldDir) {
    clear();
    bsvfs::ifstream f(fs::path(worldDir) / "entities.txt", std::ios::binary);
    if (!f) return 0;
    std::string line;
    int n = 0;
    while (std::getline(f, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty() || line[0] == '#') continue;
        std::vector<std::string> parts;
        size_t start = 0;
        while (true) {
            const size_t tab = line.find('\t', start);
            parts.push_back(line.substr(start, tab == std::string::npos ? std::string::npos : tab - start));
            if (tab == std::string::npos) break;
            start = tab + 1;
        }
        if (parts.size() < 10) continue;
        const std::string typeName = unescapeField(parts[0]);
        if (!type(typeName)) { m_unknownLines.push_back(line); continue; }   // its mod isn't here today
        glm::vec3 pos;
        float yaw = 0.0f, health = 1.0f;
        try {
            pos = glm::vec3(std::stof(parts[1]), std::stof(parts[2]), std::stof(parts[3]));
            yaw = std::stof(parts[4]);
            health = std::stof(parts[5]);
        } catch (...) { continue; }
        const uint32_t id = spawn(typeName, pos);
        Entity* e = get(id);
        if (!e) continue;
        e->yaw = yaw;
        e->health = health;
        e->nametag = unescapeField(parts[6]);
        e->item = unescapeField(parts[7]);
        try { e->itemCount = std::stoi(parts[8]); } catch (...) { e->itemCount = 1; }
        e->saved = unescapeField(parts[9]);
        e->dimension = parts.size() >= 11 ? unescapeField(parts[10]) : std::string();   // which dimension
        if (!e->dimension.empty() && !dims::validName(e->dimension)) e->dimension.clear();
        try {
            if (parts.size() >= 13) {
                e->scale = std::clamp(std::stof(parts[11]), 0.05f, 20.0f);
                e->hitScale = std::clamp(std::stof(parts[12]), 0.05f, 20.0f);
            }
        } catch (...) {}
        if (parts.size() >= 15) { e->model = unescapeField(parts[13]); e->texture = unescapeField(parts[14]); }
        if (typeName == kItemType && (e->item.empty() || e->itemCount <= 0)) { m_entities.erase(id); continue; }
        ++n;
    }
    return n;
}

std::vector<uint32_t> EntityManager::trySpawning(float dt, const World& world, const std::vector<glm::vec3>& players,
                                                 const std::function<int(int, int, int)>& lightLevel, bool isDay,
                                                 bool enabled, const std::function<bool(int, int, int)>& skyVisible) {
    std::vector<uint32_t> spawned;
    if (!enabled || m_spawnRules.empty() || players.empty()) return spawned;
    float& timer = m_spawnTimers[m_only ? *m_only : std::string()];
    timer -= dt;
    if (timer > 0.0f) return spawned;
    const SpawnSettings& set = m_spawnSettings;
    timer = set.interval;
    std::map<std::string, std::string> categoryOf;          // kind -> its capped category
    for (const SpawnRule& r : m_spawnRules)
        if (set.caps.count(r.category)) categoryOf[r.type] = r.category;
    auto& reg = BlockRegistry::getInstance();

    for (const glm::vec3& player : players) {
        // No more than `cap` spawned mobs around any one player, and `caps` for each category
        int around = 0;
        std::map<std::string, int> inCategory;
        for (const auto& [id, e] : m_entities) {
            if (!here(e)) continue;
            const EntityType* t = type(e.type);
            if (t && t->despawn && glm::distance(e.pos, player) < 64.0f) ++around;
            const auto in = categoryOf.find(e.type);
            if (in != categoryOf.end() && glm::distance(e.pos, player) < kActiveRange) ++inCategory[in->second];
        }

        for (int attempt = 0; attempt < set.attempts; ++attempt) {
            const SpawnRule& rule = m_spawnRules[static_cast<size_t>(random01() * m_spawnRules.size()) % m_spawnRules.size()];
            const EntityType* t = type(rule.type);
            if (!t) continue;
            const auto capped = set.caps.find(rule.category);
            if (capped != set.caps.end() ? inCategory[rule.category] >= capped->second : around >= set.cap) continue;
            {   // only in its dimensions (the one being stepped now)
                const std::string here = m_only ? *m_only : dims::current();
                bool ok = false;
                for (const auto& d : rule.dimensions) if (d == "*" || d == here) { ok = true; break; }
                if (!ok) continue;
            }
            if ((rule.when == "day" && !isDay) || (rule.when == "night" && isDay)) continue;
            if (random01() > rule.chance) continue;
            // A column minDistance..maxDistance away
            const float angle = random01() * 6.2831853f;
            const float dist = set.minDistance + random01() * std::max(0.0f, set.maxDistance - set.minDistance);
            const int x = static_cast<int>(std::floor(player.x + std::cos(angle) * dist));
            const int z = static_cast<int>(std::floor(player.z + std::sin(angle) * dist));
            const int top = std::min(world.maxY() - 1, static_cast<int>(std::floor(player.y)) + 20);
            const int bottom = std::max(world.minY() + 1, static_cast<int>(std::floor(player.y)) - 30);
            if (!world.isLoaded({x, top, z})) continue;
            // Every spot in the column that fits: solid below, room for the mob
            std::vector<int> spots;
            const int needH = std::max(1, static_cast<int>(std::ceil(t->height)));
            for (int y = top; y >= bottom; --y) {
                if (y < rule.minY || y > rule.maxY) continue;
                const BlockId below = world.getBlockAt({x, y - 1, z});

                if (below == 0 || FluidRegistry::get().forBlock(below)) continue;
                const auto& bp = reg.getBlock(below);
                if (!bp.isWalkable) continue;
                if (!rule.onBlocks.empty() &&
                    std::find(rule.onBlocks.begin(), rule.onBlocks.end(), bp.name) == rule.onBlocks.end()) continue;
                bool room = true;
                for (int k = 0; k < needH && room; ++k) {
                    const BlockId id = world.getBlockAt({x, y + k, z});

                    if (id != 0 && (FluidRegistry::get().forBlock(id) || reg.getBlock(id).isWalkable)) room = false;
                }
                if (!room) continue;
                const int light = lightLevel(x, y, z);
                if (light < rule.minLight || light > rule.maxLight) continue;
                if (world.blockLightAbove({x, y, z}, rule.maxBlockLight)) continue;
                if (rule.canSpawn && !rule.canSpawn(x, y, z)) continue;
                if (rule.needsSky) {
                    const bool sky = skyVisible ? skyVisible(x, y, z) : light::sky(world.getLightAt({x, y, z})) >= 15;
                    if (!sky) continue;
                }
                spots.push_back(y);
            }
            if (spots.empty()) continue;
            const int y = spots[static_cast<size_t>(random01() * spots.size()) % spots.size()];
            const glm::vec3 at(x + 0.5f, static_cast<float>(y), z + 0.5f);
            bool tooClose = false;
            for (const auto& p : players) if (glm::distance(p, at) < set.minDistance) tooClose = true;
            if (tooClose) continue;
            int same = 0;
            for (const auto& [id, e] : m_entities) if (here(e) && e.type == rule.type && glm::distance(e.pos, at) < 48.0f) ++same;
            if (same >= rule.maxNearby) continue;
            const int group = rule.groupMin + static_cast<int>(random01() * (rule.groupMax - rule.groupMin + 1));
            for (int g = 0; g < std::max(1, group) && same + g < rule.maxNearby; ++g) {
                const glm::vec3 p = at + glm::vec3(g == 0 ? 0.0f : (random01() - 0.5f) * 3.0f, 0.0f,
                                                   g == 0 ? 0.0f : (random01() - 0.5f) * 3.0f);
                const float hw = t->width * 0.5f;
                if (g > 0 && !boxFree(world, glm::vec3(p.x - hw, p.y, p.z - hw), glm::vec3(p.x + hw, p.y + t->height, p.z + hw))) continue;
                // the rule's own say goes for every member of a pack, not only the first
                if (g > 0 && rule.canSpawn && !rule.canSpawn(static_cast<int>(std::floor(p.x)), y, static_cast<int>(std::floor(p.z)))) continue;
                const uint32_t id = spawn(rule.type, p);
                if (id) {
                    get(id)->yaw = random01() * 360.0f;
                    spawned.push_back(id);
                    if (capped != set.caps.end()) ++inCategory[rule.category]; else ++around;
                }
            }
        }
    }
    return spawned;
}
