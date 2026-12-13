-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- sounds.lua - named sound events: one name, several recordings, a little variety, played for the players who should hear it.
--
-- The engine already plays sound files (sound.play, per-block dig/step sounds). This adds names for them:
--
--   sounds.register("mymod:coin", {
--       files = { "coin1", "coin2", "coin3" },     -- one is picked each time (or  file = "coin" )
--       gain = 1, pitch = { 0.95, 1.05 },          -- a number, or { min, max } picked each time
--       group = "effects",                         -- master / music / effects / ambient / ui (the player's volume sliders)
--       max_distance = 24,                         -- how far it carries
--       subtitle = "Coin chimes",                  -- shown to players who turn subtitles on
--   })
--   sounds.register_json("sounds/coin.json" [, "mymod:coin"])     -- the same table as JSON ("name" inside names it)
--   sounds.get / has / list / override                              -- a registry like every other
--
--   sounds.play("mymod:coin", { pos = { x, y, z } })               -- the players within hearing distance hear it
--   sounds.play(id, { pos = ..., to = "Alex", gain = 0.5, pitch = 1.2, near = 40, dimension = "overworld" })
--   sounds.play(id)                                                 -- no pos: heard everywhere by `to` (default everyone)
--
-- Works anywhere: on a server, hosting or in singleplayer it sends the sound to the players' games (each one plays it with the
-- volume settings they chose); in a client mod it just plays it here. Replace a game's sounds by overriding the event:
--   sounds.override("mymod:coin", { files = { "my_own_coin" } })
-- Subtitles: sounds.subtitles = true in a player's game (or sounds.set_subtitles(true)) lists what they're hearing, like captions.
-- sounds.on_played(function(id, info) end) runs in a player's game for each sound that plays there (info: file, pos, subtitle).

local registry = require("registry")
local fxnet = require("fxnet")

sounds = sounds or {}
local S = sounds
S.version = 1
S.subtitles = false

local Kind = registry.kind("sound_event")
local CHANNEL = "fx_sound"
local GROUPS = { master = true, music = true, effects = true, ambient = true, ui = true }

local function range(v, lo, hi, default)
    if type(v) == "number" then
        local n = fxnet.num(v, lo, hi, nil)
        return n and { n, n } or { default, default }
    end
    if type(v) == "table" then
        local a, b = fxnet.num(v.min or v[1], lo, hi, nil), fxnet.num(v.max or v[2], lo, hi, nil)
        if a and b then return { math.min(a, b), math.max(a, b) } end
    end
    return { default, default }
end

function S.register(id, def, opts)
    if type(def) ~= "table" then error("sounds.register: the definition must be a table", 2) end
    local files = def.files or (def.file and { def.file })
    if type(files) ~= "table" or #files == 0 then error("sounds.register '" .. tostring(id) .. "': give it files = { ... }", 2) end
    for _, f in ipairs(files) do
        if not fxnet.clean_name(f) then error("sounds.register '" .. tostring(id) .. "': '" .. tostring(f) .. "' is not a usable file name", 2) end
    end
    if def.group ~= nil and not GROUPS[def.group] then error("sounds.register '" .. tostring(id) .. "': group must be master, music, effects, ambient or ui", 2) end
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.files, d.file = files, nil
    return Kind.register(id, d, opts)
end
function S.get(id) return Kind.get(id) end
function S.has(id) return Kind.has(id) end
function S.list(filter) return Kind.list(filter) end
function S.override(id, changes) return Kind.override(id, changes) end

function S.register_json(file, id)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("sounds.register_json: JSON support is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then error("sounds.register_json: cannot read " .. tostring(file) .. " (" .. tostring(why) .. ")", 2) end
    local t, err = json.decode(text)
    if not t then error("sounds.register_json " .. tostring(file) .. ": " .. tostring(err), 2) end
    local list = (t.name == nil and #t > 0) and t or { t }
    for _, d in ipairs(list) do
        local name = id or d.name
        d.name = nil
        if not name then error("sounds.register_json " .. tostring(file) .. ": give it a name", 2) end
        S.register(name, d)
    end
end

-- ---- in a player's game -----------------------------------------------------------------------------------------------
local hooks = {}
function S.on_played(fn) hooks[#hooks + 1] = fn end

local lines, clock = {}, 0           -- subtitles: { text, until }
local function show_subtitles()
    if type(hud) ~= "table" or not hud.show_here then return end
    if not S.subtitles or #lines == 0 then
        if hud.hide_here then hud.hide_here("sounds:subtitles") end
        return
    end
    local out = {}
    for i = math.max(1, #lines - 5), #lines do out[#out + 1] = lines[i].text end
    hud.show_here("sounds:subtitles", { type = "text", text = table.concat(out, "\n"), position = "bottom_right" })
end
function S.set_subtitles(on) S.subtitles = on and true or false; show_subtitles() end

local prev_update = on_update
function on_update(dt, ...)
    clock = clock + (dt or 0)
    if #lines > 0 then
        local changed = false
        for i = #lines, 1, -1 do if lines[i].untl <= clock then table.remove(lines, i); changed = true end end
        if changed then show_subtitles() end
    end
    if prev_update then return prev_update(dt, ...) end
end

local function play_here(info)
    local file = fxnet.clean_name(info.file)
    if not file or type(sound) ~= "table" or not sound.play then return false end
    if sound.exists and not sound.exists(file) then return false end
    local o = {
        gain = fxnet.num(info.gain, 0, 4, 1),
        pitch = fxnet.num(info.pitch, 0.25, 4, 1),
        group = GROUPS[info.group] and info.group or "effects",
        max_distance = fxnet.num(info.max_distance, 1, 256, 24),
    }
    if type(info.pos) == "table" then
        local x, y, z = fxnet.num(info.pos[1], -1e7, 1e7, nil), fxnet.num(info.pos[2], -1e7, 1e7, nil), fxnet.num(info.pos[3], -1e7, 1e7, nil)
        if x and y and z then o.pos = { x, y, z } end
    end
    local ok, h = pcall(sound.play, file, o)
    if not ok then print("[Sounds] " .. tostring(h)); return false end
    local text = type(info.subtitle) == "string" and #info.subtitle <= 80 and info.subtitle or nil
    if text then
        local found
        for _, l in ipairs(lines) do if l.text == text then found = l end end   -- (the same caption just stays up)
        if found then found.untl = clock + 3 else lines[#lines + 1] = { text = text, untl = clock + 3 } end
        show_subtitles()
    end
    for _, fn in ipairs(hooks) do pcall(fn, info.id, { file = file, pos = o.pos, subtitle = text }) end
    return true
end

fxnet.listen(CHANNEL, function(msg)
    msg.id = type(msg.id) == "string" and #msg.id < 80 and msg.id or nil
    play_here(msg)
end)

-- ---- the call mods use ------------------------------------------------------------------------------------------------
function S.play(id, opts)
    opts = opts or {}
    local def = Kind.get(id)
    if not def then print("[Sounds] no sound event called '" .. tostring(id) .. "'"); return 0 end
    local files = def.files
    local pr = range(def.pitch, 0.25, 4, 1)
    local pitch = opts.pitch or (pr[1] + (pr[2] - pr[1]) * math.random())
    local msg = {
        id = id,
        file = files[math.random(#files)],
        gain = (opts.gain or 1) * (def.gain or 1),
        pitch = pitch,
        group = def.group or "effects",
        max_distance = def.max_distance or 24,
        subtitle = def.subtitle,
        pos = opts.pos,
    }
    if not fxnet.authority() then return play_here(msg) and 1 or 0 end
    local near
    if opts.pos then near = fxnet.num(opts.near, 0, 512, (msg.max_distance or 24) + 8) end
    local names = fxnet.recipients(opts.to, opts.pos, near, opts.dimension)
    return fxnet.send(CHANNEL, names, msg)
end

return S
