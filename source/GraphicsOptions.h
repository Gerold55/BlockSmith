// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#ifndef GRAPHICSOPTIONS_H
#define GRAPHICSOPTIONS_H
// Graphics options that trade looks for speed (Settings > Video), the way Minecraft's
// "Fast / Fancy" switches do. They are plain globals so the mesher, particles, weather and
// clouds can read them without knowing about Settings. EngineCore.h sets them from the saved
// settings (applyVideoSetting); nothing here is saved or sent over the network.
//
//   g_FastLeaves   true: leaves hide the faces between two leaf blocks (a tree is a hollow
//                  shell instead of a solid lump of quads). Far fewer triangles; from outside it
//                  looks nearly the same. Changing it re-meshes the world.
//   g_ConnectedGlass  true: a block registered with connected_texture = true (glass) draws each face
//                  from one of 16 pictures chosen by which of its four in-plane neighbours are the same
//                  glass, so the frame vanishes between joined blocks. Changing it re-meshes the world.
//   g_ParticleKeep fraction of particles that are actually made: 1 = all, 0.5 = decreased,
//                  0.15 = minimal. Applies to everything: breaking bits, mod particles, spawners.
//   g_CloudsMode   0 = off, 1 = fast (fewer cloud tiles), 2 = fancy.
//   g_MaxFps       frame limit while VSync is off (0 = no limit).
//   g_WeatherKeep  fraction of rain / snow drops drawn (follows the particle level).

#include <algorithm>
#include <chrono>
#include <thread>
#include <unordered_map>
#include <vector>

inline bool  g_FastLeaves   = false;
inline bool  g_Items3D      = true;    // Settings > Video "3D Items": dropped flat items have thickness (main.cpp)
inline bool  g_ConnectedGlass = false;   // Settings > Video "Connected Glass": blocks with connected_texture lose their frame between neighbours
inline bool  g_AutoPerf = true;          // Settings > Video "Auto Performance": PerfGovernor.h lowers distant detail / draw distance when frames run long
inline int   g_ChunkBacklog = 0;         // (set by WorldRenderer) chunks waiting to be meshed or uploaded: the governor does not count frames while it is large
inline int   g_PerfLodStart = 8;         // (set by the governor) chunks farther than this use Distant Detail
inline float g_PerfDrawScale = 1.0f;     // (set by the governor) fraction of the view distance drawn
inline bool  g_DistantDetail = true;     // Settings > Video "Distant Detail": far chunks are meshed with fewer vertices (see WorldRenderer::lodFor)
inline float g_ParticleKeep = 1.0f;
inline float g_EntityDistance = 1.0f;    // Settings > Video "Entity Distance": 1 = creatures and items are drawn out to 96 blocks
inline int   g_CloudsMode   = 2;
inline int   g_MaxFps       = 0;
inline float g_WeatherKeep  = 1.0f;
inline int   g_Anisotropy   = 0;   // Settings > Video "Anisotropic Filtering": 0 off, 1 = 2x, 2 = 4x, 3 = 8x, 4 = 16x (Rhi.h setTextureArrayAnisotropy)
inline int   g_AntiAlias    = 0;   // Settings > Video "Anti-Aliasing": 0 off, 1 = FXAA, 2 = FXAA high quality (Fxaa.h)

// texture layer -> first of its 16 "connected" variants (layer + mask; mask bits: 1 left, 2 right,
// 4 top, 8 bottom of the picture = the sides that touch the same glass). Filled by makeConnectedLayers.
inline std::unordered_map<int, int> g_ConnectedBase;

// texture_variants: texture layer -> the other pictures a face showing it may show instead, one picked
// by the block's position. Filled while blocks are registered, only read while meshing.
inline std::unordered_map<int, std::vector<int>> g_LayerVariants;

// The three levels of "particles" (0 = all, 1 = decreased, 2 = minimal)
inline float particleKeepFor(int level) { return level <= 0 ? 1.0f : (level == 1 ? 0.5f : 0.15f); }
inline float weatherKeepFor(int level)  { return level <= 0 ? 1.0f : (level == 1 ? 0.6f : 0.35f); }

// Call once per frame after the buffers are swapped: waits so frames come no faster than g_MaxFps.
// (Does nothing with no limit set, or while VSync is on: the screen already paces the frames.)
inline void limitFrameRate(bool vsyncOn) {
    if (g_MaxFps <= 0 || vsyncOn) return;
    using clock = std::chrono::steady_clock;
    static clock::time_point next = clock::now();
    const auto step = std::chrono::duration_cast<clock::duration>(std::chrono::duration<double>(1.0 / g_MaxFps));
    const auto now = clock::now();
    // v67 precise limiter: sleep_for on Windows can overshoot by a few ms, which shows up as fps jitter.
    // Sleep until 1.5 ms before the target, then yield-spin the rest.
    if (now < next) {
        const auto spinFrom = next - std::chrono::microseconds(1500);
        if (now < spinFrom) std::this_thread::sleep_for(spinFrom - now);
        while (clock::now() < next) std::this_thread::yield();
    }
    // (after a long frame, don't try to catch up: that would run a burst of fast frames)
    next = std::max(next + step, now);
}

#endif // GRAPHICSOPTIONS_H
