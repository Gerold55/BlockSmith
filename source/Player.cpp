// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "Player.h"
#include "GameModes.h"   // v43
#include "CameraDirector.h"   // v43
#include "World.h"
#include "Block.h"
#include "Settings.h"   // isActionDown(): controls follow the key bindings from Settings
#include "PlayerMovement.h"
#include <GLFW/glfw3.h>
#include <glm/gtc/matrix_transform.hpp>
#include <algorithm>
#include <cmath>

Player::Player() {
    position = glm::vec3(8.0f, 75.0f, 8.0f);
    velocity = glm::vec3(0.0f);
    yaw = -90.0f;
    pitch = 0.0f;
    lastX = 640.0f;
    lastY = 360.0f;
    firstMouse = true;
    isGrounded = false;
}

void Player::handleMouseLook(double xpos, double ypos) {
    if (firstMouse) {
        lastX = static_cast<float>(xpos);
        lastY = static_cast<float>(ypos);
        firstMouse = false;
    }

    float xoffset = static_cast<float>(xpos) - lastX;
    float yoffset = lastY - static_cast<float>(ypos);
    lastX = static_cast<float>(xpos);
    lastY = static_cast<float>(ypos);

    float sensitivity = 0.1f;
    xoffset *= sensitivity;
    yoffset *= sensitivity;

    if (smoothLook) { pendingYaw += xoffset; pendingPitch += yoffset; return; }
    yaw += xoffset;
    pitch += yoffset;

    if (pitch > 89.0f)  pitch = 89.0f;
    if (pitch < -89.0f) pitch = -89.0f;
}

void Player::updateLook(float deltaTime) {
    if (pendingYaw == 0.0f && pendingPitch == 0.0f) return;
    // The same share of what is left goes by in the same time, whatever the frame rate
    const float share = 1.0f - std::exp(-4.0f * std::max(0.0f, deltaTime));
    const float y = pendingYaw * share, p = pendingPitch * share;
    yaw += y;
    pitch += p;
    pendingYaw -= y;
    pendingPitch -= p;
    if (pitch > 89.0f)  { pitch = 89.0f;  pendingPitch = 0.0f; }
    if (pitch < -89.0f) { pitch = -89.0f; pendingPitch = 0.0f; }
    if (std::abs(pendingYaw) < 0.001f) pendingYaw = 0.0f;
    if (std::abs(pendingPitch) < 0.001f) pendingPitch = 0.0f;
}

// Is walking on stopped by something that a jump would clear? Found by trying it: a moment of walking, and if that
// gets nowhere, the same with a jump.
static bool s_autoJump = false;
static bool ledgeAhead(const MoveState& from, MoveInput in, const World& world) {
    const uint8_t moving = MoveInput::Forward | MoveInput::Back | MoveInput::Left | MoveInput::Right;
    if (!(in.keys & moving) || (in.keys & (MoveInput::Jump | MoveInput::Sneak | MoveInput::Fly))) return false;
    const auto flat = [&from](const MoveState& s) { return glm::length(glm::vec2(s.position.x - from.position.x, s.position.z - from.position.z)); };
    MoveState walk = from;
    for (int i = 0; i < 6; ++i) stepMovement(walk, in, 0.03f, world);
    const float walked = flat(walk);
    const float speed = g_PlayerPhysics.walk * from.phys.speed;
    if (walked > speed * 0.18f * 0.6f || walk.position.y > from.position.y + 0.1f) return false;
    MoveState hop = from;
    MoveInput jump = in;
    jump.keys |= MoveInput::Jump;
    for (int i = 0; i < 20; ++i) stepMovement(hop, i == 0 ? jump : in, 0.03f, world);
    return flat(hop) > walked + 0.3f && hop.position.y > from.position.y + 0.6f;
}

void Player::update(float deltaTime, const World& world, GLFWwindow* window, sol::state& lua) {
    (void)lua;
    // Keys come from Settings > Controls (defaults: W/A/S/D, Space, Left Shift, Left Ctrl).
    // The movement itself lives in stepMovement (PlayerMovement.cpp) so the multiplayer
    // server can run exactly the same code.
    MoveState state{position, velocity, isGrounded};
    state.phys = g_LocalPhysics;
    state.shove = shove;
    static uint32_t s_platform = 0;                // the assembly this player stands on (it carries them: PlayerMovement.cpp)
    static glm::vec3 s_platformPos{0.0f};
    state.platform = s_platform;
    state.platformPos = s_platformPos;
    static bool s_swimming = false;
    state.swimming = s_swimming;
    s_autoJump = g_AutoJumpOn && state.grounded && ledgeAhead(state, readMoveInput(window, yaw, pitch), world);
    const MoveInput input = readMoveInput(window, yaw, pitch);
    stepMovement(state, input, deltaTime, world);
    s_platform = state.platform;
    s_swimming = state.swimming;
    swimming = state.swimming;
    s_platformPos = state.platformPos;
    position = state.position;
    velocity = state.velocity;
    shove = state.shove;
    const float bodyHeight = state.height;
    g_LocalPhysics.glide = state.phys.glide;      // (the flight ends by itself on landing)
    isGrounded = state.grounded;
    // Sneaking lowers the eyes (not while flying: there Sneak means going down). Eased over
    // about a tenth of a second, so the camera dips instead of jumping.
    const bool sneaking = (input.keys & MoveInput::Sneak) != 0 && !g_Flying;
    float target = sneaking ? kSneakingEyeHeight : kStandingEyeHeight;
    const float size = g_LocalPhysics.size;
    target *= size;
    dimensions = glm::vec3(0.6f * size, 1.8f * size, 0.6f * size);
    if (bodyHeight < 1.8f * size) target = std::min(target, std::max(0.4f * size, bodyHeight - 0.2f * size));   // the eyes stay inside a shorter body
    eyeHeight += (target - eyeHeight) * std::min(1.0f, deltaTime * 14.0f);
    if (std::fabs(target - eyeHeight) < 0.001f) eyeHeight = target;
}

// Keys mods allow (engine.set_player_controls): hunger can stop sprinting, death can stop
// everything. Applied here, so prediction and what the server is sent always agree.
uint8_t g_MoveKeyMask = 0xFF;
bool g_AutoJumpOn = false;

MoveInput readMoveInput(GLFWwindow* window, float yaw, float pitch) {
    MoveInput in;
    in.yaw = yaw;
    in.pitch = pitch;
    if (isActionDown(window, "forward")) in.keys |= MoveInput::Forward;
    if (isActionDown(window, "back"))    in.keys |= MoveInput::Back;
    if (isActionDown(window, "left"))    in.keys |= MoveInput::Left;
    if (isActionDown(window, "right"))   in.keys |= MoveInput::Right;
    if (isActionDown(window, "jump"))    in.keys |= MoveInput::Jump;
    if (isActionDown(window, "sneak"))   in.keys |= MoveInput::Sneak;
    if (isActionDown(window, "sprint"))  in.keys |= MoveInput::Sprint;
    if (s_autoJump) in.keys |= MoveInput::Jump;
    in.keys &= g_MoveKeyMask;
    if (g_Flying) in.keys |= MoveInput::Fly;
    in.noClip = gamemodes::local().no_clip;   // v43: spectator moves through blocks
    if (camera::director().inputLocked()) in.keys &= MoveInput::Fly;   // v43: a cutscene or free camera: the player stands still
    return in;
}

// ---------------------------------------------------------------------------
// Creative flying, like Minecraft: double-tap Jump to start or stop; Jump rises, Sneak sinks,
// Sprint flies faster; touching the ground stops it.
// ---------------------------------------------------------------------------
bool g_Flying = false;

void updateFlight(GLFWwindow* window, bool canFly, bool grounded) {
    static bool jumpWasDown = false;
    static double lastJumpPress = -10.0;
    if (!canFly) {                                   // left creative (or a mod blocked it)
        g_Flying = false;
        jumpWasDown = false;
        return;
    }
    if (gamemodes::local().no_clip) {                // nothing to stand on: such a player is always flying
        g_Flying = true;
        jumpWasDown = false;
        return;
    }
    const bool jumpDown = isActionDown(window, "jump") && (g_MoveKeyMask & MoveInput::Jump);
    if (jumpDown && !jumpWasDown) {
        const double now = glfwGetTime();
        if (now - lastJumpPress < 0.3) {             // second tap within 0.3 s (Minecraft: 7 ticks)
            g_Flying = !g_Flying;
            lastJumpPress = -10.0;                   // a third tap starts a new double tap
        } else {
            lastJumpPress = now;
        }
    }
    jumpWasDown = jumpDown;
    if (g_Flying && grounded && !jumpDown) g_Flying = false;   // landed
}

glm::mat4 Player::getViewMatrix() const {
    glm::vec3 cameraPos = eyePosition();
    glm::vec3 front(
        cos(glm::radians(yaw)) * cos(glm::radians(pitch)),
        sin(glm::radians(pitch)),
        sin(glm::radians(yaw)) * cos(glm::radians(pitch))
    );
    return glm::lookAt(cameraPos, cameraPos + front, glm::vec3(0.0f, 1.0f, 0.0f));
}
