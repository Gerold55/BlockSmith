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

    yaw += xoffset;
    pitch += yoffset;

    if (pitch > 89.0f)  pitch = 89.0f;
    if (pitch < -89.0f) pitch = -89.0f;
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
    const MoveInput input = readMoveInput(window, yaw, pitch);
    stepMovement(state, input, deltaTime, world);
    s_platform = state.platform;
    s_platformPos = state.platformPos;
    position = state.position;
    velocity = state.velocity;
    shove = state.shove;
    isGrounded = state.grounded;
    // Sneaking lowers the eyes (not while flying: there Sneak means going down). Eased over
    // about a tenth of a second, so the camera dips instead of jumping.
    const bool sneaking = (input.keys & MoveInput::Sneak) != 0 && !g_Flying;
    const float target = sneaking ? kSneakingEyeHeight : kStandingEyeHeight;
    eyeHeight += (target - eyeHeight) * std::min(1.0f, deltaTime * 14.0f);
    if (std::fabs(target - eyeHeight) < 0.001f) eyeHeight = target;
}

// Keys mods allow (engine.set_player_controls): hunger can stop sprinting, death can stop
// everything. Applied here, so prediction and what the server is sent always agree.
uint8_t g_MoveKeyMask = 0xFF;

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
