// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// The first-person view of your hand: the block or item you're holding at the bottom of the
// screen (right hand, or left for left-handed players), or your arm when the hand is empty.
// It sways as you walk, swings when you dig, place or use something, and dips and comes back
// up when you switch hotbar slots, like Minecraft. Drawn last, on its own depth, so it never
// pokes into walls.

#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <memory>
#include <string>
#include <vector>

class AnimatedModel;

// The hand draws with a depth of its own, cleared before and after. While this is set the caller does the clearing, so that
// it can read where the hand was drawn (shader packs, ShaderPacks.h) before it goes.
inline bool g_FirstPersonKeepsDepth = false;

class FirstPersonView {
public:
    // Every frame. `held` = block id in the active hotbar slot (0 = empty hand), `slot` = which
    // slot, `speed` = how fast the player walks (blocks/s, horizontal) and `onGround` for the
    // walking bob, `yaw` / `pitch` = where the camera looks (degrees; the hand trails behind it
    // when you turn).
    void update(float dt, BlockId held, int slot, float speed, bool onGround, float yaw, float pitch);
    // The camera part of the walking bob (Minecraft sways the whole view, not just the hand): multiply it onto the view matrix.
    glm::mat4 cameraBob() const;
    bool bobEnabled = true;             // the View Bobbing setting: off = steady hand and camera
    void swing();                       // dig / place / use: a swing (restarts if one is going)
    void stopSwing() { m_swing = -1.0f; }
    bool showEmptyHand = true;          // false for the offhand: with nothing in it, no arm is drawn
    bool swinging() const { return m_swing >= 0.0f; }
    float swingProgress() const { return m_swing; }   // 0..1 while swinging, -1 when not

    // Draws the hand. `blockShader` = the world shader (blocks and items), `modelShader` = the
    // model shader (the arm from the player model), `light` = the light where the camera is
    // (sun, r, g, b; 0..1). `leftHanded` mirrors everything to the left side.
    void render(unsigned int blockShader, unsigned int modelShader, unsigned int textureArray, int width, int height,
                const glm::vec4& light, const std::shared_ptr<AnimatedModel>& playerModel, bool leftHanded);

    // Third person (F5): the same block or item in the player model's hand, drawn in the world
    // (`view` / `proj` = the world camera). `modelWorld` = where the player model is drawn. The
    // hand is the bottom of the first bone in `rightHandBones` (or left) the model has.
    void renderThirdPerson(unsigned int blockShader, unsigned int textureArray, const glm::mat4& view, const glm::mat4& proj,
                           const glm::vec4& light, const std::shared_ptr<AnimatedModel>& playerModel,
                           const glm::mat4& modelWorld, bool leftHanded);

    // Lua settings
    bool raised = false;                         // engine.set_held_item_raised: an item_display's third_person_raised pose
    std::string look;                            // the held stack's own picture for its item_model (ModelItem.h "d.look")
    bool drawHeldModel(const glm::mat4& unit, const glm::mat4& view, const glm::mat4& proj) const;
    bool glint = false;                          // the held item shimmers (ItemGlint.h): set each frame by the game
    bool enabled = true;                         // engine.set_first_person_hand(false) hides it
    void setHeld(BlockId id) { m_held = id; }    // for a hand that only renderThirdPerson draws (a mob's)
    // engine.set_first_person_offset: where a game wants what is in the hand, from where it rests (right hand; mirrored for left)
    glm::vec3 offset{0.0f}, offsetTurn{0.0f};    // camera units; degrees of pitch, yaw, roll about the resting hand
    bool gripMiddle = false;                     // third person: a flat item is held through its middle, not by its bottom edge
    bool showInThirdPerson = true;               // engine.set_third_person_item(false) hides it
    std::vector<std::string> rightHandBones = { "lower_arm_right", "right_hand", "hand_right", "forearm_right",
                                                "upper_arm_right", "right_arm", "arm_right", "rightArm", "RightArm", "arm_r" };
    std::vector<std::string> leftHandBones  = { "lower_arm_left", "left_hand", "hand_left", "forearm_left",
                                                "upper_arm_left", "left_arm", "arm_left", "leftArm", "LeftArm", "arm_l" };
    std::vector<std::string> rightArmBones = { "upper_arm_right", "right_arm", "arm_right", "rightArm", "RightArm", "arm_r" };
    std::vector<std::string> leftArmBones  = { "upper_arm_left", "left_arm", "arm_left", "leftArm", "LeftArm", "arm_l" };
    glm::vec3 skinColor{0.88f, 0.69f, 0.55f};    // the plain arm when the model has no arm bone

private:
    void buildMesh(BlockId id);

    void drawVertices(unsigned int shader, const glm::mat4& model, const glm::mat4& proj,
                      const glm::mat4& view = glm::mat4(1.0f));

    float m_swing = -1.0f;       // 0..1 while swinging, -1 = not
    float m_equip = 1.0f;        // 0 = just switched (hand lowered), 1 = up
    float m_walkDist = 0.0f;     // Minecraft's walkDist: the bob's phase follows the distance walked
    float m_bob = 0.0f;          // bob strength (0..0.1), eased in and out
    float m_lagYaw = 0.0f, m_lagPitch = 0.0f;   // where the hand is still looking (it catches up)
    bool m_lagInit = false;
    float m_yawLag = 0.0f, m_pitchLag = 0.0f;   // camera minus hand, this frame
    BlockId m_held = 0;
    int m_slot = -1;

    // Mesh of what's in the hand (rebuilt when it changes)
    BlockId m_meshFor = 0xFFFF;
    int m_meshPicLayer = -2;     // the picture layer the mesh was built with (it changes while a bow is drawn)
    bool m_meshIsFlat = false;   // an item picture or a plant: a flat card instead of a cube
    rhi::VertexBuffer m_buffer;
    int m_vertexCount = 0;
};
