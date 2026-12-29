// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// BlockTextures.h - the block pictures, in as many array textures as they need.
//
// A graphics card caps the layers of ONE array texture (often 2048), which a big game or a stack of mods
// soon fills. So the pictures live in up to eight arrays ("pages") of 2048 layers each, 16384 in all, and a
// layer number says both which page and where in it. A page is only made when something needs it (each is
// about 3 MB). Shaders read a layer with blockTex(uv, layer), from BLOCKSMITH_BLOCKTEX_GLSL below; C++ that
// draws with such a shader calls useBlockPages(program) once the program is in use.
#pragma once
#include "rhi/Rhi.h"

constexpr int kBlockPageLayers = 2048;    // (also written into the GLSL below)
constexpr int kBlockPages = 8;
constexpr int kBlockPageUnit = 8;         // pages 1..7 sit on texture units 8..14; page 0 stays on unit 0

// The array textures' handles (0: not made yet). [0] is the first page, g_TextureArrayID.
inline unsigned int g_BlockPage[kBlockPages] = {};

// Points a shader's page samplers at their units and binds the pages there are. Leaves unit 0 active.
template <class Program> inline void useBlockPages(Program&& program) {
    static const char* const names[kBlockPages] = { nullptr, "blockPage1", "blockPage2", "blockPage3",
                                                    "blockPage4", "blockPage5", "blockPage6", "blockPage7" };
    for (int i = 1; i < kBlockPages; ++i) {
        program.setInt(names[i], kBlockPageUnit + i - 1);
        if (g_BlockPage[i]) rhi::bindNativeTextureArray(kBlockPageUnit + i - 1, g_BlockPage[i]);
    }
    if (g_BlockPage[0]) rhi::bindNativeTextureArray(0, g_BlockPage[0]);
}

// Declare the first page's sampler, "#define BS_PAGE0 <its name>", then paste this.
#define BLOCKSMITH_BLOCKTEX_GLSL R"(
uniform sampler2DArray blockPage1;
uniform sampler2DArray blockPage2;
uniform sampler2DArray blockPage3;
uniform sampler2DArray blockPage4;
uniform sampler2DArray blockPage5;
uniform sampler2DArray blockPage6;
uniform sampler2DArray blockPage7;
vec4 blockTex(vec2 uv, float layer) {
    if (layer < 2047.5) return texture(BS_PAGE0, vec3(uv, layer));
    float page = floor((layer + 0.5) / 2048.0);
    vec3 at = vec3(uv, layer - page * 2048.0);
    if (page < 1.5) return texture(blockPage1, at);
    if (page < 2.5) return texture(blockPage2, at);
    if (page < 3.5) return texture(blockPage3, at);
    if (page < 4.5) return texture(blockPage4, at);
    if (page < 5.5) return texture(blockPage5, at);
    if (page < 6.5) return texture(blockPage6, at);
    return texture(blockPage7, at);
}
)"
