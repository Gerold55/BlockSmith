// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Bloom: bright parts of the picture glow into their surroundings (lamps, spotlights, beams,
// lava, the sun). An option in Settings (off by default, and only where the graphics card can
// take it: GpuCheck.h). Drawn over the 3D view before the HUD: the frame is copied, its bright
// parts kept, spread out through smaller and smaller copies, and blended back on (a screen
// blend: glow brightens without washing anything out to flat white).

#include "rhi/Rhi.h"
#include <glm/glm.hpp>
#include <vector>

// Every number of the look. Lua: sky.set_bloom{...} (all fields with defaults and ranges are in
// mods/base/bloom.lua). Only the player's own switch turns bloom on; these shape it.
struct BloomParams {
    float levels = 5;              // 1..5: copies in the blur chain (fewer = tighter, cheaper glow)
    float upWeight = 0.8f;         // 0..2: how much each wider level adds to the next (the halo's strength)
    float compositeScale = 0.55f;  // 0..2: overall scale onto the frame (strength is multiplied by this)
    float brightnessMix = 0.5f;    // 0..1: brightness measured as luminance (0) .. brightest channel (1)
    float kneePower = 2.0f;        // 1..4: how sharply the glow rises above the threshold
    float rolloff = 1.0f;          // 0..1: soft roll-off (g/(1+g)) so very bright glow never clips (0 = linear)
    glm::vec3 tint = glm::vec3(1.0f, 0.97f, 0.92f);   // colour cast of the glow (a touch warm)
    // With traced lighting on, the scene is already brighter: bloom is tamed a little
    float tracedMinThreshold = 0.88f;   // 0..1: the threshold is at least this
    float tracedStrengthScale = 0.7f;   // 0..2: the strength is multiplied by this
};
struct BloomField { const char* name; float BloomParams::*member; float lo, hi; };
inline const std::vector<BloomField>& bloomFields() {
    static const std::vector<BloomField> f = {
        {"levels", &BloomParams::levels, 1, 5},
        {"up_weight", &BloomParams::upWeight, 0, 2},
        {"composite_scale", &BloomParams::compositeScale, 0, 2},
        {"brightness_mix", &BloomParams::brightnessMix, 0, 1},
        {"knee_power", &BloomParams::kneePower, 1, 4},
        {"rolloff", &BloomParams::rolloff, 0, 1},
        {"traced_min_threshold", &BloomParams::tracedMinThreshold, 0, 1},
        {"traced_strength_scale", &BloomParams::tracedStrengthScale, 0, 2},
    };
    return f;
}

class Bloom {
public:
    // strength: how much glow (0..2); threshold: how bright a pixel must be to glow (0..1).
    // Only things nearer than the fog glow: fadeStart..fadeEnd (blocks) fades it out, so bright
    // fog and sky in the distance don't wash that whole direction out. nearZ/farZ: the projection's.
    void apply(int width, int height, float strength, float threshold, float fadeStart, float fadeEnd,
               float nearZ, float farZ, const BloomParams& p = BloomParams{});

private:
    // The glow is built in a chain of smaller and smaller copies (1/2, 1/4 ... 1/32 of the
    // screen), then added back up the chain: a tight bright core with a wide soft halo, the way
    // light glows in a camera lens or the eye, and cheap even at large sizes
    static constexpr int kLevels = 5;
    rhi::Texture2D m_scene, m_depth, m_level[kLevels];
    rhi::RenderTarget m_target[kLevels];
    rhi::FullscreenPass m_pass;
    int m_lw[kLevels] = {}, m_lh[kLevels] = {};
    bool m_depthOk = true;     // (copying the depth buffer works on this driver)
    rhi::Program m_bright, m_down, m_up, m_comp;
    int m_w = 0, m_h = 0;
    bool m_failed = false, m_ready = false;
    bool init();
    void resize(int w, int h);
};
