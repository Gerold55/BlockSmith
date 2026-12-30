// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// Equipment: what a player WEARS, drawn on their model - armour above all, like Minecraft's.
//
// Armour is drawn with its own two models (made for a player model by tools/gen_armor_models.py, in Minecraft's armour layout):
//   outer   1 pixel bigger than the body: helmet, chestplate, boots   (Minecraft's "layer 1" pictures)
//   inner   half a pixel bigger:          leggings                    (Minecraft's "layer 2" pictures)
// They have the same bones as the player model, so they take the player's pose every frame and follow every animation. Their
// pictures are Minecraft's armour pictures (64 x 32), so any Minecraft armour set works unchanged.
//
//   engine.set_armor_models(engine.load_model("models/armor_outer.json"), engine.load_model("models/armor_inner.json"))
//   engine.set_worn("head", "iron_layer_1.png")    this player wears that picture on the head ("" or nil takes it off)
//   engine.get_worn("head")                        -> the picture, or nil
//   engine.set_armor_bones("head", { "head" })     which bones of the model a slot covers (defaults for the Craft & Ruin player)
//
// Without armour models, a worn piece is drawn as a shell: the player model's own parts a little bigger (engine.set_armor_inflate),
// with a picture in the SKIN's layout.
//
// Slots: head, chest, legs, feet, glove_left, glove_right (gloves cover the forearms and hands). Worn pieces are sent to the server and from there to everyone, so other players see them (and
// they see yours): the picture is found by name in each game, like any texture of the server's mods.

#include "../source/rhi/Rhi.h"
#include <iostream>
#include <glad/glad.h>
#include <glm/glm.hpp>
#include <sol/sol.hpp>
#include <functional>
#include <map>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>
#include "Model.h"

namespace equip {

struct Worn {
    std::map<std::string, std::string> slots;   // "head" -> "armor_iron.png"
    uint32_t version = 0;                       // goes up when it changes (the game tells the server)
};
inline Worn& local() { static Worn w; return w; }

inline bool validSlot(const std::string& s) {
    if (s.compare(0, 4, "acc.") == 0) {                                   // an accessory slot (Accessories.h): acc.<letters, digits, _ or ->
        if (s.size() < 5 || s.size() > 28) return false;
        for (size_t i = 4; i < s.size(); ++i) { const unsigned char c = s[i]; if (!(std::isalnum(c) || c == '_' || c == '-')) return false; }
        return true;
    }
    if (s == "model") return true;                                        // the body a player chose (Accessories.h)
    return s == "hand" || s == "head" || s == "chest" || s == "legs" || s == "feet" || s == "glove_left" || s == "glove_right" || s == "offhand";
}
inline bool validTexture(const std::string& t) {
    if (t.empty() || t.size() > 240 || t.find("..") != std::string::npos) return false;
    for (unsigned char c : t) if (!(std::isalnum(c) || c == '_' || c == '.' || c == '/' || c == ':' || c == '-' || c == '#' || c == '+' || c == '&' || c == '!' || c == '~')) return false;
    return true;
}

struct SlotLook { std::set<std::string> bones; float inflate; };
inline std::map<std::string, SlotLook>& looks() {
    static std::map<std::string, SlotLook> m = {
        { "head",  { { "head" }, 0.0625f } },
        { "chest", { { "lower_body", "upper_body", "upper_arm_right", "lower_arm_right", "upper_arm_left", "lower_arm_left" }, 0.0625f } },
        { "legs",  { { "lower_body", "upper_right_leg", "lower_right_leg", "upper_left_leg", "lower_left_leg" }, 0.03125f } },
        { "feet",  { { "lower_right_leg", "lower_left_leg" }, 0.0625f } },
        { "glove_left",  { { "lower_arm_left" }, 0.0625f } },       // the forearm and hand
        { "glove_right", { { "lower_arm_right" }, 0.0625f } },
    };
    return m;
}

// The armour models of this session (engine.set_armor_models). Shared pointers, so nothing of Lua is kept across a reload.
struct ArmorModels { std::shared_ptr<AnimatedModel> outer, inner; };
inline ArmorModels& armorModels() { static ArmorModels m; return m; }

// The armour takes the player's pose: every bone the two share gets the same rotation, offset and scale
// `names`: what `from` calls the bones (armour's "arm_right" may be a mob's "arm0"); a named bone's rest turn comes too
inline void copyPose(AnimatedModel& from, AnimatedModel& to, const std::map<std::string, std::string>* names = nullptr) {
    for (auto& [name, bone] : to.boneMap) {
        auto src = from.getBone(name);
        bone->restRotation = glm::quat(1.0f, 0.0f, 0.0f, 0.0f);
        if (!src && names) {
            const auto other = names->find(name);
            if (other != names->end()) src = from.getBone(other->second);
        }
        if (src && names) bone->restRotation = src->restRotation;
        if (src) { bone->rotation = src->rotation; bone->position = src->position; bone->animScale = src->animScale; }
        else { bone->rotation = glm::vec3(0.0f); bone->position = glm::vec3(0.0f); bone->animScale = glm::vec3(1.0f); }
    }
    to.scale = from.scale;
}

// Made by the game (main.cpp): a texture from a name, 0 when it can't be found
inline std::function<GLuint(const std::string&)>& loader() { static std::function<GLuint(const std::string&)> f; return f; }
// name -> GL texture (0: not found). Emptied for each new session (install): a picture is loaded again, never trusted from an older one
inline std::unordered_map<std::string, GLuint>& textureCache() { static std::unordered_map<std::string, GLuint> c; return c; }
inline void forgetTextures() {
    for (auto& kv : textureCache()) if (kv.second != 0 && rhi::isNativeTexture(kv.second)) rhi::deleteNativeTexture(kv.second);
    textureCache().clear();
}
inline GLuint texture(const std::string& name) {
    auto& cache = textureCache();
    auto it = cache.find(name);
    if (it != cache.end() && (it->second == 0 || rhi::isNativeTexture(it->second))) return it->second;
    GLuint id = loader() ? loader()(name) : 0;
    if (id == 0) std::cerr << "[Equipment] worn picture '" << name << "' was not found: it is found by name like any texture of your mods "
                           << "(put it in a mod's textures folder)" << std::endl;
    cache[name] = id;
    return id;
}

// Draws what `worn` says on `model` (already posed and placed by `world`): legs and feet first, then chest, gloves, head.
// Layers that lie very close together flicker against each other ("z-fighting"), so two things keep them apart: the armour models
// give the arms and the left side a hair more room (gen_armor_models.py), and the leggings' hip layer is not drawn at all when a
// chestplate is worn, because the chestplate covers it completely (in Minecraft too).
inline void drawWorn(AnimatedModel& model, GLuint shader, const glm::mat4& world, const std::map<std::string, std::string>& worn,
                     const std::map<std::string, std::string>* names = nullptr) {
    if (worn.empty() || !model.loaded) return;
    static const char* order[] = { "legs", "feet", "chest", "glove_left", "glove_right", "head" };
    ArmorModels& am = armorModels();
    for (AnimatedModel* m : { am.outer.get(), am.inner.get() }) if (m && m->loaded) copyPose(model, *m, names);
    const bool chestWorn = worn.count("chest") != 0 && texture(worn.at("chest")) != 0;
    for (const char* slot : order) {
        auto w = worn.find(slot);
        if (w == worn.end()) continue;
        const GLuint tex = texture(w->second);
        if (tex == 0) continue;
        const SlotLook& look = looks()[slot];
        const bool legs = std::string(slot) == "legs";
        std::set<std::string> bones = look.bones;
        if (legs && chestWorn) bones.erase("lower_body");                       // hidden under the chestplate anyway
        AnimatedModel* armour = (legs ? am.inner : am.outer).get();
        if (armour && armour->loaded) armour->drawBones(shader, world, bones, tex, 0.0f);
        else {                                                                  // no armour models: a shell of the body
            static bool warned = false;
            if (!warned) { warned = true; std::cerr << "[Equipment] no armour models are set (engine.set_armor_models): drawing a shell of the body, "
                                                   << "which expects pictures in the SKIN's layout, not Minecraft's armour layout" << std::endl; }
            model.drawBones(shader, world, bones, tex, look.inflate);
        }
    }
}

// The chestplate's sleeve on your own arm in first person: `bone` is the arm bone the hand is drawn from, `m` where it is drawn
inline void drawSleeve(AnimatedModel* body, GLuint shader, const std::string& bone, const glm::mat4& m) {
    ArmorModels& am = armorModels();
    // the chestplate's sleeve, then the glove of the same arm
    const char* slots[2] = { "chest", bone.find("left") != std::string::npos ? "glove_left" : "glove_right" };
    for (const char* slot : slots) {
        auto it = local().slots.find(slot);
        if (it == local().slots.end()) continue;
        const GLuint tex = texture(it->second);
        if (tex == 0) continue;
        // In first person the arm points at the camera, so a shell a full pixel thick looks huge: here the armour model's arm is drawn
        // half a pixel tighter (a negative inflate), which keeps your own hand visible inside the glove
        if (am.outer && am.outer->loaded) { am.outer->resetPose(); am.outer->drawBone(shader, bone, m, tex, -0.5f / 16.0f); }
        else if (body) body->drawBone(shader, bone, m, tex, looks()[slot].inflate);
    }
}

inline void install(sol::table engine) {
    // A new session (the game reloads its Lua state when it joins a server): nothing is worn until the new session says so
    if (!local().slots.empty()) { local().slots.clear(); ++local().version; }
    armorModels() = ArmorModels{};
    forgetTextures();
    engine["set_armor_models"] = [](sol::object outer, sol::optional<sol::object> inner) {
        ArmorModels& am = armorModels();
        am.outer = outer.is<std::shared_ptr<AnimatedModel>>() ? outer.as<std::shared_ptr<AnimatedModel>>() : nullptr;
        am.inner = (inner && inner->is<std::shared_ptr<AnimatedModel>>()) ? inner->as<std::shared_ptr<AnimatedModel>>() : am.outer;
        if (!am.outer) std::cerr << "[Equipment] engine.set_armor_models: the first argument is not a model (engine.load_model failed?)" << std::endl;
        return am.outer != nullptr;
    };
    // engine.get_armor_status() -> { models = true/false, worn = { head = "..." }, version = n }: for finding out why nothing shows
    engine["get_armor_status"] = [](sol::this_state ts) {
        sol::state_view lv(ts);
        sol::table t = lv.create_table(), worn = lv.create_table();
        for (const auto& kv : local().slots) worn[kv.first] = kv.second;
        t["worn"] = worn;
        t["models"] = armorModels().outer != nullptr && armorModels().outer->loaded;
        t["version"] = local().version;
        return t;
    };
    engine["set_worn"] = [](const std::string& slot, sol::optional<std::string> texture) {
        if (!validSlot(slot)) return false;
        Worn& w = local();
        const std::string t = texture.value_or(std::string());
        if (t.empty()) { if (w.slots.erase(slot)) ++w.version; return true; }
        if (!validTexture(t)) return false;
        auto it = w.slots.find(slot);
        if (it != w.slots.end() && it->second == t) return true;
        w.slots[slot] = t;
        ++w.version;
        return true;
    };
    engine["get_worn"] = [](const std::string& slot, sol::this_state ts) -> sol::object {
        sol::state_view lv(ts);
        auto it = local().slots.find(slot);
        if (it == local().slots.end()) return sol::make_object(lv, sol::lua_nil);
        return sol::make_object(lv, it->second);
    };
    engine["set_armor_bones"] = [](const std::string& slot, sol::table names) {
        if (!validSlot(slot)) return false;
        std::set<std::string> s;
        for (const auto& kv : names) if (kv.second.is<std::string>()) s.insert(kv.second.as<std::string>());
        looks()[slot].bones = s;
        return true;
    };
    engine["set_armor_inflate"] = [](const std::string& slot, float v) {
        if (!validSlot(slot) || !(v >= 0.0f && v <= 0.5f)) return false;
        looks()[slot].inflate = v;
        return true;
    };
}

} // namespace equip
