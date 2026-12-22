// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// RhiTypes.h - the small enums every part of the RHI (OpenGL and Vulkan sides) agrees on.
namespace rhi {
enum class Format { RGBA8, RGBA16F, Depth24 };
enum class Filter { Nearest, Linear };
enum class Wrap { Clamp, Repeat, RepeatU };   // RepeatU: repeats sideways (u), clamps up/down (v): a sky picture wrapped round you
enum class Blend {
    None,           // replace
    Alpha,          // src*a + dst*(1-a)
    Additive,       // src + dst
    Screen,         // src + dst*(1-src): brightens without clipping to white
    AlphaAdd,       // src*a + dst: light that adds up but is weighted by its alpha (lightning, glows)
    ConstAlphaAdd,  // src*A + dst, A = the blend constant's alpha (setBlendConstant): brighten a picture just drawn
    Multiply,       // dst * src: the colour filter of tinted glass (what is behind takes its colour)
    ModulateConst   // dst * C, C = the blend constant's rgb: tint or darken what is there (disabled = grey, danger = red)
};
// Packed vertex data (not just floats): what each attribute is stored as.
enum class AttrType { Float, UByte, Short, UShort, Half };
}
