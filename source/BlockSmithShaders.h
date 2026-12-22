// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once

#include "rhi/Rhi.h"

// A last colour pass over the finished 3D picture (a touch more colour and contrast, a little darker at night,
// and a speck of noise so slow gradients don't band). Reads the screen into a texture and draws it back.
class BlockSmithShaders {
public:
    ~BlockSmithShaders() { m_program.abandon(); m_scene.detach(); m_pass.abandon(); }   // (a global: it outlives the window's context)
    // The look: what the final pass does to the colours. lookForTier(light_quality) gives the shipped Medium/High looks.
    struct Look { float saturation, contrast, warmth, vignette, splitTone, shoulder; };
    static Look lookForTier(int lightQuality);
    void apply(int width, int height, float sunHeight, const Look& look);

private:
    rhi::Program m_program;
    rhi::Texture2D m_scene;
    rhi::FullscreenPass m_pass;
    int m_w = 0, m_h = 0;
    bool m_failed = false;
    bool init();
    void resize(int width, int height);
};
