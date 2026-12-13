// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// A copy of the frame as it is after the solid world is drawn (colour and depth), for water
// reflections: the water's shader follows a reflected ray across this picture until it meets
// something drawn there (screen-space reflections, lighting quality High). Header only.

#include "rhi/Rhi.h"
#include <iostream>

class SceneCopy {
public:
    // Copies the current frame (call before the see-through blocks are drawn). Returns false if
    // this driver can't copy the depth buffer (reflections then show only the sky).
    bool capture(int w, int h) {
        if (w <= 0 || h <= 0 || m_failed) return false;
        if (w != m_w || h != m_h) {
            m_w = w; m_h = h;
            m_color.allocate(w, h, rhi::Format::RGBA8, rhi::Filter::Linear);
            m_depth.allocate(w, h, rhi::Format::Depth24, rhi::Filter::Nearest);
        }
        if (!m_color.copyFromTarget(w, h) || !m_depth.copyFromTarget(w, h)) {
            m_failed = true;
            std::cerr << "[SceneCopy] can't copy the frame here: water reflects only the sky" << std::endl;
            return false;
        }
        return true;
    }
    // Binds the copy to texture units `colorUnit` and `depthUnit` (leaves unit 0 active)
    void bind(int colorUnit, int depthUnit) const {
        m_color.bind(colorUnit);
        m_depth.bind(depthUnit);
        rhi::selectTextureUnit(0);
    }

private:
    rhi::Texture2D m_color, m_depth;
    int m_w = 0, m_h = 0;
    bool m_failed = false;
};
