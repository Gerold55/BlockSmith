-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- narrator.lua: one place for everything that is read aloud (accessibility). Part of the base mod.
--
-- The engine can speak text with the computer's own voice (engine.tts_*, Narrator.h). It knows
-- nothing about menus or chat. This library does: every screen, widget, chat line and game event
-- sends its words HERE, and the player's accessibility settings (Settings > Accessibility) decide
-- whether they are spoken, how fast and how loud.
--
--   narrator.say(text [, opts])      speak (or queue) a line.
--       opts.category   "ui" (menus, widgets), "chat", "event" (things that happen in the game),
--                       "system" (the game itself), or a category you registered. Default "event".
--       opts.interrupt  true: cut off what is being said (default: only for "ui")
--       opts.id         a name for this line: the same id again within 0.6 s is dropped (no stutter)
--       opts.force      speak even if the narrator is off (a "test voice" button)
--   narrator.say_t(key, ...)         the same with a translated text (lang.t_or(key, key, ...))
--   narrator.hover(id, text)         what is under the mouse: said when `id` changes, so calling it every
--                                    frame is fine. narrator.focus(text) is for keyboard selection.
--   narrator.stop()                  silence
--   narrator.on_speak(fn(text, ctx)) a hook before a line is spoken: return false to drop it, or a new text
--   narrator.register_category(name, { group = "ui" | "chat" | "events", label = "..." })
--   narrator.enabled() / available() / mode() / rate() / volume() / voice()   the player's settings
--   narrator.last() / narrator.repeat_last()   the last thing said (Ctrl+Shift+B repeats it)
--
-- The settings belong to the player (Settings > Accessibility, Ctrl+B toggles): a mod reads them
-- and speaks, it doesn't change them.
--   enabled   on / off
--   mode      "all" | "ui" (menus and what you point at) | "chat" | "events" (game events and system messages)
--   rate      -10 (slow) .. 10 (fast)       volume  0 .. 100       voice  a voice name ("" = the default)
--
-- Texts can carry colour codes ({gold}, {#ff8800}, {b}, {/b}, {n}); they are stripped before speaking.

narrator = narrator or {}
local N = narrator

local GROUP_OF = { ui = "ui", chat = "chat", event = "events", system = "events" }
local DEFAULTS = { enabled = "0", mode = "all", rate = "0", volume = "100", voice = "" }
local MODES = { all = true, ui = true, chat = true, events = true }

local listeners = {}
local history = {}              -- the last lines said (newest last)
local last_id, last_id_time = nil, -10
local clock = 0                 -- seconds, counted in on_update

-- ---------------------------------------------------------------------------
-- Settings (settings.txt, ui_narrator...)
-- ---------------------------------------------------------------------------
local function setting(key)
    local v = engine.get_ui_setting and engine.get_ui_setting("narrator" .. (key == "enabled" and "" or ("_" .. key)))
    if v == nil or v == "" then v = DEFAULTS[key] end
    return v
end
local function store(key, value)
    if engine.set_ui_setting then engine.set_ui_setting("narrator" .. (key == "enabled" and "" or ("_" .. key)), tostring(value)) end
end

function N.available() return engine.tts_available ~= nil and engine.tts_available() == true end
function N.enabled() return N.available() and setting("enabled") == "1" end
function N.mode() local m = setting("mode"); return MODES[m] and m or "all" end
function N.rate() return math.max(-10, math.min(10, tonumber(setting("rate")) or 0)) end
function N.volume() return math.max(0, math.min(100, tonumber(setting("volume")) or 100)) end
function N.voice() return setting("voice") end
function N.voices() return (engine.tts_voices and engine.tts_voices()) or {} end

-- Applies the player's rate, volume and voice to the engine's voice
local function apply()
    if engine.tts_set_rate then engine.tts_set_rate(N.rate()) end
    if engine.tts_set_volume then engine.tts_set_volume(N.volume()) end
    if engine.tts_set_voice then engine.tts_set_voice(N.voice()) end
end

-- The Settings screen's way to change them (the player's own choices; mods shouldn't call this)
function N.player_set(key, value)
    if DEFAULTS[key] == nil then return false, "no such narrator setting: " .. tostring(key) end
    if key == "enabled" then value = (value == true or value == 1 or value == "1") and "1" or "0"
    elseif key == "mode" and not MODES[value] then return false, "narrator mode must be all, ui, chat or events"
    elseif key == "rate" then value = math.max(-10, math.min(10, math.floor(tonumber(value) or 0)))
    elseif key == "volume" then value = math.max(0, math.min(100, math.floor(tonumber(value) or 100))) end
    store(key, value)
    apply()
    if key == "enabled" and value == "0" and engine.tts_stop then engine.tts_stop() end
    return true
end

-- What the Settings screen needs to draw the narrator's controls
function N.settings()
    return { enabled = setting("enabled") == "1", mode = N.mode(), rate = N.rate(), volume = N.volume(),
             voice = N.voice(), available = N.available(), backend = engine.tts_backend and engine.tts_backend() or "" }
end

-- ---------------------------------------------------------------------------
-- Categories
-- ---------------------------------------------------------------------------
function N.register_category(name, def)
    assert(type(name) == "string" and name ~= "", "narrator.register_category(name, { group = ... })")
    local g = def and def.group or "events"
    assert(g == "ui" or g == "chat" or g == "events", "group must be ui, chat or events")
    GROUP_OF[name] = g
end

local function allowed_by_mode(category)
    local mode = N.mode()
    if mode == "all" then return true end
    return (GROUP_OF[category] or "events") == mode
end

-- ---------------------------------------------------------------------------
-- Speaking
-- ---------------------------------------------------------------------------
-- {colour} tags, § codes and other markup are not words
local function plain(text)
    text = tostring(text or "")
    text = text:gsub("{/?[%w#]+}", " "):gsub("\194\167.", ""):gsub("[%c]", " ")
    text = text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return text
end

function N.say(text, opts)
    opts = opts or {}
    local category = opts.category or "event"
    text = plain(text)
    if text == "" then return false end
    if not opts.force and not (N.enabled() and allowed_by_mode(category)) then return false end
    if opts.id then
        if opts.id == last_id and clock - last_id_time < 0.6 then return false end
        last_id, last_id_time = opts.id, clock
    end
    local ctx = { category = category, interrupt = opts.interrupt, id = opts.id }
    for _, fn in ipairs(listeners) do
        local ok, res = pcall(fn, text, ctx)
        if not ok then print("[Narrator] on_speak: " .. tostring(res))
        elseif res == false then return false
        elseif type(res) == "string" then text = plain(res); if text == "" then return false end end
    end
    history[#history + 1] = text
    if #history > 30 then table.remove(history, 1) end
    if not (engine.tts_speak and N.available()) then return false end
    apply()
    local interrupt = opts.interrupt
    if interrupt == nil then interrupt = (category == "ui") end
    return engine.tts_speak(text, interrupt)
end

-- The texts of this library (the player's language where there is one)
local DEFAULT_TEXT = {
    ["narrator.on"] = "Narrator on", ["narrator.off"] = "Narrator off",
    ["narrator.low_health"] = "Low health: %s", ["narrator.died"] = "You died. %s",
    ["narrator.respawned"] = "Respawned", ["narrator.game_mode"] = "Game mode: %s",
    ["narrator.test"] = "This is the narrator voice.",
    ["narrator.w_button"] = "button", ["narrator.w_tab"] = "tab", ["narrator.w_on"] = "on", ["narrator.w_off"] = "off",
    ["narrator.w_selected"] = "selected", ["narrator.w_field"] = "text field",
}
local function tr(key, ...)
    if lang and lang.has and lang.has(key) then return lang.t(key, ...) end
    local text = DEFAULT_TEXT[key] or key
    if select("#", ...) == 0 then return (text:gsub("%%s", "")) end
    local ok, out = pcall(string.format, text, ...)
    return ok and out or text
end
N.tr = tr
-- a short word screens use ("button", "tab"...) in the player's language
function N.word(name) return tr("narrator.w_" .. name) end

function N.say_t(key, ...)
    local args = { ... }
    local opts
    if type(args[#args]) == "table" then opts = table.remove(args) end        -- (a last table is the options)
    return N.say(tr(key, table.unpack(args)), opts)
end

function N.stop() if engine.tts_stop then engine.tts_stop() end end
function N.on_speak(fn) listeners[#listeners + 1] = fn end
function N.last() return history[#history] end
function N.repeat_last()
    local t = history[#history]
    if t then return N.say(t, { category = "ui", interrupt = true }) end
    return false
end

-- Screens and widgets: what is under the mouse or has the keyboard focus
local hover_id, hover_age = nil, 0
function N.hover(id, text)
    hover_age = 0
    if id == hover_id then return end
    hover_id = id
    if text and text ~= "" then N.say(text, { category = "ui", interrupt = true }) end
end
function N.focus(text, id)
    if id then hover_id = id; hover_age = 0 end
    return N.say(text, { category = "ui", interrupt = true })
end

-- ---------------------------------------------------------------------------
-- Hooks: Ctrl+B, the title screen, chat, and some game events
-- ---------------------------------------------------------------------------
local function toggle()
    if not N.available() then
        -- (nothing to say it with: show why in chat)
        if chat and chat.send then pcall(chat.send, "Narrator: this computer has no speech voice.") end
        return
    end
    local on = not (setting("enabled") == "1")
    N.player_set("enabled", on)
    if on then N.say(tr("narrator.on"), { force = true, category = "ui", interrupt = true })
    elseif engine.tts_speak then
        engine.tts_speak(tr("narrator.off"), true)        -- (said before it goes quiet)
    end
end
N.toggle = toggle

local previous_narrator_key = on_narrator_key
function on_narrator_key(key, mods, ...)
    if mods and (mods & 1) ~= 0 then       -- Ctrl+Shift+B: say the last line again
        N.repeat_last()
        return true
    end
    toggle()
    return true
end

-- the title screen's buttons (drawn by the engine)
local previous_title_hover = on_title_hover
function on_title_hover(id, label, ...)
    N.hover("title:" .. tostring(id), label)
    if previous_title_hover then return previous_title_hover(id, label, ...) end
end

-- every line of chat (and system messages) this game shows
local previous_chat_message = on_chat_message
function on_chat_message(text, ...)
    N.say(text, { category = "chat", interrupt = false })
    if previous_chat_message then return previous_chat_message(text, ...) end
end

local registered_survival = false
local previous_update = on_update
local started = false
function on_update(dt, ...)
    clock = clock + dt
    if not started then started = true; apply() end
    hover_age = hover_age + dt
    if hover_age > 0.35 then hover_id = nil end        -- (pointing at it again says it again)
    -- game events: the survival mod's damage and death, when there is one
    if not registered_survival and survival and survival.on_damage then
        registered_survival = true
        survival.on_damage(function(amount, reason)
            if survival.get_hp and survival.get_hp() <= 6 then
                N.say_t("narrator.low_health", tostring(math.floor(survival.get_hp() / 2 + 0.5)) .. " hearts", { category = "event", id = "low_health" })
            end
        end)
        if survival.on_death then
            survival.on_death(function(reason) N.say_t("narrator.died", tostring(reason or ""), { category = "event", interrupt = true }) end)
        end
        if survival.on_respawn then
            survival.on_respawn(function() N.say_t("narrator.respawned", { category = "event" }) end)
        end
    end
    if previous_update then return previous_update(dt, ...) end
end

local previous_mode = on_game_mode
function on_game_mode(mode, ...)
    if mode then N.say_t("narrator.game_mode", mode, { category = "event" }) end
    if previous_mode then return previous_mode(mode, ...) end
end

print("[Narrator] ready" .. (N.available() and (" (" .. (engine.tts_backend and engine.tts_backend() or "?") .. ")") or " (no voice on this computer)"))
