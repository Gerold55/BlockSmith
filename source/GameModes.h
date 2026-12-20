// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Game modes as data. A mode is a name and a list of things a player in it may do. The engine ships four
// (survival, creative, adventure, spectator); a game adds more with engine.register_game_mode (GameModesLua.h).
// The client and the server both read this table, so what a player is allowed to do is decided the same way
// on both sides (the server's answer is the real one).
//
//   gamemodes::get("adventure").can_break      -> false
//   gamemodes::mayBreak("adventure", "glass")  -> true if the game listed "glass" with allowBreak
//
// No Lua and no GL in here: header-only, plain C++17.

#include <algorithm>
#include <cctype>
#include <map>
#include <set>
#include <string>
#include <vector>

namespace gamemodes {

struct Mode {
    std::string name;
    std::string title;                 // shown to players ("Adventure Mode")
    bool can_break = true;             // dig blocks
    bool can_place = true;             // put blocks down
    bool can_interact = true;          // use blocks: doors, buttons, chests, levers (changing a block's state without replacing it)
    bool can_attack = true;            // hit creatures and players
    bool can_pickup = true;            // pick items up from the ground
    bool can_drop = true;              // throw items
    bool can_fly = false;              // double-tap jump to fly
    bool no_clip = false;              // move through blocks (implies flying)
    bool invulnerable = false;         // takes no damage
    bool invisible = false;            // other players do not see you, and you cast no shadow
    bool creative = false;             // creative inventory, one-click breaking, free items (what engine.is_creative() means)
    bool flagged_break = false;        // can_break is false, but blocks the game listed with allowBreak() can be dug
    bool flagged_place = false;        // can_place is false, but blocks listed with allowPlace() can be placed
    bool spectate = false;             // may attach the camera to other players (camera.spectate)
    bool builtin = false;
};

// The names a Lua table (and the /gamemode command) may use for the flags above.
struct Flag { const char* name; bool Mode::*member; };
inline const std::vector<Flag>& flags() {
    static const std::vector<Flag> f = {
        { "break", &Mode::can_break },       { "place", &Mode::can_place },     { "interact", &Mode::can_interact },
        { "attack", &Mode::can_attack },     { "pickup", &Mode::can_pickup },   { "drop", &Mode::can_drop },
        { "fly", &Mode::can_fly },           { "noclip", &Mode::no_clip },      { "invulnerable", &Mode::invulnerable },
        { "invisible", &Mode::invisible },   { "creative", &Mode::creative },   { "flagged_break", &Mode::flagged_break },
        { "flagged_place", &Mode::flagged_place }, { "spectate", &Mode::spectate },
    };
    return f;
}

struct State {
    std::map<std::string, Mode> modes;
    std::set<std::string> breakable;    // blocks an adventure-style mode may dig
    std::set<std::string> placeable;    // blocks an adventure-style mode may place
    State() {
        Mode survival; survival.name = "survival"; survival.title = "Survival Mode"; survival.builtin = true;
        Mode creative = survival; creative.name = "creative"; creative.title = "Creative Mode"; creative.can_fly = true;
        creative.invulnerable = true; creative.creative = true;
        Mode adventure = survival; adventure.name = "adventure"; adventure.title = "Adventure Mode";
        adventure.can_break = false; adventure.can_place = false; adventure.flagged_break = true; adventure.flagged_place = true;
        Mode spectator; spectator.name = "spectator"; spectator.title = "Spectator Mode"; spectator.builtin = true;
        spectator.can_break = spectator.can_place = spectator.can_interact = spectator.can_attack = false;
        spectator.can_pickup = spectator.can_drop = false;
        spectator.can_fly = spectator.no_clip = spectator.invulnerable = spectator.invisible = spectator.spectate = true;
        for (const Mode* m : { &survival, &creative, &adventure, &spectator }) modes[m->name] = *m;
    }
};
inline State& state() { static State s; return s; }

inline bool validName(const std::string& n) {
    if (n.empty() || n.size() > 32) return false;
    for (char c : n) if (!(std::islower(static_cast<unsigned char>(c)) || std::isdigit(static_cast<unsigned char>(c)) || c == '_')) return false;
    return true;
}

inline bool exists(const std::string& name) { return state().modes.count(name) != 0; }

// The mode called `name`; a name nobody registered behaves like survival (a server running a mode this game doesn't know).
inline const Mode& get(const std::string& name) {
    const auto& m = state().modes;
    auto it = m.find(name);
    return it != m.end() ? it->second : m.at("survival");
}

inline std::vector<std::string> names() {
    std::vector<std::string> out;
    for (const auto& [n, m] : state().modes) out.push_back(n);
    return out;
}

// Adds a mode, or replaces one the game registered before. The four built-in ones can be adjusted too (a game may want
// adventure mode to allow breaking), but they keep their names. Returns false and says why when the definition is no good.
inline bool registerMode(Mode m, std::string& err) {
    if (!validName(m.name)) { err = "a game mode's name is 1-32 characters: a-z, 0-9 and _"; return false; }
    if (m.no_clip) m.can_fly = true;                       // moving through blocks is flying
    if (m.can_break) m.flagged_break = false;              // (nothing to list when everything may be dug)
    if (m.can_place) m.flagged_place = false;
    if (m.title.empty()) m.title = m.name;
    m.builtin = state().modes.count(m.name) && state().modes[m.name].builtin;
    state().modes[m.name] = m;
    err.clear();
    return true;
}

inline void allowBreak(const std::string& block, bool on = true) { if (on) state().breakable.insert(block); else state().breakable.erase(block); }
inline void allowPlace(const std::string& block, bool on = true) { if (on) state().placeable.insert(block); else state().placeable.erase(block); }
inline const std::set<std::string>& breakableList() { return state().breakable; }
inline const std::set<std::string>& placeableList() { return state().placeable; }

// May a player in this mode dig / place / use this block?
inline bool mayBreak(const std::string& mode, const std::string& block) {
    const Mode& m = get(mode);
    return m.can_break || (m.flagged_break && state().breakable.count(block) != 0);
}
inline bool mayPlace(const std::string& mode, const std::string& block) {
    const Mode& m = get(mode);
    return m.can_place || (m.flagged_place && state().placeable.count(block) != 0);
}
inline bool mayInteract(const std::string& mode) { return get(mode).can_interact; }

// What a change to one block cell is, from the old and the new block id (0 = air): breaking, placing, replacing, or the same block
// with new state (a door opening).
enum class Edit { None, Break, Place, Replace, Use };
inline Edit classify(unsigned oldId, unsigned newId, bool metaChanged) {
    if (oldId == newId) return metaChanged ? Edit::Use : Edit::None;
    if (newId == 0) return Edit::Break;
    if (oldId == 0) return Edit::Place;
    return Edit::Replace;
}

// Whether a player in `mode` may make that change. Names are the old and new block's names ("" for air).
inline bool mayEdit(const std::string& mode, Edit kind, const std::string& oldName, const std::string& newName) {
    switch (kind) {
        case Edit::None: return true;
        case Edit::Use: return mayInteract(mode);
        case Edit::Break: return mayBreak(mode, oldName);
        case Edit::Place: return mayPlace(mode, newName);
        case Edit::Replace: return mayBreak(mode, oldName) && mayPlace(mode, newName);
    }
    return true;
}

// The mode this computer's own player is in (singleplayer, host, or what the server gave a joined player). The client's code reads it
// for movement, digging, placing and drawing; the server keeps one name per player instead (GameServer).
inline std::string& localMode() { static std::string m = "creative"; return m; }
inline const Mode& local() { return get(localMode()); }

// engine.is_creative() and the creative inventory follow the mode's "creative" flag
inline bool isCreative(const std::string& mode) { return get(mode).creative; }

}   // namespace gamemodes
