// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Render profiler: tells apart the two usual reasons for stutter in a voxel game.
//   CPU:  chunk meshing / uploading spikes (they run on the main thread, a few chunks per frame)
//   GPU:  pixel work (fill rate: shading every covered pixel) versus vertex / draw work
// Off by default. Switch on with the environment variable BS_PROFILE=1 (settings.txt: profile = true).
// Every 5 seconds one "[Profile]" block goes to the console. See docs/guides/profiling.md.
//
//   BS_PROFILE=1        CPU meshing/upload times, frame times, GPU time of the chunk passes
//   BS_PROFILE_FILL=1   also alternates the chunk passes between the full viewport and a quarter of its pixels
//                       (the picture is wrong while it runs, it is only a measurement): if GPU time follows the pixel
//                       count the game is fill-rate bound, if it hardly changes it is vertex / draw-call bound
#include "rhi/Rhi.h"
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <iostream>

namespace renderprof {

struct Stat {
    double sum = 0.0, max = 0.0;
    uint64_t n = 0;
    void add(double v) { sum += v; if (v > max) max = v; ++n; }
    double avg() const { return n ? sum / double(n) : 0.0; }
    void reset() { sum = max = 0.0; n = 0; }
};

inline bool& enabledFlag() {
    static bool on = [] { const char* e = std::getenv("BS_PROFILE"); return e && *e && *e != '0'; }();
    return on;
}
inline bool enabled() { return enabledFlag(); }
inline bool fillProbe() {
    static bool on = [] { const char* e = std::getenv("BS_PROFILE_FILL"); return e && *e && *e != '0'; }();
    return on;
}

struct Counters {
    Stat meshMs;            // one chunk's generateMeshData
    Stat uploadMs;          // one chunk's upload to the GPU
    Stat meshFrameMs;       // all meshing + uploading inside one frame (the spike a player feels)
    Stat frameMs;           // whole frame, CPU side (event poll to swap)
    Stat submitMs;          // CPU time to submit the opaque chunk pass (binds, uniforms, draw calls)
    Stat gpuOpaqueFull, gpuOpaqueQuarter, gpuTransFull, gpuTransQuarter;
    Stat arenaMs;           // creating a new shared vertex arena (a block of graphics memory) - suspected cause of loading hitches
    Stat gpuFrame;          // the card's time for the whole frame (first draw to the UI): over ~16 ms at 60 Hz = GPU-bound, the game sits at 30 fps
    Stat gpuLightWells;     // the light-well beam pass (LightWells.h)
    int lightWellLevel = 0; // its adaptive quality level, 0 (full) .. 3 (cheapest)
    uint64_t chunksMeshed = 0;
    uint64_t vertsOut = 0;          // vertices after greedy merging / packing
    uint64_t cubeFaces = 0;         // cube faces that went through the mesher
    uint64_t quadsOut = 0;          // quads those turned into
    uint64_t facesDiffer = 0, facesWave = 0;   // faces left single: corners differ (light/AO/tint) / waving or fluid picture
    uint64_t bytesUploaded = 0;
    uint64_t drawCalls = 0, batchedChunks = 0;   // last frame: draw calls of the opaque pass / chunks inside the arenas
    uint64_t drawVerts = 0, drawChunks = 0;   // last frame's chunk draw
    uint64_t modelCells = 0, seeCells = 0;   // last frame: model blocks drawn one by one (opaque / see-through pass)
    Stat modelMs, seeMs;                     // CPU time of those two loops
    double meshThisFrame = 0.0;
};
inline Counters& c() { static Counters x; return x; }

using Clock = std::chrono::steady_clock;
inline double msSince(Clock::time_point t) { return std::chrono::duration<double, std::milli>(Clock::now() - t).count(); }

// The graphics card's time for one pass (rhi::GpuTimerQuery); results are read a few frames later so nothing stalls.
class GpuTimer {
public:
    void begin() { if (enabled()) q.begin(); }
    // returns the oldest finished result in ms, or <0
    double end() { return enabled() ? q.end() : -1.0; }
private:
    rhi::GpuTimerQuery q;
};

// 1.0 or 0.5 (a quarter of the pixels): switches every 120 frames when the fill probe is on
inline uint64_t& frameCounter() { static uint64_t f = 0; return f; }
inline float fillScale() {
    if (!fillProbe()) return 1.0f;
    return (frameCounter() / 120) % 2 ? 0.5f : 1.0f;
}

inline void report(double seconds) {
    Counters& k = c();
    std::printf("[Profile] %.0fs: frame avg %.2f ms max %.2f ms (%.0f fps)\n", seconds, k.frameMs.avg(), k.frameMs.max,
                k.frameMs.avg() > 0 ? 1000.0 / k.frameMs.avg() : 0.0);
    std::printf("[Profile]   meshing: %llu chunks, avg %.2f ms, max %.2f ms per chunk; worst frame %.2f ms (meshing+upload)\n",
                (unsigned long long)k.chunksMeshed, k.meshMs.avg(), k.meshMs.max, k.meshFrameMs.max);
    std::printf("[Profile]   upload: %llu, avg %.3f ms, max %.3f ms; %.1f KB sent\n", (unsigned long long)k.uploadMs.n,
                k.uploadMs.avg(), k.uploadMs.max, k.bytesUploaded / 1024.0);
    if (k.cubeFaces)
        std::printf("[Profile]   cube faces %llu -> %llu quads (%.0f%% fewer); %llu vertices out\n", (unsigned long long)k.cubeFaces,
                    (unsigned long long)k.quadsOut, 100.0 * (1.0 - double(k.quadsOut) / double(k.cubeFaces)), (unsigned long long)k.vertsOut);
    if (k.cubeFaces)
        std::printf("[Profile]   left single because corners differ (smooth light / AO / biome tint): %llu; waving or water picture: %llu\n",
                    (unsigned long long)k.facesDiffer, (unsigned long long)k.facesWave);
    if (k.gpuFrame.n)
        std::printf("[Profile]   GPU whole frame: avg %.2f ms max %.2f ms (%llu samples) - compare with the frame time above\n", k.gpuFrame.avg(), k.gpuFrame.max, (unsigned long long)k.gpuFrame.n);
    if (k.gpuOpaqueFull.n)
        std::printf("[Profile]   GPU opaque chunks: full viewport avg %.3f ms (%llu samples)", k.gpuOpaqueFull.avg(), (unsigned long long)k.gpuOpaqueFull.n);
    if (k.gpuOpaqueQuarter.n)
        std::printf(", quarter pixels avg %.3f ms (%llu)", k.gpuOpaqueQuarter.avg(), (unsigned long long)k.gpuOpaqueQuarter.n);
    if (k.gpuOpaqueFull.n) std::printf("\n");
    if (k.gpuTransFull.n)
        std::printf("[Profile]   GPU see-through chunks: full avg %.3f ms%s\n", k.gpuTransFull.avg(),
                    k.gpuTransQuarter.n ? "" : "");
    if (k.arenaMs.n)
        std::printf("[Profile]   new vertex arenas this period: %llu, avg %.2f ms, max %.2f ms each (included in upload times)\n",
                    (unsigned long long)k.arenaMs.n, k.arenaMs.avg(), k.arenaMs.max);
    if (k.gpuLightWells.n)
        std::printf("[Profile]   GPU light wells: avg %.3f ms, max %.3f ms; adaptive quality level %d (0 = full, 3 = cheapest)\n",
                    k.gpuLightWells.avg(), k.gpuLightWells.max, k.lightWellLevel);
    if (k.gpuOpaqueFull.n && k.gpuOpaqueQuarter.n && k.gpuOpaqueFull.avg() > 0.0) {
        const double r = k.gpuOpaqueQuarter.avg() / k.gpuOpaqueFull.avg();
        std::printf("[Profile]   fill probe: a quarter of the pixels costs %.0f%% of the time -> %s\n", r * 100.0,
                    r < 0.5 ? "FILL-RATE bound (pixel work dominates)" : r > 0.8 ? "VERTEX / DRAW bound (pixels barely matter)" : "mixed");
    }
    std::printf("[Profile]   last frame: %llu chunks, %llu vertices drawn; opaque pass %llu draw calls (%llu chunks batched); CPU submit avg %.3f ms, max %.3f ms\n",
                (unsigned long long)k.drawChunks, (unsigned long long)k.drawVerts, (unsigned long long)k.drawCalls,
                (unsigned long long)k.batchedChunks, k.submitMs.avg(), k.submitMs.max);
    std::printf("[Profile]   model blocks (one draw call each): %llu opaque-pass (avg %.2f ms CPU), %llu see-through (avg %.2f ms CPU)\n",
                (unsigned long long)k.modelCells, k.modelMs.avg(), (unsigned long long)k.seeCells, k.seeMs.avg());
    std::fflush(stdout);
    k.modelMs.reset(); k.seeMs.reset();
    k.submitMs.reset(); k.frameMs.reset(); k.meshMs.reset(); k.uploadMs.reset(); k.meshFrameMs.reset();
    k.gpuOpaqueFull.reset(); k.gpuOpaqueQuarter.reset(); k.gpuTransFull.reset(); k.gpuTransQuarter.reset(); k.gpuLightWells.reset(); k.arenaMs.reset();
    k.facesDiffer = 0; k.facesWave = 0; k.chunksMeshed = 0; k.bytesUploaded = 0; k.cubeFaces = 0; k.quadsOut = 0; k.vertsOut = 0;
}

// call once per frame, with the time the frame took
inline void frameEnd(double frameMs) {
    if (!enabled()) return;
    ++frameCounter();
    static Clock::time_point last = Clock::now();
    Counters& k = c();
    k.frameMs.add(frameMs);
    if (k.meshThisFrame > 0.0) { k.meshFrameMs.add(k.meshThisFrame); k.meshThisFrame = 0.0; }
    const double s = msSince(last) / 1000.0;
    if (s >= 5.0) { report(s); last = Clock::now(); }
}

// ---------------------------------------------------------------------------
// Hitch tracer: names the part of the frame that was slow. Off by default; BS_HITCH=1 (or BS_PROFILE=1) switches it on,
// BS_HITCH_MS=30 sets the limit (a frame slower than that prints one line). The frame is cut at marks; each mark gets the time
// since the one before, so "lua_update 41.2" means the mods' on_update took 41 ms of that frame:
//   [Hitch] t=123.4s frame 44.6 ms: events 0.1 | lua_update 41.2 | world_update 0.4 | draw 1.1 | present 1.8
// "t" is the time since start, so a hitch every 5.0 s (a timer in a mod, autosave, garbage collection) shows as such.
// ---------------------------------------------------------------------------
namespace hitch {
inline bool on() {
    static const bool v = [] { const char* a = std::getenv("BS_HITCH"); const char* b = std::getenv("BS_PROFILE"); return (a && *a == '1') || (b && *b == '1'); }();
    return v;
}
inline double limitMs() {
    static const double v = [] { const char* a = std::getenv("BS_HITCH_MS"); return a ? std::atof(a) : 30.0; }();
    return v;
}
struct Trace {
    static constexpr int kMax = 24;
    const char* name[kMax]; double ms[kMax]; int n = 0;
    std::chrono::steady_clock::time_point last;
};
inline Trace& t() { static Trace x; return x; }
inline double sinceStart() { static const auto t0 = std::chrono::steady_clock::now(); return std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count(); }
inline void begin() { if (!on()) return; Trace& x = t(); x.n = 0; x.last = std::chrono::steady_clock::now(); sinceStart(); }
inline void mark(const char* name) {
    if (!on()) return;
    Trace& x = t();
    const auto now = std::chrono::steady_clock::now();
    if (x.n < Trace::kMax) { x.name[x.n] = name; x.ms[x.n] = std::chrono::duration<double, std::milli>(now - x.last).count(); ++x.n; }
    x.last = now;
}
inline void end(double frameMs) {
    if (!on() || frameMs < limitMs()) return;
    Trace& x = t();
    std::printf("[Hitch] t=%.1fs frame %.1f ms:", sinceStart(), frameMs);
    for (int i = 0; i < x.n; ++i) std::printf("%s %s %.1f", i ? " |" : "", x.name[i], x.ms[i]);
    std::printf("\n");
    std::fflush(stdout);
}
} // namespace hitch

} // namespace renderprof
