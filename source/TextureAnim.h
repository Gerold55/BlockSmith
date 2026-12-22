// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Animated textures (register_block's `animation`): the picture is a vertical strip of square
// frames (top frame first), loaded into consecutive layers of the block texture array. This
// table says, for each first layer, how many frames follow and how long each one shows.
//
// The world shader (chunks, items, the hotbar's icons, the hand) looks it up on the GPU (a small
// table texture, main.cpp); pictures drawn by the inventory screens pick their frame here.

#include <cmath>
#include <cstdlib>
#include <string>
#include <vector>

struct LayerAnimation {
    int frames = 1;              // 1 = not animated
    float frameTime = 0.1f;      // seconds each frame shows
    bool blend = false;          // animation = { interpolate = true }: fade into the next frame instead of jumping (Minecraft's interpolate)
};

inline std::vector<LayerAnimation>& layerAnimations() { static std::vector<LayerAnimation> v; return v; }
inline bool& layerAnimationsChanged() { static bool b = false; return b; }
// Texture layers that belong to fluids (water, and any block with behavior = "liquid"): only these get the water look in the
// world shader (the picture sliding the way the water flows). A block that merely has a blue colour does not.
inline std::vector<unsigned char>& layerFluids() { static std::vector<unsigned char> v; return v; }
inline void setLayerFluid(int layer) {
    if (layer < 0) return;
    auto& v = layerFluids();
    if (static_cast<int>(v.size()) <= layer) v.resize(layer + 1, 0);
    if (!v[layer]) { v[layer] = 1; layerAnimationsChanged() = true; }
}
// How a layer moves in the wind and water ("waving", see the vertex shader in EngineCore.h):
//   0 still, 1 water surface (and lily pads), 2 leaves, 3 plant (the top sways, the base stays),
//   4 a stalk (reeds, tall flowers: a stack of blocks that bends as ONE plant; the mesher tells each block how
//     many stalk blocks are under it, so the pieces meet exactly)
inline std::vector<unsigned char>& layerWaves() { static std::vector<unsigned char> v; return v; }
inline void setLayerWave(int layer, int kind) {
    if (layer < 0) return;
    auto& v = layerWaves();
    if (static_cast<int>(v.size()) <= layer) v.resize(layer + 1, 0);
    if (v[layer] != kind) { v[layer] = static_cast<unsigned char>(kind); layerAnimationsChanged() = true; }
}
// The time the animations follow (seconds; set once a frame, the same clock as the shaders' u_Time)
inline double& animationClock() { static double t = 0.0; return t; }

inline void setLayerAnimation(int base, int frames, float frameTime, bool blend = false) {
    if (base < 0) return;
    auto& v = layerAnimations();
    if (static_cast<int>(v.size()) <= base) v.resize(base + 1);
    v[base] = LayerAnimation{ frames, frameTime > 0.001f ? frameTime : 0.1f, blend && frames > 1 };
    layerAnimationsChanged() = true;
}

// The layer to show now for a picture starting at `base`
inline int animatedLayer(int base) {
    const auto& v = layerAnimations();
    if (base < 0 || base >= static_cast<int>(v.size()) || v[base].frames <= 1) return base;
    const LayerAnimation& a = v[base];
    const long long step = static_cast<long long>(std::floor(animationClock() / a.frameTime));
    return base + static_cast<int>(((step % a.frames) + a.frames) % a.frames);
}

// A playing order for the frames of a strip ("0,1,1,2": frame 0, frame 1 twice, frame 2). The block definition turns
// animation = { frames = { 0, 1, { 2, 0.4 } } } into this text (a frame shown for longer is repeated); the picture loader
// reads it back and uploads the strip's frames in that order, so the same shader plays any sequence. At most 64 steps.
inline std::vector<int> parseAnimOrder(const std::string& text) {
    std::vector<int> out;
    size_t i = 0;
    while (i < text.size() && out.size() < 64) {
        size_t j = text.find(',', i);
        if (j == std::string::npos) j = text.size();
        const std::string part = text.substr(i, j - i);
        if (!part.empty()) {
            char* end = nullptr;
            const long v = std::strtol(part.c_str(), &end, 10);
            if (end != part.c_str() && v >= 0 && v < 4096) out.push_back(static_cast<int>(v));
        }
        i = j + 1;
    }
    return out;
}
