// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Automatic performance ("Auto Performance" in Settings > Video): keeps the game at about 60 fps on whatever
// computer, graphics card and graphics API (OpenGL or Vulkan) it runs on, by watching how long frames take.
//
// It never touches the player's own settings. It only moves two numbers the renderer reads:
//   lodStart   chunks farther than this many chunks use Distant Detail (fewer vertices; WorldRenderer::lodFor)
//   drawScale  fraction of the view distance that is drawn (the fog comes in with it, so there is no visible cut-off)
// Level 0 is the full picture (Distant Detail past 8 chunks, the whole view distance). Each level down draws less:
//
//   level  lodStart  drawScale
//     0       8        1.00
//     1       6        1.00
//     2       4        1.00
//     3       4        0.85
//     4       3        0.70
//     5       3        0.55
//
// How it decides (frame(), called once per rendered frame with that frame's time):
//   * Frames are collected for about 1.5 seconds. If more than 20% of them took longer than 1.18 x the target
//     (19.7 ms at 60 fps), or the average is under 22 fps, twice in a row, it goes down one level (two when the average is very bad).
//   * It goes back up one level after a quiet stretch (no slow frames) of `upAfter` seconds: 20 s at first, 8 s when
//     frames are far under the target (more than 90 fps free-running). If a step up is followed by slow frames within
//     10 s, `upAfter` doubles (up to 5 minutes), so a computer that can't hold a level stops trying it again and again.
//     A long calm spell (2 minutes) brings `upAfter` back to 20 s.
//   * While a world has just opened or chunks are still being meshed/uploaded (`busy`), nothing is counted: a real log showed it
//     dropping to the lowest level in the first seconds after loading, which was the loading, not the drawing.
//   * Frames of over 250 ms (loading, saving, switching dimension) are ignored: they are not a rendering problem.
// With vsync on, the frame time cannot show how much headroom there is (it is 16.7 ms either way), which is why going up is
// a careful try and not a guess.
//
// Pure logic, no engine headers: tests/perf_governor_test.cpp runs it on its own (g++ -std=c++17).

#include <algorithm>

struct PerfGovernor {
    static constexpr int kLevels = 6;
    static int lodStartFor(int level) { static const int v[kLevels] = { 8, 6, 4, 4, 3, 3 }; return v[std::clamp(level, 0, kLevels - 1)]; }
    static float drawScaleFor(int level) { static const float v[kLevels] = { 1.0f, 1.0f, 1.0f, 0.85f, 0.70f, 0.55f }; return v[std::clamp(level, 0, kLevels - 1)]; }

    int level = 0;
    double targetMs = 1000.0 / 60.0;     // what a frame should take (set from the frame rate cap, if it is under 60)
    double upAfter = 20.0;               // seconds of calm needed before trying one level up

    void reset() { *this = PerfGovernor{}; }
    void setTargetFps(double fps) { targetMs = 1000.0 / std::clamp(fps, 20.0, 60.0); }

    // One frame of `ms` milliseconds, `now` seconds on any steady clock. Returns true when `level` changed.
    // busy = true while the game is loading or catching up (a world just opened, chunks waiting to be meshed or uploaded): those
    // frames are slow because of that work, not because of the drawing, so they are not counted and the timing starts over.
    bool frame(double ms, double now, bool busy = false) {
        if (busy) { windowStart = -1.0; frames = 0; slow = 0; sumMs = 0.0; strikes = 0; calm = 0.0; return false; }
        if (ms > 250.0 || ms <= 0.0) return false;          // loading, saving, a window drag: not the renderer's doing
        if (windowStart < 0.0) windowStart = now;
        ++frames; sumMs += ms;
        if (ms > targetMs * 1.18) ++slow;
        if (now - windowStart < 1.5 || frames < 20) return false;

        const double avg = sumMs / frames;
        const double slowFrac = static_cast<double>(slow) / frames;
        const int before = level;
        if (slowFrac > 0.20 || avg > 45.0) {
            ++strikes;                                       // two slow stretches in a row (3 s), so one hiccup never moves it
            if (strikes >= 2 && level < kLevels - 1) {
                strikes = 0;
                level = std::min(kLevels - 1, level + (avg > 45.0 ? 2 : 1));
                if (now - lastUp < 10.0) upAfter = std::min(300.0, upAfter * 2.0);   // the step up did not hold: wait longer next time
                lastDown = now;
            }
            calm = 0.0;
        } else if (slowFrac < 0.03) {
            strikes = 0;
            calm += now - windowStart;
            const double need = avg < 11.0 ? std::max(8.0, upAfter * 0.4) : upAfter;
            if (level > 0 && calm >= need && now - lastDown >= need) { --level; lastUp = now; calm = 0.0; }
            else if (level == 0 && calm >= 120.0) upAfter = 20.0;
        } else {
            strikes = 0;
            calm = 0.0;                                      // in between: neither slow enough to drop nor calm enough to rise
        }
        windowStart = now; frames = 0; sumMs = 0.0; slow = 0;
        return level != before;
    }

private:
    double windowStart = -1.0, sumMs = 0.0, calm = 0.0, lastUp = -1000.0, lastDown = -1000.0;
    int frames = 0, slow = 0, strikes = 0;
};
