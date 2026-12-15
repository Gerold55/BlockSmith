-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Experience (Craft & Ruin survival): points, levels and the bar above the hotbar, with Minecraft's level curve.
--
--   * EARN   breaking coal, diamond, emerald or lapis/redstone ore, and killing animals (1-3) or anything that hits back (5).
--            Mods: survival.xp.give(player, n) from the world's side (works on a server: the player's game is told), or
--            survival.xp.add(n) in the player's own game; survival.xp.register_block(name, lo, hi) for your own ores;
--            put  xp = 6  (or { 3, 8 }) in an entity's definition for its kill.
--   * LEVELS the same curve as Minecraft: 2L+7 points to leave level L up to 15, then 5L-38 up to 30, then 9L-158.
--   * KEEP   saved with the world in singleplayer, and by the server for joined players (lualib/playerdata.lua).
--            You lose it when you die unless the world keeps your inventory.
--
--   survival.xp.points() total points   level()   progress() 0..1 into the next level   next_cost() points the level needs
--   survival.xp.add(n [, reason])  set_level(l)  set_points(p)  take_levels(n) -> true, or false when you have fewer
--   survival.xp.total_for(level) points needed to REACH a level     survival.xp.level_for(points)
--   survival.xp.give(player, n [, reason])   survival.xp.register_block(name, lo, hi)   survival.xp.block_xp
--   survival.xp.on_gain(fn(n, reason))   survival.xp.on_level(fn(level, old_level))
-- Docs: docs/guides/xp.md.  Test: mods/survival/tests/xp_test.lua

survival = survival or {}
local X = survival.xp or {}
survival.xp = X
-- XP is switched OFF for now (the game does not use it): nothing is earned and the bar is not drawn. Turn it back on with
-- survival.xp_enabled = true  (before this file loads) or  survival.xp.enabled = true  (any time). Points, levels and the API are unchanged.
X.enabled = survival.xp_enabled == true

local points = 0
local gain_cbs, level_cbs = {}, {}
local ready = false
X.block_xp = X.block_xp or { ore_coal = { 0, 2 }, ore_diamond = { 3, 7 }, ore_emerald = { 3, 7 }, ore_lapis = { 2, 5 }, ore_redstone = { 1, 5 } }
X.MAX_POINTS = 1000000

-- ---------------------------------------------------------------------------
-- The curve
-- ---------------------------------------------------------------------------
local function cost(level)                       -- points to go from `level` to the next
    if level <= 15 then return 2 * level + 7 elseif level <= 30 then return 5 * level - 38 end
    return 9 * level - 158
end
function X.next_cost_at(level) return cost(level) end
function X.total_for(level)
    local sum = 0
    for l = 0, math.max(0, math.floor(level)) - 1 do sum = sum + cost(l) end
    return sum
end
function X.level_for(p)
    local l, left = 0, math.max(0, p)
    while left >= cost(l) and l < 10000 do left = left - cost(l); l = l + 1 end
    return l
end

function X.points() return points end
function X.level() return X.level_for(points) end
function X.next_cost() return cost(X.level()) end
function X.progress()
    local l = X.level()
    return (points - X.total_for(l)) / cost(l)
end

-- ---------------------------------------------------------------------------
-- Saving: the world's storage (singleplayer, host) and lualib/playerdata.lua (a joined game, kept by the server)
-- ---------------------------------------------------------------------------
local function save() if engine.set_storage then engine.set_storage("survival:xp", tostring(points)) end end
function X.load()
    points = math.max(0, math.min(X.MAX_POINTS, math.floor(tonumber(engine.get_storage and engine.get_storage("survival:xp")) or 0)))
    ready = true
end
function X.is_ready() return ready end

local function changed(old_level)
    save()
    local pd = rawget(_G, "playerdata")
    if pd and pd.touch then pd.touch("survival:xp") end
    local l = X.level()
    if l ~= old_level then for _, fn in ipairs(level_cbs) do pcall(fn, l, old_level) end end
end

function X.set_points(p)
    local old = X.level()
    points = math.max(0, math.min(X.MAX_POINTS, math.floor(tonumber(p) or 0)))
    changed(old)
end
function X.set_level(l) X.set_points(X.total_for(l)) end
function X.add(n, reason)
    n = math.floor(tonumber(n) or 0)
    if n == 0 then return end
    local old = X.level()
    points = math.max(0, math.min(X.MAX_POINTS, points + n))
    if n > 0 then for _, fn in ipairs(gain_cbs) do pcall(fn, n, reason) end end
    changed(old)
end
function X.take_levels(n)
    n = math.floor(tonumber(n) or 0)
    local l = X.level()
    if n <= 0 or l < n then return false end
    local old = l
    -- like Minecraft: the levels go, the progress into the next one stays
    local into = points - X.total_for(l)
    points = X.total_for(l - n) + math.min(into, cost(l - n) - 1)
    changed(old)
    return true
end
function X.on_gain(fn) gain_cbs[#gain_cbs + 1] = fn end
function X.on_level(fn) level_cbs[#level_cbs + 1] = fn end

-- ---------------------------------------------------------------------------
-- Earning: from the world's side. The player's game is told by a message when the world is somewhere else.
-- ---------------------------------------------------------------------------
local function is_server() return engine.is_server and engine.is_server() end
local function local_name() return engine.get_player_name and engine.get_player_name() or nil end
local function survival_player(player)
    local mode
    if is_server() or (player and player ~= local_name()) then mode = engine.get_player_mode and engine.get_player_mode(player)
    else mode = engine.is_creative and (engine.is_creative() and "creative" or "survival") end
    return mode ~= "creative"
end

function X.give(player, n, reason)
    if not X.enabled then return false end
    n = math.floor(tonumber(n) or 0)
    if n <= 0 then return false end
    if player == nil or player == "" or player == "*" then player = local_name() end
    if not player or not survival_player(player) then return false end
    if not is_server() and player == local_name() then X.add(n, reason); return true end
    if engine.send_to_player then return engine.send_to_player(player, "survival:xp", tostring(n)) end
    return false
end

local function roll(lo, hi) if hi <= lo then return lo end return lo + math.floor(math.random() * (hi - lo + 1)) end
function X.register_block(name, lo, hi) X.block_xp[name] = { lo or 0, hi or lo or 0 } end

local prev_broken = _G.on_block_broken
_G.on_block_broken = function(x, y, z, block, meta, player, ...)
    local r = X.block_xp[block]
    if r and player and player ~= "" and (not engine.is_authority or engine.is_authority()) then
        local n = roll(r[1], r[2])
        if n > 0 then X.give(player, n, "mining") end
    end
    if prev_broken then return prev_broken(x, y, z, block, meta, player, ...) end
end

-- what a kill is worth: xp = n or { lo, hi } in the entity's definition; else 5 for anything that hits back (damage = n), 1-3 for the rest
function X.kill_xp(etype)
    local defs = rawget(_G, "entities") and entities._defs
    local d = defs and defs[etype]
    local v = d and d.xp
    if type(v) == "number" then return math.floor(v) end
    if type(v) == "table" then return roll(v[1] or 0, v[2] or v[1] or 0) end
    if d and (d.damage or 0) > 0 then return 5 end
    return roll(1, 3)
end
local prev_died = _G.on_entity_died
_G.on_entity_died = function(id, etype, killer, ...)
    if killer and killer ~= "" and (not engine.is_authority or engine.is_authority()) then
        local ok, n = pcall(X.kill_xp, etype)
        if ok and n and n > 0 then X.give(killer, n, "kill") end
    end
    if prev_died then return prev_died(id, etype, killer, ...) end
end

-- the world told this game's player
local prev_srv = _G.on_server_message
_G.on_server_message = function(channel, data, ...)
    if channel == "survival:xp" then
        local n = math.floor(tonumber(data) or 0)
        if n >= 1 and n <= 500 then X.add(n, "server") end         -- (one award is never more than a few dozen: a sanity limit)
        return
    end
    if prev_srv then return prev_srv(channel, data, ...) end
end

-- Kept on a server between visits (the survival mod's own storage does it in singleplayer)
do
    local pd = rawget(_G, "playerdata")
    if not pd then local ok, lib = pcall(require, "playerdata"); pd = ok and lib or nil end
    if pd and pd.register and not is_server() then
        pd.register("survival:xp", {
            ready = function() return ready end,
            save = function() return tostring(points) end,
            load = function(text) X.set_points(tonumber(text) or 0) end,
        })
    end
end

-- ---------------------------------------------------------------------------
-- The bar above the hotbar and the level number (called by survival's HUD)
-- ---------------------------------------------------------------------------
-- x, y, w: the hotbar's left, top and width; size: the icon size. Returns how far the other rows should rise (0 when nothing is drawn).
function X.draw(x, y, w, size)
    if not X.enabled then return 0 end
    if not ui or not ui.draw_rect then return 0 end
    local barH = math.max(3, math.floor(size * 0.22))
    local by = y - barH - math.floor(size * 0.1)
    ui.draw_rect(x, by, w, barH, 0.05, 0.05, 0.05, 0.75)
    local p = X.progress()
    if p > 0 then ui.draw_rect(x, by, w * p, barH, 0.5, 0.9, 0.2, 0.95) end
    ui.draw_rect(x, by, w, 1, 0.0, 0.0, 0.0, 0.35)
    return barH + math.floor(size * 0.1) + math.floor(size * 0.12)
end
-- the number: centred above the bar, in the row of the hearts
function X.draw_level(cx, y, size)
    if not X.enabled then return end
    local l = X.level()
    if l <= 0 or not ui or not ui.draw_text then return end
    local text, scale = tostring(l), math.max(0.4, size / 24)
    local tw = ui.text_width and ui.text_width(text, scale) or (#text * size * 0.3)
    local tx = cx - tw / 2
    for _, o in ipairs({ { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 } }) do ui.draw_text(text, tx + o[1], y + o[2], scale, 0, 0, 0) end
    ui.draw_text(text, tx, y, scale, 0.5, 1.0, 0.2)
end

-- /xp  (shows)   /xp add <n> [levels]   /xp set <n> [levels]   (singleplayer and hosts only: a server's players cannot give themselves levels)
if chat and chat.register_command then
    chat.register_command("xp", "/xp [add|set <n> [levels]]", "Shows your experience; add or set it (singleplayer)")
    local events = rawget(_G, "events") or require("events")
    events.on("chat_command", function(e)
        local cmd, rest = e.text:match("^(%S+)%s*(.*)")
        if cmd ~= "xp" then return false end
        if is_server() then return false end
        local say = e.reply or function(t) chat.send(t, 0.75, 0.85, 1) end
        local sub, n, unit = rest:match("^(%a+)%s+(%-?%d+)%s*(%a*)")
        if not sub then
            say(string.format("Level %d, %d points (%d%% to level %d)", X.level(), points, math.floor(X.progress() * 100), X.level() + 1))
            return true
        end
        if engine.is_authority and not engine.is_authority() then say("You cannot change your experience on a server."); return true end
        n = tonumber(n)
        local levels = unit:sub(1, 1):lower() == "l"
        if sub == "add" then
            if levels then X.set_level(math.max(0, X.level() + n)) else X.add(n, "command") end
        elseif sub == "set" then
            if levels then X.set_level(math.max(0, n)) else X.set_points(math.max(0, n)) end
        else say("Use /xp, /xp add <n> [levels] or /xp set <n> [levels]"); return true end
        say(string.format("Level %d, %d points", X.level(), points))
        return true
    end)
end

return X
