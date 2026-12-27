-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- lang.lua - language support (translations)
-- ---------------------------------------------------------------------------
-- Everything players read can be translated: the engine's own menus (the languages that ship in
-- mods/base/lang/), and each game's and mod's own texts and block names (their own lang/ folders).
-- A language is a .json file of "key": "text" lines, named after its code: en_us.json, es_es.json...
--
--   lang.t(key, ...)                -- the text in the player's language, or in English, or the key
--                                      itself. Fill-ins: "%s" and "%d" in order, "%1$s" by number, or
--                                      lang.t(key, { name = "Bob" }) for "{name}".
--   lang.t_or(key, default, ...)    -- the same, but `default` (not the key) when there is no text
--   lang.has(key)                   -- is there a text for it (in the current language or English)?
--   lang.gettext(text)              -- a text exactly as a screen draws it, translated through the
--                                      "strings" section of a language file (or as it is)
--   lang.add_file("lang/es_es.json" [, code])   -- a language file of your mod, read while it loads
--   lang.add_files("lang", { "en_us", "es_es" }) -- several: lang/en_us.json, lang/es_es.json...
--   lang.add(code, { key = text, ... })         -- the same from a Lua table
--   lang.translator("mymod.")       -- a shorter lang.t that adds the front of every key
--   lang.set(code), lang.get()      -- the player's language (kept in settings.txt)
--   lang.list() -> { { code, name }, ... }      -- the languages there are
--   lang.on_change(function(code) end)          -- runs when the language changes
--   lang.open_picker()              -- the screen for choosing (also /language)
--   lang.next()                     -- the next language, round and round (for a button)
--
-- Keys: "block.<name>" and "item.<name>" give a block or item its name (shown in the hotbar and
-- inventories), "language.name" is the language's own name for the picker. Beyond that, a key is
-- yours: "mymod.greeting". Keep English in en_us.json: it's what is shown when a language lacks a text.

lang = lang or {}

local ok_json, json = pcall(require, "json")
if not ok_json then json = nil end
if rawget(engine, "read_mod_file") == nil and structure and structure.read_mod_file then engine.read_mod_file = structure.read_mod_file end

local texts = {}            -- code -> { key = text }
local fallback = "en_us"
local current = "en_us"
local listeners = {}
local warned = {}

local function code_of(file) return (file:match("([^/]+)%.json$") or file):lower() end

function lang.add(code, tbl)
    code = tostring(code):lower()
    texts[code] = texts[code] or {}
    for k, v in pairs(tbl) do
        if type(k) == "string" and type(v) == "string" then texts[code][k] = v end
    end
    -- "strings": { "English text as a screen draws it": "its translation", ... }
    if type(tbl.strings) == "table" then
        local g = texts[code].__gt or {}
        texts[code].__gt = g
        local gl = texts[code].__gtl or {}
        texts[code].__gtl = gl
        for k, v in pairs(tbl.strings) do
            if type(v) == "string" then g[k] = v; gl[k:lower()] = v end
        end
    end
end

function lang.add_file(file, code)
    if not json then error("lang.add_file: lualib/json.lua is missing", 2) end
    local text, why = engine.read_mod_file(file)
    if not text then
        -- a language a mod doesn't have is no error: only English is expected
        if code_of(file) ~= fallback then return false, why end
        error("lang.add_file: " .. tostring(why), 2)
    end
    local t, err = json.decode(text)
    if not t then error("lang.add_file " .. file .. ": " .. tostring(err), 2) end
    lang.add(code or code_of(file), t)
    return true
end

function lang.add_files(dir, codes)
    local n = 0
    for _, c in ipairs(codes) do if lang.add_file(dir .. "/" .. c .. ".json", c) then n = n + 1 end end
    return n
end

-- ---------------------------------------------------------------------------
-- Looking up and filling in
-- ---------------------------------------------------------------------------
-- Resource packs may bring their own words: lang/<code>.json in a pack beats the game's text for the same key.
local packed, packed_at = {}, nil
local function pack_texts(code)
    local at = engine.get_pack_generation and engine.get_pack_generation() or 0
    if at ~= packed_at then packed, packed_at = {}, at end
    local t = packed[code]
    if t == nil then
        t = {}
        if json and engine.get_pack_files then
            for _, text in ipairs(engine.get_pack_files("lang/" .. code .. ".json") or {}) do
                for k, v in pairs(json.decode(text) or {}) do
                    if type(k) == "string" and type(v) == "string" then t[k] = v end
                end
            end
        end
        packed[code] = t
    end
    return t
end

local function lookup(key)
    local t = texts[current]
    local v = pack_texts(current)[key] or (t and t[key])
    if v then return v end
    t = texts[fallback]
    return pack_texts(fallback)[key] or (t and t[key])
end

local function fill(s, ...)
    local n = select("#", ...)
    if n == 0 then return s end
    local first = ...
    if type(first) == "table" then
        return (s:gsub("{([%w_]+)}", function(k) local v = first[k]; if v ~= nil then return tostring(v) end end))
    end
    local args = { ... }
    local i = 0
    s = s:gsub("%%(%d*)%$?([sd])", function(pos, kind)
        local idx
        if pos ~= "" then idx = tonumber(pos) else i = i + 1; idx = i end
        local v = args[idx]
        if v == nil then return nil end
        if kind == "d" then return tostring(math.floor(tonumber(v) or 0)) end
        return tostring(v)
    end)
    return s
end

function lang.has(key) return lookup(key) ~= nil end

-- A text exactly as a screen draws it, in the player's language (the "strings" section of a language
-- file), or as it is: for screens that haven't moved their texts to keys
function lang.gettext(s)
    local t = texts[current]
    local g = t and t.__gt
    local v = g and g[s]
    if v then return v end
    -- a screen that writes a heading in capitals: the same words, in capitals
    local caps = s == s:upper() and s ~= s:lower()
    if caps and t and t.__gtl then
        v = t.__gtl[s:lower()]
        if v then
            -- capitals, accented letters of Latin-1 included (string.upper leaves them alone)
            return (v:upper():gsub("\195([\160-\190])", function(c) if c ~= "\183" then return "\195" .. string.char(c:byte() - 32) end end))
        end
    end
    t = texts[fallback]
    g = t and t.__gt
    return (g and g[s]) or s
end

function lang.t(key, ...)
    local v = lookup(key)
    if not v then
        if not warned[key] then warned[key] = true; print("[Lang] no text for '" .. tostring(key) .. "'") end
        return tostring(key)
    end
    return fill(v, ...)
end

function lang.t_or(key, default, ...)
    local v = lookup(key)
    if not v then return default end
    return fill(v, ...)
end

function lang.translator(prefix) return function(key, ...) return lang.t(prefix .. key, ...) end end

-- ---------------------------------------------------------------------------
-- Choosing
-- ---------------------------------------------------------------------------
function lang.get() return current end

function lang.list()
    local out = {}
    for code, t in pairs(texts) do out[#out + 1] = { code = code, name = t["language.name"] or code } end
    table.sort(out, function(a, b) return a.code < b.code end)
    return out
end

-- How much of the base (en_us) texts a language covers, as a whole percent
function lang.coverage(code)
    local base, t = texts["en_us"], texts[code]
    if not base or not t then return nil end
    local total, have = 0, 0
    for k in pairs(base) do
        if k:sub(1, 2) ~= "__" then
            total = total + 1
            if t[k] ~= nil then have = have + 1 end
        end
    end
    if total == 0 then return 100 end
    return math.min(100, math.floor(have * 100 / total + 0.5))
end

-- A line of text in a language (for previews): its "language.sample" text
function lang.sample(code)
    local t = texts[code]
    return t and t["language.sample"] or nil
end

function lang.on_change(fn) listeners[#listeners + 1] = fn end

-- The next language in the list (and back to the first): for a button that changes it with a click
function lang.next()
    local list = lang.list()
    for i, l in ipairs(list) do
        if l.code == current then return lang.set(list[i % #list + 1].code) end
    end
    return lang.set(list[1].code)
end

-- Block and item names: "block.<name>" / "item.<name>" texts become the names the engine shows
local original_names = {}
local function apply_names()
    if not (engine.list_blocks and engine.override_block and engine.get_block_description) then return end
    local blocks = engine.list_blocks()
    if type(blocks) ~= "table" then return end    -- (a dedicated server answers every engine call, with nothing)
    for _, name in ipairs(blocks) do
        local t = lookup("block." .. name) or lookup("item." .. name)
        if original_names[name] == nil then original_names[name] = engine.get_block_description(name) end
        local want = t or original_names[name]
        if want and want ~= "" and engine.get_block_description(name) ~= want then engine.override_block(name, { description = want }) end
    end
end

-- when the packs change, names are given again with the new pack's words
local seen_packs, pack_wait = nil, 0
local update_before = on_update
function on_update(dt, ...)
    pack_wait = pack_wait + (dt or 0)
    if pack_wait > 1 then
        pack_wait = 0
        local at = engine.get_pack_generation and engine.get_pack_generation() or 0
        if seen_packs and at ~= seen_packs then lang.set(current) end
        seen_packs = at
    end
    if update_before then return update_before(dt, ...) end
end

-- The title screen's buttons (drawn by the engine)
local function apply_title()
    if not engine.set_title_labels then return end
    engine.set_title_labels({
        singleplayer = lang.t_or("menu.singleplayer", "Singleplayer"), multiplayer = lang.t_or("menu.multiplayer", "Multiplayer"),
        settings = lang.t_or("menu.settings", "Settings"), credits = lang.t_or("menu.credits", "Credits"),
        quit = lang.t_or("menu.quit", "Exit Game"), texturepacks = lang.t_or("menu.textures", "Textures"),
        mods = lang.t_or("menu.mods", "Mods"), language = lang.t_or("menu.language", "Language"),
    })
end

function lang.set(code)
    code = tostring(code):lower()
    if not texts[code] then return false, "no language " .. code end
    current = code
    if engine.set_ui_setting then engine.set_ui_setting("language", code) end
    apply_names(); apply_title()
    for _, fn in ipairs(listeners) do pcall(fn, code) end
    return true
end

-- ---------------------------------------------------------------------------
-- The picker
-- ---------------------------------------------------------------------------
local form
lang.on_change(function() form = nil end)      -- (its title is made once)
function lang.open_picker()
    if engine.is_server and engine.is_server() then return false end
    if not form then
        local ok, kit = pcall(require, "ui_kit")
        if not ok then return false end
        form = kit.form{
            id = "lang:picker", width = 14, height = 11, title = lang.t("language.title"),
            draw = function(f)
                f:label(0, 0, lang.t("language.pick"), { size = 0.34, color = { 0.6, 0.62, 0.67 } })
                local list = lang.list()
                local y = 1.1
                for i, l in ipairs(list) do
                    if y > 8.6 then break end
                    if f:button("l" .. i, 0, y, 14, 1.1, l.name, { selected = l.code == current }) then lang.set(l.code) end
                    y = y + 1.25
                end
                if f:button("close", 4.5, 9.6, 5, 1.1, lang.t("gui.done")) then f:close() end
            end,
        }
    end
    form:open({})
    return true
end

if chat and chat.register_command then
    chat.register_command("language", "/language [code]", "Shows or changes the language")
end
local previous_command = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local cmd, rest = (text or ""):match("^/?(%S+)%s*(.*)$")
    if cmd == "language" then
        rest = rest:lower()
        if rest == "" then
            if not lang.open_picker() and reply then
                local names = {}
                for _, l in ipairs(lang.list()) do names[#names + 1] = l.code end
                reply(lang.t("language.current", current) .. " (" .. table.concat(names, ", ") .. ")")
            end
        else
            local ok, why = lang.set(rest)
            if reply then reply(ok and lang.t("language.current", texts[current]["language.name"] or current) or why) end
        end
        return true
    end
    if previous_command then return previous_command(text, player, is_operator, reply, ...) end
    return false
end

-- ---------------------------------------------------------------------------
-- The engine's own languages (mods/base/lang/): which ones ship is listed here
-- ---------------------------------------------------------------------------
lang.add_files("lang", { "en_us", "es_es", "fr_fr", "de_de", "pt_br", "en_pt" })

local saved = engine.get_ui_setting and engine.get_ui_setting("language")
if saved and texts[saved] then current = saved end

-- block names and the title screen once every mod has registered its blocks (and the saved language is known)
local done_first, since_title = false, 0
local previous_update = on_update
function on_update(dt, ...)
    if not done_first then
        done_first = true
        apply_names(); apply_title()
    end
    -- the title screen is made again when you come back to it: say its words again now and then
    since_title = since_title + dt
    if since_title > 1.5 and not (engine.is_in_game and engine.is_in_game()) then since_title = 0; apply_title() end
    if previous_update then return previous_update(dt, ...) end
end

print("[Lang] language support ready (" .. #lang.list() .. " languages, " .. current .. ")")
