// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
#include "Vfs.h"   // v44: the game pack
// Settings that client mods add to the Settings screen.
//
//   -- in a client mod, while it loads
//   local size = client.register_setting("hud_size", {
//       label = "Voice List Size", type = "slider", default = 100, min = 50, max = 200, step = 10, suffix = "%",
//       category = "video",                 -- "controls", "video", "sound", "player", "network" - or a name of your own,
//                                           -- which becomes a new category in the sidebar
//       category_label = "Voice Chat",      -- (for your own category) what the sidebar says
//       section = "Voice Chat",             -- the heading over your settings (default: the mod's name)
//       advanced = false,                   -- only with "Advanced" on
//       on_change = function(value) end,    -- when the player changes it (not when the game starts)
//   })
//   size:get()   size:set(150)    client.get_setting("hud_size")
//
//   types: "toggle" (true/false) | "slider" (min, max, step) | "choice" (choices = { "a", "b" } or
//          { { value = "a", label = "Option A" }, ... }) | "text" (max = length, hint)
//
// Values are kept between sessions in clientmods/settings.conf. The Settings screen reads them with
// engine.get_client_settings() and changes them with engine.set_client_setting(key, value).
//
// Header-only. ClientMods::load() calls clientsettings::reset(folder) first, and
// clientsettings::install(client, name) puts register_setting / get_setting into a mod's `client` table.

#include <sol/sol.hpp>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <fstream>
#include <functional>
#include <iostream>
#include <map>
#include <memory>
#include <string>
#include <tuple>
#include <vector>

namespace clientsettings {

struct Def {
    std::string mod, id, key, label, type, category, categoryLabel, section, suffix, hint, note;
    bool advanced = false;
    double min = 0, max = 100, step = 1;
    int maxLen = 64;
    std::vector<std::pair<std::string, std::string>> choices;   // value, label
    std::string value;                                           // stored as text
    std::string def;
    // (never freed: the Lua state it belongs to may be gone first, and the reference must not be released then)
    std::shared_ptr<sol::protected_function> onChange;
    std::shared_ptr<sol::protected_function> chooser;    // choices = function() return { ... } end (asked again each time the screen opens)
    std::shared_ptr<sol::protected_function> getter;     // get = function() return value end   (your own storage is the truth)
    std::shared_ptr<sol::protected_function> setter;     // set = function(value) end          (instead of settings.conf)
    bool dropdown = false;                                // shown as a drop-down list (always for more than 4 choices)
};

struct Registry {
    std::vector<Def> defs;
    std::map<std::string, std::string> saved;      // key -> text (loaded from the file)
    std::string folder;
    bool loaded = false;
};
inline Registry& reg() { static Registry r; return r; }

inline std::string esc(const std::string& s) {
    std::string o;
    for (char c : s) { if (c == '\\') o += "\\\\"; else if (c == '\n') o += "\\n"; else if (c == '\r') o += "\\r"; else o += c; }
    return o;
}
inline std::string unesc(const std::string& s) {
    std::string o;
    for (size_t i = 0; i < s.size(); ++i) {
        if (s[i] == '\\' && i + 1 < s.size()) { ++i; o += s[i] == 'n' ? '\n' : s[i] == 'r' ? '\r' : s[i]; }
        else o += s[i];
    }
    return o;
}
inline std::string filePath() { return reg().folder.empty() ? std::string() : reg().folder + "/settings.conf"; }
inline void load() {
    Registry& r = reg();
    if (r.loaded) return;
    r.loaded = true;
    const std::string p = filePath();
    if (p.empty()) return;
    bsvfs::ifstream in(p);
    std::string line;
    while (std::getline(in, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        const size_t eq = line.find('=');
        if (eq == std::string::npos || line[0] == '#') continue;
        r.saved[line.substr(0, eq)] = unesc(line.substr(eq + 1));
    }
}
inline void save() {
    Registry& r = reg();
    const std::string p = filePath();
    if (p.empty()) return;
    for (const Def& d : r.defs) r.saved[d.key] = d.value;
    std::ofstream out(p, std::ios::trunc);
    out << "# Settings that client mods added to the Settings screen (mod/id = value)\n";
    for (const auto& [k, v] : r.saved) out << k << "=" << esc(v) << "\n";
}

// Called when client mods load (again): forget the old registrations
inline void reset(const std::string& folder) {
    Registry& r = reg();
    r.defs.clear();
    r.folder = folder;
    r.loaded = false;
    load();
}

inline std::string trimNum(double v) {
    char buf[64];
    std::snprintf(buf, sizeof(buf), "%.6g", v);
    return buf;
}

// text -> a valid value of that setting's type (the default when it isn't one)
inline std::string normalise(const Def& d, const std::string& v, bool& ok) {
    ok = true;
    if (d.type == "toggle") {
        if (v == "true" || v == "1") return "true";
        if (v == "false" || v == "0") return "false";
        ok = false; return d.def;
    }
    if (d.type == "slider") {
        char* end = nullptr;
        double n = std::strtod(v.c_str(), &end);
        if (v.empty() || end == v.c_str() || !std::isfinite(n)) { ok = false; return d.def; }
        n = std::clamp(n, d.min, d.max);
        if (d.step > 0) n = d.min + std::round((n - d.min) / d.step) * d.step;
        return trimNum(std::clamp(n, d.min, d.max));
    }
    if (d.type == "choice") {
        if (d.chooser) return v;                         // (a list that changes: the mod decides what is valid)
        for (const auto& c : d.choices) if (c.first == v) return v;
        ok = false; return d.def;
    }
    std::string t = v;                                  // text
    if (static_cast<int>(t.size()) > d.maxLen) t.resize(static_cast<size_t>(d.maxLen));
    return t;
}

inline sol::object typed(const Def& d, sol::state_view lv) {
    if (d.type == "toggle") return sol::make_object(lv, d.value == "true");
    if (d.type == "slider") {
        const double v = std::strtod(d.value.c_str(), nullptr);
        if (v == std::floor(v) && std::fabs(v) < 1e15) return sol::make_object(lv, static_cast<long long>(v));
        return sol::make_object(lv, v);
    }
    return sol::make_object(lv, d.value);
}

inline std::shared_ptr<sol::protected_function> keepFn(const sol::object& o) {
    if (!o.is<sol::function>()) return nullptr;
    // (never freed: the Lua state it belongs to may be gone first)
    return std::shared_ptr<sol::protected_function>(new sol::protected_function(o.as<sol::function>()), [](sol::protected_function*) {});
}
inline std::string toText(const sol::object& v) {
    if (v.is<bool>()) return v.as<bool>() ? "true" : "false";
    if (v.is<double>()) return trimNum(v.as<double>());
    if (v.is<std::string>()) return v.as<std::string>();
    return "";
}
// choices from a list of strings or { value =, label = } tables
inline void readChoices(Def& d, const sol::object& ch) {
    d.choices.clear();
    if (!ch.is<sol::table>()) return;
    sol::table ct = ch.as<sol::table>();
    for (size_t i = 1; i <= ct.size(); ++i) {
        sol::object o = ct[i];
        if (o.is<std::string>()) d.choices.push_back({ o.as<std::string>(), o.as<std::string>() });
        else if (o.is<sol::table>()) {
            sol::table e = o.as<sol::table>();
            const std::string v = e.get_or<std::string>("value", "");
            d.choices.push_back({ v, e.get_or<std::string>("label", v) });
        }
    }
}
// The mod's own accessors and choice lists are asked just before the screen shows them
inline void refreshDef(Def& d) {
    if (d.chooser && d.chooser->valid()) {
        auto r = (*d.chooser)();
        if (r.valid()) { sol::object o = r; readChoices(d, o); }
    }
    if (d.getter && d.getter->valid()) {
        auto r = (*d.getter)();
        if (r.valid()) { sol::object o = r; const std::string t = toText(o); if (!t.empty() || d.type == "text") d.value = t; }
    }
}

inline Def* find(const std::string& key) {
    for (Def& d : reg().defs) if (d.key == key) return &d;
    return nullptr;
}

// Changes a setting (from the Settings screen or the mod itself) and tells the mod
inline std::pair<bool, std::string> set(Def& d, const std::string& text, bool notify = true) {
    bool ok = true;
    const std::string v = normalise(d, text, ok);
    if (!ok) return { false, "Not a valid value for " + d.label };
    if (v == d.value && !d.setter) return { true, "" };
    d.value = v;
    if (d.setter && d.setter->valid()) {
        sol::state_view sv(d.setter->lua_state());
        auto r = (*d.setter)(typed(d, sv));
        if (!r.valid()) { sol::error e = r; std::cerr << "[Client mod " << d.mod << "] set of " << d.id << ": " << e.what() << std::endl; return { false, "The mod couldn't change that" }; }
    } else save();
    if (notify && d.onChange && d.onChange->valid()) {
        auto r = (*d.onChange)(typed(d, sol::state_view(d.onChange->lua_state())));
        if (!r.valid()) { sol::error e = r; std::cerr << "[Client mod " << d.mod << "] on_change of " << d.id << ": " << e.what() << std::endl; }
    }
    return { true, "" };
}

// client.register_setting / client.get_setting (mod = the mod that is loading)
inline void install(sol::table client, std::function<std::string()> loadingMod) {
    client["register_setting"] = [loadingMod](const std::string& id, sol::table t, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        const std::string mod = loadingMod();
        if (mod.empty()) throw std::runtime_error("client.register_setting: call it while your mod loads");
        if (id.empty() || id.find('/') != std::string::npos) throw std::runtime_error("client.register_setting: the id can't be empty or contain '/'");
        Def d;
        d.mod = mod; d.id = id; d.key = mod + "/" + id;
        d.type = t.get_or<std::string>("type", "toggle");
        if (d.type != "toggle" && d.type != "slider" && d.type != "choice" && d.type != "text")
            throw std::runtime_error("client.register_setting: type must be toggle, slider, choice or text");
        d.label = t.get_or<std::string>("label", id);
        std::string cat = t.get_or<std::string>("category", "player");
        if (cat == "network") cat = "server";
        d.category = cat;
        d.categoryLabel = t.get_or<std::string>("category_label", cat);
        d.section = t.get_or<std::string>("section", mod);
        d.suffix = t.get_or<std::string>("suffix", "");
        d.hint = t.get_or<std::string>("hint", "");
        d.note = t.get_or<std::string>("note", "");
        d.advanced = t.get_or("advanced", false);
        d.min = t.get_or("min", 0.0); d.max = t.get_or("max", 100.0); d.step = t.get_or("step", 1.0);
        if (d.max < d.min) std::swap(d.min, d.max);
        d.maxLen = std::clamp(t.get_or("max_length", 64), 1, 200);
        d.getter = keepFn(t["get"]);
        d.setter = keepFn(t["set"]);
        if (d.type == "choice") {
            sol::object ch = t["choices"];
            if (ch.is<sol::function>()) { d.chooser = keepFn(ch); refreshDef(d); }
            else readChoices(d, ch);
            if (d.choices.empty() && !d.chooser) throw std::runtime_error("client.register_setting: a choice setting needs choices = { ... } (or a function that returns them)");
            d.dropdown = t.get_or<std::string>("style", "") == "dropdown" || d.choices.size() > 4 || d.chooser != nullptr;
        }
        // default
        sol::object df = t["default"];
        if (d.type == "toggle") d.def = (df.is<bool>() && df.as<bool>()) ? "true" : "false";
        else if (d.type == "slider") d.def = trimNum(df.is<double>() ? df.as<double>() : d.min);
        else if (d.type == "choice") d.def = df.is<std::string>() ? df.as<std::string>() : (d.choices.empty() ? std::string() : d.choices[0].first);
        else d.def = df.is<std::string>() ? df.as<std::string>() : "";
        { bool ok; d.def = normalise(d, d.def, ok); if (!ok && d.type == "choice" && !d.choices.empty()) d.def = d.choices[0].first; }
        // the saved value, if there is one
        auto it = reg().saved.find(d.key);
        bool ok = false;
        std::string v = it != reg().saved.end() ? normalise(d, it->second, ok) : d.def;
        d.value = ok ? v : d.def;
        sol::object cb = t["on_change"];
        if (cb.is<sol::function>()) d.onChange = std::shared_ptr<sol::protected_function>(new sol::protected_function(cb.as<sol::function>()), [](sol::protected_function*) {});
        // (registered twice: the second replaces the first)
        for (auto itd = reg().defs.begin(); itd != reg().defs.end(); ++itd) if (itd->key == d.key) { reg().defs.erase(itd); break; }
        reg().defs.push_back(d);

        const std::string key = d.key;
        sol::table handle = lv.create_table();
        handle["get"] = [key](sol::object, sol::this_state ts2) -> sol::object {
            Def* x = find(key);
            if (x) refreshDef(*x);
            return x ? typed(*x, sol::state_view(ts2)) : sol::lua_nil;
        };
        handle["set"] = [key](sol::object, sol::object v2) {
            Def* x = find(key);
            if (!x) return std::make_tuple(false, std::string("gone"));
            auto r = set(*x, toText(v2));
            return std::make_tuple(r.first, r.second);
        };
        return handle;
    };
    client["get_setting"] = [loadingMod](const std::string& id, sol::this_state ts) -> sol::object {
        // (your own mod's: while loading, the loading one; later the calling mod can use its handle)
        for (Def& d : reg().defs) if (d.id == id && (loadingMod().empty() || d.mod == loadingMod())) return typed(d, sol::state_view(ts));
        return sol::lua_nil;
    };
}

// For the Settings screen (the game's Lua): every setting, in registration order
inline sol::table menuList(sol::state_view lv) {
    sol::table out = lv.create_table();
    int i = 1;
    for (Def& d : reg().defs) {
        refreshDef(d);
        sol::table e = lv.create_table();
        e["client"] = true;
        e["mod"] = d.mod; e["id"] = d.key; e["label"] = d.label; e["kind"] = (d.type == "choice" && d.dropdown) ? "dropdown" : d.type;
        e["category"] = d.category; e["category_label"] = d.categoryLabel; e["section"] = d.section;
        e["advanced"] = d.advanced; e["suffix"] = d.suffix; e["hint"] = d.hint; e["note"] = d.note;
        if (d.type == "toggle") e["value"] = d.value == "true" ? 1 : 0;
        else if (d.type == "slider") {
            // whole numbers stay whole ("100%", not "100.0%")
            auto num = [&](double v) { return v == std::floor(v) && std::fabs(v) < 1e15 ? sol::make_object(lv, static_cast<long long>(v)) : sol::make_object(lv, v); };
            e["value"] = num(std::strtod(d.value.c_str(), nullptr)); e["min"] = num(d.min); e["max"] = num(d.max); e["step"] = num(d.step > 0 ? d.step : 1);
        }
        else if (d.type == "choice") {
            e["value"] = d.value;
            sol::table opts = lv.create_table();
            int k = 1;
            for (const auto& c : d.choices) { sol::table o = lv.create_table(); o["label"] = c.second; o["value"] = c.first; opts[k++] = o; }
            e["options"] = opts;
        } else { e["value"] = d.value; e["max"] = d.maxLen; }
        out[i++] = e;
    }
    return out;
}

inline std::tuple<bool, std::string> menuSet(const std::string& key, sol::object v) {
    Def* d = find(key);
    if (!d) return { false, "That setting is gone" };
    std::string text;
    if (v.is<bool>()) text = v.as<bool>() ? "true" : "false";
    else if (v.is<double>()) {
        const double n = v.as<double>();
        text = d->type == "toggle" ? (n != 0 ? "true" : "false") : trimNum(n);
    } else if (v.is<std::string>()) text = v.as<std::string>();
    auto r = set(*d, text);
    return { r.first, r.second };
}

}  // namespace clientsettings
