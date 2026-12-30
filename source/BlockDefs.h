// SPDX-License-Identifier: LGPL-2.1-or-later
// Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
#pragma once
// engine.register_block(...) - shared by the game and the headless server, so both agree
// on every block's properties (solid, transparent, walkable...). Movement prediction
// depends on that: if the server thought a block was solid and the game didn't, players
// would keep getting pulled back.
//
// Textures are loaded through `loadTexture` (the game uploads them to the GPU; the server
// passes a function that does nothing and returns -1).

#include <functional>
#include <vector>
#include <string>
#include <sol/sol.hpp>

using TextureLoader = std::function<int(const std::string& path)>;   // -> texture layer, or -1
// connected_texture: layer -> first of its 16 joined-side variants (set by EngineCore.h, which owns the layers)
inline std::function<int(int)> g_MakeConnectedLayers;
// texture_variants: (layer, another picture's layer), set by EngineCore.h
inline std::function<void(int, int)> g_AddTextureVariant;

struct BlockProperty;

// Survival digging fields from a Lua table (hardness, tool, needs_tool, drops, tool_type,
// tool_speed). Used by register_block's properties and engine.override_block.
// Forgets every block (the mods are being loaded again): ids start from 1 again
void resetBlockDefinitions();

// What each engine.register_block call was given, in order, as data (LuaValueCodec.h): the dedicated server sends
// it to a game that takes the server's definitions instead of running its mods.
struct BlockDefRecord { std::string name, modPath, payload; };
const std::vector<BlockDefRecord>& blockDefLog();

void applyDigProperties(BlockProperty& block, const sol::table& props);

// Seconds to dig a block by hand: its hardness, or a sensible guess from its name for
// blocks registered without one (stone 1.5, logs 2, dirt 0.5, leaves 0.2, plants 0...).
// -1 = can't be dug.
float blockHardness(const BlockProperty& block);
// sounds = { footstep = "...", dig = {name=..., gain=..., pitch=...}, dug = ..., place = ... }
void applySoundProperties(BlockProperty& block, const sol::table& props);
// Light: light = 0..15 (or { r, g, b } levels), light_color = { r, g, b } (0..255 or 0..1) or
// "#rrggbb", light_absorb = extra light lost passing through, light_filter = { r, g, b } colour
// let through (stained glass). See Light.h.
void applyLightProperties(BlockProperty& block, const sol::table& props);
// pattern = "tank": tank = { fluid = "water", box = { x0, y0, z0, x1, y1, z1 } (pixels, 0..16),
// inset = 1 (pixels), stream = false, floor = inset (pixels: where the liquid starts),
// shell = true (draw the box), fluid2 = nil (a second liquid layered on top) }
void applyTankProperties(BlockProperty& block, const sol::table& props);
// The tool type a block wants when it didn't say ("pickaxe" for stone, "axe" for wood...)
std::string blockTool(const BlockProperty& block);
bool blockNeedsTool(const BlockProperty& block);

void registerBlockDefinition(const std::string& name, float r, float g, float b,
                             sol::object texObj, sol::object overlayObj,
                             sol::optional<sol::table> propsTable, const TextureLoader& loadTexture);

// What a call to engine.register_block / engine.register_item asked for, in either form
struct RegisterCall {
    std::string name;
    float r = 1.0f, g = 1.0f, b = 1.0f;
    sol::object tex, overlay;
    sol::optional<sol::table> props;
};
// Throws (a Lua error with a readable message) when the call is wrong
RegisterCall parseRegisterArgs(sol::variadic_args va, bool item);
