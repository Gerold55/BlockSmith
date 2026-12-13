-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- init.lua - Central Engine Entry Point & Script Loader
print("[Lua] Initializing Voxel Engine Lua Environment...")

-- Load dependent UI modules safely using the mod's absolute path
local mod_path = g_CurrentModPath or "../../games/craft_and_ruin/mods/inventory"
dofile(mod_path .. "/inventory.lua")

-- (The old on_engine_init / on_frame_render / on_mouse_click functions that stood here were never called by the engine:
-- the creative screen is driven by Inventory.cpp, which calls handle_creative_click and friends in inventory.lua.)
