// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#include "SignShape.h"
#include "BlockDefs.h"
#include "BlockRules.h"
#include "Multiblock.h"
#include "Block.h"
#include "LuaValueCodec.h"
#include "LuaJson.h"
#include "Types.h"
#include "SelectionBox.h"
#include "RandomRotation.h"
#include "TextureAnim.h"
#include <glm/glm.hpp>
#include <algorithm>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <map>
#include <set>
#include <stdexcept>

namespace {
unsigned g_NextBlockId = 1;   // 0 is air; ids go up to kMaxBlockId (65535)
}

static std::vector<BlockDefRecord>& defLog() { static std::vector<BlockDefRecord> v; return v; }
const std::vector<BlockDefRecord>& blockDefLog() { return defLog(); }

void resetBlockDefinitions() {
    g_NextBlockId = 1;
    defLog().clear();
    BlockRegistry::getInstance().reset();
    multiblock::Registry::get().reset();
}

void applyDigProperties(BlockProperty& block, const sol::table& props) {
    sol::optional<float> hardness = props["hardness"];
    if (hardness) block.hardness = *hardness < 0.0f ? -1.0f : *hardness;
    sol::optional<std::string> tool = props["tool"];
    if (tool) block.tool = *tool;
    sol::optional<bool> needsTool = props["needs_tool"];
    if (needsTool) block.needsTool = *needsTool;
    sol::optional<std::string> drops = props["drops"];
    if (drops) { block.drops = *drops; block.dropsSet = true; }
    sol::optional<std::string> pick = props["pick"];
    if (pick) block.pick = *pick;
    sol::optional<std::string> toolType = props["tool_type"];
    if (toolType) block.toolType = *toolType;
    sol::optional<float> toolSpeed = props["tool_speed"];
    if (toolSpeed) block.toolSpeed = *toolSpeed > 0.0f ? *toolSpeed : 1.0f;
}

namespace {
// { r, g, b } as 0..1 (numbers above 1 are taken as 0..255), or "#rrggbb"
bool readColor(const sol::object& o, float out[3]) {
    if (o.is<std::string>()) {
        std::string hex = o.as<std::string>();
        if (!hex.empty() && hex[0] == '#') hex = hex.substr(1);
        if (hex.size() != 6) return false;
        const unsigned long v = std::strtoul(hex.c_str(), nullptr, 16);
        out[0] = ((v >> 16) & 255) / 255.0f; out[1] = ((v >> 8) & 255) / 255.0f; out[2] = (v & 255) / 255.0f;
        return true;
    }
    if (!o.is<sol::table>()) return false;
    sol::table t = o.as<sol::table>();
    float c[3];
    for (int i = 0; i < 3; ++i) {
        sol::optional<float> v = t[i + 1];
        if (!v) return false;
        c[i] = *v;
    }
    const bool bytes = c[0] > 1.0f || c[1] > 1.0f || c[2] > 1.0f;
    for (int i = 0; i < 3; ++i) out[i] = std::max(0.0f, std::min(1.0f, bytes ? c[i] / 255.0f : c[i]));
    return true;
}
}

void applyLightProperties(BlockProperty& block, const sol::table& props) {
    sol::object lightObj = props["light"];
    sol::object colorObj = props["light_color"];
    if (lightObj.is<sol::table>() || lightObj.is<double>()) {
        block.lightSet = true;
        if (lightObj.is<sol::table>()) {
            sol::table t = lightObj.as<sol::table>();
            for (int i = 0; i < 3; ++i) {
                block.lightEmit[i] = static_cast<uint8_t>(std::max(0, std::min(15, t.get_or(i + 1, 0))));
            }
        } else if (lightObj.is<double>()) {
            const int level = std::max(0, std::min(15, static_cast<int>(std::lround(lightObj.as<double>()))));
            float c[3] = {1.0f, 1.0f, 1.0f};
            readColor(colorObj, c);
            const float top = std::max(c[0], std::max(c[1], c[2]));
            for (int i = 0; i < 3; ++i) {
                block.lightEmit[i] = static_cast<uint8_t>(top > 0.0f ? std::lround(level * c[i] / top) : 0);
            }
        }
    }
    sol::optional<int> absorb = props["light_absorb"];
    if (absorb) block.lightAbsorb = std::max(0, std::min(15, *absorb));
    float f[3];
    block.filterSunlight = props["filter_sunlight"].get_or(block.filterSunlight);
    sol::object filterObj = props["light_filter"];
    if (readColor(filterObj, f)) {
        for (int i = 0; i < 3; ++i) block.lightFilter[i] = f[i];
        block.tintView = true;              // stained glass tints the view too, unless told not to
    }
    sol::optional<bool> tintView = props["tint_view"];
    if (tintView) block.tintView = *tintView;
}

void applyTankProperties(BlockProperty& block, const sol::table& props) {
    sol::optional<sol::table> tank = props["tank"];
    if (!tank) return;
    block.tankFluid = tank->get_or("fluid", std::string());
    if (sol::optional<sol::table> box = (*tank)["box"]) {
        float v[6];
        bool ok = true;
        for (int i = 0; i < 6; ++i) {
            sol::optional<float> n = (*box)[i + 1];
            if (!n || !std::isfinite(*n)) { ok = false; break; }
            v[i] = std::max(0.0f, std::min(16.0f, *n)) / 16.0f;
        }
        if (ok && v[0] < v[3] && v[1] < v[4] && v[2] < v[5]) for (int i = 0; i < 6; ++i) block.tankBox[i] = v[i];
    }
    sol::optional<float> inset = (*tank)["inset"];
    if (inset && std::isfinite(*inset)) block.tankInset = std::max(0.0f, std::min(7.0f, *inset)) / 16.0f;
    block.tankStream = tank->get_or("stream", false);
    sol::optional<float> floorPx = (*tank)["floor"];
    if (floorPx && std::isfinite(*floorPx)) block.tankFloor = std::max(0.0f, std::min(15.0f, *floorPx)) / 16.0f;
    block.tankShell = tank->get_or("shell", true);
    block.tankFluid2 = tank->get_or("fluid2", std::string());
}

void applySoundProperties(BlockProperty& block, const sol::table& props) {
    sol::optional<sol::table> sounds = props["sounds"];
    if (!sounds) return;
    auto read = [&sounds](const char* key, BlockProperty::SoundSpec& out) {
        sol::object o = (*sounds)[key];
        if (o.is<std::string>()) { out = BlockProperty::SoundSpec{o.as<std::string>(), 1.0f, 1.0f}; return; }
        if (o.is<sol::table>()) {
            sol::table t = o.as<sol::table>();
            out.name = t.get_or("name", std::string());
            out.gain = t.get_or("gain", 1.0f);
            out.pitch = t.get_or("pitch", 1.0f);
        }
    };
    read("footstep", block.soundFootstep);
    block.soundStepOver = sounds->get_or("over", false);   // a covering: heard along with what is under it
    read("dig", block.soundDig);
    read("dug", block.soundDug);
    read("place", block.soundPlace);
}

// What a block is judged by when the game never said: the table of rules in BlockRules.h (a game edits it with
// engine.add_block_rule and the rest). The engine's starting rules give the answers these name checks always gave.
float blockHardness(const BlockProperty& b) {
    if (b.hardness >= 0.0f || b.hardness == -1.0f) return b.hardness;
    const blockrules::Query q{ b.name, b.pattern, b.isCutout };
    return blockrules::hardness(q).value_or(1.0f);
}

std::string blockTool(const BlockProperty& b) {
    if (!b.tool.empty()) return b.tool;
    if (b.hardness != -2.0f) return "";   // the game set its own values
    const blockrules::Query q{ b.name, b.pattern, b.isCutout };
    return blockrules::tool(q).value_or("");
}

bool blockNeedsTool(const BlockProperty& b) {
    if (b.needsTool || b.hardness != -2.0f) return b.needsTool;
    const blockrules::Query q{ b.name, b.pattern, b.isCutout };
    if (auto n = blockrules::needsTool(q)) return *n;
    return blockTool(b) == "pickaxe";   // when no rule says: what needs a pickaxe needs a pickaxe
}

// Moved here unchanged from main.cpp (registerBlockFromLua), except that textures are
// loaded through the function passed in.
void registerBlockDefinition(const std::string& name, float r, float g, float b,
                             sol::object texObj, sol::object overlayObj,
                             sol::optional<sol::table> propsTable, const TextureLoader& loadPicture) {
    // animation = { frame_time = 0.15 } (or just 0.15): the block's pictures are vertical strips of
    // square frames (the top one first), each shown that long. main.cpp's loader reads the mark.
    {   // as data, for games that take the server's definitions (blockDefLog)
        lua_State* L = texObj.lua_state();
        if (!L && propsTable) L = propsTable->lua_state();
        if (L) {
            sol::state_view sv(L);
            BlockDefRecord rec;
            rec.name = name;
            rec.modPath = sv["g_CurrentModPath"].get_or(std::string());
            luacodec::encode(sol::make_object(sv, r), rec.payload);
            luacodec::encode(sol::make_object(sv, g), rec.payload);
            luacodec::encode(sol::make_object(sv, b), rec.payload);
            luacodec::encode(texObj, rec.payload);
            luacodec::encode(overlayObj, rec.payload);
            if (propsTable) luacodec::encode(sol::object(*propsTable), rec.payload); else rec.payload.push_back('N');
            if (rec.payload.size() <= luacodec::kMaxBytes) defLog().push_back(std::move(rec));
        }
    }

    std::string modelPath, itemModelPath;
    std::vector<std::string> modelByMeta;
    std::vector<std::string> connectsTo;
    std::string joinsLabel, connectModel, connectModels_[6], centerModels_[16], connectStepModel;
    bool connectSteps = false, updateDiagonals = false, connectHideBetween = false;
    if (propsTable.has_value()) {
        sol::table props = propsTable.value();
        {   // item_model: the same forms as model
            sol::object io = props["item_model"];
            if (io.is<std::string>()) itemModelPath = io.as<std::string>();
            else if (io.is<sol::table>()) itemModelPath = "inline:" + luajson::toJson(io).dump();
        }
        // model = "file.json" | "registered_name" | { ...the model written out in the code... }
        sol::object mo = props["model"];
        if (mo.is<std::string>()) {
            modelPath = mo.as<std::string>();
        } else if (mo.is<sol::table>()) {
            modelPath = "inline:" + luajson::toJson(mo).dump();
        }
        // model_by_meta = { [0] = "wire_0", [1] = "wire_1", ... }: a different model for each meta value, so ONE block can
        // look different as its meta changes (a wire's power, a repeater's delay). Values: the same forms as `model`.
        sol::object mm = props["model_by_meta"];
        if (mm.is<sol::table>()) {
            for (const auto& kv : mm.as<sol::table>()) {
                if (!kv.first.is<double>()) continue;
                const int m = static_cast<int>(kv.first.as<double>());
                if (m < 0 || m > 255) continue;
                if (static_cast<size_t>(m) >= modelByMeta.size()) modelByMeta.resize(m + 1);
                if (kv.second.is<std::string>()) modelByMeta[m] = kv.second.as<std::string>();
                else if (kv.second.is<sol::table>()) modelByMeta[m] = "inline:" + luajson::toJson(kv.second).dump();
            }
        }
        // connects_to / joins / connect_model(s): a model that grows an arm towards each neighbour it joins (see docs/guides/models_by_neighbours.md)
        sol::object ct = props["connects_to"];
        if (ct.is<sol::table>()) for (const auto& kv : ct.as<sol::table>()) if (kv.second.is<std::string>()) connectsTo.push_back(kv.second.as<std::string>());
        if (ct.is<std::string>()) connectsTo.push_back(ct.as<std::string>());
        joinsLabel = props.get_or("joins", std::string());
        auto modelForm = [](const sol::object& o) -> std::string {
            if (o.is<std::string>()) return o.as<std::string>();
            if (o.is<sol::table>()) return "inline:" + luajson::toJson(o).dump();
            return "";
        };
        connectModel = modelForm(props["connect_model"]);
        connectSteps = props.get_or("connect_steps", false);
        updateDiagonals = props.get_or("update_diagonals", false);
        connectHideBetween = props.get_or("connect_hide_between", false);
        connectStepModel = modelForm(props["connect_step_model"]);
        sol::object cms = props["connect_models"];
        if (cms.is<sol::table>()) {
            static const char* kSide[6] = { "north", "east", "south", "west", "up", "down" };
            sol::table t = cms.as<sol::table>();
            for (int i = 0; i < 6; ++i) connectModels_[i] = modelForm(t[kSide[i]]);
        }
        // connect_center_models = { [0] = "post_alone", [1] = "post_n", ... [15] = ... }: the CENTRE changes with the joined sides
        // (bit 1 = north, 2 = east, 4 = south, 8 = west), so a pane can leave out the post faces that an arm covers, like Minecraft
        sol::object ccm = props["connect_center_models"];
        if (ccm.is<sol::table>()) {
            for (const auto& kv : ccm.as<sol::table>()) {
                if (!kv.first.is<double>()) continue;
                const int m = static_cast<int>(kv.first.as<double>());
                if (m >= 0 && m < 16) centerModels_[m] = modelForm(kv.second);
            }
        }
        if (connectsTo.empty() && (!connectModel.empty() || cms.is<sol::table>()))
            std::cerr << "[Block] " << name << ": connect_model needs connects_to (what the block joins), e.g. connects_to = { \"solid\", \"" << name << "\" }" << std::endl;
    }

    float animFrameTime = 0.0f;
    if (propsTable) {
        sol::object a = (*propsTable)["animation"];
        if (a.is<double>()) animFrameTime = static_cast<float>(a.as<double>());
        else if (a.is<sol::table>()) {
            sol::table at = a.as<sol::table>();
            // frame_time = seconds a frame shows; or length = seconds the whole strip takes (the engine divides by the frames)
            if (at["frame_time"].valid()) animFrameTime = at.get_or("frame_time", 0.1f);
            else if (at["length"].valid()) animFrameTime = -std::clamp(at.get_or("length", 1.0f), 0.05f, 600.0f);
            else animFrameTime = 0.1f;
        }
        else if (a.is<bool>() && a.as<bool>()) animFrameTime = 0.1f;
        if (animFrameTime > 0.0f) animFrameTime = std::clamp(animFrameTime, 0.02f, 600.0f);   // (negative: a `length`, kept as it is)
    }
    // animation = { frame_time = 0.1, frames = { 0, 1, { 2, 0.4 }, 1 } }: the order the frames play in; an entry is a frame number
    // (0 = the top one) or { number, seconds } to show it longer (it is repeated to fill that time). Without `frames`, in strip order.
    std::string animOrder;
    if (propsTable && animFrameTime != 0.0f) {
        sol::object a = (*propsTable)["animation"];
        if (a.is<sol::table>() && a.as<sol::table>()["frames"].is<sol::table>()) {
            sol::table list = a.as<sol::table>()["frames"];
            const float base = animFrameTime > 0.0f ? animFrameTime : 0.1f;
            int steps = 0;
            for (size_t i = 1; i <= list.size() && steps < 64; ++i) {
                sol::object e = list[i];
                int index = -1;
                int repeat = 1;
                if (e.is<double>()) index = static_cast<int>(e.as<double>());
                else if (e.is<sol::table>()) {
                    sol::table et = e.as<sol::table>();
                    index = static_cast<int>(et.get_or(1, -1.0));
                    const double seconds = et.get_or(2, static_cast<double>(base));
                    repeat = std::clamp(static_cast<int>(std::lround(seconds / base)), 1, 64);
                }
                if (index < 0 || index > 4095) continue;
                for (int r = 0; r < repeat && steps < 64; ++r, ++steps) {
                    if (!animOrder.empty()) animOrder += ",";
                    animOrder += std::to_string(index);
                }
            }
        }
    }
    // animation = { interpolate = true }: fade from one frame into the next (Minecraft's "interpolate")
    bool animBlend = false;
    if (propsTable && animFrameTime != 0.0f) {
        sol::object a = (*propsTable)["animation"];
        if (a.is<sol::table>()) animBlend = a.as<sol::table>().get_or("interpolate", false);
    }
    const auto loadTextureToLayer = [&](const std::string& file) {
        if (animFrameTime == 0.0f || file.empty()) return loadPicture(file);
        std::string marked = file + "\x1f" "anim=" + std::to_string(animFrameTime);
        if (!animOrder.empty()) marked += "\x1f" "order=" + animOrder;
        if (animBlend) marked += "\x1f" "blend";
        return loadPicture(marked);
    };
    if (r > 1.0f || g > 1.0f || b > 1.0f) {
        r = glm::clamp(r / 255.0f, 0.0f, 1.0f);
        g = glm::clamp(g / 255.0f, 0.0f, 1.0f);
        b = glm::clamp(b / 255.0f, 0.0f, 1.0f);
    }

    // Registering a name twice keeps its first id (a second id would leave blocks in the
    // world, and anything that looked the id up earlier, pointing at the wrong block).
    // Ids are 16 bits: past kMaxBlockId (65535) blocks there is no id left to give
    const BlockId existing = BlockRegistry::getInstance().getBlockId(name);
    if (existing != 0 && name != "air") {   // (air is the engine's own block 0: a game setting it up is normal)
        std::cerr << "[Block] '" << name << "' is registered more than once - keeping id "
                  << static_cast<int>(existing) << " and updating its settings" << std::endl;
    } else if (name != "air" && g_NextBlockId > kMaxBlockId) {
        std::cerr << "[Block] Too many blocks (65535 max) - '" << name << "' was not registered" << std::endl;
        return;
    }
    if (propsTable.has_value()) {   // engine.registered_blocks[name] = the definition (its on_place, on_rightclick... callbacks live there)
        sol::state_view sv(propsTable->lua_state());
        sol::table eng = sv["engine"];
        if (eng.valid()) {
            sol::object reg = eng["registered_blocks"];
            if (!reg.is<sol::table>()) { eng["registered_blocks"] = sv.create_table(); reg = eng["registered_blocks"]; }
            reg.as<sol::table>()[name] = *propsTable;
        }
    }
    BlockProperty block;
    block.id = (existing != 0 || name == "air") ? existing : static_cast<BlockId>(g_NextBlockId++);
    block.name = name;
    block.defaultTint = glm::vec3(r, g, b);
    if (modelPath.empty()) for (const auto& m : modelByMeta) if (!m.empty()) { modelPath = m; break; }   // (the block is a model block either way)
    block.modelPath = modelPath;
    block.modelByMeta = modelByMeta;
    block.connectsTo = connectsTo; block.joins = joinsLabel; block.connectModel = connectModel;
    block.connectHideBetween = connectHideBetween;
    block.updateDiagonals = updateDiagonals; block.connectSteps = connectSteps; block.connectStepModel = connectStepModel;
    for (int i = 0; i < 6; ++i) block.connectModels[i] = connectModels_[i];
    for (int i = 0; i < 16; ++i) block.centerModels[i] = centerModels_[i];
    block.itemModelPath = itemModelPath;
    if (propsTable.has_value()) block.modelTexture = propsTable.value().get_or("model_texture", std::string());

    bool shouldTint = blockrules::tinted(blockrules::Query{ name, block.pattern, false });   // (a rule: BlockRules.h)

    if (propsTable.has_value()) {
        sol::table props = propsTable.value();
        const bool hasModel = !block.modelPath.empty();
        block.isTransparent = props.get_or("transparent", hasModel);
        block.isCutout      = props.get_or("cutout", false);
        block.blendModel    = props.get_or("blend", false);
        block.randomOffset  = props.get_or("random_offset", false);
        block.cullModel     = props.get_or("cull", false);
        block.isWalkable    = props.get_or("walkable", (name != "air" && name != "water" && name != "flowing_water" && name != "short_grass" && name != "flower_red"));
        block.isSelectable  = props.get_or("selectable", (name != "water" && name != "flowing_water" && name != "air" && name != "short_grass" && name != "flower_red"));
        {
            const std::string pat = props.get_or("pattern", std::string(hasModel ? "custom_model" : "cube"));
            block.holdsText = props.get_or("text", sign::isSign(pat));
            block.pattern = pat;
        }
        block.hasGravity    = props.get_or("gravity", false);
        block.hazard        = props.get_or("hazard", false);
        block.slipperiness  = std::clamp(props.get_or("slipperiness", 0.0f), 0.0f, 1.0f);
        block.bounce        = std::clamp(props.get_or("bounce", 0.0f), 0.0f, 1.0f);
        block.speedFactor   = std::clamp(props.get_or("speed_factor", 1.0f), 0.05f, 4.0f);
        block.jumpFactor    = std::clamp(props.get_or("jump_factor", 1.0f), 0.0f, 4.0f);
        block.wallSlide     = std::clamp(props.get_or("wall_slide", 0.0f), 0.0f, 20.0f);
        block.platform      = props.get_or("platform", false);
        block.waterlog      = props.get_or("waterlog", false);
        block.alwaysWet     = props.get_or("always_wet", false);
        block.current       = std::clamp(props.get_or("current", 0.0f), -20.0f, 20.0f);
        {   // weather = "pass" | "block" (or weather_pass = true): does precipitation fall through it?
            const sol::object w = props["weather"];
            if (w.is<std::string>()) block.weatherPass = w.as<std::string>() == "pass";
            else block.weatherPass = props.get_or("weather_pass", false);
        }
        applySelectionBox(block, props);
        // mirror = true (MirrorShape.h): a thin panel on the wall whose front reflects the room;
        // the block's picture is its frame (see-through pixels are the glass)
        {
            const sol::object m = props["mirror"];
            if ((m.is<bool>() && m.as<bool>()) || m.is<sol::table>()) block.pattern = "mirror";
            if (m.is<sol::table>()) {
                const sol::table t = m.as<sol::table>();
                float c[3];
                if (readColor(t["tint"], c)) block.mirrorTint = glm::vec3(c[0], c[1], c[2]);
                if (readColor(t["glass"], c)) block.mirrorGlass = glm::vec3(c[0], c[1], c[2]);
                const sol::optional<float> clarity = t["clarity"];
                if (clarity) block.mirrorClarity = std::max(0.0f, std::min(1.0f, *clarity));
            }
        }
        if (block.pattern == "mirror") {
            block.isTransparent = true;
            block.isWalkable = props.get_or("walkable", false);
        }
        {
            // rotation = "axis" (BlockShape.h): a log, lying along the face it's put against
            const std::string rot = props.get_or("rotation", std::string());
            block.rotation = rot == "axis" ? 3 : rot == "facing" ? 4 : rot == "facing_all" ? 5 : 0;
            block.creativeDig = props.get_or("creative_dig", true);
            block.joinsSidesOnly = props.get_or("joins_sides_only", false);
            if (sol::optional<sol::table> display = props["item_display"]) {
                const auto pose = [&](const char* key, BlockProperty::HandDisplay& out) {
                    sol::optional<sol::table> t = (*display)[key];
                    if (!t) return;
                    out.set = true;
                    out.s = t->get_or("scale", 1.0f);
                    const sol::optional<sol::table> move = (*t)["translation"], turn = (*t)["rotation"];
                    for (int i = 0; i < 3; ++i) {
                        if (move) out.t[i] = (*move)[i + 1].get_or(0.0f);
                        if (turn) out.r[i] = (*turn)[i + 1].get_or(0.0f);
                    }
                };
                pose("first_person", block.displayFirst);
                pose("third_person", block.displayThird);
                pose("third_person_raised", block.displayRaised);
            }
            if (sol::optional<sol::table> aim = props["hand_aim"]) {
                block.handAim = true;
                block.handTurn = aim->get_or("turn", 0.0f);
                block.handSize = aim->get_or("scale", 0.7f);
                if (sol::optional<sol::table> grip = (*aim)["grip"]) { block.handGripX = (*grip)[1].get_or(0.0f); block.handGripY = (*grip)[2].get_or(0.0f); }
            }
            block.selectionArms = props.get_or("selection_arms", false);
            block.waterloggable = props.get_or("waterloggable", true);
            block.stairsConnect = props.get_or("stairs_connect", true);
            if (block.pattern == "layers") {        // layers = { max = 8, soft = true } (BlockShape.h)
                int mx = 8;
                bool soft = true;
                const sol::object l = props["layers"];
                if (l.is<sol::table>()) {
                    const sol::table lt = l.as<sol::table>();
                    mx = lt.get_or("max", 8);
                    soft = lt.get_or("soft", true);
                }
                block.maxLayers = static_cast<uint8_t>(std::clamp(mx, 1, 16));
                block.layersSoft = soft;
                block.waterloggable = false;
            }
            if (!rot.empty() && block.rotation == 0)
                std::cerr << "[Block] " << name << ": rotation \"" << rot << "\" isn't known (only \"axis\", for logs; "
                          << "slabs and stairs turn by their pattern)" << std::endl;
        }
        shouldTint          = props.get_or("tint", shouldTint);
        // in_creative = false hides the block from the creative inventory (it still exists in the world)
        block.in_creative   = props.get_or("in_creative", true);
        // description = "Oak Log": the name players see (pointing at it, in the inventory)
        block.description   = props.get_or("description", std::string());
        applyDigProperties(block, props);
        applySoundProperties(block, props);
        applyLightProperties(block, props);
        applyTankProperties(block, props);
        // Tanks: see-through (the liquid shows through the glass), drawn by their own shape
        if (block.pattern == "tank") block.isTransparent = true;
        // Doors (DoorShape.h): a thin panel, so light and the blocks beside them show through,
        // and see-through pixels in the picture (windows) are cut out
        if (block.pattern == "door") {
            block.isTransparent = true;
            block.isCutout = true;
        }
        sol::optional<std::string> biome = props["biome_tint"];
        if (biome) block.biomeTint = (*biome == "grass") ? 0 : (*biome == "foliage") ? 1 : (*biome == "water") ? 2 : -2;   // -2 = "none" (chosen)
        { sol::object rr = props["random_rotation"]; if (rr.valid() && rr.get_type() != sol::type::lua_nil) block.randomRotate = randrot::parse(rr); }   // true | "top" | "all" ...

        // inventory_image = "stick.png" shows a flat picture in the inventory/hotbar instead of a cube
        sol::optional<std::string> invImage = props["inventory_image"];
        if (invImage.has_value() && !invImage.value().empty()) {
            block.inventoryImage = invImage.value();
            block.inventoryLayer = loadTextureToLayer(block.inventoryImage);
        }
        if (const sol::optional<std::string> grey = props["tinted_image"]; grey && !grey->empty())
            block.tintedLayer = loadTextureToLayer(*grey);
        if (const sol::optional<std::string> over = props["tinted_overlay"]; over && !over->empty())
            block.tintedOverlayLayer = loadTextureToLayer(*over);
        {   // placeable: a block with a flat picture is an item (a stick) unless the game says it is placed (iron bars)
            sol::optional<bool> pl = props["placeable"];
            block.placeable = pl.has_value() ? *pl : block.inventoryImage.empty();
        }
        {   // draw_images: pictures for the stages of a draw (a bow), chosen by how long right-click has been held
            sol::optional<sol::table> di = props["draw_images"];
            if (di) {
                block.drawLayers.clear();
                for (size_t i = 1; i <= di->size(); ++i) {
                    sol::optional<std::string> f = (*di)[i];
                    if (f && !f->empty()) { int l = loadTextureToLayer(*f); if (l >= 0) block.drawLayers.push_back(l); }
                }
            }
            sol::optional<float> dt = props["draw_time"];
            if (dt) block.drawTime = *dt;
        }
    } else {
        block.isTransparent = (name == "water" || name == "flowing_water" || name == "leaves" || name == "birch_leaves" || name == "short_grass" || name == "flower_red");
        block.isCutout      = (name.find("leaves") != std::string::npos);
        block.isWalkable    = (name != "air" && name != "water" && name != "flowing_water" && name != "short_grass" && name != "flower_red");
        block.isSelectable  = (name != "water" && name != "flowing_water" && name != "air" && name != "short_grass" && name != "flower_red");
        block.hasGravity    = (name == "sand" || name == "gravel");
        block.pattern       = (name == "short_grass" || name == "flower_red") ? "plantlike" : "cube";
    }

    if (texObj.is<std::string>()) {
        int layer = loadTextureToLayer(texObj.as<std::string>());
        for (int f = 0; f < 6; ++f) block.faces[f].baseLayer = layer;
        if (shouldTint) {
            if (name == "grass") block.faces[2].tintBase = true;
            else { for (int f = 0; f < 6; ++f) block.faces[f].tintBase = true; }
        }
    } else if (texObj.is<sol::table>()) {
        sol::table t = texObj.as<sol::table>();
        sol::optional<std::string> top = t["top"];
        sol::optional<std::string> bottom = t["bottom"];
        sol::optional<std::string> sides = t["sides"];

        int topL = top.has_value() ? loadTextureToLayer(top.value()) : -1;
        int botL = bottom.has_value() ? loadTextureToLayer(bottom.value()) : -1;
        int sideL = sides.has_value() ? loadTextureToLayer(sides.value()) : -1;

        block.faces[2].baseLayer = topL;
        block.faces[3].baseLayer = botL;
        block.faces[0].baseLayer = block.faces[1].baseLayer = block.faces[4].baseLayer = block.faces[5].baseLayer = sideL;
        {   // front = the picture of the front face of a block that turns (rotation = "facing" / "facing_all")
            sol::optional<std::string> front = t["front"];
            if (front.has_value()) block.faces[5].baseLayer = loadTextureToLayer(front.value());
            sol::optional<std::string> back = t["back"];          // and the one opposite it
            if (back.has_value()) block.faces[4].baseLayer = loadTextureToLayer(back.value());
            sol::optional<std::string> east = t["east"], west = t["west"];    // one side on its own (as placed, unturned)
            if (east.has_value()) block.faces[0].baseLayer = loadTextureToLayer(east.value());
            if (west.has_value()) block.faces[1].baseLayer = loadTextureToLayer(west.value());
        }

        if (shouldTint) {
            if (name == "grass") block.faces[2].tintBase = true;
            else { for (int f = 0; f < 6; ++f) block.faces[f].tintBase = true; }
        }
    }

    // texture_variants = { "a.png", ... }: other looks of the block's picture (its sides', or its only one),
    // mixed with it from block to block by position
    if (propsTable.has_value()) {
        sol::optional<sol::table> others = propsTable.value()["texture_variants"];
        const int base = block.faces[0].baseLayer;
        if (others && base >= 0)
            for (size_t i = 1; i <= others->size(); ++i) {
                sol::optional<std::string> file = (*others)[i];
                if (!file) continue;
                const int layer = loadTextureToLayer(*file);
                if (layer >= 0 && layer != base && g_AddTextureVariant) g_AddTextureVariant(base, layer);
            }
    }

    // connected_texture = true (glass): 16 pictures per face, one for every combination of joined sides;
    // the mesher uses them while Settings > Connected Glass is on (ChunkMesh.cpp)
    if (propsTable.has_value() && propsTable.value().get_or("connected_texture", false)) {
        block.connectedTexture = true;
        for (int f = 0; f < 6; ++f) {
            if (block.faces[f].baseLayer >= 0) { if (g_MakeConnectedLayers) g_MakeConnectedLayers(block.faces[f].baseLayer); }
        }
    }

    if (overlayObj.is<std::string>()) {
        int overlayLayer = loadTextureToLayer(overlayObj.as<std::string>());
        for (int f = 0; f < 6; ++f) {
            if (f != 2 && f != 3) {
                block.faces[f].overlayLayer = overlayLayer;
                block.faces[f].tintOverlay = true;
            }
        }
    } else if (overlayObj.is<sol::table>()) {
        sol::table ot = overlayObj.as<sol::table>();
        sol::optional<std::string> sideOverlay = ot["sides"];
        if (sideOverlay.has_value()) {
            int sideL = loadTextureToLayer(sideOverlay.value());
            for (int f = 0; f < 6; ++f) {
                if (f != 2 && f != 3) {
                    block.faces[f].overlayLayer = sideL;
                    block.faces[f].tintOverlay = true;
                }
            }
        }
    }

    // Biome colour when the game didn't say: tinted grass blocks follow the grass colours,
    // tinted leaves the foliage colours (like Minecraft)
    if (block.biomeTint == -1 && shouldTint) {
        const auto tintKind = blockrules::tint(blockrules::Query{ name, block.pattern, block.isCutout });   // a rule: BlockRules.h
        if (tintKind && *tintKind == "grass") block.biomeTint = 0;
        else if (tintKind && *tintKind == "foliage") block.biomeTint = 1;
    }
    if (block.biomeTint == -2) block.biomeTint = -1;
    {   // a fluid's pictures get the water look in the world shader; no other block's, whatever its colour
        const bool liquid = name == "water" || name == "flowing_water" ||
            (propsTable.has_value() && propsTable->get_or("behavior", std::string()) == "liquid");
        if (liquid) for (int f = 0; f < 6; ++f) { setLayerFluid(block.faces[f].baseLayer); setLayerFluid(block.faces[f].overlayLayer); }
    }
    {   // how the block moves in the world shader (Settings > Shaders > Waving): water surfaces, leaves, plants
        std::string waving;                                   // props.waving = "none" | "water" | "leaves" | "plant"
        if (propsTable.has_value()) waving = propsTable->get_or("waving", std::string());
        const bool liquid = name == "water" || name == "flowing_water" ||
            (propsTable.has_value() && propsTable->get_or("behavior", std::string()) == "liquid");
        auto endsWith = [](const std::string& s, const std::string& e) { return s.size() >= e.size() && s.compare(s.size() - e.size(), e.size(), e) == 0; };
        int kind = 0;
        if (waving.empty() && !liquid)   // the game said nothing: the rules (BlockRules.h) decide
            waving = blockrules::waving(blockrules::Query{ name, block.pattern, block.isCutout }).value_or("");
        if (waving == "none") kind = 0;
        else if (waving == "water" || liquid) kind = 1;
        else if (waving == "leaves") kind = 2;
        else if (waving == "plant") kind = 3;
        block.isLeaves = (kind == 2);
        if (kind != 0) {
            // Tall plants (a bottom and "<name>_top"): the lower half sways half way up, the upper one the rest, so they stay joined
            static std::map<std::string, int> plantLayer;      // plants seen so far -> their picture's layer
            static std::set<std::string> tallBottoms;          // names that have a "_top"
            const int layer = block.faces[0].baseLayer >= 0 ? block.faces[0].baseLayer : block.faces[2].baseLayer;
            if (kind == 3) {
                if (endsWith(name, "_top")) {
                    kind = 4;
                    const std::string bottom = name.substr(0, name.size() - 4);
                    tallBottoms.insert(bottom);
                    auto it = plantLayer.find(bottom);
                    if (it != plantLayer.end()) setLayerWave(it->second, 4);
                } else {
                    plantLayer[name] = layer;
                    if (tallBottoms.count(name)) kind = 4;
                }
            }
            for (int f = 0; f < 6; ++f) { setLayerWave(block.faces[f].baseLayer, kind); }
        }
    }
    BlockRegistry::getInstance().registerBlock(block);
}

// ---------------------------------------------------------------------------
// engine.register_block(name, def) / engine.register_item(name, def): everything in one table.
// The old positional form engine.register_block(name, r, g, b, texture, overlay, props) still works.
// ---------------------------------------------------------------------------
RegisterCall parseRegisterArgs(sol::variadic_args va, bool item) {
    const std::string fn = item ? "engine.register_item" : "engine.register_block";
    RegisterCall c;
    if (va.size() < 2 || va.get_type(0) != sol::type::string)
        throw std::runtime_error(fn + "(name, def): the first argument is the name, the second a table of settings");
    c.name = va.get<std::string>(0);
    if (va.get_type(1) == sol::type::table) {
        sol::table def = va.get<sol::table>(1);
        sol::state_view sv(def.lua_state());
        // color = { 0.5, 0.8, 0.3 } or { r = .., g = .., b = .. } (0..1, or 0..255); default white
        sol::object col = def["color"];
        if (col.is<sol::table>()) {
            sol::table t = col.as<sol::table>();
            c.r = t.get_or(1, t.get_or("r", 1.0f)); c.g = t.get_or(2, t.get_or("g", 1.0f)); c.b = t.get_or(3, t.get_or("b", 1.0f));
        } else if (col.valid() && col.get_type() != sol::type::lua_nil) {
            throw std::runtime_error(fn + "('" + c.name + "'): color must be a table like { 0.5, 0.8, 0.3 }");
        }
        sol::object image = def["image"];
        if (item) {   // an item is a flat picture that is never put down
            if (!image.is<std::string>()) image = def["inventory_image"];
            if (!image.is<std::string>() && def["texture"].is<std::string>()) image = def["texture"];
            if (!image.is<std::string>())
                throw std::runtime_error(fn + "('" + c.name + "'): an item needs image = \"name.png\"");
            def["inventory_image"] = image;
            def["placeable"] = false;
        } else if (image.is<std::string>() && !def["inventory_image"].valid()) {
            def["inventory_image"] = image;   // image = the short name for inventory_image
        }
        c.tex = def["texture"];
        if (!c.tex.valid() || c.tex.get_type() == sol::type::lua_nil) c.tex = def["textures"];
        if ((!c.tex.valid() || c.tex.get_type() == sol::type::lua_nil) && item) c.tex = def["inventory_image"];
        if (!c.tex.valid()) c.tex = sol::make_object(sv, sol::lua_nil);
        c.overlay = def["overlay"];
        if (!c.overlay.valid()) c.overlay = sol::make_object(sv, sol::lua_nil);
        c.props = def;
        return c;
    }
    if (item) throw std::runtime_error(fn + "(name, def): the second argument must be a table");
    // the old form: (name, r, g, b, texture, overlay, props)
    if (va.size() < 4 || va.get_type(1) != sol::type::number)
        throw std::runtime_error(fn + "(name, def): the second argument must be a table (or the old form: name, r, g, b, texture, overlay, props)");
    c.r = va.get<float>(1); c.g = va.get<float>(2); c.b = va.get<float>(3);
    if (va.size() > 4) c.tex = va.get<sol::object>(4);
    if (va.size() > 5) c.overlay = va.get<sol::object>(5);
    if (va.size() > 6 && va.get_type(6) == sol::type::table) c.props = va.get<sol::table>(6);
    return c;
}
