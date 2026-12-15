// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// F11 fullscreen: borderless-style full screen on the monitor the window is mostly on, and back to the old window size and place.
//   fullscreen::toggle(window)       switch
//   fullscreen::isFullscreen()       true while full screen
// The framebuffer-size callback already handles the resize, so both renderers follow.
#include <GLFW/glfw3.h>
#include <algorithm>

namespace fullscreen {

struct State { bool on = false; int x = 100, y = 100, w = 1280, h = 720; };
inline State& state() { static State s; return s; }
inline bool isFullscreen() { return state().on; }

// the monitor that holds most of the window (the primary one when unsure)
inline GLFWmonitor* monitorOf(GLFWwindow* win) {
    int wx, wy, ww, wh, count = 0;
    glfwGetWindowPos(win, &wx, &wy);
    glfwGetWindowSize(win, &ww, &wh);
    GLFWmonitor** list = glfwGetMonitors(&count);
    GLFWmonitor* best = glfwGetPrimaryMonitor();
    long bestArea = -1;
    for (int i = 0; i < count; ++i) {
        int mx, my;
        glfwGetMonitorPos(list[i], &mx, &my);
        const GLFWvidmode* m = glfwGetVideoMode(list[i]);
        if (!m) continue;
        const long ox = std::max(0, std::min(wx + ww, mx + m->width) - std::max(wx, mx));
        const long oy = std::max(0, std::min(wy + wh, my + m->height) - std::max(wy, my));
        if (ox * oy > bestArea) { bestArea = ox * oy; best = list[i]; }
    }
    return best;
}

inline void set(GLFWwindow* win, bool on) {
    State& s = state();
    if (!win || on == s.on) return;
    if (on) {
        glfwGetWindowPos(win, &s.x, &s.y);
        glfwGetWindowSize(win, &s.w, &s.h);
        GLFWmonitor* mon = monitorOf(win);
        const GLFWvidmode* m = mon ? glfwGetVideoMode(mon) : nullptr;
        if (!m) return;
        glfwSetWindowMonitor(win, mon, 0, 0, m->width, m->height, m->refreshRate);
        s.on = true;
    } else {
        glfwSetWindowMonitor(win, nullptr, s.x, s.y, s.w > 100 ? s.w : 1280, s.h > 100 ? s.h : 720, 0);
        s.on = false;
    }
}
inline void toggle(GLFWwindow* win) { set(win, !state().on); }

}  // namespace fullscreen
