// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// VkShaderTable.h - the data types of the compiled-shader table that tools/vulkan_shaders.py generates (rhi/vulkan/ShaderBlobs.h).
// Header-only and tiny, so Rhi.h can include it everywhere; the big generated table is included by one file only (main.cpp).
#pragma once
#include <cstdint>
#include <cstring>
#include <deque>
namespace rhi {

// One loose GLSL "uniform" turned into a member of the std140 block.
struct ShaderUniform {
    const char* name;
    int         scalarKind;   // 0 = float based, 1 = int/uint/bool, 2 = other (matrices; kept for debugging)
    int         count;        // 0 = not an array, otherwise the array length
    int         offset;       // byte offset inside the block (std140)
    int         stride;       // bytes between array elements (16-byte rounded), 0 when not an array
    const char* glslType;     // "vec3", "mat4", "int", ...
};
enum class ShaderSamplerKind { Tex2D = 0, Tex2DArray = 1, Tex3D = 2 };
struct ShaderSampler { const char* name; int kind; int binding; };

struct ShaderBlob {
    unsigned long long hash;           // rhi::shaderHash of the exact GLSL 330 text
    const char*        name;
    const uint32_t*    vert; int vertWords;
    const uint32_t*    frag; int fragWords;
    const ShaderUniform* uniforms; int uniformCount;
    const ShaderSampler* samplers; int samplerCount;
    int  blockSize;                    // bytes of the std140 block
    int  usesClipDistance;             // the vertex stage writes gl_ClipDistance (member bs_ClipOn switches it)
    int  usesFragCoord;                // the fragment stage reads gl_FragCoord (push constant: vec2 add, mul)
    int  fragOutputs;                  // colour outputs of the fragment stage
    unsigned vertInputMask;            // bit n set: the vertex stage reads input location n (the backend feeds the ones a buffer doesn't supply)
};

// Set once at start-up by main.cpp (vkblobs::registerAll()); looked up by the Vulkan backend when a program is created.
inline const ShaderBlob*& shaderBlobTable() { static const ShaderBlob* t = nullptr; return t; }
inline int& shaderBlobCount() { static int n = 0; return n; }
inline void registerShaderBlobs(const ShaderBlob* t, int n) { shaderBlobTable() = t; shaderBlobCount() = n; }
// Blobs made while the game runs (shader packs); a deque, so they never move.
inline std::deque<ShaderBlob>& runtimeShaderBlobs() { static std::deque<ShaderBlob> b; return b; }
inline void addShaderBlob(const ShaderBlob& b) { runtimeShaderBlobs().push_back(b); }
inline const ShaderBlob* findShaderBlob(unsigned long long hash) {
    for (const ShaderBlob& b : runtimeShaderBlobs()) if (b.hash == hash) return &b;
    for (int i = 0; i < shaderBlobCount(); ++i) if (shaderBlobTable()[i].hash == hash) return &shaderBlobTable()[i];
    return nullptr;
}
}
