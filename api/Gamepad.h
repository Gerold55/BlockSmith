// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Game controller support (GLFW's gamepad API: Xbox, PlayStation, Switch Pro and anything SDL knows about).
//
//   gamepad::poll(window, dt, lookFn)   once per frame, right after glfwPollEvents()
//   gamepad::actionDown(action)         isActionDown() asks this too, so a held button works like a held key
//   gamepad::mouseDown(button)          polled mouse buttons (attack / use / menu clicks) ask this too
//   gamepad::install(engineTable)       the Lua table engine.gamepad (see docs, chapter "Controllers")
//
// How it plugs in: nothing in the game knows about controllers. Button presses are turned into the same
// key / mouse / scroll events a keyboard and mouse would make (the engine's own callbacks are called), so every
// screen, mod and client mod that works with a keyboard works with a controller. Held controls (walking, jumping,
// sneaking, hotbar keys) are answered through isActionDown().
//
// Two binding sets ("contexts"): "game" (mouse captured: playing) and "ui" (cursor free: menus, inventory,
// chests, pause). In the "ui" context the left stick moves the cursor and A clicks.

#include <GLFW/glfw3.h>
#include <sol/sol.hpp>
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <vector>

#include "Settings.h"
#include "DualSense.h"
#include "ControllerId.h"

#ifdef _WIN32
#  ifndef WIN32_LEAN_AND_MEAN
#    define WIN32_LEAN_AND_MEAN
#  endif
#  include <windows.h>
#endif

int keyForAction(const std::string& action);   // (main.cpp)

namespace gamepad {

enum Button { A, B, X, Y, LB, RB, BACK, START, GUIDE, L3, R3, DUP, DRIGHT, DDOWN, DLEFT, BUTTON_COUNT };
inline const char* kButtonNames[BUTTON_COUNT] = {"a", "b", "x", "y", "lb", "rb", "back", "start", "guide",
                                                 "l3", "r3", "up", "right", "down", "left"};

struct State {
    bool buttons[BUTTON_COUNT] = {};
    float lx = 0, ly = 0, rx = 0, ry = 0, lt = 0, rt = 0;   // sticks -1..1 (raw), triggers 0..1
};

struct Event { std::string button; bool pressed; std::string action; };

struct Config {
    bool enabled = true;
    float deadzone = 0.20f;          // sticks: radial dead zone
    float triggerThreshold = 0.45f;  // how far a trigger has to go to count as pressed
    float stickThreshold = 0.40f;    // how far a stick has to go to count as walking
    float lookSpeed = 160.0f;        // degrees per second at full tilt
    bool swapSticks = false;         // southpaw: the right stick walks, the left looks
    int swapConfirm = -1;            // menus: swap the bottom and right buttons (Nintendo layout). -1 = automatic for Nintendo controllers
    bool adaptiveTriggers = true;    // DualSense: the triggers click like a real trigger while playing
    float lookCurve = 1.7f;          // 1 = linear; higher = finer aim near the middle
    float cursorSpeed = 1000.0f;     // pixels per second at full tilt (menus)
    bool invertY = false;
    bool capture = false;            // a mod's own screen takes the controller: no default mappings
    std::map<std::string, std::string> game;
    std::map<std::string, std::string> ui;
};

struct Data {
    Config cfg;
    State st, prev, inj;             // inj: what gamepad.simulate() set (raw)
    int jid = -1;
    std::string name;
    controllerid::Identity ident;     // which controller this is (family, model, features), worked out when it is found
    std::string guid;
    bool connected = false;
    bool injected = false;           // gamepad.simulate(): a fake controller (tests)
    bool captured = false;           // callbacks fetched
    GLFWkeyfun keyCb = nullptr;
    GLFWmousebuttonfun mouseCb = nullptr;
    GLFWscrollfun scrollCb = nullptr;
    std::set<std::string> held;      // actions held this frame
    std::vector<Event> events;       // this frame's presses and releases
    bool uiContext = false;
    bool sprintLatch = false, sneakLatch = false;
    double lastScan = -10.0, lastInput = -100.0;
    float scrollAcc = 0.0f;
    bool wasConnected = false;
    // Bedrock-style input mode: whichever device was touched last
    bool controllerMode = false;
    bool synth = false;              // true while we call the engine's callbacks (those are not the keyboard)
    double setX = -100, setY = -100; // where we last put the cursor ourselves
    bool modeChanged = false, connChanged = false;
    // vibration
    struct Pulse { float strong, weak, dur, t; bool fade; };
    std::vector<Pulse> pulses;
    bool vibration = true;
    float vibrationScale = 1.0f;
    // DualSense (PlayStation 5)
    dualsense::Device ds;
    dualsense::Output dsLast;        // what was sent last
    bool dsSent = false;
    bool trigUser[2] = {false, false};          // a mod set this trigger's effect (0 = left, 1 = right)
    dualsense::Effect trigEff[2];
    bool dsLightbar = false; uint8_t dsR = 0, dsG = 0, dsB = 0;
    bool dsLeds = false; uint8_t dsLedMask = 0;
    // digging feel
    double digAt = -10.0, breakAt = -10.0;
    float digProgress = 0.0f, digTough = 0.0f;
    int preferred = -1;              // gamepad.use_device(): a joystick id (-1 = automatic)
    std::string preferredGuid;       // gamepad.use_device("guid"): the same controller after a replug (ids change)
    std::string layout = "auto";     // button layout for controllers the system does not map: auto | xbox | playstation | nintendo
    bool rawMode = false;            // reading the joystick directly (not through an SDL mapping)
    float restLt = -1.0f, restRt = -1.0f; bool restSet = false;   // where a raw trigger axis rests
    unsigned short outStrong = 0, outWeak = 0;   // what the motors are told right now
};

inline Data& D() { static Data d; return d; }

inline void defaultBindings(Config& c) {
    c.game = {{"a", "jump"},       {"b", "drop"},         {"x", "pick_block"},     {"y", "inventory"},
              {"lb", "hotbar_prev"}, {"rb", "hotbar_next"}, {"lt", "use"},          {"rt", "attack"},
              {"start", "pause"},  {"back", "player_list"}, {"l3", "sprint_toggle"}, {"r3", "sneak_toggle"},
              {"up", "third_person"}, {"down", "chat"},     {"left", "hide_hud"},    {"right", "debug_info"}};
    c.ui = {{"a", "click"},   {"x", "right_click"}, {"b", "back"},       {"y", "inventory"},
            {"lb", "scroll_up"}, {"rb", "scroll_down"}, {"start", "back"}, {"back", "player_list"}};
}

inline float dead(float v, float dz) {   // one axis, for triggers
    return std::fabs(v) < dz ? 0.0f : v;
}

// Radial dead zone: direction kept, length rescaled so the edge of the dead zone is 0 and the rim is 1.
inline void stick(float& x, float& y, float dz) {
    const float m = std::sqrt(x * x + y * y);
    if (m < dz) { x = y = 0.0f; return; }
    const float s = std::min(1.0f, (m - dz) / (1.0f - dz)) / m;
    x *= s; y *= s;
}

// ---------------------------------------------------------------------------------------------------------------------
// Reading a controller. Two ways:
//   * GLFW's gamepad API, when the system has a mapping for the controller (SDL's database): reliable, used when it can be.
//   * The raw joystick, with a built-in layout (xbox / playstation / nintendo): for every controller the database does not
//     know. No setup: pick the controller (and, if its buttons come out wrong, the layout) in Settings > Controller.
// ---------------------------------------------------------------------------------------------------------------------
struct Layout {
    const char* id;
    int btn[BUTTON_COUNT];                 // joystick button index for each Button, -1 = none
    int lx, ly, rx, ry;                    // stick axes
    int ltAxis, rtAxis;                    // trigger axes (-1 = none)
    int ltBtn, rtBtn;                      // trigger buttons (when there is no axis)
};
//                        A  B  X  Y  LB RB BK ST GD L3 R3 U  R  D  L
inline const Layout kLayouts[] = {
    { "xbox",        { 0, 1, 2, 3, 4, 5, 6, 7,-1, 8, 9,-1,-1,-1,-1 }, 0, 1, 2, 3, 4, 5, -1, -1 },
    // DirectInput PlayStation pads (DualShock 4, DualSense): Square 0, Cross 1, Circle 2, Triangle 3, L1 4, R1 5, L2 6, R2 7,
    // Share 8, Options 9, L3 10, R3 11, PS 12. Axes: LX LY RX L2 R2 RY.
    { "playstation", { 1, 2, 0, 3, 4, 5, 8, 9,12,10,11,-1,-1,-1,-1 }, 0, 1, 2, 5, 3, 4,  6,  7 },
    { "nintendo",    { 0, 1, 2, 3, 4, 5, 8, 9,12,10,11,-1,-1,-1,-1 }, 0, 1, 2, 3,-1,-1,  6,  7 },
};
inline const Layout& layoutFor(const std::string& choice, const std::string& family) {
    std::string want = choice;
    if (want == "auto" || want.empty()) want = family == "playstation" ? "playstation" : family == "nintendo" ? "nintendo" : "xbox";
    for (const Layout& l : kLayouts) if (want == l.id) return l;
    return kLayouts[0];
}

inline bool usableJoystick(int j) {      // a controller, not a mouse or a keyboard that shows up as a joystick
    if (!glfwJoystickPresent(j)) return false;
    int na = 0, nb = 0;
    glfwGetJoystickAxes(j, &na); glfwGetJoystickButtons(j, &nb);
    return na >= 2 && nb >= 6;
}

inline int pickDevice() {
    Data& d = D();
    if (!d.preferredGuid.empty())
        for (int j = GLFW_JOYSTICK_1; j <= GLFW_JOYSTICK_LAST; ++j) {
            if (!glfwJoystickPresent(j)) continue;
            const char* gd = glfwGetJoystickGUID(j);
            if (gd && d.preferredGuid == gd) return j;
        }
    if (d.preferred >= 0 && glfwJoystickPresent(d.preferred)) return d.preferred;
    for (int j = GLFW_JOYSTICK_1; j <= GLFW_JOYSTICK_LAST; ++j) if (glfwJoystickIsGamepad(j)) return j;
    for (int j = GLFW_JOYSTICK_1; j <= GLFW_JOYSTICK_LAST; ++j) if (usableJoystick(j)) return j;
    return -1;
}

inline bool readRaw(State& s, int jid, const Layout& L) {
    Data& d = D();
    int na = 0, nb = 0, nh = 0;
    const float* a = glfwGetJoystickAxes(jid, &na);
    const unsigned char* b = glfwGetJoystickButtons(jid, &nb);
    const unsigned char* h = glfwGetJoystickHats(jid, &nh);
    if (!a || !b || na < 2) return false;
    auto ax = [&](int i) { return i >= 0 && i < na ? a[i] : 0.0f; };
    for (int i = 0; i < BUTTON_COUNT; ++i) {
        const int k = L.btn[i];
        s.buttons[i] = k >= 0 && k < nb && b[k] == GLFW_PRESS;
    }
    if (h && nh > 0) {
        s.buttons[DUP]    = (h[0] & GLFW_HAT_UP) != 0;
        s.buttons[DRIGHT] = (h[0] & GLFW_HAT_RIGHT) != 0;
        s.buttons[DDOWN]  = (h[0] & GLFW_HAT_DOWN) != 0;
        s.buttons[DLEFT]  = (h[0] & GLFW_HAT_LEFT) != 0;
    }
    s.lx = ax(L.lx); s.ly = ax(L.ly); s.rx = ax(L.rx); s.ry = ax(L.ry);
    // Triggers: an axis that rests at -1 (0..1 after (a+1)/2) or at 0; the first reading says which
    if (!d.restSet) {
        d.restLt = L.ltAxis >= 0 && L.ltAxis < na ? a[L.ltAxis] : -1.0f;
        d.restRt = L.rtAxis >= 0 && L.rtAxis < na ? a[L.rtAxis] : -1.0f;
        d.restSet = true;
    }
    auto trig = [&](int axis, int btn, float rest) {
        if (axis >= 0 && axis < na) {
            const float v = (a[axis] - rest) / std::max(0.2f, 1.0f - rest);
            return std::max(0.0f, std::min(1.0f, v));
        }
        return btn >= 0 && btn < nb && b[btn] == GLFW_PRESS ? 1.0f : 0.0f;
    };
    s.lt = trig(L.ltAxis, L.ltBtn, d.restLt);
    s.rt = trig(L.rtAxis, L.rtBtn, d.restRt);
    return true;
}

inline bool readReal(State& s, int& jid, std::string& name) {
    Data& d = D();
    const double now = glfwGetTime();
    if (jid >= 0 && (!glfwJoystickPresent(jid) || pickDevice() != jid)) jid = -1;
    if (jid < 0) {
        if (now - d.lastScan < 0.5) return false;   // look for a controller twice a second
        d.lastScan = now;
        jid = pickDevice();
        if (jid < 0) return false;
        const bool pad = glfwJoystickIsGamepad(jid) == GLFW_TRUE;
        const char* n = pad ? glfwGetGamepadName(jid) : glfwGetJoystickName(jid);
        name = n ? n : "Controller";
        const char* gd = glfwGetJoystickGUID(jid);
        d.guid = gd ? gd : "";
        d.ident = controllerid::identify(d.guid, name);      // (which controller: family, model, features)
        d.restSet = false;
    }
    d.rawMode = !(glfwJoystickIsGamepad(jid) == GLFW_TRUE) || d.layout != "auto";
    if (d.rawMode) return readRaw(s, jid, layoutFor(d.layout, d.ident.family));
    GLFWgamepadstate g;
    if (!glfwGetGamepadState(jid, &g)) return false;
    for (int i = 0; i < BUTTON_COUNT; ++i) s.buttons[i] = g.buttons[i] == GLFW_PRESS;
    s.lx = g.axes[GLFW_GAMEPAD_AXIS_LEFT_X];  s.ly = g.axes[GLFW_GAMEPAD_AXIS_LEFT_Y];
    s.rx = g.axes[GLFW_GAMEPAD_AXIS_RIGHT_X]; s.ry = g.axes[GLFW_GAMEPAD_AXIS_RIGHT_Y];
    s.lt = (g.axes[GLFW_GAMEPAD_AXIS_LEFT_TRIGGER] + 1.0f) * 0.5f;
    s.rt = (g.axes[GLFW_GAMEPAD_AXIS_RIGHT_TRIGGER] + 1.0f) * 0.5f;
    return true;
}

inline bool isPlayStation(const std::string& n) {
    std::string l = n;
    for (auto& c : l) c = (char)std::tolower((unsigned char)c);
    return l.find("playstation") != std::string::npos || l.find("dualsense") != std::string::npos ||
           l.find("dualshock") != std::string::npos || l.find("ps4") != std::string::npos ||
           l.find("ps5") != std::string::npos || l.find("sony") != std::string::npos;
}

inline const char* actionOf(const std::map<std::string, std::string>& m, const std::string& b) {
    auto it = m.find(b);
    return it == m.end() ? nullptr : it->second.c_str();
}

namespace haptics { inline bool preset(const std::string& n); }   // (below)

// A key action (inventory, chat...) as a tap on the key it's bound to; a mouse key as a click.
inline void tapKeyFor(GLFWwindow* w, const std::string& action) {
    Data& d = D();
    struct Guard { Data& d; Guard(Data& x) : d(x) { d.synth = true; } ~Guard() { d.synth = false; } } guard(d);
    const int key = keyForAction(action);
    if (key == GLFW_KEY_UNKNOWN) return;
    if (key >= 1000) {                                      // mouse key (kMouseKeyBase + button)
        if (d.mouseCb) { d.mouseCb(w, key - 1000, GLFW_PRESS, 0); d.mouseCb(w, key - 1000, GLFW_RELEASE, 0); }
        return;
    }
    if (d.keyCb) {
        d.keyCb(w, key, glfwGetKeyScancode(key), GLFW_PRESS, 0);
        d.keyCb(w, key, glfwGetKeyScancode(key), GLFW_RELEASE, 0);
    }
}

inline void tapKey(GLFWwindow* w, int key) {
    Data& d = D();
    struct Guard { Data& d; Guard(Data& x) : d(x) { d.synth = true; } ~Guard() { d.synth = false; } } guard(d);
    if (!d.keyCb) return;
    d.keyCb(w, key, glfwGetKeyScancode(key), GLFW_PRESS, 0);
    d.keyCb(w, key, glfwGetKeyScancode(key), GLFW_RELEASE, 0);
}

// What a button press (pressed = true) or release does, besides being a held action.
inline void fireEdge(GLFWwindow* w, const std::string& action, bool pressed) {
    Data& d = D();
    struct Guard { Data& d; Guard(Data& x) : d(x) { d.synth = true; } ~Guard() { d.synth = false; } } guard(d);
    if (action == "click" || action == "right_click") {
        if (pressed) haptics::preset("tick");                  // a little tap in the hand
        if (d.mouseCb) d.mouseCb(w, action == "click" ? GLFW_MOUSE_BUTTON_LEFT : GLFW_MOUSE_BUTTON_RIGHT,
                                 pressed ? GLFW_PRESS : GLFW_RELEASE, 0);
        return;
    }
    if (!pressed) return;
    if (action == "pause" || action == "back") { tapKey(w, GLFW_KEY_ESCAPE); return; }
    if (action == "hotbar_prev" || action == "scroll_up")  { if (d.scrollCb) d.scrollCb(w, 0.0, 1.0);  return; }
    if (action == "hotbar_next" || action == "scroll_down") { if (d.scrollCb) d.scrollCb(w, 0.0, -1.0); return; }
    if (action == "sprint_toggle") { d.sprintLatch = !d.sprintLatch; return; }
    if (action == "sneak_toggle")  { d.sneakLatch = !d.sneakLatch; return; }
    if (action == "inventory" || action == "chat" || action == "command" || action == "third_person" ||
        action == "hide_hud" || action == "debug_info")
        tapKeyFor(w, action);
}

// ---------------------------------------------------------------------------------------------------------
// Vibration. Windows: XInput (Xbox controllers, and PlayStation / Switch pads through Steam Input or DS4Windows).
// Loaded on demand, so there is nothing to link. Other systems: GLFW has no vibration, so these do nothing.
// ---------------------------------------------------------------------------------------------------------
namespace haptics {
#ifdef _WIN32
struct XVib { WORD l, r; };
typedef DWORD(WINAPI* SetStateFn)(DWORD, XVib*);
inline SetStateFn setState() {
    static SetStateFn fn = []() -> SetStateFn {
        const char* dlls[] = {"xinput1_4.dll", "xinput1_3.dll", "xinput9_1_0.dll"};
        for (const char* n : dlls)
            if (HMODULE h = LoadLibraryA(n))
                if (auto f = (SetStateFn)GetProcAddress(h, "XInputSetState")) return f;
        return nullptr;
    }();
    return fn;
}
inline bool available() { return setState() != nullptr; }
inline void output(unsigned short strong, unsigned short weak) {
    if (auto f = setState()) for (DWORD i = 0; i < 4; ++i) { XVib v{strong, weak}; f(i, &v); }
}
#else
inline bool available() { return false; }
inline void output(unsigned short, unsigned short) {}
#endif

inline void add(float strong, float weak, float seconds, bool fade = true) {
    Data& d = D();
    if (seconds <= 0.0f) return;
    d.pulses.push_back({std::clamp(strong, 0.0f, 1.0f), std::clamp(weak, 0.0f, 1.0f), seconds, 0.0f, fade});
    if (d.pulses.size() > 16) d.pulses.erase(d.pulses.begin());
}

// Named effects the game and mods use
inline bool preset(const std::string& n) {
    if (n == "tick")      add(0.00f, 0.25f, 0.04f, false);   // a UI step
    else if (n == "place")     { add(0.50f, 0.55f, 0.07f, false); add(0.20f, 0.25f, 0.10f); }   // a block settling
    else if (n == "break")     { add(0.85f, 0.95f, 0.09f, false); add(0.30f, 0.40f, 0.20f); }   // (breakBlock() scales it)
    else if (n == "hit")       { add(0.50f, 0.90f, 0.08f, false); add(0.20f, 0.30f, 0.12f); }   // you hit something
    else if (n == "hurt")      { add(0.90f, 0.70f, 0.12f, false); add(0.45f, 0.35f, 0.30f); }   // you were hit
    else if (n == "death")     add(1.00f, 1.00f, 0.70f);
    else if (n == "explosion") { add(1.00f, 1.00f, 0.15f, false); add(0.70f, 0.50f, 0.55f); }
    else if (n == "land")      { add(0.60f, 0.20f, 0.07f, false); add(0.20f, 0.05f, 0.12f); }   // a hard landing
    else if (n == "bow")       add(0.00f, 0.50f, 0.15f);
    else return false;
    return true;
}

// DualSense: motors, adaptive triggers, light bar. `active` = a controller is the input device and the window has focus.
inline void dsUpdate(double now, bool active, float s, float k) {
    Data& d = D();
    if (!d.ds.ensureOpen(now)) return;
    dualsense::Output o;
    if (active) {
        o.strong = (uint8_t)(std::clamp(s * d.vibrationScale, 0.0f, 1.0f) * 255.0f);
        o.weak = (uint8_t)(std::clamp(k * d.vibrationScale, 0.0f, 1.0f) * 255.0f);
        const bool playing = !d.uiContext && !d.cfg.capture && d.cfg.adaptiveTriggers;
        o.left  = d.trigUser[0] ? d.trigEff[0] : (playing ? dualsense::effectWeapon(3, 5, 3) : dualsense::Effect());
        dualsense::Effect rt = playing ? dualsense::effectWeapon(3, 5, 4) : dualsense::Effect();
        if (playing && now - d.digAt < 0.15)                                  // digging: the trigger buzzes and stiffens as the block gives
            rt = dualsense::effectVibration(1, 2 + (int)(d.digProgress * 5.0f), 22 + (int)(d.digTough * 14.0f));
        else if (playing && now - d.breakAt < 0.25)                           // it broke: the trigger lets go
            rt = dualsense::Effect();
        o.right = d.trigUser[1] ? d.trigEff[1] : rt;
        o.lightbar = d.dsLightbar; o.r = d.dsR; o.g = d.dsG; o.b = d.dsB;
        o.leds = d.dsLeds; o.ledMask = d.dsLedMask;
    } else {
        o.lightbar = d.dsLightbar; o.r = d.dsR; o.g = d.dsG; o.b = d.dsB;     // (the colour stays; motors and triggers rest)
        o.leds = d.dsLeds; o.ledMask = d.dsLedMask;
    }
    if (d.dsSent && o == d.dsLast) return;
    if (now - d.ds.sentAt() < 0.012) return;                                // at most ~80 reports a second
    if (d.ds.write(o, now)) { d.dsLast = o; d.dsSent = true; }
    else d.dsSent = false;
}

// Called every frame: mixes the running pulses and sends the result to the motors when it changes
inline void update(float dt, bool allowed) {
    Data& d = D();
    float s = 0.0f, k = 0.0f;
    for (auto& p : d.pulses) {
        p.t += dt;
        const float f = p.fade ? std::max(0.0f, 1.0f - p.t / p.dur) : 1.0f;
        s = std::max(s, p.strong * f);
        k = std::max(k, p.weak * f);
    }
    const double nowT = glfwGetTime();
    if (nowT - d.digAt < 0.15 && allowed) {                                  // digging right now
        const float period = 0.16f + 0.12f * d.digTough;
        const float phase = (float)std::fmod(nowT, (double)period) / period;
        const float thump = phase < 0.35f ? 1.0f - phase / 0.35f : 0.0f;
        s = std::max(s, (0.20f + 0.50f * d.digTough) * thump * (0.6f + 0.4f * d.digProgress));
        const float grit = std::fmod((float)nowT * 17.0f, 1.0f) < 0.5f ? 1.0f : 0.55f;
        k = std::max(k, (0.10f + 0.45f * d.digProgress) * grit);
    }
    d.pulses.erase(std::remove_if(d.pulses.begin(), d.pulses.end(), [](const Data::Pulse& p) { return p.t >= p.dur; }),
                   d.pulses.end());
    if (!allowed || !d.vibration) { s = k = 0.0f; d.pulses.clear(); }
    const unsigned short S = (unsigned short)(std::clamp(s * d.vibrationScale, 0.0f, 1.0f) * 65535.0f);
    const unsigned short K = (unsigned short)(std::clamp(k * d.vibrationScale, 0.0f, 1.0f) * 65535.0f);
    if (S != d.outStrong || K != d.outWeak) { d.outStrong = S; d.outWeak = K; output(S, K); }
    dsUpdate(glfwGetTime(), allowed, s, k);
}
}   // namespace haptics

// Engine hooks: a named effect, only felt while a controller is the input device
inline void haptic(const char* name) {
    Data& d = D();
    if (d.connected && d.controllerMode) haptics::preset(name);
}

// Digging, held: call every frame while a block is being dug. progress 0..1, seconds = how long this block takes.
// Feels like it: thumps from the big motor (slower and heavier for hard blocks) over a gritty buzz that
// grows as the block gives. On a DualSense the right trigger buzzes and stiffens too.
inline void dig(float progress, float seconds) {
    Data& d = D();
    if (!d.connected || !d.controllerMode) return;
    d.digAt = glfwGetTime();
    d.digProgress = std::clamp(progress, 0.0f, 1.0f);
    d.digTough = std::clamp(seconds / 2.0f, 0.0f, 1.0f);
}
// The block broke (seconds = how hard it was: stone is heavier than leaves): a crack, then it settles
inline void breakBlock(float seconds) {
    Data& d = D();
    if (!d.connected || !d.controllerMode) return;
    const float t = std::clamp(seconds / 2.0f, 0.0f, 1.0f);
    haptics::add(0.55f + 0.45f * t, 0.85f + 0.15f * t, 0.07f + 0.04f * t, false);          // the crack
    haptics::add(0.15f + 0.30f * t, 0.30f + 0.20f * t, 0.16f + 0.10f * t, true);            // what's left of it
    d.breakAt = glfwGetTime();
    d.digAt = -10.0;
}

// The keyboard or mouse was used (called from the engine's own key / mouse callbacks): back to keyboard mode.
inline void noteKeyboard() {
    Data& d = D();
    if (d.synth) return;
    if (d.controllerMode) { d.controllerMode = false; d.modeChanged = true; }
}
inline void noteMouseMove(double x, double y) {
    Data& d = D();
    if (d.synth) return;
    if (std::fabs(x - d.setX) < 2.5 && std::fabs(y - d.setY) < 2.5) return;   // that was us moving the cursor
    noteKeyboard();
}
// Once after poll(): did the input mode / the connection change? (fills the arguments)
inline bool takeModeChange(bool& controllerMode) {
    Data& d = D();
    if (!d.modeChanged) return false;
    d.modeChanged = false; controllerMode = d.controllerMode; return true;
}
inline bool takeConnectionChange(bool& connected, std::string& name) {
    Data& d = D();
    if (!d.connChanged) return false;
    d.connChanged = false; connected = d.connected; name = d.name; return true;
}

// Once per frame, right after glfwPollEvents(). lookFn(deltaYawDegrees, deltaPitchDegrees) turns the camera.
inline void poll(GLFWwindow* w, float dt, const std::function<void(float, float)>& lookFn) {
    Data& d = D();
    if (!d.captured) {   // the engine's own callbacks (all set before the first frame): we call them for controller input
        d.keyCb = glfwSetKeyCallback(w, nullptr);          glfwSetKeyCallback(w, d.keyCb);
        d.mouseCb = glfwSetMouseButtonCallback(w, nullptr); glfwSetMouseButtonCallback(w, d.mouseCb);
        d.scrollCb = glfwSetScrollCallback(w, nullptr);    glfwSetScrollCallback(w, d.scrollCb);
        d.captured = true;
    }
    d.events.clear();
    d.held.clear();
    d.prev = d.st;

    State s;
    bool have = false;
    if (d.injected) { have = true; s = d.inj; }
    else if (d.cfg.enabled && glfwGetWindowAttrib(w, GLFW_FOCUSED)) have = readReal(s, d.jid, d.name);
    d.connected = have || d.injected;
    if (d.connected != d.wasConnected) {
        d.wasConnected = d.connected;
        std::fprintf(stderr, d.connected ? "[Gamepad] connected: %s\n" : "[Gamepad] disconnected\n", d.name.c_str());
        d.sprintLatch = d.sneakLatch = false;
        d.connChanged = true;
        if (!d.connected && d.controllerMode) { d.controllerMode = false; d.modeChanged = true; }
    }
    if (!have) { d.st = State(); haptics::update(dt, false); return; }
    d.st = s;
    State& cur = d.st;

    // sticks and triggers
    float lx = cur.lx, ly = cur.ly, rx = cur.rx, ry = cur.ry;
    stick(lx, ly, d.cfg.deadzone);
    stick(rx, ry, d.cfg.deadzone);
    if (d.cfg.swapSticks) { std::swap(lx, rx); std::swap(ly, ry); }
    cur.lx = lx; cur.ly = ly; cur.rx = rx; cur.ry = ry;
    // The two triggers behave as buttons "lt" and "rt" (not part of GLFW's button list)
    const bool lt = cur.lt > d.cfg.triggerThreshold, rt = cur.rt > d.cfg.triggerThreshold;
    static bool ltPrev = false, rtPrev = false;

    // anything touched keeps the pad "active" (for button prompts)
    bool any = std::fabs(lx) + std::fabs(ly) + std::fabs(rx) + std::fabs(ry) > 0.0f || lt || rt;
    for (int i = 0; i < BUTTON_COUNT; ++i) any = any || cur.buttons[i];
    if (any) {
        d.lastInput = glfwGetTime();
        if (!d.controllerMode && d.cfg.enabled) { d.controllerMode = true; d.modeChanged = true; }
    }
    haptics::update(dt, d.controllerMode && glfwGetWindowAttrib(w, GLFW_FOCUSED));

    const bool cursorFree = glfwGetInputMode(w, GLFW_CURSOR) != GLFW_CURSOR_DISABLED;
    d.uiContext = cursorFree;
    const auto& binds = cursorFree ? d.cfg.ui : d.cfg.game;

    // button list incl. the triggers
    struct B { const char* name; bool now, before; };
    std::vector<B> bs;
    for (int i = 0; i < BUTTON_COUNT; ++i) bs.push_back({kButtonNames[i], cur.buttons[i], d.prev.buttons[i]});
    bs.push_back({"lt", lt, ltPrev});
    bs.push_back({"rt", rt, rtPrev});
    ltPrev = lt; rtPrev = rt;

    for (const B& b : bs) {
        std::string bn = b.name;
        if (cursorFree && d.cfg.swapConfirm != 0 && (d.cfg.swapConfirm == 1 || d.ident.family == "nintendo")) {   // Nintendo layout: the right button confirms
            if (bn == "a") bn = "b"; else if (bn == "b") bn = "a";
        }
        const char* a = actionOf(binds, bn);
        if (b.now != b.before) d.events.push_back({b.name, b.now, a ? a : ""});
        if (d.cfg.capture || !a) continue;
        if (b.now) d.held.insert(a);
        if (b.now != b.before) fireEdge(w, a, b.now);
    }
    if (d.cfg.capture) return;

    if (!cursorFree) {
        // walking: the left stick as the four movement keys
        if (-ly > d.cfg.stickThreshold) d.held.insert("forward");
        if ( ly > d.cfg.stickThreshold) d.held.insert("back");
        if (-lx > d.cfg.stickThreshold) d.held.insert("left");
        if ( lx > d.cfg.stickThreshold) d.held.insert("right");
        if (std::fabs(lx) + std::fabs(ly) < 0.1f) d.sprintLatch = false;   // stop walking: sprint ends
        if (d.sprintLatch) d.held.insert("sprint");
        if (d.sneakLatch)  d.held.insert("sneak");
        if (d.held.count("hotbar_prev") || d.held.count("hotbar_next")) {   // (they're edge actions, not held)
            d.held.erase("hotbar_prev"); d.held.erase("hotbar_next");
        }
        // looking
        const float c = d.cfg.lookCurve;
        const float cx = std::copysign(std::pow(std::fabs(rx), c), rx);
        const float cy = std::copysign(std::pow(std::fabs(ry), c), ry);
        if ((cx != 0.0f || cy != 0.0f) && lookFn)
            lookFn(cx * d.cfg.lookSpeed * dt, (d.cfg.invertY ? cy : -cy) * d.cfg.lookSpeed * dt);
        d.scrollAcc = 0.0f;
    } else {
        // menus: the left stick (and the d-pad, slower) moves the cursor, the right stick scrolls
        float mx = lx, my = ly;
        if (cur.buttons[DLEFT])  mx -= 0.35f;
        if (cur.buttons[DRIGHT]) mx += 0.35f;
        if (cur.buttons[DUP])    my -= 0.35f;
        if (cur.buttons[DDOWN])  my += 0.35f;
        if (mx != 0.0f || my != 0.0f) {
            const float m = std::sqrt(mx * mx + my * my);
            const float k = std::pow(std::min(m, 1.0f), 1.5f) / m * d.cfg.cursorSpeed * dt;
            double x, y; int ww, wh;
            glfwGetCursorPos(w, &x, &y);
            glfwGetWindowSize(w, &ww, &wh);
            x = std::clamp(x + mx * k, 0.0, (double)ww - 1.0);
            y = std::clamp(y + my * k, 0.0, (double)wh - 1.0);
            glfwSetCursorPos(w, x, y);
            d.setX = x; d.setY = y;
        }
        d.synth = true;
        d.scrollAcc += -ry * 10.0f * dt;
        while (d.scrollAcc >= 1.0f)  { if (d.scrollCb) d.scrollCb(w, 0.0, 1.0);  d.scrollAcc -= 1.0f; }
        while (d.scrollAcc <= -1.0f) { if (d.scrollCb) d.scrollCb(w, 0.0, -1.0); d.scrollAcc += 1.0f; }
        d.synth = false;
    }
}

// The controller's own on-screen pointer is shown (a controller is the input device and a menu is open)
inline bool showCursor() { const Data& d = D(); return d.connected && d.controllerMode && d.uiContext && !d.cfg.capture; }

// Held through the controller? (movement, jump, sneak, sprint, hotbarN, drop, pick_block, player_list... and
// any action name a mod made up)
inline bool actionDown(const std::string& action) { return D().held.count(action) != 0; }

// A polled mouse button (0 = left, 1 = right): "attack"/"click" and "use"/"right_click"
inline bool mouseDown(int button) {
    const auto& h = D().held;
    if (button == 0) return h.count("attack") || h.count("click");
    if (button == 1) return h.count("use") || h.count("right_click");
    return false;
}

// ---------------------------------------------------------------------------------------------------------
// Lua: engine.gamepad
// ---------------------------------------------------------------------------------------------------------
inline int buttonIndex(const std::string& n) {
    for (int i = 0; i < BUTTON_COUNT; ++i) if (n == kButtonNames[i]) return i;
    return -1;
}

inline void install(sol::table& engineTable) {
    Data& d = D();
    d.cfg = Config();               // a (re)loaded mod set starts from the defaults
    defaultBindings(d.cfg);
    d.injected = false;
    d.controllerMode = false; d.trigUser[0] = d.trigUser[1] = false; d.dsLightbar = d.dsLeds = false; d.dsSent = false; d.pulses.clear(); d.vibration = true; d.vibrationScale = 1.0f;
    d.sprintLatch = d.sneakLatch = false;
    d.preferred = -1; d.preferredGuid.clear(); d.layout = "auto"; d.rawMode = false; d.restSet = false;
    d.st = d.prev = d.inj = State();
    {   // controller mappings of your own: gamecontrollerdb.txt next to the game (SDL format)
        bsvfs::ifstream f("gamecontrollerdb.txt", std::ios::binary);
        if (f) {
            std::string all((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
            glfwUpdateGamepadMappings(all.c_str());
        }
    }
    {   // controllers set up in the game (Settings > Controller)
        bsvfs::ifstream f("gamepad_mappings.txt", std::ios::binary);
        if (f) {
            std::string all((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
            glfwUpdateGamepadMappings(all.c_str());
        }
    }
    sol::state_view lua(engineTable.lua_state());
    sol::table t = lua.create_table();
    t["is_connected"] = []() { return D().connected; };
    t["name"] = []() { return D().name; };
    // true for ~5 seconds after the last controller input (a good moment to show "Press A" prompts)
    t["is_active"] = []() { return D().connected && glfwGetTime() - D().lastInput < 5.0; };
    t["is_ui"] = []() { return D().uiContext; };
    // gamepad.stick("left"|"right") -> x, y   (-1..1, dead zone applied; y is down-positive like screen y)
    t["stick"] = [](const std::string& which) {
        const State& s = D().st;
        return which == "right" ? std::make_tuple(s.rx, s.ry) : std::make_tuple(s.lx, s.ly);
    };
    // gamepad.trigger("left"|"right") -> 0..1
    t["trigger"] = [](const std::string& which) { return which == "right" ? D().st.rt : D().st.lt; };
    // gamepad.button("a") -> held   (a b x y lb rb back start guide l3 r3 up right down left; lt / rt too)
    t["button"] = [](const std::string& n) {
        const Data& dd = D();
        if (n == "lt") return dd.st.lt > dd.cfg.triggerThreshold;
        if (n == "rt") return dd.st.rt > dd.cfg.triggerThreshold;
        const int i = buttonIndex(n);
        return i >= 0 && dd.st.buttons[i];
    };
    // gamepad.pressed("a") / released("a") -> changed this frame
    t["pressed"] = [](const std::string& n) {
        for (const auto& e : D().events) if (e.button == n && e.pressed) return true;
        return false;
    };
    t["released"] = [](const std::string& n) {
        for (const auto& e : D().events) if (e.button == n && !e.pressed) return true;
        return false;
    };
    // gamepad.get_events() -> { {button="a", pressed=true, action="jump"}, ... }   this frame's changes
    t["get_events"] = [](sol::this_state ts) {
        sol::state_view v(ts);
        sol::table out = v.create_table();
        int i = 1;
        for (const auto& e : D().events) {
            sol::table r = v.create_table();
            r["button"] = e.button; r["pressed"] = e.pressed; r["action"] = e.action;
            out[i++] = r;
        }
        return out;
    };
    // gamepad.action_down("jump") -> is the controller holding that action (any name a bind made up)
    t["action_down"] = [](const std::string& a) { return actionDown(a); };

    // gamepad.bind("y", "inventory" [, "game"|"ui"])   gamepad.unbind("y" [, ctx])
    t["bind"] = [](const std::string& b, const std::string& a, sol::optional<std::string> ctx) {
        if (b != "lt" && b != "rt" && buttonIndex(b) < 0) return false;
        (ctx && *ctx == "ui" ? D().cfg.ui : D().cfg.game)[b] = a;
        return true;
    };
    t["unbind"] = [](const std::string& b, sol::optional<std::string> ctx) {
        (ctx && *ctx == "ui" ? D().cfg.ui : D().cfg.game).erase(b);
    };
    t["get_bindings"] = [](sol::this_state ts, sol::optional<std::string> ctx) {
        sol::state_view v(ts);
        sol::table out = v.create_table();
        for (const auto& kv : (ctx && *ctx == "ui" ? D().cfg.ui : D().cfg.game)) out[kv.first] = kv.second;
        return out;
    };
    t["reset_bindings"] = []() { defaultBindings(D().cfg); };

    // gamepad.set_option("look_speed", 200)  names: enabled, deadzone, trigger_threshold, stick_threshold,
    //   look_speed (deg/s), look_curve, cursor_speed (px/s), invert_y, capture
    t["set_option"] = [](const std::string& n, sol::object v) {
        Config& c = D().cfg;
        auto num = [&](float& f) { if (v.is<double>()) f = (float)v.as<double>(); };
        auto flag = [&](bool& f) { if (v.is<bool>()) f = v.as<bool>(); };
        if (n == "enabled") flag(c.enabled);
        else if (n == "deadzone") { num(c.deadzone); c.deadzone = std::clamp(c.deadzone, 0.0f, 0.9f); }
        else if (n == "trigger_threshold") num(c.triggerThreshold);
        else if (n == "stick_threshold") num(c.stickThreshold);
        else if (n == "look_speed") num(c.lookSpeed);
        else if (n == "look_curve") { num(c.lookCurve); c.lookCurve = std::max(1.0f, c.lookCurve); }
        else if (n == "cursor_speed") num(c.cursorSpeed);
        else if (n == "invert_y") flag(c.invertY);
        else if (n == "swap_sticks") flag(c.swapSticks);
        else if (n == "adaptive_triggers") flag(c.adaptiveTriggers);
        else if (n == "swap_confirm") { if (v.is<bool>()) c.swapConfirm = v.as<bool>() ? 1 : 0; else c.swapConfirm = -1; }
        else if (n == "capture") flag(c.capture);
        else return false;
        return true;
    };
    t["get_option"] = [](sol::this_state ts, const std::string& n) -> sol::object {
        sol::state_view v(ts);
        const Config& c = D().cfg;
        if (n == "enabled") return sol::make_object(v, c.enabled);
        if (n == "deadzone") return sol::make_object(v, c.deadzone);
        if (n == "trigger_threshold") return sol::make_object(v, c.triggerThreshold);
        if (n == "stick_threshold") return sol::make_object(v, c.stickThreshold);
        if (n == "look_speed") return sol::make_object(v, c.lookSpeed);
        if (n == "look_curve") return sol::make_object(v, c.lookCurve);
        if (n == "cursor_speed") return sol::make_object(v, c.cursorSpeed);
        if (n == "invert_y") return sol::make_object(v, c.invertY);
        if (n == "swap_sticks") return sol::make_object(v, c.swapSticks);
        if (n == "adaptive_triggers") return sol::make_object(v, c.adaptiveTriggers);
        if (n == "swap_confirm") { if (c.swapConfirm < 0) return sol::lua_nil; return sol::make_object(v, c.swapConfirm == 1); }
        if (n == "capture") return sol::make_object(v, c.capture);
        return sol::lua_nil;
    };
    // gamepad.set_capture(true): the controller belongs to your screen - the game's own mappings stop
    // (no walking, looking, clicking); you read gamepad.stick / button / get_events yourself. Give it back with false.
    t["set_capture"] = [](bool on) { D().cfg.capture = on; };

    // gamepad.button_label("a") -> "A" (Xbox) or "Cross" (PlayStation); sticks "l3" -> "L3"/"L3"
    t["button_label"] = [](const std::string& b) -> std::string {
        return controllerid::label(D().connected ? D().ident : controllerid::Identity(), b);
    };

    // --- which controller is this (worked out by itself) ---
    // gamepad.family() -> "xbox" | "playstation" | "nintendo" | "steam" | "stadia" | "generic"  ("" = no controller)
    // gamepad.kind()   -> "ps5", "ps4", "xboxseries", "xboxone", "xbox360", "switch_pro", "steam_deck", ... or "generic"
    // gamepad.model()  -> "PlayStation 5 DualSense" (a name to show)
    // gamepad.info()   -> { family, kind, model, name, vid, pid, known, connection ("usb" | "bluetooth" | "unknown"),
    //                       vibration, adaptive_triggers, lightbar, gyro, touchpad }
    // gamepad.capabilities() -> the features part of info(): what works right now (adaptive_triggers only when a DualSense is open)
    t["family"] = []() { return D().connected ? D().ident.family : std::string(); };
    t["kind"] = []() { return D().connected ? D().ident.kind : std::string(); };
    t["model"] = []() { return D().connected ? D().ident.model : std::string(); };
    auto featuresOf = [](sol::state_view v) {
        const Data& dd = D();
        sol::table c = v.create_table();
        const bool ds = dd.ds.isOpen();
        c["vibration"] = dd.connected && ((dd.ident.family == "xbox" && haptics::available()) || ds);
        c["adaptive_triggers"] = dd.connected && ds && dd.ident.adaptiveTriggers;
        c["lightbar"] = dd.connected && ds && dd.ident.lightbar;
        c["gyro"] = dd.connected && dd.ident.gyro;          // (the controller has one; the game doesn't read it yet)
        c["touchpad"] = dd.connected && dd.ident.touchpad;
        return c;
    };
    t["capabilities"] = [featuresOf](sol::this_state ts) { return featuresOf(sol::state_view(ts)); };
    t["info"] = [featuresOf](sol::this_state ts) {
        sol::state_view v(ts);
        const Data& dd = D();
        sol::table c = featuresOf(v);
        c["family"] = dd.connected ? dd.ident.family : std::string();
        c["kind"] = dd.connected ? dd.ident.kind : std::string();
        c["model"] = dd.connected ? dd.ident.model : std::string();
        c["name"] = dd.name;
        c["vid"] = dd.ident.vid; c["pid"] = dd.ident.pid; c["known"] = dd.ident.known;
        std::string conn = "unknown";
        if (dd.ds.isOpen()) conn = dd.ds.isBluetooth() ? "bluetooth" : "usb";
        else if (dd.guid.size() >= 2) { const std::string bus = dd.guid.substr(0, 2); conn = bus == "03" ? "usb" : (bus == "05" ? "bluetooth" : "unknown"); }
        c["connection"] = conn;
        return c;
    };

    // gamepad.simulate({buttons = {a = true}, lx = 0, ly = -1, rx = 0, ry = 0, lt = 0, rt = 0})
    // A pretend controller (automated tests, input from elsewhere). gamepad.simulate(nil) removes it.
    t["simulate"] = [](sol::object o) {
        Data& dd = D();
        if (!o.is<sol::table>()) { dd.injected = false; dd.st = State(); dd.inj = State(); return; }
        sol::table tb = o.as<sol::table>();
        dd.injected = true;
        if (sol::optional<sol::table> idt = tb["identity"]) {      // pretend to be a certain controller (tests): { name = ..., guid = ... }
            dd.name = (*idt).get_or(std::string("name"), std::string("Simulated controller"));
            dd.guid = (*idt).get_or(std::string("guid"), std::string());
            dd.ident = controllerid::identify(dd.guid, dd.name);
        }
        if (dd.name.empty()) { dd.name = "Simulated controller"; dd.ident = controllerid::identify("", dd.name); }
        State s;
        if (sol::optional<sol::table> bt = tb["buttons"])
            for (int i = 0; i < BUTTON_COUNT; ++i) s.buttons[i] = (*bt)[kButtonNames[i]].get_or(false);
        s.lx = tb.get_or("lx", 0.0f); s.ly = tb.get_or("ly", 0.0f);
        s.rx = tb.get_or("rx", 0.0f); s.ry = tb.get_or("ry", 0.0f);
        s.lt = tb.get_or("lt", 0.0f); s.rt = tb.get_or("rt", 0.0f);
        dd.inj = s;
    };
    // --- input mode (Bedrock-style: whichever device you touched last) ---
    // gamepad.input_mode() -> "controller" | "keyboard".  Show button prompts ("A Select") only in controller mode.
    // Also called for you: a global on_input_mode_changed(mode) and on_gamepad_connected(connected, name).
    t["input_mode"] = []() { return std::string(D().controllerMode ? "controller" : "keyboard"); };
    t["is_controller_mode"] = []() { return D().controllerMode; };

    // --- PlayStation 5 DualSense (Windows; USB or Bluetooth) ---
    // gamepad.is_dualsense() -> a DualSense is connected and answering
    t["is_dualsense"] = []() { return D().ds.isOpen(); };
    // gamepad.trigger_effect("left"|"right"|"both", kind, ...) -> true if applied (a DualSense is there)
    //   "off"                              no resistance
    //   "feedback", position, strength     resistance from position 0-9 on, strength 1-8
    //   "weapon", start, end, strength     a click between start 2-7 and end (start+1..8): like a gun trigger
    //   "vibration", position, amp, hz     the trigger buzzes from position 0-9: amp 1-8, frequency in Hz
    //   "bow", start, end, strength, snap  tension and a snap at the end
    //   "default"                          back to the game's own (a light click while playing)
    t["trigger_effect"] = [](const std::string& side, const std::string& kind, sol::variadic_args va) {
        Data& dd = D();
        auto arg = [&](size_t i, int def) { return i < va.size() && va[i].is<double>() ? (int)va[i].as<double>() : def; };
        dualsense::Effect e;
        bool user = true;
        if (kind == "off") e = dualsense::Effect();
        else if (kind == "feedback") e = dualsense::effectFeedback(arg(0, 4), arg(1, 4));
        else if (kind == "weapon") e = dualsense::effectWeapon(arg(0, 3), arg(1, 5), arg(2, 4));
        else if (kind == "vibration") e = dualsense::effectVibration(arg(0, 2), arg(1, 4), arg(2, 30));
        else if (kind == "bow") e = dualsense::effectBow(arg(0, 2), arg(1, 6), arg(2, 5), arg(3, 5));
        else if (kind == "default") user = false;
        else return false;
        for (int i = 0; i < 2; ++i) {
            if ((i == 0 && side == "right") || (i == 1 && side == "left")) continue;
            dd.trigUser[i] = user; dd.trigEff[i] = e;
        }
        return dd.ds.isOpen();
    };
    // gamepad.set_lightbar(r, g, b)  0-255; gamepad.set_lightbar(nil) gives it back.   gamepad.set_player_leds(mask 0-31)
    t["set_lightbar"] = [](sol::optional<int> r, sol::optional<int> g, sol::optional<int> b) {
        Data& dd = D();
        if (!r) { dd.dsLightbar = false; dd.dsSent = false; return; }
        dd.dsLightbar = true;
        dd.dsR = (uint8_t)std::clamp(*r, 0, 255); dd.dsG = (uint8_t)std::clamp(g.value_or(0), 0, 255); dd.dsB = (uint8_t)std::clamp(b.value_or(0), 0, 255);
    };
    t["set_player_leds"] = [](sol::optional<int> mask) {
        Data& dd = D();
        dd.dsLeds = mask.has_value(); dd.dsLedMask = (uint8_t)(mask.value_or(0) & 0x1F);
    };
    // gamepad.get_dualsense_report() -> hex of the last report sent (for debugging)
    t["get_dualsense_report"] = []() { return dualsense::hex(D().ds.lastReport()); };

    // gamepad.dig(progress 0..1, seconds)  every frame while a block is being dug (the engine does this itself)
    // gamepad.break_block(seconds)         the block broke: a crack that is heavier for harder blocks
    t["dig"] = [](float progress, float seconds) { dig(progress, seconds); };
    t["break_block"] = [](float seconds) { breakBlock(seconds); };

    // --- any controller ---
    // gamepad.devices() -> { { id, name, guid, is_gamepad, axes, buttons, hats, active }, ... }  every joystick the system shows
    t["devices"] = [](sol::this_state ts) {
        sol::state_view v(ts);
        sol::table out = v.create_table();
        int n = 1;
        for (int j = GLFW_JOYSTICK_1; j <= GLFW_JOYSTICK_LAST; ++j) {
            if (!glfwJoystickPresent(j)) continue;
            sol::table e = v.create_table();
            int na = 0, nb = 0, nh = 0;
            glfwGetJoystickAxes(j, &na); glfwGetJoystickButtons(j, &nb); glfwGetJoystickHats(j, &nh);
            const char* nm = glfwGetJoystickName(j); const char* gd = glfwGetJoystickGUID(j);
            e["id"] = j; e["name"] = nm ? nm : "?"; e["guid"] = gd ? gd : "";
            e["is_gamepad"] = glfwJoystickIsGamepad(j) == GLFW_TRUE;
            e["usable"] = usableJoystick(j);       // looks like a controller (not a mouse, keyboard...)
            e["axes"] = na; e["buttons"] = nb; e["hats"] = nh;
            e["active"] = D().jid == j;
            out[n++] = e;
        }
        return out;
    };
    // gamepad.use_device(id | guid | nil)  which controller to use (nil = automatic). A guid string finds the same
    //   controller again after it is unplugged and plugged back in (the ids change, the guid does not).
    t["use_device"] = [](sol::object what) {
        Data& d = D();
        d.preferred = -1; d.preferredGuid.clear();
        if (what.is<int>()) d.preferred = what.as<int>();
        else if (what.is<std::string>()) d.preferredGuid = what.as<std::string>();
        d.jid = -1; d.lastScan = -10.0; d.restSet = false;
    };
    // gamepad.set_layout("auto" | "xbox" | "playstation" | "nintendo")  how the buttons of a controller the system has
    //   no mapping for are read (auto: from what the controller is). gamepad.get_layout(), gamepad.layouts()
    t["set_layout"] = [](const std::string& l) {
        Data& d = D();
        if (l != "auto" && l != "xbox" && l != "playstation" && l != "nintendo") return false;
        d.layout = l; d.jid = -1; d.lastScan = -10.0; d.restSet = false;
        return true;
    };
    t["get_layout"] = []() { return D().layout; };
    t["layouts"] = [](sol::this_state ts) {
        sol::state_view v(ts);
        sol::table out = v.create_table();
        out[1] = "auto"; out[2] = "xbox"; out[3] = "playstation"; out[4] = "nintendo";
        return out;
    };
    // gamepad.is_raw() -> true while the controller is read through a built-in layout (no system mapping)
    t["is_raw"] = []() { return D().connected && D().rawMode; };
    // gamepad.raw(id) -> { name, guid, axes = {...}, buttons = {...}, hats = {...} }   what the controller says, unmapped
    //   (for learning a controller's buttons: see ControllerSettings in mods/base/controller.lua)
    t["raw"] = [](sol::this_state ts, int id) -> sol::object {
        sol::state_view v(ts);
        if (id < GLFW_JOYSTICK_1 || id > GLFW_JOYSTICK_LAST || !glfwJoystickPresent(id)) return sol::lua_nil;
        sol::table e = v.create_table();
        int na = 0, nb = 0, nh = 0;
        const float* a = glfwGetJoystickAxes(id, &na);
        const unsigned char* b = glfwGetJoystickButtons(id, &nb);
        const unsigned char* h = glfwGetJoystickHats(id, &nh);
        sol::table ta = v.create_table(), tb = v.create_table(), th = v.create_table();
        for (int i = 0; i < na; ++i) ta[i + 1] = a[i];
        for (int i = 0; i < nb; ++i) tb[i + 1] = b[i] == GLFW_PRESS;
        for (int i = 0; i < nh; ++i) th[i + 1] = (int)h[i];
        const char* nm = glfwGetJoystickName(id); const char* gd = glfwGetJoystickGUID(id);
        e["name"] = nm ? nm : "?"; e["guid"] = gd ? gd : "";
        e["axes"] = ta; e["buttons"] = tb; e["hats"] = th;
        return sol::make_object(v, e);
    };
    // gamepad.apply_mapping(id, { a = "b0", b = "b1", ..., dpup = "h0.1", leftx = "a0", lefty = "~a1", lefttrigger = "a4" })
    //   teaches the game this controller (SDL mapping: bN button, aN axis, hN.M hat, ~ inverted, + / - half axes).
    //   Keys: a b x y back guide start leftstick rightstick leftshoulder rightshoulder dpup dpright dpdown dpleft
    //         leftx lefty rightx righty lefttrigger righttrigger.   Saved in gamepad_mappings.txt, loaded at start-up.
    t["apply_mapping"] = [](int id, sol::table m) {
        if (!glfwJoystickPresent(id)) return false;
        const char* gd = glfwGetJoystickGUID(id); const char* nm = glfwGetJoystickName(id);
        if (!gd) return false;
        std::string line = std::string(gd) + "," + (nm ? nm : "Controller");
        for (const char* k : {"a", "b", "x", "y", "back", "guide", "start", "leftstick", "rightstick", "leftshoulder",
                              "rightshoulder", "dpup", "dpright", "dpdown", "dpleft", "leftx", "lefty", "rightx",
                              "righty", "lefttrigger", "righttrigger"}) {
            sol::optional<std::string> v = m[k];
            if (v && !v->empty()) line += std::string(",") + k + ":" + *v;
        }
#if defined(_WIN32)
        line += ",platform:Windows";
#elif defined(__APPLE__)
        line += ",platform:Mac OS X";
#else
        line += ",platform:Linux";
#endif
        for (char c : line) if (c == '\n' || c == '\r') return false;
        if (!glfwUpdateGamepadMappings((line + "\n").c_str())) return false;
        // keep it: one line per controller in gamepad_mappings.txt
        std::map<std::string, std::string> all;
        { bsvfs::ifstream in("gamepad_mappings.txt"); std::string l;
          while (std::getline(in, l)) { if (l.size() > 33 && l[0] != '#') all[l.substr(0, 32)] = l; } }
        all[std::string(gd)] = line;
        std::ofstream out("gamepad_mappings.txt", std::ios::trunc);
        out << "# Controllers set up in Settings > Controller (SDL mapping format). Delete a line to forget a controller.\n";
        for (const auto& kv : all) out << kv.second << "\n";
        D().jid = -1;
        return true;
    };

    // --- vibration ---
    // gamepad.rumble(strong, weak, seconds [, fade])  strong = the big (low) motor, weak = the small (high) one; 0..1
    t["rumble"] = [](float strong, float weak, float seconds, sol::optional<bool> fade) {
        if (D().connected && D().controllerMode) haptics::add(strong, weak, seconds, fade.value_or(true));
    };
    // gamepad.haptic("hurt")  named effects: tick place break hit hurt death explosion land bow
    t["haptic"] = [](const std::string& n) {
        if (!D().connected || !D().controllerMode) return false;
        return haptics::preset(n);
    };
    t["stop_rumble"] = []() { D().pulses.clear(); };
    // gamepad.set_vibration(enabled [, strength 0..1])   gamepad.vibration_available() -> can this system vibrate
    t["set_vibration"] = [](bool on, sol::optional<float> scale) {
        D().vibration = on;
        if (scale) D().vibrationScale = std::clamp(*scale, 0.0f, 1.0f);
    };
    t["vibration_available"] = []() { return haptics::available(); };
    // gamepad.get_rumble() -> strong, weak   what the motors are doing right now (0..1)
    t["get_rumble"] = []() { return std::make_tuple(D().outStrong / 65535.0f, D().outWeak / 65535.0f); };
    engineTable["gamepad"] = t;
}

}   // namespace gamepad
