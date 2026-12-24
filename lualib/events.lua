-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- events.lua - one place to listen to what happens in the game.
--
--   events.on("block_broken", function(e)
--       print(e.player .. " broke " .. e.block .. " at " .. e.x .. "," .. e.y .. "," .. e.z)
--   end)
--
-- That is all most mods need. Why use it instead of the old global hooks (function on_block_broken(...) end)?
-- Any number of mods can listen at once and nobody overwrites anybody; the names of the values are in the table (e.player,
-- e.block), so no counting arguments; and "before" events can say no.
-- The old global hooks keep working exactly as before: they are called first, then the listeners.
--
--   events.on(name, fn [, options])   -> handle        listen. options: priority, once, always, name
--   events.once(name, fn [, options]) -> handle        listen for the first one only
--   events.off(handle)                                  stop listening (or events.off(name, fn))
--   events.emit(name, fields)         -> e              make your own event happen (see "Your own events")
--   events.register(name, { description=, fields={...}, mode= })   describe an event of yours (shows up in events.list)
--   events.list([filter]) / events.describe(name) / events.handlers(name)     look at what exists
--
-- What a listener receives is ONE table, e:
--   e.event        the event's name            e.<field>   the event's values (see events.describe or the guide)
--   e:cancel(reason)    say no  (same as `return false` from your function)   - events that ask: before_block_edit, player_chat...
--   e:handle()          "I took care of it" (same as `return true`)           - events like right_click_block, chat_command
--   e.cancelled, e.handled, e.reason                  what happened so far
-- Listeners run in order: priority "first" ... "early", "normal" (the default), "late" ... "last"; then the order they were added.
-- Once somebody cancels or handles an event, the later listeners are skipped, unless they ask for options.always = true.
-- A listener that errors is reported (with the mod's name) and the rest carry on.

local registry = rawget(_G, "registry") or require("registry")

local events = {}

local PRIORITY = { first = -200, early = -100, normal = 0, late = 100, last = 200 }

-- name -> { hook = "on_x" (the old global hook), args = { names in order }, mode, description }
--   mode "notify"  : something happened, nothing to answer
--   mode "handled" : a listener can take over (e:handle() / return true)
--   mode "veto"    : a listener can refuse (e:cancel(reason) / return false); the old hook said `false[, reason]`
--   mode "chat"    : like veto, and a listener may change e.text; the old hook said `false` or the new text
--   mode "collect" : every listener adds to a list (e:add("word") / e:add({ "a", "b" }) / return a list); the old hook returned the list
local builtin = {
    update              = { hook = "on_update", args = { "dt" }, mode = "notify", description = "every frame" },
    server_start        = { hook = "on_server_start", args = {}, mode = "notify", description = "the server started (or you started hosting)" },
    server_stop         = { hook = "on_server_stop", args = {}, mode = "notify", description = "the server is stopping" },
    player_join         = { hook = "on_player_join", args = { "player", "info" }, mode = "notify", description = "someone joined; info has operator, mode, new_account" },
    player_leave        = { hook = "on_player_leave", args = { "player", "x", "y", "z" }, mode = "notify", description = "someone left" },
    player_chat         = { hook = "on_player_chat", args = { "player", "text" }, mode = "chat", description = "a chat line before everyone sees it; cancel it or change e.text" },
    chat_command        = { hook = "on_chat_command", args = { "text", "player", "is_operator", "reply" }, mode = "handled", description = "a /command was typed (e.text is the line without the slash: hello bob); e.reply(\"text\") answers; e:handle() when it was yours" },
    block_placed        = { hook = "on_block_placed", args = { "x", "y", "z", "block", "player" }, mode = "notify", description = "a player placed a block" },
    block_broken        = { hook = "on_block_broken", args = { "x", "y", "z", "block", "meta", "player" }, mode = "notify", description = "a player broke a block (it is already gone)" },
    dig_block           = { hook = "on_dig_block", args = { "x", "y", "z", "block", "item" }, mode = "handled", description = "survival digging: e:handle() when you gave the drops yourself" },
    right_click_block   = { hook = "on_right_click_block", args = { "x", "y", "z", "block", "item", "sneaking", "repeating" }, mode = "handled", description = "right click on a block with `item` in hand" },
    before_block_edit   = { hook = "can_edit_block", args = { "player", "x", "y", "z", "old_block", "new_block", "old_meta", "new_meta" }, mode = "veto", description = "a player wants to change a block (servers and LAN): cancel to refuse, with a reason" },
    player_click        = { hook = "on_player_click", args = { "button" }, mode = "handled", description = "before digging or placing; button is \"left\" or \"right\"" },
    pick_block          = { hook = "on_pick_block", args = { "x", "y", "z", "item", "meta", "block" }, mode = "handled", description = "middle mouse on a block" },
    player_drop         = { hook = "on_player_drop", args = { "item", "count" }, mode = "handled", description = "Q: handle it to stop the drop" },
    before_pick_up      = { hook = "can_pick_up_item", args = { "item", "count" }, mode = "veto", description = "cancel to stop the player picking an item up now" },
    item_picked_up      = { hook = "on_item_picked_up", args = { "player", "item", "count" }, mode = "notify", description = "a player picked a dropped item up (where the world runs)" },
    hotbar_full         = { hook = "on_hotbar_full", args = { "item", "count" }, mode = "handled", description = "a dug item did not fit; handle it if you stored it" },
    use_hoe             = { hook = "on_use_hoe", args = { "x", "y", "z", "block" }, mode = "handled", description = "right click with a hoe" },
    use_scythe          = { hook = "on_use_scythe", args = { "x", "y", "z", "block" }, mode = "handled", description = "left click with a scythe; handle it if it reaped" },
    player_harvest      = { hook = "on_player_harvest", args = { "player", "item", "x", "y", "z" }, mode = "notify", description = "a joined player harvested with a scythe (the server decides)" },
    dimension_change    = { hook = "on_dimension_change", args = { "to", "from" }, mode = "notify", description = "this game's player is now in another dimension" },
    player_change_dimension = { hook = "on_player_change_dimension", args = { "player", "from", "to" }, mode = "notify", description = "a player went to another dimension (where the world runs)" },
    mod_message         = { hook = "on_mod_message", args = { "player", "channel", "data" }, mode = "notify", description = "a player's game sent the server's mods a message" },
    server_message      = { hook = "on_server_message", args = { "channel", "data" }, mode = "notify", description = "the server's mods sent this game a message" },
    shared_changed      = { hook = "on_shared_changed", args = { "key", "value" }, mode = "notify", description = "a shared value changed (engine.set_shared)" },
    server_action       = { hook = "on_server_action", args = { "action", "a", "b" }, mode = "handled", description = "the server asks THIS game to do something to its player: action is \"kill\", \"clear\", \"damage\" or \"give\"; handle it when you did it" },
    chat_complete       = { hook = "on_chat_complete", args = { "words", "word" }, mode = "collect", description = "Tab in chat: e.words = the words before the one being typed, e.word = what is typed so far; call e:add(...) with what fits" },
    render_hud          = { hook = "render_hud", args = { "W", "H" }, mode = "notify", description = "every frame in game, to draw your own HUD pieces (e.W, e.H = the window size in pixels)" },
    creative_opened     = { hook = "on_creative_opened", args = {}, mode = "notify", description = "the creative inventory screen opened" },
    creative_closed     = { hook = "on_creative_closed", args = {}, mode = "notify", description = "the creative inventory screen closed" },
    entity_spawned      = { hook = "on_entity_spawned", args = { "id", "kind", "x", "y", "z", "reason" }, mode = "notify", description = "a mob/entity appeared (not dropped items); e.reason is \"spawn\" (entities.spawn), \"natural\" (the world spawned it) or \"loaded\" (it came back from a save); e.id, e.kind" },
    player_hpchange     = { hook = "on_player_hpchange", args = { "player", "change", "hp", "reason" }, mode = "notify", description = "the player's health changed (survival): e.change < 0 is damage, > 0 healing, e.hp the new health, e.reason a text such as \"drowned\"; runs where survival runs (singleplayer, host or the joined player's own game)" },
    player_died         = { hook = "on_player_died", args = { "player", "reason", "x", "y", "z" }, mode = "notify", description = "the player died (survival); e.reason is the death message text" },
    player_respawned    = { hook = "on_player_respawned", args = { "player", "x", "y", "z" }, mode = "notify", description = "the player came back after dying" },
    entity_hurt         = { hook = "on_entity_hurt", args = { "id", "kind", "amount", "attacker" }, mode = "notify", description = "an entity took damage (a punch or entity:damage); e.attacker is a player name or \"\"; it may die right after (entity_died)" },
    entity_died         = { hook = "on_entity_died", args = { "id", "kind", "killer", "x", "y", "z" }, mode = "notify", description = "an entity died and its drops fell (it is already gone); e.killer is a player name or \"\"" },
    block_changed       = { hook = "on_block_changed", args = { "x", "y", "z", "old", "new", "old_meta", "new_meta" }, mode = "notify", description = "ANY block changed (by a player, a mod or the world) - the block update queue, so it runs a tick later, in order; for one kind of block use its on_neighbor_change / on_state_change instead" },
    block_tick          = { hook = "on_block_tick", args = { "x", "y", "z", "block" }, mode = "notify", description = "a scheduled tick (engine.schedule_tick) is running for this block, after the block's own on_scheduled_tick" },
    item_crafted        = { hook = "on_item_crafted", args = { "player", "item", "count", "recipe" }, mode = "notify", description = "somebody took a crafting result (survival screens); e.recipe is the recipe id when it has one" },
    game_mode           = { hook = "on_game_mode", args = { "mode", "is_operator" }, mode = "notify", description = "the server set your game mode (nil = you left the server)" },
}
events.builtin = builtin

local declared = {}        -- custom events described with events.register
local listeners = {}       -- event -> list of { fn, priority, seq, owner, source, once, always, name, event }
local seq = 0
local legacy = {}          -- event -> list of old-style global functions found when everything finished loading
local installed = {}       -- event -> the dispatcher function put in the global
local dispatchers = {}     -- dispatcher function -> true
local ready = false        -- true once all mods have run
local errors = {}          -- handler -> times reported

local function warn(text) print("[Events] " .. text) end

local function names_for_suggest()
    local pool = {}
    for n in pairs(builtin) do pool[n] = true end
    for n in pairs(declared) do pool[n] = true end
    return pool
end

local function known(name) return builtin[name] ~= nil or declared[name] ~= nil end

-- ---- the table a listener gets ---------------------------------------------------------------------------------------------------
local E = {}
-- e.who: the player object (lualib/players.lua) of e.player, made when first asked for
E.__index = function(t, k)
    local v = E[k]
    if v ~= nil then return v end
    if k == "who" then
        local name = rawget(t, "player")
        if type(name) == "string" and name ~= "" then
            local ok, players = pcall(require, "players")
            if ok then local p = players.get(name); rawset(t, "who", p); return p end
        end
    end
end
function E:cancel(reason)
    self.cancelled = true
    if reason ~= nil then self.reason = reason end
end
function E:handle() self.handled = true end
-- "collect" events (chat_complete): e:add("word") or e:add({ "a", "b" }); e.results is the list so far
function E:add(v)
    local out = self.results
    if not out then out = {}; self.results = out end
    if type(v) == "table" then for _, x in ipairs(v) do out[#out + 1] = x end
    elseif v ~= nil then out[#out + 1] = v end
end

local function make_event(name, spec, fields)
    local e = setmetatable({ event = name, cancelled = false, handled = false }, E)
    for k, v in pairs(fields or {}) do e[k] = v end
    if e.x ~= nil and e.y ~= nil and e.z ~= nil and e.pos == nil then e.pos = { x = e.x, y = e.y, z = e.z } end
    return e
end

-- ---- listening -------------------------------------------------------------------------------------------------------------------------
local install, uninstall_if_unused

local function check_name(name, where)
    if type(name) ~= "string" or name == "" then error("[Events] " .. where .. "(name, fn): name must be a string", 3) end
    if known(name) then return end
    if name:find(":", 1, true) then return end                 -- somebody's own event: fine to listen before it exists
    local near = registry.suggest(name, names_for_suggest(), 3)
    local msg = "[Events] unknown event '" .. name .. "'"
    if #near > 0 then msg = msg .. " - did you mean " .. table.concat(near, ", ") .. "?" end
    msg = msg .. " (events of mods have a namespace: \"mymod:thing\"; events.list() shows the built-in ones)"
    error(msg, 3)
end

function events.on(name, fn, options)
    check_name(name, "events.on")
    if type(fn) ~= "function" then error("[Events] events.on('" .. name .. "', fn): fn must be a function", 2) end
    options = options or {}
    local prio = options.priority or "normal"
    if type(prio) == "string" then
        if PRIORITY[prio] == nil then error("[Events] priority must be first, early, normal, late, last or a number, got '" .. prio .. "'", 2) end
        prio = PRIORITY[prio]
    end
    local owner, layer = registry.who()
    seq = seq + 1
    local h = { fn = fn, priority = prio, seq = seq, owner = owner, layer = layer, source = registry.caller_source(),
                once = options.once, always = options.always, name = options.name, event = name }
    listeners[name] = listeners[name] or {}
    table.insert(listeners[name], h)
    table.sort(listeners[name], function(a, b)
        if a.priority ~= b.priority then return a.priority < b.priority end
        return a.seq < b.seq
    end)
    if builtin[name] and ready then install(name) end
    return h
end

function events.once(name, fn, options)
    options = options or {}
    local o = {}
    for k, v in pairs(options) do o[k] = v end
    o.once = true
    return events.on(name, fn, o)
end

-- events.off(handle)   or   events.off("name", fn)
function events.off(a, b)
    local list, h
    if type(a) == "table" then h = a; list = listeners[a.event]
    else
        list = listeners[a]
        if list then for _, x in ipairs(list) do if x.fn == b then h = x break end end end
    end
    if not list or not h then return false end
    for i, x in ipairs(list) do
        if x == h then table.remove(list, i) return true end
    end
    return false
end

-- ---- making events happen -------------------------------------------------------------------------------------------------------------
local function report(h, err)
    local key = h
    errors[key] = (errors[key] or 0) + 1
    if errors[key] <= 3 then
        warn("a listener of '" .. h.event .. "' from mod '" .. tostring(h.owner) .. "' (" .. tostring(h.source) .. ") failed: " .. tostring(err)
             .. (errors[key] == 3 and " (further errors from it are hidden)" or ""))
    end
end

local function run_listeners(name, e)
    local list = listeners[name]
    if not list or #list == 0 then return end
    -- `return false` means "no" only for events that ask a question (veto, chat). In an event you may take over
    -- (a /command, a right click) it just means "not mine": the next listener gets its turn, like the old hooks.
    local kind = (builtin[name] or declared[name] or {}).mode
    local asks = kind == "veto" or kind == "chat"
    local copy = {}
    for i, h in ipairs(list) do copy[i] = h end
    for _, h in ipairs(copy) do
        if not ((e.cancelled or e.handled) and not h.always) then
            if h.once then events.off(h) end
            local ok, r = pcall(h.fn, e)
            if not ok then report(h, r)
            elseif r == false then if asks then e:cancel() end
            elseif r == true then e:handle()
            elseif kind == "collect" and type(r) == "table" then e:add(r) end
        end
    end
end

-- events.emit("mymod:boom", { x = 1, y = 2, z = 3, power = 4 }) -> e   (e.cancelled / e.handled say what listeners decided)
function events.emit(name, fields)
    check_name(name, "events.emit")
    local e = make_event(name, builtin[name], fields)
    run_listeners(name, e)
    return e
end

function events.register(name, spec)
    if type(name) ~= "string" or not name:find(":", 1, true) then
        error("[Events] events.register('" .. tostring(name) .. "'): your own events need a namespace, like \"mymod:boom\"", 2)
    end
    spec = spec or {}
    declared[name] = { description = spec.description or "", fields = spec.fields or {}, mode = spec.mode or "notify",
                       owner = (registry.who()) }
end

-- ---- the old global hooks ----------------------------------------------------------------------------------------------------------------
-- When the engine calls on_block_broken(...) the dispatcher below runs the old-style function(s) a mod defined, then the listeners.
local function result_of(spec, e)
    local mode = spec.mode
    if mode == "handled" then return (e.handled or e.cancelled) and true or nil end
    if mode == "veto" then
        if e.cancelled then return false, e.reason end
        return nil
    end
    if mode == "collect" then return e.results or {} end
    if mode == "chat" then
        if e.cancelled then return false end
        if e.text ~= e._original_text then return e.text end
        return nil
    end
    return nil
end

local function absorb_legacy(spec, e, ...)
    local r1, r2 = ...
    local mode = spec.mode
    if mode == "handled" then if r1 then e:handle() end
    elseif mode == "veto" then if r1 == false then e:cancel(r2) end
    elseif mode == "collect" then if type(r1) == "table" then e:add(r1) end
    elseif mode == "chat" then
        if r1 == false then e:cancel()
        elseif type(r1) == "string" then e.text = r1 end
    end
end

local function make_dispatcher(name, spec)
    local nargs = #spec.args
    return function(...)
        local args = { ... }
        local fields = {}
        for i, key in ipairs(spec.args) do fields[key] = args[i] end
        local e = make_event(name, spec, fields)
        e._original_text = e.text
        if name == "chat_command" then e.reply = args[4] end
        for _, fn in ipairs(legacy[name] or {}) do
            if not (e.cancelled or e.handled) then
                local res = table.pack(pcall(fn, ...))
                if res[1] then absorb_legacy(spec, e, table.unpack(res, 2, res.n))
                else warn("the old hook " .. spec.hook .. " failed: " .. tostring(res[2])) end
            end
        end
        run_listeners(name, e)
        return result_of(spec, e)
    end
end

install = function(name)
    local spec = builtin[name]
    if not spec or installed[name] then return end
    local current = rawget(_G, spec.hook)
    if type(current) == "function" and not dispatchers[current] then
        legacy[name] = legacy[name] or {}
        table.insert(legacy[name], current)
    end
    local d = make_dispatcher(name, spec)
    dispatchers[d] = true
    installed[name] = d
    rawset(_G, spec.hook, d)
end

-- Something defined a global hook after the dispatcher went in (a mod loaded later, a reload): pick it up again.
function events.rebind()
    for name, d in pairs(installed) do
        local spec = builtin[name]
        local current = rawget(_G, spec.hook)
        if current ~= d then
            installed[name] = nil
            install(name)
        end
    end
end

-- once everything has loaded: put dispatchers in for every event somebody listens to (nothing is changed for events nobody uses,
-- so a game without listeners pays nothing)
registry.on_mods_loaded(function()
    ready = true
    for name in pairs(builtin) do
        if (listeners[name] and #listeners[name] > 0) then install(name) end
    end
end)

-- ---- looking ---------------------------------------------------------------------------------------------------------------------------------
function events.describe(name)
    local b, d = builtin[name], declared[name]
    local s = b or d
    if not s then return nil end
    return { name = name, description = s.description, mode = s.mode,
             fields = b and (function() local t = {} for i, v in ipairs(b.args) do t[i] = v end return t end)() or d.fields,
             old_hook = b and b.hook or nil, builtin = b ~= nil }
end

function events.list(filter)
    local out = {}
    for n in pairs(builtin) do out[#out + 1] = n end
    for n in pairs(declared) do out[#out + 1] = n end
    table.sort(out)
    if filter then
        local keep = {}
        for _, n in ipairs(out) do if n:find(filter, 1, true) then keep[#keep + 1] = n end end
        out = keep
    end
    return out
end

-- who listens, in the order they run: { { owner, source, priority } ... }
function events.handlers(name)
    local out = {}
    for _, h in ipairs(listeners[name] or {}) do
        out[#out + 1] = { owner = h.owner, layer = h.layer, source = h.source, priority = h.priority, name = h.name }
    end
    return out
end

function events.explain_text(name)
    local d = events.describe(name)
    if not d then return "no event named '" .. tostring(name) .. "'" end
    local lines = { name .. " - " .. d.description .. " [" .. d.mode .. "]",
                    "  gives: " .. (#d.fields > 0 and table.concat(d.fields, ", ") or "(nothing)") }
    if d.old_hook then lines[#lines + 1] = "  old global hook: " .. d.old_hook end
    local hs = events.handlers(name)
    if #hs == 0 then lines[#lines + 1] = "  nobody listens"
    else for _, h in ipairs(hs) do lines[#lines + 1] = "  listener: " .. tostring(h.owner) .. " (" .. tostring(h.source) .. ")" end end
    return table.concat(lines, "\n")
end

_G.events = events
return events
