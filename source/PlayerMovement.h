// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Player movement as a pure function: the same input on the same world always gives the
// same result. The client runs it to move instantly (prediction); the server runs it too
// and its result is the real one (it corrects the client if they disagree).

#include <glm/glm.hpp>
#include <cstdint>
#include <string>
#include <vector>

class World;
struct GLFWwindow;

struct MoveInput {
    enum Key : uint8_t {
        Forward = 1, Back = 2, Left = 4, Right = 8, Jump = 16, Sneak = 32, Sprint = 64,
        Fly = 128,        // creative flying: no gravity, Jump rises, Sneak sinks (the server only
                          // accepts it from players in creative mode)
    };
    uint8_t keys = 0;     // Key flags held this frame
    float yaw = 0.0f;     // facing (degrees) - decides which way "forward" is
    float pitch = 0.0f;   // looking up/down (only used to show where the player looks)

    bool noClip = false;  // v43: spectator-style: fly through blocks (not sent: client and server each take it from the player's game mode)

    bool down(Key k) const { return (keys & k) != 0; }
};

// Movement keys the player may use (all by default); set with engine.set_player_controls
extern uint8_t g_MoveKeyMask;

// Multipliers mods can set (status effects: speed, jump boost, slow falling). 1 = normal.
// The server keeps one per player and sends it with every position acknowledgement, so the client moves the same way.
struct PhysicsMul {
    float speed = 1.0f;     // walking, sprinting, sneaking, swimming speed
    float jump = 1.0f;      // jump take-off speed
    float gravity = 1.0f;   // 0 = floats, 0.2 = slow falling
    float swim = 1.0f;      // speed in a swimmable fluid, on top of `speed`
    float lift = 0.0f;      // above 0: rises at this many blocks a second instead of falling (levitation)
    float maxFall = 0.0f;   // above 0: never falls faster than this (blocks a second)
    bool glide = false;     // gliding on wings (engine.set_player_gliding): ends on landing or in a fluid
    float size = 1.0f;      // how big the player is: hitbox, eyes and model (engine.set_player_body)
    float step = 0.0f;      // above 0: walks up ledges this high, instead of the game's step_height
};
extern PhysicsMul g_LocalPhysics;   // what this computer's own player uses (set by engine.set_player_physics, or by the server)

// The numbers behind how a player moves. They are data, not code: a game's Lua sets them with
// player_physics.set{...} (mods/base/physics.lua holds the defaults), the server keeps them in one place and
// sends them to joined clients (shared key "engine:player_physics") so both sides move the same way.
// The defaults here are the values the engine always had, so nothing changes if no mod sets them.
struct PlayerPhysicsParams {
    float walk = 4.3f;            // blocks per second
    float sprint = 7.0f;
    float sneak = 1.3f;
    float fly = 10.9f;            // creative flying
    float flySprint = 21.6f;
    float flyVertical = 7.5f;     // up (Jump) and down (Sneak) while flying
    float flyGlide = 12.0f;       // how fast flying speed builds up and dies away (higher = snappier)
    float jump = 8.0f;            // take-off speed
    float gravity = 22.0f;        // blocks per second per second (times the dimension's gravity and the player's multiplier)
    float waterGravity = 4.0f;    // sink rate in swimmable fluid
    float waterDrag = 0.85f;      // vertical speed kept each step in a fluid (1 = none)
    float swimUp = 4.0f;          // Jump in a fluid
    float swimDown = 3.0f;        // Sneak in a fluid
    float surfaceKick = 6.5f;     // Jump with the legs in a fluid: climbs out onto a ledge
    float stepHeight = 0.6f;      // walks up ledges this high without jumping
    float sneakDrop = 0.0f;       // sneaking still lets you off a ledge no deeper than this (0 = no ledge at all)
    float sneakHeight = 1.8f;     // how tall a sneaking player is (1.8 = no shorter than standing)
    float glideHeight = 1.8f;     // ...and one gliding on wings
    float swimSprint = 0.0f;      // above 0: Sprint + Forward in deep water swims this fast, where you look
    float swimHeight = 1.8f;      // how tall a player swimming that way is
    // Every value is kept inside sane limits by sanitize(); encode/decode are the network form ("walk=4.3;sprint=7;...")
    void sanitize();
    std::string encode() const;
    bool decode(const std::string& text);   // false if the text isn't a parameter list (nothing changed)
    bool operator==(const PlayerPhysicsParams& o) const { return encode() == o.encode(); }
};
// Used by stepMovement on this computer. The server owns the real values; a joined client copies the server's.
extern PlayerPhysicsParams g_PlayerPhysics;
// Names a Lua table may use (and the ranges): one list for get/set/validation.
struct PlayerPhysicsField { const char* name; float PlayerPhysicsParams::*member; float lo, hi; };
const std::vector<PlayerPhysicsField>& playerPhysicsFields();

struct MoveState {
    glm::vec3 position{0.0f};
    glm::vec3 velocity{0.0f};
    bool grounded = false;
    PhysicsMul phys;
    uint32_t platform = 0;          // the assembly (Assembly.h) stood on last step: it carries the player along
    glm::vec3 platformPos{0.0f};    // ...and where it was then
    glm::vec2 shove{0.0f};          // a push sideways (x, z) still wearing off: added to whatever the keys do
    bool swimming = false;          // sprint-swimming (swim_sprint)
    float height = 1.8f;            // (out) how tall the player was in the last step: sneaking, gliding, or no room to rise
};

// Longest step allowed (longer frames are cut to this, on both client and server).
constexpr float kMaxMoveStep = 0.1f;

// Moves `state` by one step of `dt` seconds with `input` (walking, jumping, swimming,
// gravity and block collision).
void stepMovement(MoveState& state, const MoveInput& input, float dt, const World& world);

// The movement keys held right now (Settings > Controls), plus the facing, plus Fly while
// flying. Defined in Player.cpp.
MoveInput readMoveInput(GLFWwindow* window, float yaw, float pitch);
// Auto-jump (the "auto_jump" setting): Player::update sees that a ledge one block high is in the way and holds Jump
// for that step, so prediction and what the server is sent agree.
extern bool g_AutoJumpOn;

// Creative flying (the player's game only; Player.cpp). updateFlight runs once per frame before
// moving: double-tapping Jump starts or stops flying when `canFly`; landing stops it.
extern bool g_Flying;
void updateFlight(GLFWwindow* window, bool canFly, bool grounded);
