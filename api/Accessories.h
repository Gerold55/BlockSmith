// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Accessories: models that sit on a player's body - hats, visible backpacks, capes, wings, glasses, tails - drawn on the player model
// and seen by everyone, like the cosmetic mods of Minecraft. (The armour of Equipment.h is drawn on the body's own bones; an
// accessory is a separate model attached to one bone, so it turns with the head, swings with the arm, leans with the body.)
//
//   engine.register_accessory{ name = "mymod:top_hat", model = <engine.load_model(...)>, bone = "head",
//                              offset = { 0, 32, 0 },       -- where the model's origin goes, in PIXELS of the player model (1 px = 1/16 block)
//                              rotation = { 0, 0, 0 },      -- degrees (x, y, z)
//                              scale = 1,                   -- or { x, y, z }
//                              texture = "top_hat.png" }    -- optional: a picture instead of the model's own (found like any texture)
//   engine.set_accessory("hat", "mymod:top_hat")   put it on (in the slot "hat": one accessory per slot, you choose the slot names)
//   engine.set_accessory("hat", nil)               take it off
//   engine.get_accessory("hat") -> "mymod:top_hat" or nil          engine.list_accessories() -> { names }
//
// What you wear is told to the server and from there to everyone (the same path as armour: Equipment.h, Net.cpp), so other players
// see your hat and your backpack. Each game draws it from ITS OWN registration: a mod that registers accessories must run on every
// client (a Craft & Ruin style game mod does; the server sends its mods). Unknown names are skipped (and said once).
// Bones of the Craft & Ruin player: root lower_body upper_body upper_arm_right lower_arm_right upper_arm_left lower_arm_left head
// upper_right_leg lower_right_leg upper_left_leg lower_left_leg. The model faces -Z, so the BACK is +Z. Standing, the player is 32 px tall
// (head top y = 32, shoulders y = 24, waist y = 12). The `accessories` Lua library (lualib/accessories.lua) has ready anchors and
// builds simple box models from a table, so a hat needs no model file.
#include "Equipment.h"
#include "Model.h"
#include <glm/gtc/matrix_transform.hpp>

namespace accessory {

struct Def {
    std::shared_ptr<AnimatedModel> model;
    std::string bone = "upper_body";
    glm::vec3 offset{0.0f};      // pixels
    glm::vec3 rotation{0.0f};    // degrees
    glm::vec3 scale{1.0f};
    std::string texture;
    float swing = 0.0f;          // cloth (capes): degrees it lifts away from its top when the wearer runs forward
};
inline std::map<std::string, Def>& registry() { static std::map<std::string, Def> r; return r; }

inline bool validSlotId(const std::string& id) {
    if (id.empty() || id.size() > 24) return false;
    for (unsigned char c : id) if (!(std::isalnum(c) || c == '_' || c == '-')) return false;
    return true;
}

inline glm::vec3 vec3Of(const sol::object& o, const glm::vec3& fallback) {
    if (o.is<double>()) { const float v = static_cast<float>(o.as<double>()); return glm::vec3(v); }
    if (!o.is<sol::table>()) return fallback;
    sol::table t = o.as<sol::table>();
    return glm::vec3(t.get_or(1, fallback.x), t.get_or(2, fallback.y), t.get_or(3, fallback.z));
}

// ---- other bodies a player may choose (engine.register_player_model) ----
// The choice travels with what they wear (slot "model"), so every game draws that player with ITS registration of that name.
// shift: pixels added to what hangs on a bone (the bone name AFTER aliases), for bodies shaped differently from the usual one
struct Body { std::shared_ptr<AnimatedModel> model; bool userSkins = true; std::map<std::string, glm::vec3> shift; };
inline std::map<std::string, Body>& bodies() { static std::map<std::string, Body> b; return b; }
inline const Body* bodyOf(const std::map<std::string, std::string>& worn) {
    auto w = worn.find("model");
    if (w == worn.end()) return nullptr;
    auto it = bodies().find(w->second);
    return it != bodies().end() && it->second.model && it->second.model->loaded ? &it->second : nullptr;
}
// false when this model was registered as not taking the players' skin pictures
inline bool takesSkin(const AnimatedModel* m) {
    for (const auto& kv : bodies()) if (kv.second.model.get() == m) return kv.second.userSkins;
    return true;
}
// A model whose bones have other names: which of them an accessory hangs on (engine.set_bone_aliases)
inline std::map<const AnimatedModel*, std::map<std::string, std::string>>& aliases() {
    static std::map<const AnimatedModel*, std::map<std::string, std::string>> a;
    return a;
}
inline std::string boneFor(AnimatedModel& body, const std::string& name) {
    if (body.getBone(name)) return name;
    const auto own = aliases().find(&body);
    if (own != aliases().end()) { const auto it = own->second.find(name); if (it != own->second.end()) return it->second; }
    static const std::map<std::string, const char*> usual = {       // the names simpler models use
        { "upper_body", "body" }, { "lower_body", "body" }, { "upper_arm_left", "arm_left" }, { "lower_arm_left", "arm_left" },
        { "upper_arm_right", "arm_right" }, { "lower_arm_right", "arm_right" }, { "root", "body" } };
    const auto u = usual.find(name);
    return u != usual.end() ? std::string(u->second) : name;
}

// ---- how cloth moves ----
// Worked out from where the wearer has been: it trails behind when they go forward (not backwards), flaps as they walk,
// streams up when they fall, swings out when they step sideways, and stirs a little when they stand still.
struct Motion {
    glm::vec3 last{0.0f};
    double time = -1.0;
    float lift = 0.0f, roll = 0.0f, stride = 0.0f;    // lift 0..1 of the swing, roll in degrees
};
struct Sway { float lift = 0.0f, roll = 0.0f; };       // degrees
inline Sway sway(Motion& m, const glm::mat4& world, float swing) {
    const double now = glfwGetTime();
    const glm::vec3 at(world[3]);
    const float dt = static_cast<float>(now - m.time);
    if (m.time < 0.0 || dt > 0.5f || glm::distance(at, m.last) > 4.0f) {        // (first seen, or teleported)
        m = Motion{};
        m.last = at;
        m.time = now;
    } else if (dt > 0.004f) {                                                   // (once a frame: reflections come back to this)
        const glm::vec3 v = (at - m.last) / dt;
        const float forward = glm::dot(v, -glm::normalize(glm::vec3(world[2])));
        const float right = glm::dot(v, glm::normalize(glm::vec3(world[0])));
        const float running = glm::clamp(forward / 5.6f, 0.0f, 1.0f);           // (5.6 blocks a second: running)
        const float falling = glm::clamp(-v.y / 12.0f, 0.0f, 1.0f);
        const float ease = 1.0f - std::exp(-dt * 6.0f);
        m.lift += (glm::clamp(running + falling, 0.0f, 1.4f) - m.lift) * ease;
        m.roll += (glm::clamp(right * 2.5f, -12.0f, 12.0f) - m.roll) * ease;
        m.stride += glm::length(glm::vec2(v.x, v.z)) * dt;
        m.last = at;
        m.time = now;
    }
    const float flap = std::sin(m.stride * 3.2f) * 6.0f * std::min(m.lift, 1.0f);
    const float breeze = (std::sin(static_cast<float>(now) * 1.7f) + 1.0f) * 0.9f;   // (never into the back)
    return { std::max(0.0f, swing * m.lift + flap) + breeze, m.roll };
}

// Draws what `worn` says, on `body` (the player model, already posed), placed by `world`.
// `wearer` is anything that stays the same for one player from frame to frame: with it, cloth moves (nullptr: it just hangs).
inline void drawAll(AnimatedModel& body, GLuint shader, const glm::mat4& world, const std::map<std::string, std::string>& worn, const void* wearer = nullptr) {
    if (worn.empty() || !body.loaded) return;
    static std::set<std::string> warned;
    static std::map<std::pair<const void*, std::string>, Motion> moving;
    for (const auto& [slot, name] : worn) {
        if (slot.compare(0, 4, "acc.") != 0) continue;
        auto it = registry().find(name);
        if (it == registry().end() || !it->second.model || !it->second.model->loaded) {
            if (warned.insert(name).second) std::cerr << "[Accessories] a player wears '" << name << "' but this game has no such accessory loaded (engine.register_accessory)" << std::endl;
            continue;
        }
        Def& d = it->second;
        glm::mat4 base = world;
        glm::mat4 bm;
        if (body.boneMatrix(boneFor(body, d.bone), world, bm)) base = bm;
        glm::vec3 at = d.offset;
        for (const auto& kv : bodies()) if (kv.second.model.get() == &body) {
            const auto s = kv.second.shift.find(boneFor(body, d.bone));
            if (s != kv.second.shift.end()) at += s->second;
        }
        glm::mat4 m = glm::translate(base, at * (1.0f / 16.0f));
        m = glm::rotate(m, glm::radians(d.rotation.y), glm::vec3(0, 1, 0));
        const Sway s = d.swing != 0.0f && wearer ? sway(moving[{ wearer, slot }], world, d.swing) : Sway{};
        m = glm::rotate(m, glm::radians(d.rotation.x - s.lift), glm::vec3(1, 0, 0));
        m = glm::rotate(m, glm::radians(d.rotation.z + s.roll), glm::vec3(0, 0, 1));
        m = glm::scale(m, d.scale);
        const GLuint tex = d.texture.empty() ? 0 : equip::texture(d.texture);
        const GLuint keep = d.model->texture;
        const GLuint keep0 = d.model->textures.empty() ? 0 : d.model->textures[0].id;
        if (tex) { d.model->texture = tex; if (!d.model->textures.empty()) d.model->textures[0].id = tex; }
        // A bone's matrix carries the body's mirroring, and draw() mirrors again: turn the front faces back, or the
        // accessory is drawn inside out (its far side shows and the picture facing you is missing)
        const rhi::CullState cull = rhi::saveCull();
        const bool flipped = glm::determinant(glm::mat3(m)) * glm::determinant(glm::mat3(world)) < 0.0f;
        if (flipped) rhi::setFrontFaceClockwise(!cull.clockwiseFront);
        d.model->draw(shader, m);
        if (flipped) rhi::setFrontFaceClockwise(cull.clockwiseFront);
        d.model->texture = keep;
        if (!d.model->textures.empty()) d.model->textures[0].id = keep0;
    }
}

inline void install(sol::table engine) {
    registry().clear();
    bodies().clear();
    aliases().clear();
    // engine.register_player_model{ name, model, user_skins = true }   a body players may choose
    engine["register_player_model"] = [](sol::table t) {
        const std::string name = t.get_or("name", std::string());
        sol::object mo = t["model"];
        if (!equip::validTexture(name) || !mo.is<std::shared_ptr<AnimatedModel>>() || !mo.as<std::shared_ptr<AnimatedModel>>()) {
            std::cerr << "[Accessories] register_player_model needs a name and a model from engine.load_model" << std::endl;
            return false;
        }
        Body b;
        b.model = mo.as<std::shared_ptr<AnimatedModel>>();
        b.userSkins = t.get_or("user_skins", true);
        const sol::object shift = t["shift"];
        if (shift.is<sol::table>())
            for (const auto& kv : shift.as<sol::table>())
                if (kv.first.is<std::string>()) b.shift[kv.first.as<std::string>()] = vec3Of(kv.second, glm::vec3(0.0f));
        bodies()[name] = b;
        return true;
    };
    // engine.set_player_model(name or nil): which body this player is seen with (told to everyone)
    engine["set_player_model"] = [](sol::optional<std::string> name) {
        equip::Worn& w = equip::local();
        const std::string n = name.value_or(std::string());
        if (n.empty()) { if (w.slots.erase("model")) ++w.version; return true; }
        if (!equip::validTexture(n)) return false;
        auto it = w.slots.find("model");
        if (it != w.slots.end() && it->second == n) return true;
        if (it == w.slots.end() && w.slots.size() >= 16) return false;
        w.slots["model"] = n;
        ++w.version;
        return true;
    };
    engine["set_bone_aliases"] = [](sol::object model, sol::table names) {
        if (!model.is<std::shared_ptr<AnimatedModel>>()) return false;
        auto& into = aliases()[model.as<std::shared_ptr<AnimatedModel>>().get()];
        into.clear();
        for (const auto& kv : names) if (kv.first.is<std::string>() && kv.second.is<std::string>()) into[kv.first.as<std::string>()] = kv.second.as<std::string>();
        return true;
    };
    // a session that starts over wears nothing: Equipment::install already cleared the slots
    engine["register_accessory"] = [](sol::table t) {
        Def d;
        const std::string name = t.get_or("name", std::string());
        if (name.empty() || !equip::validTexture(name)) {
            std::cerr << "[Accessories] register_accessory needs a name of letters, digits and _ . / : - (got '" << name << "')" << std::endl;
            return false;
        }
        sol::object mo = t["model"];
        if (!mo.is<std::shared_ptr<AnimatedModel>>() || !mo.as<std::shared_ptr<AnimatedModel>>()) {
            std::cerr << "[Accessories] " << name << ": model must be what engine.load_model returned" << std::endl;
            return false;
        }
        d.model = mo.as<std::shared_ptr<AnimatedModel>>();
        d.bone = t.get_or("bone", std::string("upper_body"));
        d.offset = vec3Of(t["offset"], d.offset);
        d.rotation = vec3Of(t["rotation"], d.rotation);
        d.scale = vec3Of(t["scale"], d.scale);
        d.texture = t.get_or("texture", std::string());
        d.swing = glm::clamp(t.get_or("swing", 0.0f), -90.0f, 90.0f);
        if (!d.texture.empty() && !equip::validTexture(d.texture)) d.texture.clear();
        registry()[name] = d;
        return true;
    };
    engine["set_accessory"] = [](const std::string& slot, sol::optional<std::string> name) {
        if (!validSlotId(slot)) return false;
        equip::Worn& w = equip::local();
        const std::string key = "acc." + slot;
        const std::string n = name.value_or(std::string());
        if (n.empty()) { if (w.slots.erase(key)) ++w.version; return true; }
        if (!equip::validTexture(n)) return false;
        auto it = w.slots.find(key);
        if (it != w.slots.end() && it->second == n) return true;
        if (it == w.slots.end() && w.slots.size() >= 16) return false;     // (the network carries 16 worn things at most)
        w.slots[key] = n;
        ++w.version;
        return true;
    };
    engine["get_accessory"] = [](const std::string& slot, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        auto it = equip::local().slots.find("acc." + slot);
        if (it == equip::local().slots.end()) return sol::make_object(lv, sol::lua_nil);
        return sol::make_object(lv, it->second);
    };
    engine["list_accessories"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        int i = 1;
        for (const auto& kv : registry()) out[i++] = kv.first;
        return out;
    };
}

} // namespace accessory
