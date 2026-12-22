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

// Draws what `worn` says, on `body` (the player model, already posed), placed by `world`.
inline void drawAll(AnimatedModel& body, GLuint shader, const glm::mat4& world, const std::map<std::string, std::string>& worn) {
    if (worn.empty() || !body.loaded) return;
    static std::set<std::string> warned;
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
        if (body.boneMatrix(d.bone, world, bm)) base = bm;
        glm::mat4 m = glm::translate(base, d.offset * (1.0f / 16.0f));
        m = glm::rotate(m, glm::radians(d.rotation.y), glm::vec3(0, 1, 0));
        m = glm::rotate(m, glm::radians(d.rotation.x), glm::vec3(1, 0, 0));
        m = glm::rotate(m, glm::radians(d.rotation.z), glm::vec3(0, 0, 1));
        m = glm::scale(m, d.scale);
        const GLuint tex = d.texture.empty() ? 0 : equip::texture(d.texture);
        const GLuint keep = d.model->texture;
        const GLuint keep0 = d.model->textures.empty() ? 0 : d.model->textures[0].id;
        if (tex) { d.model->texture = tex; if (!d.model->textures.empty()) d.model->textures[0].id = tex; }
        d.model->draw(shader, m);
        d.model->texture = keep;
        if (!d.model->textures.empty()) d.model->textures[0].id = keep0;
    }
}

inline void install(sol::table engine) {
    registry().clear();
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
