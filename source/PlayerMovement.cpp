// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "PlayerMovement.h"
#include "World.h"
#include "Assembly.h"
#include "Block.h"
#include "Fluids.h"
#include "DoorShape.h"
#include "BlockShape.h"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <algorithm>

// Moved here from Player::update unchanged, so singleplayer movement feels exactly the same.
PhysicsMul g_LocalPhysics;
PlayerPhysicsParams g_PlayerPhysics;

const std::vector<PlayerPhysicsField>& playerPhysicsFields() {
    static const std::vector<PlayerPhysicsField> f = {
        { "walk", &PlayerPhysicsParams::walk, 0.0f, 50.0f },           { "sprint", &PlayerPhysicsParams::sprint, 0.0f, 80.0f },
        { "sneak", &PlayerPhysicsParams::sneak, 0.0f, 50.0f },         { "fly", &PlayerPhysicsParams::fly, 0.0f, 100.0f },
        { "fly_sprint", &PlayerPhysicsParams::flySprint, 0.0f, 150.0f }, { "fly_vertical", &PlayerPhysicsParams::flyVertical, 0.0f, 60.0f },
        { "fly_glide", &PlayerPhysicsParams::flyGlide, 0.5f, 100.0f }, { "jump", &PlayerPhysicsParams::jump, 0.0f, 40.0f },
        { "gravity", &PlayerPhysicsParams::gravity, -100.0f, 100.0f }, { "water_gravity", &PlayerPhysicsParams::waterGravity, -50.0f, 50.0f },
        { "water_drag", &PlayerPhysicsParams::waterDrag, 0.0f, 1.0f }, { "swim_up", &PlayerPhysicsParams::swimUp, 0.0f, 30.0f },
        { "swim_down", &PlayerPhysicsParams::swimDown, 0.0f, 30.0f },  { "surface_kick", &PlayerPhysicsParams::surfaceKick, 0.0f, 30.0f },
        { "step_height", &PlayerPhysicsParams::stepHeight, 0.0f, 1.25f },
        { "sneak_drop", &PlayerPhysicsParams::sneakDrop, 0.0f, 1.25f },
        { "sneak_height", &PlayerPhysicsParams::sneakHeight, 0.5f, 1.8f },
        { "glide_height", &PlayerPhysicsParams::glideHeight, 0.5f, 1.8f },
        { "swim_sprint", &PlayerPhysicsParams::swimSprint, 0.0f, 20.0f },
        { "swim_height", &PlayerPhysicsParams::swimHeight, 0.5f, 1.8f },
    };
    return f;
}
void PlayerPhysicsParams::sanitize() {
    for (const auto& f : playerPhysicsFields()) {
        float& v = this->*f.member;
        if (!std::isfinite(v)) v = PlayerPhysicsParams{}.*f.member;
        v = std::min(std::max(v, f.lo), f.hi);
    }
}
std::string PlayerPhysicsParams::encode() const {
    std::string out;
    for (const auto& f : playerPhysicsFields()) {
        char buf[48]; std::snprintf(buf, sizeof buf, "%s=%.4f;", f.name, this->*f.member); out += buf;
    }
    return out;
}
bool PlayerPhysicsParams::decode(const std::string& text) {
    PlayerPhysicsParams p;
    bool any = false;
    size_t i = 0;
    while (i < text.size()) {
        const size_t semi = text.find(';', i), end = semi == std::string::npos ? text.size() : semi;
        const std::string item = text.substr(i, end - i);
        const size_t eq = item.find('=');
        if (eq != std::string::npos) {
            const std::string key = item.substr(0, eq);
            char* stop = nullptr; const float v = std::strtof(item.c_str() + eq + 1, &stop);
            for (const auto& f : playerPhysicsFields()) if (key == f.name && stop != item.c_str() + eq + 1) { p.*f.member = v; any = true; }
        }
        i = end + 1;
    }
    if (!any) return false;
    p.sanitize();
    *this = p;
    return true;
}

void stepMovement(MoveState& state, const MoveInput& input, float deltaTime, const World& world) {
    if (deltaTime > kMaxMoveStep) deltaTime = kMaxMoveStep;
    if (deltaTime <= 0.0f) return;
    glm::vec3& position = state.position;
    glm::vec3& velocity = state.velocity;
    bool& grounded = state.grounded;

    // Standing on an assembly (a boat, a lift, a rocket): it carries the player by what it moved since the last step
    if (state.platform != 0) {
        const assembly::Set* asmSet = assembly::peek(&world);
        const assembly::Body* ab = asmSet ? asmSet->get(state.platform) : nullptr;
        if (ab && ab->rules.carries) {
            const glm::vec3 carried = ab->pos - state.platformPos;
            if (glm::dot(carried, carried) < 64.0f) position += carried;
            if (ab->spinRate != 0.0f) {     // a turning platform swings its riders round its pivot (free rotation, v60)
                const glm::vec3 pw = ab->pivotWorld();
                position = pw + glm::angleAxis(glm::radians(ab->spinRate * deltaTime), ab->spinAxis) * (position - pw);
            }
            state.platformPos = ab->pos;
        } else {
            state.platform = 0;
        }
    }

    // --- 1. CHECK IF PLAYER IS SUBMERGED IN A SWIMMABLE FLUID (water, lava, modded) ---
    bool inWater = false;
    float swimSpeed = 2.2f;   // (a fluid's own swim_speed replaces this)
    const PlayerPhysicsParams& pp = g_PlayerPhysics;
    int headX = static_cast<int>(std::floor(position.x));
    int headY = static_cast<int>(std::floor(position.y + 1.0f));
    int headZ = static_cast<int>(std::floor(position.z));

    FluidRegistry::get().ensureFresh();
    // (a cell of fluid, or a block holding it: waterlogged)
    auto fluidIn = [&](int y) { return FluidRegistry::get().cell(world.getBlockAt({headX, y, headZ}), world.getMetadataAt({headX, y, headZ})).fluid; };
    auto swimmableAt = [&](float y) { const FluidDef* f = fluidIn(static_cast<int>(std::floor(position.y + y))); return f && f->swimmable; };
    if (state.swimming) headY = static_cast<int>(std::floor(position.y + 0.3f));     // (lying flat: the body is low)
    if (const FluidDef* fluid = fluidIn(headY)) {
        if (fluid->swimmable) {
            inWater = true;
            swimSpeed = fluid->swimSpeed;
        }
    }
    auto isFluidBlock = [](BlockId id) { return FluidRegistry::get().forBlock(id) != nullptr; };

    // The legs are in a swimmable fluid but the chest is not: at the surface, or wading. (The check above is a block
    // above the feet, so at the surface it already says "not in water" while the feet are still a block below it.)
    bool legsInFluid = false;
    if (!inWater) {
        legsInFluid = swimmableAt(0.3f);
    }

    const glm::vec3 startVelocity = velocity;
    // --- 2. HANDLE INPUT & MOVEMENT DIRECTION ---
    const bool keyForward = input.down(MoveInput::Forward);
    const bool keyBack    = input.down(MoveInput::Back);
    const bool keyLeft    = input.down(MoveInput::Left);
    const bool keyRight   = input.down(MoveInput::Right);
    const bool keyJump    = input.down(MoveInput::Jump);
    const bool keySneak   = input.down(MoveInput::Sneak);
    const bool keySprint  = input.down(MoveInput::Sprint);
    const bool noClip    = input.noClip;                     // v43: a mode that moves through blocks (spectator)
    const bool flying     = input.down(MoveInput::Fly) || noClip;
    const float yaw = input.yaw;
    const float pitch = input.pitch;

    glm::vec3 forward(
        cos(glm::radians(yaw)) * cos(glm::radians(pitch)),
        sin(glm::radians(pitch)),
        sin(glm::radians(yaw)) * cos(glm::radians(pitch))
    );
    forward = glm::normalize(glm::vec3(forward.x, 0.0f, forward.z));
    glm::vec3 right = glm::normalize(glm::cross(forward, glm::vec3(0.0f, 1.0f, 0.0f)));

    glm::vec3 moveDir(0.0f);
    if (keyForward) moveDir += forward;
    if (keyBack)    moveDir -= forward;
    if (keyRight)   moveDir += right;
    if (keyLeft)    moveDir -= right;

    float speed = inWater ? swimSpeed : pp.walk;
    if (flying) {
        speed = keySprint ? pp.flySprint : pp.fly;  // Minecraft's flying speeds (blocks per second)
    } else if (!inWater && keySneak) {
        speed = pp.sneak;                   // sneaking: slow walk
    } else if (!inWater && keySprint) {
        speed = pp.sprint;
    }
    speed *= std::clamp(state.phys.speed, 0.0f, 10.0f);
    // What is underfoot slows walking and weakens a jump (register_block's speed_factor, jump_factor), even through
    // something low lying on it (a carpet, a slab). From the world alone, so server and prediction agree.
    float groundJump = 1.0f;
    if (!flying && !inWater) {
        float groundSpeed = 1.0f;
        const int ux = static_cast<int>(std::floor(position.x)), uz = static_cast<int>(std::floor(position.z));
        for (const float below : { 0.05f, 0.55f }) {
            const BlockId id = world.getBlockAt({ux, static_cast<int>(std::floor(position.y - below)), uz});
            if (id == 0) continue;
            const BlockProperty& under = BlockRegistry::getInstance().getBlock(id);
            groundSpeed = std::min(groundSpeed, under.speedFactor);
            groundJump = std::min(groundJump, under.jumpFactor);
        }
        speed *= groundSpeed;
    }
    if (inWater && !flying) speed *= std::clamp(state.phys.swim, 0.0f, 10.0f);

    if (glm::length(moveDir) > 0.0f) {
        moveDir = glm::normalize(moveDir);
    }

    // Sprint-swimming: started with the head under, kept up while both keys are held and there is water to be in
    state.swimming = pp.swimSprint > 0.0f && !flying && keySprint && keyForward && (inWater || (state.swimming && legsInFluid));
    const bool swimming = state.swimming;

    if (flying) {
        // Flying glides: speed builds up and dies away quickly instead of snapping
        const float k = 1.0f - std::exp(-pp.flyGlide * deltaTime);
        const glm::vec3 target(moveDir.x * speed, (keyJump ? pp.flyVertical : 0.0f) - (keySneak ? pp.flyVertical : 0.0f), moveDir.z * speed);
        velocity += (target - velocity) * k;
    } else {
        // A slippery block underfoot (register_block's slipperiness): speed builds up and dies away slowly. Looks up
        // to two blocks down, so a jump over ice keeps its speed. Worked out from the world alone, so the server and
        // a guest's own prediction agree.
        float slip = 0.0f;
        if (!inWater && !legsInFluid) {
            const int underX = static_cast<int>(std::floor(position.x)), underZ = static_cast<int>(std::floor(position.z));
            const int underY = static_cast<int>(std::floor(position.y - 0.05f));
            for (int d = 0; d <= 2; ++d) {
                const BlockId under = world.getBlockAt({underX, underY - d, underZ});
                if (under == 0) continue;
                slip = BlockRegistry::getInstance().getBlock(under).slipperiness;
                break;
            }
        }
        if (slip > 0.0f) {
            // Minecraft keeps slipperiness x 0.91 of the speed each 1/20 second
            const float rate = -std::log(std::clamp(slip * 0.91f, 0.01f, 0.999f)) * 20.0f;
            const float k = 1.0f - std::exp(-rate * deltaTime);
            velocity.x += (moveDir.x * speed - velocity.x) * k;
            velocity.z += (moveDir.z * speed - velocity.z) * k;
        } else {
            velocity.x = moveDir.x * speed;
            velocity.z = moveDir.z * speed;
        }
    }
    if (swimming) {
        const float up = glm::radians(std::clamp(pitch, -89.0f, 89.0f));
        const float s = pp.swimSprint * std::clamp(state.phys.speed, 0.0f, 10.0f) * std::clamp(state.phys.swim, 0.0f, 10.0f);
        velocity.x = forward.x * std::cos(up) * s;
        velocity.z = forward.z * std::cos(up) * s;
        velocity.y = std::sin(up) * s;
        if (velocity.y > 0.0f && !swimmableAt(0.55f)) velocity.y = 0.0f;      // (stays at the surface)
    }
    // Gliding on wings (Minecraft's elytra, worked in twentieths of a second): looking down gains speed, looking
    // up turns speed back into height, and the flight turns toward where you look
    if (state.phys.glide && (flying || inWater || grounded)) state.phys.glide = false;
    const bool gliding = state.phys.glide;
    float glideY = 0.0f;
    if (gliding) {
        const float t = deltaTime * 20.0f;
        glm::vec3 v = startVelocity / 20.0f;                          // blocks a tick
        const float up = glm::radians(std::clamp(pitch, -89.9f, 89.9f));
        const float flat = std::cos(up), c2 = flat * flat;
        const glm::vec2 dir(std::cos(glm::radians(yaw)), std::sin(glm::radians(yaw)));
        const float speedFlat = std::sqrt(v.x * v.x + v.z * v.z);
        v.y += (-0.08f + c2 * 0.06f) * t;
        if (v.y < 0.0f) { const float d = v.y * -0.1f * c2 * t; v.y += d; v.x += dir.x * d; v.z += dir.y * d; }
        if (up > 0.0f) { const float d = speedFlat * std::sin(up) * 0.04f * t; v.y += d * 3.2f; v.x -= dir.x * d; v.z -= dir.y * d; }
        const float turn = std::min(1.0f, 0.1f * t);
        v.x += (dir.x * speedFlat - v.x) * turn;
        v.z += (dir.y * speedFlat - v.z) * turn;
        v.x *= std::pow(0.99f, t); v.y *= std::pow(0.98f, t); v.z *= std::pow(0.99f, t);
        velocity.x = v.x * 20.0f;
        velocity.z = v.z * 20.0f;
        glideY = v.y * 20.0f;
    }
    if (state.shove.x != 0.0f || state.shove.y != 0.0f) {          // knockback
        velocity.x += state.shove.x;
        velocity.z += state.shove.y;
        state.shove *= std::exp(-5.0f * deltaTime);
        if (glm::length(state.shove) < 0.1f) state.shove = glm::vec2(0.0f);
    }

    // v43: no-clip: the glide above is all the movement there is; nothing is solid, nothing pulls down
    if (noClip) {
        position += velocity * deltaTime;
        grounded = false;
        return;
    }

    // --- 3. GRAVITY, BUOYANCY & JUMPING/SWIMMING ---
    // velocity.y is the speed at the end of this step (at its start, on a take-off). The distance fallen or risen is
    // worked out for the whole step (fallShift), so a jump is as high at 10 frames a second as at 200.
    float fallShift = 0.0f;
    if (flying) {
        // no gravity: up and down come from Jump and Sneak above
    } else if (gliding) {
        velocity.y = glideY;
        grounded = false;
    } else if (state.phys.lift > 0.0f && !inWater) {
        velocity.y += (state.phys.lift - velocity.y) * std::min(1.0f, deltaTime * 6.0f);
        grounded = false;
    } else if (swimming) {
        // (no sinking: the way you look is the way you go)
    } else if (inWater) {
        float waterGravity = -pp.waterGravity;
        velocity.y += waterGravity * deltaTime;
        velocity.y *= pp.waterDrag;

        if (keyJump) {
            velocity.y = pp.swimUp;             // swim up
        } else if (keySneak) {
            velocity.y = -pp.swimDown;          // swim down
        }
    } else {
        float gravity = -pp.gravity * world.dimensionType().gravity * std::clamp(state.phys.gravity, -2.0f, 4.0f);   // (a dimension's own gravity)
        if (!grounded) {
            velocity.y += gravity * deltaTime;
            fallShift = -0.5f * gravity * deltaTime;
        }

        if (keyJump && grounded) {
            velocity.y = pp.jump * std::clamp(state.phys.jump, 0.0f, 4.0f) * groundJump;
            velocity.y += gravity * deltaTime;           // (the speed at the end of this first step, too)
            fallShift = -0.5f * gravity * deltaTime;
            grounded = false;
        } else if (keyJump && legsInFluid) {
            // At the surface: a strong kick that climbs out of the water onto a ledge (like Minecraft), instead of
            // sinking back because the player isn't "on the ground"
            velocity.y = pp.surfaceKick;
            grounded = false;
        }
    }

    // Water that carries you (a block's `current`), and a limit on how fast you fall (slow falling)
    if (!flying) {
        const BlockId at = world.getBlockAt({headX, static_cast<int>(std::floor(position.y + 0.3f)), headZ});
        const float current = at != 0 ? BlockRegistry::getInstance().getBlock(at).current : 0.0f;
        if (current != 0.0f) {
            velocity.y += (current - velocity.y) * std::min(1.0f, deltaTime * 8.0f);
            fallShift = 0.0f;
            grounded = false;
        }
        if (state.phys.maxFall > 0.0f && velocity.y < -state.phys.maxFall && !gliding) { velocity.y = -state.phys.maxFall; fallShift = 0.0f; }
    }

    // --- 4. AXIS-SEPARATED AABB COLLISION RESOLUTION ---
    const float size = state.phys.size > 0.0f ? state.phys.size : 1.0f;
    float playerWidth = 0.52f * size; // Slim profile to easily navigate caves and 1x1 shafts
    float playerHeight = 1.8f * size;
    float halfWidth = playerWidth / 2.0f;
    float skin = 0.02f;

    // A block's collision boxes in world coordinates (none = you can walk through it). Most
    // blocks are a full cube; doors their thin panel, slabs and stairs their parts (BlockShape.h).
    const assembly::Set* assemblies = assembly::peek(&world);      // (null nearly always)
    auto solidBoxes = [&](int x, int y, int z, shape::Box out[shape::kMaxBoxes]) {
        int n = shape::worldBoxes(world, x, y, z, isFluidBlock, out);
        if (n > 0) {                       // a platform holds up only feet that are on top of it, and lets a sneaker drop through
            const BlockId id = world.getBlockAt({x, y, z});
            if (id != 0 && BlockRegistry::getInstance().getBlock(id).platform) {
                const bool sneaking = input.down(MoveInput::Sneak);
                int kept = 0;
                for (int i = 0; i < n; ++i) if (!sneaking && position.y >= out[i].mx.y - 0.05f) out[kept++] = out[i];
                n = kept;
            }
        }
        if (assemblies && n < shape::kMaxBoxes) n += assemblies->collect(x, y, z, out + n, shape::kMaxBoxes - n);     // assemblies are solid too
        return n;
    };

    // Sneaking and gliding can make the player shorter (sneak_height, glide_height). There is no rising where there is
    // no room: the player stays as tall as fits. Worked out from the position and keys alone, so server and guest agree.
    const float sneakH = std::min(pp.sneakHeight, 1.8f) * size, glideH = std::min(pp.glideHeight, 1.8f) * size;
    const float swimH = std::min(pp.swimHeight, 1.8f) * size;
    const float standH = 1.8f * size;
    if (!noClip && (sneakH < standH || glideH < standH || swimH < standH)) {
        auto fits = [&](float h) {
            const float x0 = position.x - halfWidth + skin, x1 = position.x + halfWidth - skin;
            const float z0 = position.z - halfWidth + skin, z1 = position.z + halfWidth - skin;
            const float y0 = position.y + skin, y1 = position.y + h - skin;
            shape::Box boxes[shape::kMaxBoxes];
            for (int bx = static_cast<int>(std::floor(x0)); bx <= static_cast<int>(std::floor(x1)); ++bx)
                for (int by = static_cast<int>(std::floor(y0)) - 1; by <= static_cast<int>(std::floor(y1)); ++by)
                    for (int bz = static_cast<int>(std::floor(z0)); bz <= static_cast<int>(std::floor(z1)); ++bz) {
                        const int n = solidBoxes(bx, by, bz, boxes);
                        for (int i = 0; i < n; ++i)
                            if (x0 < boxes[i].mx.x && x1 > boxes[i].mn.x && y0 < boxes[i].mx.y && y1 > boxes[i].mn.y &&
                                z0 < boxes[i].mx.z && z1 > boxes[i].mn.z) return false;
                    }
            return true;
        };
        playerHeight = state.phys.glide ? glideH : swimming ? swimH : (keySneak && !flying && !inWater) ? sneakH : standH;
        if (!fits(playerHeight)) {
            float lower[3] = { sneakH, glideH, swimH };
            std::sort(lower, lower + 3, std::greater<float>());
            for (float h : lower) if (h < playerHeight && fits(h)) { playerHeight = h; break; }
        }
    }
    state.height = playerHeight;

    // An assembly that moves into the player pushes them ahead of it (its own motion decides the side); one that is not moving
    // lets them leave by the nearest side. A player standing on its top (feet on its top face) is not inside it.
    if (assemblies && assemblies->pushes()) {
        for (int pass = 0; pass < 6; ++pass) {
            bool moved = false;
            for (const auto& bp : assemblies->all()) {
                const assembly::Body& b = *bp;
                if (!b.rules.solid || !b.rules.pushes) continue;
                for (const auto& hb : assembly::hullOf(b)) {
                    const glm::vec3 mn = hb.mn + b.pos, mx = hb.mx + b.pos;
                    glm::vec3 bvel = b.vel;      // (a turning body also moves by its spin: tangent at this box)
                    if (b.spinRate != 0.0f) bvel += glm::cross(b.spinAxis * glm::radians(b.spinRate), (mn + mx) * 0.5f - b.pivotWorld());
                    const float x0 = position.x - halfWidth + skin, x1 = position.x + halfWidth - skin;
                    const float z0 = position.z - halfWidth + skin, z1 = position.z + halfWidth - skin;
                    if (!(x0 < mx.x && x1 > mn.x && z0 < mx.z && z1 > mn.z)) continue;
                    if (!(position.y + skin < mx.y - 0.05f && position.y + playerHeight - skin > mn.y)) continue;
                    const float cx = (mn.x + mx.x) * 0.5f, cz = (mn.z + mx.z) * 0.5f;
                    int axis; float dir;
                    const bool byX = std::fabs(bvel.x) >= std::fabs(bvel.z);
                    const float v = byX ? bvel.x : bvel.z;
                    if (std::fabs(v) > 0.05f && (byX ? (v > 0.0f ? position.x >= cx : position.x <= cx) : (v > 0.0f ? position.z >= cz : position.z <= cz))) {
                        axis = byX ? 0 : 2; dir = v > 0.0f ? 1.0f : -1.0f;               // ahead of it: pushed on
                    } else {
                        const float px = std::min(x1 - mn.x, mx.x - x0), pz = std::min(z1 - mn.z, mx.z - z0);
                        axis = px <= pz ? 0 : 2;
                        dir = axis == 0 ? (position.x < cx ? -1.0f : 1.0f) : (position.z < cz ? -1.0f : 1.0f);
                    }
                    if (axis == 0) position.x = dir > 0.0f ? mx.x + halfWidth - skin + 0.001f : mn.x - halfWidth + skin - 0.001f;
                    else position.z = dir > 0.0f ? mx.z + halfWidth - skin + 0.001f : mn.z - halfWidth + skin - 0.001f;
                    if (axis == 0) velocity.x = dir > 0.0f ? std::max(velocity.x, bvel.x) : std::min(velocity.x, bvel.x);
                    else velocity.z = dir > 0.0f ? std::max(velocity.z, bvel.z) : std::min(velocity.z, bvel.z);
                    moved = true;
                }
            }
            if (!moved) break;
        }
    }

    // --- Sneaking: don't walk off edges (Minecraft). On the ground, any horizontal move that
    //     would leave nothing under the player's feet is cut back, one axis at a time, so you can
    //     stand at the very edge of a block (and build out from it). ---
    // Is there something solid just under the player's feet if they stood at (px, pz)?
    auto supported = [&](float px, float pz, float depth) {
        const float x0 = px - halfWidth + skin, x1 = px + halfWidth - skin;
        const float z0 = pz - halfWidth + skin, z1 = pz + halfWidth - skin;
        const float yb = position.y - depth;    // the lowest a floor may be
        const int yLo = static_cast<int>(std::floor(yb)), yHi = static_cast<int>(std::floor(position.y - 0.001f));
        for (int y = yLo; y <= yHi; ++y) for (int x = static_cast<int>(std::floor(x0)); x <= static_cast<int>(std::floor(x1)); ++x) {
            for (int z = static_cast<int>(std::floor(z0)); z <= static_cast<int>(std::floor(z1)); ++z) {
                shape::Box bs[shape::kMaxBoxes];
                const int nb = solidBoxes(x, y, z, bs);
                for (int bi = 0; bi < nb; ++bi) {
                const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                if (x0 < mx.x && x1 > mn.x && z0 < mx.z && z1 > mn.z && yb < mx.y && position.y - 0.001f >= mn.y) return true;
                }
            }
        }
        return false;
    };
    // (Standing on something right now - checked directly: the grounded flag alternates while
    // standing still)
    if (keySneak && !inWater && !flying && velocity.y <= 0.0f && supported(position.x, position.z, 0.06f)) {
        const float drop = std::max(0.06f, g_PlayerPhysics.sneakDrop + 0.01f);
        float dx = velocity.x * deltaTime, dz = velocity.z * deltaTime;
        constexpr float kStep = 0.05f;
        auto shrink = [&](float d) {
            if (std::fabs(d) <= kStep) return 0.0f;
            return d > 0.0f ? d - kStep : d + kStep;
        };
        while (dx != 0.0f && !supported(position.x + dx, position.z, drop)) dx = shrink(dx);
        while (dz != 0.0f && !supported(position.x, position.z + dz, drop)) dz = shrink(dz);
        while (dx != 0.0f && dz != 0.0f && !supported(position.x + dx, position.z + dz, drop)) {
            dx = shrink(dx);
            dz = shrink(dz);
        }
        velocity.x = dx / deltaTime;
        velocity.z = dz / deltaTime;
    }

    // --- Swept movement along one axis (0 = x, 1 = y, 2 = z) ---
    // Moving the box by the whole step and only then looking for overlaps lets a fast player
    // (falling, sprint-flying) pass through anything thinner than one step, like a 3-pixel door.
    // So first the box is swept along the axis: every solid shape ahead of it that it overlaps
    // on the other two axes can stop it, and the nearest one does. The overlap checks after each
    // move (unchanged) still handle being inside a block already (placed on you, a door closing).
    // Returns the allowed movement; `hit` = it was cut short by a contact.
    auto sweepAxis = [&](int axis, float d, bool& hit) -> float {
        hit = false;
        if (d == 0.0f) return 0.0f;
        constexpr float kGap = 0.001f;     // the old resolution stops this far from walls (x, z)
        constexpr float kAhead = 0.01f;    // shapes overlapping less than this count as ahead
        // The box, with the same skins the overlap checks below use on the axes not moving
        const float bx0 = position.x - halfWidth, bx1 = position.x + halfWidth;
        const float by0 = position.y, by1 = position.y + playerHeight;
        const float bz0 = position.z - halfWidth, bz1 = position.z + halfWidth;
        float lo[3] = { bx0 + skin, by0 + skin, bz0 + skin };
        float hi[3] = { bx1 - skin, by1 - skin, bz1 - skin };
        const float boxLo[3] = { bx0, by0, bz0 }, boxHi[3] = { bx1, by1, bz1 };
        // Cells the sweep passes through
        lo[axis] = d > 0.0f ? boxHi[axis] - kAhead : boxLo[axis] + d;
        hi[axis] = d > 0.0f ? boxHi[axis] + d : boxLo[axis] + kAhead;
        float allowed = d;
        for (int x = static_cast<int>(std::floor(lo[0])); x <= static_cast<int>(std::floor(hi[0])); ++x) {
            for (int y = static_cast<int>(std::floor(lo[1])); y <= static_cast<int>(std::floor(hi[1])); ++y) {
                for (int z = static_cast<int>(std::floor(lo[2])); z <= static_cast<int>(std::floor(hi[2])); ++z) {
                    shape::Box bs[shape::kMaxBoxes];
                    const int nb = solidBoxes(x, y, z, bs);
                    for (int bi = 0; bi < nb; ++bi) {
                    const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                    // Must overlap the box on the two other axes (same tests as below)
                    bool across = true;
                    for (int k = 0; k < 3 && across; ++k) {
                        if (k == axis) continue;
                        const float sLo = (k == 1) ? by0 + skin : boxLo[k] + skin;
                        const float sHi = boxHi[k] - skin;
                        across = sLo < mx[k] && sHi > mn[k];
                    }
                    if (!across) continue;
                    if (d > 0.0f) {
                        if (mn[axis] < boxHi[axis] - kAhead) continue;          // already inside it: below
                        const float gap = (axis == 1) ? 0.0f : kGap;
                        const float stop = std::max(0.0f, mn[axis] - gap - boxHi[axis]);
                        if (stop < allowed) { allowed = stop; hit = true; }
                    } else {
                        if (mx[axis] > boxLo[axis] + kAhead) continue;          // already inside it: below
                        const float gap = (axis == 1) ? 0.0f : kGap;
                        const float stop = std::min(0.0f, mx[axis] + gap - boxLo[axis]);
                        if (stop > allowed) { allowed = stop; hit = true; }
                    }
                    }
                }
            }
        }
        return allowed;
    };

    // --- Horizontal moves (x, then z). stopX / stopZ: something was in the way ---
    bool stopX = false, stopZ = false;
    auto moveHorizontal = [&]() {
        // --- X Axis Collision & Move ---
        // The direction of this move is kept until the overlap check below has used it: the check
        // pushes out against the direction of travel, and must still do so after the sweep hit
        // something. Velocity is cleared only once both are done.
        float dirX = std::fabs(velocity.x) > 0.001f ? velocity.x : 0.0f;
        stopX = false;
        {
            bool hit = false;
            position.x += sweepAxis(0, velocity.x * deltaTime, hit);
            stopX = hit;
        }
        {
            const float x0 = position.x - halfWidth + skin, x1 = position.x + halfWidth - skin;
            const float y0 = position.y + skin, y1 = position.y + playerHeight - skin;
            const float z0 = position.z - halfWidth + skin, z1 = position.z + halfWidth - skin;
            for (int x = static_cast<int>(std::floor(x0)); x <= static_cast<int>(std::floor(x1)); ++x) {
                for (int y = static_cast<int>(std::floor(y0)); y <= static_cast<int>(std::floor(y1)); ++y) {
                    for (int z = static_cast<int>(std::floor(z0)); z <= static_cast<int>(std::floor(z1)); ++z) {
                        shape::Box bs[shape::kMaxBoxes];
                        const int nb = solidBoxes(x, y, z, bs);
                        for (int bi = 0; bi < nb; ++bi) {
                        const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                        if (!(x0 < mx.x && x1 > mn.x && y0 < mx.y && y1 > mn.y && z0 < mx.z && z1 > mn.z)) continue;
                        if (dirX > 0.0f) {
                            position.x = mn.x - halfWidth - 0.001f;
                            dirX = 0.0f;
                            stopX = true;
                        } else if (dirX < 0.0f) {
                            position.x = mx.x + halfWidth + 0.001f;
                            dirX = 0.0f;
                            stopX = true;
                        }
                        }
                    }
                }
            }
        }
        if (stopX) velocity.x = 0.0f;

        // --- Z Axis Collision & Move ---
        // The direction of this move is kept until the overlap check below has used it: the check
        // pushes out against the direction of travel, and must still do so after the sweep hit
        // something. Velocity is cleared only once both are done.
        float dirZ = std::fabs(velocity.z) > 0.001f ? velocity.z : 0.0f;
        stopZ = false;
        {
            bool hit = false;
            position.z += sweepAxis(2, velocity.z * deltaTime, hit);
            stopZ = hit;
        }
        {
            const float x0 = position.x - halfWidth + skin, x1 = position.x + halfWidth - skin;
            const float y0 = position.y + skin, y1 = position.y + playerHeight - skin;
            const float z0 = position.z - halfWidth + skin, z1 = position.z + halfWidth - skin;
            for (int x = static_cast<int>(std::floor(x0)); x <= static_cast<int>(std::floor(x1)); ++x) {
                for (int y = static_cast<int>(std::floor(y0)); y <= static_cast<int>(std::floor(y1)); ++y) {
                    for (int z = static_cast<int>(std::floor(z0)); z <= static_cast<int>(std::floor(z1)); ++z) {
                        shape::Box bs[shape::kMaxBoxes];
                        const int nb = solidBoxes(x, y, z, bs);
                        for (int bi = 0; bi < nb; ++bi) {
                        const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                        if (!(x0 < mx.x && x1 > mn.x && y0 < mx.y && y1 > mn.y && z0 < mx.z && z1 > mn.z)) continue;
                        if (dirZ > 0.0f) {
                            position.z = mn.z - halfWidth - 0.001f;
                            dirZ = 0.0f;
                            stopZ = true;
                        } else if (dirZ < 0.0f) {
                            position.z = mx.z + halfWidth + 0.001f;
                            dirZ = 0.0f;
                            stopZ = true;
                        }
                        }
                    }
                }
            }
        }
        if (stopZ) velocity.z = 0.0f;
    };

    // Stepping up (up to 0.6 of a block): on the ground and walked into something low - a
    // slab, a stair, a path's edge - the move is tried again lifted by up to a step, then set
    // down on whatever is there. Kept only if it got further than the move along the ground.
    const glm::vec3 startPos = position, startVel = velocity;
    moveHorizontal();
    if (grounded && !flying && (stopX || stopZ)) {
        const float kStepHeight = state.phys.step > 0.0f ? state.phys.step : pp.stepHeight;
        const glm::vec3 flatPos = position, flatVel = velocity;
        const bool flatStopX = stopX, flatStopZ = stopZ;
        position = startPos;
        velocity = startVel;
        bool hit = false;
        const float up = sweepAxis(1, kStepHeight, hit);
        position.y += up;
        moveHorizontal();
        position.y += sweepAxis(1, -up, hit);              // down onto the step
        auto flatDist = [&](const glm::vec3& p) { return glm::length(glm::vec2(p.x - startPos.x, p.z - startPos.z)); };
        const bool better = up > 0.01f && flatDist(position) > flatDist(flatPos) + 0.001f && position.y > startPos.y + 0.01f;
        if (!better) {
            position = flatPos;
            velocity = flatVel;
            stopX = flatStopX;
            stopZ = flatStopZ;
        }
    }

    // Against the side of a sticky wall (register_block's wall_slide): you slide down it slowly
    if (!flying && !grounded && velocity.y < 0.0f) {
        const float reach = halfWidth + 0.09f;
        float limit = 0.0f;
        for (int x = static_cast<int>(std::floor(position.x - reach)); x <= static_cast<int>(std::floor(position.x + reach)); ++x)
        for (int z = static_cast<int>(std::floor(position.z - reach)); z <= static_cast<int>(std::floor(position.z + reach)); ++z)
        for (int y = static_cast<int>(std::floor(position.y)); y <= static_cast<int>(std::floor(position.y + 1.0f)); ++y) {
            if (x == static_cast<int>(std::floor(position.x)) && z == static_cast<int>(std::floor(position.z))) continue;
            const BlockId id = world.getBlockAt({x, y, z});
            if (id == 0) continue;
            const float w = BlockRegistry::getInstance().getBlock(id).wallSlide;
            if (w > 0.0f) limit = limit > 0.0f ? std::min(limit, w) : w;
        }
        if (limit > 0.0f && velocity.y < -limit) { velocity.y = -limit; fallShift = 0.0f; }
    }

    // --- Y Axis Collision & Move ---
    grounded = false;
    float dirY = velocity.y + (velocity.y != 0.0f ? fallShift : 0.0f);   // kept for the overlap check, as for x and z
    bool stopY = false;
    {
        bool hit = false;
        position.y += sweepAxis(1, dirY * deltaTime, hit);
        if (hit) {
            stopY = true;
            if (dirY < 0.0f) grounded = true;   // landed on the first thing below
        }
    }
    {
        const float x0 = position.x - halfWidth + skin, x1 = position.x + halfWidth - skin;
        const float y0 = position.y, y1 = position.y + playerHeight - skin;
        const float z0 = position.z - halfWidth + skin, z1 = position.z + halfWidth - skin;
        for (int x = static_cast<int>(std::floor(x0)); x <= static_cast<int>(std::floor(x1)); ++x) {
            for (int y = static_cast<int>(std::floor(y0)); y <= static_cast<int>(std::floor(y1)); ++y) {
                for (int z = static_cast<int>(std::floor(z0)); z <= static_cast<int>(std::floor(z1)); ++z) {
                    shape::Box bs[shape::kMaxBoxes];
                    const int nb = solidBoxes(x, y, z, bs);
                    for (int bi = 0; bi < nb; ++bi) {
                    const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                    if (!(x0 < mx.x && x1 > mn.x && y0 < mx.y && y1 >= mn.y && z0 < mx.z && z1 > mn.z)) continue;
                    // Going up, only something above can be bumped into. A ledge the feet are still a hair below is
                    // not a ceiling: treating it as one threw the player 1.8 down, into the wall and out of the world
                    // (climbing a ladder, or jumping onto a block).
                    if (dirY > 0.0f && mn.y < position.y + playerHeight * 0.5f) continue;
                    if (dirY < 0.0f) {
                        position.y = mx.y;
                        dirY = 0.0f;
                        stopY = true;
                        grounded = true;
                    } else if (dirY > 0.0f) {
                        position.y = mn.y - playerHeight;
                        dirY = 0.0f;
                        stopY = true;
                    }
                    }
                }
            }
        }
    }
    if (stopY) {
        // (register_block's bounce: a hard enough landing on it sends you back up, unless you are sneaking)
        float spring = 0.0f;
        if (grounded && velocity.y < -3.0f && !keySneak && !flying) {
            const BlockId under = world.getBlockAt({static_cast<int>(std::floor(position.x)),
                static_cast<int>(std::floor(position.y - 0.05f)), static_cast<int>(std::floor(position.z))});
            if (under != 0) spring = BlockRegistry::getInstance().getBlock(under).bounce;
        }
        velocity.y = spring > 0.0f ? -velocity.y * spring : 0.0f;
        if (spring > 0.0f) grounded = false;
    }

    // What is the player standing on? An assembly carries them next step.
    // (Not by the grounded flag: it flickers while one stands still. The feet being on its top is what counts.)
    if (assemblies && !flying) {
        const uint32_t on = assemblies->supporting(position, halfWidth);
        if (on != 0 && on != state.platform) { state.platform = on; if (const assembly::Body* ab = assemblies->get(on)) state.platformPos = ab->pos; }
        else if (on == 0) state.platform = 0;
    } else if (state.platform != 0) {
        state.platform = 0;
    }

    // --- VOID SAFETY NET ---
    if (position.y < static_cast<float>(world.minY()) - 10.0f) {   // (world.set_height may put the floor far below 0)
        position = glm::vec3(8.0f, 75.0f, 8.0f);
        velocity = glm::vec3(0.0f);
        grounded = true;
    }
}
