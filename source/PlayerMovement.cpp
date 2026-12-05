#include "PlayerMovement.h"
#include "World.h"
#include "Block.h"
#include "Fluids.h"
#include "DoorShape.h"
#include "BlockShape.h"
#include <cmath>

// Moved here from Player::update unchanged, so singleplayer movement feels exactly the same.
void stepMovement(MoveState& state, const MoveInput& input, float deltaTime, const World& world) {
    if (deltaTime > kMaxMoveStep) deltaTime = kMaxMoveStep;
    if (deltaTime <= 0.0f) return;
    glm::vec3& position = state.position;
    glm::vec3& velocity = state.velocity;
    bool& grounded = state.grounded;

    // --- 1. CHECK IF PLAYER IS SUBMERGED IN A SWIMMABLE FLUID (water, lava, modded) ---
    bool inWater = false;
    float swimSpeed = 2.2f;
    int headX = static_cast<int>(std::floor(position.x));
    int headY = static_cast<int>(std::floor(position.y + 1.0f));
    int headZ = static_cast<int>(std::floor(position.z));
    BlockId blockAtHead = world.getBlockAt({headX, headY, headZ});
    FluidRegistry::get().ensureFresh();
    if (const FluidDef* fluid = FluidRegistry::get().forBlock(blockAtHead)) {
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
        const BlockId blockAtLegs = world.getBlockAt({headX, static_cast<int>(std::floor(position.y + 0.3f)), headZ});
        if (const FluidDef* f = FluidRegistry::get().forBlock(blockAtLegs)) legsInFluid = f->swimmable;
    }

    // --- 2. HANDLE INPUT & MOVEMENT DIRECTION ---
    const bool keyForward = input.down(MoveInput::Forward);
    const bool keyBack    = input.down(MoveInput::Back);
    const bool keyLeft    = input.down(MoveInput::Left);
    const bool keyRight   = input.down(MoveInput::Right);
    const bool keyJump    = input.down(MoveInput::Jump);
    const bool keySneak   = input.down(MoveInput::Sneak);
    const bool keySprint  = input.down(MoveInput::Sprint);
    const bool flying     = input.down(MoveInput::Fly);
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

    float speed = inWater ? swimSpeed : 4.3f;
    if (flying) {
        speed = keySprint ? 21.6f : 10.9f;  // Minecraft's flying speeds (blocks per second)
    } else if (!inWater && keySneak) {
        speed = 1.3f;                       // sneaking: slow walk
    } else if (!inWater && keySprint) {
        speed = 7.0f;
    }

    if (glm::length(moveDir) > 0.0f) {
        moveDir = glm::normalize(moveDir);
    }

    if (flying) {
        // Flying glides: speed builds up and dies away quickly instead of snapping
        const float k = 1.0f - std::exp(-12.0f * deltaTime);
        const glm::vec3 target(moveDir.x * speed, (keyJump ? 7.5f : 0.0f) - (keySneak ? 7.5f : 0.0f), moveDir.z * speed);
        velocity += (target - velocity) * k;
    } else {
        velocity.x = moveDir.x * speed;
        velocity.z = moveDir.z * speed;
    }

    // --- 3. GRAVITY, BUOYANCY & JUMPING/SWIMMING ---
    if (flying) {
        // no gravity: up and down come from Jump and Sneak above
    } else if (inWater) {
        float waterGravity = -4.0f;
        velocity.y += waterGravity * deltaTime;
        velocity.y *= 0.85f;

        if (keyJump) {
            velocity.y = 4.0f;              // swim up
        } else if (keySneak) {
            velocity.y = -3.0f;             // swim down
        }
    } else {
        float gravity = -22.0f * world.dimensionType().gravity;   // (a dimension's own gravity)
        if (!grounded) {
            velocity.y += gravity * deltaTime;
        }

        if (keyJump && grounded) {
            velocity.y = 8.0f;
            grounded = false;
        } else if (keyJump && legsInFluid) {
            // At the surface: a strong kick that climbs out of the water onto a ledge (like Minecraft), instead of
            // sinking back because the player isn't "on the ground"
            velocity.y = 6.5f;
            grounded = false;
        }
    }

    // --- 4. AXIS-SEPARATED AABB COLLISION RESOLUTION ---
    float playerWidth = 0.52f; // Slim profile to easily navigate caves and 1x1 shafts
    float playerHeight = 1.8f;
    float halfWidth = playerWidth / 2.0f;
    float skin = 0.02f;

    // A block's collision boxes in world coordinates (none = you can walk through it). Most
    // blocks are a full cube; doors their thin panel, slabs and stairs their parts (BlockShape.h).
    auto solidBoxes = [&](int x, int y, int z, shape::Box out[shape::kMaxBoxes]) {
        return shape::worldBoxes(world, x, y, z, isFluidBlock, out);
    };

    // --- Sneaking: don't walk off edges (Minecraft). On the ground, any horizontal move that
    //     would leave nothing under the player's feet is cut back, one axis at a time, so you can
    //     stand at the very edge of a block (and build out from it). ---
    // Is there something solid just under the player's feet if they stood at (px, pz)?
    auto supported = [&](float px, float pz) {
        const float x0 = px - halfWidth + skin, x1 = px + halfWidth - skin;
        const float z0 = pz - halfWidth + skin, z1 = pz + halfWidth - skin;
        const float yb = position.y - 0.06f;    // just below the feet
        const int y = static_cast<int>(std::floor(yb));
        for (int x = static_cast<int>(std::floor(x0)); x <= static_cast<int>(std::floor(x1)); ++x) {
            for (int z = static_cast<int>(std::floor(z0)); z <= static_cast<int>(std::floor(z1)); ++z) {
                shape::Box bs[shape::kMaxBoxes];
                const int nb = solidBoxes(x, y, z, bs);
                for (int bi = 0; bi < nb; ++bi) {
                const glm::vec3 mn = bs[bi].mn, mx = bs[bi].mx;
                if (x0 < mx.x && x1 > mn.x && z0 < mx.z && z1 > mn.z && yb < mx.y && yb >= mn.y - 0.001f) return true;
                }
            }
        }
        return false;
    };
    // (Standing on something right now - checked directly: the grounded flag alternates while
    // standing still)
    if (keySneak && !inWater && !flying && velocity.y <= 0.0f && supported(position.x, position.z)) {
        float dx = velocity.x * deltaTime, dz = velocity.z * deltaTime;
        constexpr float kStep = 0.05f;
        auto shrink = [&](float d) {
            if (std::fabs(d) <= kStep) return 0.0f;
            return d > 0.0f ? d - kStep : d + kStep;
        };
        while (dx != 0.0f && !supported(position.x + dx, position.z)) dx = shrink(dx);
        while (dz != 0.0f && !supported(position.x, position.z + dz)) dz = shrink(dz);
        while (dx != 0.0f && dz != 0.0f && !supported(position.x + dx, position.z + dz)) {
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
        float dirX = velocity.x;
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
        float dirZ = velocity.z;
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
        constexpr float kStepHeight = 0.6f;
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

    // --- Y Axis Collision & Move ---
    grounded = false;
    float dirY = velocity.y;                  // kept for the overlap check, as for x and z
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
    if (stopY) velocity.y = 0.0f;

    // --- VOID SAFETY NET ---
    if (position.y < -10.0f) {
        position = glm::vec3(8.0f, 75.0f, 8.0f);
        velocity = glm::vec3(0.0f);
        grounded = true;
    }
}
