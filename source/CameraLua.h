// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// The `camera` Lua API on top of CameraDirector.h. Install once per Lua state: camera_lua::install(lua).
//
//   camera.play{ keys = { {t = 0, pos = {x, y, z}, look = {x, y, z}, fov = 70, ease = "in_out_sine"},
//                         {t = 4, pos = {...}, yaw = 90, pitch = -10, roll = 0}, ... },
//                path = "smooth" | "linear", loop = false, speed = 1, blend_in = 0.6, blend_out = 0.6,
//                lock_input = true, hide_hud = false, hide_hand = true, hide_body = false, bars = 0.12, skippable = false,
//                on_finish = function(finished) end }                       -> true | false, why
//   camera.play("name")                                  a shot saved with camera.register_shot
//   camera.register_shot(name, def) / camera.get_shot(name) -> def | nil / camera.list_shots() / camera.remove_shot(name)
//   camera.stop([blend_seconds]) / camera.pause(on) / camera.seek(seconds) / camera.set_speed(x)
//   camera.orbit{ center = {x, y, z}, radius = 8, height = 3, speed = 12 (degrees/second), start = 0, fov, blend_in, + the flags }
//   camera.set{ pos = {x, y, z}, look = {x, y, z} | yaw = , pitch = , roll = , fov = , blend_in = , + the flags }    hold a pose
//   camera.follow(function() return x, y, z, yaw, pitch [, roll [, fov]] end [, { blend_in = , + the flags }])
//                                                        the camera goes where the function says each frame (nil = the player's)
//   camera.free(true [, { speed = 8, ... }]) / camera.free(false)       a detached free-flying camera (WASD, jump = up, sneak = down)
//   camera.shake(trauma [, { decay =, max_angle =, max_roll =, max_move =, frequency = }])      trauma 0..1, adds up and fades
//   camera.lock_input(on)                                lock the player's movement and looking without moving the camera
//   camera.get_pose() -> { x, y, z, yaw, pitch, roll, fov }     the camera that is drawn right now
//   camera.get_mode() -> "player" | "shot" | "orbit" | "fixed" | "driven" | "free"
//   camera.is_active(), camera.is_playing(), camera.get_time(), camera.get_duration(), camera.skip()
//   camera.save_shot(name, shot_table | registered_name) -> true | false, why     write camera_shots/<name>.json (next to the game)
//   camera.load_shot(name) -> shot_table | nil, why                           read it back (and register it, so camera.play(name) works)
//   camera.list_shot_files() -> names
//   camera.ease(name, t) -> number, camera.eases() -> names, camera.shot_length(def)
//
// Positions are world coordinates; yaw / pitch are the engine's (yaw 90 looks toward +z, pitch up is positive).

#include <algorithm>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <string>
#include <vector>
#include <sol/sol.hpp>
#include "CameraDirector.h"

namespace camera_lua {

inline bool getVec(const sol::object& o, glm::vec3& out) {
    if (o.get_type() != sol::type::table) return false;
    sol::table t = o.as<sol::table>();
    sol::optional<float> x = t["x"], y = t["y"], z = t["z"];
    if (!x) { x = t[1]; y = t[2]; z = t[3]; }
    if (!x || !y || !z) return false;
    out = { *x, *y, *z };
    return true;
}
inline sol::table vecTable(sol::state_view lv, const glm::vec3& v) {
    sol::table t = lv.create_table();
    t["x"] = v.x; t["y"] = v.y; t["z"] = v.z;
    return t;
}
inline float num(const sol::table& t, const char* k, float def) {
    sol::object o = t[k];
    return o.get_type() == sol::type::number ? o.as<float>() : def;
}
inline bool flag(const sol::table& t, const char* k, bool def) {
    sol::object o = t[k];
    return o.get_type() == sol::type::boolean ? o.as<bool>() : def;
}

inline camera::Flags readFlags(const sol::table& t, camera::Flags f = camera::Flags()) {
    f.lockInput = flag(t, "lock_input", f.lockInput);
    f.hideHud = flag(t, "hide_hud", f.hideHud);
    f.hideHand = flag(t, "hide_hand", f.hideHand);
    f.hideBody = flag(t, "hide_body", f.hideBody);
    f.skippable = flag(t, "skippable", f.skippable);
    f.bars = num(t, "bars", f.bars);
    return f;
}

// A Lua shot definition -> Shot. Returns "" or what is wrong (with the key's number).
inline std::string readShot(const sol::table& d, camera::Shot& s) {
    using namespace camera;
    s = Shot();
    if (sol::optional<std::string> n = d["name"]) s.name = *n;
    sol::object keys = d["keys"];
    if (keys.get_type() != sol::type::table) return "a shot needs keys = { {t = 0, pos = {x, y, z}, ...}, ... }";
    int idx = 0;
    sol::table kt = keys.as<sol::table>();
    for (size_t i = 1; i <= kt.size(); ++i) {
        ++idx;
        sol::object ko = kt[i];
        if (ko.get_type() != sol::type::table) return "key " + std::to_string(idx) + " is not a table";
        sol::table k = ko.as<sol::table>();
        Key key;
        sol::object tv = k["t"];
        if (tv.get_type() != sol::type::number) return "key " + std::to_string(idx) + " needs a time: t = seconds";
        key.t = tv.as<float>();
        if (!getVec(k["pos"], key.pos)) return "key " + std::to_string(idx) + " needs pos = {x, y, z}";
        sol::object lk = k["look"];
        if (lk.get_type() != sol::type::lua_nil) {
            if (!getVec(lk, key.look)) return "key " + std::to_string(idx) + ": look = {x, y, z}";
            key.hasLook = true;
        }
        key.yaw = num(k, "yaw", 0.0f); key.pitch = num(k, "pitch", 0.0f); key.roll = num(k, "roll", 0.0f); key.fov = num(k, "fov", 0.0f);
        if (sol::optional<std::string> e = k["ease"]) {
            if (!parseEase(*e, key.ease)) return "key " + std::to_string(idx) + ": unknown ease '" + *e + "' (camera.eases() lists them)";
        }
        s.keys.push_back(key);
    }
    if (sol::optional<std::string> p = d["path"]) {
        if (*p == "linear") s.path = Path::Linear; else if (*p == "smooth") s.path = Path::Smooth;
        else return "path is \"smooth\" or \"linear\"";
    }
    s.loop = flag(d, "loop", false);
    s.speed = num(d, "speed", 1.0f);
    s.blendIn = num(d, "blend_in", s.blendIn);
    s.blendOut = num(d, "blend_out", s.blendOut);
    s.flags = readFlags(d);
    return validate(s);
}

inline sol::table shotTable(sol::state_view lv, const camera::Shot& s) {
    using namespace camera;
    sol::table d = lv.create_table();
    d["name"] = s.name;
    sol::table keys = lv.create_table();
    int i = 1;
    for (const Key& k : s.keys) {
        sol::table t = lv.create_table();
        t["t"] = k.t; t["pos"] = vecTable(lv, k.pos);
        if (k.hasLook) t["look"] = vecTable(lv, k.look); else { t["yaw"] = k.yaw; t["pitch"] = k.pitch; }
        if (k.roll != 0.0f) t["roll"] = k.roll;
        if (k.fov > 0.0f) t["fov"] = k.fov;
        t["ease"] = std::string(easeName(k.ease));
        keys[i++] = t;
    }
    d["keys"] = keys;
    d["path"] = std::string(s.path == Path::Smooth ? "smooth" : "linear");
    d["loop"] = s.loop; d["speed"] = s.speed; d["blend_in"] = s.blendIn; d["blend_out"] = s.blendOut;
    d["lock_input"] = s.flags.lockInput; d["hide_hud"] = s.flags.hideHud; d["hide_hand"] = s.flags.hideHand;
    d["hide_body"] = s.flags.hideBody; d["bars"] = s.flags.bars; d["skippable"] = s.flags.skippable;
    return d;
}

inline std::map<std::string, camera::Shot>& shotRegistry() { static std::map<std::string, camera::Shot> m; return m; }

inline void install(sol::state_view lua) {
    using namespace camera;
    sol::table cam = lua.create_named_table("camera");
    // NOTE: every lambda handed to sol must be trivially destructible (capture only pointers / empty lambdas): sol names a lambda's
    // userdata type by its parameter list alone, so two stateful lambdas with the same parameters share one destructor and crash.
    auto* shots = &shotRegistry();
    shots->clear();

    // Calls a Lua callback without letting its error take the frame down
    auto safeCall = [](sol::protected_function fn, const char* what, auto&&... args) {
        if (!fn.valid()) return;
        sol::protected_function_result r = fn(std::forward<decltype(args)>(args)...);
        if (!r.valid()) { sol::error err = r; std::cerr << "[Camera] " << what << ": " << err.what() << std::endl; }
    };

    auto doPlay = [shots, safeCall](Shot s, sol::optional<sol::table> def, sol::this_state ts) -> std::tuple<bool, sol::object> {
        sol::state_view lv(ts);
        std::function<void(bool)> done;
        if (def) {
            sol::object cb = (*def)["on_finish"];
            if (cb.get_type() == sol::type::function) {
                sol::protected_function fn = cb.as<sol::protected_function>();
                done = [fn, safeCall](bool finished) { safeCall(fn, "on_finish", finished); };
            }
        }
        director().play(std::move(s), done);
        return { true, sol::make_object(lv, sol::lua_nil) };
    };

    cam["play"] = [shots, doPlay](sol::object what, sol::this_state ts) -> std::tuple<bool, sol::object> {
        sol::state_view lv(ts);
        Shot s;
        sol::optional<sol::table> def;
        if (what.get_type() == sol::type::string) {
            auto it = shots->find(what.as<std::string>());
            if (it == shots->end()) return { false, sol::make_object(lv, "no shot called '" + what.as<std::string>() + "' (camera.register_shot)") };
            s = it->second;
        } else if (what.get_type() == sol::type::table) {
            def = what.as<sol::table>();
            const std::string why = readShot(*def, s);
            if (!why.empty()) return { false, sol::make_object(lv, why) };
        } else return { false, sol::make_object(lv, "camera.play(shot table) or camera.play(\"name\")") };
        return doPlay(std::move(s), def, ts);
    };
    cam["register_shot"] = [shots](const std::string& name, sol::table d, sol::this_state ts) -> std::tuple<bool, sol::object> {
        Shot s;
        const std::string why = readShot(d, s);
        if (!why.empty()) return { false, sol::make_object(sol::state_view(ts), why) };
        s.name = name;
        (*shots)[name] = s;
        return { true, sol::make_object(sol::state_view(ts), sol::lua_nil) };
    };
    cam["get_shot"] = [shots](const std::string& name, sol::this_state ts) -> sol::object {
        auto it = shots->find(name);
        if (it == shots->end()) return sol::make_object(ts, sol::lua_nil);
        return sol::make_object(ts, shotTable(sol::state_view(ts), it->second));
    };
    cam["remove_shot"] = [shots](const std::string& name) { return shots->erase(name) > 0; };
    cam["list_shots"] = [shots](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        for (const auto& [n, s] : *shots) t[i++] = n;
        return t;
    };
    cam["shot_length"] = [](sol::table d) -> float { Shot s; return readShot(d, s).empty() ? s.duration() : 0.0f; };
    cam["validate_shot"] = [](sol::table d, sol::this_state ts) -> sol::object {
        Shot s; const std::string why = readShot(d, s);
        return why.empty() ? sol::make_object(ts, sol::lua_nil) : sol::make_object(ts, why);
    };

    cam["stop"] = [](sol::optional<float> blend) { director().stop(blend.value_or(-1.0f)); };
    cam["pause"] = [](sol::optional<bool> on) { director().pause(on.value_or(true)); };
    cam["seek"] = [](float t) { director().seek(t); };
    cam["set_speed"] = [](float s) { director().setSpeed(s); };
    cam["skip"] = []() { return director().skip(); };

    cam["orbit"] = [](sol::table d, sol::this_state ts) -> std::tuple<bool, sol::object> {
        glm::vec3 c;
        if (!getVec(d["center"], c)) return { false, sol::make_object(sol::state_view(ts), "camera.orbit{ center = {x, y, z}, radius, height, speed }") };
        director().orbit(c, num(d, "radius", 8.0f), num(d, "height", 3.0f), num(d, "speed", 12.0f), num(d, "start", 0.0f),
                         readFlags(d), num(d, "blend_in", 0.6f), num(d, "fov", 0.0f));
        return { true, sol::make_object(sol::state_view(ts), sol::lua_nil) };
    };
    cam["set"] = [](sol::table d, sol::this_state ts) -> std::tuple<bool, sol::object> {
        Pose p;
        if (!getVec(d["pos"], p.pos)) return { false, sol::make_object(sol::state_view(ts), "camera.set{ pos = {x, y, z}, look = {x, y, z} | yaw, pitch }") };
        p.yaw = num(d, "yaw", 0.0f); p.pitch = num(d, "pitch", 0.0f); p.roll = num(d, "roll", 0.0f); p.fov = num(d, "fov", 0.0f);
        glm::vec3 look;
        if (getVec(d["look"], look)) lookAngles(p.pos, look, p.yaw, p.pitch);
        director().fixed(p, readFlags(d), num(d, "blend_in", 0.6f));
        return { true, sol::make_object(sol::state_view(ts), sol::lua_nil) };
    };
    cam["follow"] = [safeCall](sol::protected_function fn, sol::optional<sol::table> opts) {
        Flags f; float blend = 0.6f;
        if (opts) { f = readFlags(*opts); blend = num(*opts, "blend_in", 0.6f); }
        director().driven([fn](Pose& out) -> bool {
            sol::protected_function_result r = fn();
            if (!r.valid()) { sol::error err = r; std::cerr << "[Camera] follow: " << err.what() << std::endl; return false; }
            if (r.get_type() != sol::type::number) return false;                 // nil: nothing to follow right now
            const int n = r.return_count();
            auto v = [&](int i, float def) { return i < n && r.get_type(i) == sol::type::number ? r.get<float>(i) : def; };
            out.pos = { v(0, 0), v(1, 0), v(2, 0) };
            out.yaw = v(3, out.yaw); out.pitch = v(4, out.pitch); out.roll = v(5, 0.0f); out.fov = v(6, 0.0f);
            return true;
        }, f, blend);
    };
    cam["free"] = [](sol::object on, sol::optional<sol::table> opts) {
        if (on.get_type() == sol::type::boolean && !on.as<bool>()) { director().stop(0.0f); return; }
        Flags f; f.lockInput = true; f.hideHand = false;
        float speed = 8.0f;
        if (opts) { f = readFlags(*opts, f); speed = num(*opts, "speed", 8.0f); }
        director().free(f, speed);
    };
    cam["shake"] = [](float trauma, sol::optional<sol::table> opts) {
        Shake& s = director().shake();
        if (opts) {
            s.decay = num(*opts, "decay", s.decay); s.maxAngle = num(*opts, "max_angle", s.maxAngle);
            s.maxRoll = num(*opts, "max_roll", s.maxRoll); s.maxMove = num(*opts, "max_move", s.maxMove);
            s.frequency = std::clamp(num(*opts, "frequency", s.frequency), 1.0f, 60.0f);
        }
        director().addShake(std::clamp(trauma, 0.0f, 1.0f));
    };
    cam["lock_input"] = [](bool on) { director().forceLock(on); };

    cam["get_pose"] = [](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        const Pose& p = director().lastPose();
        t["x"] = p.pos.x; t["y"] = p.pos.y; t["z"] = p.pos.z; t["yaw"] = p.yaw; t["pitch"] = p.pitch; t["roll"] = p.roll; t["fov"] = p.fov;
        return t;
    };
    cam["get_mode"] = []() -> std::string {
        switch (director().mode()) {
            case Mode::Shot: return "shot"; case Mode::Orbit: return "orbit"; case Mode::Fixed: return "fixed";
            case Mode::Driven: return "driven"; case Mode::Free: return "free"; case Mode::Player: break;
        }
        return "player";
    };
    cam["is_active"] = []() { return director().active(); };
    cam["is_playing"] = []() { return director().mode() == Mode::Shot; };
    cam["get_time"] = []() { return director().time(); };
    cam["get_duration"] = []() { return director().duration(); };
    cam["ease"] = [](const std::string& name, float t, sol::this_state ts) -> float {
        Ease e;
        if (!parseEase(name, e)) luaL_error(ts.L, "camera.ease: unknown ease '%s'", name.c_str());
        return ease(e, t);
    };
    cam["eases"] = [](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        int i = 1;
        for (const auto& e : easeNames()) t[i++] = std::string(e.first);
        return t;
    };
    // shots on disk: camera_shots/<name>.json (data only; the name is letters, digits, _ and -)
    auto shotPath = [](const std::string& name) -> std::string {
        if (name.empty() || name.size() > 64) return "";
        for (char c : name) if (!(std::isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '-')) return "";
        return "camera_shots/" + name + ".json";
    };
    cam["save_shot_file"] = [shotPath](const std::string& name, const std::string& text, sol::this_state ts) -> std::tuple<bool, sol::object> {
        sol::state_view lv(ts);
        const std::string path = shotPath(name);
        if (path.empty()) return { false, sol::make_object(lv, "a shot's file name is 1-64 letters, digits, _ or -") };
        if (text.size() > 4u * 1024 * 1024) return { false, sol::make_object(lv, "that shot is bigger than 4 MB") };
        std::error_code ec;
        std::filesystem::create_directories("camera_shots", ec);
        std::ofstream f(path, std::ios::binary | std::ios::trunc);
        if (!f) return { false, sol::make_object(lv, "could not write " + path) };
        f.write(text.data(), static_cast<std::streamsize>(text.size()));
        return { true, sol::make_object(lv, sol::lua_nil) };
    };
    cam["load_shot_file"] = [shotPath](const std::string& name, sol::this_state ts) -> std::tuple<sol::object, sol::object> {
        sol::state_view lv(ts);
        const std::string path = shotPath(name);
        if (path.empty()) return { sol::make_object(lv, sol::lua_nil), sol::make_object(lv, "a shot's file name is 1-64 letters, digits, _ or -") };
        bsvfs::ifstream f(path, std::ios::binary);
        if (!f) return { sol::make_object(lv, sol::lua_nil), sol::make_object(lv, "no file " + path) };
        std::string text((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
        if (text.size() > 4u * 1024 * 1024) return { sol::make_object(lv, sol::lua_nil), sol::make_object(lv, "that shot is bigger than 4 MB") };
        return { sol::make_object(lv, text), sol::make_object(lv, sol::lua_nil) };
    };
    cam["list_shot_files"] = [](sol::this_state ts) {
        sol::table t = sol::state_view(ts).create_table();
        std::error_code ec;
        std::vector<std::string> names;
        for (const auto& e : vfsfs::directory_iterator("camera_shots", ec))
            if (e.path().extension() == ".json") names.push_back(e.path().stem().string());
        std::sort(names.begin(), names.end());
        int i = 1;
        for (const auto& n : names) t[i++] = n;
        return t;
    };
    lua.safe_script(R"lua(
        function camera.save_shot(name, def)
            if type(def) == "string" then def = camera.get_shot(def) end
            if type(def) ~= "table" then return false, "no such shot" end
            local why = camera.validate_shot(def)
            if why then return false, why end
            return camera.save_shot_file(name, require("json").encode(def, true))
        end
        function camera.load_shot(name)
            local text, why = camera.load_shot_file(name)
            if not text then return nil, why end
            local t, err = require("json").decode(text)
            if type(t) ~= "table" then return nil, err or "not a shot" end
            local ok, why2 = camera.register_shot(name, t)
            if not ok then return nil, why2 end
            return t
        end
    )lua");
    // the letterbox bars: drawn by the engine through this function, after the HUD
    lua.safe_script(R"lua(
        function render_camera_bars(W, H)
            local b = camera.__bars and camera.__bars() or 0
            if b <= 0 then return end
            ui.draw_rect(0, 0, W, H * b, 0, 0, 0, 1)
            ui.draw_rect(0, H - H * b, W, H * b, 0, 0, 0, 1)
        end
    )lua");
    cam["__bars"] = []() { return director().bars(); };
}

}   // namespace camera_lua
