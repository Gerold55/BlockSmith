// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Which controller is this? Worked out from the controller's SDL GUID (bus, vendor and product ids) and its name, so the
// game can show the right button names, pick the right menu layout and only use features the controller really has.
//
//   family   "xbox" | "playstation" | "nintendo" | "steam" | "stadia" | "generic"
//   kind     the model: "xbox360", "xboxone", "xboxseries", "ps3", "ps4", "ps5", "ps5_edge", "switch_pro", "joycon",
//            "steam_deck", "steam_controller", "stadia", "8bitdo", "generic"
//   model    a name to show: "PlayStation 5 DualSense", "Xbox controller", ...
//
// Standalone (no GLFW), so it can be tested on its own.

#include <cctype>
#include <cstdint>
#include <cstdlib>
#include <string>

namespace controllerid {

struct Identity {
    std::string family = "generic", kind = "generic", model = "Controller";
    unsigned vid = 0, pid = 0;
    bool known = false;               // recognised by vendor/product id or by name (not just "some controller")
    bool rumble = false;              // can vibrate (through XInput, or directly for PlayStation controllers)
    bool adaptiveTriggers = false;    // PS5
    bool lightbar = false;            // PS4 / PS5
    bool gyro = false, touchpad = false;
};

inline std::string lower(std::string s) { for (auto& c : s) c = (char)std::tolower((unsigned char)c); return s; }
inline bool has(const std::string& s, const char* part) { return s.find(part) != std::string::npos; }

// SDL GUID as 32 hex characters: bytes 0-1 bus, 4-5 vendor, 8-9 product (little endian). XInput pads have the text "xinput".
inline bool parseGuid(const std::string& hex, unsigned& vid, unsigned& pid, bool& xinput) {
    vid = pid = 0; xinput = false;
    if (hex.size() < 32) return false;
    if (hex.compare(0, 12, "78696e707574") == 0) { xinput = true; return true; }   // "xinput"
    auto byte = [&](int i) { return (unsigned)std::strtoul(hex.substr(i * 2, 2).c_str(), nullptr, 16); };
    vid = byte(4) | (byte(5) << 8);
    pid = byte(8) | (byte(9) << 8);
    return true;
}

inline Identity identify(const std::string& guid, const std::string& rawName) {
    Identity id;
    const std::string n = lower(rawName);
    bool xinput = false;
    parseGuid(guid, id.vid, id.pid, xinput);
    auto set = [&](const char* family, const char* kind, const char* model) {
        id.family = family; id.kind = kind; id.model = model; id.known = true;
    };
    // --- by vendor / product id ---
    if (id.vid == 0x054c) {                                        // Sony
        if (id.pid == 0x0ce6) { set("playstation", "ps5", "PlayStation 5 DualSense"); }
        else if (id.pid == 0x0df2) { set("playstation", "ps5_edge", "PlayStation 5 DualSense Edge"); }
        else if (id.pid == 0x05c4 || id.pid == 0x09cc || id.pid == 0x0ba0) { set("playstation", "ps4", "PlayStation 4 DualShock 4"); }
        else if (id.pid == 0x0268) { set("playstation", "ps3", "PlayStation 3 DualShock 3"); }
        else set("playstation", "playstation", "PlayStation controller");
    } else if (id.vid == 0x045e) {                                 // Microsoft
        if (id.pid == 0x028e || id.pid == 0x028f || id.pid == 0x0291 || id.pid == 0x02a1) set("xbox", "xbox360", "Xbox 360 controller");
        else if (id.pid == 0x0b12 || id.pid == 0x0b13 || id.pid == 0x0b05 || id.pid == 0x0b20 || id.pid == 0x0b21) set("xbox", "xboxseries", "Xbox Series controller");
        else set("xbox", "xboxone", "Xbox One controller");
    } else if (id.vid == 0x057e) {                                 // Nintendo
        if (id.pid == 0x2009 || id.pid == 0x2017) set("nintendo", "switch_pro", "Nintendo Switch Pro controller");
        else if (id.pid == 0x2006 || id.pid == 0x2007 || id.pid == 0x200e) set("nintendo", "joycon", "Nintendo Joy-Con");
        else set("nintendo", "switch", "Nintendo controller");
    } else if (id.vid == 0x28de) {                                 // Valve
        if (id.pid == 0x1205) set("steam", "steam_deck", "Steam Deck");
        else set("steam", "steam_controller", "Steam controller");
    } else if (id.vid == 0x18d1 && id.pid == 0x9400) set("stadia", "stadia", "Google Stadia controller");
    else if (id.vid == 0x2dc8) set("xbox", "8bitdo", "8BitDo controller");
    // --- by name (also for XInput, which has no vendor id) ---
    if (!id.known) {
        if (has(n, "dualsense") || has(n, "ps5")) set("playstation", has(n, "edge") ? "ps5_edge" : "ps5", "PlayStation 5 DualSense");
        else if (has(n, "dualshock 4") || has(n, "ps4") || has(n, "wireless controller")) set("playstation", "ps4", "PlayStation 4 DualShock 4");
        else if (has(n, "dualshock 3") || has(n, "ps3") || has(n, "playstation(r)3")) set("playstation", "ps3", "PlayStation 3 DualShock 3");
        else if (has(n, "playstation") || has(n, "sony")) set("playstation", "playstation", "PlayStation controller");
        else if (has(n, "switch") || has(n, "pro controller") || has(n, "joy-con") || has(n, "nintendo")) set("nintendo", has(n, "joy") ? "joycon" : "switch_pro", "Nintendo Switch controller");
        else if (has(n, "steam deck")) set("steam", "steam_deck", "Steam Deck");
        else if (has(n, "steam")) set("steam", "steam_controller", "Steam controller");
        else if (has(n, "stadia")) set("stadia", "stadia", "Google Stadia controller");
        else if (has(n, "series x") || has(n, "series s") || has(n, "xbox series")) set("xbox", "xboxseries", "Xbox Series controller");
        else if (has(n, "xbox one")) set("xbox", "xboxone", "Xbox One controller");
        else if (has(n, "xbox 360")) set("xbox", "xbox360", "Xbox 360 controller");
        else if (xinput || has(n, "xbox") || has(n, "xinput")) set("xbox", "xboxone", "Xbox controller");
        else if (has(n, "8bitdo")) set("xbox", "8bitdo", "8BitDo controller");
    }
    // --- what it can do ---
    id.rumble = id.family == "xbox" || id.family == "playstation" || id.family == "nintendo";   // (the game may still lack a way to drive it)
    id.adaptiveTriggers = id.kind == "ps5" || id.kind == "ps5_edge";
    id.lightbar = id.family == "playstation" && (id.kind == "ps4" || id.adaptiveTriggers);
    id.gyro = id.family == "playstation" || id.family == "nintendo" || id.family == "steam";
    id.touchpad = id.kind == "ps4" || id.adaptiveTriggers;
    if (!id.known && !rawName.empty()) id.model = rawName;
    return id;
}

// The name printed on a button of this controller. `button` is the position in the Xbox layout the engine uses:
// a (bottom) b (right) x (left) y (top) lb rb lt rt back start guide l3 r3 up down left right
inline std::string label(const Identity& id, const std::string& b) {
    struct Row { const char* b; const char *xbox, *ps, *nin; };
    static const Row rows[] = {
        {"a", "A", "Cross", "B"}, {"b", "B", "Circle", "A"}, {"x", "X", "Square", "Y"}, {"y", "Y", "Triangle", "X"},
        {"lb", "LB", "L1", "L"}, {"rb", "RB", "R1", "R"}, {"lt", "LT", "L2", "ZL"}, {"rt", "RT", "R2", "ZR"},
        {"back", "View", "Create", "-"}, {"start", "Menu", "Options", "+"}, {"guide", "Guide", "PS", "Home"},
        {"l3", "L3", "L3", "L3"}, {"r3", "R3", "R3", "R3"},
        {"up", "D-pad Up", "D-pad Up", "D-pad Up"}, {"down", "D-pad Down", "D-pad Down", "D-pad Down"},
        {"left", "D-pad Left", "D-pad Left", "D-pad Left"}, {"right", "D-pad Right", "D-pad Right", "D-pad Right"},
    };
    for (const Row& r : rows) {
        if (b != r.b) continue;
        if (id.family == "playstation") return (id.kind == "ps3" && b == "back") ? "Select" : r.ps;
        if (id.family == "nintendo") return r.nin;
        if (id.family == "steam" && b == "back") return "View";
        return r.xbox;
    }
    return b;
}

}   // namespace controllerid
