-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- world_select.lua - the Singleplayer page: your worlds, and creating / deleting them
-- ---------------------------------------------------------------------------
-- A card over the title screen's panorama:
--   header   - "Singleplayer", the game and how many worlds; a search box; New World
--   left     - the worlds, most recently played first: a picture of each (its thumbnail),
--              its name, Survival / Creative and when it was last played
--   right    - the selected world: a big picture, its details, and Play / Mods / Delete
--   dialogs  - Create New World (name, seed, game mode), Delete (to confirm) and Mods (which
--              mods from the mods/ folder this world runs)
--
-- Worlds belong to the game they were made with: only the selected game's worlds are listed.
-- Each world runs its game's own mods plus the mods/ folder mods that are on for it: the
-- game's choice (the Mods screen on the title screen) unless the world chose otherwise here.
-- Playing a world whose mods differ from the loaded ones loads its mods first, behind the
-- loading screen - no restart.
--
-- Engine functions used:
--   engine.list_worlds()               -> { { name, seed, game_mode, played, has_thumbnail }, ... }
--                                         newest first ("played" = "2 hours ago")
--   engine.create_world(name, seed, options) -> folder name, or nil + error
--   engine.play_world(name)            -> true, or false + error
--   engine.delete_world(name)          -> true, or false + error
--   engine.get_game_info()             -> { selected, loaded, title, can_play }
--   engine.get_world_mods(name)        -> { game, mods = { { id, title, description, source,
--                                           required, enabled, default, choice, loaded }, ... } }
--   engine.set_world_mod(name, id, on) -> true, or false + error (on = nil: follow the game)
--   engine.take_world_error()
--   engine.back_to_title()
--   ui.world_thumbnail(name)           -> a picture to ui.draw_image, or nil (saves/<world>/thumbnail.png,
--                                         taken from the game view when you pause)
--
-- C++ calls:
--   render_world_select(W, H)
--   handle_world_select_click(mx, my, W, H)
--   handle_world_select_scroll(dy)
--   handle_world_select_key(key, action, mods)  -> true = handled
--   handle_world_select_char(codepoint, char)   -> true = handled
--   on_world_select_opened()
-- ---------------------------------------------------------------------------

print("[UI] world_select.lua loaded")

-- translations: the engine's own texts are in mods/base/lang/*.json (see lang.lua)
local function T(key, ...) return lang.t(key, ...) end

-- ===========================================================================
-- THEME (shared look with the Settings page)
-- ===========================================================================

local te = (function()   -- the caret in text boxes (lualib/textedit.lua)
    local ok, m = pcall(require, "textedit")
    if ok then return m end
    print("[UI] lualib/textedit.lua is missing: text boxes can only type at the end")
    local function view(_, t, w, sc)
        while #t > 0 and ui.text_width(t, sc) > w do t = t:sub(2) end
        return t, ui.text_width(t, sc)
    end
    return { reset = function() end, focus = function() end, view = view,
             key = function(_, t, k) if k == ui.keys.BACKSPACE then return t:sub(1, -2), true end return t, false end,
             insert = function(_, t, s, max) if max and #t >= max then return t end return t .. s end,
             draw_caret = function(_, x, y, h, r, g, b, a) if ui.get_time() % 1 < 0.5 then ui.draw_rect(x, y, 1, h, r, g, b, a) end end }
end)()

local C = {
    backdrop      = { 0.02, 0.03, 0.05, 0.62 },
    dim           = { 0.00, 0.00, 0.00, 0.55 },   -- behind a dialog
    panel         = { 0.09, 0.10, 0.13, 0.93 },
    panel_dark    = { 0.05, 0.06, 0.08, 0.94 },
    edge          = { 1.00, 1.00, 1.00, 0.10 },
    divider       = { 1.00, 1.00, 1.00, 0.07 },
    accent        = { 1.00, 0.78, 0.28, 1.00 },
    accent_hover  = { 1.00, 0.85, 0.42, 1.00 },
    accent_text   = { 0.10, 0.08, 0.04, 1.00 },
    danger        = { 0.86, 0.30, 0.27, 1.00 },
    danger_hover  = { 0.95, 0.38, 0.34, 1.00 },
    title         = { 1.00, 1.00, 1.00, 1.00 },
    text          = { 0.90, 0.91, 0.93, 1.00 },
    detail        = { 0.60, 0.62, 0.67, 1.00 },
    faint         = { 0.42, 0.44, 0.50, 1.00 },
    row_hover     = { 1.00, 1.00, 1.00, 0.04 },
    row_selected  = { 1.00, 1.00, 1.00, 0.08 },
    control       = { 0.13, 0.14, 0.18, 1.00 },
    control_edge  = { 1.00, 1.00, 1.00, 0.16 },
    control_hover = { 1.00, 1.00, 1.00, 0.42 },
    survival      = { 0.85, 0.36, 0.30, 1.00 },
    creative      = { 0.33, 0.62, 0.95, 1.00 },
    hardcore      = { 0.62, 0.12, 0.14, 1.00 },
    adventure     = { 0.36, 0.66, 0.36, 1.00 },
    spectator     = { 0.55, 0.55, 0.66, 1.00 },
    error         = { 1.00, 0.45, 0.40, 1.00 },
    knob          = { 0.96, 0.97, 0.98, 1.00 },
}
local FONT = { char_w = 10, char_h = 14, base_scale = 0.5, y_offset = 1.0 }
local KEY_TAB = 258
local DOUBLE_CLICK = 0.35

local MODE_INFO = {
    survival = { color = C.survival },
    creative = { color = C.creative },
    hardcore = { color = C.hardcore },
    adventure = { color = C.adventure },
    spectator = { color = C.spectator },
}
local function mode_label(id) return T("create." .. id) end
local function mode_text(id) return T("create." .. id .. "_text") end

-- ===========================================================================
-- STATE
-- ===========================================================================

local state = {
    dialog = nil,          -- nil, "create", "delete" or "mods"
    worlds = {},
    selected = nil,        -- the selected world's name
    scroll = 0,
    search = "",
    focus = nil,           -- "search", "name" or "seed": where typing goes
    name = "New World",
    seed = "",
    game_mode = "survival",
    world_type = "default",   -- "default" or "superflat"
    flat_layers = nil,        -- the superflat layers, top first: { { block = "grass", depth = 1 }, ... }
    flat_biome = "plains",
    message = nil,
    game = nil,
    mods = nil,            -- the Mods dialog's list
    mods_scroll = 0,
    last_click = nil, last_click_time = 0,
}

-- ===========================================================================
-- DRAWING HELPERS
-- ===========================================================================

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end
local function inside(mx, my, x, y, w, h) return mx >= x and mx < x + w and my >= y and my < y + h end
local function rect(x, y, w, h, c, a)
    if w <= 0 or h <= 0 then return end
    ui.draw_rect(x, y, w, h, c[1], c[2], c[3], (c[4] or 1) * (a or 1))
end
local function box(x, y, w, h, r, c, a)
    rect(x + r, y, w - 2 * r, h, c, a)
    rect(x, y + r, r, h - 2 * r, c, a)
    rect(x + w - r, y + r, r, h - 2 * r, c, a)
end
local function outline(x, y, w, h, r, c, t)
    t = t or 1
    rect(x + r, y, w - 2 * r, t, c)
    rect(x + r, y + h - t, w - 2 * r, t, c)
    rect(x, y + r, t, h - 2 * r, c)
    rect(x + w - t, y + r, t, h - 2 * r, c)
end
local function text_width(str, scale)
    if ui.text_width then return ui.text_width(str, scale) end
    return #str * FONT.char_w * scale
end
local function text_height(scale)
    if ui.text_height then return ui.text_height(scale) end
    return FONT.char_h * scale
end
local function text(str, x, y, scale, c, shadow, S)
    y = y + text_height(scale) * FONT.y_offset
    if shadow then ui.draw_text(str, x + S, y + S, scale, 0, 0, 0, (c[4] or 1) * 0.45) end
    ui.draw_text(str, x, y, scale, c[1], c[2], c[3], c[4] or 1)
end
local function text_mid(str, x, y, h, scale, c, shadow, S)
    text(str, x, y + (h - text_height(scale)) / 2, scale, c, shadow, S)
end
local function text_center(str, cx, y, h, scale, c, shadow, S)
    text_mid(str, cx - text_width(str, scale) / 2, y, h, scale, c, shadow, S)
end
local function fit(str, w, scale)
    if text_width(str, scale) <= w then return str end
    while #str > 1 and text_width(str .. "...", scale) > w do str = str:sub(1, -2) end
    return str .. "..."
end
local function gui_scale(W, H)
    return clamp(math.floor(math.min(W / 480, H / 360) * 2) / 2, 1, 4)
end

-- Buttons: "primary" (gold), "secondary" (outlined), "danger" (red)
local function button(b, mx, my, S, fs)
    local enabled = b.enabled ~= false
    local hov = enabled and inside(mx, my, b.x, b.y, b.w, b.h)
    if hov and narrator and narrator.hover then narrator.hover("btn:" .. tostring(b.label), tostring(b.label) .. ", " .. narrator.word("button")) end
    local kind = b.kind or "secondary"
    local tc = C.text
    if kind == "primary" then
        box(b.x, b.y, b.w, b.h, 2 * S, hov and C.accent_hover or C.accent, enabled and 1 or 0.35)
        rect(b.x + 2 * S, b.y + b.h - S, b.w - 4 * S, S, { 0, 0, 0, 0.25 })
        tc = C.accent_text
    elseif kind == "danger" then
        box(b.x, b.y, b.w, b.h, 2 * S, hov and C.danger_hover or C.danger, enabled and 1 or 0.35)
        tc = C.title
    else
        box(b.x, b.y, b.w, b.h, S, { 1, 1, 1, hov and 0.14 or 0.06 })
        outline(b.x, b.y, b.w, b.h, S, hov and C.control_hover or C.control_edge)
        tc = b.text_color or C.text
    end
    if not enabled then tc = { tc[1], tc[2], tc[3], 0.4 } end
    local f = b.fs or fs
    text_center(b.label, b.x + b.w / 2, b.y, b.h, f, tc, false, S)
end

local function field(f, value, focused, placeholder, id, S, fs)
    box(f.x, f.y, f.w, f.h, S, C.control)
    outline(f.x, f.y, f.w, f.h, S, focused and C.accent or C.control_edge)
    local tx, tw = f.x + 5 * S, f.w - 10 * S
    if focused then
        local shown, caret_x = te.view(id, value, tw, fs)
        text_mid(shown, tx, f.y, f.h, fs, C.title, false, S)
        local th = text_height(fs)
        te.draw_caret(id, tx + caret_x, f.y + (f.h - th) / 2 - S, th + 2 * S, C.accent[1], C.accent[2], C.accent[3], 1)
    elseif value == "" then
        text_mid(placeholder or "", tx, f.y, f.h, fs, C.faint, false, S)
    else
        text_mid(fit(value, tw, fs), tx, f.y, f.h, fs, C.text, false, S)
    end
end

-- A world's picture, or (none yet) a little landscape in the world's own colours
local function hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
    return h
end
local function thumbnail(world, x, y, w, h, S)
    local path = world and world.has_thumbnail and ui.world_thumbnail and ui.world_thumbnail(world.name)
    if path and ui.draw_image then
        ui.draw_image(path, x, y, w, h)
    else
        local k = hash(world and world.name or "?")
        local hue = (k % 360) / 360
        local function ch(o) return 0.45 + 0.25 * math.cos(6.2832 * (hue + o)) end
        rect(x, y, w, h * 0.62, { ch(0) * 0.6, ch(0.33) * 0.75, 0.55 + ch(0.67) * 0.4, 1 })        -- sky
        local sun = math.max(2, math.floor(h * 0.16))
        rect(x + w * 0.72, y + h * 0.14, sun, sun, { 1.0, 0.93, 0.65, 1 })                         -- sun
        local cols = 8
        for i = 0, cols - 1 do                                                                    -- hills
            local hh = h * (0.22 + 0.2 * (((k // (i * 7 + 1)) + i * 13) % 5) / 4)
            local cx = x + i * w / cols
            rect(cx, y + h - hh, w / cols + 1, hh, { 0.30, 0.55, 0.26, 1 })
            rect(cx, y + h - hh, w / cols + 1, math.max(1, S), { 0.42, 0.68, 0.34, 1 })
        end
        rect(x, y + h * 0.86, w, h * 0.14, { 0.40, 0.29, 0.20, 1 })                                -- dirt
    end
    outline(x, y, w, h, 0, { 1, 1, 1, 0.12 })
end

-- ===========================================================================
-- DATA
-- ===========================================================================

-- Superflat worlds: the layers (from the top down) and biome are chosen on the Customize screen below
local function block_exists(name)
    -- The game's blocks are only known once its Lua has loaded. A game that declares `superflat = true` in game.conf
    -- is trusted before that: the flat world is built after the game loads, and a missing block falls back then.
    local g = state and state.game
    -- (its blocks may not be registered yet even when it can be played: then not even "stone" is known)
    if g and g.superflat and (not g.can_play or not engine.get_block_id or (engine.get_block_id("stone") or 0) == 0) then return true end
    if not engine.get_block_id then return false end
    local id = engine.get_block_id(name)
    return type(id) == "number" and id > 0
end

-- ===========================================================================
-- SUPERFLAT CUSTOMIZATION (the layers, the biome and the presets of a flat world)
-- ===========================================================================

local FLAT_BIOMES = { "plains", "forest", "birch_forest", "taiga", "snowy_plains", "desert", "savanna",
                      "jungle", "swamp", "ocean", "the_void" }
local BIOME_NAMES = { plains = "Plains", forest = "Forest", birch_forest = "Birch Forest", taiga = "Taiga",
                      snowy_plains = "Snowy Plains", desert = "Desert", savanna = "Savanna", jungle = "Jungle",
                      swamp = "Swamp", ocean = "Ocean", the_void = "The Void" }
local MAX_FLAT_LAYERS, MAX_FLAT_HEIGHT = 16, 256

-- Presets, bottom layer first (the way a preset code is written). A block this game doesn't
-- have is replaced by its fallback; a preset with a block still missing is greyed out.
local FALLBACK = { sandstone = "sand", cobblestone = "stone", snow = "snow_block" }
local FLAT_PRESETS2 = {
    { id = "classic",    name = "Classic Flat",       biome = "plains",
      layers = { { "bedrock", 1 }, { "dirt", 2 }, { "grass", 1 } } },
    { id = "tunnelers",  name = "Tunnelers' Dream",   biome = "plains",
      layers = { { "bedrock", 1 }, { "stone", 230 }, { "dirt", 5 }, { "grass", 1 } } },
    { id = "water",      name = "Water World",        biome = "ocean",
      layers = { { "bedrock", 1 }, { "stone", 52 }, { "sandstone", 8 }, { "sand", 8 }, { "water", 90 } } },
    { id = "overworld",  name = "Overworld Survival", biome = "plains",
      layers = { { "bedrock", 1 }, { "stone", 59 }, { "dirt", 3 }, { "grass", 1 } } },
    { id = "snowy",      name = "Snowy Kingdom",      biome = "snowy_plains",
      layers = { { "bedrock", 1 }, { "stone", 59 }, { "dirt", 3 }, { "grass", 1 }, { "snow", 1 } } },
    { id = "pit",        name = "Bottomless Pit",     biome = "plains",
      layers = { { "cobblestone", 2 }, { "dirt", 2 }, { "grass", 1 } } },
    { id = "desert",     name = "Desert",             biome = "desert",
      layers = { { "bedrock", 1 }, { "stone", 3 }, { "sandstone", 52 }, { "sand", 8 } } },
    { id = "redstone",   name = "Redstone Ready",     biome = "desert",
      layers = { { "bedrock", 1 }, { "stone", 3 }, { "sandstone", 116 } } },
    { id = "void",       name = "The Void",           biome = "the_void",
      layers = { { "air", 1 } } },
}

local function flat_block_ok(name)
    return name == "air" or block_exists(name)
end
local function flat_block_pick(name)
    if flat_block_ok(name) then return name end
    local f = FALLBACK[name]
    if f and flat_block_ok(f) then return f end
    return nil
end
-- a preset as top-first layers { { block, depth } }, or nil when this game lacks a block
local function preset_layers(p)
    local out = {}
    for i = #p.layers, 1, -1 do
        local b = flat_block_pick(p.layers[i][1])
        if not b then return nil end
        out[#out + 1] = { block = b, depth = p.layers[i][2] }
    end
    return out
end

local function T2(key, default, ...)
    if lang.has and lang.has(key) then return lang.t(key, ...) end
    if select("#", ...) == 0 then return default end
    local ok, out = pcall(string.format, default, ...)
    return ok and out or default
end
local function block_label(name)
    if name == "air" then return T2("flatc.air", "Air") end
    local d = engine.get_block_description and engine.get_block_description(name)
    if d and d ~= "" then return d end
    return name
end
local function biome_label(id) return T2("flatc.b_" .. id, BIOME_NAMES[id] or id) end

local function flat_total(layers)
    local t = 0
    for _, l in ipairs(layers) do t = t + l.depth end
    return t
end
local function flat_copy(layers)
    local out = {}
    for i, l in ipairs(layers) do out[i] = { block = l.block, depth = l.depth } end
    return out
end
local function flat_text(layers)   -- the mapgen's world option: top first, "block:depth,..."
    local parts = {}
    for _, l in ipairs(layers) do parts[#parts + 1] = l.block .. ":" .. l.depth end
    return table.concat(parts, ",")
end

-- Preset codes, written bottom to top: "bedrock,2*dirt,grass;plains"
local MC_NAMES = { grass_block = "grass", deepslate = "stone", cobbled_deepslate = "stone", snow = "snow",
               oak_planks = "planks", water = "water", lava = "lava" }
local function code_of(layers, biome)
    local parts = {}
    for i = #layers, 1, -1 do
        local l = layers[i]
        parts[#parts + 1] = (l.depth > 1 and (l.depth .. "*") or "") .. l.block
    end
    return table.concat(parts, ",") .. ";" .. biome
end
local function parse_code(code)
    local layer_part, biome_part = code:match("^([^;]*);?([^;]*)")
    if not layer_part or layer_part == "" then return nil end
    local layers = {}
    for raw in layer_part:gmatch("[^,]+") do
        local entry = raw:gsub("%s", "")     -- (a loop variable can't be assigned to)
        local n, name = entry:match("^(%d+)%*(.+)$")
        if not n then n, name = 1, entry end
        name = name:gsub("^minecraft:", "")
        name = MC_NAMES[name] or name
        n = tonumber(n)
        if not n or n < 1 or not name:match("^[%w_:%-%.]+$") then return nil end
        if not flat_block_ok(name) then
            local f = FALLBACK[name]
            if f and flat_block_ok(f) then name = f else return nil, name end
        end
        table.insert(layers, 1, { block = name, depth = n })   -- (the code is bottom first)
    end
    if #layers == 0 or #layers > MAX_FLAT_LAYERS or flat_total(layers) > MAX_FLAT_HEIGHT then return nil end
    biome_part = (biome_part or ""):gsub("^minecraft:", "")
    local biome = "plains"
    for _, b in ipairs(FLAT_BIOMES) do if b == biome_part then biome = b end end
    return layers, biome
end

local function flat_default()
    local p = FLAT_PRESETS2[1]
    return preset_layers(p) or { { block = "grass", depth = 1 }, { block = "dirt", depth = 2 }, { block = "bedrock", depth = 1 } }, p.biome
end

-- Every block the game has, by its name as the player sees it ("Air" first)
local all_blocks_cache
local function all_blocks()
    if all_blocks_cache then return all_blocks_cache end
    local out = {}
    for _, name in ipairs(engine.list_blocks and engine.list_blocks() or {}) do
        if block_exists(name) then out[#out + 1] = { name = name, label = block_label(name) } end
    end
    table.sort(out, function(a, b) return a.label:lower() < b.label:lower() end)
    table.insert(out, 1, { name = "air", label = block_label("air") })
    all_blocks_cache = out
    return out
end

local function has_game_modes()
    if type(survival) == "table" and survival.set_mode ~= nil then return true end
    -- the game's Lua is not loaded yet in the menus: its game.conf says which modes it has (modes = survival, creative)
    local m = state and state.game and state.game.modes
    if type(m) ~= "table" then return false end
    local have = {}
    for _, id in ipairs(m) do have[id] = true end
    return have.survival and have.creative or false
end

-- the modes Create World offers: the game's own list (game.conf modes = ...), else survival and creative
local function create_modes()
    local out = {}
    for _, id in ipairs((state.game and type(state.game.modes) == "table" and state.game.modes) or {}) do
        if MODE_INFO[id] then out[#out + 1] = id end
    end
    if #out < 2 then out = { "survival", "creative" } end
    return out
end

local function shown_worlds()
    local q = state.search:lower()
    if q == "" then return state.worlds end
    local out = {}
    for _, w in ipairs(state.worlds) do
        if w.name:lower():find(q, 1, true) then out[#out + 1] = w end
    end
    return out
end

local function selected_world()
    for _, w in ipairs(state.worlds) do if w.name == state.selected then return w end end
    return nil
end

local function refresh_worlds()
    state.game = (engine.get_game_info and engine.get_game_info()) or nil
    state.worlds = (engine.list_worlds and engine.list_worlds()) or {}
    if not selected_world() then state.selected = state.worlds[1] and state.worlds[1].name or nil end
end

-- How many mods from the mods/ folder a world runs (shown in its details)
local function extra_mods(w)
    if not (w and engine.get_world_mods) then return nil end
    local info = engine.get_world_mods(w.name)
    if not info then return nil end
    local n = 0
    for _, m in ipairs(info.mods or {}) do
        if m.source == "Global" and m.enabled and not m.required then n = n + 1 end
    end
    return n
end

-- ===========================================================================
-- ACTIONS
-- ===========================================================================

local function play_selected()
    local w = selected_world()
    if not w then return end
    local ok, err = engine.play_world(w.name)
    if ok == false then state.message = err end
end

local function open_create()
    state.dialog = "create"
    state.name = T("create.default_name")
    state.seed = ""
    state.focus = "name"
    te.reset("world:name")
    te.reset("world:seed")
    state.message = nil
    state.game_mode = (has_game_modes() and ((survival and survival.settings and survival.settings.default_mode) or (state.game and state.game.default_mode ~= "" and state.game.default_mode))) or "survival"
    state.world_type = "default"
    state.rules = {}
    state.world_opts = {}
    state.world_picks = {}
    state.flat_layers, state.flat_biome = flat_default()
end

local drop_pending   -- (defined below, with the Mods helpers)

-- on/off switches the game declares (game.conf: world_options = id:Label, ...); a switched-on one is saved with the
-- new world as engine.get_storage("world:<id>") == "true"
local function game_world_options()
    local o = state.game and state.game.world_options
    return type(o) == "table" and o or {}
end

-- Choices with more than two settings, added by a game's menu file (or any mod's):
--   world_select.choices = { { id = "difficulty", label = "Difficulty", default = "normal",
--                              choices = { { id = "easy", label = "Easy", text = "..." }, ... } } }
-- The one picked is saved with the new world as engine.get_storage("world:<id>").
local function tr(s) if type(s) == "string" and lang and lang.gettext then return lang.gettext(s) end return s end
local function world_choices() return (world_select and world_select.choices) or {} end
local function choice_at(c)
    local id = state.world_picks and state.world_picks[c.id] or c.default
    for i, o in ipairs(c.choices) do if o.id == id then return i, o end end
    return 1, c.choices[1]
end
local function next_choice(c)
    local i = choice_at(c)
    state.world_picks = state.world_picks or {}
    state.world_picks[c.id] = c.choices[i % #c.choices + 1].id
end

local function create_and_play()
    local options = has_game_modes() and { game_mode = state.game_mode } or nil
    if state.world_type == "superflat" then
        local layers = state.flat_layers or {}
        if #layers == 0 then state.message = T2("flatc.empty", "Add at least one layer"); return end
        for _, l in ipairs(layers) do
            if not flat_block_ok(l.block) then state.message = T("create.type_no_blocks"); return end
        end
        -- (saved with the world: its terrain is then flat every time it's opened, whatever mods are added)
        options = options or {}
        options.mapgen_style = "superflat"
        options.mapgen_layers = flat_text(layers)
        options.mapgen_flat_biome = state.flat_biome or "plains"
    end
    for _, o in ipairs(game_world_options()) do
        if state.world_opts and state.world_opts[o.id] then
            options = options or {}
            options[o.id] = "true"
        end
    end
    for _, c in ipairs(world_choices()) do
        local _, o = choice_at(c)
        options = options or {}
        options[c.id] = o.id
    end
    -- game rules picked in the dialog ("rule=value;..."), followed by the world from its first moment
    local rules = {}
    for name, value in pairs(state.rules or {}) do rules[#rules + 1] = name .. "=" .. value end
    if #rules > 0 then
        table.sort(rules)
        options = options or {}
        options.gamerules = table.concat(rules, ";")
    end
    -- mods chosen in the dialog: carried over to the real world (the one made for choosing is deleted first, so its name is free)
    local choices = {}
    if state.pending and engine.get_world_mods then
        for _, m in ipairs((engine.get_world_mods(state.pending) or {}).mods or {}) do
            if m.choice ~= nil then choices[#choices + 1] = { id = m.id, on = m.choice } end
        end
        drop_pending()
    end
    local folder, err = engine.create_world(state.name, state.seed, options)
    if not folder then state.message = err; return end
    for _, c in ipairs(choices) do engine.set_world_mod(folder, c.id, c.on) end
    state.dialog = nil
    state.focus = nil
    refresh_worlds()
    state.selected = folder
    local ok, perr = engine.play_world(folder)
    if ok == false then state.message = perr end
end

local function confirm_delete()
    local w = selected_world()
    state.dialog = nil
    if not w then return end
    local ok, err = engine.delete_world(w.name)
    state.message = (ok == false) and err or nil
    state.selected = nil
    refresh_worlds()
end

-- The world the Mods dialog edits: the selected one - or, from the Create World dialog, a world made just for choosing its
-- mods before it is played (state.pending: its folder; it is replaced by the real one when you press Create)
local function mods_world_name()
    if state.mods_pending and state.pending then return state.pending end
    local w = selected_world()
    return w and w.name
end

local function refresh_mods()
    local n = mods_world_name()
    state.mods = (n and engine.get_world_mods and engine.get_world_mods(n)) or { mods = {} }
end

local function close_mods()
    state.dialog = state.mods_pending and "create" or nil
    state.mods_pending = nil
    state.message = nil
end

-- Create World > Mods: the folder is made now so the choices have somewhere to be kept
local function create_options()
    local options = has_game_modes() and { game_mode = state.game_mode } or nil
    return options
end
local function open_create_mods()
    if not engine.get_world_mods then return end
    if not state.pending then
        local folder, err = engine.create_world(state.name ~= "" and state.name or T("create.default_name"), state.seed, create_options())
        if not folder then state.message = err; return end
        state.pending = folder
    end
    state.mods_pending = true
    state.dialog = "mods"
    state.mods_scroll = 0
    state.message = nil
    refresh_mods()
end
local function pending_changes()
    local n = 0
    if state.pending and engine.get_world_mods then
        local info = engine.get_world_mods(state.pending)
        for _, m in ipairs((info and info.mods) or {}) do if m.choice ~= nil then n = n + 1 end end
    end
    return n
end
-- Leaves Create World without creating: the world made for the mod choices goes again
drop_pending = function()
    if state.pending and engine.delete_world then engine.delete_world(state.pending) end
    state.pending = nil
    refresh_worlds()
end

local function open_mods()
    if not selected_world() or not engine.get_world_mods then return end
    state.dialog = "mods"
    state.mods_scroll = 0
    state.message = nil
    refresh_mods()
end

-- On for this world, or off: the same as the game's choice clears the world's own
local function toggle_world_mod(m)
    local wn = mods_world_name()
    if not wn or m.required or m.source ~= "Global" then return end
    local want = not m.enabled
    local choice = nil                     -- nil: follow the game's choice
    if want ~= m.default then choice = want end
    local ok, err = engine.set_world_mod(wn, m.id, choice)
    if ok == false then state.message = err end
    refresh_mods()
end

local function reset_world_mods()
    local wn = mods_world_name()
    if not wn or not state.mods then return end
    for _, m in ipairs(state.mods.mods or {}) do
        if m.choice ~= nil then engine.set_world_mod(wn, m.id, nil) end
    end
    refresh_mods()
end

-- ===========================================================================
-- LAYOUT
-- ===========================================================================

local function layout(W, H)
    local S = gui_scale(W, H)
    local fs = FONT.base_scale * S
    local L = { S = S, fs = fs }
    local m = 10 * S
    L.cardW = math.floor(math.min(600 * S, W - 2 * m))
    L.cardH = math.floor(math.min(340 * S, H - 2 * m))
    L.cardX = math.floor((W - L.cardW) / 2)
    L.cardY = math.floor((H - L.cardH) / 2)
    L.pad = 14 * S

    -- Header: title, then search and New World on the right
    L.headerH = 44 * S
    L.newBtn = { x = L.cardX + L.cardW - L.pad - 84 * S, y = L.cardY + 13 * S, w = 84 * S, h = 18 * S,
                 label = T("world.new"), kind = "primary", action = open_create }
    L.searchF = { x = L.newBtn.x - 8 * S - 130 * S, y = L.newBtn.y, w = 130 * S, h = 18 * S }

    -- Body: the list on the left, the details on the right
    L.bodyY = L.cardY + L.headerH
    L.footerH = 26 * S
    L.bodyH = L.cardH - L.headerH - L.footerH
    L.detailW = math.floor(clamp(L.cardW * 0.36, 150 * S, 220 * S))
    L.listX = L.cardX + 6 * S
    L.listW = L.cardW - L.detailW - 12 * S
    L.listY = L.bodyY + 6 * S
    L.listH = L.bodyH - 12 * S
    L.rowH = 42 * S
    L.visible = math.max(1, math.floor(L.listH / L.rowH))
    L.detailX = L.cardX + L.cardW - L.detailW

    -- Details: picture, name, info, buttons
    local dp = 12 * S
    L.thumbX = L.detailX + dp
    L.thumbW = L.detailW - 2 * dp
    L.thumbH = math.floor(L.thumbW * 9 / 16)
    L.thumbY = L.bodyY + dp
    local by = L.bodyY + L.bodyH - dp - 20 * S
    L.playBtn = { x = L.thumbX, y = by - 26 * S, w = L.thumbW, h = 22 * S, label = T("world.play"), kind = "primary",
                  action = play_selected }
    local half = math.floor((L.thumbW - 6 * S) / 2)
    L.modsBtn = { x = L.thumbX, y = by, w = half, h = 18 * S, label = T("world.mods"), action = open_mods }
    if not product_has("mods") then L.modsBtn.x = -10000 end      -- (a single-game build without mods: not shown)
    L.delBtn = { x = L.thumbX + half + 6 * S, y = by, w = L.thumbW - half - 6 * S, h = 18 * S, label = T("world.delete"),
                 text_color = C.error, action = function() state.dialog = "delete"; state.message = nil end }

    -- Footer
    L.footerY = L.cardY + L.cardH - L.footerH
    L.backBtn = { x = L.cardX + L.pad, y = L.footerY + 5 * S, w = 70 * S, h = 16 * S, label = "< Back",
                  fs = fs * 0.85, action = function() engine.back_to_title() end }
    return L
end

-- Dialogs: a smaller card in the middle
local function dialog_layout(L, W, H, w, h)
    local D = { w = math.floor(math.min(w * L.S, W - 20 * L.S)), h = math.floor(math.min(h * L.S, H - 20 * L.S)) }
    D.x = math.floor((W - D.w) / 2)
    D.y = math.floor((H - D.h) / 2)
    return D
end

-- The screen's own state (nil while closed)
local fc

local function open_flatc()
    fc = { screen = "main", layers = flat_copy(state.flat_layers), biome = state.flat_biome, sel = 1,
           scroll = 0, message = nil, focus = nil }
end
local function close_flatc(apply)
    if apply and fc then
        state.flat_layers, state.flat_biome = flat_copy(fc.layers), fc.biome
    end
    fc = nil
end

local function fc_visible_blocks()
    local q = (fc.search or ""):lower()
    local out = {}
    for _, b in ipairs(all_blocks()) do
        if q == "" or b.label:lower():find(q, 1, true) or b.name:lower():find(q, 1, true) then out[#out + 1] = b end
    end
    return out
end

local function fc_layout(L, W, H)
    local S = L.S
    local D = dialog_layout(L, W, H, 420, 310)
    local x, w = D.x + 14 * S, D.w - 28 * S
    D.x0, D.w0 = x, w
    D.listX, D.listY = x, D.y + 44 * S
    D.listW = math.floor(w * 0.60)
    D.rowH = 22 * S
    D.btn1Y = D.y + D.h - 62 * S
    D.btn2Y = D.y + D.h - 32 * S
    D.listH = D.btn1Y - 8 * S - D.listY
    D.visible = math.max(1, math.floor(D.listH / D.rowH))
    D.sideX = D.listX + D.listW + 12 * S
    D.sideW = x + w - D.sideX
    if fc and fc.screen == "main" then
        local gap = 6 * S
        local bw = math.floor((w - 3 * gap) / 4)
        local has = #fc.layers > 0 and fc.layers[fc.sel] ~= nil
        D.presets = { x = x, y = D.btn1Y, w = bw, h = 20 * S, label = T2("flatc.presets", "Presets"),
                      action = function() fc.screen = "presets"; fc.scroll = 0; fc.psel = 1; fc.focus = nil; fc.message = nil
                          fc.code = code_of(fc.layers, fc.biome) end }
        D.add = { x = x + (bw + gap), y = D.btn1Y, w = bw, h = 20 * S, label = T2("flatc.add", "Add Layer"),
                  enabled = #fc.layers < MAX_FLAT_LAYERS, action = function()
                      fc.screen = "block"; fc.mode = "add"; fc.search = ""; fc.bscroll = 0; fc.focus = nil; fc.message = nil
                      fc.pick = "dirt"; if not flat_block_ok(fc.pick) then fc.pick = all_blocks()[2] and all_blocks()[2].name or "air" end
                      fc.count = 1; fc.count_text = "1"
                      for i, b in ipairs(all_blocks()) do if b.name == fc.pick then fc.bscroll = math.max(0, i - 3) end end end }
        D.edit = { x = x + 2 * (bw + gap), y = D.btn1Y, w = bw, h = 20 * S, label = T2("flatc.edit", "Edit Layer"),
                   enabled = has, action = function()
                       local l = fc.layers[fc.sel]
                       fc.screen = "block"; fc.mode = "edit"; fc.search = ""; fc.bscroll = 0; fc.focus = nil; fc.message = nil
                       fc.pick = l.block; fc.count = l.depth; fc.count_text = tostring(l.depth)
                       for i, b in ipairs(all_blocks()) do if b.name == l.block then fc.bscroll = math.max(0, i - 3) end end end }
        D.remove = { x = x + 3 * (bw + gap), y = D.btn1Y, w = bw, h = 20 * S, label = T2("flatc.remove", "Remove Layer"),
                     enabled = has, action = function()
                         table.remove(fc.layers, fc.sel)
                         fc.sel = math.max(1, math.min(fc.sel, #fc.layers)); fc.message = nil end }
        local bw2 = math.floor((w - 2 * gap) / 3)
        D.reset = { x = x, y = D.btn2Y, w = bw2, h = 20 * S, label = T2("flatc.reset", "Reset"),
                    action = function() fc.layers, fc.biome = flat_default(); fc.sel = 1; fc.scroll = 0; fc.message = nil end }
        D.cancel = { x = x + bw2 + gap, y = D.btn2Y, w = bw2, h = 20 * S, label = T("gui.cancel"), action = function() close_flatc(false) end }
        D.ok = { x = x + 2 * (bw2 + gap), y = D.btn2Y, w = w - 2 * (bw2 + gap), h = 20 * S, label = T("gui.done"), kind = "primary",
                 enabled = #fc.layers > 0, action = function() close_flatc(true) end }
        -- biome: arrows either side of its name
        D.biomeL = { x = D.sideX, y = D.listY + 14 * S, w = 18 * S, h = 20 * S, label = "<",
                     action = function() fc.biome = (function() for i, b in ipairs(FLAT_BIOMES) do if b == fc.biome then return FLAT_BIOMES[(i - 2) % #FLAT_BIOMES + 1] end end return "plains" end)() end }
        D.biomeR = { x = D.sideX + D.sideW - 18 * S, y = D.biomeL.y, w = 18 * S, h = 20 * S, label = ">",
                     action = function() fc.biome = (function() for i, b in ipairs(FLAT_BIOMES) do if b == fc.biome then return FLAT_BIOMES[i % #FLAT_BIOMES + 1] end end return "plains" end)() end }
    elseif fc and fc.screen == "presets" then
        local gap = 6 * S
        D.codeLabelY = D.btn1Y - 4 * S
        D.codeF = { x = x, y = D.btn1Y + 8 * S, w = w, h = 18 * S }
        D.listH = D.btn1Y - 8 * S - D.listY
        D.listW = w
        D.visible = math.max(1, math.floor(D.listH / D.rowH))
        local bw2 = math.floor((w - gap) / 2)
        D.cancel = { x = x, y = D.btn2Y, w = bw2, h = 20 * S, label = T("gui.cancel"),
                     action = function() fc.screen = "main"; fc.focus = nil; fc.message = nil end }
        D.ok = { x = x + bw2 + gap, y = D.btn2Y, w = w - bw2 - gap, h = 20 * S, label = T2("flatc.use_preset", "Use Preset"), kind = "primary",
                 action = function()
                     local layers, biome = parse_code(fc.code or "")
                     if not layers then fc.message = T2("flatc.bad_code", "That preset code can't be read here"); return end
                     fc.layers, fc.biome, fc.sel, fc.scroll = layers, biome, 1, 0
                     fc.screen = "main"; fc.focus = nil; fc.message = nil end }
    elseif fc and fc.screen == "block" then
        local gap = 6 * S
        D.searchF = { x = D.listX, y = D.y + 40 * S, w = D.listW, h = 18 * S }
        D.listY = D.searchF.y + 24 * S
        D.listH = D.btn1Y + 14 * S - D.listY
        D.visible = math.max(1, math.floor(D.listH / D.rowH))
        D.countLabelY = D.y + 40 * S
        D.minus = { x = D.sideX, y = D.countLabelY + 14 * S, w = 18 * S, h = 18 * S, label = "-",
                    action = function() fc.count = math.max(1, (fc.count or 1) - 1); fc.count_text = tostring(fc.count) end }
        D.countF = { x = D.sideX + 22 * S, y = D.minus.y, w = D.sideW - 44 * S, h = 18 * S }
        D.plus = { x = D.sideX + D.sideW - 18 * S, y = D.minus.y, w = 18 * S, h = 18 * S, label = "+",
                   action = function() fc.count = (fc.count or 1) + 1; fc.count_text = tostring(fc.count) end }
        local bw2 = math.floor((w - gap) / 2)
        D.cancel = { x = x, y = D.btn2Y, w = bw2, h = 20 * S, label = T("gui.cancel"),
                     action = function() fc.screen = "main"; fc.focus = nil; fc.message = nil end }
        D.ok = { x = x + bw2 + gap, y = D.btn2Y, w = w - bw2 - gap, h = 20 * S, label = T("gui.done"), kind = "primary",
                 action = function()
                     local n = math.floor(tonumber(fc.count_text) or fc.count or 1)
                     local others = flat_total(fc.layers) - ((fc.mode == "edit" and fc.layers[fc.sel]) and fc.layers[fc.sel].depth or 0)
                     if n < 1 then n = 1 end
                     if others + n > MAX_FLAT_HEIGHT then
                         fc.message = T2("flatc.too_tall", "A flat world can be at most 256 blocks tall"); return
                     end
                     if fc.mode == "edit" and fc.layers[fc.sel] then
                         fc.layers[fc.sel] = { block = fc.pick, depth = n }
                     else
                         local at = math.max(1, math.min(fc.sel, #fc.layers + 1))
                         if #fc.layers == 0 then at = 1 end
                         table.insert(fc.layers, at, { block = fc.pick, depth = n })
                         fc.sel = at
                     end
                     fc.screen = "main"; fc.focus = nil; fc.message = nil end }
    end
    return D
end

local function create_layout(L, W, H)
    local S = L.S
    local D = dialog_layout(L, W, H, 280, (has_game_modes() and 214 or 168) + 52 + 26 + (#game_world_options() > 0 and 24 or 0) + #world_choices() * 24)
    local x, w = D.x + 16 * S, D.w - 32 * S
    D.nameLabelY = D.y + 40 * S
    D.nameF = { x = x, y = D.nameLabelY + 12 * S, w = w, h = 18 * S }
    D.seedLabelY = D.nameF.y + 26 * S
    D.seedF = { x = x, y = D.seedLabelY + 12 * S, w = w, h = 18 * S }
    local below = D.seedF.y + 26 * S
    if has_game_modes() then
        D.modeLabelY = below
        D.modes = { x = x, y = D.modeLabelY + 12 * S, w = w, h = 20 * S }
        D.modeTextY = D.modes.y + 24 * S
        below = D.modeTextY + 18 * S
    end
    D.typeLabelY = below
    D.types = { x = x, y = D.typeLabelY + 12 * S, w = w, h = 20 * S }
    D.typeTextY = D.types.y + 24 * S
    if state.world_type == "superflat" then
        local n = #(state.flat_layers or {})
        D.custom = { x = x, y = D.typeTextY, w = w, h = 18 * S,
                     label = T2("flatc.customize", "Customize") .. "  (" .. T2("flatc.count", "%s layers", n) .. ", " .. biome_label(state.flat_biome or "plains") .. ")",
                     action = open_flatc }
    end
    D.options = {}
    local list = game_world_options()
    if #list > 0 then
        local ow = math.floor((w - 8 * S * (#list - 1)) / #list)
        for i, o in ipairs(list) do
            local on = state.world_opts and state.world_opts[o.id]
            D.options[i] = { x = x + (i - 1) * (ow + 8 * S), y = D.typeTextY + 22 * S, w = ow, h = 18 * S,
                label = T2("create.opt_" .. o.id, o.label) .. ": " .. (on and T2("create.on", "ON") or T2("create.off", "OFF")),
                action = function()
                    state.world_opts = state.world_opts or {}
                    state.world_opts[o.id] = not state.world_opts[o.id] or nil
                end }
        end
    end
    local row = D.typeTextY + 22 * S + (#list > 0 and 24 * S or 0)
    for _, c in ipairs(world_choices()) do
        local _, o = choice_at(c)
        D.options[#D.options + 1] = { x = x, y = row, w = w, h = 18 * S, label = T2("create.opt_" .. c.id, c.label) .. ": " .. tr(o.label),
                                      action = function() next_choice(c) end }
        row = row + 24 * S
    end
    local bw = math.floor((w - 8 * S) / 2)
    D.cancel = { x = x, y = D.y + D.h - 32 * S, w = bw, h = 20 * S, label = T("gui.cancel"),
                 action = function() drop_pending(); state.dialog = nil; state.focus = nil; state.message = nil end }
    if engine.get_world_mods and product_has("mods") then
        local n = pending_changes()
        D.modsBtn = { x = x, y = D.cancel.y - 26 * S, w = w, h = 18 * S,
                      label = T2("create.mods", "Mods...") .. (n > 0 and ("  (" .. n .. ")") or ""), action = open_create_mods }
    end
    D.ok = { x = x + bw + 8 * S, y = D.cancel.y, w = w - bw - 8 * S, h = 20 * S, label = T("create.button"), kind = "primary",
             action = create_and_play }
    return D
end

local function delete_layout(L, W, H)
    local S = L.S
    local D = dialog_layout(L, W, H, 260, 120)
    local x, w = D.x + 16 * S, D.w - 32 * S
    local bw = math.floor((w - 8 * S) / 2)
    D.cancel = { x = x, y = D.y + D.h - 32 * S, w = bw, h = 20 * S, label = T("gui.cancel"),
                 action = function() state.dialog = nil end }
    D.ok = { x = x + bw + 8 * S, y = D.cancel.y, w = w - bw - 8 * S, h = 20 * S, label = T("delete.confirm"), kind = "danger",
             action = confirm_delete }
    return D
end

local function mods_layout(L, W, H)
    local S = L.S
    local D = dialog_layout(L, W, H, 380, 290)
    D.listX = D.x + 10 * S
    D.listW = D.w - 20 * S
    D.listY = D.y + 46 * S
    D.listH = D.h - 46 * S - 40 * S
    D.rowH = 30 * S
    D.visible = math.max(1, math.floor(D.listH / D.rowH))
    local any_choice = false
    for _, m in ipairs((state.mods and state.mods.mods) or {}) do if m.choice ~= nil then any_choice = true end end
    local x, w = D.x + 16 * S, D.w - 32 * S
    local bw = math.floor((w - 8 * S) / 2)
    D.reset = { x = x, y = D.y + D.h - 30 * S, w = bw, h = 20 * S, label = T("worldmods.use_game"),
                enabled = any_choice, action = reset_world_mods }
    D.ok = { x = x + bw + 8 * S, y = D.reset.y, w = w - bw - 8 * S, h = 20 * S, label = T("gui.done"), kind = "primary",
             action = close_mods }
    return D
end

-- ===========================================================================
-- DRAWING
-- ===========================================================================

local function draw_mode_pill(mode, x, y, S, fs)
    local info = MODE_INFO[mode]
    if not info then return x end
    local f = fs * 0.62
    local w = text_width(mode_label(mode), f) + 8 * S
    local h = 10 * S
    box(x, y, w, h, S, info.color, 0.22)
    outline(x, y, w, h, S, info.color)
    text_center(mode_label(mode), x + w / 2, y, h, f, { info.color[1] * 0.4 + 0.6, info.color[2] * 0.4 + 0.6, info.color[3] * 0.4 + 0.6, 1 }, false, S)
    return x + w
end

local function card(x, y, w, h, S)
    box(x, y + 3 * S, w, h, 4 * S, { 0, 0, 0, 0.30 })                  -- shadow
    box(x, y, w, h, 3 * S, C.panel)
    outline(x, y, w, h, 3 * S, C.edge)
end

local function draw_main(L, W, H, mx, my, interactive)
    local S, fs = L.S, L.fs
    local hmx, hmy = mx, my
    if not interactive then hmx, hmy = -1, -1 end            -- (a dialog is open: no hovering)

    card(L.cardX, L.cardY, L.cardW, L.cardH, S)
    -- the details side, darker
    rect(L.detailX, L.bodyY, L.detailW - 3 * S, L.bodyH, C.panel_dark)
    rect(L.detailX, L.bodyY, 1, L.bodyH, C.divider)
    rect(L.cardX + S, L.bodyY, L.cardW - 2 * S, 1, C.divider)
    rect(L.cardX + S, L.footerY, L.cardW - 2 * S, 1, C.divider)

    -- Header
    local count = #state.worlds
    local gameTitle = (state.game and state.game.title and state.game.title ~= "") and state.game.title or T("world.this_game")
    text(T("world.title"), L.cardX + L.pad, L.cardY + 9 * S, fs * 1.2, C.title, true, S)
    text(gameTitle .. "  -  " .. count .. " " .. (count == 1 and T("world.count_one") or T("world.count_many")), L.cardX + L.pad,
         L.cardY + 13 * S + text_height(fs * 1.2), fs * 0.68, C.detail, false, S)
    field(L.searchF, state.search, state.focus == "search", T("world.search"), "world:search", S, fs * 0.85)
    button(L.newBtn, hmx, hmy, S, fs * 0.9)

    -- The list
    local list = shown_worlds()
    state.scroll = clamp(state.scroll, 0, math.max(0, #list - L.visible))
    if #state.worlds == 0 then
        local cx = L.listX + L.listW / 2
        local cy = L.listY + L.listH / 2
        text_center(T("world.none"), cx, cy - 30 * S, 14 * S, fs * 1.1, C.title, true, S)
        text_center(T("world.none_hint"), cx, cy - 12 * S, 12 * S, fs * 0.75, C.detail, false, S)
        L.emptyBtn = { x = cx - 55 * S, y = cy + 8 * S, w = 110 * S, h = 20 * S, label = T("create.button"),
                       kind = "primary", action = open_create }
        button(L.emptyBtn, hmx, hmy, S, fs)
    elseif #list == 0 then
        text_center(T("world.no_match", fit(state.search, 120 * S, fs * 0.8)),
                    L.listX + L.listW / 2, L.listY + L.listH / 2 - 8 * S, 16 * S, fs * 0.8, C.detail, false, S)
    end
    for row = 1, L.visible do
        local w = list[row + state.scroll]
        if not w then break end
        local rx, ry, rw, rh = L.listX, L.listY + (row - 1) * L.rowH, L.listW, L.rowH - 2 * S
        local sel = w.name == state.selected
        if sel then
            box(rx, ry, rw, rh, S, C.row_selected)
            rect(rx, ry + 4 * S, 2 * S, rh - 8 * S, C.accent)
        elseif inside(hmx, hmy, rx, ry, rw, rh) then
            box(rx, ry, rw, rh, S, C.row_hover)
            if narrator and narrator.hover then narrator.hover("row:world:" .. tostring(w.name), w.name .. (w.game_mode and (", " .. w.game_mode) or "")) end
        end
        local th = rh - 8 * S
        local tw = math.floor(th * 16 / 9)
        thumbnail(w, rx + 8 * S, ry + 4 * S, tw, th, S)
        local tx = rx + 8 * S + tw + 10 * S
        text(fit(w.name, rx + rw - tx - 8 * S, fs), tx, ry + 7 * S, fs, sel and C.title or C.text, false, S)
        local px = tx
        if w.game_mode and MODE_INFO[w.game_mode] then
            px = draw_mode_pill(w.game_mode, tx, ry + rh - 16 * S, S, fs) + 6 * S
        end
        text_mid(fit(w.played or "", rx + rw - px - 8 * S, fs * 0.68), px, ry + rh - 16 * S, 10 * S, fs * 0.68, C.detail, false, S)
    end
    -- scroll bar
    if #list > L.visible then
        local trackX = L.listX + L.listW - 2 * S
        rect(trackX, L.listY, 2 * S, L.listH, { 1, 1, 1, 0.05 })
        local th = math.max(16 * S, math.floor(L.listH * L.visible / #list))
        local ty = L.listY + math.floor((L.listH - th) * state.scroll / math.max(1, #list - L.visible))
        rect(trackX, ty, 2 * S, th, { 1, 1, 1, 0.35 })
    end

    -- The selected world's details
    local w = selected_world()
    if w then
        thumbnail(w, L.thumbX, L.thumbY, L.thumbW, L.thumbH, S)
        local y = L.thumbY + L.thumbH + 8 * S
        text(fit(w.name, L.thumbW, fs * 1.05), L.thumbX, y, fs * 1.05, C.title, true, S)
        y = y + text_height(fs * 1.05) + 9 * S
        local function info(k, v)
            text(k, L.thumbX, y, fs * 0.7, C.faint, false, S)
            local vt = fit(v, L.thumbW - 54 * S, fs * 0.7)
            text(vt, L.thumbX + L.thumbW - text_width(vt, fs * 0.7), y, fs * 0.7, C.text, false, S)
            y = y + text_height(fs * 0.7) + 6 * S
        end
        if w.game_mode and MODE_INFO[w.game_mode] then info(T("world.mode"), mode_label(w.game_mode)) end
        info(T("world.last_played"), w.played or "-")
        info(T("world.seed"), tostring(w.seed))
        local n = extra_mods(w)
        if n then info(T("world.extra_mods"), n == 0 and T("world.none_word") or tostring(n)) end
        L.playBtn.enabled = true
        button(L.playBtn, hmx, hmy, S, fs)
        button(L.modsBtn, hmx, hmy, S, fs * 0.85)
        button(L.delBtn, hmx, hmy, S, fs * 0.85)
    else
        text_center(T("world.select"), L.detailX + L.detailW / 2, L.bodyY + L.bodyH / 2 - 8 * S, 16 * S, fs * 0.8, C.faint, false, S)
    end

    -- Footer: back, and a hint or a problem
    button(L.backBtn, hmx, hmy, S, fs * 0.85)
    local note, color = T("world.double_click"), C.faint
    if state.message and not state.dialog then note, color = state.message, C.error end
    text_mid(fit(note, L.cardW - 2 * L.pad - 90 * S, fs * 0.68), L.backBtn.x + L.backBtn.w + 12 * S, L.footerY, L.footerH, fs * 0.68, color, false, S)
end

local function draw_create(L, W, H, mx, my)
    local S, fs = L.S, L.fs
    local D = create_layout(L, W, H)
    card(D.x, D.y, D.w, D.h, S)
    text(T("create.title"), D.x + 16 * S, D.y + 14 * S, fs * 1.1, C.title, true, S)
    text(T("create.name"), D.nameF.x, D.nameLabelY, fs * 0.7, C.detail, false, S)
    field(D.nameF, state.name, state.focus == "name", "", "world:name", S, fs)
    text(T("create.seed"), D.seedF.x, D.seedLabelY, fs * 0.7, C.detail, false, S)
    field(D.seedF, state.seed, state.focus == "seed", T("create.random"), "world:seed", S, fs)
    if D.modes then
        text(T("create.mode"), D.modes.x, D.modeLabelY, fs * 0.7, C.detail, false, S)
        local ids = create_modes()
        local seg = D.modes.w / #ids
        box(D.modes.x, D.modes.y, D.modes.w, D.modes.h, S, C.control)
        outline(D.modes.x, D.modes.y, D.modes.w, D.modes.h, S, C.control_edge)
        for i, id in ipairs(ids) do
            local sx = D.modes.x + (i - 1) * seg
            local sel = state.game_mode == id
            local col = MODE_INFO[id].color
            if sel then
                box(sx + 2 * S, D.modes.y + 2 * S, seg - 4 * S, D.modes.h - 4 * S, S, col)
            elseif inside(mx, my, sx, D.modes.y, seg, D.modes.h) then
                box(sx + 2 * S, D.modes.y + 2 * S, seg - 4 * S, D.modes.h - 4 * S, S, { 1, 1, 1, 0.08 })
            end
            text_center(mode_label(id), sx + seg / 2, D.modes.y, D.modes.h, fs * 0.85, sel and C.title or C.text, false, S)
        end
        text(fit(mode_text(state.game_mode), D.modes.w, fs * 0.66), D.modes.x, D.modeTextY, fs * 0.66, C.detail, false, S)
    end
    -- World type: normal terrain, or a flat world (its layers are chosen here, saved with the world)
    do
        local can_flat = preset_layers(FLAT_PRESETS2[1]) ~= nil
        text(T("create.type"), D.types.x, D.typeLabelY, fs * 0.7, C.detail, false, S)
        local seg = D.types.w / 2
        box(D.types.x, D.types.y, D.types.w, D.types.h, S, C.control)
        outline(D.types.x, D.types.y, D.types.w, D.types.h, S, C.control_edge)
        for i, id in ipairs({ "default", "superflat" }) do
            local sx = D.types.x + (i - 1) * seg
            local sel = state.world_type == id
            local usable = id == "default" or can_flat
            if sel then
                box(sx + 2 * S, D.types.y + 2 * S, seg - 4 * S, D.types.h - 4 * S, S, C.accent)
            elseif usable and inside(mx, my, sx, D.types.y, seg, D.types.h) then
                box(sx + 2 * S, D.types.y + 2 * S, seg - 4 * S, D.types.h - 4 * S, S, { 1, 1, 1, 0.08 })
            end
            text_center(id == "default" and T("create.type_default") or T("create.type_superflat"), sx + seg / 2, D.types.y, D.types.h, fs * 0.85,
                        sel and C.accent_text or (usable and C.text or C.detail), false, S)
        end
        if state.world_type == "superflat" then
            if D.custom then button(D.custom, mx, my, S, fs * 0.85) end
        elseif not can_flat then
            text(fit(T("create.type_no_blocks"), D.types.w, fs * 0.66), D.types.x, D.typeTextY, fs * 0.66, C.detail, false, S)
        else
            text(fit(T("create.type_default_text"), D.types.w, fs * 0.66), D.types.x, D.typeTextY, fs * 0.66, C.detail, false, S)
        end
    end
    if state.message then
        text(fit(state.message, D.w - 32 * S, fs * 0.66), D.x + 16 * S, D.cancel.y - 14 * S, fs * 0.66, C.error, false, S)
    end
    for _, b in ipairs(D.options or {}) do button(b, mx, my, S, fs * 0.85) end
    if D.modsBtn then button(D.modsBtn, mx, my, S, fs * 0.85) end
    button(D.cancel, mx, my, S, fs)
    button(D.ok, mx, my, S, fs)
end

local function draw_delete(L, W, H, mx, my)
    local S, fs = L.S, L.fs
    local D = delete_layout(L, W, H)
    local w = selected_world()
    card(D.x, D.y, D.w, D.h, S)
    text(T("delete.title"), D.x + 16 * S, D.y + 14 * S, fs * 1.1, C.title, true, S)
    text(fit("'" .. (w and w.name or "?") .. "' will be deleted forever.", D.w - 32 * S, fs * 0.8), D.x + 16 * S, D.y + 40 * S, fs * 0.8, C.text, false, S)
    text(T("delete.warning"), D.x + 16 * S, D.y + 54 * S, fs * 0.8, C.error, false, S)
    button(D.cancel, mx, my, S, fs)
    button(D.ok, mx, my, S, fs)
end

local function draw_mods(L, W, H, mx, my)
    local S, fs = L.S, L.fs
    local D = mods_layout(L, W, H)
    local w = state.mods_pending and { name = state.name } or selected_world()
    local list = (state.mods and state.mods.mods) or {}
    card(D.x, D.y, D.w, D.h, S)
    text(T("worldmods.title", fit(w and w.name or "?", D.w - 120 * S, fs * 1.1)), D.x + 16 * S, D.y + 12 * S, fs * 1.1, C.title, true, S)
    text(state.message or T("worldmods.note"),
         D.x + 16 * S, D.y + 14 * S + text_height(fs * 1.1) + 4 * S, fs * 0.62, state.message and C.error or C.detail, false, S)
    state.mods_scroll = clamp(state.mods_scroll, 0, math.max(0, #list - D.visible))
    for row = 1, D.visible do
        local m = list[row + state.mods_scroll]
        if not m then break end
        local rx, ry, rw, rh = D.listX, D.listY + (row - 1) * D.rowH, D.listW, D.rowH - 2 * S
        local locked = m.required or m.source ~= "Global"
        if not locked and inside(mx, my, rx, ry, rw, rh) then box(rx, ry, rw, rh, S, C.row_hover) end
        -- the switch
        local sw, sh = 24 * S, 12 * S
        local sx, sy = rx + rw - sw - 8 * S, ry + math.floor((rh - sh) / 2)
        local on = m.enabled
        box(sx, sy, sw, sh, 3 * S, on and (locked and { 0.6, 0.6, 0.6, 1 } or C.accent) or { 1, 1, 1, 0.14 })
        local k = sh - 4 * S
        box(on and (sx + sw - 2 * S - k) or (sx + 2 * S), sy + 2 * S, k, k, 2 * S, C.knob)
        -- name and what it is
        local tw = sx - rx - 20 * S
        text(fit(m.title or m.id, tw, fs * 0.9), rx + 8 * S, ry + 4 * S, fs * 0.9, locked and C.detail or C.text, false, S)
        local how
        if m.source ~= "Global" then how = T("worldmods.part_of_game")
        elseif m.required then how = T("worldmods.required")
        elseif m.choice ~= nil then how = T("worldmods.set_for_world")
        else how = T("worldmods.game_choice") end
        if m.description and m.description ~= "" then how = how .. "  -  " .. m.description end
        text(fit(how, tw, fs * 0.62), rx + 8 * S, ry + rh - 4 * S - text_height(fs * 0.62), fs * 0.62, C.faint, false, S)
    end
    if #list > D.visible then
        local trackX = D.listX + D.listW - 2 * S
        rect(trackX, D.listY, 2 * S, D.listH, { 1, 1, 1, 0.05 })
        local th = math.max(16 * S, math.floor(D.listH * D.visible / #list))
        local ty = D.listY + math.floor((D.listH - th) * state.mods_scroll / math.max(1, #list - D.visible))
        rect(trackX, ty, 2 * S, th, { 1, 1, 1, 0.35 })
    end
    button(D.reset, mx, my, S, fs * 0.85)
    button(D.ok, mx, my, S, fs)
end

local function fc_scrollbar(D, count, scroll)
    local S = D.S
    if count <= D.visible then return end
    local trackX = D.listX + D.listW - 3 * S
    rect(trackX, D.listY, 2 * S, D.listH, { 1, 1, 1, 0.05 })
    local th = math.max(16 * S, math.floor(D.listH * D.visible / count))
    local ty = D.listY + math.floor((D.listH - th) * scroll / math.max(1, count - D.visible))
    rect(trackX, ty, 2 * S, th, { 1, 1, 1, 0.35 })
end

local function draw_flatc(L, W, H, mx, my)
    local S, fs = L.S, L.fs
    local D = fc_layout(L, W, H)
    D.S = S
    card(D.x, D.y, D.w, D.h, S)
    local titles = { main = T2("flatc.title", "Customize Superflat World"), presets = T2("flatc.presets_title", "Presets"),
                     block = (fc.mode == "edit") and T2("flatc.edit", "Edit Layer") or T2("flatc.add", "Add Layer") }
    text(titles[fc.screen], D.x + 16 * S, D.y + 12 * S, fs * 1.1, C.title, true, S)
    local sub = fc.message
    if fc.screen == "main" then sub = sub or T2("flatc.layers_note", "Layers, from the top down. Add Layer puts one above the selected layer.")
    elseif fc.screen == "presets" then sub = sub or T2("flatc.presets_note", "Pick a layout, or type a preset code.")
    else sub = sub or T2("flatc.block_note", "Choose the block and how thick the layer is.") end
    text(fit(sub, D.w - 32 * S, fs * 0.66), D.x + 16 * S, D.y + 14 * S + text_height(fs * 1.1) + 3 * S, fs * 0.66,
         fc.message and C.error or C.detail, false, S)

    if fc.screen == "main" then
        local layers = fc.layers
        local total = flat_total(layers)
        box(D.listX, D.listY, D.listW, D.listH, S, C.panel_dark)
        fc.scroll = clamp(fc.scroll, 0, math.max(0, #layers - D.visible))
        local above = 0
        for i = 1, #layers do
            local l = layers[i]
            local top, bottom = total - 1 - above, total - above - l.depth
            above = above + l.depth
            local row = i - fc.scroll
            if row >= 1 and row <= D.visible then
                local rx, ry, rw, rh = D.listX + 3 * S, D.listY + (row - 1) * D.rowH + S, D.listW - 9 * S, D.rowH - 2 * S
                if i == fc.sel then
                    box(rx, ry, rw, rh, 2 * S, C.row_selected); rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
                elseif inside(mx, my, rx, ry, rw, rh) then box(rx, ry, rw, rh, 2 * S, C.row_hover) end
                local right = (top == bottom) and T2("flatc.layer_n", "Layer %s", top) or T2("flatc.layers_n", "Layers %s-%s", bottom, top)
                local rwid = text_width(right, fs * 0.75)
                text_mid(fit(((l.depth > 1) and (l.depth .. "x ") or "") .. block_label(l.block), rw - rwid - 22 * S, fs * 0.9),
                         rx + 9 * S, ry, rh, fs * 0.9, C.text, false, S)
                text_mid(right, rx + rw - rwid - 6 * S, ry, rh, fs * 0.75, C.detail, false, S)
            end
        end
        if #layers == 0 then
            text_center(T2("flatc.empty", "Add at least one layer"), D.listX + D.listW / 2, D.listY, D.listH, fs * 0.8, C.detail, false, S)
        end
        fc_scrollbar(D, #layers, fc.scroll)
        -- the side: biome, height
        text(T2("flatc.biome", "Biome"), D.sideX, D.listY, fs * 0.7, C.detail, false, S)
        button(D.biomeL, mx, my, S, fs); button(D.biomeR, mx, my, S, fs)
        local nx = D.sideX + 22 * S
        box(nx, D.biomeL.y, D.sideW - 44 * S, D.biomeL.h, S, C.control)
        outline(nx, D.biomeL.y, D.sideW - 44 * S, D.biomeL.h, S, C.control_edge)
        text_center(fit(biome_label(fc.biome), D.sideW - 50 * S, fs * 0.85), nx + (D.sideW - 44 * S) / 2, D.biomeL.y, D.biomeL.h, fs * 0.85, C.text, false, S)
        text(T2("flatc.height", "Height: %s blocks", total), D.sideX, D.biomeL.y + 30 * S, fs * 0.8, C.text, false, S)
        text(T2("flatc.count", "%s layers", #layers), D.sideX, D.biomeL.y + 30 * S + text_height(fs * 0.8) + 4 * S, fs * 0.8, C.detail, false, S)
        text(fit(T2("flatc.code_note", "Code"), D.sideW, fs * 0.66), D.sideX, D.biomeL.y + 64 * S, fs * 0.66, C.faint, false, S)
        local code = code_of(layers, fc.biome)
        local lines = {}
        local line = ""
        for part in code:gmatch("[^,]+") do
            local try = (line == "") and part or (line .. "," .. part)
            if text_width(try, fs * 0.62) > D.sideW and line ~= "" then lines[#lines + 1] = line .. ","; line = part else line = try end
        end
        lines[#lines + 1] = line
        for i, ln in ipairs(lines) do
            if i > 6 then break end
            text(ln, D.sideX, D.biomeL.y + 64 * S + (text_height(fs * 0.66) + 2 * S) * i, fs * 0.62, C.detail, false, S)
        end
        for _, b in ipairs({ D.presets, D.add, D.edit, D.remove }) do button(b, mx, my, S, fs * 0.85) end
        button(D.reset, mx, my, S, fs); button(D.cancel, mx, my, S, fs); button(D.ok, mx, my, S, fs)

    elseif fc.screen == "presets" then
        box(D.listX, D.listY, D.listW, D.listH, S, C.panel_dark)
        fc.scroll = clamp(fc.scroll, 0, math.max(0, #FLAT_PRESETS2 - D.visible))
        for i = 1, D.visible do
            local idx = i + fc.scroll
            local p = FLAT_PRESETS2[idx]
            if not p then break end
            local layers = preset_layers(p)
            local rx, ry, rw, rh = D.listX + 3 * S, D.listY + (i - 1) * D.rowH + S, D.listW - 9 * S, D.rowH - 2 * S
            if idx == fc.psel then
                box(rx, ry, rw, rh, 2 * S, C.row_selected); rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
            elseif layers and inside(mx, my, rx, ry, rw, rh) then box(rx, ry, rw, rh, 2 * S, C.row_hover) end
            local col = layers and C.text or C.faint
            local nm = T2("flatc.p_" .. p.id, p.name)
            local info = layers and (flat_total(layers) .. "  -  " .. biome_label(p.biome)) or T2("flatc.p_missing", "This game lacks a block it needs")
            local iw = text_width(info, fs * 0.7)
            text_mid(fit(nm, rw - iw - 24 * S, fs * 0.9), rx + 9 * S, ry, rh, fs * 0.9, col, false, S)
            text_mid(info, rx + rw - iw - 6 * S, ry, rh, fs * 0.7, C.detail, false, S)
        end
        fc_scrollbar(D, #FLAT_PRESETS2, fc.scroll)
        text(T2("flatc.code", "Preset code"), D.codeF.x, D.codeLabelY - 4 * S, fs * 0.66, C.detail, false, S)
        field(D.codeF, fc.code or "", fc.focus == "code", "", "flat:code", S, fs * 0.85)
        button(D.cancel, mx, my, S, fs); button(D.ok, mx, my, S, fs)

    elseif fc.screen == "block" then
        field(D.searchF, fc.search or "", fc.focus == "search", T2("flatc.search", "Search"), "flat:search", S, fs * 0.9)
        box(D.listX, D.listY, D.listW, D.listH, S, C.panel_dark)
        local list = fc_visible_blocks()
        fc.bscroll = clamp(fc.bscroll, 0, math.max(0, #list - D.visible))
        for i = 1, D.visible do
            local b = list[i + fc.bscroll]
            if not b then break end
            local rx, ry, rw, rh = D.listX + 3 * S, D.listY + (i - 1) * D.rowH + S, D.listW - 9 * S, D.rowH - 2 * S
            if b.name == fc.pick then
                box(rx, ry, rw, rh, 2 * S, C.row_selected); rect(rx, ry + 3 * S, 2 * S, rh - 6 * S, C.accent)
            elseif inside(mx, my, rx, ry, rw, rh) then box(rx, ry, rw, rh, 2 * S, C.row_hover) end
            local nw = text_width(b.name, fs * 0.65)
            text_mid(fit(b.label, rw - nw - 24 * S, fs * 0.9), rx + 9 * S, ry, rh, fs * 0.9, C.text, false, S)
            text_mid(b.name, rx + rw - nw - 6 * S, ry, rh, fs * 0.65, C.faint, false, S)
        end
        D.listW = D.listW  -- (scrollbar uses D.listH)
        fc_scrollbar(D, #list, fc.bscroll)
        text(T2("flatc.thickness", "Thickness"), D.sideX, D.countLabelY, fs * 0.7, C.detail, false, S)
        button(D.minus, mx, my, S, fs); button(D.plus, mx, my, S, fs)
        field(D.countF, fc.count_text or "", fc.focus == "count", "1", "flat:count", S, fs)
        text(fit(block_label(fc.pick or "air"), D.sideW, fs * 0.85), D.sideX, D.countF.y + 30 * S, fs * 0.85, C.title, false, S)
        button(D.cancel, mx, my, S, fs); button(D.ok, mx, my, S, fs)
    end
end

-- true = the click was used
local function click_flatc(L, W, H, mx, my)
    local S = L.S
    local D = fc_layout(L, W, H)
    D.S = S
    local function hit(b) if b and b.enabled ~= false and inside(mx, my, b.x, b.y, b.w, b.h) then b.action(); return true end return false end
    if fc.screen == "main" then
        for _, b in ipairs({ D.presets, D.add, D.edit, D.remove, D.reset, D.cancel, D.ok, D.biomeL, D.biomeR }) do
            if hit(b) then return true end
        end
        if inside(mx, my, D.listX, D.listY, D.listW, D.listH) then
            local i = math.floor((my - D.listY) / D.rowH) + 1 + fc.scroll
            if fc.layers[i] then
                local now = ui.get_time()
                if fc.sel == i and fc.last_click == i and now - (fc.last_time or 0) < DOUBLE_CLICK then D.edit.action() end
                fc.sel = i; fc.last_click, fc.last_time = i, now
            end
        end
    elseif fc.screen == "presets" then
        if hit(D.cancel) or hit(D.ok) then return true end
        if inside(mx, my, D.codeF.x, D.codeF.y, D.codeF.w, D.codeF.h) then
            fc.focus = "code"; te.focus("flat:code", fc.code or "", mx - (D.codeF.x + 5 * S), L.fs * 0.85); return true
        end
        fc.focus = nil
        if inside(mx, my, D.listX, D.listY, D.listW, D.listH) then
            local idx = math.floor((my - D.listY) / D.rowH) + 1 + fc.scroll
            local p = FLAT_PRESETS2[idx]
            local layers = p and preset_layers(p)
            if layers then
                local now = ui.get_time()
                local double = fc.psel == idx and fc.plast == idx and now - (fc.ptime or 0) < DOUBLE_CLICK
                fc.psel, fc.plast, fc.ptime = idx, idx, now
                fc.code = code_of(layers, p.biome)
                fc.message = nil
                if double then D.ok.action() end
            end
        end
    elseif fc.screen == "block" then
        if hit(D.cancel) or hit(D.ok) or hit(D.minus) or hit(D.plus) then return true end
        if inside(mx, my, D.searchF.x, D.searchF.y, D.searchF.w, D.searchF.h) then
            fc.focus = "search"; te.focus("flat:search", fc.search or "", mx - (D.searchF.x + 5 * S), L.fs * 0.9); return true
        end
        if inside(mx, my, D.countF.x, D.countF.y, D.countF.w, D.countF.h) then
            fc.focus = "count"; te.focus("flat:count", fc.count_text or "", mx - (D.countF.x + 5 * S), L.fs); return true
        end
        fc.focus = nil
        if inside(mx, my, D.listX, D.listY, D.listW, D.listH) then
            local b = fc_visible_blocks()[math.floor((my - D.listY) / D.rowH) + 1 + fc.bscroll]
            if b then fc.pick = b.name end
        end
    end
    return true
end

local function scroll_flatc(step)
    if fc.screen == "block" then fc.bscroll = math.max(0, (fc.bscroll or 0) + step)
    else fc.scroll = math.max(0, (fc.scroll or 0) + step) end
end

local function key_flatc(key, action, mods)
    local press = action == ui.actions.PRESS or action == ui.actions.REPEAT
    if not press then return true end
    if key == ui.keys.ESCAPE then
        if fc.focus then fc.focus = nil
        elseif fc.screen == "main" then close_flatc(false)
        else fc.screen = "main"; fc.message = nil end
        return true
    end
    if fc.focus == "search" then
        fc.search = te.key("flat:search", fc.search or "", key, action, mods); fc.bscroll = 0
    elseif fc.focus == "count" then
        fc.count_text = te.key("flat:count", fc.count_text or "", key, action, mods)
        fc.count = tonumber(fc.count_text) or fc.count
    elseif fc.focus == "code" then
        fc.code = te.key("flat:code", fc.code or "", key, action, mods)
    elseif key == ui.keys.UP or key == ui.keys.DOWN then
        local d = (key == ui.keys.UP) and -1 or 1
        if fc.screen == "main" and #fc.layers > 0 then
            fc.sel = clamp(fc.sel + d, 1, #fc.layers)
            if fc.sel <= fc.scroll then fc.scroll = fc.sel - 1 end
        end
    end
    return true
end

local function char_flatc(codepoint, ch)
    if not ch or ch == "" or codepoint < 32 or codepoint >= 127 then return fc.focus ~= nil end
    if fc.focus == "search" then fc.search = te.insert("flat:search", fc.search or "", ch, 32); fc.bscroll = 0; return true end
    if fc.focus == "count" then
        if ch:match("%d") then fc.count_text = te.insert("flat:count", fc.count_text or "", ch, 3); fc.count = tonumber(fc.count_text) or fc.count end
        return true
    end
    if fc.focus == "code" then fc.code = te.insert("flat:code", fc.code or "", ch, 300); return true end
    return false
end

-- ===========================================================================
-- ENTRY POINTS (called from C++)
-- ===========================================================================

function on_world_select_opened()
    state.dialog = nil
    state.scroll = 0
    state.focus = nil
    state.search = ""
    -- Why the last world was closed or couldn't open (e.g. its world generator failed), if so
    state.message = engine.take_world_error and engine.take_world_error() or nil
    refresh_worlds()
end

-- ===========================================================================
-- A GAME'S OWN CREATE WORLD SCREEN
-- ===========================================================================
-- A game may replace how this dialog looks, keeping everything it does, from games/<game>/menu/world_select.lua:
--   world_select.create = {
--       draw  = function(api, W, H, mx, my) end,           -- draw the whole screen
--       click = function(api, mx, my, W, H) end,           -- a left click
--       key   = function(api, key) return handled end,     -- optional, before the built-in Esc / Enter / typing
--   }
-- `api` is below. Text boxes, the Mods list, the flat world Customize screen and creating the world stay the engine's.
world_select = world_select or {}

local api = { state = state }
function api.modes()                    -- { { id, label, text }, ... }; empty when the game has no modes
    local out = {}
    if has_game_modes() then
        for _, id in ipairs(create_modes()) do out[#out + 1] = { id = id, label = mode_label(id), text = mode_text(id) } end
    end
    return out
end
function api.world_options()            -- { { id, label, on }, ... } from game.conf world_options
    local out = {}
    for _, o in ipairs(game_world_options()) do
        out[#out + 1] = { id = o.id, label = T2("create.opt_" .. o.id, o.label), on = state.world_opts and state.world_opts[o.id] or false }
    end
    return out
end
function api.toggle_option(id)
    state.world_opts = state.world_opts or {}
    state.world_opts[id] = not state.world_opts[id] or nil
end
function api.world_choices()            -- { { id, label, value, value_label, text }, ... } from world_select.choices
    local out = {}
    for _, c in ipairs(world_choices()) do
        local _, o = choice_at(c)
        out[#out + 1] = { id = c.id, label = T2("create.opt_" .. c.id, c.label), value = o.id, value_label = tr(o.label), text = o.text and tr(o.text) }
    end
    return out
end
function api.cycle_choice(id)
    for _, c in ipairs(world_choices()) do if c.id == id then next_choice(c) end end
end
-- game rules for the new world (a game's own page shows the ones it wants): nil = the rule's own default
function api.rule(name) return state.rules and state.rules[name] end
function api.set_rule(name, value)
    state.rules = state.rules or {}
    state.rules[name] = value ~= nil and tostring(value) or nil
end
function api.can_flat() return preset_layers(FLAT_PRESETS2[1]) ~= nil end
function api.flat_summary() return #(state.flat_layers or {}), biome_label(state.flat_biome or "plains") end
function api.customize_flat() open_flatc() end
api.has_mods = engine.get_world_mods ~= nil
function api.mod_changes() return pending_changes() end
function api.open_mods() open_create_mods() end
function api.create() create_and_play() end
function api.cancel() drop_pending(); state.dialog = nil; state.focus = nil; state.message = nil end
-- a text box: which = "name", "seed" or "rule:<name>" (a number game rule; empty = its usual value),
-- f = { x, y, w, h }; S = pixels per unit, fs = text scale
local function typed(which)
    local rule = which:match("^rule:(.+)")
    if rule then return state.rules and state.rules[rule] or "" end
    return state[which]
end
function api.field(f, which, placeholder, S, fs)
    field(f, typed(which), state.focus == which, placeholder, "world:" .. which, S, fs)
end
function api.focus(which, mx, f, S, fs)     -- a click in that box
    state.focus = which
    te.focus("world:" .. which, typed(which), mx - (f.x + 5 * S), fs)
end

-- A GAME'S OWN WORLD LIST, the same way:
--   world_select.list = {
--       draw   = function(api, W, H, mx, my) end,   -- draw the whole page (mx, my are -1 under a dialog)
--       click  = function(api, mx, my, W, H) end,   -- a left click
--   }
-- Set api.state.visible to the number of rows shown (the arrow keys keep the selection in view) and scroll with
-- api.state.scroll. The delete question, the Mods list, Enter / Delete / the arrows and typing stay the engine's.
function api.worlds() return shown_worlds() end          -- after the search: { { name, game_mode, played, seed }, ... }
function api.world_count() return #state.worlds end
function api.selected() return selected_world() end
function api.select(name) state.selected = name end
function api.play() play_selected() end
function api.new_world() open_create() end
function api.recreate()                                   -- Create World, filled in with the selected world's seed and mode
    local w = selected_world()
    if not w then return end
    open_create()
    state.name, state.seed = w.name, tostring(w.seed or "")
    if w.game_mode and MODE_INFO[w.game_mode] then state.game_mode = w.game_mode end
    local made = w.options or {}                           -- the rest of what it was made with
    for _, o in ipairs(game_world_options()) do
        if made[o.id] == "true" then state.world_opts[o.id] = true end
    end
    for _, c in ipairs(world_choices()) do
        for _, o in ipairs(c.choices) do
            if o.id == made[c.id] then state.world_picks[c.id] = o.id end
        end
    end
    if made.mapgen_style == "superflat" then
        local layers = {}                                  -- (saved top first: "block:depth,...")
        for block, depth in tostring(made.mapgen_layers or ""):gmatch("([^,;]+):(%d+)") do
            layers[#layers + 1] = { block = block, depth = tonumber(depth) }
        end
        if #layers > 0 then
            state.world_type, state.flat_layers = "superflat", layers
            state.flat_biome = made.mapgen_flat_biome or "plains"
        end
    end
end
function api.delete() if selected_world() then state.dialog = "delete"; state.message = nil end end
function api.world_mods() if selected_world() then open_mods() end end
function api.back() engine.back_to_title() end
function api.thumbnail(world, x, y, w, h) thumbnail(world, x, y, w, h, 1) end
function api.mode_name(id) return MODE_INFO[id] and mode_label(id) or nil end

local function own_create(part) return type(world_select.create) == "table" and world_select.create[part] end
local function own_list(part) return type(world_select.list) == "table" and world_select.list[part] end

function render_world_select(W, H)
    if not ui or not ui.draw_rect then return end
    if not state.game then refresh_worlds() end
    local L = layout(W, H)
    local mx, my = ui.get_mouse()
    local listed = false
    if own_list("draw") then
        local idle = state.dialog == nil
        local ok, why = pcall(world_select.list.draw, api, W, H, idle and mx or -1, idle and my or -1)
        if ok then listed = true else print("[Menu] world list: " .. tostring(why)); world_select.list = nil end
    end
    if not listed then
        rect(0, 0, W, H, C.backdrop)
        draw_main(L, W, H, mx, my, state.dialog == nil)
    end
    if state.dialog then
        rect(0, 0, W, H, C.dim)
        if state.dialog == "create" then
            local own = own_create("draw")
            if own then
                local ok, why = pcall(own, api, W, H, mx, my)
                if not ok then print("[Menu] create screen: " .. tostring(why)); world_select.create = nil end
            else draw_create(L, W, H, mx, my) end
            if fc then rect(0, 0, W, H, { 0.02, 0.03, 0.05, 0.93 }); draw_flatc(L, W, H, mx, my) end
        elseif state.dialog == "delete" then draw_delete(L, W, H, mx, my)
        elseif state.dialog == "mods" then draw_mods(L, W, H, mx, my) end
    end
end

local function click_button(b, mx, my)
    if b and b.enabled ~= false and inside(mx, my, b.x, b.y, b.w, b.h) then b.action(); return true end
    return false
end

function handle_world_select_click(mx, my, W, H)
    local L = layout(W, H)
    local S = L.S
    if fc then click_flatc(L, W, H, mx, my); return true end
    if state.dialog == "create" and own_create("click") then
        world_select.create.click(api, mx, my, W, H)
        return true
    end
    if state.dialog == "create" then
        local D = create_layout(L, W, H)
        if click_button(D.cancel, mx, my) or click_button(D.ok, mx, my) then return true end
        if D.modsBtn and click_button(D.modsBtn, mx, my) then return true end
        if inside(mx, my, D.nameF.x, D.nameF.y, D.nameF.w, D.nameF.h) then
            state.focus = "name"; te.focus("world:name", state.name, mx - (D.nameF.x + 5 * S), L.fs); return true
        end
        if inside(mx, my, D.seedF.x, D.seedF.y, D.seedF.w, D.seedF.h) then
            state.focus = "seed"; te.focus("world:seed", state.seed, mx - (D.seedF.x + 5 * S), L.fs); return true
        end
        if D.modes and inside(mx, my, D.modes.x, D.modes.y, D.modes.w, D.modes.h) then
            local ids = create_modes()
            state.game_mode = ids[math.min(#ids, math.floor((mx - D.modes.x) / (D.modes.w / #ids)) + 1)]
        end
        if D.custom and click_button(D.custom, mx, my) then return true end
        for _, b in ipairs(D.options or {}) do if click_button(b, mx, my) then return true end end
        if preset_layers(FLAT_PRESETS2[1]) and inside(mx, my, D.types.x, D.types.y, D.types.w, D.types.h) then
            state.world_type = (mx < D.types.x + D.types.w / 2) and "default" or "superflat"
        end
        return true
    elseif state.dialog == "delete" then
        local D = delete_layout(L, W, H)
        if not click_button(D.cancel, mx, my) then click_button(D.ok, mx, my) end
        return true
    elseif state.dialog == "mods" then
        local D = mods_layout(L, W, H)
        if click_button(D.reset, mx, my) or click_button(D.ok, mx, my) then return true end
        if inside(mx, my, D.listX, D.listY, D.listW, D.listH) then
            local m = state.mods and state.mods.mods and state.mods.mods[math.floor((my - D.listY) / D.rowH) + 1 + state.mods_scroll]
            if m then toggle_world_mod(m) end
        end
        return true
    end

    -- The page
    state.message = nil
    if own_list("click") then
        world_select.list.click(api, mx, my, W, H)
        return true
    end
    if inside(mx, my, L.searchF.x, L.searchF.y, L.searchF.w, L.searchF.h) then
        state.focus = "search"
        te.focus("world:search", state.search, mx - (L.searchF.x + 5 * S), L.fs * 0.85)
        return true
    end
    state.focus = nil
    if click_button(L.newBtn, mx, my) or click_button(L.backBtn, mx, my) then return true end
    if #state.worlds == 0 then
        local cx, cy = L.listX + L.listW / 2, L.listY + L.listH / 2
        if inside(mx, my, cx - 55 * S, cy + 8 * S, 110 * S, 20 * S) then open_create() end
        return true
    end
    if selected_world() then
        if click_button(L.playBtn, mx, my) or click_button(L.modsBtn, mx, my) or click_button(L.delBtn, mx, my) then return true end
    end
    if inside(mx, my, L.listX, L.listY, L.listW, L.listH) then
        local list = shown_worlds()
        local w = list[math.floor((my - L.listY) / L.rowH) + 1 + state.scroll]
        if w then
            local now = ui.get_time()
            local double = state.last_click == w.name and (now - state.last_click_time) < DOUBLE_CLICK
            state.selected = w.name
            state.last_click, state.last_click_time = w.name, now
            if double then play_selected() end
        end
    end
    return true
end

function handle_world_select_scroll(dy)
    local step = (dy > 0) and -1 or ((dy < 0) and 1 or 0)
    if fc then scroll_flatc(step); return end
    if state.dialog == "mods" then
        state.mods_scroll = math.max(0, state.mods_scroll + step)
    elseif not state.dialog then
        state.scroll = math.max(0, state.scroll + step)   -- (the upper bound is kept while drawing)
    end
end

local function move_selection(d)
    local list = shown_worlds()
    if #list == 0 then return end
    local i = 0
    for k, w in ipairs(list) do if w.name == state.selected then i = k end end
    i = clamp(i + d, 1, #list)
    state.selected = list[i].name
    -- keep it in view (the list shows a few at a time)
    if i <= state.scroll then state.scroll = i - 1 end
    local rows = own_list("draw") and state.visible or 4
    if i > state.scroll + rows then state.scroll = i - rows end
end

function handle_world_select_key(key, action, mods)
    local press = action == ui.actions.PRESS or action == ui.actions.REPEAT
    if fc then return key_flatc(key, action, mods) end
    if state.dialog == "delete" then
        -- Escape cancels. Enter does nothing here on purpose: deleting needs a click.
        if press and key == ui.keys.ESCAPE then state.dialog = nil end
        return true
    end
    if state.dialog == "mods" then
        if press and (key == ui.keys.ESCAPE or key == ui.keys.ENTER) then close_mods() end
        return true
    end
    if state.dialog == "create" then
        if not press then return true end
        if own_create("key") and world_select.create.key(api, key) then return true end
        if key == ui.keys.ESCAPE then
            drop_pending(); state.dialog = nil; state.focus = nil; state.message = nil
        elseif key == KEY_TAB then
            state.focus = (state.focus == "name") and "seed" or "name"
        elseif key == ui.keys.ENTER or key == ui.keys.KP_ENTER then
            create_and_play()
        elseif state.focus == "name" or state.focus == "seed" then
            state[state.focus] = te.key("world:" .. state.focus, state[state.focus], key, action, mods)
        elseif state.focus and state.focus:match("^rule:") then
            local v = te.key("world:" .. state.focus, typed(state.focus), key, action, mods)
            v = v:gsub("%D", ""):sub(1, 9)
            api.set_rule(state.focus:sub(6), v ~= "" and v or nil)
        end
        return true
    end

    if not press then return false end
    if state.focus == "search" then
        if key == ui.keys.ESCAPE or key == ui.keys.ENTER or key == ui.keys.KP_ENTER then
            state.focus = nil
        else
            state.search = te.key("world:search", state.search, key, action, mods)
            state.scroll = 0
        end
        return true
    end
    if key == ui.keys.UP then move_selection(-1); return true
    elseif key == ui.keys.DOWN then move_selection(1); return true
    elseif key == ui.keys.ENTER or key == ui.keys.KP_ENTER then play_selected(); return true
    elseif key == ui.keys.DELETE then
        if selected_world() then state.dialog = "delete" end
        return true
    end
    return false   -- Escape: back to the title screen (C++)
end

function handle_world_select_char(codepoint, ch)
    if fc then return char_flatc(codepoint, ch) end
    if not ch or ch == "" or codepoint < 32 or codepoint >= 127 then return state.focus ~= nil end
    if state.dialog == "create" and state.focus and state.focus:match("^rule:") then
        if ch:match("^%d$") then
            api.set_rule(state.focus:sub(6), te.insert("world:" .. state.focus, typed(state.focus), ch, 9))
        end
        return true
    end
    if state.dialog == "create" and (state.focus == "name" or state.focus == "seed") then
        state[state.focus] = te.insert("world:" .. state.focus, state[state.focus], ch, 32)
        return true
    end
    if not state.dialog and state.focus == "search" then
        state.search = te.insert("world:search", state.search, ch, 32)
        state.scroll = 0
        return true
    end
    return false
end
