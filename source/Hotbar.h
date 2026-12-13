// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <cstdint>
#include <vector>
#include <string>

struct HotbarSlot {
    BlockId blockId = 0;

    int count = 0;
    std::string meta;   // the stack's data (a tool's wear...): text without spaces
};

class Hotbar {
public:
    Hotbar();
    ~Hotbar();

    void resize(int count);
    // meta null: the stack keeps its data if it is still the same item
    void setSlot(int index, BlockId blockId, int count, const std::string* meta = nullptr);
    HotbarSlot getSlot(int index) const;
    void nextSlot();
    void previousSlot();
    BlockId getActiveBlockId() const;

    // The offhand: one more stack, held in the other hand (Minecraft's shield / torch slot). It is not part of
    // `slots` and not numbered: Lua reaches it as hotbar.get_offhand() / set_offhand() / swap_offhand().
    HotbarSlot offhand;
    HotbarSlot getOffhand() const { return offhand; }
    void setOffhand(BlockId blockId, int count, const std::string* meta = nullptr);
    BlockId getOffhandBlockId() const { return offhand.count > 0 ? offhand.blockId : 0; }
    void swapOffhand();                 // the active slot's stack <-> the offhand's (the F key)

    bool isCreativeOpen = false;
    int creativeTab = 0; // 0: All Items, 1: Nature & Flora, 2: Building & Blocks
    void toggleCreativeInventory();
    void handleMouseClick(double mouseX, double mouseY, int screenWidth, int screenHeight);

    void updateBuffers(int screenWidth, int screenHeight);
    void renderSlots(GLuint uiShader, GLuint texturedUIShader);
    void render3DIcons(GLuint voxelShader, GLuint textureArrayID);

    int slotCount = 9;
    int activeSlot = 0;
    float slotSize = 64.0f;
    float padding = 8.0f;
    float posX = 0.0f;
    float posY = 0.0f;
    float textureScale = 1.0f;   // multiplier for the bar and selection textures

    GLuint customTextureID = 0;   // Hotbar background strip texture loaded from Lua
    GLuint selectedTextureID = 0; // Active slot highlight frame texture loaded from Lua

    std::vector<HotbarSlot> slots;

private:
    rhi::VertexBuffer m_icons;
    unsigned int iconVertexCount = 0;
    rhi::VertexBuffer m_glints;             // the icons that shimmer (ItemGlint.h), drawn after the others
    unsigned int glintVertexCount = 0;

    float creativeX = 0, creativeY = 0, creativeW = 0, creativeH = 0;
};