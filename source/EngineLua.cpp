// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
// EngineLua.cpp: the Lua API mods call - ui.*, hotbar.*, sky.*, clouds.*, fog.*, chat.*, world.*, underwater.*, menu.*,
// sound.*, engine.* and the rest. main() makes the Lua state and calls registerEngineLua once per session.
#include "TerrainPasses.h"
#include "Reports.h"
#include "WorldFiles.h"
#include "ItemTint.h"
#include "Vfs.h"   // v44: the game pack
#include "ModelItem.h"
#include "ItemCooldowns.h"
#include "RandomRotation.h"
#include "Skins.h"
#include <chrono>
#include <ctime>
#include "EngineCore.h"
#include "GameModesLua.h"   // v43: game modes
#include "BlockRulesLua.h"   // engine.add_block_rule and the rest: what the engine guesses about a block
#include "CameraLua.h"      // v43: camera director
#include "LuaJson.h"
#include "MultiblockLua.h"
#include "BlockCallbacks.h"
#include "ModPackage.h"
#include "FileDialog.h"

void registerEngineLua(EngineLuaCtx& c) {
        sol::state& lua = c.lua;
        GLFWwindow* window = c.window;
        const GLuint texturedUIProgram = c.texturedUIProgram;
        const GLuint fontProgram = c.fontProgram;

        // ------------------------------------------------------------------
        // ui.* table
        // ------------------------------------------------------------------
        auto uiTable = lua.create_named_table("ui");
        // Pictures drawn by ui.draw_image, loaded once (by path) and kept
        static std::unordered_map<std::string, GLuint> s_uiImages;
        static int s_uiImagesGeneration = -1;
        auto uiImage = [](const std::string& path) {
            if (s_uiImagesGeneration != g_SessionGeneration) {
                s_uiImages.clear();
                s_uiImagesGeneration = g_SessionGeneration;
            }
            auto it = s_uiImages.find(path);
            if (it == s_uiImages.end()) it = s_uiImages.emplace(path, loadStandardTexture(path)).first;
            return it->second;
        };
        // ui.skin_image(name) -> path, w, h   A player's skin as a picture for ui.draw_image (nil if unknown). Yours, other
        //   players' (multiplayer), or the game's own skin when they have none. The face is the part (8,8)-(16,16) of a 64 wide
        //   skin, the hat layer (40,8)-(48,16): see player_list.lua.
        uiTable["skin_image"] = [&lua, uiImage](const std::string& who) -> std::tuple<sol::object, int, int> {
            uiImage("skin:");                              // (a new session empties the picture list: do that first)
            std::string png;
            bool found = false;
            if (who == playerName()) { png = localSkinPng(lua); found = true; }
            else if (g_Server.running()) { for (const auto& [id, v] : g_Server.players()) if (v.name == who) { png = v.skin; found = true; } }
            else if (g_Client.state() == GameClient::State::Joined) { for (const auto& [id, v] : g_Client.players()) if (v.name == who) { png = v.skin; found = true; } }
            if (!found) return { sol::lua_nil, 0, 0 };
            std::string key;
            if (png.empty()) {                                   // no skin of their own: the game's player skin (a file)
                sol::object p = lua["g_PlayerSkinPath"];
                if (p.get_type() == sol::type::string) {
                    bsvfs::ifstream in(p.as<std::string>(), std::ios::binary);
                    if (in) png.assign((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
                }
                if (png.empty()) return { sol::lua_nil, 0, 0 };
            }
            {
                key = "skin:" + who + ":" + std::to_string(std::hash<std::string>{}(png));
                if (!s_uiImages.count(key)) {
                    const std::string prefix = "skin:" + who + ":";   // (an older picture of the same player goes)
                    for (auto it = s_uiImages.begin(); it != s_uiImages.end();) {
                        if (it->first.rfind(prefix, 0) == 0) { if (it->second) { unsigned int old = it->second; rhi::deleteNativeTexture(old); } it = s_uiImages.erase(it); }
                        else ++it;
                    }
                    int w = 0, h = 0, n = 0;
                    stbi_set_flip_vertically_on_load(false);
                    unsigned char* px = stbi_load_from_memory(reinterpret_cast<const unsigned char*>(png.data()), static_cast<int>(png.size()), &w, &h, &n, 4);
                    GLuint tex = 0;
                    if (px && w >= 8 && h >= 8 && w <= 256 && h <= 256) {
                        tex = rhi::uploadNativeTextureRGBA8(0, w, h, px);
                    }
                    if (px) stbi_image_free(px);
                    s_uiImages[key] = tex;
                }
            }
            const GLuint tex = s_uiImages.count(key) ? s_uiImages[key] : 0;
            if (tex == 0) return { sol::lua_nil, 0, 0 };
            int tw = 0, th = 0;
            rhi::nativeTextureSize(tex, tw, th);
            return { sol::make_object(lua.lua_state(), key), static_cast<int>(tw), static_cast<int>(th) };
        };
        // ui.draw_player_preview(x, y, w, h, yaw [, skin])   The player model (g_PlayerModel) in 3D inside that rectangle, turned `yaw` degrees
        //   about its own vertical axis (0 = facing the viewer), wearing the skin in skins/<skin>.png (nil = the skin you wear, "" = the model's own).
        //   Optional 7th argument { head_yaw = degrees, head_pitch = degrees (+ = looks down) } turns the head on top of that (like Minecraft's inventory model following the mouse).
        //   The same table takes `worn`, to dress the model (Equipment.h: the game's armour models, and accessories):
        //     worn = true                               what this player wears (engine.set_worn)
        //     worn = { head = "iron_layer_1.png", ... } these pictures instead, by slot (an armour stand, "try it on")
        //   Without `worn` the model is shown undressed.
        //   Works on the title screen and in menus. Returns false when the game has no player model. Turn it with the clock for a spinning preview:
        //   ui.draw_player_preview(x, y, w, h, ui.get_time() * 40)
        uiTable["draw_player_preview"] = [&lua, window](float x, float y, float w, float h, float yaw, sol::optional<std::string> skin, sol::optional<sol::table> look) -> bool {
            sol::object mo = lua["g_PlayerModel"];
            if (look) { const sol::object other = (*look)["model"]; if (other.is<std::shared_ptr<AnimatedModel>>()) mo = other; }
            // look.model as a file name (and look.texture): any model the game has, not only a player's body
            std::shared_ptr<AnimatedModel> own;
            if (look) {
                const sol::object file = (*look)["model"];
                if (file.is<std::string>()) {
                    const std::string model = file.as<std::string>(), texture = (*look).get_or("texture", std::string());
                    static std::map<std::string, std::shared_ptr<AnimatedModel>> s_models;      // (nullptr: it did not load)
                    const std::string key = model + "\x1f" + texture + "\x1f" + std::to_string(g_TexturePackGeneration);
                    auto found = s_models.find(key);
                    if (found == s_models.end()) {
                        if (s_models.size() > 200) s_models.clear();
                        auto am = std::make_shared<AnimatedModel>();
                        if (!model.empty() && model.find("..") == std::string::npos && loadModelRef(*am, model, "a model preview")) loadModelTextures(*am, texture);
                        else am = nullptr;
                        found = s_models.emplace(key, am).first;
                    }
                    own = found->second;
                    if (!own) return false;
                }
            }
            if ((!own && !mo.is<std::shared_ptr<AnimatedModel>>()) || !g_ModelShader || w < 4.0f || h < 4.0f) return false;
            auto pm = own ? own : mo.as<std::shared_ptr<AnimatedModel>>();
            if (!pm || !pm->loaded) return false;
            int fbW = 0, fbH = 0;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            if (fbW <= 0 || fbH <= 0) return false;
            // the skin picture (cached by name; the pick is one the player made, so it is the file now in skins/)
            static std::map<std::string, std::pair<std::string, GLuint>> s_cache;    // name -> (file stamp, texture)
            GLuint tex = 0;
            std::string name = own ? std::string() : skin ? *skin : skins::current();   // (another model keeps its own picture)
            if (!name.empty() && skins::nameOk(name)) {
                const std::string file = std::string(skins::folder()) + "/" + name + ".png";
                std::error_code ec;
                const auto stamp = std::to_string(static_cast<unsigned long long>(vfsfs::file_size(file, ec))) + ":" + std::to_string(static_cast<long long>(vfsfs::last_write_time(file, ec).time_since_epoch().count()));
                auto it = s_cache.find(name);
                if (it == s_cache.end() || it->second.first != stamp) {
                    if (it != s_cache.end() && it->second.second) rhi::deleteNativeTexture(it->second.second);
                    GLuint t = 0;
                    bsvfs::ifstream in(file, std::ios::binary);
                    std::string bytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
                    if (net::validSkinPng(bytes)) {
                        int sw = 0, sh = 0, n = 0;
                        stbi_set_flip_vertically_on_load(false);
                        unsigned char* px = stbi_load_from_memory(reinterpret_cast<const unsigned char*>(bytes.data()), static_cast<int>(bytes.size()), &sw, &sh, &n, 4);
                        if (px) { t = rhi::uploadNativeTextureRGBA8(0, sw, sh, px); stbi_image_free(px); }
                    }
                    s_cache[name] = { stamp, t };
                    it = s_cache.find(name);
                }
                tex = it->second.second;
            }
            uidraw::flush();                                    // (what was drawn so far goes first)
            const int rx = std::max(0, static_cast<int>(x)), rw = std::min(fbW - rx, static_cast<int>(w));
            const int ry = std::max(0, fbH - static_cast<int>(y + h)), rh = std::min(fbH - ry, static_cast<int>(h));
            if (rw <= 0 || rh <= 0) return true;
            const unsigned int prog = rhi::currentProgram();
            rhi::setViewportRect(rx, ry, rw, rh);
            rhi::setScissor(true);
            rhi::setScissorRect(rx, ry, rw, rh);
            rhi::setDepthTest(true);
            rhi::clearDepth();
            rhi::setCull(false);
            const glm::mat4 proj = glm::perspective(glm::radians(28.0f), static_cast<float>(rw) / static_cast<float>(rh), 0.1f, 200.0f);
            // (look.height = how tall the model is, in pixels: taller and shorter bodies are framed to fit)
            const float tall = look ? std::clamp((*look).get_or("height", 32.0f), 4.0f, 256.0f) / 32.0f : 1.0f;
            const glm::mat4 view = glm::lookAt(glm::vec3(0.0f, 1.05f * tall, 5.5f * tall), glm::vec3(0.0f, 1.05f * tall, 0.0f), glm::vec3(0.0f, 1.0f, 0.0f));
            rhi::useProgram(g_ModelShader);
            rhi::ProgramView(g_ModelShader).setMat4("view", glm::value_ptr(view));
            rhi::ProgramView(g_ModelShader).setMat4("projection", glm::value_ptr(proj));
            rhi::ProgramView(g_ModelShader).setVec3("u_LocalLight", 1.0f, 1.0f, 1.0f);
            rhi::ProgramView(g_ModelShader).setVec3("u_LightDir", 0.35f, 0.9f, 0.5f);
            rhi::ProgramView(g_ModelShader).setFloat("u_UnderwaterAmount", 0.0f);
            rhi::ProgramView(g_ModelShader).setFloat("u_WeatherLight", 1.0f);
            const glm::vec4 noClip(0.0f, 0.0f, 0.0f, 1.0f);
            rhi::ProgramView(g_ModelShader).setVec4v("u_ClipPlane", glm::value_ptr(noClip));
            glm::mat4 world = glm::rotate(glm::mat4(1.0f), glm::radians(180.0f + yaw), glm::vec3(0.0f, 1.0f, 0.0f));   // (the model faces -Z: 0 faces the viewer)
            pm->resetPose();
            if (look) {                                        // the head turns / tilts on top of the body's yaw (look = { head_yaw = deg, head_pitch = deg, +pitch = look down })
                if (auto hb = pm->getBone("head")) {
                    hb->rotation.x += look->get_or("head_pitch", 0.0f);
                    hb->rotation.y += look->get_or("head_yaw", 0.0f);
                }
            }
            const unsigned int keepTex = pm->texture;
            const unsigned int keepTex0 = pm->textures.empty() ? 0 : pm->textures[0].id;
            if (tex && accessory::takesSkin(pm.get())) { pm->texture = tex; if (!pm->textures.empty()) pm->textures[0].id = tex; }
            pm->draw(g_ModelShader, world);
            pm->texture = keepTex;
            if (!pm->textures.empty()) pm->textures[0].id = keepTex0;
            if (look) {                                        // dressed: the armour takes the same pose, head turn and all
                const sol::object w = (*look)["worn"];
                std::map<std::string, std::string> worn;
                if (w.is<bool>() && w.as<bool>()) worn = equip::local().slots;
                else if (w.is<sol::table>()) {
                    for (const auto& kv : w.as<sol::table>()) {
                        if (!kv.first.is<std::string>() || !kv.second.is<std::string>()) continue;
                        const std::string slot = kv.first.as<std::string>(), picture = kv.second.as<std::string>();
                        if (equip::validSlot(slot) && equip::validTexture(picture)) worn[slot] = picture;
                    }
                }
                equip::drawWorn(*pm, g_ModelShader, world, worn);
                const sol::object extra = (*look)["accessories"];       // { hat = "name", ... }: these on the preview
                if (extra.is<sol::table>())
                    for (const auto& kv : extra.as<sol::table>())
                        if (kv.first.is<std::string>() && kv.second.is<std::string>()) worn["acc." + kv.first.as<std::string>()] = kv.second.as<std::string>();
                accessory::drawAll(*pm, g_ModelShader, world, worn);
            }
            rhi::setScissor(false);
            rhi::setViewportRect(0, 0, fbW, fbH);
            rhi::setDepthTest(false);
            rhi::useProgram(prog);
            resetUIRenderState();
            return true;
        };
        // ui.draw_model_preview(x, y, w, h, yaw, model [, texture [, height]])  any model (a mob, a vehicle...) turned in 3D inside
        //   that rectangle. `height` = how tall the model is in pixels, to frame it (32 = a person). false = it did not load.
        uiTable["draw_model_preview"] = [&lua](float x, float y, float w, float h, float yaw, const std::string& model,
                                               sol::optional<std::string> texture, sol::optional<float> height) -> bool {
            sol::table look = lua.create_table();
            look["model"] = model;
            look["texture"] = texture.value_or(std::string());
            look["height"] = height.value_or(32.0f);
            sol::protected_function preview = lua["ui"]["draw_player_preview"];
            sol::protected_function_result r = preview(x, y, w, h, yaw, sol::lua_nil, look);
            return r.valid() && r.get_type() == sol::type::boolean && r.get<bool>();
        };
        // ui.draw_image(path, x, y, w, h [, u0, v0, u1, v1])
        // ui.draw_image(path, x, y, w, h, { u0, v0, u1, v1, tint = {r, g, b [, a]}, alpha,
        //                                   rotation = degrees (around the centre), flip_x, flip_y })
        //   A picture (png/jpg) on screen, in pixels. u0..v1 pick part of the image (0..1), e.g. one
        //   icon from a sheet. Found in the mod's folder / textures/ like block textures.
        uiTable["draw_image"] = [texturedUIProgram, uiImage](const std::string& path, float x, float y, float w, float h,
                                                              sol::variadic_args va) {
            const GLuint tex = uiImage(path);
            if (tex == 0 || w <= 0.0f || h <= 0.0f) return;
            float u0 = 0, v0 = 0, u1 = 1, v1 = 1, rotation = 0;
            float tint[4] = { 1, 1, 1, 1 };
            bool flipX = false, flipY = false;
            if (va.size() >= 1 && va[0].get_type() == sol::type::table) {
                sol::table o = va[0];
                u0 = o.get_or("u0", 0.0f); v0 = o.get_or("v0", 0.0f); u1 = o.get_or("u1", 1.0f); v1 = o.get_or("v1", 1.0f);
                rotation = o.get_or("rotation", 0.0f);
                flipX = o.get_or("flip_x", false);
                flipY = o.get_or("flip_y", false);
                if (o["tint"].get_type() == sol::type::table) {
                    sol::table t = o["tint"];
                    for (int i = 0; i < 4; ++i) tint[i] = t.get_or(i + 1, 1.0f);
                }
                tint[3] *= o.get_or("alpha", 1.0f);
            } else {
                auto num = [&va](size_t i, float d) { return (va.size() > i && va[i].is<float>()) ? va[i].as<float>() : d; };
                u0 = num(0, 0.0f); v0 = num(1, 0.0f); u1 = num(2, 1.0f); v1 = num(3, 1.0f);
            }
            if (flipX) std::swap(u0, u1);
            if (flipY) std::swap(v0, v1);
            int vp[4];
            rhi::getViewport(vp);
            const float sw = static_cast<float>(vp[2]), sh = static_cast<float>(vp[3]);
            if (sw <= 0 || sh <= 0) return;
            // Corners in pixels (bottom-left, bottom-right, top-right, top-left), turned around the centre
            float px[4] = { x, x + w, x + w, x }, py[4] = { y + h, y + h, y, y };
            if (rotation != 0.0f) {
                const float cx = x + w * 0.5f, cy = y + h * 0.5f, ca = std::cos(rotation * 0.01745329f), sa = std::sin(rotation * 0.01745329f);
                for (int i = 0; i < 4; ++i) {
                    const float dx = px[i] - cx, dy = py[i] - cy;
                    px[i] = cx + dx * ca - dy * sa;
                    py[i] = cy + dx * sa + dy * ca;
                }
            }
            float nx[4], ny[4];
            for (int i = 0; i < 4; ++i) { nx[i] = px[i] / sw * 2.0f - 1.0f; ny[i] = 1.0f - py[i] / sh * 2.0f; }
            const float verts[24] = { nx[0], ny[0], u0, v1,  nx[1], ny[1], u1, v1,  nx[2], ny[2], u1, v0,
                                      nx[0], ny[0], u0, v1,  nx[2], ny[2], u1, v0,  nx[3], ny[3], u0, v0 };
            static rhi::VertexBuffer& quad = *new rhi::VertexBuffer;   // (never freed: it outlives the window's context)
            if (!quad.valid()) quad.setLayout(4, { {0, 2, 0}, {1, 2, 2} });
            uidraw::flush();                       // shapes drawn before it stay underneath
            uidraw::applyClip();
            rhi::useProgram(texturedUIProgram);
            const rhi::ProgramView textured(texturedUIProgram);
            rhi::setDepthTest(false);
            rhi::setBlend(rhi::Blend::Alpha);
            rhi::bindNativeTexture(0, tex);
            textured.setInt("u_Texture", 0);
            textured.setVec4("u_Tint", tint[0], tint[1], tint[2], tint[3]);
            quad.setData(verts, 24, true);
            quad.drawTriangles();
            textured.setVec4("u_Tint", 1.0f, 1.0f, 1.0f, 1.0f);   // (the program is shared: back to no tint)
        };
        // ui.world_thumbnail(world) -> a path for ui.draw_image (the world's thumbnail.png), or nil
        //   if it has none. A newer picture (the world was played since) is loaded fresh.
        uiTable["world_thumbnail"] = [](const std::string& worldName, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            if (worldName.empty() || worldName.find('/') != std::string::npos || worldName.find('\\') != std::string::npos ||
                worldName.find("..") != std::string::npos) return sol::make_object(lv, sol::lua_nil);
            const fs::path file = savesRoot() / worldName / "thumbnail.png";
            std::error_code ec;
            if (!fs::exists(file, ec)) return sol::make_object(lv, sol::lua_nil);
            static std::unordered_map<std::string, fs::file_time_type> seen;
            const std::string path = file.string();
            const auto when = fs::last_write_time(file, ec);
            auto it = seen.find(path);
            if (it != seen.end() && it->second != when) {          // changed: forget the old picture
                auto img = s_uiImages.find(path);
                if (img != s_uiImages.end()) { if (img->second) { unsigned int old = img->second; rhi::deleteNativeTexture(old); } s_uiImages.erase(img); }
            }
            seen[path] = when;
            return sol::make_object(lv, path);
        };
        // ui.get_image_size(path) -> width, height in pixels (nil if it can't be loaded)
        uiTable["get_image_size"] = [uiImage](const std::string& path) -> std::tuple<sol::optional<int>, sol::optional<int>> {
            const GLuint tex = uiImage(path);
            if (tex == 0) return { sol::nullopt, sol::nullopt };
            int w = 0, h = 0;
            rhi::nativeTextureSize(tex, w, h);
            return { w, h };
        };

        // ui.draw_button(x, y, w, h [, state [, danger]]) -> true if drawn: the game's button picture
        //   (menu/button.png, else mods/base/menu/button.png, else the engine's built-in one),
        //   9-slice, like the title screen. state: "normal", "hover", "disabled" or "selected".
        //   danger = true tints it red (delete buttons). Draw the label on top yourself.
        uiTable["draw_button"] = [texturedUIProgram](float x, float y, float w, float h,
                                                      sol::optional<std::string> state, sol::optional<bool> danger) {
            if (!g_MainMenu) return false;
            uidraw::flush();                       // (keeps drawing order)
            uidraw::applyClip();
            int vp[4];
            rhi::getViewport(vp);
            const std::string st = state.value_or("normal");
            const int code = st == "hover" ? 1 : st == "disabled" ? 2 : st == "selected" ? 3 : 0;
            return g_MainMenu->drawButton(texturedUIProgram, x, y, w, h, code, danger.value_or(false), vp[2], vp[3]);
        };
        // ui.get_button_text_color([hovered]) -> r, g, b: the label colour the game asked for in game.conf
        uiTable["get_button_text_color"] = [](sol::optional<bool> hovered) {
            const glm::vec4 c = g_MainMenu ? g_MainMenu->buttonTextColor(hovered.value_or(false))
                                           : glm::vec4(0.9f, 0.9f, 0.9f, 1.0f);
            return std::make_tuple(c.r, c.g, c.b);
        };

        uiTable["get_mouse_pos"] = [window]() {
            double x, y;
            glfwGetCursorPos(window, &x, &y);
            int framebufferWidth, framebufferHeight;
            glfwGetFramebufferSize(window, &framebufferWidth, &framebufferHeight);
            scaleCursorToFramebuffer(window, x, y, framebufferWidth, framebufferHeight);
            return std::make_tuple(x, y);
        };

        // Adds ui.draw_rect, ui.draw_block_icon, ui.get_all_blocks, ui.get_block_info,
        // ui.get_time, ui.keys, ui.actions (and a 0-based hotbar.* that gets replaced below).
        g_Inventory.registerLuaBindings(lua);

        // ui.draw_text - uses the real font shader. Supports both call styles:
        //   ui.draw_text(text, x, y, r, g, b)                    (old style, scale 1)
        //   ui.draw_text(text, x, y, scale, r, g, b [, a])       (new style)
        auto uiFont = []() -> FontRenderer* { return g_UiFont ? g_UiFont : g_FontRenderer; };
        uiTable["draw_text"] = [window, fontProgram, uiFont](const std::string& text, float x, float y, sol::variadic_args va) {
            FontRenderer* font = uiFont();
            if (!font) return;
            uidraw::flush();                       // shapes drawn before the text stay underneath

            std::vector<float> v;
            for (auto arg : va) v.push_back(arg.as<float>());

            float scale = 1.0f, r = 1.0f, g = 1.0f, b = 1.0f, a = 1.0f;
            if (v.size() == 3) {
                r = v[0]; g = v[1]; b = v[2];
            } else if (v.size() >= 4) {
                scale = v[0]; r = v[1]; g = v[2]; b = v[3];
                if (v.size() >= 5) a = v[4];
            }

            Dimensions2D windowSize;
            glfwGetFramebufferSize(window, &windowSize.width, &windowSize.height);

            resetUIRenderState();
            rhi::useProgram(fontProgram);
            const glm::vec2 s = uiTextScale(scale, windowSize);   // same size at any window size
            const float slant = v.size() >= 6 ? v[5] : 0.0f;
            font->renderText(rhi::ProgramView(fontProgram), text, x, y, s.x, s.y, glm::vec4(r, g, b, a), windowSize, slant);
        };

        // ui.load_font(file) -> handle (1, 2, ...) or nil, "why": a TrueType (.ttf / .otf) file from the game's folder or the mod's folder
        //   (fonts/MyFont.ttf). The same file gives the same handle. ui.set_font(handle) makes ui.draw_text / text_width / text_height
        //   use it from now on; ui.set_font() (or 0) goes back to the main font (the game's `font =` in game.conf, else the engine's).
        //   ui.get_font() -> the handle in use (0 = the main font). Draw with the font you want, then set it back.
        uiTable["load_font"] = [](const std::string& file, sol::this_state ts) -> sol::variadic_results {
            sol::state_view lv(ts);
            sol::variadic_results out;
            auto fail = [&](const std::string& why) { out.push_back(sol::make_object(lv, sol::lua_nil)); out.push_back(sol::make_object(lv, why)); return out; };
            if (file.empty() || file[0] == '/' || file[0] == '\\' || file.find("..") != std::string::npos || file.find(':') != std::string::npos)
                return fail("font: the file is a path inside the game or mod folder (fonts/MyFont.ttf)");
            std::string found = gameFontFile(g_ActiveGameFolder, file);
            if (found.empty()) found = resolveAssetPath(file, "fonts");
            if (found.empty()) return fail("font: not found: " + file + " (looked in the game's folder and the mod's folder)");
            {
                std::error_code ec;
                const std::string abs = fs::absolute(found, ec).string();
                for (size_t i = 0; i < g_LuaFonts.size(); ++i)
                    if (g_LuaFonts[i] && g_LuaFonts[i]->fontFile() == abs) { out.push_back(sol::make_object(lv, static_cast<int>(i + 1))); return out; }
            }
            if (g_LuaFonts.size() >= 16) return fail("font: at most 16 fonts at a time");
            auto f = std::make_unique<FontRenderer>(g_FontRenderer ? g_FontRenderer->baseSize() : Dimensions2D{ 1920, 1080 });
            if (!f->init(found)) return fail("font: can't use " + file + " (not a readable TrueType font)");
            g_LuaFonts.push_back(std::move(f));
            out.push_back(sol::make_object(lv, static_cast<int>(g_LuaFonts.size())));
            return out;
        };
        uiTable["set_font"] = [](sol::optional<int> handle) {
            const int h = handle.value_or(0);
            g_UiFont = (h >= 1 && h <= static_cast<int>(g_LuaFonts.size())) ? g_LuaFonts[static_cast<size_t>(h - 1)].get() : nullptr;
        };
        uiTable["get_font"] = []() -> int {
            for (size_t i = 0; i < g_LuaFonts.size(); ++i) if (g_LuaFonts[i].get() == g_UiFont && g_UiFont) return static_cast<int>(i + 1);
            return 0;
        };

        // ui.text_width(text, scale) -> exact width in pixels that ui.draw_text will use.
        // ui.text_height(scale)     -> height of capital letters above the baseline, in pixels.
        // Menus should measure with these instead of guessing letter sizes.
        uiTable["text_width"] = [window, uiFont](const std::string& text, sol::optional<float> scale) -> float {
            FontRenderer* font = uiFont();
            if (!font) return 0.0f;
            Dimensions2D windowSize;
            glfwGetFramebufferSize(window, &windowSize.width, &windowSize.height);
            return font->textWidth(text, uiTextScale(scale.value_or(1.0f), windowSize).x, windowSize);
        };
        uiTable["text_height"] = [window, uiFont](sol::optional<float> scale) -> float {
            FontRenderer* font = uiFont();
            if (!font) return 0.0f;
            Dimensions2D windowSize;
            glfwGetFramebufferSize(window, &windowSize.width, &windowSize.height);
            return font->capHeight(uiTextScale(scale.value_or(1.0f), windowSize).y, windowSize);
        };

        // ui.draw_server_icon(address, x, y, size) -> true if drawn, false if that server has no icon
        uiTable["draw_server_icon"] = [window, texturedUIProgram](const std::string& address,
                                                                  float x, float y, float size) {
            const ServerStatus* st = g_Pinger.status(address);
            if (!st || st->icon.empty()) return false;
            uidraw::flush();
            const GLuint tex = serverIconTexture(address, st->icon);
            if (!tex) return false;
            int fbW = 0, fbH = 0;
            glfwGetFramebufferSize(window, &fbW, &fbH);
            if (fbW <= 0 || fbH <= 0) return false;
            resetUIRenderState();
            drawUITexture(texturedUIProgram, tex, x, y, size, size, fbW, fbH);
            return true;
        };

        // ui.get_mouse() -> x, y, left_down, right_down   (framebuffer pixels, same as clicks)
        uiTable["get_mouse"] = [window]() {
            double x, y;
            glfwGetCursorPos(window, &x, &y);
            int fw, fh;
            glfwGetFramebufferSize(window, &fw, &fh);
            scaleCursorToFramebuffer(window, x, y, fw, fh);
            const bool left  = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_LEFT)  == GLFW_PRESS || gamepad::mouseDown(0);
            const bool right = glfwGetMouseButton(window, GLFW_MOUSE_BUTTON_RIGHT) == GLFW_PRESS || gamepad::mouseDown(1);
            return std::make_tuple(x, y, left, right);
        };

        lua.new_usertype<Bone>("Bone",
            "set_rotation", [](Bone& b, float x, float y, float z) { b.rotation = glm::vec3(x, y, z); },
            "get_rotation", [](Bone& b) { return std::make_tuple(b.rotation.x, b.rotation.y, b.rotation.z); },
            "set_position", [](Bone& b, float x, float y, float z) { b.position = glm::vec3(x, y, z); },
            "set_visible", [](Bone& b, bool visible) { b.hidden = !visible; }
        );

        lua.new_usertype<AnimatedModel>("Model",
            "get_bone", &AnimatedModel::getBone,
            // model:reset_pose() - every bone back to the pose in the model file
            "reset_pose", &AnimatedModel::resetPose,
            // model:is_loaded() - false when the file was missing or broken (load_model still returns a model)
            "is_loaded", [](const AnimatedModel& m) { return m.loaded; }
        );

        // ---- Animations (Bedrock / Blockbench .animation.json, or the ones saved in a .bbmodel) ----
        // local anims = engine.load_animations("player.animation.json")   (mod folder or its models/)
        // local walk = anims:get("animation.player.walk")   (or the short "walk", or nil/"" = the first)
        // walk:apply(model, time [, weight])   pose the model at `time` seconds; weight 0..1 blends
        // walk:get_length(), walk:is_looping(), walk:set_loop(bool), walk:get_name(), anims:names()
        lua.new_usertype<ModelAnimation>("Animation",
            "apply", [](ModelAnimation& a, std::shared_ptr<AnimatedModel> model, float time, sol::optional<float> weight) {
                if (model) a.apply(*model, time, weight.value_or(1.0f));
            },
            "get_length", [](ModelAnimation& a) { return a.length; },
            "is_looping", [](ModelAnimation& a) { return a.loop; },
            "set_loop", [](ModelAnimation& a, bool on) { a.loop = on; },
            "get_name", [](ModelAnimation& a) { return a.name; }
        );
        lua.new_usertype<AnimationSet>("AnimationSet",
            "get", [](AnimationSet& s, sol::optional<std::string> name) { return s.get(name.value_or("")); },
            "names", [](AnimationSet& s) { return sol::as_table(s.names()); }
        );

        // ------------------------------------------------------------------
        // hotbar.* table - ALL slot numbers are 1-based (Lua convention)
        // ------------------------------------------------------------------
        sol::table hotbarTable = lua.create_named_table("hotbar");
        hotbarTable["set_size"] = [](int size) { if (g_Hotbar) g_Hotbar->resize(size); };
        hotbarTable["get_size"] = []() { return g_Hotbar ? g_Hotbar->slotCount : 9; };
        hotbarTable["get_slot_count"] = []() { return g_Hotbar ? g_Hotbar->slotCount : 9; };
        hotbarTable["set_slot_size"] = [](float size) { if (g_Hotbar) g_Hotbar->slotSize = size; };
        hotbarTable["set_position"] = [](float x, float y) { if (g_Hotbar) { g_Hotbar->posX = x; g_Hotbar->posY = y; } };

        // hotbar.set_slot(slot, name [, count])  - name "" or "air" clears the slot
        // hotbar.set_slot(slot, name [, count [, meta]]): meta is the stack's data (text, no spaces; "" = none).
        // Left out, the stack keeps its data if it is still the same item.
        hotbarTable["set_slot"] = [](int slotIndex, const std::string& blockName, sol::optional<int> count, sol::optional<std::string> meta) {
            if (!g_Hotbar) return;
            int adj = slotIndex - 1;
            if (adj < 0 || adj >= g_Hotbar->slotCount) return;
            BlockId blockId = (blockName.empty() || blockName == "air")
                ? 0 : BlockRegistry::getInstance().getBlockId(blockName);
            std::string m;
            if (meta) { m = *meta; for (char& ch : m) if (ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t') ch = '_'; }
            g_Hotbar->setSlot(adj, blockId, blockId == 0 ? 0 : count.value_or(64), meta ? &m : nullptr);
        };

        // hotbar.get_slot(slot) -> name, count, meta   ("" and 0 when empty)
        hotbarTable["get_slot"] = [](int slotIndex) {
            if (!g_Hotbar) return std::make_tuple(std::string(), 0, std::string());
            HotbarSlot slot = g_Hotbar->getSlot(slotIndex - 1);
            if (slot.blockId == 0) return std::make_tuple(std::string(), 0, std::string());
            return std::make_tuple(BlockRegistry::getInstance().getBlock(slot.blockId).name, slot.count, slot.meta);
        };
        // Item cooldowns (ItemCooldowns.h): hotbar.set_cooldown(item, seconds) starts one (0 ends it), hotbar.get_cooldown(item) -> left, total,
        // hotbar.clear_cooldown(item). While it runs the item cannot be used or placed and its hotbar slot shows a grey sweep.
        hotbarTable["set_cooldown"] = [](const std::string& item, double seconds) { itemcd::start(item, seconds); };
        hotbarTable["get_cooldown"] = [](const std::string& item) { return std::make_tuple(itemcd::remaining(item), itemcd::total(item)); };
        hotbarTable["clear_cooldown"] = [](sol::optional<std::string> item) { if (item) itemcd::clear(*item); else itemcd::clearAll(); };
        // hotbar.get_slot_meta(slot) -> text ("" when none),  hotbar.set_slot_meta(slot, text)
        hotbarTable["get_slot_meta"] = [](int slotIndex) -> std::string {
            if (!g_Hotbar) return std::string();
            return g_Hotbar->getSlot(slotIndex - 1).meta;
        };
        hotbarTable["set_slot_meta"] = [](int slotIndex, const std::string& meta) {
            if (!g_Hotbar) return;
            const int adj = slotIndex - 1;
            if (adj < 0 || adj >= g_Hotbar->slotCount || g_Hotbar->slots[adj].blockId == 0) return;
            std::string m = meta;
            for (char& ch : m) if (ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t') ch = '_';
            g_Hotbar->slots[adj].meta = m;
        };

        // hotbar.get_rect(W, H) -> x, y, w, h: where the bar is drawn (pixels, top-left), so HUD
        // mods can put hearts and hunger right above it
        hotbarTable["get_rect"] = [](float W, float H) {
            float x = 0, y = 0, w = 0, h = 0;
            if (g_Hotbar) hotbarScreenRect(*g_Hotbar, W, H, x, y, w, h);
            return std::make_tuple(x, y, w, h);
        };
        // The offhand: one more stack, held in the other hand (the Swap Hands key moves it with the active slot's).
        //   hotbar.get_offhand() -> name, count, meta   ("" and 0 when empty)
        //   hotbar.set_offhand(name [, count [, meta]]) name "" or "air" empties it
        //   hotbar.swap_offhand()                       the active slot's stack <-> the offhand's
        //   hotbar.get_offhand_rect(W, H) -> x, y, size  where its slot is drawn (it is only drawn while something is in it)
        // Right-click uses the offhand when the main hand has nothing to do with it (empty, or a tool that neither places nor has a use).
        hotbarTable["get_offhand"] = []() {
            if (!g_Hotbar || g_Hotbar->getOffhandBlockId() == 0) return std::make_tuple(std::string(), 0, std::string());
            const HotbarSlot s = g_Hotbar->getOffhand();
            return std::make_tuple(BlockRegistry::getInstance().getBlock(s.blockId).name, s.count, s.meta);
        };
        hotbarTable["set_offhand"] = [](const std::string& blockName, sol::optional<int> count, sol::optional<std::string> meta) {
            if (!g_Hotbar) return;
            const BlockId id = (blockName.empty() || blockName == "air") ? 0 : BlockRegistry::getInstance().getBlockId(blockName);
            std::string m;
            if (meta) { m = *meta; for (char& ch : m) if (ch == ' ' || ch == '\n' || ch == '\r' || ch == '\t') ch = '_'; }
            g_Hotbar->setOffhand(id, id == 0 ? 0 : count.value_or(1), meta ? &m : nullptr);
        };
        hotbarTable["swap_offhand"] = []() { if (g_Hotbar) g_Hotbar->swapOffhand(); };
        hotbarTable["get_offhand_rect"] = [](float W, float H) {
            float x = 0, y = 0, size = 0;
            if (g_Hotbar) hotbarSlotRect(*g_Hotbar, -1, W, H, x, y, size);
            return std::make_tuple(x, y, size);
        };
        hotbarTable["get_active_slot"] = []() { return g_Hotbar ? g_Hotbar->activeSlot + 1 : 1; };
        hotbarTable["set_active_slot"] = [](int slotIndex) {
            if (g_Hotbar) {
                int adj = slotIndex - 1;
                if (adj >= 0 && adj < g_Hotbar->slotCount) g_Hotbar->activeSlot = adj;
            }
        };
        hotbarTable["is_creative_open"] = []() { return g_Inventory.isCreativeOpen(); };
        // (frees the mouse while it's open and captures it again after, like the inventory key)
        hotbarTable["toggle_creative"] = [window]() {
            g_Inventory.toggleCreative();
            const bool open = g_Inventory.isCreativeOpen();
            glfwSetInputMode(window, GLFW_CURSOR, (open || g_LuaInventoryOpen) ? GLFW_CURSOR_NORMAL : GLFW_CURSOR_DISABLED);
        };
        // hotbar.set_creative_open(on): opens or closes the creative inventory, freeing the mouse
        // while it (or a mod's screen) is open. The survival inventory uses it to go back to it.
        hotbarTable["set_creative_open"] = [window](bool open) {
            g_Inventory.setCreativeOpen(open);
            glfwSetInputMode(window, GLFW_CURSOR, (open || g_LuaInventoryOpen) ? GLFW_CURSOR_NORMAL : GLFW_CURSOR_DISABLED);
        };
        hotbarTable["get_slot_block"] = [](int slotIndex) -> std::string {
            if (!g_Hotbar) return "air";
            int adj = slotIndex - 1;
            HotbarSlot slot = g_Hotbar->getSlot(adj);
            if (slot.blockId == 0) return "air";
            return BlockRegistry::getInstance().getBlock(slot.blockId).name;
        };
        hotbarTable["set_texture"] = [](std::string path) {
            if (g_Hotbar) g_Hotbar->customTextureID = loadStandardTexture(path);
        };
        hotbarTable["set_selected_texture"] = [](std::string path) {
            if (g_Hotbar) g_Hotbar->selectedTextureID = loadStandardTexture(path);
        };
        hotbarTable["set_texture_scale"] = [](float s) {
            if (g_Hotbar) g_Hotbar->textureScale = glm::clamp(s, 0.25f, 4.0f);
        };

        auto skyTable = lua.create_named_table("sky");
        // The time of day (DayTime.h): 0..1 - 0.25 midnight, 0.5 sunrise, 0.75 midday, 0 sunset.
        // sky.set_time jumps to that time (the clock keeps running from there). On a server the
        // server's clock wins: it's sent every few seconds (its own Lua or 'time set' change it).
        // sky.set_time(t [, forward]): forward = true moves on to the next time it's t (so the day
        // count goes up, like Minecraft's /time set); without it, t on the same day
        skyTable["set_time"] = [](double time, sol::optional<bool> forward) {
            if (!g_LightingSystem || !std::isfinite(time)) return;
            g_LightingSystem->customTimeOfDay = -1.0f;
            g_LightingSystem->clock.setTimeOfDay(time, forward.value_or(false));
        };
        // sky.add_time(hours): moves the clock on (or back, negative)
        skyTable["add_time"] = [](double hours) {
            if (!g_LightingSystem || !std::isfinite(hours)) return;
            g_LightingSystem->clock.total = std::max(0.0, g_LightingSystem->clock.total + hours / 24.0);
        };
        skyTable["get_time"] = []() { return g_LightingSystem ? g_LightingSystem->getTimeOfDay() : 0.0f; };
        // sky.get_day(): days since the world began (0 = the first; +1 at each midnight)
        skyTable["get_day"] = []() { return g_LightingSystem ? static_cast<double>(g_LightingSystem->clock.day()) : 0.0; };
        // sky.get_clock(): "07:15", the time of day on a 24-hour clock
        skyTable["get_clock"] = []() { return g_LightingSystem ? g_LightingSystem->clock.clock() : std::string("12:00"); };
        // sky.set_time_speed(s): 1 normal, 2 twice as fast, 0 = time stands still. sky.get_time_speed()
        skyTable["set_time_speed"] = [](double speed) {
            if (g_LightingSystem && std::isfinite(speed)) g_LightingSystem->clock.speed = std::clamp(speed, 0.0, 1000.0);
        };
        skyTable["get_time_speed"] = []() { return g_LightingSystem ? g_LightingSystem->clock.speed : 1.0; };
        // sky.set_day_length(seconds): how long a whole day lasts (default 1200 = 20 minutes). sky.get_day_length()
        skyTable["set_day_length"] = [](double seconds) {
            if (g_LightingSystem && std::isfinite(seconds)) g_LightingSystem->clock.secondsPerDay = std::clamp(seconds, 10.0, 1.0e7);
        };
        skyTable["get_day_length"] = []() { return g_LightingSystem ? g_LightingSystem->clock.secondsPerDay : 1200.0; };
        // Stars: sky.set_stars(density, brightness, size). density 0..1 (default 0.06), brightness 0 = off (default 0.9),
        // size 0.3..2 (default 1)
        skyTable["set_stars"] = [](float density, sol::optional<float> brightness, sol::optional<float> size) {
            if (!g_Skybox) return;
            g_Skybox->starDensity = std::max(0.0f, std::min(1.0f, density));
            if (brightness) g_Skybox->starBrightness = std::max(0.0f, *brightness);
            if (size && std::isfinite(*size)) g_Skybox->starSize = std::clamp(*size, 0.3f, 2.0f);
        };
        // sky.set_aurora(def): the aurora in this game's sky (like the rest of sky.*, what each
        // player's game shows; mods decide when and where). Fields, all optional - left out keeps
        // what's set:
        //   strength 0 = none .. 1 = strong (up to 2), fade = seconds to get there (default 0),
        //   colors = { low, high }: the bottom of the curtains and the top ("#rrggbb" or {r,g,b}),
        //   speed = 1 (how fast it ripples), size = 1 (how big its folds are), direction = 0
        //   (where it hangs, compass degrees: 0 north, 90 east), night_only = true,
        //   style = "smooth" (the default) or "pixel" (square sky pixels and flat steps of colour),
        //   pixels = 80 (the pixel style's grid: pixels across 90 degrees), haze = 1 (the soft glow
        //   round the curtains, 0..3), light = 1 (how much it lights the land below, 0..3).
        // A number is short for { strength = n }. Not saved: mods set it again when a world loads.
        // sky.get_aurora() -> the same fields, plus `shown` (the strength on screen mid-fade)
        skyTable["set_aurora"] = [](sol::object arg) {
            auto color = [](const sol::object& o, glm::vec3& out) {
                if (o.is<std::string>()) {
                    std::string hex = o.as<std::string>();
                    if (!hex.empty() && hex[0] == '#') hex = hex.substr(1);
                    if (hex.size() != 6 || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos)
                        throw sol::error("sky.set_aurora: a colour is \"#rrggbb\" or { r, g, b }");
                    const unsigned long v = std::strtoul(hex.c_str(), nullptr, 16);
                    out = glm::vec3(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f);
                } else if (o.is<sol::table>()) {
                    const sol::table t = o.as<sol::table>();
                    const float r = t.get_or(1, -1.0f), g = t.get_or(2, -1.0f), b = t.get_or(3, -1.0f);
                    if (!(r >= 0.0f && g >= 0.0f && b >= 0.0f)) throw sol::error("sky.set_aurora: a colour is \"#rrggbb\" or { r, g, b }");
                    out = glm::clamp(glm::vec3(r, g, b), 0.0f, 1.0f);
                }
            };
            auto num = [](const sol::table& t, const char* k, float lo, float hi, float& out) {
                const sol::optional<float> v = t[k];
                if (v && std::isfinite(*v)) out = std::clamp(*v, lo, hi);
            };
            AuroraState& a = g_Aurora;
            if (arg.is<double>()) {
                const double v = arg.as<double>();
                if (std::isfinite(v)) { a.target = std::clamp(static_cast<float>(v), 0.0f, 2.0f); a.rate = 0.0f; }
                return;
            }
            if (!arg.is<sol::table>()) throw sol::error("sky.set_aurora({ strength = ..., fade = ..., colors = {...} })");
            const sol::table t = arg.as<sol::table>();
            float strength = a.target, fade = 0.0f;
            num(t, "strength", 0.0f, 2.0f, strength);
            num(t, "fade", 0.0f, 3600.0f, fade);
            num(t, "speed", 0.0f, 20.0f, a.speed);
            num(t, "size", 0.1f, 10.0f, a.size);
            num(t, "direction", -3600.0f, 3600.0f, a.direction);
            num(t, "haze", 0.0f, 3.0f, a.haze);
            num(t, "light", 0.0f, 3.0f, a.light);
            const sol::optional<bool> night = t["night_only"];
            if (night) a.nightOnly = *night;
            float px = a.pixels > 0.0f ? a.pixels : 80.0f;
            num(t, "pixels", 8.0f, 512.0f, px);
            const sol::optional<std::string> style = t["style"];
            if (style) {
                if (*style == "smooth") a.pixels = 0.0f;
                else if (*style == "pixel") a.pixels = px;
                else throw sol::error("sky.set_aurora: style is \"pixel\" or \"smooth\"");
            } else if (a.pixels > 0.0f) {
                a.pixels = px;
            }
            const sol::optional<sol::table> colors = t["colors"];
            if (colors) { color((*colors)[1], a.low); color((*colors)[2], a.high); }
            a.target = strength;
            a.rate = fade > 0.0f ? std::max(std::fabs(a.target - a.current), 0.001f) / fade : 0.0f;
        };
        skyTable["get_aurora"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            const AuroraState& a = g_Aurora;
            auto hex = [](const glm::vec3& c) {
                char buf[8];
                std::snprintf(buf, sizeof(buf), "#%02x%02x%02x", static_cast<int>(std::lround(c.r * 255.0f)),
                              static_cast<int>(std::lround(c.g * 255.0f)), static_cast<int>(std::lround(c.b * 255.0f)));
                return std::string(buf);
            };
            return lv.create_table_with("strength", a.target, "shown", a.current,
                                        "colors", lv.create_table_with(1, hex(a.low), 2, hex(a.high)),
                                        "speed", a.speed, "size", a.size, "direction", a.direction,
                                        "night_only", a.nightOnly,
                                        "style", std::string(a.pixels > 0.0f ? "pixel" : "smooth"),
                                        "pixels", a.pixels > 0.0f ? a.pixels : 80.0f,
                                        "haze", a.haze, "light", a.light);
        };
        skyTable["get_stars"] = []() -> std::tuple<float, float, float> {
            return g_Skybox ? std::make_tuple(g_Skybox->starDensity, g_Skybox->starBrightness, g_Skybox->starSize) : std::make_tuple(0.0f, 0.0f, 0.0f);
        };
        // sky.set_moon_size(scale): the moon's size on screen, 1 = the usual (0.2 .. 8)
        skyTable["set_moon_size"] = [](float s) { if (g_LightingSystem) g_LightingSystem->moonScale = s; };
        skyTable["get_moon_size"] = []() { return g_LightingSystem ? g_LightingSystem->moonScale : 1.0f; };
        skyTable["set_moon_phase"] = [](int phase) { if (g_LightingSystem) g_LightingSystem->forcedMoonPhase = phase; };
        skyTable["get_moon_phase"] = []() { return g_LightingSystem ? g_LightingSystem->getMoonPhase() : 0; };
        skyTable["set_moon_textures"] = [](sol::table paths) {
            if (!g_LightingSystem) return;
            std::vector<std::string> pList;
            for (int i = 0; i < paths.size(); ++i) pList.push_back(paths[i + 1]);
            g_LightingSystem->setMoonPhaseTextures(pList);
        };
        skyTable["set_rain_intensity"] = [](float intensity) {
            if (g_LightingSystem) g_LightingSystem->weatherRainIntensity = glm::clamp(intensity, 0.0f, 1.0f);
        };
        skyTable["get_rain_intensity"] = []() { return g_LightingSystem ? g_LightingSystem->weatherRainIntensity : 0.0f; };
        skyTable["set_sun_color"] = [](float r, float g, float b) { if (g_LightingSystem) g_LightingSystem->setSunColor(r, g, b); };
        skyTable["set_ambient_color"] = [](float r, float g, float b) { if (g_LightingSystem) g_LightingSystem->setAmbientColor(r, g, b); };
        skyTable["set_fog_color"] = [](float r, float g, float b) { if (g_LightingSystem) g_LightingSystem->setFogColor(r, g, b); };
        // sky.clear_fog_color(): back to the fog the engine works out itself (after set_fog_color)
        skyTable["clear_fog_color"] = []() { if (g_LightingSystem) g_LightingSystem->setFogColor(-1.0f, -1.0f, -1.0f); };
        // ---- the game's own sky (see SkyLook in Skybox.h) -------------------------------------------------------
        // sky.set_palette({ zenith, mid, horizon, below }): the sky's colours from straight up down to the horizon ("#rrggbb" or
        //   {r,g,b}); fields left out keep what is set. Replaces the day/night sky and the fog's idea of it (so distant land melts
        //   into the same colours). sky.clear_palette() goes back to the normal sky.
        // sky.set_nebula({ strength = 0..1, colors = { a, b }, scale = 1, speed = 1 }): soft drifting nebula clouds. strength 0 = off.
        // sky.set_vortex({ strength = 0..1, direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up,
        //   size = degrees (its outer radius), colors = { arm, bright }, spin = 1 }): a black core with a bright rim and spiral arms.
        // None of it is saved: mods set it again when a world loads (and per dimension: see the skycolors mod).
        auto skyColor3 = [](const sol::object& o, glm::vec3& out, const char* fn) {
            if (o.is<std::string>()) {
                std::string hex = o.as<std::string>();
                if (!hex.empty() && hex[0] == '#') hex = hex.substr(1);
                if (hex.size() != 6 || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos)
                    throw sol::error(std::string(fn) + ": a colour is \"#rrggbb\" or { r, g, b }");
                const unsigned long v = std::strtoul(hex.c_str(), nullptr, 16);
                out = glm::vec3(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f);
            } else if (o.is<sol::table>()) {
                const sol::table t = o.as<sol::table>();
                const float r = t.get_or(1, -1.0f), g = t.get_or(2, -1.0f), b = t.get_or(3, -1.0f);
                if (!(r >= 0.0f && g >= 0.0f && b >= 0.0f)) throw sol::error(std::string(fn) + ": a colour is \"#rrggbb\" or { r, g, b }");
                out = glm::clamp(glm::vec3(r, g, b), 0.0f, 1.0f);
            }
        };
        auto skyNum = [](const sol::table& t, const char* k, float lo, float hi, float& out) {
            const sol::optional<float> v = t[k];
            if (v && std::isfinite(*v)) out = std::clamp(*v, lo, hi);
        };
        skyTable["set_palette"] = [skyColor3](sol::table t) {
            SkyLook& k = g_SkyLook;
            k.palette = true;
            if (sol::object o = t["zenith"]; o.valid()) skyColor3(o, k.zenith, "sky.set_palette");
            if (sol::object o = t["mid"]; o.valid()) skyColor3(o, k.mid, "sky.set_palette");
            if (sol::object o = t["horizon"]; o.valid()) skyColor3(o, k.horizon, "sky.set_palette");
            if (sol::object o = t["below"]; o.valid()) skyColor3(o, k.below, "sky.set_palette");
        };
        skyTable["clear_palette"] = []() { g_SkyLook.palette = false; };
        skyTable["set_nebula"] = [skyColor3, skyNum](sol::object arg) {
            SkyLook& k = g_SkyLook;
            if (arg.is<double>()) { k.nebula = std::clamp(static_cast<float>(arg.as<double>()), 0.0f, 2.0f); return; }
            if (!arg.is<sol::table>()) throw sol::error("sky.set_nebula({ strength = ..., colors = { a, b } })");
            const sol::table t = arg.as<sol::table>();
            skyNum(t, "strength", 0.0f, 2.0f, k.nebula);
            skyNum(t, "scale", 0.2f, 8.0f, k.nebulaScale);
            skyNum(t, "speed", 0.0f, 20.0f, k.nebulaSpeed);
            if (sol::optional<sol::table> c = t["colors"]) {
                if (sol::object a = (*c)[1]; a.valid()) skyColor3(a, k.nebulaA, "sky.set_nebula");
                if (sol::object b = (*c)[2]; b.valid()) skyColor3(b, k.nebulaB, "sky.set_nebula");
            }
        };
        skyTable["set_vortex"] = [skyColor3, skyNum](sol::object arg) {
            SkyLook& k = g_SkyLook;
            if (arg.is<double>()) { k.vortex = std::clamp(static_cast<float>(arg.as<double>()), 0.0f, 1.5f); return; }
            if (!arg.is<sol::table>()) throw sol::error("sky.set_vortex({ strength = ..., direction = ..., size = ... })");
            const sol::table t = arg.as<sol::table>();
            skyNum(t, "strength", 0.0f, 1.5f, k.vortex);
            skyNum(t, "spin", -10.0f, 10.0f, k.vortexSpin);
            float sizeDeg = glm::degrees(k.vortexSize);
            skyNum(t, "size", 2.0f, 80.0f, sizeDeg);
            k.vortexSize = glm::radians(sizeDeg);
            if (t["direction"].valid() || t["elevation"].valid()) {
                float compass = 0.0f, elev = 35.0f;
                skyNum(t, "direction", -3600.0f, 3600.0f, compass);
                skyNum(t, "elevation", -89.0f, 89.0f, elev);
                const float az = glm::radians(compass), el = glm::radians(elev);
                // 0 = north (-z), 90 = east (+x)
                k.vortexDir = glm::normalize(glm::vec3(std::sin(az) * std::cos(el), std::sin(el), -std::cos(az) * std::cos(el)));
            }
            if (sol::optional<sol::table> c = t["colors"]) {
                if (sol::object a = (*c)[1]; a.valid()) skyColor3(a, k.vortexA, "sky.set_vortex");
                if (sol::object b = (*c)[2]; b.valid()) skyColor3(b, k.vortexB, "sky.set_vortex");
            }
        };
        // sky.set_layer(id, def): a PICTURE in the sky, drawn over the sky and under the world (so mods can paint their own moons,
        //   planets, vortexes, a whole sky). Calling it again with the same id changes that layer (fields left out keep what is set).
        //   texture   = "textures/x.png" (found like any mod picture; required the first time)
        //   mode      = "sprite" (default: a picture of a set size in one place) or "dome" (an equirectangular picture wrapped round
        //               the whole sky: left edge = north, width = 360 degrees, top = straight up)
        //   direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up   (sprite)
        //   size      = the sprite's width in degrees (default 24); aspect = width / height (default: the picture's)
        //   rotation  = degrees, spin = degrees per second (a dome turns round the sky)
        //   color     = tint ("#rrggbb" or {r,g,b}), strength = brightness (default 1)
        //   blend     = "add" (default: adds light, good for glows, stars, nebulae) or "alpha" (normal transparency: planets, silhouettes)
        //   pulse     = how much the brightness breathes (0..1), pulse_speed = radians per second
        //   frame_time = seconds per frame for a vertical strip of square frames (0 = first frame only)
        //   order     = drawing order, lowest first (default 0)
        // sky.remove_layer(id), sky.clear_layers(), sky.get_layers() -> { id, ... }. Not saved: mods set them again when a world loads.
        skyTable["set_layer"] = [skyColor3, skyNum](const std::string& id, sol::table t) {
            if (id.empty()) throw sol::error("sky.set_layer(id, { texture = ... }): the id can't be empty");
            SkyLayer* L = nullptr;
            for (SkyLayer& l : g_SkyLayers) if (l.id == id) L = &l;
            if (!L) { g_SkyLayers.push_back(SkyLayer{}); L = &g_SkyLayers.back(); L->id = id; L->size = glm::radians(24.0f); }
            if (g_SkyLayers.size() > 32) { g_SkyLayers.pop_back(); throw sol::error("sky.set_layer: at most 32 layers"); }
            if (sol::optional<std::string> tex = t["texture"]) {
                const std::string file = findTextureFile(*tex);
                if (file.empty()) throw sol::error("sky.set_layer: picture '" + *tex + "' not found (put it in the mod's textures/ folder)");
                int w = 0, h = 0, n = 0;
                stbi_set_flip_vertically_on_load(false);
                unsigned char* px = stbi_load(file.c_str(), &w, &h, &n, 4);
                if (!px) throw sol::error("sky.set_layer: can't read picture '" + *tex + "'");
                L->tex = std::make_unique<rhi::Texture2D>();   // (a new picture replaces the old one)
                L->tex->uploadRGBA8(w, h, px, rhi::Filter::Linear, rhi::Wrap::RepeatU);
                stbi_image_free(px);
                L->texW = w; L->texH = h;
                L->frames = (h > w && h % w == 0) ? h / w : 1;
                L->aspect = static_cast<float>(w) / static_cast<float>(h / L->frames);
            }
            if (!L->tex) { g_SkyLayers.erase(std::remove_if(g_SkyLayers.begin(), g_SkyLayers.end(), [&](const SkyLayer& l) { return l.id == id; }), g_SkyLayers.end());
                           throw sol::error("sky.set_layer: the first call for a layer needs a texture"); }
            if (sol::optional<std::string> m = t["mode"]) {
                if (*m == "dome") L->dome = true; else if (*m == "sprite") L->dome = false;
                else throw sol::error("sky.set_layer: mode is \"sprite\" or \"dome\"");
            }
            if (sol::optional<std::string> b = t["blend"]) {
                if (*b == "add") L->blend = 0; else if (*b == "alpha") L->blend = 1;
                else throw sol::error("sky.set_layer: blend is \"add\" or \"alpha\"");
            }
            if (t["direction"].valid() || t["elevation"].valid()) {
                float compass = 0.0f, elev = 35.0f;
                skyNum(t, "direction", -3600.0f, 3600.0f, compass);
                skyNum(t, "elevation", -89.0f, 89.0f, elev);
                const float az = glm::radians(compass), el = glm::radians(elev);
                L->dir = glm::normalize(glm::vec3(std::sin(az) * std::cos(el), std::sin(el), -std::cos(az) * std::cos(el)));
            }
            { float sizeDeg = glm::degrees(L->size); skyNum(t, "size", 0.5f, 170.0f, sizeDeg); L->size = glm::radians(sizeDeg); }
            skyNum(t, "aspect", 0.05f, 20.0f, L->aspect);
            skyNum(t, "rotation", -36000.0f, 36000.0f, L->rotation);
            skyNum(t, "spin", -3600.0f, 3600.0f, L->spin);
            skyNum(t, "strength", 0.0f, 10.0f, L->strength);
            skyNum(t, "pulse", 0.0f, 1.0f, L->pulse);
            skyNum(t, "pulse_speed", 0.0f, 100.0f, L->pulseSpeed);
            skyNum(t, "frame_time", 0.0f, 3600.0f, L->frameTime);
            float ord = static_cast<float>(L->order); skyNum(t, "order", -1000.0f, 1000.0f, ord); L->order = static_cast<int>(ord);
            if (sol::object c = t["color"]; c.valid()) skyColor3(c, L->color, "sky.set_layer");
        };
        skyTable["remove_layer"] = [](const std::string& id) {
            for (auto it = g_SkyLayers.begin(); it != g_SkyLayers.end(); ++it)
                if (it->id == id) { g_SkyLayers.erase(it); return; }
        };
        skyTable["clear_layers"] = []() {
            g_SkyLayers.clear();
        };
        skyTable["get_layers"] = [](sol::this_state ts) {
            sol::state_view lv(ts); sol::table out = lv.create_table();
            for (const SkyLayer& l : g_SkyLayers) out.add(l.id);
            return out;
        };
        skyTable["set_sun_intensity"] = [](float intensity) { if (g_LightingSystem) g_LightingSystem->setSunIntensity(intensity); };
        skyTable["set_ambient_intensity"] = [](float intensity) { if (g_LightingSystem) g_LightingSystem->setAmbientIntensity(intensity); };
        skyTable["reset"] = []() { if (g_LightingSystem) g_LightingSystem->resetToDefaults(); };
        // ---- Weather effects (drawn by WeatherEffects; DECIDED by Lua, see mods/weather) ----
        // sky.set_precipitation{ type = "rain"|"snow"|any, intensity = 0..1, fall_speed, size,
        //     length, sway, wind_x, wind_z, color = {r,g,b,a}, texture = "ash.png", radius,
        //     height, max_particles, streaks = bool, sheets = bool, tile }
        //   sheets = true (with a texture): a standing picture in every column round the camera, sliding down
        //   `type` starts from that preset; other fields change only what you give, so
        //   sky.set_precipitation{ intensity = 0.3 } just thins out the current rain.
        //   other = { type = "snow", ... } and column = function(x, z, y) return type end: two kinds at once,
        //   each column (y = its top) getting the type the function names, or nothing for nil / false.
        skyTable["set_precipitation"] = [](sol::table t, sol::this_state ts) {
            static std::unordered_map<std::string, GLuint> textures;
            const auto read = [](PrecipitationSettings p, const sol::table& t) {
            sol::optional<std::string> type = t["type"];
            if (type) {
                const float keep = p.intensity;
                if (*type != p.type) p = WeatherEffects::preset(*type);
                p.intensity = keep;
            }
            p.intensity = t.get_or("intensity", p.intensity);
            p.fallSpeed = t.get_or("fall_speed", p.fallSpeed);
            p.size = t.get_or("size", p.size);
            p.length = t.get_or("length", p.length);
            p.sway = t.get_or("sway", p.sway);
            p.wind.x = t.get_or("wind_x", p.wind.x);
            p.wind.y = t.get_or("wind_z", p.wind.y);
            p.radius = t.get_or("radius", p.radius);
            p.height = t.get_or("height", p.height);
            p.maxParticles = t.get_or("max_particles", p.maxParticles);
            p.streaks = t.get_or("streaks", p.streaks);
            p.sheets = t.get_or("sheets", p.sheets);
            p.tile = t.get_or("tile", p.tile);
            sol::optional<sol::table> color = t["color"];
            if (color) {
                p.color = glm::vec4(color->get_or(1, p.color.r), color->get_or(2, p.color.g),
                                    color->get_or(3, p.color.b), color->get_or(4, p.color.a));
            }
            sol::optional<std::string> tex = t["texture"];
            if (tex) {
                if (tex->empty()) p.texture = 0;
                else {
                    auto it = textures.find(*tex);
                    if (it == textures.end()) it = textures.emplace(*tex, loadStandardTexture(*tex)).first;
                    p.texture = it->second;
                }
            }
            return p;
            };
            g_Weather.setPrecipitation(read(g_Weather.precipitation(), t));
            if (sol::optional<sol::table> other = t["other"]) g_Weather.setOther(read(g_Weather.other(), *other));
            const sol::object column = t["column"];
            if (column.valid() && column != sol::lua_nil) {
                sol::state_view lv(ts);
                lv["__bs_precip_column"] = column.get_type() == sol::type::function ? column : sol::make_object(lv, false);
            }
        };
        // sky.set_celestial(v): how much of the sun, moon and stars shows (1 all, 0 none): bad weather hides them
        skyTable["set_celestial"] = [](float v) { g_Weather.setCelestial(v); };
        // sky.get_precipitation() -> { type, intensity }
        skyTable["get_precipitation"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            t["type"] = g_Weather.precipitation().type;
            t["intensity"] = g_Weather.precipitation().intensity;
            return t;
        };
        // sky.set_sky_tint(r, g, b, a): colour laid over the sky (a = 0 off, 1 = all that colour)
        skyTable["set_sky_tint"] = [](float r, float g, float b, float a) {
            g_Weather.setSkyTint(glm::vec4(r, g, b, glm::clamp(a, 0.0f, 1.0f)));
        };
        // sky.set_light(level): sunlight on the world, 1 = normal, 0.5 = stormy, 0 = black
        skyTable["set_light"] = [](float level) { g_Weather.setLight(level); };
        skyTable["get_light"] = []() { return g_Weather.light(); };
        // sky.flash(strength 0..1, seconds): a lightning flash
        skyTable["flash"] = [](float strength, sol::optional<float> seconds) {
            const auto it = g_Settings.find("lightning_flashes");            // (the player may turn flashing off)
            if (it != g_Settings.end() && it->second == "0") return;
            g_Weather.flash(strength, seconds.value_or(0.35f));
        };
        // sky.lightning_bolt(x, z [, top_y [, seconds]]): a bolt from the clouds (or top_y) down to
        // the ground at x, z, flickering for `seconds` (0.45). Only drawn: no fire, no damage (mods
        // decide that on the server). Pair it with sky.flash for the light.
        skyTable["lightning_bolt"] = [](float x, float z, sol::optional<float> topY, sol::optional<float> seconds) {
            if (!std::isfinite(x) || !std::isfinite(z)) return false;
            float ground = g_PlayerPosition.y;
            if (g_WorldInstance) {
                const int g = g_WorldInstance->groundHeightAt(static_cast<int>(std::floor(x)), static_cast<int>(std::floor(z)));
                if (g >= 0) ground = static_cast<float>(g);
            }
            float top = topY.value_or(g_Clouds ? g_Clouds->settings().height : ground + 80.0f);
            if (!std::isfinite(top)) return false;
            top = std::max(top, ground + 20.0f);
            g_Weather.strike(glm::vec3(x, top, z), glm::vec3(x, ground, z), seconds.value_or(0.45f));
            return true;
        };

        // Moving lights (not tied to a block): sky.add_light(x, y, z, r, g, b, radius, intensity) -> id,
        // sky.move_light(id, x, y, z [, r, g, b, radius, intensity]), sky.remove_light(id).
        // Up to 16 show at once. For lights that stay put, use a block with `light` instead.
        skyTable["add_light"] = [](float x, float y, float z, float r, float g, float b, float radius, float intensity) {
            return g_LightingSystem ? g_LightingSystem->addPointLight(glm::vec3(x, y, z), glm::vec3(r, g, b), radius, intensity) : -1;
        };
        skyTable["move_light"] = [](int id, float x, float y, float z, sol::optional<float> r, sol::optional<float> g,
                                    sol::optional<float> b, sol::optional<float> radius, sol::optional<float> intensity) {
            if (!g_LightingSystem) return;
            const auto& all = g_LightingSystem->getPointLights();
            if (id < 0 || id >= static_cast<int>(all.size()) || !all[id].active) return;
            const PointLight& cur = all[id];
            g_LightingSystem->updatePointLight(id, glm::vec3(x, y, z),
                glm::vec3(r.value_or(cur.color.x), g.value_or(cur.color.y), b.value_or(cur.color.z)),
                radius.value_or(cur.radius), intensity.value_or(cur.intensity));
        };
        skyTable["remove_light"] = [](int id) { if (g_LightingSystem) g_LightingSystem->removePointLight(id); };
        // sky.set_bloom(strength [, threshold])  or  sky.set_bloom{ strength = 0.6, threshold = 0.75, up_weight = 0.8, ... }:
        // how much bright things glow (default 0.6, 0..2) and how bright they must be (0..1, default 0.75) - when the
        // player has Bloom on (Settings; their Bloom Amount slider multiplies the strength). The table can change every
        // other number of the look too (all with defaults and ranges: mods/base/bloom.lua); only the fields you give
        // change; out-of-range values are clamped, NaN is ignored, unknown fields are reported once on the console.
        // sky.get_bloom() -> on, strength, threshold   sky.get_bloom_params() -> table of everything
        // sky.reset_bloom() -> the engine's defaults
        skyTable["set_bloom"] = [](sol::object arg, sol::optional<float> threshold) {
            auto num = [](const sol::object& o, float lo, float hi, float& out) {
                if (o.is<double>() && std::isfinite(o.as<double>())) out = std::clamp(o.as<float>(), lo, hi);
            };
            if (arg.is<double>()) {
                num(arg, 0.0f, 2.0f, g_BloomStrength);
                if (threshold && std::isfinite(*threshold)) g_BloomThreshold = std::clamp(*threshold, 0.0f, 0.99f);
                return;
            }
            if (!arg.is<sol::table>()) return;
            for (const auto& kv : arg.as<sol::table>()) {
                if (!kv.first.is<std::string>()) continue;
                const std::string k = kv.first.as<std::string>();
                if (k == "strength") { num(kv.second, 0.0f, 2.0f, g_BloomStrength); continue; }
                if (k == "threshold") { num(kv.second, 0.0f, 0.99f, g_BloomThreshold); continue; }
                if (k == "tint") {
                    if (!kv.second.is<sol::table>()) continue;
                    sol::table c = kv.second.as<sol::table>();
                    sol::optional<float> r = c[1], g = c[2], b = c[3];
                    if (!r) { r = c["r"]; g = c["g"]; b = c["b"]; }
                    if (r && g && b && std::isfinite(*r + *g + *b))
                        g_BloomParams.tint = glm::vec3(std::clamp(*r, 0.0f, 2.0f), std::clamp(*g, 0.0f, 2.0f), std::clamp(*b, 0.0f, 2.0f));
                    continue;
                }
                bool known = false;
                for (const auto& f : bloomFields()) {
                    if (k != f.name) continue;
                    known = true;
                    num(kv.second, f.lo, f.hi, g_BloomParams.*(f.member));
                    break;
                }
                if (!known) std::cerr << "[Sky] bloom: unknown field '" << k << "' (see mods/base/bloom.lua)" << std::endl;
            }
        };
        skyTable["get_bloom_params"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            t["strength"] = g_BloomStrength;
            t["threshold"] = g_BloomThreshold;
            for (const auto& f : bloomFields()) t[f.name] = g_BloomParams.*(f.member);
            sol::table c = lv.create_table();
            c[1] = g_BloomParams.tint.r; c[2] = g_BloomParams.tint.g; c[3] = g_BloomParams.tint.b;
            t["tint"] = c;
            return t;
        };
        skyTable["reset_bloom"] = []() { g_BloomParams = BloomParams{}; g_BloomStrength = 0.6f; g_BloomThreshold = 0.75f; };
        // sky.set_sun_shafts(strength): how much the air glows where sunlight gets through
        // (0 = none, default 0.5, up to 2) - when the player's lighting quality is High
        // sky.set_sun_shafts(strength)  or  sky.set_sun_shafts{ strength = 0.5, steps = 16, ... }: the number is how much
        // the air glows; the table can also change every other number of the look (all of them, with defaults and ranges,
        // are listed in mods/base/sunshafts.lua). Only the fields you give change. Numbers outside the range are
        // clamped, NaN is ignored, an unknown field is reported once on the console.
        // sky.get_sun_shafts() -> table of everything; sky.reset_sun_shafts() -> the engine's defaults.
        skyTable["set_sun_shafts"] = [](sol::object arg) {
            if (arg.is<double>()) {
                const double v = arg.as<double>();
                if (std::isfinite(v)) g_SunShaftStrength = std::clamp(static_cast<float>(v), 0.0f, 2.0f);
                return;
            }
            if (!arg.is<sol::table>()) return;
            sol::table t = arg.as<sol::table>();
            auto readVec3 = [](const sol::object& o, float lo, float hi, glm::vec3& out) {
                if (!o.is<sol::table>()) return;
                sol::table c = o.as<sol::table>();
                sol::optional<float> r = c[1], g = c[2], b = c[3];
                if (!r) { r = c["r"]; g = c["g"]; b = c["b"]; }
                if (r && g && b && std::isfinite(*r + *g + *b))
                    out = glm::vec3(std::clamp(*r, lo, hi), std::clamp(*g, lo, hi), std::clamp(*b, lo, hi));
            };
            for (const auto& kv : t) {
                if (!kv.first.is<std::string>()) continue;
                const std::string k = kv.first.as<std::string>();
                if (k == "strength") {
                    if (kv.second.is<double>() && std::isfinite(kv.second.as<double>()))
                        g_SunShaftStrength = std::clamp(kv.second.as<float>(), 0.0f, 2.0f);
                    continue;
                }
                if (k == "water_color") { readVec3(kv.second, 0.0f, 1.0f, g_SunShaftParams.waterColor); continue; }
                if (k == "water_absorb") { readVec3(kv.second, 0.0f, 4.0f, g_SunShaftParams.waterAbsorb); continue; }
                bool known = false;
                for (const auto& f : sunShaftFields()) {
                    if (k != f.name) continue;
                    known = true;
                    if (kv.second.is<double>() && std::isfinite(kv.second.as<double>()))
                        g_SunShaftParams.*(f.member) = std::clamp(kv.second.as<float>(), f.lo, f.hi);
                    break;
                }
                if (!known) std::cerr << "[Sky] sun shafts: unknown field '" << k << "' (see mods/base/sunshafts.lua)" << std::endl;
            }
        };
        skyTable["get_sun_shafts"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            t["strength"] = g_SunShaftStrength;
            for (const auto& f : sunShaftFields()) t[f.name] = g_SunShaftParams.*(f.member);
            auto vec = [&](const glm::vec3& v) { sol::table c = lv.create_table(); c[1] = v.r; c[2] = v.g; c[3] = v.b; return c; };
            t["water_color"] = vec(g_SunShaftParams.waterColor);
            t["water_absorb"] = vec(g_SunShaftParams.waterAbsorb);
            return t;
        };
        skyTable["reset_sun_shafts"] = []() { g_SunShaftParams = SunShaftParams{}; g_SunShaftStrength = 0.8f; };
        // sky.set_light_wells{ strength = 1, wells = { {x=, y=, z=, radius=8, length=70, dir={dx,dy,dz}, phase=0, intensity=1}, ... },
        //                      gain = ..., ... }: volumetric shafts of coloured light that fall from a point (LightWells.h) -
        // a ceiling lens, a stained-glass window. Up to 12 wells; the list has to be refreshed at least every 3 seconds or the
        // beams switch off by themselves. Only the fields you give change (the look numbers are listed in mods/base/lightwells.lua).
        // sky.get_light_wells() -> table (strength, count, every look number); sky.clear_light_wells(); sky.reset_light_wells().
        skyTable["set_light_wells"] = [](sol::object arg) {
            if (!arg.is<sol::table>()) return;
            sol::table t = arg.as<sol::table>();
            auto num = [](const sol::object& o, float def) {
                return (o.is<double>() && std::isfinite(o.as<double>())) ? static_cast<float>(o.as<double>()) : def;
            };
            for (const auto& kv : t) {
                if (!kv.first.is<std::string>()) continue;
                const std::string k = kv.first.as<std::string>();
                if (k == "wells") continue;
                if (k == "strength") { g_LightWells.params.strength = std::clamp(num(kv.second, 1.0f), 0.0f, 3.0f); continue; }
                auto readVec3 = [&](glm::vec3& out) {
                    if (!kv.second.is<sol::table>()) return;
                    sol::table c = kv.second.as<sol::table>();
                    sol::optional<float> r = c[1], g = c[2], b = c[3];
                    if (r && g && b && std::isfinite(*r + *g + *b)) out = glm::vec3(std::clamp(*r, 0.0f, 2.0f), std::clamp(*g, 0.0f, 2.0f), std::clamp(*b, 0.0f, 2.0f));
                };
                if (k == "core_color") { readVec3(g_LightWells.params.coreColor); continue; }
                if (k == "mid_color") { readVec3(g_LightWells.params.midColor); continue; }
                if (k == "rim_color") { readVec3(g_LightWells.params.rimColor); continue; }
                bool known = false;
                for (const auto& f : lightWellFields()) {
                    if (k != f.name) continue;
                    known = true;
                    if (kv.second.is<double>() && std::isfinite(kv.second.as<double>()))
                        g_LightWells.params.*(f.member) = std::clamp(kv.second.as<float>(), f.lo, f.hi);
                    break;
                }
                if (!known) std::cerr << "[Sky] light wells: unknown field '" << k << "' (see mods/base/lightwells.lua)" << std::endl;
            }
            sol::object wl = t["wells"];
            if (wl.is<sol::table>()) {
                std::vector<LightWell> list;
                sol::table wt = wl.as<sol::table>();
                for (size_t i = 1; i <= wt.size() && list.size() < static_cast<size_t>(LightWells::kMax); ++i) {
                    sol::object o = wt[i];
                    if (!o.is<sol::table>()) continue;
                    sol::table w = o.as<sol::table>();
                    LightWell lw;
                    lw.pos = glm::vec3(num(w["x"], 0.0f), num(w["y"], 0.0f), num(w["z"], 0.0f));
                    lw.radius = std::clamp(num(w["radius"], 8.0f), 0.5f, 64.0f);
                    lw.length = std::clamp(num(w["length"], 70.0f), 1.0f, 400.0f);
                    lw.phase = num(w["phase"], 0.0f);
                    lw.intensity = std::clamp(num(w["intensity"], 1.0f), 0.0f, 4.0f);
                    sol::object dv = w["dir"];
                    if (dv.is<sol::table>()) {
                        sol::table d = dv.as<sol::table>();
                        lw.dir = glm::vec3(num(d[1], 0.0f), num(d[2], -1.0f), num(d[3], 0.0f));
                    }
                    list.push_back(lw);
                }
                g_LightWells.set(std::move(list), glfwGetTime());
            }
        };
        skyTable["clear_light_wells"] = []() { g_LightWells.clear(); };
        skyTable["reset_light_wells"] = []() { g_LightWells.params = LightWellParams{}; };
        skyTable["get_light_wells"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            t["strength"] = g_LightWells.params.strength;
            t["count"] = static_cast<int>(g_LightWells.wells().size());
            for (const auto& f : lightWellFields()) t[f.name] = g_LightWells.params.*(f.member);
            return t;
        };
        skyTable["get_bloom"] = []() {
            return std::make_tuple(g_BloomOn && g_GpuCaps.bloom, g_BloomStrength, g_BloomThreshold);
        };

        // ---- Spotlights (Spotlights.h): stage lights with beams, gobos and traced shadows ----
        // lights.add_spot{ x, y, z, pan, tilt, color, dimmer, intensity, angle, softness, range,
        //                  beam, strobe, gobo, gobo_rotation, gobo_spin, shadows } -> id
        // lights.set(id, { ...any of those... }), lights.get(id) -> table, lights.aim(id, x, y, z),
        // lights.remove(id), lights.list() -> ids, lights.clear(), lights.set_haze(amount [, color]),
        // lights.get_haze() -> amount, color
        {
            sol::table lightsTable = lua.create_named_table("lights");
            auto colorFrom = [](const sol::object& o, glm::vec3 fallback) {
                if (o.get_type() == sol::type::string) {
                    std::string h = o.as<std::string>();
                    if (!h.empty() && h[0] == '#') h.erase(0, 1);
                    unsigned v = 0;
                    if (h.size() == 6 && std::sscanf(h.c_str(), "%6x", &v) == 1)
                        return glm::vec3(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f);
                } else if (o.get_type() == sol::type::table) {
                    sol::table t = o.as<sol::table>();
                    glm::vec3 c(t.get_or(1, fallback.r), t.get_or(2, fallback.g), t.get_or(3, fallback.b));
                    if (c.r > 1.0f || c.g > 1.0f || c.b > 1.0f) c /= 255.0f;   // 0..255 works too
                    return glm::clamp(c, glm::vec3(0.0f), glm::vec3(1.0f));
                }
                return fallback;
            };
            auto apply = [colorFrom](SpotLight& s, const sol::table& t) {
                auto num = [&](const char* k, float& v) { sol::object o = t[k]; if (o.get_type() == sol::type::number) v = o.as<float>(); };
                num("x", s.position.x); num("y", s.position.y); num("z", s.position.z);
                num("pan", s.pan); num("tilt", s.tilt);
                num("dimmer", s.dimmer); num("intensity", s.intensity);
                num("angle", s.angle); num("softness", s.softness); num("range", s.range);
                num("beam", s.beam); num("strobe", s.strobe);
                num("gobo_rotation", s.goboRotation); num("gobo_spin", s.goboSpin);
                s.color = colorFrom(t["color"], s.color);
                sol::object sh = t["shadows"];
                if (sh.get_type() == sol::type::boolean) s.shadows = sh.as<bool>();
                sol::object g = t["gobo"];
                if (g.get_type() == sol::type::string) {
                    const std::string name = g.as<std::string>();
                    s.gobo = name.empty() ? -1 : loadTextureToLayer(name);   // a picture: white lets light through
                } else if (g.get_type() == sol::type::boolean && !g.as<bool>()) {
                    s.gobo = -1;
                }
                s.dimmer = std::clamp(s.dimmer, 0.0f, 1.0f);
                s.intensity = std::max(0.0f, s.intensity);
                s.angle = std::clamp(s.angle, 1.0f, 170.0f);
                s.softness = std::clamp(s.softness, 0.0f, 1.0f);
                s.range = std::clamp(s.range, 0.0f, 256.0f);
                s.beam = std::max(0.0f, s.beam);
                s.strobe = std::clamp(s.strobe, 0.0f, 30.0f);
                s.tilt = std::clamp(s.tilt, -90.0f, 90.0f);
            };
            lightsTable["add_spot"] = [apply](sol::table t) {
                SpotLight s;
                apply(s, t);
                return g_Spotlights.add(s);
            };
            lightsTable["set"] = [apply](int id, sol::table t) {
                SpotLight* s = g_Spotlights.get(id);
                if (!s) return false;
                apply(*s, t);
                return true;
            };
            lightsTable["get"] = [](int id, sol::this_state ts) -> sol::object {
                sol::state_view lv(ts);
                SpotLight* s = g_Spotlights.get(id);
                if (!s) return sol::make_object(lv, sol::lua_nil);
                char hex[8];
                std::snprintf(hex, sizeof(hex), "#%02x%02x%02x", static_cast<int>(s->color.r * 255 + 0.5f),
                              static_cast<int>(s->color.g * 255 + 0.5f), static_cast<int>(s->color.b * 255 + 0.5f));
                sol::table t = lv.create_table();
                t["x"] = s->position.x; t["y"] = s->position.y; t["z"] = s->position.z;
                t["pan"] = s->pan; t["tilt"] = s->tilt; t["color"] = std::string(hex);
                t["dimmer"] = s->dimmer; t["intensity"] = s->intensity; t["angle"] = s->angle;
                t["softness"] = s->softness; t["range"] = s->range; t["beam"] = s->beam; t["strobe"] = s->strobe;
                t["gobo_rotation"] = s->goboRotation; t["gobo_spin"] = s->goboSpin; t["shadows"] = s->shadows;
                t["has_gobo"] = s->gobo >= 0;
                return sol::make_object(lv, t);
            };
            // lights.aim(id, x, y, z): pan and tilt to point at that spot
            lightsTable["aim"] = [](int id, float x, float y, float z) {
                SpotLight* s = g_Spotlights.get(id);
                if (!s) return false;
                const glm::vec3 d = glm::vec3(x, y, z) - s->position;
                const float flat = std::sqrt(d.x * d.x + d.z * d.z);
                if (flat < 1e-4f && std::fabs(d.y) < 1e-4f) return false;
                s->pan = glm::degrees(std::atan2(d.x, -d.z));
                s->tilt = glm::degrees(std::atan2(d.y, flat));
                return true;
            };
            lightsTable["remove"] = [](int id) { return g_Spotlights.remove(id); };
            lightsTable["list"] = []() { return sol::as_table(g_Spotlights.ids()); };
            lightsTable["clear"] = []() { for (int id : g_Spotlights.ids()) g_Spotlights.remove(id); };
            lightsTable["set_haze"] = [colorFrom](float amount, sol::optional<sol::object> color) {
                g_Spotlights.haze = std::clamp(amount, 0.0f, 4.0f);
                if (color) g_Spotlights.hazeColor = colorFrom(*color, g_Spotlights.hazeColor);
            };
            // lights.get_quality() -> "off" | "low" | "high": the player's lighting setting (traced
            // shadows), so a mod can go easy on lights where it's off
            lightsTable["get_quality"] = []() {
                return std::string(g_LightQuality >= 2 ? "high" : g_LightQuality == 1 ? "low" : "off");
            };
            lightsTable["get_haze"] = []() {
                char hex[8];
                const glm::vec3 c = g_Spotlights.hazeColor;
                std::snprintf(hex, sizeof(hex), "#%02x%02x%02x", static_cast<int>(c.r * 255 + 0.5f),
                              static_cast<int>(c.g * 255 + 0.5f), static_cast<int>(c.b * 255 + 0.5f));
                return std::make_tuple(g_Spotlights.haze, std::string(hex));
            };
        }

        // ---- Block light look (Light.h) ----
        // sky.set_min_light(v): the darkest anything gets, 0..1 (default 0.02; 0 = pitch black caves)
        skyTable["set_min_light"] = [](float v) { g_LightSettings.minLight = std::max(0.0f, std::min(1.0f, v)); };
        // sky.set_brightness(v): 0 = moody, 1 = bright, like Minecraft's brightness slider (default 0.35)
        skyTable["set_brightness"] = [](float v) { g_LightSettings.brightness = std::max(0.0f, std::min(1.0f, v)); };
        // sky.set_block_light_strength(v): how strong torches and other light sources are (default 1)
        skyTable["set_block_light_strength"] = [](float v) { g_LightSettings.blockLightScale = std::max(0.0f, v); };
        // sky.set_held_light(on): holding a light source lights up around the player (default on)
        skyTable["set_held_light"] = [](bool on) { g_LightSettings.heldLight = on; };

        auto cloudTable = lua.create_named_table("clouds");
        cloudTable["set_color"] = [](float r, float g, float b) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.color = glm::vec3(r, g, b); g_Clouds->setSettings(s);
        };
        cloudTable["set_night_color"] = [](float r, float g, float b) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.nightColor = glm::vec3(r, g, b); g_Clouds->setSettings(s);
        };
        cloudTable["set_height"] = [](float y) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.height = y; g_Clouds->setSettings(s);
        };
        cloudTable["set_thickness"] = [](float t) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.thickness = t; g_Clouds->setSettings(s);
        };
        cloudTable["set_cell_size"] = [](float c) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.cellSize = c; g_Clouds->setSettings(s);
        };
        cloudTable["set_threshold"] = [](float t) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.threshold = t; g_Clouds->setSettings(s);
        };
        cloudTable["set_scroll_speed"] = [](float v) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.scrollSpeed = v; g_Clouds->setSettings(s);
        };
        cloudTable["set_texture"] = [](const std::string& path) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings(); s.texturePath = path; g_Clouds->setSettings(s);
        };
        // ---- Cloud looks are data, registered here by Lua (mods/base/clouds.lua has the engine's classic six) ----
        // clouds.register_look(name, { threshold, clump, darken, thickness, height, speed, cell_size, opacity,
        //     fade_start, fade_end, color = {r,g,b} | "#rrggbb", night_color = ... }): a named look clouds.set_weather(name, seconds)
        //     fades to. Only the fields you give change (threshold: higher = fewer clouds, above 1 = none; below 0 = one solid mass).
        //     Registering a name again replaces it.
        //     speed = a FACTOR on the drift speed for this look (1 = the base speed; storms 1.5). The base speed is
        //     clouds.set_scroll_speed(blocksPerSecond) / clouds.set{ scroll_speed = } and is never changed by weather.
        //     (A look's scroll_speed is ignored: use speed.)
        // clouds.get_look(name) -> table or nil; clouds.looks() -> sorted list of names
        // clouds.set{ ...the same fields... }: change the clouds now (no fade). clouds.get() -> the clouds as they are now.
        auto readColor = [](const sol::object& o) -> std::optional<glm::vec3> {
            if (o.is<sol::table>()) {
                sol::table t = o.as<sol::table>();
                sol::optional<float> r = t[1], g = t[2], b = t[3];
                if (!r) { r = t["r"]; g = t["g"]; b = t["b"]; }
                if (r && g && b && std::isfinite(*r + *g + *b)) return glm::vec3(std::clamp(*r, 0.0f, 1.0f), std::clamp(*g, 0.0f, 1.0f), std::clamp(*b, 0.0f, 1.0f));
            } else if (o.is<std::string>()) {
                const std::string h = o.as<std::string>();
                if (h.size() == 7 && h[0] == '#') {
                    char* end = nullptr; const long v = std::strtol(h.c_str() + 1, &end, 16);
                    if (end && *end == 0) return glm::vec3(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f);
                }
            }
            return std::nullopt;
        };
        auto readLook = [readColor](const sol::table& t) {
            CloudLook l;
            auto num = [&](const char* k, std::optional<float>& dst, float lo, float hi) {
                sol::optional<float> v = t[k];
                if (v && std::isfinite(*v)) dst = std::clamp(*v, lo, hi);
            };
            num("opacity", l.opacity, 0.0f, 1.0f);       num("height", l.height, -64.0f, 2000.0f);
            num("thickness", l.thickness, 0.25f, 64.0f); num("cell_size", l.cellSize, 0.5f, 64.0f);
            num("threshold", l.threshold, -1.0f, 2.0f);  num("scroll_speed", l.scrollSpeed, -100.0f, 100.0f);
            num("speed", l.speedScale, 0.0f, 20.0f);
            num("fade_start", l.fadeStart, 0.0f, 5000.0f); num("fade_end", l.fadeEnd, 1.0f, 5000.0f);
            num("darken", l.darken, 0.0f, 1.0f);         num("clump", l.clump, 0.0f, 1.0f);
            l.color = readColor(t["color"]); l.nightColor = readColor(t["night_color"]);
            return l;
        };
        auto lookTable = [](sol::state_view lua, const CloudLook& l) {
            sol::table t = lua.create_table();
            auto put = [&](const char* k, const std::optional<float>& v) { if (v) t[k] = *v; };
            put("opacity", l.opacity); put("height", l.height); put("thickness", l.thickness); put("cell_size", l.cellSize);
            put("threshold", l.threshold); put("scroll_speed", l.scrollSpeed); put("speed", l.speedScale); put("fade_start", l.fadeStart);
            put("fade_end", l.fadeEnd); put("darken", l.darken); put("clump", l.clump);
            auto col = [&](const char* k, const std::optional<glm::vec3>& c) {
                if (!c) return; sol::table a = lua.create_table(); a[1] = c->x; a[2] = c->y; a[3] = c->z; t[k] = a; };
            col("color", l.color); col("night_color", l.nightColor);
            return t;
        };
        // clouds.set_shape{ ... }: the SHAPE of the sky - how the pattern is made and drawn (looks change the weather,
        // the shape changes what the clouds are made of). Only the fields you give change. All fields, ranges and the
        // engine's defaults are listed in mods/base/clouds.lua. Numbers outside the range are clamped, NaN is ignored,
        // an unknown field is reported once on the console. clouds.get_shape() -> table; clouds.reset_shape() -> defaults.
        cloudTable["set_shape"] = [](sol::table t) {
            if (!g_Clouds) return;
            CloudShape sh = g_Clouds->shape();
            bool rebuild = false;
            for (const auto& kv : t) {
                if (!kv.first.is<std::string>()) continue;
                const std::string k = kv.first.as<std::string>();
                bool known = false;
                for (const auto& f : cloudShapeFields()) {
                    if (k != f.name) continue;
                    known = true;
                    if (kv.second.is<double>() && std::isfinite(kv.second.as<double>())) {
                        const float v = std::clamp(kv.second.as<float>(), f.lo, f.hi);
                        if (sh.*(f.member) != v && f.rebuild) rebuild = true;
                        sh.*(f.member) = v;
                    }
                    break;
                }
                if (!known) std::cerr << "[Clouds] set_shape: unknown field '" << k << "' (see mods/base/clouds.lua)" << std::endl;
            }
            g_Clouds->setShape(sh, rebuild);
        };
        cloudTable["get_shape"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            if (g_Clouds) for (const auto& f : cloudShapeFields()) t[f.name] = g_Clouds->shape().*(f.member);
            return t;
        };
        cloudTable["reset_shape"] = []() { if (g_Clouds) g_Clouds->setShape(CloudShape{}, true); };
        cloudTable["register_look"] = [readLook](const std::string& name, sol::table t) {
            if (!g_Clouds || name.empty()) return false;
            g_Clouds->registerLook(name, readLook(t));
            return true;
        };
        cloudTable["get_look"] = [lookTable](sol::this_state ts, const std::string& name) -> sol::object {
            sol::state_view lua(ts);
            if (!g_Clouds) return sol::lua_nil;
            const auto it = g_Clouds->looks().find(name);
            if (it == g_Clouds->looks().end()) return sol::lua_nil;
            return lookTable(lua, it->second);
        };
        cloudTable["looks"] = [](sol::this_state ts) {
            sol::state_view lua(ts);
            sol::table out = lua.create_table();
            int i = 1;
            if (g_Clouds) for (const auto& kv : g_Clouds->looks()) out[i++] = kv.first;   // (a std::map: sorted)
            return out;
        };
        cloudTable["set"] = [readLook](sol::table t) {
            if (!g_Clouds) return;
            CloudSettings s = g_Clouds->settings();
            readLook(t).applyTo(s);
            sol::optional<std::string> tex = t["texture"];
            if (tex) s.texturePath = *tex;
            g_Clouds->setSettings(s);
        };
        cloudTable["get"] = [lookTable](sol::this_state ts) {
            sol::state_view lua(ts);
            CloudSettings s = g_Clouds ? g_Clouds->settings() : CloudSettings{};
            CloudLook l;
            l.color = s.color; l.nightColor = s.nightColor; l.opacity = s.opacity; l.height = s.height; l.thickness = s.thickness;
            l.cellSize = s.cellSize; l.threshold = s.threshold; l.scrollSpeed = s.scrollSpeed; l.speedScale = s.speedScale; l.fadeStart = s.fadeStart;
            l.fadeEnd = s.fadeEnd; l.darken = s.darken; l.clump = s.clump;
            sol::table t = lookTable(lua, l);
            if (!s.texturePath.empty()) t["texture"] = s.texturePath;
            return t;
        };
        // clouds.set_weather(name, seconds) -> true if a look of that name is registered (clouds.register_look; the base
        // mod registers "clear" (none), "cloudy", "rain", "thunder"/"storm" (one huge dark mass), "snow", "blizzard")
        cloudTable["set_weather"] = [](const std::string& name, sol::optional<float> seconds) {
            return g_Clouds && g_Clouds->setWeather(name, seconds.value_or(0.0f));
        };
        // clouds.set_clump(0..1): 0 scattered puffs, 1 bunched into big masses
        cloudTable["set_clump"] = [](float v) {
            if (!g_Clouds || !std::isfinite(v)) return;
            CloudSettings s = g_Clouds->settings(); s.clump = std::clamp(v, 0.0f, 1.0f); g_Clouds->setSettings(s);
        };

        // ---- particles.* (ParticleSystem.h): Minecraft-style particles, drawn by this game only ----
        //   particles.spawn{ pos = {x,y,z}, velocity = {x,y,z}, gravity = 12 (or acceleration = {x,y,z}),
        //       drag = 0, life = 1, size = 0.1, size_end, color = "#ff8800" / {r,g,b}, color_end,
        //       texture = "particle_flame.png" (or { frames... } played over its life), or
        //       block = "stone" (bits of that block), glow = false, collide = true, bounce = false,
        //       sky = false (true: for far-away / high-up effects - meteors, storm clouds: no distance fog, always bright, its own
        //       3000-particle budget so weather cannot starve it, never smaller than min_pixels = 2 on screen, size up to 64, speed up to 600),
        //       amount = 1, spread = {x,y,z} (random around pos), velocity_spread = {x,y,z} }
        //   particles.add_spawner{ ...the same, plus rate = 10 (a second), time = 0 (seconds, 0 =
        //       until removed), follow_player = false, life = {min, max}, size = {min, max} } -> id
        //   particles.remove_spawner(id)
        //   particles.register_ambient{ nodenames = {...}, action = function(x, y, z, block) end }:
        //       blocks near the player are picked at random every frame (Minecraft's "animate
        //       tick": each block within 16 about 3 times a second); action runs for these kinds,
        //       e.g. torches puffing smoke, lava popping. Particles never leave this game.
        {
            auto particleTable = lua.create_named_table("particles");
            particleTable["spawn"] = [](sol::table def) {
                ParticleSpec s;
                int amount = 1;
                glm::vec3 spread(0.0f), velSpread(0.0f);
                if (!g_Particles || !readParticleDef(def, s, amount, spread, velSpread)) return false;
                if (amount <= 1 && spread == glm::vec3(0.0f) && velSpread == glm::vec3(0.0f)) g_Particles->spawn(s);
                else g_Particles->burst(s, amount, spread, velSpread);
                return true;
            };
            // particles.line{ from = {x,y,z}, to = {x,y,z}, step = 0.5, ...the same as spawn }: one particle every `step` blocks along the line
            //   (a fast meteor or arrow leaves an unbroken trail instead of one puff per frame). At most 400 per call.
            particleTable["line"] = [](sol::table def) {
                ParticleSpec s;
                int amount = 1;
                glm::vec3 spread(0.0f), velSpread(0.0f), from(0.0f), to(0.0f);
                if (!g_Particles) return false;
                if (!readParticleVec(def["from"], from, 1.0e7f) || !readParticleVec(def["to"], to, 1.0e7f)) return false;
                sol::table copy = def;
                copy["pos"] = def["to"];
                if (!readParticleDef(copy, s, amount, spread, velSpread)) return false;
                float step = def.get_or("step", 0.5f);
                if (!std::isfinite(step)) step = 0.5f;
                step = std::max(step, 0.02f);
                const float len = glm::distance(from, to);
                const int n = std::clamp(static_cast<int>(len / step) + 1, 1, 400);
                for (int i = 0; i < n; ++i) {
                    ParticleSpec q = s;
                    q.pos = glm::mix(from, to, n == 1 ? 1.0f : static_cast<float>(i) / static_cast<float>(n - 1));
                    if (spread == glm::vec3(0.0f) && velSpread == glm::vec3(0.0f)) g_Particles->spawn(q);
                    else g_Particles->burst(q, std::max(amount, 1), spread, velSpread);
                }
                return true;
            };
            particleTable["add_spawner"] = [](sol::table def, sol::this_state ts) -> sol::object {
                sol::state_view lv(ts);
                ParticleSpawner sp;
                int amount = 1;
                glm::vec3 spread(0.0f), velSpread(0.0f);
                if (!g_Particles || !readParticleDef(def, sp.spec, amount, spread, velSpread)) return sol::make_object(lv, sol::lua_nil);
                sp.minPos = -spread; sp.maxPos = spread;
                sp.minVel = -velSpread; sp.maxVel = velSpread;
                auto range = [&](const char* key, float& lo, float& hi, float def0, float maxV) {
                    sol::object o = def[key];
                    if (o.is<sol::table>()) {
                        sol::table t = o.as<sol::table>();
                        lo = t.get_or(1, def0); hi = t.get_or(2, lo);
                    } else if (o.is<double>()) {
                        lo = hi = static_cast<float>(o.as<double>());
                    } else {
                        lo = hi = def0;
                    }
                    if (!std::isfinite(lo) || !std::isfinite(hi)) lo = hi = def0;
                    lo = std::clamp(lo, 0.01f, maxV); hi = std::clamp(std::max(lo, hi), 0.01f, maxV);
                };
                range("life", sp.minLife, sp.maxLife, 1.0f, 60.0f);
                range("size", sp.minSize, sp.maxSize, 0.1f, 4.0f);
                sp.spec.size = sp.minSize;
                const float rate = def.get_or("rate", 10.0f);
                const float time = def.get_or("time", 0.0f);
                sp.rate = std::isfinite(rate) ? std::clamp(rate, 0.0f, 1000.0f) : 10.0f;
                sp.time = std::isfinite(time) ? std::clamp(time, 0.0f, 3600.0f) : 0.0f;
                sp.followPlayer = def.get_or("follow_player", false);
                const int id = g_Particles->addSpawner(sp);
                return id < 0 ? sol::make_object(lv, sol::lua_nil) : sol::make_object(lv, id);
            };
            particleTable["remove_spawner"] = [](int id) { if (g_Particles) g_Particles->removeSpawner(id); };
            particleTable["count"] = []() { return g_Particles ? static_cast<int>(g_Particles->count()) : 0; };
            particleTable["register_ambient"] = [](sol::table def) {
                AmbientEffect a;
                if (sol::optional<sol::table> names = def["nodenames"]) {
                    for (const auto& kv : *names) if (kv.second.is<std::string>()) a.names.push_back(kv.second.as<std::string>());
                }
                sol::object fn = def["action"];
                if (a.names.empty() || fn.get_type() != sol::type::function) {
                    std::cerr << "[Particles] register_ambient needs nodenames and an action function" << std::endl;
                    return;
                }
                a.action = fn.as<sol::protected_function>();
                a.label = def.get_or("label", std::string("ambient"));
                g_AmbientEffects.push_back(std::move(a));
                g_AmbientResolvedFor = 0;
            };
        }

        auto fogTable = lua.create_named_table("fog");
        fogTable["set_enabled"]      = [](bool on) { g_Fog.enabled = on; };
        fogTable["set_exponential"]  = [](bool on) { g_Fog.exponential = on; };
        fogTable["set_range"]        = [](float s, float e) { g_Fog.start = s; g_Fog.end = e; g_Fog.relStart = g_Fog.relEnd = -1.0f; };   // (blocks; switches the relative range off)
        // fog.set_relative(startFraction, endFraction): the haze begins / ends at these fractions of the render distance
        // (0.75, 1.0 = Minecraft-like). Follows the Render distance setting, so 16 chunks gives a 256-block view.
        fogTable["set_relative"]     = [](float s, float e) {
            g_Fog.relEnd = glm::clamp(e, 0.05f, 1.0f);
            g_Fog.relStart = glm::clamp(s, 0.0f, g_Fog.relEnd - 0.01f);
        };
        // fog.set_veil(start, end, r, g, b [, strength]): see FogVeil in EngineCore.h. Distances in blocks; strength 0..1
        // is how far the fog's colour goes to r, g, b.
        fogTable["set_veil"] = [](float s, float e, float r, float g, float b, sol::optional<float> strength) {
            if (!std::isfinite(s) || !std::isfinite(e) || !std::isfinite(r) || !std::isfinite(g) || !std::isfinite(b)) return;
            g_FogVeil.on = true;
            g_FogVeil.end = glm::max(e, 0.5f);
            g_FogVeil.start = glm::clamp(s, 0.0f, g_FogVeil.end - 0.25f);
            g_FogVeil.color = glm::clamp(glm::vec3(r, g, b), 0.0f, 1.0f);
            g_FogVeil.strength = glm::clamp(strength.value_or(1.0f), 0.0f, 1.0f);
        };
        fogTable["clear_veil"] = []() { g_FogVeil = FogVeil{}; };
        fogTable["set_density"]      = [](float d) { g_Fog.density = d; };
        fogTable["set_rain_scale"]   = [](float s) { g_Fog.rainScale = glm::clamp(s, 0.0f, 1.0f); };
        fogTable["set_day_color"]    = [](float r, float g, float b) { g_Fog.dayColor = glm::vec3(r, g, b); };
        fogTable["set_sunset_color"] = [](float r, float g, float b) { g_Fog.sunsetColor = glm::vec3(r, g, b); };
        fogTable["set_night_color"]  = [](float r, float g, float b) { g_Fog.nightColor = glm::vec3(r, g, b); };

        auto chatTable = lua.create_named_table("chat");
        chatTable["register_command"] = [](const std::string& name,
                                          const std::string& usage,
                                          const std::string& description) {
            if (g_ChatSystem) g_ChatSystem->registerCommand(name, usage, description);
        };
        chatTable["send"] = [](const std::string& text,
                               sol::optional<float> r,
                               sol::optional<float> g,
                               sol::optional<float> b) {
            if (!g_ChatSystem) return;
            if (r.has_value() && g.has_value() && b.has_value()) {
                g_ChatSystem->addMessage(text, glm::vec3(*r, *g, *b));
            } else {
                g_ChatSystem->addMessage(text);
            }
        };

        // chat.send_parts({ { text=, color={r,g,b}, click={action=, value=}, hover= }, ... }): one message whose
        // pieces have their own colours; click actions "open_url", "run_command", "suggest_command",
        // "copy_to_clipboard" work while the chat is open
        chatTable["send_parts"] = [](sol::table list) {
            if (!g_ChatSystem) return;
            std::vector<ChatSystem::Part> parts;
            const size_t n = std::min<size_t>(list.size(), 200);
            for (size_t i = 1; i <= n; ++i) {
                sol::optional<sol::table> t = list[i];
                if (!t) continue;
                ChatSystem::Part p;
                p.text = t->get_or<std::string>("text", "").substr(0, 2000);
                if (sol::optional<sol::table> c = (*t)["color"]) p.color = glm::vec3(c->get_or(1, 1.0f), c->get_or(2, 1.0f), c->get_or(3, 1.0f));
                if (sol::optional<sol::table> k = (*t)["click"]) {
                    p.action = k->get_or<std::string>("action", "");
                    p.value = k->get_or<std::string>("value", "").substr(0, 2000);
                }
                p.hover = t->get_or<std::string>("hover", "").substr(0, 200);
                parts.push_back(std::move(p));
            }
            g_ChatSystem->addParts(parts);
        };

        // The preview above the chat box: the server's when joined, else this game's own on_chat_preview
        g_ChatSystem->setPreviewer([&lua](const std::string& text) -> std::string {
            if (g_Client.state() == GameClient::State::Joined) return g_Client.chatPreview(text);
            static std::string of, look;
            static double at = 0.0;
            if (text != of || net::clockSeconds() - at > 1.0) {
                of = text; at = net::clockSeconds(); look.clear();
                try {
                    sol::protected_function fn = lua["on_chat_preview"];
                    if (fn.valid()) {
                        auto r = fn(playerName(), text);
                        if (r.valid() && r.get_type() == sol::type::string) look = r.get<std::string>();
                    }
                } catch (...) {}
            }
            return look;
        });

        // Tab in chat (ChatSystem::refreshSuggestions): mods' completions for their commands
        // (on_chat_complete(words, word) -> { ... }), the server's when online (asked, and
        // shown when its answer comes), and player names in plain chat
        g_ChatSystem->setCompleter([&lua](const std::string& head, const std::vector<std::string>& before,
                                          const std::string& word, bool command) {
            std::vector<ChatSystem::Suggestion> out;
            // (the server sends "name\tlabel" for command names: the label is what the list shows)
            auto add = [&out](const std::string& x) {
                if (x.empty()) return;
                const size_t tab = x.find('\t');
                if (tab == std::string::npos) out.push_back({x, ""});
                else if (tab > 0) out.push_back({x.substr(0, tab), x.substr(tab + 1)});
            };
            const bool joined = g_Client.state() == GameClient::State::Joined;
            if (command && !before.empty()) {
                try {
                    sol::protected_function fn = lua["on_chat_complete"];
                    if (fn.valid()) {
                        auto r = fn(sol::as_table(before), word);
                        if (r.valid() && r.get_type() == sol::type::table) {
                            sol::table t = r;
                            for (size_t i = 1; i <= t.size() && out.size() < 200; ++i) {
                                sol::object v = t[i];
                                if (v.is<std::string>()) add(v.as<std::string>());
                            }
                        }
                    }
                } catch (...) {}
            }
            if (joined) {
                std::vector<std::string> remote;
                if (g_Client.completionFor(head, remote)) { for (const auto& x : remote) add(x); }
                else g_Client.requestCompletion(head);
                if (!command) {
                    add(playerName());
                    for (const auto& [id, v] : g_Client.players()) add(v.name);
                }
            } else {
                // Our own world (or hosting): player names, and the engine's own /gamemode
                if (!command) {
                    add(playerName());
                    for (const auto& [id, v] : g_Server.players()) add(v.name);
                } else if (before.size() == 1 && (before[0] == "gamemode" || before[0] == "gm")) {
                    add("survival"); add("creative");
                } else if (before.size() == 2 && (before[0] == "gamemode" || before[0] == "gm")) {
                    for (const auto& [id, v] : g_Server.players()) add(v.name);
                }
            }
            return out;
        });
        g_ChatSystem->setCommandHandler([&lua](const std::string& command) -> bool {
            // /netstats - frame rate, ping and how often other players' positions arrive
            if (command == "netstats") {
                const glm::vec3 info(0.6f, 0.9f, 1.0f);
                g_ChatSystem->addMessage("FPS: " + std::to_string(static_cast<int>(g_Fps)), info);
                std::vector<std::string> lines;
                if (g_Server.running()) lines = g_Server.statsLines();
                else lines = g_Client.statsLines();
                for (const auto& l : lines) g_ChatSystem->addMessage(l, info);
                return true;
            }
            // /name <new name> - built in, so it works in every game
            if (command == "name" || command.rfind("name ", 0) == 0) {
                std::string name = command.size() > 5 ? command.substr(5) : std::string();
                name.erase(0, name.find_first_not_of(' '));
                name.erase(name.find_last_not_of(' ') + 1);
                if (name.empty()) {
                    g_ChatSystem->addMessage("Your name is " + playerName() + ". Use /name <new name> to change it.");
                    return true;
                }
                std::string error;
                if (changePlayerName(name, error)) g_ChatSystem->addMessage("Your name is now " + name);
                else g_ChatSystem->addMessage(error, glm::vec3(1.0f, 0.55f, 0.55f));
                return true;
            }
            // Hosting: /gamemode <mode> <player> sets a joined player's mode (you're the admin of
            // your own LAN game; they can't change it themselves)
            if (g_Server.running()) {
                std::istringstream gs(command);
                std::string w0, w1, w2;
                gs >> w0 >> w1 >> w2;
                if ((w0 == "gamemode" || w0 == "gm") && !w2.empty()) {
                    const std::string mode = (w1 == "c" || w1 == "1") ? "creative" : (w1 == "s" || w1 == "0") ? "survival"
                                           : (w1 == "a" || w1 == "2") ? "adventure" : (w1 == "sp" || w1 == "3") ? "spectator"
                                           : gamemodes::exists(w1) ? w1 : "";
                    if (mode.empty()) {
                        g_ChatSystem->addMessage("Usage: /gamemode survival|creative|adventure|spectator [player]", glm::vec3(1.0f, 0.55f, 0.55f));
                    } else if (g_Server.setPlayerMode(w2, mode)) {
                        g_ChatSystem->addMessage(w2 + "'s game mode is now " + mode, glm::vec3(0.75f, 0.85f, 1.0f));
                        g_Server.messagePlayer(w2, "Your game mode is now " + mode + " (by the host)", glm::vec3(0.6f, 0.9f, 1.0f));
                    } else {
                        g_ChatSystem->addMessage(w2 + " isn't in your game", glm::vec3(1.0f, 0.55f, 0.55f));
                    }
                    return true;
                }
            }
            bool handledByLua = false;
            try {
                sol::protected_function fn = lua["on_chat_command"];
                if (fn.valid()) {
                    // on_chat_command(text, player, is_operator, reply) - same arguments as on a
                    // dedicated server, so one mod works in both places
                    std::function<void(const std::string&)> reply = [](const std::string& t) {
                        if (g_ChatSystem) g_ChatSystem->addMessage(t, glm::vec3(0.75f, 0.85f, 1.0f));
                    };
                    const bool isOp = g_Client.state() == GameClient::State::Joined ? g_Client.isOperator() : true;
                    sol::protected_function_result result = fn(command, playerName(), isOp, reply);
                    if (result.valid() && result.get_type() == sol::type::boolean) handledByLua = result.get<bool>();
                }
            } catch (...) {}
            if (handledByLua) return true;

            // Online: the server runs everything else (/list, /msg, and for operators /kick,
            // /ban, /save, /mods...). It answers in chat.
            if (g_Client.state() == GameClient::State::Joined) {
                const std::string word = command.substr(0, command.find(' '));
                if (word == "help") {
                    g_Client.sendCommand(command);   // the server's commands...
                    return false;                     // ...and this game's /help as well
                }
                if (word != "clear") {
                    g_Client.sendCommand(command);
                    return true;
                }
            }
            return false;
        });

        auto worldTable = lua.create_named_table("world");
        // Editing in boxes: copying, filling, moving builds (StructureAPI.h)
        structure::install(lua, []() { return apiWorld(); },
                           []() { return g_Client.state() != GameClient::State::Joined; },
                           []() {   // schematics/<game>/, next to the mods folder: every world of this game shares them
                               const fs::path mods = globalModsFolder();
                               return (mods.has_parent_path() ? mods.parent_path() : fs::path(".")) / "schematics" / g_ActiveGameFolder;
                           });
        assembly::install(lua, []() { return apiWorld(); }, []() { return g_Client.state() != GameClient::State::Joined; });   // blocks that move as one thing (AssemblyLua.h)
        worldTable["set_render_distance"] = [](int chunks) { if (g_WorldInstance) g_WorldInstance->setRenderDistance(chunks); };
        worldTable["get_render_distance"] = []() { return g_WorldInstance ? g_WorldInstance->renderDistance() : 10; };
        worldTable["get_falling_blocks"] = [](sol::this_state ts) {
        // world.get_falling_blocks() -> { { name, x, y, z }, ... }: sand, gravel... in the air now.
        // x, y, z: the block's bottom corner (y has a fraction while it falls)
        sol::state_view lv(ts);
        sol::table out = lv.create_table();
        if (apiWorld()) {
            int i = 1;
            for (const auto& f : apiWorld()->fallingBlocks()) {
                sol::table t = lv.create_table();
                t["name"] = BlockRegistry::getInstance().getBlock(f.id).name;
                t["x"] = f.pos.x; t["y"] = f.pos.y; t["z"] = f.pos.z;
                out[i++] = t;
            }
        }
        return out;
    };
        worldTable["set_load_budget"]      = [](float ms) { if (g_WorldInstance) g_WorldInstance->setLoadBudgetMs(ms); };
        worldTable["set_mesh_budget"]      = [](float ms) { if (g_WorldRenderer) g_WorldRenderer->setMeshBudgetMs(ms); };
        worldTable["get_loaded_chunks"]   = []() { return g_WorldInstance ? static_cast<int>(g_WorldInstance->loadedChunkCount()) : 0; };
        worldTable["get_pending_chunks"]  = []() { return g_WorldInstance ? static_cast<int>(g_WorldInstance->pendingLoadCount()) : 0; };
        // world.set_caves_enabled(false) turns off the built-in caves (e.g. if your mapgen makes its own)
        worldTable["set_caves_enabled"]   = [](bool on) { CaveGenerator::setEnabled(on); };
        worldTable["get_caves_enabled"]   = []() { return CaveGenerator::isEnabled(); };
        // world.set_cave_settings({ tunnels, tunnel_frequency, ravines, caverns, noodles, lava_level... })
        worldTable["set_cave_settings"]   = [](sol::table t) { applyCaveSettings(t); };
        worldTable["get_cave_settings"]   = [](sol::this_state ts) { return caveSettingsTable(ts); };
        // world.set_height(min_y, max_y) and world.set_terrain{...} (api/WorldHeight.h, api/TerrainPasses.h)
        worldTable["set_height"]          = [](int lo, int hi) { worldheight::set(lo, hi); };
        worldTable["get_height"]          = []() { return std::make_tuple(worldheight::overworld().lo, worldheight::overworld().hi); };
        worldTable["set_terrain"]         = [](sol::table t) { terrain::set(t); };
        worldTable["get_old_terrain"]     = [](int cx, int cz, sol::this_state ts) { return terrain::oldTerrain(cx, cz, ts); };

        auto underwaterTable = lua.create_named_table("underwater");
        underwaterTable["set_shallow_color"] = [](float r, float g, float b) { g_Underwater.shallowColor = glm::vec3(r, g, b); g_Underwater.colorsFromLua = true; };
        underwaterTable["set_deep_color"]    = [](float r, float g, float b) { g_Underwater.deepColor = glm::vec3(r, g, b); g_Underwater.colorsFromLua = true; };
        // underwater.get_water_color() -> r, g, b (0..1): the water block's own colour (its texture
        // and tint), e.g. to build biome water colours from in get_water_color(x, z)
        underwaterTable["get_water_color"]   = []() {
            const glm::vec3 c = waterBlockColors().shallow;
            return std::make_tuple(c.r, c.g, c.b);
        };
        // underwater.use_water_color() - back to colours taken from the water block (the default)
        underwaterTable["use_water_color"]   = []() { g_Underwater.colorsFromLua = false; };
        underwaterTable["set_visibility"]    = [](float shallow, float deep) {
            g_Underwater.shallowVisibility = glm::max(shallow, 1.0f);
            g_Underwater.deepVisibility    = glm::max(deep, 1.0f);
        };
        underwaterTable["set_full_depth"]    = [](float d) { g_Underwater.fullDepth = glm::max(d, 1.0f); };
        underwaterTable["set_fade"]          = [](float inSeconds, float outSeconds) {
            g_Underwater.fadeInSeconds  = glm::max(inSeconds, 0.01f);
            g_Underwater.fadeOutSeconds = glm::max(outSeconds, 0.01f);
        };
        underwaterTable["set_tint_strength"] = [](float s) { g_Underwater.tintStrength = glm::clamp(s, 0.0f, 1.0f); };

        auto menuTable = lua.create_named_table("menu");
        menuTable["get_games"] = [&lua]() {
            auto games = getAvailableGames();
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& g : games) {
                sol::table gt = lua.create_table();
                gt["folder"] = g.folderName;
                gt["title"] = g.title;
                gt["author"] = g.author;
                gt["description"] = g.description;
                t[idx++] = gt;
            }
            return t;
        };
        menuTable["get_active_game"] = []() { return g_ActiveGameFolder; };
        menuTable["set_active_game"] = [](std::string folderName) { if (!product::kBuild) g_ActiveGameFolder = folderName; };
        // menu.get_menu_games() -> the games as the title screen lists them (the order menu.select_game uses):
        //   { { folder, title, author, description, header (logo picture path or ""), icon, has_panorama, splashes }, ... }
        menuTable["get_menu_games"] = [&lua]() {
            sol::table t = lua.create_table();
            if (!g_MainMenu) return t;
            const std::string root = fs::exists("games") ? "games" : "../../games";
            int idx = 1;
            for (const auto& g : g_MainMenu->getAvailableGames()) {
                sol::table gt = lua.create_table();
                const std::string base = root + "/" + g.folderName + "/";
                auto pic = [&](const std::string& rel) { return fs::exists(base + rel) ? base + rel : std::string(); };
                gt["folder"] = g.folderName;
                gt["title"] = g.title;
                gt["author"] = g.author;
                gt["description"] = g.description;
                gt["header"] = g.headerTextureID != 0 ? pic("menu/header.png") : std::string();
                std::string icon = pic("menu/icon.png");
                if (icon.empty()) icon = pic("icon.png");
                gt["icon"] = g.iconTextureID != 0 ? icon : std::string();
                gt["has_panorama"] = g.hasPanorama;
                sol::table sp = lua.create_table();
                int k = 1;
                for (const auto& s : g.splashes) sp[k++] = s;
                gt["splashes"] = sp;
                t[idx++] = gt;
            }
            return t;
        };
        // menu.select_game(index) -> true: pick a game on the title screen (the index in menu.get_menu_games())
        menuTable["select_game"] = [](int index) {
            if (!g_MainMenu) return false;
            const auto& list = g_MainMenu->getAvailableGames();
            if (index < 1 || index > static_cast<int>(list.size())) return false;
            g_MainMenu->setSelectedGameIndex(index - 1);
            g_ActiveGameFolder = list[static_cast<size_t>(index - 1)].folderName;
            std::cout << "[Menu] Switched active subgame to: " << g_ActiveGameFolder << std::endl;
            return true;
        };

        c.engineTable = lua.create_named_table("engine");
        sol::table& engineTable = c.engineTable;
        // engine.call_block_callback(callback, x, y, z, block [, ...]) -> what the block's callback returned (nil if it has none):
        // runs on_blast, on_timer... of a block's definition (BlockCallbacks.h) for mods that fire them themselves
        engineTable["call_block_callback"] = [&lua](const std::string& cb, int x, int y, int z, const std::string& block, sol::variadic_args va) -> sol::object {
            sol::protected_function f = blockcb::find(lua, block, cb.c_str());
            if (!f.valid()) return sol::object();
            sol::protected_function_result r = f(blockcb::posTable(lua, glm::ivec3(x, y, z)), va);
            if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] " << block << "." << cb << ": " << err.what() << std::endl; return sol::object(); }
            return r.get<sol::object>(0);
        };
        // engine.register_model(name, model): name a model once, then give it to blocks and entities as model = "name".
        //   model: a file path (.json Bedrock/Minecraft block model, .bbmodel, .b3d), or a table written in the code:
        //     { elements = { { from = {0,0,0}, to = {16,8,16}, faces = { up = {uv = {0,0,16,16}, texture = "#0"} } } },
        //       textures = { ["0"] = "my_block" } }                          -- Minecraft block-model style
        //     { bones = { { name = "main", cubes = { { origin = {-8,0,-8}, size = {16,8,16}, uv = {0,0} } } } } } -- Bedrock style
        engineTable["register_model"] = [](const std::string& name, sol::object model) {
            if (name.empty()) return false;
            if (model.is<sol::table>()) g_RegisteredModels[name] = luajson::toJson(model).dump();
            else if (model.is<std::string>()) {
                const std::string ref = model.as<std::string>();
                const std::string resolved = resolveAssetPath(ref, "models");
                g_RegisteredModels[name] = resolved.empty() ? ref : resolved;
            } else return false;
            return true;
        };
        dims::installLua(lua);   // dimensions.register / get / list (DimensionsLua.h)
        // Server-side events and player functions (ServerLuaApi.h): in singleplayer and when
        // hosting a LAN game, the same as on the dedicated server
        g_ServerApi.lua = &lua;
        g_ServerApi.server = &g_Server;
        g_ServerApi.dedicated = false;
        g_ServerApi.timeLimit = 5.0;
        g_ServerApi.isOperator = [](const std::string&) { return false; };   // LAN guests never are (the host is local)
        g_ServerApi.localPlayer = [](ServerLuaApi::PlayerInfo& p) {
            if (!g_PlayerInstance || !g_WorldInstance || g_Client.active()) return false;   // (on a server it decides)
            if (g_CurrentGameState != GameState::PLAYING && g_CurrentGameState != GameState::LOADING) return false;
            p.name = playerName();
            p.pos = g_PlayerInstance->position;
            p.yaw = g_PlayerInstance->yaw;
            p.pitch = g_PlayerInstance->pitch;
            p.mode = g_Creative ? "creative" : "survival";
            p.op = true;
            p.dimension = g_WorldInstance->dimension();
            return true;
        };
        // Dimensions: this game's player moves here; anyone else asks the server we're hosting
        g_ServerApi.changeDimension = [&lua](const std::string& name, const std::string& d, const glm::vec3& pos) {
            if (name == playerName() && !g_Client.active()) return changeLocalDimension(lua, d, pos);
            return g_Server.running() && g_Server.setPlayerDimension(name, d, pos);
        };
        g_ServerApi.loadArea = [&lua](const std::string& d, int x, int z, int radius) {
            if (g_Client.active()) return false;   // (joined: the server's world, not ours to load)
            World* w = g_DimWorlds.get(d);
            if (!w) return false;
            g_DimWorlds.touch(d);
            const int r = (radius + CHUNK_WIDTH - 1) / CHUNK_WIDTH;
            const int ccx = static_cast<int>(std::floor(x / static_cast<float>(CHUNK_WIDTH)));
            const int ccz = static_cast<int>(std::floor(z / static_cast<float>(CHUNK_WIDTH)));
            bool ok = true;
            for (int cx = ccx - r; cx <= ccx + r; ++cx)
                for (int cz = ccz - r; cz <= ccz + r; ++cz)
                    if (!w->chunkData({cx, cz})) ok = w->loadChunk(cx, cz, lua) && ok;
            return ok;
        };
        g_ServerApi.loadDimension = [](const std::string& d) {
            World* w = g_DimWorlds.get(d);
            if (w) g_DimWorlds.touch(d);
            return w != nullptr;
        };
        g_ServerApi.localMessage = [](const std::string& text, const glm::vec3& color) {
            if (g_ChatSystem) g_ChatSystem->addMessage(text, color);
        };
        g_ServerApi.localModMessage = [](const std::string& channel, const std::string& data) {
            if (g_ModToOwnGame.size() >= 4096) return false;   // (full: dropped, and not counted as sent)
            g_ModToOwnGame.push_back({ channel, data });
            return true;
        };
        g_ServerApi.localKeys = [] { return g_LastMoveKeys; };
        g_ServerApi.localTeleport = [](const glm::vec3& pos) {
            if (!g_PlayerInstance) return;
            g_PlayerInstance->position = pos;
            g_PlayerInstance->velocity = glm::vec3(0.0f);
        };
        g_ServerApi.pushPlayer = [](const std::string& name, const glm::vec3& v) {
            if (name == playerName() && !g_Client.active()) {
                if (!g_PlayerInstance) return false;
                g_PlayerInstance->velocity.y += v.y;
                g_PlayerInstance->shove += glm::vec2(v.x, v.z);
                return true;
            }
            return g_Server.running() && g_Server.pushPlayer(name, v);
        };
        g_ServerApi.publishPhysicsParams = [](const std::string& v) {
            if (g_Server.running()) g_Server.setShared("engine:player_physics", v);   // LAN players move the same way
        };
        g_ServerApi.setPhysics = [](const std::string& name, float s, float j, float g, float w, float lift, float maxFall) {
            if (name == playerName() && !g_Client.active()) {
                g_LocalPhysics = PhysicsMul{s, j, g, w, lift, maxFall, g_LocalPhysics.glide, g_LocalPhysics.size, g_LocalPhysics.step};
                return true;
            }
            return g_Server.running() && g_Server.setPlayerPhysics(name, s, j, g, w, lift, maxFall);
        };
        g_ServerApi.setBody = [](const std::string& name, float size, float step) {
            if (name == playerName() && !g_Client.active()) { g_LocalPhysics.size = size; g_LocalPhysics.step = step; return true; }
            return g_Server.running() && g_Server.setPlayerBody(name, size, step);
        };
        g_ServerApi.setGliding = [](const std::string& name, bool on) {
            if (name == playerName() && !g_Client.active()) { g_LocalPhysics.glide = on; return true; }
            return g_Server.running() && g_Server.setPlayerGliding(name, on);
        };
        g_ServerApi.fillServerInfo = [](sol::table& t) {
            t["name"] = playerName();
            t["world"] = g_ActiveWorldName;
            t["hosting"] = g_Server.running();
        };
        g_ServerApi.addFunctions(engineTable);
        equip::install(engineTable);
        accessory::install(engineTable);
        equip::loader() = [](const std::string& name) -> GLuint { return composePicture(name); };   // a worn picture
        itemglint::install(engineTable, lua, [](BlockId id) { return BlockRegistry::getInstance().getBlock(id).name; });
        gamepad::install(engineTable);   // engine.gamepad (Gamepad.h)
        // Block text (signs): reading and setting where the world runs; this game's player's own
        // edits go to the server when joined, else through the same checks here
        blockstate::install(engineTable, []() { return apiWorld(); });   // BlockStateLua.h
        blockdata::install(engineTable, []() { return apiWorld(); }, []() { return !g_Client.active(); });   // BlockDataLua.h
        noiselua::install(lua);   // NoiseLua.h: noise.new / noise.hash
        blockupdates::install(engineTable, []() { return apiWorld(); }, lua);   // BlockUpdates.h: neighbour updates, scheduled ticks
        blocktext::install(engineTable, []() { return apiWorld(); }, []() { return !g_Client.active(); },
            [](const glm::ivec3& pos, int side, const std::vector<std::string>& linesIn) {
                if (g_Client.state() == GameClient::State::Joined) return g_Client.sendBlockText(pos, side, linesIn);
                if (g_Client.active()) return false;
                World* w = apiWorld();
                if (!w) return false;
                const BlockId id = w->getBlockAt(pos);

                if (id == 0 || !BlockRegistry::getInstance().getBlock(id).holdsText) return false;
                const BlockText* old = w->getBlockTextAt(pos);
                if (old && old->waxed) return false;
                std::vector<std::string> lines = linesIn;
                std::string refusal;
                if (!g_ServerApi.canEditText(playerName(), pos, side, lines, refusal)) {
                    if (!refusal.empty() && g_ChatSystem) g_ChatSystem->addMessage(refusal, glm::vec3(1.0f, 0.55f, 0.55f));
                    return false;
                }
                BlockText t = old ? *old : BlockText();
                (side == 1 ? t.back : t.front).lines = lines;
                return w->setBlockTextAt(pos, t);
            });
        // engine.register_block(name, def): one table of settings (texture, color, overlay, and everything else), any order.
        // The old engine.register_block(name, r, g, b, texture, overlay, props) form still works.
        engineTable["register_block"] = [](sol::variadic_args va) {
            RegisterCall c = parseRegisterArgs(va, false);
            registerBlockFromLua(c.name, c.r, c.g, c.b, c.tex, c.overlay, c.props);
        };
        // engine.register_item(name, def): a flat item that is never put down: { image = "apple.png", description = ... }
        engineTable["register_item"] = [](sol::variadic_args va) {
            RegisterCall c = parseRegisterArgs(va, true);
            registerBlockFromLua(c.name, c.r, c.g, c.b, c.tex, c.overlay, c.props);
        };
        // engine.clock(): seconds since the program started, from a monotonic clock. Mods have no `os` (the sandbox), so this is how
        // they time their own work (profiling, stress tests). It reveals nothing about the real date or time.
        engineTable["clock"] = []() {
            static const auto t0 = std::chrono::steady_clock::now();
            return std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
        };
        engineTable["get_block_id"] = &getBlockIdLua;
        // engine.is_placeable(name) -> true for a block that can be put down in the world (false for tools and other flat items, and for unknown names)
        engineTable["is_placeable"] = [](const std::string& name) {
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = reg.getBlockId(name);
            if (id == 0) return false;
            const BlockProperty& b = reg.getBlock(id);
            return b.inventoryImage.empty() || b.placeable;
        };
        engineTable["set_fov"] = [](float fov) { g_FieldOfView = fov; };
        engineTable["get_fov"] = []() { return g_FieldOfView; };
        // engine.is_server() -> false here, true on BlockSmithServer (for mods that run on both)
        engineTable["is_server"] = []() { return false; };
        // engine.set_picture(name, width, height, pixels): makes or replaces a picture this game draws with,
        // from width * height * 4 bytes of red, green, blue, alpha (rows from the top). The name starts with "@".
        engineTable["set_picture"] = [](const std::string& name, int w, int h, const std::string& pixels) {
            if (name.size() < 2 || name[0] != '@' || w < 1 || h < 1 || w > 512 || h > 512 || pixels.size() != static_cast<size_t>(w) * h * 4) return false;
            const GLuint t = runtimePicture(name);
            if (!t) return false;
            rhi::uploadNativeTextureRGBA8Into(t, w, h, reinterpret_cast<const unsigned char*>(pixels.data()));
            return true;
        };
        engineTable["set_sun_texture"] = [](std::string path) { if (g_LightingSystem) g_LightingSystem->setSunTexture(path); };
        engineTable["set_moon_texture"] = [](std::string path) { if (g_LightingSystem) g_LightingSystem->setMoonTexture(path); };

        // engine.load_model(path [, texture [, scale]])
        //   path    - .json (Bedrock geometry), .bbmodel (a Blockbench project, textures and all) or
        //             .b3d (Luanti mesh), found in the mod's folder or models/
        //   texture - image for the model; defaults to the one inside a .bbmodel / named inside a .b3d
        //   scale   - size multiplier; .b3d models default to 0.1 (10 units = 1 block)
        engineTable["load_model"] = [](sol::object ref, sol::optional<std::string> texture, sol::optional<float> scale) {
            auto model = std::make_shared<AnimatedModel>();
            // a file, a name from engine.register_model, or a table with the model written out
            const std::string what = ref.is<sol::table>() ? "model table" : ref.is<std::string>() ? ref.as<std::string>() : "model";
            const std::string r = ref.is<sol::table>() ? "inline:" + luajson::toJson(ref).dump() : ref.is<std::string>() ? ref.as<std::string>() : std::string();
            if (r.empty() || !loadModelRef(*model, r, what)) return model;
            loadModelTextures(*model, texture.value_or(""));
            if (scale.has_value()) model->scale = scale.value();
            return model;
        };

        engineTable["load_animations"] = [](const std::string& path) -> std::shared_ptr<AnimationSet> {
            const std::string resolved = resolveAssetPath(path, "models");
            if (resolved.empty()) {
                std::cerr << "[Animation] File not found: " << path
                          << " (looked in the mod's folder and its models/ folder)" << std::endl;
                return nullptr;
            }
            auto set = std::make_shared<AnimationSet>();
            if (!set->loadFromFile(resolved)) return nullptr;
            return set;
        };

        // ---- Models in the world (mobs, decorations, ...) ----
        // engine.add_model(model, x, y, z [, yaw [, scale]]) -> id   (x,y,z = feet position, yaw in degrees)
        engineTable["add_model"] = [](std::shared_ptr<AnimatedModel> model, float x, float y, float z,
                                      sol::optional<float> yaw, sol::optional<float> scale) {
            ModelInstance inst;
            inst.model = model;
            inst.position = glm::vec3(x, y, z);
            inst.yaw = yaw.value_or(0.0f);
            inst.scale = scale.value_or(1.0f);
            const int id = g_NextModelInstance++;
            g_ModelInstances[id] = inst;
            return id;
        };
        // engine.move_model(id, x, y, z [, yaw])
        engineTable["move_model"] = [](int id, float x, float y, float z, sol::optional<float> yaw) {
            auto it = g_ModelInstances.find(id);
            if (it == g_ModelInstances.end()) return;
            it->second.position = glm::vec3(x, y, z);
            if (yaw.has_value()) it->second.yaw = yaw.value();
        };
        // engine.set_model_transform(id, { pitch = degrees, stretch = {x, y, z}, glow = true })  (fields left out keep)
        engineTable["set_model_transform"] = [](int id, sol::table t) {
            auto it = g_ModelInstances.find(id);
            if (it == g_ModelInstances.end()) return;
            if (sol::optional<float> v = t["pitch"]) it->second.pitch = *v;
            if (sol::optional<bool> v = t["glow"]) it->second.glow = *v;
            if (sol::optional<bool> v = t["translucent"]) it->second.translucent = *v;
            if (sol::optional<sol::table> c = t["tint"])
                for (int i = 0; i < 4; ++i)
                    if (sol::optional<float> v = (*c)[i + 1]) it->second.tint[i] = *v;
            if (sol::optional<sol::table> s = t["stretch"])
                for (int i = 0; i < 3; ++i)
                    if (sol::optional<float> v = (*s)[i + 1]) it->second.stretch[i] = *v;
        };
        engineTable["set_model_visible"] = [](int id, bool visible) {
            auto it = g_ModelInstances.find(id);
            if (it != g_ModelInstances.end()) it->second.visible = visible;
        };
        engineTable["remove_model"] = [](int id) { g_ModelInstances.erase(id); };

        // engine.drop_item(item, count [, x, y, z [, vx, vy, vz [, pickup_delay]]]) -> true if dropped
        //   Into the world as an item to pick up. Without a position: thrown from your eyes the way
        //   you look, as Q does (pickup delay 2 s). Works joined to a server too (it makes it).
        engineTable["drop_item"] = [](const std::string& item, sol::optional<int> count, sol::optional<float> x,
                                      sol::optional<float> y, sol::optional<float> z, sol::optional<float> vx,
                                      sol::optional<float> vy, sol::optional<float> vz, sol::optional<float> delay) {
            if (!g_PlayerInstance) return false;
            const Player& pl = *g_PlayerInstance;
            const glm::vec3 look = glm::normalize(glm::vec3(std::cos(glm::radians(pl.yaw)) * std::cos(glm::radians(pl.pitch)),
                                                            std::sin(glm::radians(pl.pitch)),
                                                            std::sin(glm::radians(pl.yaw)) * std::cos(glm::radians(pl.pitch))));
            glm::vec3 pos = pl.position + glm::vec3(0.0f, 1.32f, 0.0f);   // eyes, a little lower (Minecraft)
            glm::vec3 vel = look * 6.0f + glm::vec3(0.0f, 2.0f, 0.0f);
            float pickup = 2.0f;
            if (x && y && z) { pos = glm::vec3(*x, *y, *z); vel = glm::vec3(0.0f, 2.0f, 0.0f); pickup = 0.5f; }
            if (vx && vy && vz) vel = glm::vec3(*vx, *vy, *vz);
            if (delay) pickup = std::clamp(*delay, 0.0f, 10.0f);
            return dropItemInWorld(item, std::clamp(count.value_or(1), 1, 64 * 64), pos, vel, pickup);
        };

        // engine.request_harvest(item, x, y, z) -> true if asked: joined to a server, asks it to use
        //   `item` (the scythe) on that block. The server works out what that does from its own
        //   world, checks the player may change those blocks, and makes the change and whatever it
        //   yields together (its mods' on_player_harvest). Nothing happens here; the blocks and
        //   items arrive from the server. Not joined: false (the game does it itself).
        engineTable["request_harvest"] = [](const std::string& item, int x, int y, int z) {
            if (g_Client.state() != GameClient::State::Joined || item.empty() || item.size() > 64) return false;
            g_Client.sendHarvest(item, glm::ivec3(x, y, z));
            return true;
        };

        // ---- entities.* (EntityLua.h): mobs and dropped items ----
        {
            EntityLuaHost host;
            host.manager = &g_Entities;
            host.isAuthority = [] { return entitiesHere(); };
            host.players = [] {
                std::vector<std::pair<std::string, glm::vec3>> out;
                if (g_PlayerInstance && g_CurrentGameState == GameState::PLAYING) out.push_back({playerName(), g_PlayerInstance->position});
                if (g_Server.running()) for (const auto& p : g_Server.playerPositions()) out.push_back(p);
                // A player in an invisible game mode (spectator) isn't there as far as creatures and mods are concerned
                out.erase(std::remove_if(out.begin(), out.end(), [](const auto& p) {
                    const std::string mode = p.first == playerName() ? gamemodes::localMode() : g_Server.playerMode(p.first);
                    return gamemodes::get(mode).invisible;
                }), out.end());
                return out;
            };
            // Dimensions: each player with where they are, and each loaded dimension's world
            host.playerPlaces = [] {
                std::vector<std::tuple<std::string, glm::vec3, std::string>> out;
                if (g_PlayerInstance && g_WorldInstance && g_CurrentGameState == GameState::PLAYING)
                    out.emplace_back(playerName(), g_PlayerInstance->position, g_WorldInstance->dimension());
                if (g_Server.running()) for (const auto& p : g_Server.playerPlaces()) out.emplace_back(p.name, p.pos, p.dimension);
                return out;
            };
            host.worldFor = [](const std::string& d) -> const World* { return g_DimWorlds.find(d); };
            // Hurting a player: theirs to decide (the survival mod's on_server_action "damage")
            host.damagePlayer = [&lua](const std::string& name, float amount, const std::string& reason) {
                char buf[32];
                std::snprintf(buf, sizeof(buf), "%g", amount);
                if (name == playerName()) {
                    sol::protected_function hook = lua["on_server_action"];
                    if (hook.valid()) {
                        auto r = hook("damage", std::string(buf), reason);
                        if (!r.valid()) { sol::error err = r; std::cerr << "[Lua] on_server_action: " << err.what() << std::endl; }
                    }
                } else if (g_Server.running()) {
                    g_Server.sendAction(name, "damage", buf, reason);
                }
            };
            g_ServerApi.damagePlayer = host.damagePlayer;   // (engine.damage_player for the game's own Lua)
            host.giveItem = [](const std::string& name, const std::string& item, int count) {
                if (name == playerName()) {
                    // A game that keeps the inventory on the server (pinv) takes the pickup into its own model, or the next snapshot wipes it from the hotbar
                    int managed = -1;
                    g_ServerApi.call("_pinv_action", [&managed](sol::protected_function_result& res) {
                        if (res.get_type() == sol::type::number) managed = res.get<int>();
                    }, name, std::string("give"), item, std::to_string(count));
                    if (managed >= 0) return managed > 0;
                    return canPickUpItem(item, count) && giveHotbarItem(item, count);
                }
                return g_Server.running() && g_Server.sendAction(name, "give", item, std::to_string(count));
            };
            host.lightLevel = [](int x, int y, int z) {
                const uint16_t l = apiWorld() ? apiWorld()->getLightAt(glm::ivec3(x, y, z)) : ChunkData::kFullSky;
                float day = 1.0f;
                if (g_LightingSystem) day = std::max(0.0f, std::min(1.0f, g_LightingSystem->getSunDirection().y * 2.0f + 0.5f));
                const int skyNow = std::max(0, light::sky(l) - std::max(g_SkyDarkness, static_cast<int>(std::lround((1.0f - day) * 11.0f))));
                return std::max(skyNow, std::max(light::red(l), std::max(light::green(l), light::blue(l))));
            };
            host.isDay = [] {
                if (!g_LightingSystem) return true;
                const double t = g_LightingSystem->clock.time();
                return t >= 0.5 && t < 0.98;
            };
            host.spawningEnabled = [] {
                const auto it = g_SharedValues.find("gamerule.doMobSpawning");
                return it == g_SharedValues.end() || it->second != "false";
            };
            // Each type's looks: its model, texture and animations (from the mod's folder)
            host.onRegister = [](const std::string& name, const sol::table& def) {
                EntityVisual v;
                const std::string modelFile = def.get_or("model", std::string());
                v.scale = def.get_or("scale", 1.0f);
                // model = "file.json" | "registered_name" | { ...the model written out in the code... }
                sol::object modelObj = def["model"];
                std::string modelRef = modelFile;
                if (modelObj.is<sol::table>()) modelRef = "inline:" + luajson::toJson(modelObj).dump();
                v.modelRef = modelRef;
                v.texture = def.get_or("texture", std::string());
                v.handBone = def.get_or("hand_bone", std::string());
                if (const sol::optional<sol::table> names = def["bone_names"])
                    for (const auto& kv : *names)
                        if (kv.first.is<std::string>() && kv.second.is<std::string>()) v.boneNames[kv.first.as<std::string>()] = kv.second.as<std::string>();
                if (!modelRef.empty()) {
                    auto am = std::make_shared<AnimatedModel>();
                    if (loadModelRef(*am, modelRef, "entity " + name)) {
                        v.model = am;
                        loadModelTextures(*v.model, v.texture);
                    }
                }
                const std::string animFile = def.get_or("animations", std::string());
                if (!animFile.empty()) {
                    const std::string resolved = resolveAssetPath(animFile, "models");
                    auto set = std::make_shared<AnimationSet>();
                    if (!resolved.empty() && set->loadFromFile(resolved)) v.anims = set;
                    else std::cerr << "[Entities] " << name << ": animations not found: " << animFile << std::endl;
                }
                g_EntityVisuals[name] = v;
            };
            g_EntityLua.bind(lua, host);
        }
        groupslua::install(lua);  // groups.*, hardness.* (GroupsLua.h)
        toolslua::install(lua);   // tools.* (ToolsLua.h): before any mod runs
        // engine.register_random_tick / register_abm / register_lbm: how the world changes by itself
        g_BlockMods.bind(lua, engineTable);
        g_BlockMods.randomTickSpeed = [] {       // the randomTickSpeed game rule (shared by /gamerule)
            const auto it = g_SharedValues.find("gamerule.randomTickSpeed");
            if (it == g_SharedValues.end() || it->second.empty()) return 3;
            try { return std::stoi(it->second); } catch (...) { return 3; }
        };
        engineTable["is_third_person"] = []() { return g_ThirdPerson; };
        // engine.set_hud_visible(on) / engine.is_hud_visible(): the HUD, crosshair and hand (F1)
        engineTable["set_hud_visible"] = [](bool on) { g_HudHidden = !on; };
        // engine.set_hand_hidden(on): no first-person hands or held items (rowing, say)
        engineTable["set_hand_hidden"] = [](bool on) { g_HandHidden = on; };
        // engine.set_offhand_view_hidden(on): the off hand and what it holds are left out of your own view (a game
        // showing that item some other way, such as a small map in the corner)
        // engine.set_third_person_crosshair(on): whether the crosshair shows with the camera behind the player (on)
        engineTable["set_third_person_crosshair"] = [](bool on) { g_ThirdPersonCrosshair = on; };
        engineTable["set_offhand_view_hidden"] = [](bool on) { g_OffhandViewHidden = on; };
        engineTable["set_mainhand_view_hidden"] = [](bool on) { g_MainHandViewHidden = on; };
        // engine.set_item_picture(item [, other]): while set, this player sees `item` (hotbar, inventory, hand) with
        // the picture of the item `other`; without `other` it has its own again
        engineTable["set_item_picture"] = [](const std::string& item, sol::optional<std::string> other) {
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = other ? reg.getBlockId(*other) : 0;
            if (id != 0 && reg.getBlock(id).inventoryLayer >= 0) g_ItemPictureSwap[item] = reg.getBlock(id).inventoryLayer;
            else g_ItemPictureSwap.erase(item);
        };
        // engine.enable_auto_jump(default_on): offers the player the Auto-Jump setting (a game can also say
        // auto_jump = on | off in its game.conf, which the main menu knows before any mod is loaded)
        engineTable["enable_auto_jump"] = [](sol::optional<bool> on) { g_AutoJumpDefault = on.value_or(true) ? 1 : 0; };
        // engine.set_block_name_display(on): the name of the block pointed at, and of the held
        //   item after switching (on by default). engine.get_block_description(name) -> "Oak Log"
        engineTable["set_block_name_display"] = [](bool on) { g_ShowBlockNames = on; };
        engineTable["get_block_description"] = [](const std::string& name) -> std::string {
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = reg.getBlockId(name);

            return id == 0 ? std::string() : blockDisplayName(reg.getBlock(id));
        };
        engineTable["is_hud_visible"] = []() { return !g_HudHidden; };
        engineTable["is_debug_open"] = []() { return g_ShowDebugInfo; };   // F3 info on screen
        engineTable["advanced_tooltips"] = []() { return g_AdvancedTooltips; };   // F3+H
        // engine.get_date() -> { year, month = 1..12, day = 1..31, hour = 0..23 }: this computer's local date
        engineTable["get_date"] = [](sol::this_state ts) {
            const std::time_t now = std::time(nullptr);
            std::tm tm{};
#if defined(_WIN32)
            localtime_s(&tm, &now);
#else
            localtime_r(&now, &tm);
#endif
            sol::state_view lv(ts);
            return lv.create_table_with("year", tm.tm_year + 1900, "month", tm.tm_mon + 1, "day", tm.tm_mday, "hour", tm.tm_hour);
        };
        // engine.set_player_look(yaw, pitch): where the player looks, in degrees (yaw -90 = north,
        //   -Z; 0 = east, +X; pitch 90 = straight up). engine.get_player_look() -> yaw, pitch
        engineTable["set_player_look"] = [](float yaw, float pitch) {
            if (!g_PlayerInstance || !std::isfinite(yaw) || !std::isfinite(pitch)) return false;
            g_PlayerInstance->yaw = yaw;
            // (closer to straight up or down than this, the view maths runs out of precision and nothing draws)
            g_PlayerInstance->pitch = std::clamp(pitch, -89.9f, 89.9f);
            return true;
        };
        engineTable["get_player_look"] = []() -> std::tuple<float, float> {
            if (!g_PlayerInstance) return { -90.0f, 0.0f };
            return { g_PlayerInstance->yaw, g_PlayerInstance->pitch };
        };
        // engine.get_camera_mode() -> "first", "back" or "front"; engine.set_camera_mode(mode) (F5 cycles them)
        engineTable["get_camera_mode"] = []() -> std::string {
            return !g_ThirdPerson ? "first" : (g_ThirdPersonFront ? "front" : "back");
        };
        // engine.set_clipboard(text): puts text on this computer's clipboard
        engineTable["set_clipboard"] = [](const std::string& text) {
            if (text.size() > 32 * 1024) return false;
            glfwSetClipboardString(nullptr, text.c_str());
            return true;
        };
        // engine.set_model_replacement(model, other): creatures using `model` are drawn with `other` in THIS game
        // (a player's own preference: nobody else sees it). Without `other` it goes back to the real one.
        engineTable["set_model_replacement"] = [](const std::string& model, sol::optional<std::string> other) {
            if (model.empty() || model.size() > 200) return false;
            if (other && !other->empty() && other->size() <= 200) g_ModelReplacements[model] = *other;
            else g_ModelReplacements.erase(model);
            return true;
        };
        // engine.set_texture_replacement(texture, other): the same for a creature's skin
        engineTable["set_texture_replacement"] = [](const std::string& texture, sol::optional<std::string> other) {
            if (texture.empty() || texture.size() > 200) return false;
            if (other && !other->empty() && other->size() <= 200) g_TextureReplacements[texture] = *other;
            else g_TextureReplacements.erase(texture);
            return true;
        };
        engineTable["set_camera_mode"] = [](const std::string& mode) {
            if (mode == "first")      { g_ThirdPerson = false; g_ThirdPersonFront = false; }
            else if (mode == "back")  { g_ThirdPerson = true;  g_ThirdPersonFront = false; }
            else if (mode == "front") { g_ThirdPerson = true;  g_ThirdPersonFront = true; }
            else return false;
            return true;
        };

        engineTable["set_block"] = [](int x, int y, int z, const std::string& blockName) {
            if (apiWorld()) {
                BlockId id = BlockRegistry::getInstance().getBlockId(blockName);

                apiWorld()->setBlockAt(glm::ivec3(x, y, z), id);
            }
        };
        // engine.find_block(names, x, y, z, radius) -> x, y, z of the nearest, in loaded and saved land, or nil
        engineTable["find_block"] = [](sol::table names, int x, int y, int z, int radius, sol::this_state ts) {
            sol::variadic_results out;
            std::vector<BlockId> ids;
            for (const auto& kv : names) {
                if (!kv.second.is<std::string>()) continue;
                const BlockId id = BlockRegistry::getInstance().getBlockId(kv.second.as<std::string>());
                if (id != 0) ids.push_back(id);
            }
            glm::ivec3 at;
            if (apiWorld() && apiWorld()->findNearestBlock(ids, glm::ivec3(x, y, z), radius, at))
                for (const int v : {at.x, at.y, at.z}) out.push_back({ts, sol::in_place, v});
            return out;
        };
        engineTable["get_block_name"] = [](int x, int y, int z) -> std::string {
            if (apiWorld()) {
                BlockId id = apiWorld()->getBlockAt(glm::ivec3(x, y, z));

                if (id == 0) return "air";
                return BlockRegistry::getInstance().getBlock(id).name;
            }
            return "air";
        };
        // engine.get_metadata(x, y, z) -> 0..255 (water: flow level in the low 3 bits, 8 = falling)
        // engine.get_light(x, y, z) -> sun, red, green, blue (0..15 each): the light at a block
        engineTable["get_light"] = [](int x, int y, int z) -> std::tuple<int, int, int, int> {
            const uint16_t l = apiWorld() ? apiWorld()->getLightAt(glm::ivec3(x, y, z)) : ChunkData::kFullSky;
            return std::make_tuple(light::sky(l), light::red(l), light::green(l), light::blue(l));
        };
        // engine.get_light_level(x, y, z) -> 0..15: how bright it is there right now (the brightest
        // of block light and sunlight, sunlight lower at night) - for mob spawning, plant growth...
        engineTable["get_light_level"] = [](int x, int y, int z) -> int {
            const uint16_t l = apiWorld() ? apiWorld()->getLightAt(glm::ivec3(x, y, z)) : ChunkData::kFullSky;
            float day = 1.0f;
            if (g_LightingSystem) day = std::max(0.0f, std::min(1.0f, g_LightingSystem->getSunDirection().y * 2.0f + 0.5f));
            const int skyNow = std::max(0, light::sky(l) - std::max(g_SkyDarkness, static_cast<int>(std::lround((1.0f - day) * 11.0f))));
            return std::max(skyNow, std::max(light::red(l), std::max(light::green(l), light::blue(l))));
        };
        // engine.block_light_above(x, y, z [, limit]) -> true if lamp light (not the sky's) brighter than limit reaches there
        engineTable["block_light_above"] = [](int x, int y, int z, sol::optional<int> limit) -> bool {
            return apiWorld() && apiWorld()->blockLightAbove(glm::ivec3(x, y, z), std::clamp(limit.value_or(0), 0, 15));
        };
        // engine.set_smooth_lighting(on) / engine.set_ambient_occlusion(on): how chunks are shaded
        // (both on by default). Every chunk is redrawn.
        engineTable["set_smooth_lighting"] = [](bool on) {
            ChunkMesh::smoothLighting = on;
            if (apiWorld()) apiWorld()->markAllDirty();
        };
        engineTable["set_ambient_occlusion"] = [](bool on) {
            ChunkMesh::ambientOcclusion = on;
            if (apiWorld()) apiWorld()->markAllDirty();
        };
        engineTable["get_metadata"] = [](int x, int y, int z) -> int {
            return apiWorld() ? apiWorld()->getMetadataAt(glm::ivec3(x, y, z)) : 0;
        };
        // engine.set_block_meta(x, y, z, name, meta): block and metadata in one change
        engineTable["set_block_meta"] = [](int x, int y, int z, const std::string& blockName, int meta) {
            if (!apiWorld()) return;
            const BlockId id = BlockRegistry::getInstance().getBlockId(blockName);

            apiWorld()->setBlockWithMetaAt(glm::ivec3(x, y, z), id, static_cast<uint8_t>(meta & 0xFF));
        };
        // engine.register_fluid, register_fluid_reaction, get_fluid, is_fluid_source,
        // list_fluids (Fluids.cpp)
        addFluidLuaApi(lua, engineTable, []() { return apiWorld(); });
        // engine.is_replaceable(x, y, z): air, a fluid or a plant - room to put something
        // engine.is_opaque(x, y, z) -> true for a solid block light can't pass (stone, dirt...):
        // not air, water, plants, leaves or glass. (Grass under one turns to dirt.)
        engineTable["is_opaque"] = [](int x, int y, int z) {
            if (!apiWorld()) return false;
            const BlockId id = apiWorld()->getBlockAt(glm::ivec3(x, y, z));

            if (id == 0 || FluidRegistry::get().forBlock(id)) return false;
            const auto& b = BlockRegistry::getInstance().getBlock(id);
            return b.isWalkable && !b.isTransparent && !b.isCutout;
        };
        multiblock::install(engineTable, []() { return apiWorld(); });   // multi-part blocks (MultiblockLua.h)
        engineTable["is_replaceable"] = [](int x, int y, int z) {
            if (!apiWorld()) return false;
            const BlockId id = apiWorld()->getBlockAt(glm::ivec3(x, y, z));

            if (id == 0) return true;
            const auto& prop = BlockRegistry::getInstance().getBlock(id);
            return FluidRegistry::get().forBlock(id) != nullptr || prop.pattern == "plantlike";
        };
        // engine.register_item_use(item, function(pointed) ... end)
        //   Right-clicking with `item` in the active hotbar slot calls fn instead of placing it.
        //   pointed = { item, slot, count,
        //               under = {x,y,z,name} (block looked at, or nil),
        //               above = {x,y,z}      (the space in front of it),
        //               fluid = {x,y,z,name,source} (water looked at first, or nil),
        //               player = {x,y,z} (feet) }
        //   Return true when the click was used (false lets the block be placed as normal).
        //   Optional third argument { cooldown = seconds }: after a use that returned true the item is on cooldown (see hotbar.set_cooldown).
        engineTable["register_item_use"] = [](const std::string& item, sol::protected_function fn, sol::optional<sol::table> opts) {
            g_ItemUseHandlers[item] = std::move(fn);
            if (opts) { const double c = (*opts).get_or("cooldown", 0.0); if (c > 0) itemcd::useCost()[item] = c; else itemcd::useCost().erase(item); }
        };
        // engine.register_item_release(item, function(info) ... end)
        //   The other half of holding right-click with `item` in the hand (a bow, a fishing rod, a spyglass...).
        //   Called once when the button is let go, or when the hold is broken (another slot, a screen opens).
        //   info = { item, slot, count, held = seconds the button was held, cancelled = true when it was broken
        //            rather than let go, sneaking, player = {x,y,z} (feet) }
        //   The hold starts on the right-click press, before/alongside engine.register_item_use's handler.
        //   Client-side like register_item_use: send the shot to the server yourself (engine.send_to_server).
        engineTable["register_item_release"] = [](const std::string& item, sol::protected_function fn) {
            g_ItemReleaseHandlers[item] = std::move(fn);
        };
        // engine.get_item_hold() -> seconds the right button has been held on an item that has a release handler (0 = not holding)
        engineTable["get_item_hold"] = []() { return g_ItemHoldSeconds; };
        // ---- Shared values: decided by whoever runs the world, seen by every player ----
        // engine.is_authority() -> true in singleplayer and when hosting; false when joined to
        //   someone else's world/server (then their Lua decides, e.g. the weather)
        // engine.is_flying() / engine.set_flying(on): creative flying (double-tap Jump). Only
        // in a game mode that may fly; set_flying returns false otherwise. engine.set_fly_allowed(false) turns
        // double-tap flying off (e.g. for a parkour map), true turns it back on.
        engineTable["is_flying"] = []() { return g_Flying; };
        engineTable["set_flying"] = [](bool on) {
            if (on && !(gamemodes::local().can_fly && g_FlyAllowed)) return false;
            g_Flying = on;
            return true;
        };
        engineTable["set_fly_allowed"] = [](bool on) { g_FlyAllowed = on; if (!on) g_Flying = false; };
        engineTable["is_authority"] = []() { return g_Client.state() != GameClient::State::Joined; };
        // engine.set_shared(key, value) -> true; false when joined (only the server sets them)
        engineTable["set_shared"] = [](const std::string& key, const std::string& value) {
            if (g_Client.state() == GameClient::State::Joined || key.empty()) return false;
            const auto it = g_SharedValues.find(key);
            if (it != g_SharedValues.end() && it->second == value) return true;
            g_SharedValues[key] = value;
            g_SharedChanged.push_back(key);
            if (g_Server.running()) g_Server.setShared(key, value);   // LAN players get it too
            return true;
        };
        // engine.get_shared(key) -> value, or "" if never set
        engineTable["get_shared"] = [](const std::string& key) -> std::string {
            if (g_Client.state() == GameClient::State::Joined) return g_Client.getShared(key);
            const auto it = g_SharedValues.find(key);
            return it == g_SharedValues.end() ? std::string() : it->second;
        };
        // engine.get_player_position() -> x, y, z (feet) of this game's player
        engineTable["get_player_position"] = []() {
            return std::make_tuple(g_PlayerPosition.x, g_PlayerPosition.y, g_PlayerPosition.z);
        };
        // ---- Survival building blocks (mods/survival uses these; any game can) ----
        // engine.set_creative(bool) / engine.is_creative()
        //   creative: blocks break instantly, placing is free, the creative menu opens
        //   survival: hold to dig (hardness, tools), placing uses up the stack, no creative menu
        //   On a server, the server decides (only its operators can change modes): switching to
        //   anything but the mode the server gave you is refused and returns false.
        // ---- First-person hand (FirstPerson.h) ----
        // engine.set_first_person_hand(on): show the held block / arm in first person (default on)
        engineTable["set_first_person_hand"] = [](bool on) { g_FirstPerson.enabled = on; };
        // engine.set_third_person_item(on [, right_bone [, left_bone]]): show what's held in the
        // player model's hand in F5 (default on), and which bone is the hand (its bottom end)
        engineTable["set_third_person_item"] = [](bool on, sol::optional<std::string> r, sol::optional<std::string> l) {
            g_FirstPerson.showInThirdPerson = on;
            if (r) g_FirstPerson.rightHandBones.insert(g_FirstPerson.rightHandBones.begin(), *r);
            if (l) g_FirstPerson.leftHandBones.insert(g_FirstPerson.leftHandBones.begin(), *l);
        };
        // engine.set_first_person_arm({ right = "bone", left = "bone", color = { r, g, b } }):
        // which bone of g_PlayerModel is the arm shown when the hand is empty (with everything
        // attached to it), and the colour of the plain arm used if the model has none
        engineTable["set_first_person_arm"] = [](sol::table t) {
            sol::optional<std::string> r = t["right"];
            sol::optional<std::string> l = t["left"];
            if (r) g_FirstPerson.rightArmBones.insert(g_FirstPerson.rightArmBones.begin(), *r);
            if (l) g_FirstPerson.leftArmBones.insert(g_FirstPerson.leftArmBones.begin(), *l);
            sol::optional<sol::table> c = t["color"];
            if (c) {
                glm::vec3 col((*c)[1].get_or(0.88f), (*c)[2].get_or(0.69f), (*c)[3].get_or(0.55f));
                if (col.r > 1.0f || col.g > 1.0f || col.b > 1.0f) col /= 255.0f;
                g_FirstPerson.skinColor = col;
            }
        };
        // engine.set_first_person_offset(x, y, z [, pitch, yaw, roll [, offhand]]): move what is in the hand (or, with
        // offhand = true, in the other one) from where it rests; no arguments puts the main hand back
        engineTable["set_first_person_offset"] = [](sol::optional<float> x, sol::optional<float> y, sol::optional<float> z,
                                                    sol::optional<float> pitch, sol::optional<float> yaw, sol::optional<float> roll,
                                                    sol::optional<bool> offhand) {
            FirstPersonView& view = offhand.value_or(false) ? g_FirstPersonOff : g_FirstPerson;
            view.offset = glm::vec3(x.value_or(0.0f), y.value_or(0.0f), z.value_or(0.0f));
            view.offsetTurn = glm::vec3(pitch.value_or(0.0f), yaw.value_or(0.0f), roll.value_or(0.0f));
        };
        // engine.set_held_item_raised(on [, offhand]): what you hold is being raised (a guard): others see the item's
        // item_display.third_person_raised pose
        engineTable["set_held_item_raised"] = [](bool on, sol::optional<bool> offhand) {
            (offhand.value_or(false) ? g_FirstPersonOff : g_FirstPerson).raised = on;
        };
        // engine.swing_hand(): play the hand swing (e.g. when a mod's item is used)
        engineTable["swing_hand"] = []() { g_FirstPerson.swing(); };
        // engine.get_swing() -> 0..1 how far through the current swing (0.3 s), or -1 when not
        // swinging. The player model uses it to swing its arm in third person.
        engineTable["get_swing"] = []() { return g_FirstPerson.swingProgress(); };
        // engine.is_left_handed(): the player's Main Hand setting
        engineTable["is_left_handed"] = []() { return settingInt("main_hand", 0) == 1; };
        // engine.set_place_repeat(seconds): holding right-click places / uses again this often
        // (Minecraft: 0.2). 0 = one per click.
        engineTable["set_place_repeat"] = [](float seconds) { g_PlaceRepeatSeconds = std::max(0.0f, seconds); };
        // engine.set_entity_reach(blocks): how far this player can hit or use an entity (default 4.5; 1 .. 6)
        engineTable["set_entity_reach"] = [](float blocks) { g_EntityReach = std::clamp(blocks, 1.0f, 6.0f); };
        // engine.set_block_reach(blocks): how far this player can dig, place and use blocks (default 6; 1 .. 8)
        engineTable["set_block_reach"] = [](float blocks) { if (std::isfinite(blocks)) g_BlockReach = std::clamp(blocks, 1.0f, 8.0f); };
        // v43: game modes (GameModes.h). engine.set_game_mode("adventure"), engine.register_game_mode(...) and the rest come from
        // GameModesLua.h; set_creative(true/false) is "creative"/"survival" and keeps working.
        static const auto applyLocalMode = [](const std::string& mode) -> bool {
            if (!gamemodes::exists(mode)) return false;
            if (g_Client.state() == GameClient::State::Joined && !g_Client.gameMode().empty() && mode != g_Client.gameMode()) {
                std::cout << "[Game mode] Refused: on this server only operators can change your game mode" << std::endl;
                return false;
            }
            gamemodes::localMode() = mode;
            g_Creative = gamemodes::get(mode).creative;
            g_Dig = DigState{};
            if (!g_Creative && g_Inventory.isCreativeOpen()) g_Inventory.setCreativeOpen(false);
            return true;
        };
        gamemodes_lua::install(engineTable, applyLocalMode);
        blockrules_lua::install(engineTable);
        camera_lua::install(lua);   // v43: the `camera` table
        engineTable["set_creative"] = [](bool on) -> bool {
            if (g_Client.state() == GameClient::State::Joined && !g_Client.gameMode().empty() &&
                on == gamemodes::get(g_Client.gameMode()).creative) return true;   // (already what the server gave you)
            return applyLocalMode(on ? "creative" : "survival");
        };
        engineTable["is_creative"] = []() { return g_Creative; };
        // engine.get_server_game_mode() -> "survival" / "creative" (what the server gave you), or nil
        // when you're not on a server (then your own game decides)
        engineTable["get_server_game_mode"] = [](sol::this_state ts) -> sol::object {
            if (g_Client.state() != GameClient::State::Joined || g_Client.gameMode().empty()) return sol::make_object(ts, sol::lua_nil);
            return sol::make_object(ts, g_Client.gameMode());
        };
        // engine.is_operator() -> true in singleplayer and when hosting; on a server, whether you're one of its operators
        engineTable["is_operator"] = []() {
            return g_Client.state() == GameClient::State::Joined ? g_Client.isOperator() : true;
        };
        // engine.set_footstep_distance(blocks): how far you walk between footstep sounds (1.3)
        engineTable["set_footstep_distance"] = [](float blocks) { g_FootstepDistance = std::clamp(blocks, 0.3f, 10.0f); };
        // engine.set_plant_waterlogging(false): bit 0 of a see-through block's metadata is not water (BlockShape.h)
        engineTable["set_plant_waterlogging"] = [](bool on) { shape::g_plantWaterlogging = on; };

        // engine.get_player_state() -> { x, y, z, vx, vy, vz, yaw, pitch, on_ground, moving,
        //   sprinting, sneaking, jumping, feet_fluid, head_fluid }   (fluid names or nil)
        engineTable["get_player_state"] = [](sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            Player* p = g_PlayerInstance;
            if (!p) return sol::make_object(lv, sol::lua_nil);
            sol::table t = lv.create_table();
            t["x"] = p->position.x; t["y"] = p->position.y; t["z"] = p->position.z;
            t["vx"] = p->velocity.x; t["vy"] = p->velocity.y; t["vz"] = p->velocity.z;
            t["yaw"] = p->yaw; t["pitch"] = p->pitch;
            t["on_ground"] = p->isGrounded;
            t["gliding"] = g_LocalPhysics.glide;
            t["swimming"] = p->swimming;
            const uint8_t k = g_LastMoveKeys;
            const bool moving = (k & (MoveInput::Forward | MoveInput::Back | MoveInput::Left | MoveInput::Right)) != 0;
            t["moving"] = moving;
            t["sprinting"] = moving && (k & MoveInput::Sprint) != 0;
            t["sneaking"] = (k & MoveInput::Sneak) != 0;
            t["jumping"] = (k & MoveInput::Jump) != 0;
            t["flying"] = g_Flying;
            if (apiWorld()) {
                auto fluidAt = [](const glm::vec3& v) -> const FluidDef* {
                    FluidRegistry::get().ensureFresh();
                    const glm::ivec3 c(static_cast<int>(std::floor(v.x)), static_cast<int>(std::floor(v.y)), static_cast<int>(std::floor(v.z)));
                    return FluidRegistry::get().cell(apiWorld()->getBlockAt(c), apiWorld()->getMetadataAt(c)).fluid;     // (waterlogged too)
                };
                if (const FluidDef* f = fluidAt(p->position + glm::vec3(0.0f, 0.1f, 0.0f))) t["feet_fluid"] = f->name;
                if (const FluidDef* f = fluidAt(p->eyePosition())) t["head_fluid"] = f->name;
            }
            return t;
        };
        // engine.set_player_position(x, y, z) -> true; false when joined to a server
        engineTable["set_player_position"] = [](float x, float y, float z) {
            if (!g_PlayerInstance || g_Client.state() == GameClient::State::Joined) return false;
            g_PlayerInstance->position = glm::vec3(x, y, z);
            g_PlayerInstance->velocity = glm::vec3(0.0f);
            return true;
        };
        // engine.add_player_velocity(vx, vy, vz): a push (knockback) to this game's own player - a joined player's
        // game may push them too (they move themselves).
        engineTable["add_player_velocity"] = [](float x, float y, float z) {
            if (!g_PlayerInstance || !std::isfinite(x + y + z)) return false;
            g_PlayerInstance->velocity += glm::vec3(x, y, z);
            return true;
        };
        // engine.respawn_player(x, y, z): back to a spawn point. When joined, the server
        // moves you to its spawn instead (the coordinates are ignored).
        // Like Minecraft, respawning is in the overworld (wherever you died), unless `dimension`
        // says otherwise (a respawn anchor's): engine.respawn_player(x, y, z [, dimension])
        engineTable["respawn_player"] = [&lua](sol::optional<float> x, sol::optional<float> y, sol::optional<float> z,
                                               sol::optional<std::string> dimension) {
            if (g_Client.state() == GameClient::State::Joined) { g_Client.sendCommand("respawn"); return true; }
            if (!g_PlayerInstance || !x || !y || !z) return false;
            // the dimension: the one given, else where the dimension we died in sends us (its
            // `respawn`: the overworld by default) - at that dimension's spawn if it isn't the overworld
            glm::vec3 at(*x, *y, *z);
            std::string d;
            if (dimension) d = DimensionWorlds::norm(*dimension);
            else if (g_WorldInstance) {
                d = dims::respawnDimension(g_WorldInstance->dimension());
                if (!d.empty()) at = dims::Registry::get().type(d).spawn;
            }
            if (g_WorldInstance && g_WorldInstance->dimension() != d) return changeLocalDimension(lua, d, at);
            if (!dimension && !d.empty()) { g_PlayerInstance->position = at; g_PlayerInstance->velocity = glm::vec3(0.0f); return true; }
            g_PlayerInstance->position = glm::vec3(*x, *y, *z);
            g_PlayerInstance->velocity = glm::vec3(0.0f);
            return true;
        };
        // engine.set_player_controls{ move = bool, jump = bool, sprint = bool, sneak = bool }
        //   e.g. sprint = false when hungry, everything false while dead. Missing = unchanged.
        engineTable["set_player_controls"] = [](sol::table t) {
            auto flag = [&t](const char* name, uint8_t bits) {
                sol::optional<bool> on = t[name];
                if (!on) return;
                if (*on) g_MoveKeyMask |= bits; else g_MoveKeyMask &= static_cast<uint8_t>(~bits);
            };
            flag("move", MoveInput::Forward | MoveInput::Back | MoveInput::Left | MoveInput::Right);
            flag("jump", MoveInput::Jump);
            flag("sprint", MoveInput::Sprint);
            flag("sneak", MoveInput::Sneak);
        };

        // engine.get_storage(key) -> text or nil; engine.set_storage(key, text or nil)
        //   saved with the world (singleplayer and hosting; kept in memory when joined)
        engineTable["get_storage"] = [](const std::string& key, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            const auto it = g_ModStorage.find(key);
            if (it == g_ModStorage.end()) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, it->second);
        };
        engineTable["set_storage"] = [](const std::string& key, sol::optional<std::string> value) {
            if (value) g_ModStorage[key] = *value; else g_ModStorage.erase(key);
            g_ModStorageDirty = true;
        };

        // engine.set_dig_crack_texture(file, stages): the crack drawn on a block being dug, a
        //   vertical strip of `stages` square pictures (first stage at the top), like
        //   Minecraft's destroy stages. "" goes back to the plain darkening box.
        // Leave out `stages` to count them from the picture (height / width), 
        //   crack_anylength.png - which the engine also uses by itself if the game has one.
        // engine.set_dig_delay(seconds [, instant_seconds]) - the pause before the next block can be dug: after an
        //   ordinary block, and after one that breaks at once (both 0.25 unless changed)
        // engine.set_dig_speed(factor) - this player digs that many times as fast (1 = normal)
        // engine.set_icon_turn(turn) - which way block icons (hotbar, inventory, every screen) are turned:
        // "left" = the engine's own view (a block's +Z face on the left), "right" = that face on the
        // right, or any number of degrees. engine.set_icon_turn(turn, block) turns that one block's icon further
        // (180 shows a face on its -Z side). engine.get_icon_turn() -> degrees. All back on leaving a world.
        engineTable["set_icon_turn"] = [](sol::object turn, sol::optional<std::string> block) {
            float degrees = 0.0f;
            if (turn.get_type() == sol::type::number) degrees = turn.as<float>();
            else if (turn.get_type() == sol::type::string && turn.as<std::string>() == "right") degrees = 90.0f;
            else if (!(turn.get_type() == sol::type::string && turn.as<std::string>() == "left")) return false;
            if (!std::isfinite(degrees)) return false;
            degrees = std::fmod(degrees, 360.0f);
            if (degrees < 0.0f) degrees += 360.0f;
            if (!block) { modelitem::g_iconTurn = degrees; return true; }
            const BlockId id = BlockRegistry::getInstance().getBlockId(*block);
            if (id == 0) return false;
            modelitem::g_blockTurns[id] = degrees;
            return true;
        };
        engineTable["get_icon_turn"] = []() { return modelitem::g_iconTurn; };
        engineTable["set_dig_speed"] = [](float factor) {
            g_DigSpeed = std::isfinite(factor) ? std::max(0.05f, std::min(factor, 20.0f)) : 1.0f;
        };
        // engine.set_player_hidden(on) - this player's body and hand are drawn for nobody (armour and held things still show)
        engineTable["set_player_hidden"] = [](bool on, sol::optional<bool> keepSkin) {
            const bool blank = on && !keepSkin.value_or(false);
            if (skins::hidden() != blank) { skins::hidden() = blank; ++skins::revision(); }
        };
        // engine.get_last_address() / engine.set_last_address(text): what was last typed into a connect box (settings.txt)
        engineTable["get_last_address"] = []() -> std::string {
            const auto it = g_Settings.find("last_address");
            return it == g_Settings.end() ? std::string() : it->second;
        };
        engineTable["set_last_address"] = [](const std::string& address) {
            std::string clean;
            for (char ch : address) if (static_cast<unsigned char>(ch) > 32 && clean.size() < 120) clean += ch;
            g_Settings["last_address"] = clean;
            saveSettings();
        };
        engineTable["set_dig_delay"] = [](float seconds, sol::optional<float> instant) {
            g_DigDelay = std::max(0.0f, std::min(seconds, 2.0f));
            g_DigDelayInstant = std::max(0.0f, std::min(instant.value_or(seconds), 2.0f));
        };
        // engine.set_block_crack(key, x, y, z, progress [, seconds]) - show the digging cracks on a block (progress
        //   0..1) for `seconds` (default 1); progress <= 0 takes it away. Only this player sees it.
        engineTable["set_block_crack"] = [](const std::string& key, int x, int y, int z, float progress,
                                            sol::optional<float> seconds) {
            if (!(progress > 0.0f)) { g_BlockCracks.erase(key); return; }
            if (g_BlockCracks.size() >= 64 && !g_BlockCracks.count(key)) return;
            g_BlockCracks[key] = BlockCrack{ glm::ivec3(x, y, z), std::min(progress, 1.0f),
                                             glfwGetTime() + std::max(0.05f, std::min(seconds.value_or(1.0f), 30.0f)) };
        };
        engineTable["set_dig_crack_texture"] = [](const std::string& path, sol::optional<int> stages) {
            g_CrackTexture = path.empty() ? 0 : loadStandardTexture(path);
            int n = stages.value_or(0);
            if (g_CrackTexture != 0 && n <= 0) {
                int w = 0, h = 0;
                rhi::nativeTextureSize(g_CrackTexture, w, h);
                n = (w > 0 && h >= w) ? h / w : 1;
            }
            g_CrackStages = std::clamp(n > 0 ? n : 10, 1, 64);
            return g_CrackTexture != 0 || path.empty();
        };
        // ---- Sound (Audio.h): sound.* ----
        auto soundTable = lua.create_named_table("sound");
        // sound.play(name [, { pos = {x,y,z}, gain, pitch, loop, group, max_distance }]) -> handle / nil
        //   name: "my_mod_click" plays my_mod_click.ogg/.wav (or a random .1/.2/... variant)
        //   from any mod's folder or sounds/ folder. With `pos` it's heard from that place.
        //   group: "effects" (default), "ambient", "music" or "ui" - each has its own volume.
        // sound.play(name [, opts]); the sandboxed copy is what client mods get (ClientMods.cpp):
        // it only plays files inside the sound folders (AudioSystem::findFiles)
        auto playSound = [](const std::string& name, sol::optional<sol::table> opts, sol::this_state ts,
                            bool sandboxed) -> sol::object {
            sol::state_view lv(ts);
            SoundParams p;
            p.sandboxed = sandboxed;
            if (opts) {
                const sol::table& o = *opts;
                p.gain = o.get_or("gain", 1.0f);
                p.pitch = o.get_or("pitch", 1.0f);
                p.loop = o.get_or("loop", false);
                p.group = o.get_or("group", std::string("effects"));
                p.maxDistance = o.get_or("max_distance", 24.0f);
                p.refDistance = o.get_or("ref_distance", 2.0f);
                sol::optional<sol::table> pos = o["pos"];
                if (pos) {
                    p.positional = true;
                    p.position = glm::vec3(pos->get_or("x", 0.0f), pos->get_or("y", 0.0f), pos->get_or("z", 0.0f));
                }
            }
            const int h = g_Audio.play(name, p);
            if (h == 0) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, h);
        };
        soundTable["play"] = [playSound](const std::string& name, sol::optional<sol::table> opts, sol::this_state ts) {
            return playSound(name, opts, ts, false);
        };
        soundTable["__play_sandboxed"] = [playSound](const std::string& name, sol::optional<sol::table> opts, sol::this_state ts) {
            return playSound(name, opts, ts, true);
        };
        soundTable["stop"] = [](int h) { g_Audio.stop(h); };
        // sound.stop_all([group], [name]): everything playing, or only one group's / one sound's
        soundTable["stop_all"] = [](sol::optional<std::string> group, sol::optional<std::string> name) {
            g_Audio.stopMatching(group.value_or(""), name.value_or(""));
        };
        // sound.fade(handle, gain, seconds): to 0 stops it at the end
        soundTable["fade"] = [](int h, float gain, sol::optional<float> seconds) { g_Audio.fade(h, gain, seconds.value_or(1.0f)); };
        soundTable["set_gain"] = [](int h, float gain) { g_Audio.setGain(h, gain); };
        soundTable["set_pitch"] = [](int h, float pitch) { g_Audio.setPitch(h, pitch); };
        soundTable["set_position"] = [](int h, float x, float y, float z) { g_Audio.setPosition(h, glm::vec3(x, y, z)); };
        soundTable["is_playing"] = [](int h) { return g_Audio.isPlaying(h); };
        soundTable["exists"] = [](const std::string& name) { return g_Audio.soundExists(name); };
        soundTable["__exists_sandboxed"] = [](const std::string& name) { return g_Audio.soundExists(name, true); };
        soundTable["is_available"] = []() { return g_Audio.available(); };
        // sound.play_music(name [, { fade = 2, loop = false, gain = 1 }]) - streamed, crossfades
        soundTable["play_music"] = [](const std::string& name, sol::optional<sol::table> opts) {
            float fade = 2.0f, gain = 1.0f;
            bool loop = false;
            if (opts) { fade = opts->get_or("fade", fade); loop = opts->get_or("loop", loop); gain = opts->get_or("gain", gain); }
            return g_Audio.playMusic(name, fade, loop, gain) != 0;
        };
        soundTable["stop_music"] = [](sol::optional<float> fade) { g_Audio.stopMusic(fade.value_or(2.0f)); };
        soundTable["get_music"] = []() { return g_Audio.currentMusic(); };
        // sound.set_volume(group, 0..1) / sound.get_volume(group): "master", "music", "effects",
        //   "ambient", "ui" (the Settings sliders change the same values)
        soundTable["set_volume"] = [](const std::string& group, float v) { g_Audio.setVolume(group, v); };
        soundTable["get_volume"] = [](const std::string& group) { return g_Audio.volume(group); };

        // engine.find_texture(name) -> full path, or nil if no such picture (looks in the game's
        //   textures, the calling mod's folder and every loaded mod's folder)
        engineTable["find_texture"] = [](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            const std::string found = findTextureFile(name);
            if (found.empty()) return sol::make_object(lv, sol::lua_nil);
            return sol::make_object(lv, found);
        };
        // engine.set_inventory_open(bool) / engine.is_inventory_open(): a mod's inventory screen
        //   (frees the mouse while open; clicks go to handle_inventory_click)
        engineTable["set_inventory_open"] = [window](bool open) {
            g_LuaInventoryOpen = open;
            glfwSetInputMode(window, GLFW_CURSOR, open ? GLFW_CURSOR_NORMAL : GLFW_CURSOR_DISABLED);
        };
        engineTable["is_inventory_open"] = []() { return g_LuaInventoryOpen; };
        // engine.get_dig_progress() -> progress (0..1), x, y, z - or nil when not digging
        engineTable["get_dig_progress"] = []() -> std::tuple<sol::optional<float>, int, int, int> {
            if (!g_Dig.active) return { sol::nullopt, 0, 0, 0 };
            return { g_Dig.progress, g_Dig.pos.x, g_Dig.pos.y, g_Dig.pos.z };
        };
        // engine.override_block(name, { hardness, tool, needs_tool, drops, tool_type, tool_speed,
        // in_creative, waterlog, always_wet, current, walkable, selectable }) - change a block another mod registered ( override_item)
        engineTable["override_block"] = [](const std::string& name, sol::table props) {
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = reg.getBlockId(name);

            if (id == 0) return false;
            BlockProperty b = reg.getBlock(id);
            applyDigProperties(b, props);
            applySoundProperties(b, props);
            applyLightProperties(b, props);
            applySelectionBox(b, props);
            sol::optional<std::string> biome = props["biome_tint"];
            if (biome) b.biomeTint = (*biome == "grass") ? 0 : (*biome == "foliage") ? 1 : (*biome == "water") ? 2 : -1;
            { sol::object rr = props["random_rotation"]; if (rr.valid() && rr.get_type() != sol::type::lua_nil) b.randomRotate = randrot::parse(rr); }
            b.in_creative = props.get_or("in_creative", b.in_creative);
            b.creativeDig = props.get_or("creative_dig", b.creativeDig);
            b.randomOffset = props.get_or("random_offset", b.randomOffset);
            b.filterSunlight = props.get_or("filter_sunlight", b.filterSunlight);
            b.isWalkable = props.get_or("walkable", b.isWalkable);       // (on this computer: what its own player bumps into and aims at)
            b.isSelectable = props.get_or("selectable", b.isSelectable);
            b.slipperiness = std::clamp(props.get_or("slipperiness", b.slipperiness), 0.0f, 1.0f);
            b.bounce = std::clamp(props.get_or("bounce", b.bounce), 0.0f, 1.0f);
            b.speedFactor = std::clamp(props.get_or("speed_factor", b.speedFactor), 0.05f, 4.0f);
            b.jumpFactor = std::clamp(props.get_or("jump_factor", b.jumpFactor), 0.0f, 4.0f);
            b.wallSlide = std::clamp(props.get_or("wall_slide", b.wallSlide), 0.0f, 20.0f);
            b.waterlog = props.get_or("waterlog", b.waterlog);
            b.alwaysWet = props.get_or("always_wet", b.alwaysWet);
            b.current = std::clamp(props.get_or("current", b.current), -20.0f, 20.0f);
            // description = the name players see (the language support changes it with the language)
            if (sol::optional<std::string> d = props["description"]) b.description = *d;
            reg.registerBlock(b);
            return true;
        };
        // engine.list_blocks() -> { "stone", "dirt", ... } every registered block (and item)
        engineTable["list_blocks"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            auto& reg = BlockRegistry::getInstance();
            int n = 1;
            for (size_t id = 1; id < reg.getAllBlocks().size(); ++id) {
                const auto& b = reg.getBlock(static_cast<BlockId>(id));
                if (!b.name.empty() && b.name != "air" && reg.getBlockId(b.name) == id) t[n++] = b.name;
            }
            return t;
        };
        // engine.get_block_def(name) -> { name, hardness (by hand, s), tool, needs_tool, drops,
        //   tool_type, tool_speed, solid, item } or nil
        // engine.get_animation_time() -> seconds on the clock every animated picture follows (the same clock for all of them)
        engineTable["get_animation_time"] = []() { return animationClock(); };
        // engine.get_animation(block) -> { frames, frame_time, cycle } of a block's animated picture, or nil when it has none
        engineTable["get_animation"] = [](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = reg.getBlockId(name);
            if (id == 0) return sol::make_object(lv, sol::lua_nil);
            const BlockProperty& b = reg.getBlock(id);
            const auto& anims = layerAnimations();
            for (int f : { 5, 4, 2, 0, 1, 3 }) {                       // the front first: that is where a screen is
                const int layer = b.faces[f].baseLayer;
                if (layer >= 0 && layer < static_cast<int>(anims.size()) && anims[layer].frames > 1) {
                    sol::table t = lv.create_table();
                    t["frames"] = anims[layer].frames;
                    t["frame_time"] = anims[layer].frameTime;
                    t["cycle"] = anims[layer].frames * anims[layer].frameTime;
                    return sol::make_object(lv, t);
                }
            }
            return sol::make_object(lv, sol::lua_nil);
        };
        engineTable["get_block_def"] = [](const std::string& name, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            auto& reg = BlockRegistry::getInstance();
            const BlockId id = reg.getBlockId(name);

            if (id == 0) return sol::make_object(lv, sol::lua_nil);
            const BlockProperty& b = reg.getBlock(id);
            sol::table t = lv.create_table();
            t["name"] = b.name;
            t["hardness"] = blockHardness(b);
            t["tool"] = blockTool(b);
            t["needs_tool"] = blockNeedsTool(b);
            t["drops"] = b.dropsSet ? b.drops : b.name;
            t["pick"] = b.pick.empty() ? b.name : b.pick;
            t["tool_type"] = b.toolType;
            t["tool_speed"] = b.toolSpeed;
            t["solid"] = b.isWalkable;
            t["pattern"] = b.pattern;
            t["transparent"] = b.isTransparent;
            t["item"] = !b.inventoryImage.empty();
            t["placeable"] = b.inventoryImage.empty() || b.placeable;
            t["has_sounds"] = !b.soundFootstep.name.empty() || !b.soundDig.name.empty() ||
                              !b.soundDug.name.empty() || !b.soundPlace.name.empty();
            t["description"] = blockDisplayName(b);
            t["full_name"] = blockFullName(b);
            return t;
        };

        // engine.is_outdoors(x, y, z) -> true if nothing is above (rain reaches it)
        engineTable["is_outdoors"] = [](int x, int y, int z) {
            return apiWorld() && apiWorld()->hasSkyAbove(glm::ivec3(x, y, z));
        };
        // engine.give_item(name [, count]) -> true if it fit: into a slot holding the same item,
        // else the first empty slot
        engineTable["give_item"] = [](const std::string& name, sol::optional<int> count) {
            return giveHotbarItem(name, count.value_or(1));
        };

        engineTable["draw_text"] = [window, fontProgram](std::string text, float x, float y) {
            if (g_FontRenderer) {
                Dimensions2D windowSize;
                glfwGetFramebufferSize(window, &windowSize.width, &windowSize.height);
                g_FontRenderer->renderText(fontProgram, text, x, y, 1.0f, 1.0f, glm::vec4(1.0f), windowSize);
            }
        };

        engineTable["get_worlds"] = [&lua]() {
            auto worlds = getAvailableWorlds();
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& w : worlds) t[idx++] = w;
            return t;
        };

        engineTable["get_active_world"] = []() { return g_ActiveWorldName; };
        engineTable["set_active_world"] = [](std::string name) { g_ActiveWorldName = name; };
        engineTable["quit"] = [window]() { glfwSetWindowShouldClose(window, true); };

        // Pause menu controls (used by pause_menu.lua)
        engineTable["is_paused"] = []() { return g_Paused; };
        engineTable["pause"] = [window]() {
            if (g_CurrentGameState != GameState::PLAYING) return;
            g_Paused = true;
            glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
        };
        engineTable["resume"] = [window]() {
            g_Paused = false;
            g_SettingsInGame = false;
            glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_DISABLED);
        };

        // ---- Settings (used by settings_menu.lua and pause_menu.lua) ----
        // engine.open_settings() - from the pause menu (the title screen's Settings button opens it too)
        engineTable["open_settings"] = [&lua]() {
            if (g_CurrentGameState == GameState::PLAYING) {
                g_Paused = true;
                g_SettingsInGame = true;
            } else {
                g_CurrentGameState = GameState::SETTINGS;
            }
            callLuaUI(&lua, "on_settings_opened");
        };
        engineTable["close_settings"] = []() { closeSettings(); };
        engineTable["is_in_game"] = []() { return g_CurrentGameState == GameState::PLAYING; };
        // engine.menu_action(id) -> true: what a title screen button does: "play" (the world list), "multiplayer", "settings",
        // "mods", "language", "texturepacks", "update" (the download page of a new version), "quit"
        engineTable["menu_action"] = [&lua, window](const std::string& id) {
            if (g_CurrentGameState != GameState::MENU) return false;
            if (id == "play") { g_CurrentGameState = GameState::WORLD_SELECT; callLuaUI(&lua, "on_world_select_opened"); }
            else if (id == "multiplayer") { g_CurrentGameState = GameState::MULTIPLAYER; callLuaUI(&lua, "on_multiplayer_opened"); }
            else if (id == "mods") { g_CurrentGameState = GameState::MODS; callLuaUI(&lua, "on_mods_opened"); }
            else if (id == "language") { g_CurrentGameState = GameState::LANGUAGE; callLuaUI(&lua, "on_language_opened"); }
            else if (id == "texturepacks") { g_CurrentGameState = GameState::TEXTURE_PACKS; callLuaUI(&lua, "on_texture_packs_opened"); }
            else if (id == "settings") { g_CurrentGameState = GameState::SETTINGS; callLuaUI(&lua, "on_settings_opened"); }
            else if (id == "update") {
                if (g_Updates && !g_Updates->info().download.empty() && !weblink::open(g_Updates->info().download))
                    std::cerr << "[Update] Couldn't open " << g_Updates->info().download << std::endl;
            }
            else if (id == "quit") glfwSetWindowShouldClose(window, true);
            else return false;
            return true;
        };
        // engine.get_loading_info() -> the numbers and names the loading screen (loading.lua) shows:
        //   { progress 0..1, elapsed, world, game, multiplayer, address, spawn_placed, spawn_waiting, reloading, backdrop, chunks_done, chunks_total, radius,
        //     travel (true while crossing into another dimension), dimension, from_dimension }
        engineTable["get_loading_info"] = [&lua]() {
            sol::table t = lua.create_table();
            t["progress"] = g_LoadingProgress;
            t["elapsed"] = static_cast<float>(glfwGetTime() - g_LoadStartTime);
            t["world"] = g_ActiveWorldName;
            t["game"] = g_ActiveGameFolder;
            const bool online = g_Client.state() == GameClient::State::Joined;
            t["multiplayer"] = online;
            t["address"] = online ? g_Client.address() : std::string();
            t["spawn_placed"] = g_SpawnPlaced;
            t["spawn_waiting"] = g_SpawnChunkWaiting;
            t["reloading"] = g_Reload.pending;
            t["backdrop"] = g_LoadingBackdrop;
            t["travel"] = g_LoadingTravel;                 // a trip to another dimension
            t["dimension"] = g_LoadingDim.empty() ? std::string(dims::kOverworld) : g_LoadingDim;
            t["from_dimension"] = g_LoadingFromDim.empty() ? std::string(dims::kOverworld) : g_LoadingFromDim;
            const int lr = loadingRadius();
            t["chunks_total"] = (2 * lr + 1) * (2 * lr + 1);
            t["chunks_done"] = static_cast<int>(std::floor(g_LoadingProgress * (2 * lr + 1) * (2 * lr + 1) + 0.5f));
            t["radius"] = lr;
            return t;
        };

        // engine.get_keybinds() -> { { action, label, key, key_name, default_key }, ... } in display order
        engineTable["get_keybinds"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& a : keyActions()) {
                sol::table e = lua.create_table();
                const int key = keyForAction(a.id);
                e["action"] = std::string(a.id);
                e["label"] = std::string(a.label);
                e["key"] = key;
                e["key_name"] = keyName(key);
                e["default_key"] = a.defaultKey;
                t[idx++] = e;
            }
            return t;
        };
        // engine.set_keybind(action, key) -> true, or false + reason
        engineTable["set_keybind"] = [](const std::string& action, int key) {
            std::string error;
            const bool ok = setKeybind(action, key, error);
            return std::make_tuple(ok, error);
        };
        engineTable["reset_keybinds"] = []() { resetKeybinds(); if (g_ClientMods) g_ClientMods->resetKeybinds(); };
        // Settings that client mods added: engine.get_client_settings() / engine.set_client_setting(id, value)
        engineTable["get_client_settings"] = [](sol::this_state ts) { return clientsettings::menuList(sol::state_view(ts)); };
        engineTable["set_client_setting"] = [](const std::string& key, sol::object value) { return clientsettings::menuSet(key, value); };
        // Sound devices, for the Settings screen: engine.get_audio_devices() -> { outputs = { names }, default_output = name,
        // inputs = { names }, voice_output = the name voice chat plays through ("" = the game's own) }
        engineTable["get_audio_devices"] = [](sol::this_state ts) {
            sol::state_view lv(ts);
            sol::table t = lv.create_table();
            sol::table outs = lv.create_table(), ins = lv.create_table();
            int i = 1;
            for (const auto& d : g_VoiceAudio.outputDevices()) outs[i++] = d;
            i = 1;
            for (const auto& d : g_VoiceAudio.inputDevices()) ins[i++] = d;
            t["outputs"] = outs; t["inputs"] = ins;
            t["default_output"] = voice::OutputRoute::defaultDevice();
            t["voice_output"] = g_VoiceAudio.outputDevice();
            return t;
        };
        // engine.set_voice_output_device(name) -> true, or false + why. "" = the game's own device. Remembered.
        engineTable["set_voice_output_device"] = [](const std::string& name) {
            std::string why;
            const bool ok = g_VoiceAudio.setOutputDevice(name, &why);
            if (ok) { g_Settings["voice_output_device"] = name; saveSettings(); }
            return std::make_tuple(ok, why);
        };
        // The controls client mods registered (client.register_keybind), for the Controls screen:
        // engine.get_mod_keybinds() -> { { action = "mod:<mod>/<id>", mod, mod_title, id, label, key, key_name, default_key }, ... }
        engineTable["get_mod_keybinds"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            if (g_ClientMods) {
                for (const auto& b : g_ClientMods->keybinds()) {
                    sol::table e = lua.create_table();
                    e["action"] = "mod:" + b.mod + "/" + b.id;
                    e["mod"] = b.mod; e["mod_title"] = b.modTitle; e["id"] = b.id; e["label"] = b.label;
                    e["key"] = b.key; e["key_name"] = keyName(b.key); e["default_key"] = b.defaultKey;
                    t[idx++] = e;
                }
            }
            return t;
        };
        // engine.set_mod_keybind(mod, id, key) -> true, or false + reason
        engineTable["set_mod_keybind"] = [](const std::string& mod, const std::string& id, int key) {
            std::string error;
            const bool ok = g_ClientMods && g_ClientMods->setKeybind(mod, id, key, error);
            if (!g_ClientMods && error.empty()) error = "Client mods aren't running.";
            return std::make_tuple(ok, error);
        };
        engineTable["key_name"] = [](int key) { return keyName(key); };

        // Menu preferences (the settings screen's "Advanced" switch, a remembered tab...), kept in
        // settings.txt as ui_<key>. engine.get_ui_setting(key) -> string or nil;
        // engine.set_ui_setting(key, value) (nil removes it). Keys: a-z, 0-9, _ (up to 32);
        // values up to 64 printable characters. Only menu choices: nothing the game runs on.
        auto uiKeyOk = [](const std::string& k) {
            if (k.empty() || k.size() > 32) return false;
            for (char c : k) if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_')) return false;
            return true;
        };
        // Skins (Skins.h): engine.list_skins() -> { names } of the PNGs in skins/;  engine.get_skin() -> the picked name ("" = the game's own);
        // engine.set_skin(name or nil) -> true, or false when there is no such skin;  engine.import_skin(path) -> name, or nil and why
        // (copies a PNG from anywhere into skins/; it does not pick it). Picking sends it to the server and shows it on your model.
        // engine.load_cosmetics(game, mod) -> the mod's cosmetics.lua as a function and its folder, or nil. For the Skins screen on
        // the title screen, which may show a game other than the one the menus were started with (loadfile only reaches that one).
        engineTable["load_cosmetics"] = [&lua](const std::string& game, const std::string& mod) -> std::tuple<sol::object, std::string> {
            const std::tuple<sol::object, std::string> none{ sol::make_object(lua, sol::lua_nil), std::string() };
            for (const std::string* n : { &game, &mod })
                if (n->empty() || n->find_first_of("/\\:") != std::string::npos || n->find("..") != std::string::npos) return none;
            std::error_code ec;
            const fs::path gameDir = findGameDir(game);
            for (const fs::path& root : { gameDir.empty() ? fs::path() : gameDir / "mods", globalModsFolder() }) {
                const fs::path file = root / mod / "cosmetics.lua";
                if (root.empty() || !fs::is_regular_file(file, ec)) continue;
                // (a mods/ folder add-on only where it is switched on for this game - the Mods screen)
                if ((gameDir.empty() || root != gameDir / "mods") && !resolveGlobalMods(game, "").count(mod)) return none;
                sol::load_result chunk = lua.load_file(file.generic_string(), sol::load_mode::text);
                if (!chunk.valid()) { sol::error err = chunk; std::cerr << "[Wardrobe] " << err.what() << std::endl; return none; }
                return { sol::make_object(lua, chunk.get<sol::protected_function>()), (root / mod).generic_string() };
            }
            return none;
        };
        // engine.product() -> nil in BlockSmith; in a single-game build what it has:
        //   { game, title, mods, client_mods, online_content, texture_packs, shader_packs, multiplayer }  (true / false)
        // Menus use it to leave out the buttons for what isn't there.
        engineTable["product"] = [&lua]() -> sol::object {
            if (!product::kBuild) return sol::make_object(lua, sol::lua_nil);
            sol::table t = lua.create_table();
            t["game"] = product::kGame;
            t["title"] = product::kTitle;
            t["mods"] = product::kMods;
            t["client_mods"] = product::kClientMods;
            t["online_content"] = product::kOnline;
            t["texture_packs"] = product::kTexturePacks;
            t["shader_packs"] = product::kShaderPacks;
            t["multiplayer"] = product::kMultiplayer;
            return t;
        };
        // engine.get_look(key) / engine.set_look(key, name or nil): what the player picked on the Skins screen (settings.txt, every world)
        engineTable["get_look"] = [](const std::string& key, sol::this_state ts) -> sol::object {
            sol::state_view lv(ts);
            const auto it = g_Settings.find("ui_look_" + key);
            return it == g_Settings.end() ? sol::make_object(lv, sol::lua_nil) : sol::make_object(lv, it->second);
        };
        engineTable["set_look"] = [](const std::string& key, sol::optional<std::string> value) {
            if (!accessory::validSlotId(key)) return false;
            if (value && !value->empty()) { if (!equip::validTexture(*value)) return false; g_Settings["ui_look_" + key] = *value; }
            else g_Settings.erase("ui_look_" + key);
            saveSettings();
            return true;
        };
        engineTable["list_skins"] = [&lua]() { sol::table t = lua.create_table(); int i = 1; for (const auto& n : skins::list()) t[i++] = n; return t; };
        engineTable["get_skin"] = []() { return skins::current(); };
        engineTable["set_skin"] = [](sol::optional<std::string> name) { return skins::select(name ? *name : std::string()); };
        engineTable["import_skin"] = [](const std::string& path) -> std::tuple<sol::optional<std::string>, std::string> {
            std::string err; const std::string n = skins::import(path, err);
            if (n.empty()) return { sol::nullopt, err };
            return { n, std::string() };
        };
        engineTable["get_ui_setting"] = [uiKeyOk](const std::string& key) -> sol::optional<std::string> {
            if (!uiKeyOk(key)) return sol::nullopt;
            const auto it = g_Settings.find("ui_" + key);
            if (it == g_Settings.end()) return sol::nullopt;
            return it->second;
        };
        engineTable["set_ui_setting"] = [uiKeyOk](const std::string& key, sol::optional<std::string> value) {
            if (!uiKeyOk(key)) return false;
            if (!value) { if (g_Settings.erase("ui_" + key)) saveSettings(); return true; }
            if (value->size() > 64) return false;
            for (char c : *value) if (c < 32 || c > 126 || c == '#' || c == '=') return false;   // (one line of settings.txt)
            if (g_Settings["ui_" + key] == *value) return true;
            g_Settings["ui_" + key] = *value;
            saveSettings();
            return true;
        };

        // engine.set_ghost(key, region) / engine.move_ghost(key, x, y, z [, alpha [, r, g, b]]) / engine.clear_ghost(key) / engine.clear_ghosts()
        // engine.show_ghost(key, on) hides or shows it without losing it. engine.has_ghost(key): a see-through copy of a region (Ghost.h), in this game only: placing a build, seen moving and turning
        // before anything is changed. Turn it by giving a turned region (region:rotate(90)). Up to 64 ghosts.
        engineTable["set_ghost"] = [](const std::string& key, const Region& region) {
            if (key.empty() || key.size() > 64) throw sol::error("engine.set_ghost: a key (1 to 64 characters)");
            if (g_Ghosts.find(key) == g_Ghosts.end() && g_Ghosts.size() >= 64) throw sol::error("engine.set_ghost: at most 64 ghosts at once");
            GhostVisual& g = g_Ghosts[key];
            const bool wasShown = g.shown;
            const glm::vec3 c = g.corner;
            const float a = g.alpha;
            const glm::vec3 t = g.tint;
            g = GhostVisual{};
            g.region = region;
            g.shown = wasShown; g.corner = c; g.alpha = a; g.tint = t;
        };
        engineTable["move_ghost"] = [](const std::string& key, float x, float y, float z, sol::optional<float> alpha,
                                        sol::optional<float> r, sol::optional<float> gr, sol::optional<float> b) {
            auto it = g_Ghosts.find(key);
            if (it == g_Ghosts.end()) return false;
            it->second.corner = glm::vec3(x, y, z);
            it->second.shown = true;
            if (alpha) it->second.alpha = glm::clamp(*alpha, 0.02f, 1.0f);
            if (r && gr && b) it->second.tint = glm::clamp(glm::vec3(*r, *gr, *b), 0.0f, 1.0f);
            return true;
        };
        engineTable["show_ghost"] = [](const std::string& key, bool on) {
            auto it = g_Ghosts.find(key);
            if (it == g_Ghosts.end()) return false;
            it->second.shown = on;
            return true;
        };
        engineTable["clear_ghost"] = [](const std::string& key) { g_Ghosts.erase(key); };
        engineTable["clear_ghosts"] = []() { g_Ghosts.clear(); };
        engineTable["has_ghost"] = [](const std::string& key) { return g_Ghosts.find(key) != g_Ghosts.end(); };

        // engine.set_outline(key, p1, p2 [, color]): an outline box drawn round the blocks from p1 to
        // p2 (positions { x, y, z }, corners included, in any order) in this game - a selection, a
        // plot, a build site. Seen faintly through walls. color "#rrggbb" or { r, g, b [, a] } (0..1),
        // default white. Setting the same key again moves it. Up to 64 at once.
        // engine.clear_outline(key) / engine.clear_outlines()
        engineTable["set_outline"] = [](const std::string& key, sol::object a, sol::object b, sol::object color) {
            if (key.empty() || key.size() > 64) throw sol::error("engine.set_outline: a key (1 to 64 characters)");
            const glm::ivec3 p = structure::posFrom(a, "engine.set_outline"), q = structure::posFrom(b, "engine.set_outline");
            glm::vec4 c(1.0f);
            if (color.is<std::string>()) {
                std::string hex = color.as<std::string>();
                if (!hex.empty() && hex[0] == '#') hex = hex.substr(1);
                if (hex.size() != 6 || hex.find_first_not_of("0123456789abcdefABCDEF") != std::string::npos)
                    throw sol::error("engine.set_outline: a colour is \"#rrggbb\" or { r, g, b [, a] }");
                const unsigned long v = std::strtoul(hex.c_str(), nullptr, 16);
                c = glm::vec4(((v >> 16) & 255) / 255.0f, ((v >> 8) & 255) / 255.0f, (v & 255) / 255.0f, 1.0f);
            } else if (color.is<sol::table>()) {
                const sol::table t = color.as<sol::table>();
                c = glm::clamp(glm::vec4(t.get_or(1, 1.0f), t.get_or(2, 1.0f), t.get_or(3, 1.0f), t.get_or(4, 1.0f)), 0.0f, 1.0f);
            }
            if (!g_Outlines.count(key) && g_Outlines.size() >= kMaxOutlines) throw sol::error("engine.set_outline: 512 outlines at most");
            g_Outlines[key] = OutlineBox{ glm::vec3(glm::min(p, q)), glm::vec3(glm::max(p, q) + glm::ivec3(1)), c };
        };
        engineTable["clear_outline"] = [](const std::string& key) { g_Outlines.erase(key); };
        engineTable["clear_outlines"] = []() { g_Outlines.clear(); };


        // Engine modules (api/modules/*.cpp, see api/ModApi.h): they get what they may reach from here
        {
            modapi::Host& mh = modapi::host();
            mh.lua = &lua;
            mh.window = window;
            mh.world = []() { return apiWorld(); };
            mh.player = []() { return g_PlayerInstance; };
            mh.hotbar = []() { return g_Hotbar; };
            mh.registerKeybind = [](const std::string& id, const std::string& label, int key) {
                if (id.empty() || id.size() > 32 || label.empty() || label.size() > 40) return false;
                for (char c : id) if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_')) return false;
                for (char c : label) if (c < 32 || c > 126) return false;
                if (findKeyAction(id) && std::none_of(modKeyActions().begin(), modKeyActions().end(),
                                                      [&](const KeyAction& a) { return id == a.id; })) return false;   // (not one of the game's)
                modKeyStrings().push_back(id); const char* idp = modKeyStrings().back().c_str();
                modKeyStrings().push_back(label); const char* lp = modKeyStrings().back().c_str();
                for (auto& a : modKeyActions()) if (id == a.id) { a.label = lp; return true; }
                modKeyActions().push_back(KeyAction{ idp, lp, key });
                return true;
            };
            mh.isKeybindDown = [window](const std::string& id) { return findKeyAction(id) != nullptr && isActionDown(window, id); };
            modapi::installAll(engineTable);
        }

        // engine.get_video_settings() -> { { id, value, min, max, step, options, note }, ... }
        engineTable["get_video_settings"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& s : kVideoSettings) {
                if (std::string(s.id) == "auto_jump" && gameAutoJump() < 0) continue;   // only for games that have it
                sol::table e = lua.create_table();
                e["id"] = std::string(s.id);
                e["value"] = currentVideoSetting(s.id);
                e["min"] = s.minV;
                e["max"] = s.maxV;
                e["step"] = s.step;
                // Choices shown as buttons; ones this graphics card can't take are greyed out
                // (disabled) with the reason (GpuCheck.h)
                if (std::string(s.id) == "udp_input") {
                    sol::table opts = lua.create_table();
                    const char* names[3] = { "Off", "This computer", "Network" };
                    for (int v = 0; v < 3; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(names[v]);
                        o["value"] = v;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    std::string note = "Lets your client mods receive data from other programs, such as Art-Net from "
                                       "lighting software. This computer: programs on this PC. Network: other devices.";
                    if (!g_UdpInput.lastError().empty()) note = "Network input: " + g_UdpInput.lastError();
                    e["note"] = note;
                }
                if (std::string(s.id) == "filmic") {
                    sol::table opts = lua.create_table();
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(v ? "On" : "Off");
                        o["value"] = v;
                        if (v && g_GpuCaps.maxLightQuality <= 0) o["disabled"] = true;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string(g_GpuCaps.maxLightQuality <= 0
                        ? "Needs Shaders Low or High, which this graphics card can't run"
                        : "With Shaders Low or High: a film-like curve and exposure that adjusts to day and night");
                }
                if (std::string(s.id) == "water_reflections") {
                    sol::table opts = lua.create_table();
                    const char* names[] = { "Sky only", "World" };
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(names[v]);
                        o["value"] = v;
                        if (v == 1 && g_GpuCaps.maxLightQuality < 2) o["disabled"] = true;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string(g_GpuCaps.maxLightQuality < 2
                        ? "Needs Shaders High, which this graphics card can't run"
                        : "With Shaders High: water also reflects the world. Sky only is faster");
                }
                // Fast / Fancy choices (GraphicsOptions.h): the first label is value 0
                {
                    const std::string sid = s.id;
                    std::vector<std::string> names;
                    std::string note;
                    if (sid == "leaves") {
                        names = { "Fast", "Fancy" };
                        note = "Fast: leaves are drawn without the faces inside the tree. Far fewer triangles, nearly the same look";
                    } else if (sid == "auto_performance") {
                        names = { "Off", "Detail only", "Full" };
                        note = "Keeps about 60 fps: if frames run long, far chunks use less detail. Detail only never shortens your view distance or pulls the fog in. Full may also draw less far";
                    } else if (sid == "anisotropic") {
                        names = { "Off", "2x", "4x", "8x", "16x" };
                        note = "Sharper ground and walls at a distance. Costs a little on old graphics cards";
                    } else if (sid == "anti_aliasing") {
                        names = { "Off", "FXAA", "FXAA High" };
                        note = "Smooths jagged edges. Costs a little on old graphics cards";
                    } else if (sid == "distant_detail") {
                        names = { "Off", "On" };
                        note = "Chunks far from you are drawn with fewer vertices: flat lighting, no tiny plants. Faster on big view distances, almost the same look";
                    } else if (sid == "connected_glass") {
                        names = { "Off", "On" };
                        note = "Glass blocks join up: the frame is drawn only around the edge of a whole wall, window or dome, not around every block";
                    } else if (sid == "particles") {
                        names = { "All", "Decreased", "Minimal" };
                        note = "How many particles are made: block bits, smoke, sparks, rain and snow. Fewer is faster";
                    } else if (sid == "items_3d") {
                        names = { "Off", "On" };
                        note = "Items lying on the ground are thick, not flat cards";
                        e["label"] = std::string("3D Items");   // (named here, so any menu shows it properly)
                    } else if (sid == "clouds") {
                        names = { "Off", "Fast", "Fancy" };
                        note = "Fast draws fewer clouds around you. Off draws none";
                    }
                    if (!names.empty()) {
                        sol::table opts = lua.create_table();
                        for (size_t v = 0; v < names.size(); ++v) {
                            sol::table o = lua.create_table();
                            o["label"] = names[v];
                            o["value"] = static_cast<int>(v);
                            opts[v + 1] = o;
                        }
                        e["options"] = opts;
                        e["note"] = note;
                    }
                }
                if (std::string(s.id) == "waving") {
                    sol::table opts = lua.create_table();
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(v ? "On" : "Off");
                        o["value"] = v;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string("Water, leaves and plants move in the wind. Works at every Shaders level. Off: everything stands still");
                }
                if (std::string(s.id) == "ambient_occlusion") {
                    sol::table opts = lua.create_table();
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(v ? "On" : "Off");
                        o["value"] = v;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string("Soft dark corners where blocks meet. Off: flat faces, and chunks are built faster (older computers)");
                }
                if (std::string(s.id) == "renderer") {
                    sol::table opts = lua.create_table();
                    const char* names[2] = { "OpenGL", "Vulkan" };
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(names[v]);
                        o["value"] = v;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string("Running on ") + rhi::apiName() + ". A change applies after you restart the game. Vulkan is new and experimental: "
                                "if it can't start, the game uses OpenGL.";
                }
                if (std::string(s.id) == "mirrors") {
                    sol::table opts = lua.create_table();
                    for (int v = 0; v < 2; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(v ? "On" : "Off");
                        o["value"] = v;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    e["note"] = std::string("Mirrors show the room. Off: plain silvered glass (faster)");
                }
                if (std::string(s.id) == "light_quality" || std::string(s.id) == "bloom") {
                    const bool isLight = std::string(s.id) == "light_quality";
                    sol::table opts = lua.create_table();
                    const char* names[3] = { "Off", isLight ? "Low" : "On", "High" };
                    const int count = isLight ? 3 : 2;
                    for (int v = 0; v < count; ++v) {
                        sol::table o = lua.create_table();
                        o["label"] = std::string(names[v]);
                        o["value"] = v;
                        const bool ok = isLight ? v <= g_GpuCaps.maxLightQuality : (v == 0 || g_GpuCaps.bloom);
                        if (!ok) o["disabled"] = true;
                        opts[v + 1] = o;
                    }
                    e["options"] = opts;
                    const std::string& why = isLight ? g_GpuCaps.lightReason : g_GpuCaps.bloomReason;
                    if (!why.empty()) e["note"] = why;
                    if (isLight) {
                        std::string note = "Low/High enables BlockSmith Shaders and traced shadows.";
                        if (!why.empty()) note = why + " " + note;
                        e["note"] = note;
                    }
                }
                t[idx++] = e;
            }
            return t;
        };
        // engine.get_graphics_presets() -> { { name = "Fast", values = { render_distance = 6, ... }, matches = true }, ... }
        // The presets of Settings > Video. `matches` is true when every setting is at the preset's
        // value now (a setting this graphics card can't take counts as matching when it is at its limit).
        engineTable["get_graphics_presets"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& p : graphicsPresets()) {
                sol::table e = lua.create_table();
                sol::table values = lua.create_table();
                bool matches = true;
                for (const auto& kv : p.values) {
                    values[kv.first] = kv.second;
                    const std::string id = kv.first;
                    int want = kv.second;
                    if (id == "light_quality") want = std::min(want, g_GpuCaps.maxLightQuality);
                    else if (id == "bloom") want = g_GpuCaps.bloom ? want : 0;
                    else if (id == "filmic") want = g_GpuCaps.maxLightQuality > 0 ? want : 0;
                    else if (id == "water_reflections") want = std::min(want, g_GpuCaps.maxLightQuality >= 2 ? 1 : 0);
                    if (currentVideoSetting(id) != want) matches = false;
                }
                e["name"] = std::string(p.name);
                e["values"] = values;
                e["matches"] = matches;
                t[idx++] = e;
            }
            return t;
        };
        // engine.set_video_setting(id, value) -> true, or false + reason. Applies immediately.
        engineTable["set_video_setting"] = [](const std::string& id, int value) {
            std::string error;
            const bool ok = setVideoSetting(id, value, error);
            return std::make_tuple(ok, error);
        };

        // Leaving a world takes its sky with it: a dimension (the Rift) or a mod may have set the aurora, stars, moon, palette, nebula,
        // picture layers, weather tint and light, clouds and fog, and the next world would start in them. Back to the engine's own.
        // (Mods that set a look do so again when their world loads; the weather and sky colour mods run on every load.)
        auto resetSkyForNextWorld = [&lua]() {
            lua["__bs_precip_column"] = false;
            g_Weather.setCelestial(1.0f);
            g_Weather.setOther(PrecipitationSettings{});
            g_Aurora = AuroraState{};
            g_SkyDarkness = 0;                                   // (a storm's darkness stays behind with its world)
            g_SkyLook = SkyLook{};
            g_SkyLayers.clear();
            const float playerBrightness = g_LightSettings.playerBrightness;   // (the player's slider stays)
            g_LightSettings = g_LightAtLoad;
            g_LightSettings.playerBrightness = playerBrightness;
            g_Fog = g_FogAtLoad;
            g_FogVeil = FogVeil{};
            g_FirstPerson.offset = g_FirstPerson.offsetTurn = g_FirstPersonOff.offset = g_FirstPersonOff.offsetTurn = glm::vec3(0.0f);
            modelitem::g_iconTurn = 0.0f;
            modelitem::g_blockTurns.clear();
            g_DigSpeed = 1.0f;
            if (skins::hidden()) { skins::hidden() = false; ++skins::revision(); }
            if (g_Skybox) { g_Skybox->starDensity = 0.06f; g_Skybox->starBrightness = 0.9f; g_Skybox->starSize = 1.0f; }
            if (g_LightingSystem) { g_LightingSystem->resetToDefaults(); g_LightingSystem->moonScale = 1.0f; g_LightingSystem->forcedMoonPhase = -1; }
            g_Weather.setSkyTint(glm::vec4(0.0f));
            g_Weather.setLight(1.0f);
            g_Weather.setPrecipitation(PrecipitationSettings{});
            if (g_Clouds) { g_Clouds->clearLooks(); for (const auto& kv : g_CloudLooksAtLoad) g_Clouds->registerLook(kv.first, kv.second);
                g_Clouds->setShape(g_CloudShapeAtLoad, true);
                g_Clouds->snapTo(g_CloudsAtLoad); }
        };
        engineTable["quit_to_menu"] = [window, &lua, resetSkyForNextWorld]() {
            // While playing: hold the quit back one frame so the world's thumbnail can be taken (main.cpp)
            if (g_CurrentGameState == GameState::PLAYING && !g_ThumbQuitDone && g_ThumbQuit == 0 && !g_ActiveWorldName.empty()) {
                g_ThumbQuit = 1; g_ThumbQuitIsClose = false; g_ThumbQuitWaited = 0;
                return;
            }
            resetSkyForNextWorld();
            g_SettingsInGame = false;
            g_HudHidden = false;   // (F1 is for the world you were in: the next one shows the HUD)
            // Save, then unload the world so the next one starts clean (blocks still falling
            // land first, so none is lost in the air)
            if (g_CurrentGameState == GameState::PLAYING) {
                if (g_WorldInstance) { g_WorldInstance->finishFalling(); g_WorldInstance->finishMoves(); }
                saveCurrentWorld();
            }
            g_DimWorlds.unloadAll();          // (the world's other dimensions close with it)
            dims::currentRef().clear();
            const bool wasOnline = g_Client.active();
            if (g_Client.active()) g_Client.disconnect();
            if (g_Server.running()) { g_ServerApi.serverStopping(); g_ServerApi.flush(); g_Server.stop(); }
            g_NetError.clear(); g_NetDisconnected = false;
            if (g_WorldInstance) {
                g_WorldInstance->reset();
                g_WorldInstance->setSaveDirectory("");
            }
            g_ModelInstances.clear();
    g_CustomModelBlocks.clear();   // models placed in the old world
            g_Entities.clear();         // and its entities (saved just above)
            g_BlockMods.clearWorld();
            g_EntityLua.reset();
            g_EntityLooks.clear();
            // The hotbar belongs to that world (saved just above): nothing of it stays behind
            if (g_Hotbar) { for (int i = 0; i < g_Hotbar->slotCount; ++i) g_Hotbar->setSlot(i, 0, 0); g_Hotbar->setOffhand(0, 0); }
            g_ModStorage.clear();       // (so does mod storage - the next world loads its own)
            publishWorldGenStorage();
            g_ThirdPerson = false;
            g_ThirdPersonFront = false;
            g_Paused = false;
            g_Inventory.setCreativeOpen(false);
            g_CurrentGameState = wasOnline ? GameState::MULTIPLAYER : GameState::MENU;
            if (wasOnline) callLuaUI(&lua, "on_multiplayer_opened");
            glfwSetInputMode(window, GLFW_CURSOR, GLFW_CURSOR_NORMAL);
        };
        engineTable["start_game"] = [window]() { beginLoadingWorld(window); };
        // engine.take_world_error() -> why the last world was closed or couldn't be opened, once
        //   (e.g. its world generator failed), else nil
        engineTable["take_world_error"] = [](sol::this_state ts) -> sol::object {
            if (g_WorldError.empty()) return sol::make_object(ts, sol::lua_nil);
            std::string e;
            e.swap(g_WorldError);
            return sol::make_object(ts, e);
        };

        // ---- World saves (used by world_select.lua) ----
        // engine.list_worlds() -> { { name = "My World", seed = "123" }, ... }  newest first
        engineTable["list_worlds"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& w : listSavedWorlds()) {
                sol::table e = lua.create_table();
                e["name"] = w.name;
                e["seed"] = w.seed;
                if (!w.gameMode.empty()) e["game_mode"] = w.gameMode;
                sol::table made = lua.create_table();            // what it was created with (for "Re-Create")
                for (const auto& [k, v] : w.options) made[k] = v;
                e["options"] = made;
                e["played"] = playedAgo(w.lastPlayed);   // "2 hours ago"
                std::error_code tec;
                e["has_thumbnail"] = fs::exists(savesRoot() / w.name / "thumbnail.png", tec);
                t[idx++] = e;
            }
            return t;
        };
        // engine.create_world(name, seedText [, options]) -> folder name actually used, or nil + error
        //   options = { game_mode = "survival", ... }: saved with the world, read by mods as
        //   engine.get_storage("world:game_mode")
        engineTable["create_world"] = [&lua](const std::string& name, sol::optional<std::string> seed,
                                             sol::optional<sol::table> options) {
            if (!selectedGameIsLoaded()) {
                return std::make_tuple(sol::make_object(lua, sol::lua_nil),
                                       std::string("Restart the game to create worlds for this game."));
            }
            std::map<std::string, std::string> opts;
            if (options) {
                options->for_each([&opts](const sol::object& k, const sol::object& v) {
                    if (!k.is<std::string>()) return;
                    if (v.is<std::string>()) opts[k.as<std::string>()] = v.as<std::string>();
                    else if (v.is<bool>()) opts[k.as<std::string>()] = v.as<bool>() ? "true" : "false";
                    else if (v.is<double>()) opts[k.as<std::string>()] = std::to_string(v.as<double>());
                });
            }
            return std::make_tuple(sol::make_object(lua, createWorld(name, seed.value_or(""), opts)), std::string());
        };
        // engine.write_schematic_file(name, text) -> true, path  (or false, why): schematics/<game>/<name>.json, the
        // one place a mod may write a file, so a build can be shared or shipped with a game
        engineTable["write_schematic_file"] = [](const std::string& name, const std::string& text) {
            const bool nameOk = !name.empty() && name.size() <= 40 &&
                std::all_of(name.begin(), name.end(), [](unsigned char c) { return std::isalnum(c) || c == '_' || c == '-'; });
            if (!nameOk) return std::make_tuple(false, std::string("a name is letters, numbers, _ and -"));
            if (text.size() > 4u * 1024u * 1024u) return std::make_tuple(false, std::string("too big (4 MB at most)"));
            const fs::path dir = fs::path("schematics") / g_LoadedGameFolder;
            std::error_code ec;
            fs::create_directories(dir, ec);
            const fs::path file = dir / (name + ".json");
            std::ofstream out(file, std::ios::binary);
            out << text;
            out.close();
            if (!out) return std::make_tuple(false, std::string("could not write the file"));
            return std::make_tuple(true, file.generic_string());
        };
        // engine.read_world_data / list_world_data: the files a world carries in its data/ folder
        worldfiles::install(engineTable, []() { return g_WorldDir; });
        // engine.play_world(name) -> true, or false + error message
        engineTable["play_world"] = [window](const std::string& name) {
            // The target: a world folder directly in saves/ ...
            if (name.empty() || name == "." || name == ".." || name.find('/') != std::string::npos ||
                name.find('\\') != std::string::npos || name.find(':') != std::string::npos) {
                return std::make_tuple(false, std::string("Invalid world name."));
            }
            // ... of the game selected on the title screen, which must be installed. It doesn't
            // have to be the game that's loaded now: beginLoadingWorld reloads the mods for it
            // (the world's game and its mods) first. openActiveWorld checks the loaded game again
            // before the save is restored.
            if (!gameInstalled(g_ActiveGameFolder)) {
                return std::make_tuple(false, "The selected game ('" + g_ActiveGameFolder + "') isn't installed.");
            }
            WorldMeta meta;
            if (readWorldMeta(savesRoot() / name / "world.dat", meta) && !meta.game.empty() &&
                meta.game != g_ActiveGameFolder) {
                return std::make_tuple(false, "This world was made with '" + meta.game + "', but '" +
                                              g_ActiveGameFolder + "' is selected.");
            }
            g_ActiveWorldName = name;
            beginLoadingWorld(window);
            return std::make_tuple(true, std::string());
        };
        // engine.delete_world(name) -> true, or false + error message
        engineTable["delete_world"] = [](const std::string& name) {
            std::string error;
            const bool ok = deleteWorld(name, error);
            return std::make_tuple(ok, error);
        };
        // engine.get_game_info() -> { selected, loaded, title, can_play }
        // engine.set_title_labels({ singleplayer = "...", multiplayer = ..., settings = ..., credits = ...,
        //   quit = ..., texturepacks = ..., mods = ... }): the words on the title screen's buttons
        //   (what the language support, lang.lua, uses). Names not given keep their text.
        // Text to speech for the narrator (Narrator.h; the library is mods/base/narrator.lua)
        narrator::install(engineTable);
        // Voice chat: the `voice` table (the player's half, and the server's half when this game hosts)
        g_Voice.audio = &g_VoiceAudio;
        g_Voice.rememberOutputDevice = [](const std::string& n) { g_Settings["voice_output_device"] = n; saveSettings(); };
        {   // the voice output device the player chose last time (Settings > Sound)
            const auto it = g_Settings.find("voice_output_device");
            std::string why;
            if (it != g_Settings.end() && !it->second.empty() && !g_VoiceAudio.setOutputDevice(it->second, &why))
                std::cerr << "[Voice] Audio device '" << it->second << "': " << why << " - using the game's output" << std::endl;
        }
        g_Voice.micAllowed = []() {      // the real microphone is the player's to allow (Settings > Accessibility)
            const auto it = g_Settings.find("ui_voice_mic");
            return it != g_Settings.end() && it->second == "1";
        };
        voice::installClient(lua, g_Voice, []() { return g_Lua; });
        voice::installServer(lua, g_VoiceServer);
        voice::bindServerHooks(lua, g_VoiceServer, []() { return g_Lua; });
        voice::installPush(lua, g_Server);
        // (the host and a single player are not among the server's joined players: push their own body)
        lua["engine"]["push_player"] = [](const std::string& name, float x, float y, float z) {
            if (name == playerName() && !g_Client.active()) {
                if (!g_PlayerInstance) return false;
                g_PlayerInstance->velocity.y += y;
                g_PlayerInstance->shove += glm::vec2(x, z);
                return true;
            }
            return g_Server.running() && g_Server.pushPlayer(name, glm::vec3(x, y, z));
        };
        engineTable["set_title_labels"] = [](sol::table labels) {
            if (!g_MainMenu) return;
            for (const auto& kv : labels) {
                if (kv.first.is<std::string>() && kv.second.is<std::string>())
                    g_MainMenu->setButtonLabel(kv.first.as<std::string>(), kv.second.as<std::string>());
            }
        };
        engineTable["get_game_info"] = [&lua]() {
            sol::table t = lua.create_table();
            std::string title = g_ActiveGameFolder;
            sol::table modes = lua.create_table();
            for (const auto& g : getAvailableGames()) {
                if (g.folderName != g_ActiveGameFolder) continue;
                title = g.title;
                // game.conf: modes = survival, creative / default_mode / superflat (known before the game's Lua loads)
                std::string cur;
                int n = 1;
                for (char c : g.modes + ",") {
                    if (c == ',') { if (!cur.empty()) modes[n++] = cur; cur.clear(); }
                    else if (c != ' ' && c != '\t') cur += c;
                }
                t["default_mode"] = g.defaultMode;
                t["superflat"] = g.superflat;
                // world_options = id:Label, ...  ->  { { id = , label = }, ... }
                sol::table options = lua.create_table();
                int count = 1;
                std::string item;
                for (char c : g.worldOptions + ",") {
                    if (c != ',') { item += c; continue; }
                    auto trim = [](std::string s) {
                        s.erase(0, s.find_first_not_of(" \t"));
                        s.erase(s.find_last_not_of(" \t") + 1);
                        return s;
                    };
                    const size_t colon = item.find(':');
                    const std::string id = trim(item.substr(0, colon));
                    if (!id.empty()) {
                        sol::table o = lua.create_table();
                        o["id"] = id;
                        o["label"] = colon == std::string::npos ? id : trim(item.substr(colon + 1));
                        options[count++] = o;
                    }
                    item.clear();
                }
                t["world_options"] = options;
                break;
            }
            t["modes"] = modes;
            t["selected"] = g_ActiveGameFolder;
            t["loaded"] = g_LoadedGameFolder;
            t["title"] = title;
            t["can_play"] = selectedGameIsLoaded();
            return t;
        };
        // engine.get_update_info() -> { enabled, checked, available, required, current, commit, latest,
        //   min_supported, download, notes, error }: is there a newer BlockSmith (UpdateCheck.h)
        engineTable["get_update_info"] = [&lua]() {
            sol::table t = lua.create_table();
            t["enabled"] = g_Updates && g_Updates->enabled();
            t["current"] = std::string(BLOCKSMITH_VERSION);
            t["commit"] = std::string(BLOCKSMITH_COMMIT);
            if (g_Updates) {
                const update::Info& u = g_Updates->info();
                t["checked"] = u.checked;
                t["available"] = u.available;
                t["required"] = u.required;
                t["latest"] = u.latest;
                t["min_supported"] = u.minSupported;
                t["download"] = u.download;
                t["notes"] = u.notes;
                t["error"] = u.error;
            }
            return t;
        };
        // engine.open_update_page() -> true if the browser was asked to open the new version's
        //   download page (only on the title-screen pages, and only the checked https link from
        //   the version file: UpdateCheck.h)
        engineTable["open_update_page"] = []() {
            if (g_CurrentGameState == GameState::PLAYING || g_CurrentGameState == GameState::LOADING) return false;
            if (!g_Updates || g_Updates->info().download.empty()) return false;
            return weblink::open(g_Updates->info().download);
        };
        engineTable["save_report"] = [](const std::string& name, const std::string& text, sol::this_state ts) {
            return reports::save(name, text, ts);
        };
        engineTable["save_world"] = []() {
            if (g_CurrentGameState == GameState::PLAYING) saveCurrentWorld();
        };
        engineTable["back_to_title"] = []() { g_CurrentGameState = GameState::MENU; };

        // ---- Multiplayer (used by multiplayer.lua and pause_menu.lua) ----
        // engine.list_servers() -> { { name = "Home", address = "192.168.1.20" }, ... }
        engineTable["list_servers"] = [&lua]() {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& s : loadServers()) {
                sol::table e = lua.create_table();
                e["name"] = s.name;
                e["address"] = s.address;
                e["pinned"] = s.pinned;
                t[i++] = e;
            }
            return t;
        };
        // engine.save_servers(list)
        engineTable["save_servers"] = [](sol::table list) {
            std::vector<SavedServer> servers;
            for (size_t i = 1; i <= list.size(); ++i) {
                sol::optional<sol::table> e = list[i];
                if (!e) continue;
                servers.push_back({e->get_or<std::string>("name", "Server"),
                                   e->get_or<std::string>("address", ""),
                                   e->get_or("pinned", false)});
            }
            saveServers(servers);
        };
        engineTable["get_player_name"] = []() { return playerName(); };
        // engine.set_player_name(name) -> true, or false + error
        // engine.set_player_password(password) - "" removes it. Only a hash is stored (settings.txt),
        // and it never leaves this PC: servers get a per-server challenge answer instead (Auth.h),
        // which protects your name there (Settings > Player) and is no use on any other server.
        engineTable["set_player_password"] = [](const std::string& password) {
            if (password.empty()) g_Settings.erase("player_password_token");
            else g_Settings["player_password_token"] = net::passwordToken(password);
            saveSettings();
            return true;
        };
        engineTable["has_player_password"] = []() {
            const auto it = g_Settings.find("player_password_token");
            return it != g_Settings.end() && !it->second.empty();
        };
        engineTable["set_player_name"] = [](const std::string& name) {
            std::string error;
            const bool ok = changePlayerName(name, error);
            return std::make_tuple(ok, error);
        };
        // engine.join_server(address) -> true, or false + error (connecting continues in the background)
        engineTable["join_server"] = [](const std::string& address) {
            if (!selectedGameIsLoaded()) {
                return std::make_tuple(false, std::string("Restart the game with this game selected to join its servers."));
            }
            // The selected game's mods may not be loaded yet (the game starts with the menus only, and picking another
            // game on the title screen loads nothing): load them first, then join (on_join_after_reload)
            if (g_CurrentGameState != GameState::PLAYING && (g_MenuOnlySession || g_ActiveGameFolder != g_LoadedGameFolder)) {
                std::string host;
                uint16_t port = 0;
                if (!net::parseAddress(address, host, port)) return std::make_tuple(false, std::string("That isn't a server address."));
                g_JoinAfterReload = address;
                g_Reload = ReloadRequest{ true, "", g_ActiveGameFolder };
                return std::make_tuple(true, std::string());
            }
            if (g_Server.running()) g_Server.stop();
            g_HudHidden = false;   // joining a server: the HUD shows (F1 was for the last world)
            std::string error;
            g_NetError.clear(); g_NetDisconnected = false;
            const int view = g_WorldInstance ? g_WorldInstance->renderDistance() : 8;
            const std::string token = g_Settings.count("player_password_token") ? g_Settings["player_password_token"] : "";
            // The identity this server had last time (settings.txt server_id.<host:port>): the
            // password is only used to answer the server we joined before (Auth.h)
            std::string knownId, knownServerKey;
            {
                std::string host;
                uint16_t port = 0;
                if (net::parseAddress(address, host, port)) {
                    const std::string serverAddress = host + ":" + std::to_string(port);
                    const auto id = g_Settings.find("server_id." + serverAddress);
                    if (id != g_Settings.end()) knownId = id->second;
                    const auto key = g_Settings.find("server_key." + serverAddress);
                    if (key != g_Settings.end()) knownServerKey = key->second;
                }
            }
            {   // settings.txt: thin_client = true - take only the server's definitions and files, run none of its scripts
                const auto th = g_Settings.find("thin_client");
                g_Client.setWantsThin(th != g_Settings.end() && (th->second == "true" || th->second == "1"));
            }
            g_Client.setLegacyLookup([](const std::string& addr) { return g_Settings.count("plain_ok." + addr) > 0; });
            if (!g_Client.connect(*g_WorldInstance, address, playerName(), g_LoadedGameFolder,
                                  view, error, token, knownId, knownServerKey)) {
                return std::make_tuple(false, error);
            }
            return std::make_tuple(true, std::string());
        };
        // engine.accept_server_identity(fingerprint) -> true, or false + why. The fingerprint is
        // the one the player was shown and checked: the key is pinned only if the server being
        // asked about still has exactly that identity (a server that answers with another key
        // between the dialog and the click is refused, and the dialog shows the new fingerprint).
        engineTable["accept_server_identity"] = [](sol::optional<std::string> shown) {
            if (!g_Client.serverIdentityPending()) return std::make_tuple(false, std::string("There is no server identity to trust."));
            if (!shown || shown->empty()) return std::make_tuple(false, std::string("Say which fingerprint you verified."));
            if (*shown != g_Client.serverFingerprint())
                return std::make_tuple(false, std::string("changed"));   // (the identity differs from what was shown)
            const std::string settingKey = "server_key." + g_Client.address();
            const auto existing = g_Settings.find(settingKey);
            const bool hadExisting = existing != g_Settings.end();
            const std::string oldValue = hadExisting ? existing->second : std::string();
            g_Settings[settingKey] = g_Client.serverPublicKeyHex();
            if (!saveSettings()) {
                if (hadExisting) g_Settings[settingKey] = oldValue;
                else g_Settings.erase(settingKey);
                return std::make_tuple(false, std::string("save"));
            }
            if (!g_Client.acceptServerIdentity()) return std::make_tuple(false, std::string("changed"));
            return std::make_tuple(true, std::string());
        };
        engineTable["cancel_join"] = []() {
            if (g_Client.active()) g_Client.disconnect();
            g_NetError.clear(); g_NetDisconnected = false;
        };
        // engine.get_connection_status() -> { state, address, error, trust_pending, fingerprint }
        engineTable["get_connection_status"] = [&lua]() {
            sol::table t = lua.create_table();
            const auto st = g_Client.state();
            t["state"] = st == GameClient::State::Joined ? "joined"
                       : st == GameClient::State::Connecting ? "connecting" : "idle";
            t["address"] = g_Client.address();
            if (!g_NetError.empty()) t["error"] = g_NetError;
            t["disconnected"] = g_NetDisconnected;
            t["trust_pending"] = g_Client.serverIdentityPending();
            t["legacy_pending"] = g_Client.legacyPending();   // an older server without encryption: ask the player
            t["legacy_active"] = g_Client.legacyActive();      // joined (or joining) without encryption
            t["server_protocol"] = static_cast<int>(g_Client.serverProtocol());
            t["identity_changed"] = g_Client.serverIdentityChanged();
            t["fingerprint"] = g_Client.serverFingerprint();
            // server-provided mods: asking the player, then the download
            const auto ph = g_Client.modPhase();
            t["mods_pending"] = g_ModPlan.analysed && g_ModPlan.prompt && !g_ModPlan.accepted && ph == GameClient::ModPhase::Offered;
            if (g_ModPlan.analysed) {
                sol::table mt = lua.create_table();
                mt["count"] = static_cast<int>(g_Client.modOffer().mods.size());
                mt["game"] = g_Client.modGame();
                mt["game_title"] = g_ModPlan.gameTitle;
                mt["files"] = static_cast<int>(g_ModPlan.need.size());
                mt["bytes"] = static_cast<double>(g_ModPlan.needBytes);
                sol::table names = lua.create_table();
                for (size_t i = 0; i < g_ModPlan.names.size() && i < 12; ++i) names[i + 1] = g_ModPlan.names[i];
                mt["names"] = names;
                mt["more"] = g_ModPlan.names.size() > 12 ? static_cast<int>(g_ModPlan.names.size() - 12) : 0;
                t["mods"] = mt;
            }
            t["mods_state"] = ph == GameClient::ModPhase::Downloading ? "downloading"
                            : (ph == GameClient::ModPhase::Downloaded || g_ModsReadyPending) ? "loading" : "";
            t["mods_got"] = static_cast<double>(g_Client.modBytesGot());
            t["mods_total"] = static_cast<double>(g_Client.modBytesNeeded());
            return t;
        };
        // engine.accept_legacy_server([remember]) -> true. The player agreed to join an older server WITHOUT encryption
        // (what they send, a password token and chat included, can be read on the network). remember: don't ask again for this address.
        engineTable["accept_legacy_server"] = [](sol::optional<bool> remember) {
            if (!g_Client.legacyPending()) return false;
            if (remember.value_or(false)) { g_Settings["plain_ok." + g_Client.address()] = "1"; saveSettings(); }
            return g_Client.acceptLegacy();
        };
        // engine.decline_legacy_server(): they don't want that: stop connecting
        engineTable["decline_legacy_server"] = []() {
            g_Client.disconnect();
            g_NetError = "You chose not to join a server without encryption.";
        };
        // engine.accept_server_mods([remember]) -> true. The player said yes to running the mods the server
        // sent (remember: don't ask again while the server's mods are exactly these).
        engineTable["accept_server_mods"] = [](sol::optional<bool> remember) {
            if (!g_ModPlan.analysed || !g_ModPlan.prompt || g_ModPlan.accepted) return false;
            g_ModPlan.accepted = true;
            if (remember.value_or(false)) {
                g_Settings["server_mods_ok." + g_Client.address()] = g_ModPlan.digestHex;
                saveSettings();
            }
            return true;
        };
        // engine.decline_server_mods(): the player doesn't want them: leave the server
        engineTable["decline_server_mods"] = []() {
            g_Client.disconnect();
            g_NetError = "You chose not to run this server's mods.";
        };
        // engine.host_game([port]) -> true, or false + error   (opens the current world to others)
        engineTable["host_game"] = [](sol::optional<int> port) {
            if (!g_WorldInstance || g_CurrentGameState != GameState::PLAYING || g_Client.active()) {
                return std::make_tuple(false, std::string("Open a singleplayer world first"));
            }
            if (!net::validPlayerName(playerName())) {
                return std::make_tuple(false, std::string("Set your name in Settings > Player first"));
            }
            const int p = port.value_or(serverPort());
            if (p <= 0 || p > 65535) return std::make_tuple(false, std::string("Invalid port"));
            g_Server.setInfo(serverMotd(), serverMaxPlayers());
            g_Server.setIcon(loadServerIcon());
            for (const auto& g : getAvailableGames()) {   // "Plays <title>" in other players' lists
                if (g.folderName == g_LoadedGameFolder) g_Server.setGameTitle(g.title);
            }
            std::string error;
            // This game's identity as a host (made once): players' password answers are bound to it
            if (g_Settings["lan_server_id"].size() < 16) {
                g_Settings["lan_server_id"] = auth::randomHex(16);
                saveSettings();
            }
            g_Server.setServerId(g_Settings["lan_server_id"]);
            std::string signingPublicKey, signingSecretKey, signingKeyError;
            if (!loadOrCreateHostSigningKey(signingPublicKey, signingSecretKey, signingKeyError)) {
                return std::make_tuple(false, signingKeyError);
            }
            if (!g_Server.setSecureIdentity(signingPublicKey, signingSecretKey)) {
                return std::make_tuple(false, std::string("Could not load the server encryption identity"));
            }
            if (!g_Server.start(*g_WorldInstance, static_cast<uint16_t>(p), g_LoadedGameFolder, playerName(), error)) {
                return std::make_tuple(false, error);
            }
            for (const auto& [k, v] : g_SharedValues) g_Server.setShared(k, v);   // weather etc.
            g_Server.setShared(ClientModRules::kSharedKey, lanClientModRules().encode());   // players' client mods
            g_Server.setShared("engine:player_physics", g_PlayerPhysics.encode());          // how everybody moves
            // Players who join get this world's game mode; only the host can change it
            {
                const auto it = g_ModStorage.find("world:game_mode");
                g_Server.setDefaultMode(it != g_ModStorage.end() && !it->second.empty() ? it->second : std::string("survival"));
            }
            g_Server.onJoin = [](const std::string& name) { g_ServerApi.playerJoined(name); };
            // Voice chat: this game's own player talks to (and hears) the server through the same classes
            voice::attachHostClient(g_Server, g_VoiceServer, g_Voice, g_VoiceHostQueues, playerName());
            voice::attachServer(g_Server, g_VoiceServer, &g_Voice);
            g_VoiceKnown.clear();
            // Entities: the other players see ours, and can hit them and drop items
            g_Server.setEntities(&g_Entities);
            g_Server.onEntityAct = [](const std::string& name, uint32_t id, int kind, const std::string& item, const glm::vec3& at) {
                if (kind == 0) g_EntityLua.punch(id, name, at, item);
                else if (kind == 1) g_EntityLua.rightClick(id, name, item);
                else g_EntityLua.pick(id, name);
            };
            // Dimensions: guests may be in any of the world's dimensions (the background ones run here)
            g_Server.worldFor = [](const std::string& d) { return g_DimWorlds.get(d); };
            g_Server.forEachWorld = [](const std::function<void(const std::string&, World&)>& fn) {
                if (g_WorldInstance) fn(g_WorldInstance->dimension(), *g_WorldInstance);
                g_DimWorlds.forEach(fn);
            };
            g_Server.onDimensionChange = [](const std::string& name, const std::string& from, const std::string& to) {
                g_ServerApi.dimensionChanged(name, from, to);
            };
            g_Server.onHarvest = [](const std::string& name, const std::string& item, const glm::ivec3& pos) {
                g_ServerApi.harvest(name, item, pos);
            };
            g_Server.canEditText = [](const std::string& name, const glm::ivec3& pos, int side, std::vector<std::string>& lines,
                                      std::string& refusal) {
                return g_ServerApi.canEditText(name, pos, side, lines, refusal);
            };
            g_Server.onModMessage = [](const std::string& name, const std::string& channel, const std::string& data) {
                g_ServerApi.modMessage(name, channel, data);
            };
            g_Server.onDropItem = [](const std::string&, const std::string& item, int count, const glm::vec3& at, const GameServer::DropInfo& how) {
                if (BlockRegistry::getInstance().getBlockId(toolslua::itemName(item)) == 0) return;
                const uint32_t id = how.hasVelocity ? g_Entities.dropItem(item, count, at, how.velocity) : g_EntityLua.drop(item, count, at);
                Entity* e = g_Entities.get(id);
                if (!e) return;
                if (how.returned) { e->vel = glm::vec3(0.0f); e->pickupDelay = 3.0f; }
                else if (how.pickupDelay >= 0.0f) e->pickupDelay = how.pickupDelay;
            };
            g_Server.onLeave = [](const std::string& name, const glm::vec3& pos) { g_ServerApi.playerLeft(name, pos); };
            // pinv / pstats (lualib/pinv.lua, lualib/pstats.lua): gives, clears, drops and damage of a joined player whose inventory or health this
            // host keeps are decided in Lua (the global entry points _pinv_action / _pinv_drop; absent = the old way)
            g_Server.actionHook = [](const std::string& name, const std::string& action, const std::string& a, const std::string& b) -> int {
                int r = -1;
                g_ServerApi.call("_pinv_action", [&r](sol::protected_function_result& res) {
                    if (res.get_type() == sol::type::number) r = res.get<int>();
                }, name, action, a, b);
                return r;
            };
            g_Server.dropGate = [](const std::string& name, const std::string& item, int count, bool returned) -> bool {
                bool ok = true;
                g_ServerApi.call("_pinv_drop", [&ok](sol::protected_function_result& res) {
                    if (res.get_type() == sol::type::boolean && !res.get<bool>()) ok = false;
                }, name, item, count, returned);
                return ok;
            };
            g_Server.onChat = [](const std::string& name, std::string& text) { return g_ServerApi.chat(name, text); };
            g_Server.previewsChat = []() { return g_ServerApi.previewsChat(); };
            g_Server.onChatPreview = [](const std::string& name, const std::string& text) { return g_ServerApi.chatPreview(name, text); };
            g_Server.onPlayerHit = [](const std::string& attacker, const std::string& victim, const std::string& item,
                                      const glm::vec3& aPos, const glm::vec3& vPos, const std::string& dim) {
                g_ServerApi.playerHit(attacker, victim, item, aPos, vPos, dim);
            };
            g_Server.canEdit = [](const std::string& name, const glm::ivec3& pos, BlockId oldId, uint8_t oldMeta,
                                  BlockId newId, uint8_t newMeta) {
                return g_ServerApi.canEdit(name, pos, oldId, oldMeta, newId, newMeta);
            };
            g_Server.onCommand = [](const std::string& name, const std::string& command) {
                // Mods' commands first (on_chat_command; LAN guests are never operators)
                {
                    std::function<void(const std::string&)> reply = [name](const std::string& text) {
                        g_Server.messagePlayer(name, text, glm::vec3(0.75f, 0.85f, 1.0f));
                    };
                    bool handled = false;
                    g_ServerApi.call("on_chat_command", [&](sol::protected_function_result& r) {
                        handled = r.get_type() == sol::type::boolean && r.get<bool>();
                    }, command, name, false, reply);
                    if (handled) return;
                }
                const std::string word = command.substr(0, command.find(' '));
                if (word == "gamemode" || word == "gm") {
                    if (command.find(' ') == std::string::npos) {
                        g_Server.messagePlayer(name, "Your game mode: " + g_Server.playerMode(name) + ". Only the host can change it.",
                                               glm::vec3(0.75f, 0.85f, 1.0f));
                    } else {
                        g_Server.messagePlayer(name, "Only the host can change game modes", glm::vec3(1.0f, 0.55f, 0.55f));
                    }
                    return;
                }
                g_Server.messagePlayer(name, "This game doesn't run commands (only /gamemode to see your mode)",
                                       glm::vec3(1.0f, 0.55f, 0.55f));
            };
            g_ServerApi.serverStarted();   // on_server_start()
            askFirewallOnce("firewall_ok_game", "", "BlockSmith");
            if (g_ChatSystem) {
                g_ChatSystem->addMessage("Hosting on port " + std::to_string(p) + ". Friends can join with your IP address.",
                                         glm::vec3(1.0f, 1.0f, 0.4f));
            }
            return std::make_tuple(true, std::string());
        };
        engineTable["stop_hosting"] = []() {
            if (!g_Server.running()) return;
            g_ServerApi.serverStopping();   // on_server_stop()
            g_ServerApi.flush();
            g_Server.stop();
            if (g_ChatSystem) g_ChatSystem->addMessage("Stopped hosting", glm::vec3(1.0f, 1.0f, 0.4f));
        };
        // engine.get_network_info() -> { hosting, joined, port, players, address, fingerprint }
        engineTable["get_network_info"] = [&lua]() {
            sol::table t = lua.create_table();
            t["hosting"] = g_Server.running();
            t["joined"] = g_Client.state() == GameClient::State::Joined;
            t["port"] = static_cast<int>(g_Server.port());
            t["players"] = g_Server.running() ? g_Server.playerCount()
                         : static_cast<int>(g_Client.players().size()) + 1;
            t["address"] = g_Client.address();
            t["fingerprint"] = g_Server.running() ? g_Server.secureIdentityFingerprint() : "";
            return t;
        };
        // ---- Server settings (Settings > Server) ----
        // engine.get_server_settings() -> { motd, max_players, port }
        engineTable["get_server_settings"] = [&lua]() {
            sol::table t = lua.create_table();
            t["motd"] = serverMotd();
            t["max_players"] = serverMaxPlayers();
            t["port"] = serverPort();
            return t;
        };
        // engine.set_server_setting(id, value) -> true, or false + error. Applies straight away
        // while hosting (the port only next time you host).
        engineTable["set_server_setting"] = [](const std::string& id, const std::string& value) {
            if (id == "motd") {
                std::string motd;
                for (char ch : value) if (ch >= 32 && ch < 127) motd += ch;
                if (motd.size() > static_cast<size_t>(net::kMaxMotdLength)) motd.resize(net::kMaxMotdLength);
                g_Settings["server_motd"] = motd;
            } else if (id == "max_players" || id == "port") {
                int v = 0;
                try { v = std::stoi(value); } catch (...) { return std::make_tuple(false, std::string("Type a number")); }
                if (id == "max_players") {
                    if (v < 2 || v > 200) return std::make_tuple(false, std::string("Max players must be 2-200"));
                    g_Settings["server_max_players"] = std::to_string(v);
                } else {
                    if (v < 1024 || v > 65535) return std::make_tuple(false, std::string("Port must be 1024-65535"));
                    g_Settings["server_port"] = std::to_string(v);
                }
            } else {
                return std::make_tuple(false, std::string("Unknown setting"));
            }
            saveSettings();
            if (g_Server.running()) g_Server.setInfo(serverMotd(), serverMaxPlayers());
            return std::make_tuple(true, std::string());
        };

        // ---- Server list status (multiplayer.lua) ----
        // engine.ping_server(address)   starts checking a server (answer comes within ~5 s)
        engineTable["ping_server"] = [](const std::string& address) { g_Pinger.ping(address); };
        // engine.get_server_status(address) -> nil if never pinged, else
        //   { state = "pinging"|"online"|"offline", motd, players, max_players, ping, names = {...},
        //     version, game, compatible, error }
        engineTable["get_server_status"] = [&lua](const std::string& address) -> sol::object {
            const ServerStatus* st = g_Pinger.status(address);
            if (!st) return sol::make_object(lua, sol::lua_nil);
            sol::table t = lua.create_table();
            t["state"] = st->state == ServerStatus::State::Online ? "online"
                       : st->state == ServerStatus::State::Offline ? "offline" : "pinging";
            t["motd"] = st->motd;
            t["players"] = st->players;
            t["max_players"] = st->maxPlayers;
            t["ping"] = st->ping;
            t["version"] = st->version;
            t["game"] = st->game;
            t["game_title"] = st->gameTitle.empty() ? st->game : st->gameTitle;
            // Is that game installed here? (then the player only needs to select it)
            bool installed = false;
            for (const auto& g : getAvailableGames()) if (g.folderName == st->game) installed = true;
            t["game_installed"] = installed;
            t["same_game"] = st->game.empty() || st->game == g_ActiveGameFolder;   // (the one selected: joining loads it)
            t["compatible"] = st->compatible;
            // Which BlockSmith the server runs, and how it compares with this game: "newer" (an
            // update is available for you), "older" (the server is behind), "same", or "" (an older
            // server that doesn't say)
            t["engine_version"] = st->engineVersion;
            t["engine_commit"] = st->engineCommit;
            {
                update::Version sv, mine;
                std::string cmp;
                if (update::parseVersion(st->engineVersion, sv) && update::parseVersion(BLOCKSMITH_VERSION, mine)) {
                    const int c = update::compare(sv, mine);
                    cmp = c > 0 ? "newer" : (c < 0 ? "older" : "same");
                }
                t["engine_compare"] = cmp;
            }
            t["error"] = st->error;
            sol::table names = lua.create_table();
            for (size_t i = 0; i < st->names.size(); ++i) names[i + 1] = st->names[i];
            t["names"] = names;
            return t;
        };

        // ---- My Servers (server_manager.lua): dedicated servers set up from the game ----
        // engine.list_games() -> { { folder, title, description }, ... }
        engineTable["list_games"] = [&lua]() {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& g : getAvailableGames()) {
                sol::table e = lua.create_table();
                e["folder"] = g.folderName;
                e["title"] = g.title;
                e["description"] = g.description;
                t[i++] = e;
            }
            return t;
        };
        // engine.list_server_profiles() -> { "Survival", "Skyblock", ... }   (folders in servers/)
        engineTable["list_server_profiles"] = [&lua]() {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& p : listServerProfiles()) t[i++] = p;
            return t;
        };
        // engine.get_server_profile(name) -> { name=..., motd=..., game=..., port=..., ... } (all strings)
        engineTable["get_server_profile"] = [&lua](const std::string& profile) {
            sol::table t = lua.create_table();
            for (const auto& [k, v] : readServerProfile(profile)) t[k] = v;
            return t;
        };
        // engine.save_server_profile(name, settings) -> true, or false + error
        engineTable["save_server_profile"] = [](const std::string& profile, sol::table settings) {
            std::map<std::string, std::string> values = readServerProfile(profile);
            for (const auto& s : serverSettingInfo()) {
                sol::object v = settings[s.key];
                if (v.is<std::string>()) values[s.key] = v.as<std::string>();
                else if (v.is<double>()) values[s.key] = std::to_string(static_cast<long long>(v.as<double>()));
                else if (v.is<bool>()) values[s.key] = v.as<bool>() ? "true" : "false";
            }
            std::string error;
            const bool ok = writeServerProfile(profile, values, error);
            return std::make_tuple(ok, error);
        };
        // engine.create_server_profile(displayName) -> folder name, or nil + error
        engineTable["create_server_profile"] = [&lua](const std::string& displayName) {
            const std::string folder = serverProfileFolder(displayName);
            if (folder.empty()) {
                return std::make_tuple(sol::make_object(lua, sol::lua_nil), std::string("Type a name with letters or numbers"));
            }
            std::error_code ec;
            if (fs::exists(serverProfilesRoot() / folder, ec)) {
                return std::make_tuple(sol::make_object(lua, sol::lua_nil), std::string("There's already a server called '" + folder + "'"));
            }
            // Defaults: this game, a world named after the server, the next free port
            std::map<std::string, std::string> values;
            values["name"] = displayName;
            values["game"] = g_LoadedGameFolder;
            values["world"] = folder;
            int port = net::kDefaultPort;
            for (const auto& other : listServerProfiles()) {
                port = std::max(port, settingIntFrom(readServerProfile(other), "port", net::kDefaultPort) + 1);
            }
            if (port == static_cast<int>(net::kLanPort)) ++port;   // the LAN list uses 30001
            values["port"] = std::to_string(port);
            std::string error;
            if (!writeServerProfile(folder, values, error)) {
                return std::make_tuple(sol::make_object(lua, sol::lua_nil), error);
            }
            return std::make_tuple(sol::make_object(lua, folder), std::string());
        };
        // engine.delete_server_profile(name) -> true, or false + error (its world in saves/ is kept)
        engineTable["delete_server_profile"] = [](const std::string& profile) {
            if (serverProfileFolder(profile) != profile || profile.empty()) {
                return std::make_tuple(false, std::string("Invalid server name"));
            }
            std::error_code ec;
            fs::remove_all(serverProfilesRoot() / profile, ec);
            if (ec) return std::make_tuple(false, "Couldn't delete it: " + ec.message());
            return std::make_tuple(true, std::string());
        };
        // engine.list_mods_for_game(game) -> { { id, title, description, source = "Game"|"Global", required }, ... }
        engineTable["list_mods_for_game"] = [&lua](const std::string& game) {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& m : listModsForGame(game)) {
                sol::table e = lua.create_table();
                e["id"] = m.id;
                e["title"] = m.title;
                e["description"] = m.description;
                e["source"] = m.source;
                e["required"] = m.required;
                t[i++] = e;
            }
            return t;
        };
        // engine.start_server_profile(name) -> true, or false + error (opens the server's window)
        engineTable["start_server_profile"] = [](const std::string& profile) {
            const fs::path serverExe = findServerExe();
            if (!serverExe.empty()) askFirewallOnce("firewall_ok_server", serverExe.string(), "BlockSmith Server");
            std::string error;
            const bool ok = startServerProfile(profile, error);
            return std::make_tuple(ok, error);
        };
        engineTable["stop_server_profile"] = [](const std::string& profile) { stopServerProfile(profile); };
        engineTable["open_server_profile_folder"] = [](const std::string& profile) {
            openFolderInExplorer(serverProfilesRoot() / profile);
        };
        engineTable["has_server_build"] = []() { return !findServerExe().empty(); };
        // engine.allow_firewall() -> asks Windows again to let this game accept connections
        //   (for a "Fix: friends can't join" button). Returns ok, status: true, "allowed" (always,
        //   off Windows) / false, "failed" / false, "pending" (Windows is still applying it; the
        //   game records the result itself when it finishes - asking again meanwhile starts nothing)
        engineTable["allow_firewall"] = []() {
            const FirewallStatus st = allowThroughFirewall("", "BlockSmith");
            if (st == FirewallStatus::Allowed) { g_Settings["firewall_ok_game"] = "1"; saveSettings(); }
            if (st == FirewallStatus::Pending) g_FirewallWatch["BlockSmith"] = "firewall_ok_game";
            return std::make_tuple(st == FirewallStatus::Allowed,
                                   std::string(st == FirewallStatus::Allowed ? "allowed"
                                               : st == FirewallStatus::Pending ? "pending" : "failed"));
        };

        // engine.get_lan_games() -> { { address, host, motd, players, max_players }, ... }
        engineTable["get_lan_games"] = [&lua]() {
            sol::table t = lua.create_table();
            int i = 1;
            for (const auto& g : g_Lan.games()) {
                sol::table e = lua.create_table();
                e["address"] = g.address;
                e["host"] = g.hostName;
                e["motd"] = g.motd;
                e["players"] = g.players;
                e["max_players"] = g.maxPlayers;
                t[i++] = e;
            }
            return t;
        };
        // engine.is_scanning_lan() -> true while listening for LAN games
        engineTable["is_scanning_lan"] = []() { return g_Lan.running(); };
        // engine.has_server_icon() -> true if server_icon.png exists (Settings > Server)
        engineTable["has_server_icon"] = []() {
            std::error_code ec;
            return fs::exists(serverIconFile(), ec);
        };

        // engine.get_player_list() -> { title = "...", players = { { name, ping, host, you }, ... } }
        //   ping is in ms (-1 = not known yet). Used by player_list.lua (hold Tab).
        engineTable["get_player_list"] = [&lua]() {
            sol::table t = lua.create_table();
            sol::table list = lua.create_table();
            int i = 1;
            auto add = [&](const std::string& name, int ping, bool host, bool you) {
                sol::table e = lua.create_table();
                e["name"] = name;
                e["ping"] = ping;
                e["host"] = host;
                e["you"] = you;
                list[i++] = e;
            };
            if (g_Server.running()) {
                t["title"] = "Hosting on port " + std::to_string(g_Server.port());
                add(playerName(), 0, true, true);
                for (const auto& [id, v] : g_Server.players()) add(v.name, v.ping, false, false);
            } else if (g_Client.state() == GameClient::State::Joined) {
                t["title"] = g_Client.address();
                for (const auto& [id, v] : g_Client.players()) add(v.name, v.ping, id == 0, false);
                add(playerName(), g_Client.ping(), false, true);
            } else {
                t["title"] = "Singleplayer";
                add(playerName(), -1, false, true);
            }
            t["players"] = list;
            return t;
        };
        // engine.send_to_server(channel, data) -> true if sent: a message for the server's mods
        // (their on_mod_message(name, channel, data)). In singleplayer, or when hosting, this
        // game is the server: its own on_mod_message gets it (next frame), with your name.
        // data is text (numbers become text); at most 4 KB; a flood is dropped by the server.
        engineTable["send_to_server"] = [](const std::string& channel, sol::object data) {
            std::string text;
            if (data.get_type() == sol::type::string) text = data.as<std::string>();
            else if (data.get_type() == sol::type::number) {
                char buf[40];
                std::snprintf(buf, sizeof(buf), "%.14g", data.as<double>());
                text = buf;
            } else if (data.valid() && data.get_type() != sol::type::lua_nil) return false;
            if (!net::validModChannel(channel) || text.size() > net::kMaxModMessageFromPlayer) return false;
            if (g_Client.active()) return g_Client.sendModMessage(channel, text);
            if (g_ModToOwnServer.size() >= 4096) return false;
            g_ModToOwnServer.push_back({ channel, text });
            return true;
        };
        // engine.reload_mods() -> true, or false + why: saves the world, starts every mod again
        // from scratch and opens the world again where you were (a mod developer's "apply my
        // changes"). Only in your own world, with nobody else connected.
        engineTable["reload_mods"] = [](sol::this_state ts) -> std::tuple<bool, sol::object> {
            std::string why;
            std::cout << "[ReloadDiag] Lua reload_mods called" << std::endl; std::cout.flush();
            if (requestModReload(why, "asked for")) return std::make_tuple(true, sol::make_object(ts, sol::lua_nil));
            std::cout << "[ReloadDiag] requestModReload rejected: " << why << std::endl; std::cout.flush();
            return std::make_tuple(false, sol::make_object(ts, why));
        };
        // engine.send_chat(text) -> sends a chat message to everyone (multiplayer only). True if sent.
        engineTable["send_chat"] = [](const std::string& text) {
            if (g_Server.running()) { g_Server.sendChat(text); return true; }
            if (g_Client.state() == GameClient::State::Joined) { g_Client.sendChat(text); return true; }
            return false;
        };

        // ---- Mods screen (used by mods_menu.lua) ----
        // engine.list_mods() -> { { id, title, author, description, image, version, depends,
        //                           source, path, status, error, lua_files, is_folder }, ... }
        // status is "loaded", "error" or "not_loaded"
        engineTable["list_mods"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& m : listInstalledMods()) {
                sol::table e = lua.create_table();
                e["id"] = m.id;
                e["title"] = m.title;
                e["author"] = m.author;
                e["description"] = m.description;
                e["image"] = m.image;
                e["icon"] = m.icon;
                e["version"] = m.version;
                e["depends"] = m.depends;
                e["source"] = m.source;
                e["path"] = m.path;
                e["status"] = m.status;
                e["error"] = m.error;
                e["lua_files"] = m.luaFiles;
                e["is_folder"] = m.isFolder;
                e["enabled"] = m.enabled;
                e["required"] = m.required;
                e["restart_needed"] = m.restartNeeded;
                t[idx++] = e;
            }
            // The player's client mods (clientmods/), after the others. Off until switched on.
            if (g_ClientMods) {
                for (const auto& m : g_ClientMods->list()) {
                    sol::table e = lua.create_table();
                    e["id"] = "client:" + m.name;
                    e["title"] = m.title;
                    e["author"] = m.author;
                    e["description"] = m.description;
                    e["image"] = resolvePreviewImage(m.path, m.image);
                    e["icon"] = resolveIconImage(m.path, "");
                    e["version"] = m.version;
                    e["depends"] = m.depends;
                    e["source"] = std::string("Client mod");
                    e["path"] = m.path;
                    e["status"] = m.status;
                    e["error"] = m.error;
                    e["lua_files"] = m.luaFiles;
                    e["is_folder"] = true;
                    e["enabled"] = m.enabled;
                    e["required"] = false;
                    e["restart_needed"] = m.restartNeeded;
                    e["client"] = true;
                    t[idx++] = e;
                }
            }
            return t;
        };
        // engine.get_client_mods_folder() -> the full path of the clientmods folder in use
        engineTable["get_client_mods_folder"] = []() -> std::string {
            if (!g_ClientMods) return "";
            std::error_code ec;
            return fs::absolute(g_ClientMods->folder(), ec).string();
        };
        // ---- packages: mods, texture packs and games (ModPackage.h, docs/guides/mod_packages.md) ----
        // engine.modpkg_inspect(path) -> { ok, kind = "mod" | "texturepack" | "game", id, title, author, version, license, description,
        //   depends, engine, homepage, sha256, files = { ... }, file_count, bytes, problems = { ... }, warnings = { ... }, installed,
        //   installed_from_package, installed_version, update = "new" | "update" | "same" | "older" }   (reads the package, writes nothing)
        // engine.modpkg_install(path) -> id, kind, or nil + why      engine.modpkg_uninstall(id, kind) -> true, or false + why
        // engine.modpkg_installed(kind) -> { id = version, ... }     engine.modpkg_pack(id, kind [, out_path]) -> path, or nil + why
        auto modpkgStaging = []() { std::error_code ec; return fs::absolute(globalModsFolder(), ec).parent_path() / "cache" / "modpkg"; };
        auto modpkgEngine = []() { std::string v = BLOCKSMITH_VERSION; const size_t d = v.find('-'); return d == std::string::npos ? v : v.substr(0, d); };
        auto modpkgDirs = []() { return modpkg::Dirs{ globalModsFolder(), texturePacksRoot(), gamesFolder() }; };
        engineTable["modpkg_inspect"] = [&lua, modpkgEngine, modpkgDirs](const std::string& path) {
            const modpkg::Info i = modpkg::inspect(fs::u8path(path), modpkgDirs(), modpkgEngine());
            sol::table t = lua.create_table();
            t["ok"] = i.ok; t["kind"] = i.kind; t["path"] = i.path; t["sha256"] = i.sha256; t["id"] = i.id; t["title"] = i.title; t["author"] = i.author;
            t["version"] = i.version; t["license"] = i.license; t["description"] = i.description; t["depends"] = i.depends;
            t["engine"] = i.engine; t["homepage"] = i.homepage; t["bytes"] = static_cast<double>(i.bytes); t["file_count"] = static_cast<int>(i.files.size());
            t["installed"] = i.installed; t["installed_from_package"] = i.installedFromPackage; t["installed_version"] = i.installedVersion; t["update"] = i.update;
            sol::table files = lua.create_table(), problems = lua.create_table(), warnings = lua.create_table();
            for (size_t k = 0; k < i.files.size() && k < 300; ++k) files[k + 1] = i.files[k];
            for (size_t k = 0; k < i.problems.size(); ++k) problems[k + 1] = i.problems[k];
            for (size_t k = 0; k < i.warnings.size(); ++k) warnings[k + 1] = i.warnings[k];
            t["files"] = files; t["problems"] = problems; t["warnings"] = warnings;
            return t;
        };
        engineTable["modpkg_install"] = [modpkgStaging, modpkgEngine, modpkgDirs](const std::string& path) -> std::tuple<sol::optional<std::string>, std::string> {
            modpkg::Info info; std::string err;
            if (!modpkg::install(fs::u8path(path), modpkgDirs(), modpkgStaging(), info, err, modpkgEngine())) return { sol::nullopt, err };
            std::cout << "[Mods] Installed " << info.kind << " " << info.id << " " << info.version << " from a package" << std::endl;
            return { info.id, info.kind };
        };
        engineTable["modpkg_uninstall"] = [modpkgStaging, modpkgDirs](const std::string& id, sol::optional<std::string> kind) -> std::tuple<bool, std::string> {
            std::string err;
            const bool ok = modpkg::uninstall(modpkgDirs(), modpkgStaging(), kind.value_or("mod"), id, err);
            return { ok, err };
        };
        engineTable["modpkg_installed"] = [&lua, modpkgDirs](sol::optional<std::string> kind) {
            sol::table t = lua.create_table();
            for (const auto& [id, v] : modpkg::installedPackages(modpkgDirs().forKind(kind.value_or("mod")))) t[id] = v;
            return t;
        };
        engineTable["modpkg_pack"] = [modpkgStaging, modpkgDirs](const std::string& id, sol::optional<std::string> kind, sol::optional<std::string> out) -> std::tuple<sol::optional<std::string>, std::string> {
            std::string err;
            const fs::path file = out ? fs::u8path(*out) : modpkgStaging().parent_path() / "packages" / (id + ".bsmod");
            if (!modpkg::validId(id)) return { sol::nullopt, "not a valid id" };
            if (!modpkg::pack(modpkgDirs().forKind(kind.value_or("mod")) / id, file, err)) return { sol::nullopt, err };
            return { file.string(), std::string() };
        };
        // engine.modpkg_convert(zip_path [, opts]) -> { ok, kind, id, out, files, notes = { "what was left out / guessed", ... }, error }
        // Turns an ordinary .zip (a GitHub download, a resource pack, a loose mod) into a package: finds the mod / texture pack / game
        // inside, tidies names, leaves out what a package may not hold, fills in the config file's missing lines (ModPackage.h, convertZip).
        // opts: { keep = true (write <game>/packages/<id>.bsmod, else cache/packages/), kind = "mod"|"texturepack"|"game", id, title, author,
        //         version, license, description }.  Read-only on the zip; the new package is then judged like any other (engine.modpkg_inspect).
        engineTable["modpkg_convert"] = [&lua, modpkgStaging](const std::string& path, sol::optional<sol::table> opts) {
            modpkg::ConvertOptions o; bool keep = false;
            if (opts) {
                auto str = [&](const char* k) { sol::optional<std::string> v = (*opts)[k]; return v.value_or(std::string()); };
                o.kind = str("kind"); o.id = str("id"); o.title = str("title"); o.author = str("author");
                o.version = str("version"); o.license = str("license"); o.description = str("description");
                sol::optional<bool> kp = (*opts)["keep"]; keep = kp.value_or(false);
            }
            const fs::path outDir = keep ? modpkgStaging().parent_path().parent_path() / "packages" : modpkgStaging().parent_path() / "packages";
            const modpkg::ConvertResult r = modpkg::convertZip(fs::u8path(path), outDir, o);
            sol::table t = lua.create_table();
            t["ok"] = r.ok; t["kind"] = r.kind; t["id"] = r.id; t["out"] = r.out; t["error"] = r.error; t["files"] = static_cast<int>(r.files);
            sol::table notes = lua.create_table();
            for (size_t k = 0; k < r.notes.size(); ++k) notes[k + 1] = r.notes[k];
            t["notes"] = notes;
            if (r.ok) std::cout << "[Mods] Converted " << path << " to a " << r.kind << " package: " << r.out << std::endl;
            return t;
        };
        // engine.open_url(url) -> true if it was handed to the player's browser: http(s) addresses of plain URL characters only (WebLink.h);
        // call it from a click ("Get" in Online content), never on its own
        engineTable["open_url"] = [](const std::string& url) { return weblink::open(url); };
        // engine.take_dropped_package() -> path or nil: a .bsmod dropped on the window (once)
        engineTable["take_dropped_package"] = []() -> sol::optional<std::string> {
            if (g_PendingModPackage.empty()) return sol::nullopt;
            std::string p = g_PendingModPackage; g_PendingModPackage.clear(); return p;
        };
        // engine.pick_file([title [, what [, ext]]]) -> the full path of the file the player chose in the system's own Open window, or nil
        // (cancelled) and a reason when there is no such window. Waits for the answer: call it from a click. e.g. engine.pick_file("Choose a skin", "PNG pictures", "png"); several kinds: "bsmod;zip"
        engineTable["pick_file"] = [](sol::optional<std::string> title, sol::optional<std::string> what, sol::optional<std::string> ext) -> std::tuple<sol::optional<std::string>, std::string> {
            std::string reason; const std::string path = filedialog::openFile(title.value_or(""), what.value_or(""), ext.value_or(""), reason);
            if (path.empty()) return { sol::nullopt, reason };
            return { path, std::string() };
        };
        // engine.open_mods_folder(["client"]): the mods folder, or "client" = the client mods folder
        engineTable["open_mods_folder"] = [](sol::optional<std::string> which) {
            if (which && *which == "client" && g_ClientMods) {
                std::error_code ec;
                const fs::path dir = g_ClientMods->folder();
                fs::create_directories(dir, ec);
                std::string abs = fs::absolute(dir, ec).string();
                abs.erase(std::remove(abs.begin(), abs.end(), '"'), abs.end());
#if defined(_WIN32)
                const std::string cmd = "explorer \"" + abs + "\"";
#elif defined(__APPLE__)
                const std::string cmd = "open \"" + abs + "\"";
#else
                const std::string cmd = "xdg-open \"" + abs + "\" &";
#endif
                std::cout << "[Mods] Opening " << abs << std::endl;
                (void)std::system(cmd.c_str());
                return;
            }
            openModsFolder();
        };

        // ---- Shader packs (ShaderPacks.h) ----
        // engine.list_shader_packs() -> { { id, title, author, description, version, game, active }, ... }
        engineTable["list_shader_packs"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& p : shaderpacks::list(g_ActiveGameFolder)) {
                sol::table e = lua.create_table();
                e["id"] = p.id;
                e["title"] = p.title;
                e["author"] = p.author;
                e["description"] = p.description;
                e["version"] = p.version;
                e["game"] = p.source;
                e["active"] = g_ShaderPacks.id() == p.id && g_ShaderPacks.active();
                t[idx++] = e;
            }
            return t;
        };
        // engine.get_shader_pack() -> the chosen pack's id ("" = none), and why it is not running ("" = it is)
        engineTable["get_shader_pack"] = []() {
            syncShaderPack();
            const auto it = g_Settings.find("shader_pack");
            return std::make_tuple(it == g_Settings.end() ? std::string() : it->second, g_ShaderPacks.error());
        };
        // engine.set_shader_pack(id) -> true, or false + the reason (a compile error). "" = none. Applies at once.
        // (the player's choice, like the lighting: only a click in Settings changes it - mods can't, a server's included)
        engineTable["set_shader_pack"] = [](const std::string& id) {
            if (!g_PlayerSettingsClick) return std::make_tuple(false, std::string("Only the player can change this, in Settings"));
            g_Settings["shader_pack"] = id;
            saveSettings();
            g_ShaderPackTried = id + "|" + g_ActiveGameFolder;
            const bool ok = useShaderPack(id);
            std::string why = g_ShaderPacks.error();
            if (!ok && why.empty()) why = "there is no such shader pack";
            return std::make_tuple(ok, ok ? std::string() : why);
        };
        // engine.get_shader_pack_options() -> the running pack's { { id, label, toggle, min, max, default, value }, ... }
        engineTable["get_shader_pack_options"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& o : g_ShaderPacks.options()) {
                sol::table e = lua.create_table();
                e["id"] = o.id;
                e["label"] = o.label;
                e["toggle"] = o.toggle;
                e["min"] = o.min;
                e["max"] = o.max;
                e["default"] = o.def;
                e["value"] = o.value;
                t[idx++] = e;
            }
            return t;
        };
        // engine.set_shader_pack_option(id, value): changes it at once (from a click in Settings, like set_shader_pack)
        engineTable["set_shader_pack_option"] = [](const std::string& id, float value) {
            if (!g_PlayerSettingsClick || !std::isfinite(value)) return false;
            for (auto& o : g_ShaderPacks.options()) {
                if (o.id != id) continue;
                o.value = std::clamp(value, o.toggle ? 0.0f : o.min, o.toggle ? 1.0f : o.max);
                g_Settings["shaderpack." + g_ShaderPacks.id() + "." + o.id] = std::to_string(o.value);
                saveSettings();
                return true;
            }
            return false;
        };
        engineTable["open_shader_packs_folder"] = []() { openFolder(shaderpacks::root()); };

        // ---- Texture packs (used by texture_packs.lua) ----
        // engine.list_texture_packs() -> { { id, title, author, description, path, image, images,
        //                                    replaces, active }, ... }
        //   The first entry is always the default textures (id = "").
        engineTable["list_texture_packs"] = [&lua]() {
            sol::table t = lua.create_table();
            int idx = 1;
            for (const auto& p : listTexturePacks()) {
                sol::table e = lua.create_table();
                e["id"] = p.id;
                e["title"] = p.title;
                e["author"] = p.author;
                e["description"] = p.description;
                e["path"] = p.path;
                e["image"] = p.image;
                e["icon"] = p.icon;
                e["version"] = p.version;
                e["images"] = p.images;
                e["replaces"] = p.replaces;
                e["total"] = static_cast<int>(g_LayerSources.size() + g_StandardTextureSources.size());
                int order = 0;                                   // 1 = the pack that wins, 0 = not in use
                for (size_t i = 0; i < g_TexturePackStack.size(); ++i) if (g_TexturePackStack[i] == p.id) order = static_cast<int>(i) + 1;
                e["order"] = order;
                e["active"] = p.id.empty() ? g_TexturePackStack.empty() : order > 0;
                t[idx++] = e;
            }
            return t;
        };
        // engine.set_texture_pack(id) -> true, or false + reason. "" = default. Applies immediately.
        engineTable["set_texture_pack"] = [](const std::string& id) {
            std::string error;
            const bool ok = setTexturePack(id, error);
            return std::make_tuple(ok, error);
        };
        engineTable["get_texture_pack"] = []() { return g_ActiveTexturePack; };
        // engine.set_texture_packs({ id, ... }) -> true, or false + reason: several at once, the first one wins. {} = default.
        engineTable["set_texture_packs"] = [](const sol::table& list) {
            std::vector<std::string> ids;
            for (size_t i = 1; i <= list.size(); ++i) ids.push_back(list.get_or(i, std::string()));
            std::string error;
            const bool ok = setTexturePacks(ids, error);
            return std::make_tuple(ok, error);
        };
        engineTable["get_texture_packs"] = [&lua]() {
            sol::table t = lua.create_table();
            for (size_t i = 0; i < g_TexturePackStack.size(); ++i) t[i + 1] = g_TexturePackStack[i];
            return t;
        };
        engineTable["open_texture_packs_folder"] = []() { openTexturePacksFolder(); };
        // engine.get_pack_generation() -> a number that changes whenever the packs in use change
        engineTable["get_pack_generation"] = []() { return g_TexturePackGeneration; };
        // engine.get_pack_files(path) -> the text of `path` ("lang/fr_fr.json") in every pack in use that has it, the one that
        //   wins last (so applying them in order gives the right answer). Looked for in the pack and its assets/<name>/ folders.
        engineTable["get_pack_files"] = [&lua](const std::string& file) {
            sol::table out = lua.create_table();
            if (file.empty() || file.find("..") != std::string::npos || file[0] == '/' || file.find(':') != std::string::npos) return out;
            const std::vector<std::string> folders = packFolders();
            for (auto it = folders.rbegin(); it != folders.rend(); ++it) {
                std::error_code ec;
                const fs::path p = fs::path(*it) / file;
                if (!fs::is_regular_file(p, ec) || fs::file_size(p, ec) > 4u * 1024 * 1024) continue;
                bsvfs::ifstream in(p, std::ios::binary);
                out.add(std::string((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>()));
            }
            return out;
        };
        // ---- Which mods a world runs (world list > Mods) ----
        // engine.get_world_mods(world) -> { game = "...", mods = { { id, title, description,
        //     source = "Game"|"Global", required, enabled, default, choice }, ... } }
        //   Game mods are always on. For mods/ folder mods: `default` = on for the game (Mods
        //   screen), `choice` = the world's own (true / false, nil = follows the game),
        //   `enabled` = what the world runs. `loaded` = running right now.
        engineTable["get_world_mods"] = [&lua](const std::string& worldName) -> sol::object {
            if (!validFolderName(worldName)) return sol::make_object(lua, sol::lua_nil);
            const std::string game = worldGame(worldName);
            const auto defaults = loadGameModDefaults(game);
            const auto choices = loadWorldModChoices(worldName);
            sol::table t = lua.create_table();
            sol::table list = lua.create_table();
            int i = 1;
            // the ones a world can switch first, then the game's own
            for (const auto& id : installedGlobalModIds()) {
                sol::table e = lua.create_table();
                std::string title = id, description;
                const fs::path folder = globalModsFolder() / id;
                std::error_code ec;
                if (fs::is_directory(folder, ec)) {
                    auto conf = readConfFile(folder / "mod.conf");
                    if (!conf["title"].empty()) title = conf["title"];
                    else if (!conf["name"].empty()) title = conf["name"];
                    description = conf["description"];
                }
                const bool required = modIsRequired(folder, id);
                const auto d = defaults.find(id);
                const auto c = choices.find(id);
                e["id"] = id; e["title"] = title; e["description"] = description;
                e["source"] = "Global"; e["required"] = required;
                e["default"] = required || (d != defaults.end() && d->second);
                if (c != choices.end() && !required) e["choice"] = c->second;
                e["enabled"] = globalModOn(game, worldName, id, &defaults, &choices);
                e["loaded"] = (!g_MenuOnlySession || id == "base") && g_LoadedGlobalMods.count(id) > 0 && game == g_LoadedGameFolder;
                list[i++] = e;
            }
            for (const auto& m : listModsForGame(game)) {
                if (m.source != "Game") continue;
                sol::table e = lua.create_table();
                e["id"] = m.id; e["title"] = m.title; e["description"] = m.description;
                e["source"] = "Game"; e["required"] = true; e["enabled"] = true; e["default"] = true;
                e["loaded"] = !g_MenuOnlySession && (game == g_LoadedGameFolder);
                list[i++] = e;
            }
            t["game"] = game;
            t["mods"] = list;
            return t;
        };
        // engine.set_world_mod(world, id, on) -> true, or false + reason. on = true / false, or
        //   nil to follow the game's default again. Used the next time the world is opened.
        engineTable["set_world_mod"] = [](const std::string& worldName, const std::string& id, sol::optional<bool> on) {
            if (!validFolderName(worldName)) return std::make_tuple(false, std::string("Invalid world name."));
            std::error_code ec;
            if (!fs::is_directory(savesRoot() / worldName, ec)) return std::make_tuple(false, std::string("No such world."));
            if (!validModId(id)) return std::make_tuple(false, std::string("Invalid mod name."));
            if (!fs::exists(globalModsFolder() / id, ec)) return std::make_tuple(false, std::string("Mod not found."));
            if (modIsRequired(globalModsFolder() / id, id)) {
                return std::make_tuple(false, std::string("This mod is required and always runs."));
            }
            auto choices = loadWorldModChoices(worldName);
            if (on) choices[id] = *on; else choices.erase(id);
            if (!writeOnOffFile(worldModsFile(worldName), choices,
                                "# Mods from the mods/ folder this world runs (true) or doesn't (false). Mods not\n"
                                "# listed follow the game's choice (the Mods screen). The game's own mods always run.\n")) {
                return std::make_tuple(false, std::string("Could not save the world's mod list."));
            }
            return std::make_tuple(true, std::string());
        };

        // engine.set_mod_enabled(id, on) -> true, or false + reason: on by default for the selected
        //   game's worlds (a world's own choice wins). Applies when a world is opened.
        engineTable["set_mod_enabled"] = [](const std::string& id, bool on) {
            std::string error;
            if (id.rfind("client:", 0) == 0) {   // a client mod (clientmods/mods.conf)
                const bool ok = g_ClientMods && g_ClientMods->setEnabled(id.substr(7), on, error);
                if (!g_ClientMods && error.empty()) error = "Client mods aren't available.";
                return std::make_tuple(ok, error);
            }
            const bool ok = setModEnabled(id, on, error);
            return std::make_tuple(ok, error);
        };

}

std::string blockModOf(const std::string& name) {
    auto it = g_BlockMod.find(name);
    return it == g_BlockMod.end() ? std::string() : it->second;
}

std::string blockFullName(const BlockProperty& b) {
    const std::string mod = blockModOf(b.name);
    return mod.empty() ? b.name : mod + ":" + b.name;
}


// A per-entity model / texture (Entity::model / texture; "" keeps the type's): one cached visual per combination
const EntityVisual* entityVisualFor(const std::string& type, const std::string& wanted, const std::string& texture) {
    auto base = g_EntityVisuals.find(type);
    if (base == g_EntityVisuals.end()) return nullptr;
    std::string model = wanted;
    if (!g_ModelReplacements.empty()) {          // the player would rather see another shape
        const auto r = g_ModelReplacements.find(model.empty() ? base->second.modelRef : model);
        if (r != g_ModelReplacements.end()) model = r->second;
    }
    std::string skin = texture;
    if (!g_TextureReplacements.empty()) {
        const auto r = g_TextureReplacements.find(skin.empty() ? base->second.texture : skin);
        if (r != g_TextureReplacements.end()) skin = r->second;
    }
    if (model.empty() && skin.empty()) return &base->second;
    static std::map<std::string, EntityVisual> cache;
    static size_t generation = 0;
    const std::string key = type + "\x1f" + model + "\x1f" + skin;
    auto it = cache.find(key);
    if (it != cache.end() && it->second.model) return &it->second;
    if (it != cache.end()) return &base->second;             // it failed to load once: the type's own
    if (cache.size() > 200) cache.clear();                    // (a mod that makes a new texture per mob)
    (void)generation;
    EntityVisual v = base->second;
    v.modelRef = model.empty() ? base->second.modelRef : model;
    v.texture = skin.empty() ? base->second.texture : skin;
    auto am = std::make_shared<AnimatedModel>();
    if (!v.modelRef.empty() && loadModelRef(*am, v.modelRef, "entity " + type + " (per-mob model)")) {
        v.model = am;
        loadModelTextures(*v.model, v.texture);
    } else {
        v.model = nullptr;
    }
    auto ins = cache.emplace(key, v);
    return ins.first->second.model ? &ins.first->second : &base->second;
}
