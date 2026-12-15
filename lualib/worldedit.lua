-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- worldedit.lua - build big things fast: select a box, fill it, copy it, paste it turned, undo it. Chat commands for builders, a Lua API
-- for mods (adventure-map tools, a build wand item, a construction-site mod).
--
--   Type commands with TWO slashes ("//set stone"), so they never clash with other mods' /commands. Operators only by default (worldedit.config).
--   Select two corners, then:
--     //pos1  //pos2                 the corners = where you stand  (or  //pos1 x y z)         //size    how big the selection is
--     //set <block>                 fill the selection              //replace <from> <to>      //walls <block>      //hollow <block>
--     //sphere <radius> <block> [hollow]    around pos1            //cylinder <x|y|z> <length> <radius> <block> [hollow]
--     //copy  //cut  //paste [airskip]         the clipboard keeps where you stood: paste puts it down relative to where you stand now
--     //rotate <90|180|270>  //flip <x|y|z>   turn or mirror the clipboard           //move <direction> <n>    //stack <direction> <n>
--     //undo [n]  //redo [n]                  your last edits (the last 20)
--     //save <name>  //load <name>  //schems  //delschem <name>      the clipboard as a named schematic, kept with the world
--     //wedit                      the list.
--   Directions: up, down, north, south, east, west (north = -z, east = +x) or "here"/"me" meaning the way you look.
--
--   For mods:
--     worldedit.set_pos(player, 1|2, x, y, z)     worldedit.get_pos(player, 1|2)      worldedit.region(player) -> min, max | nil, why
--     worldedit.set(player, block)  .replace(player, from, to)  .walls  .hollow  .sphere(player, x, y, z, r, block [, hollow])
--     worldedit.cylinder(player, axis, x, y, z, length, r, block [, hollow])   .copy(player)  .cut(player)  .paste(player, x, y, z [, opts])
--     worldedit.rotate(player, 90)  .flip(player, "x")  .move(player, dir, n)  .stack(player, dir, n)  .undo(player)  .redo(player)
--       every one returns the number of blocks it will change, or nil and a sentence explaining why not
--     worldedit.edit(player, label, min, max, fn)   your own edit: fn(x, y, z, block, extra) -> newblock [, newextra]  (undoable, protected, spread over frames)
--     worldedit.run_pending()   finish every spread-out job right now (tests, scripts)
--     worldedit.config   require_operator = true, max_blocks = 500000, per_tick = 8000, history = 20, respect_protection = true,
--                        permission = function(player) -> true|false  (replace the operator check: a "builder" group, a creative-mode check ...)
--
-- Every change is checked with protection.check (lualib/protection.lua) block by block, so claimed areas stay safe, and is recorded for
-- //undo. Big edits are spread over frames (per_tick blocks each) so the game keeps running; //undo restores them the same way.
-- Undo does not check protection (it puts back what was there). Blocks in chunks that are not loaded cannot be read or changed: stay near.
-- Docs: docs/guides/worldedit.md.  Test: tests/worldedit_test.lua

local S = rawget(_G, "schematics") or require("schematics")
local W = rawget(_G, "worldedit") or {}
_G.worldedit = W
W.version = 1

W.config = W.config or {
    require_operator = true, max_blocks = 500000, per_tick = 8000, history = 20, respect_protection = true, permission = nil,
}

local sel, hist, clip = {}, {}, {}      -- per player
local function fl(v) return math.floor(v) end

local function allowed(player, is_operator)
    local c = W.config
    if c.permission then return c.permission(player) and true or false end
    if not c.require_operator then return true end
    if is_operator ~= nil then return is_operator end
    return engine and engine.is_player_operator and engine.is_player_operator(player) or false
end
W.allowed = allowed

function W.block_exists(name)
    if name == "air" then return true end
    if not (engine and engine.get_block_def) then return true end
    local ok, def = pcall(engine.get_block_def, name)
    return ok and def ~= nil
end

-- ---- selection ---------------------------------------------------------------------------------------------
function W.set_pos(player, n, x, y, z)
    if n ~= 1 and n ~= 2 then error("worldedit.set_pos: the corner is 1 or 2", 2) end
    sel[player] = sel[player] or {}
    sel[player][n] = { fl(x), fl(y), fl(z) }
end
function W.get_pos(player, n) local p = sel[player] and sel[player][n]; if p then return p[1], p[2], p[3] end end
function W.clear_selection(player) sel[player] = nil end

function W.region(player)
    local s = sel[player]
    if not (s and s[1] and s[2]) then return nil, "Select two corners first: //pos1 and //pos2." end
    local lo = { math.min(s[1][1], s[2][1]), math.min(s[1][2], s[2][2]), math.min(s[1][3], s[2][3]) }
    local hi = { math.max(s[1][1], s[2][1]), math.max(s[1][2], s[2][2]), math.max(s[1][3], s[2][3]) }
    return lo, hi
end

local function volume(lo, hi) return (hi[1] - lo[1] + 1) * (hi[2] - lo[2] + 1) * (hi[3] - lo[3] + 1) end

-- ---- running edits: capture, change, place, remember ---------------------------------------------------------
local function remember(player, label, schem, x, y, z)
    local h = hist[player]
    if not h then h = { undo = {}, redo = {} }; hist[player] = h end
    h.undo[#h.undo + 1] = { label = label, schem = schem, x = x, y = y, z = z }
    while #h.undo > W.config.history do table.remove(h.undo, 1) end
    h.redo = {}
end

local function checker(player)
    local P = rawget(_G, "protection")
    if not (W.config.respect_protection and P and P.check and player) then return nil end
    return function(x, y, z) return (P.check(x, y, z, player, "edit")) end
end

local function place_opts(player, extra)
    local o = { per_tick = W.config.per_tick, undo = false, check = checker(player) }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

-- the engine of every edit. fn(x, y, z, block, extra) with WORLD coordinates -> new block [, extra] or nothing to keep.
function W.edit(player, label, lo, hi, fn)
    if volume(lo, hi) > W.config.max_blocks then return nil, "That is " .. volume(lo, hi) .. " blocks; the limit is " .. W.config.max_blocks .. "." end
    local before = S.capture(lo, hi)
    local after = S.map(before, function(x, y, z, b, e) return fn(lo[1] + x, lo[2] + y, lo[3] + z, b, e) end)
    local changed = 0
    S.each(after, function(x, y, z, b, e)
        local ob, oe = S.get_cell(before, x, y, z)
        if ob ~= b then changed = changed + 1 end
    end)
    remember(player, label, before, lo[1], lo[2], lo[3])
    S.place(after, lo[1], lo[2], lo[3], place_opts(player))
    return changed
end

local function with_region(player, label, fn)
    local lo, hi = W.region(player)
    if not lo then return nil, hi end
    return W.edit(player, label, lo, hi, fn)
end

function W.set(player, block)
    if not W.block_exists(block) then return nil, "There is no block called " .. tostring(block) .. "." end
    return with_region(player, "set " .. block, function() return block end)
end

function W.replace(player, from, to)
    if not W.block_exists(to) then return nil, "There is no block called " .. tostring(to) .. "." end
    return with_region(player, "replace " .. from .. " " .. to, function(x, y, z, b) if b == from then return to end end)
end

local function shell(player, label, block, hollow_only)
    if not W.block_exists(block) then return nil, "There is no block called " .. tostring(block) .. "." end
    local lo, hi = W.region(player)
    if not lo then return nil, hi end
    return W.edit(player, label, lo, hi, function(x, y, z)
        local edge = x == lo[1] or x == hi[1] or z == lo[3] or z == hi[3]
        if hollow_only then edge = edge or y == lo[2] or y == hi[2] end
        if edge then return block end
    end)
end
function W.walls(player, block) return shell(player, "walls " .. tostring(block), block, false) end
function W.hollow(player, block) return shell(player, "hollow " .. tostring(block), block, true) end

function W.sphere(player, cx, cy, cz, r, block, hollow)
    if not W.block_exists(block) then return nil, "There is no block called " .. tostring(block) .. "." end
    r = tonumber(r); if not r or r < 1 then return nil, "The radius is a number, 1 or more." end
    cx, cy, cz = fl(cx), fl(cy), fl(cz)
    local R = fl(r)
    local lo, hi = { cx - R, cy - R, cz - R }, { cx + R, cy + R, cz + R }
    return W.edit(player, "sphere " .. block, lo, hi, function(x, y, z)
        local dx, dy, dz = x - cx, y - cy, z - cz
        local d2 = dx * dx + dy * dy + dz * dz
        if d2 <= r * r + 0.5 and not (hollow and d2 <= (r - 1) * (r - 1) + 0.5) then return block end
    end)
end

function W.cylinder(player, axis, cx, cy, cz, length, r, block, hollow)
    if not W.block_exists(block) then return nil, "There is no block called " .. tostring(block) .. "." end
    if axis ~= "x" and axis ~= "y" and axis ~= "z" then return nil, "The axis is x, y or z." end
    r = tonumber(r); length = tonumber(length)
    if not r or r < 1 or not length or length == 0 then return nil, "Give a length and a radius (1 or more)." end
    cx, cy, cz = fl(cx), fl(cy), fl(cz)
    local R, L = fl(r), fl(length)
    local lo, hi = { cx - R, cy - R, cz - R }, { cx + R, cy + R, cz + R }
    local i = axis == "x" and 1 or axis == "y" and 2 or 3
    local c = { cx, cy, cz }
    lo[i] = math.min(c[i], c[i] + L - (L > 0 and 1 or -1)); hi[i] = math.max(c[i], c[i] + L - (L > 0 and 1 or -1))
    return W.edit(player, "cylinder " .. block, lo, hi, function(x, y, z)
        local p = { x, y, z }
        local d2 = 0
        for k = 1, 3 do if k ~= i then d2 = d2 + (p[k] - c[k]) ^ 2 end end
        if d2 <= r * r + 0.5 and not (hollow and d2 <= (r - 1) * (r - 1) + 0.5) then return block end
    end)
end

-- ---- clipboard ---------------------------------------------------------------------------------------------
-- clip[player] = { schem, ox, oy, oz }  (ox.. = where the player stood, in the clipboard's own cell coordinates)
function W.copy(player, px, py, pz)
    local lo, hi = W.region(player)
    if not lo then return nil, hi end
    if volume(lo, hi) > W.config.max_blocks then return nil, "That is " .. volume(lo, hi) .. " blocks; the limit is " .. W.config.max_blocks .. "." end
    local sch = S.capture(lo, hi)
    px, py, pz = px or lo[1], py or lo[2], pz or lo[3]
    clip[player] = { schem = sch, ox = fl(px) - lo[1], oy = fl(py) - lo[2], oz = fl(pz) - lo[3] }
    return S.count(sch)
end

function W.get_clipboard(player) return clip[player] and clip[player].schem or nil end
function W.set_clipboard(player, schem, ox, oy, oz) clip[player] = { schem = schem, ox = ox or 0, oy = oy or 0, oz = oz or 0 } end

function W.cut(player, px, py, pz)
    local n, why = W.copy(player, px, py, pz)
    if not n then return nil, why end
    local lo, hi = W.region(player)
    W.edit(player, "cut", lo, hi, function() return "air" end)
    return n
end

function W.paste(player, x, y, z, opts)
    local c = clip[player]
    if not c then return nil, "The clipboard is empty: //copy first (or //load a schematic)." end
    opts = opts or {}
    local wx, wy, wz = fl(x) - c.ox, fl(y) - c.oy, fl(z) - c.oz
    local w, h, d = S.size(c.schem)
    local before_lo = { wx, wy, wz }
    local before = S.capture(before_lo, { wx + w - 1, wy + h - 1, wz + d - 1 })
    remember(player, "paste", before, wx, wy, wz)
    S.place(c.schem, wx, wy, wz, place_opts(player, { skip_air = opts.skip_air }))
    return S.count(c.schem)
end

function W.rotate(player, degrees)
    local c = clip[player]
    if not c then return nil, "The clipboard is empty: //copy first." end
    degrees = tonumber(degrees)
    local turns = degrees and degrees / 90
    if not turns or turns ~= fl(turns) then return nil, "Turn by 90, 180 or 270 degrees." end
    turns = turns % 4
    local w, h, d = S.size(c.schem)
    for _ = 1, turns do   -- one quarter turn clockwise: (x, z) -> (d - 1 - z, x), and the sides swap
        c.ox, c.oz = d - 1 - c.oz, c.ox
        w, d = d, w
    end
    c.schem = S.rotate(c.schem, turns)
    return turns * 90
end

function W.flip(player, axis)
    local c = clip[player]
    if not c then return nil, "The clipboard is empty: //copy first." end
    local w, h, d = S.size(c.schem)
    if axis == "x" then c.schem = S.flip(c.schem, "x"); c.ox = w - 1 - c.ox
    elseif axis == "z" then c.schem = S.flip(c.schem, "z"); c.oz = d - 1 - c.oz
    elseif axis == "y" then c.schem = S.flip_y(c.schem); c.oy = h - 1 - c.oy
    else return nil, "Flip x, y or z." end
    return true
end

-- ---- moving things -------------------------------------------------------------------------------------------
local DIRS = { up = { 0, 1, 0 }, down = { 0, -1, 0 }, north = { 0, 0, -1 }, south = { 0, 0, 1 }, east = { 1, 0, 0 }, west = { -1, 0, 0 } }
function W.direction(name, look)
    if DIRS[name] then return DIRS[name] end
    if (name == "here" or name == "me" or name == nil) and look then
        local ax, ay, az = math.abs(look.x), math.abs(look.y), math.abs(look.z)
        if ay > ax and ay > az then return look.y > 0 and DIRS.up or DIRS.down end
        if ax > az then return look.x > 0 and DIRS.east or DIRS.west end
        return look.z > 0 and DIRS.south or DIRS.north
    end
end

function W.move(player, dir, n, look)
    local v = type(dir) == "table" and dir or W.direction(dir, look)
    if not v then return nil, "Direction: up, down, north, south, east, west or here." end
    n = fl(tonumber(n) or 1)
    local lo, hi = W.region(player)
    if not lo then return nil, hi end
    if volume(lo, hi) > W.config.max_blocks then return nil, "That is " .. volume(lo, hi) .. " blocks; the limit is " .. W.config.max_blocks .. "." end
    local sch = S.capture(lo, hi)
    local nlo = { lo[1] + v[1] * n, lo[2] + v[2] * n, lo[3] + v[3] * n }
    -- the box the move touches: both places
    local ulo = { math.min(lo[1], nlo[1]), math.min(lo[2], nlo[2]), math.min(lo[3], nlo[3]) }
    local uhi = { math.max(hi[1], nlo[1] + hi[1] - lo[1]), math.max(hi[2], nlo[2] + hi[2] - lo[2]), math.max(hi[3], nlo[3] + hi[3] - lo[3]) }
    if volume(ulo, uhi) > W.config.max_blocks then return nil, "That touches too many blocks (limit " .. W.config.max_blocks .. ")." end
    local before = S.capture(ulo, uhi)
    local W0, H0, D0 = S.size(sch)
    local after = S.map(before, function(x, y, z, b, e)
        local wx, wy, wz = ulo[1] + x, ulo[2] + y, ulo[3] + z
        local sx, sy, sz = wx - nlo[1], wy - nlo[2], wz - nlo[3]      -- the source cell that lands here
        if sx >= 0 and sx < W0 and sy >= 0 and sy < H0 and sz >= 0 and sz < D0 then return S.get_cell(sch, sx, sy, sz) end
        if wx >= lo[1] and wx <= hi[1] and wy >= lo[2] and wy <= hi[2] and wz >= lo[3] and wz <= hi[3] then return "air" end
    end)
    remember(player, "move " .. n, before, ulo[1], ulo[2], ulo[3])
    S.place(after, ulo[1], ulo[2], ulo[3], place_opts(player))
    W.set_pos(player, 1, nlo[1], nlo[2], nlo[3]); W.set_pos(player, 2, nlo[1] + hi[1] - lo[1], nlo[2] + hi[2] - lo[2], nlo[3] + hi[3] - lo[3])
    return S.count(sch)
end

function W.stack(player, dir, n, look)
    local v = type(dir) == "table" and dir or W.direction(dir, look)
    if not v then return nil, "Direction: up, down, north, south, east, west or here." end
    n = fl(tonumber(n) or 1)
    if n < 1 then return nil, "Stack at least 1." end
    local lo, hi = W.region(player)
    if not lo then return nil, hi end
    local sch = S.capture(lo, hi)
    local w, h, d = S.size(sch)
    local ulo = { lo[1], lo[2], lo[3] }
    local uhi = { hi[1] + v[1] * w * n, hi[2] + v[2] * h * n, hi[3] + v[3] * d * n }
    local nlo = { math.min(lo[1], uhi[1] - (hi[1] - lo[1])), math.min(lo[2], uhi[2] - (hi[2] - lo[2])), math.min(lo[3], uhi[3] - (hi[3] - lo[3])) }
    local bl = { math.min(lo[1], lo[1] + v[1] * w * n), math.min(lo[2], lo[2] + v[2] * h * n), math.min(lo[3], lo[3] + v[3] * d * n) }
    local bh = { math.max(hi[1], hi[1] + v[1] * w * n), math.max(hi[2], hi[2] + v[2] * h * n), math.max(hi[3], hi[3] + v[3] * d * n) }
    if volume(bl, bh) > W.config.max_blocks then return nil, "That touches too many blocks (limit " .. W.config.max_blocks .. ")." end
    local before = S.capture(bl, bh)
    local after = S.map(before, function(x, y, z, b, e)
        local wx, wy, wz = bl[1] + x, bl[2] + y, bl[3] + z
        for k = 1, n do
            local sx, sy, sz = wx - (lo[1] + v[1] * w * k), wy - (lo[2] + v[2] * h * k), wz - (lo[3] + v[3] * d * k)
            if sx >= 0 and sx < w and sy >= 0 and sy < h and sz >= 0 and sz < d then return S.get_cell(sch, sx, sy, sz) end
        end
    end)
    remember(player, "stack " .. n, before, bl[1], bl[2], bl[3])
    S.place(after, bl[1], bl[2], bl[3], place_opts(player))
    return S.count(sch) * n
end

-- ---- history -----------------------------------------------------------------------------------------------
local function step_history(player, from, to)
    local h = hist[player]
    local rec = h and h[from][#h[from]]
    if not rec then return nil, "Nothing to " .. (from == "undo" and "undo" or "redo") .. "." end
    h[from][#h[from]] = nil
    local w, hh, d = S.size(rec.schem)
    local now = S.capture({ rec.x, rec.y, rec.z }, { rec.x + w - 1, rec.y + hh - 1, rec.z + d - 1 })
    h[to][#h[to] + 1] = { label = rec.label, schem = now, x = rec.x, y = rec.y, z = rec.z }
    S.place(rec.schem, rec.x, rec.y, rec.z, { per_tick = W.config.per_tick, undo = false })
    return rec.label
end
function W.undo(player) return step_history(player, "undo", "redo") end
function W.redo(player) return step_history(player, "redo", "undo") end
function W.history(player)
    local out, h = {}, hist[player]
    for i = #(h and h.undo or {}), 1, -1 do out[#out + 1] = h.undo[i].label end
    return out
end

function W.run_pending() local n = 0; while S.busy() > 0 and n < 100000 do S._tick(); n = n + 1 end end

-- ---- saved schematics --------------------------------------------------------------------------------------
function W.save(player, name)
    local c = clip[player]
    if not c then return nil, "The clipboard is empty: //copy first." end
    local sch = c.schem
    sch.info = sch.info or {}
    sch.info.origin = c.ox .. "," .. c.oy .. "," .. c.oz
    sch.info.author = player
    return S.save(name, sch)
end
function W.load(player, name)
    local sch, why = S.load(name)
    if not sch then return nil, why end
    local o = sch.info and sch.info.origin and { sch.info.origin:match("^(-?%d+),(-?%d+),(-?%d+)$") }
    clip[player] = { schem = sch, ox = o and tonumber(o[1]) or 0, oy = o and tonumber(o[2]) or 0, oz = o and tonumber(o[3]) or 0 }
    return S.count(sch)
end

-- ---- chat commands -------------------------------------------------------------------------------------------
local HELP = {
    "//pos1 //pos2 [x y z]   corners (where you stand)       //size",
    "//set <block>   //replace <from> <to>   //walls <block>   //hollow <block>",
    "//sphere <r> <block> [hollow]   //cylinder <x|y|z> <length> <r> <block> [hollow]",
    "//copy //cut //paste [airskip]   //rotate <90|180|270>   //flip <x|y|z>   //move <dir> <n>   //stack <dir> <n>",
    "//undo [n]   //redo [n]   //save <name>   //load <name>   //schems   //delschem <name>",
}

local function words(s) local t = {}; for w in tostring(s):gmatch("%S+") do t[#t + 1] = w end; return t end

local function where(player)
    local pl = rawget(_G, "players") and players.get(player)
    if pl then
        local x, y, z = pl:pos()
        if x then return fl(x), fl(y), fl(z), pl:look() end
    end
    -- a singleplayer game (or the host's own game) has no player list: it is the one player
    if engine and engine.get_player_position then
        local x, y, z = engine.get_player_position()
        if x then
            local look
            if engine.get_player_look then
                local yaw, pitch = engine.get_player_look()        -- degrees; yaw -90 looks north (-z)
                if yaw then
                    local ya, pa = math.rad(yaw), math.rad(pitch or 0)
                    look = { x = math.cos(ya) * math.cos(pa), y = math.sin(pa), z = math.sin(ya) * math.cos(pa) }
                end
            end
            return fl(x), fl(y), fl(z), look
        end
    end
end

local COMMANDS = {}
local function reply_result(say, n, why, ok_text)
    if n then say((ok_text:gsub("%%d", tostring(type(n) == "number" and n or "")))) else say(why or "That did not work.") end
end

function COMMANDS.pos1(c, w) COMMANDS._pos(c, w, 1) end
function COMMANDS.pos2(c, w) COMMANDS._pos(c, w, 2) end
function COMMANDS._pos(c, w, n)
    local x, y, z
    if #w >= 3 and tonumber(w[1]) and tonumber(w[2]) and tonumber(w[3]) then x, y, z = tonumber(w[1]), tonumber(w[2]), tonumber(w[3])
    else x, y, z = where(c.player) end
    if not x then c.say("I can't tell where you are: //pos" .. n .. " x y z"); return end
    W.set_pos(c.player, n, x, y, z)
    c.say(("Position %d: %d, %d, %d"):format(n, fl(x), fl(y), fl(z)))
end
function COMMANDS.size(c)
    local lo, hi = W.region(c.player)
    if not lo then c.say(hi); return end
    c.say(("%d x %d x %d = %d blocks"):format(hi[1] - lo[1] + 1, hi[2] - lo[2] + 1, hi[3] - lo[3] + 1, volume(lo, hi)))
end
function COMMANDS.set(c, w) local n, why = W.set(c.player, w[1] or ""); reply_result(c.say, n, why, "%d blocks changed.") end
function COMMANDS.replace(c, w) if #w < 2 then c.say("//replace <from> <to>"); return end local n, why = W.replace(c.player, w[1], w[2]); reply_result(c.say, n, why, "%d blocks changed.") end
function COMMANDS.walls(c, w) local n, why = W.walls(c.player, w[1] or ""); reply_result(c.say, n, why, "%d blocks changed.") end
function COMMANDS.hollow(c, w) local n, why = W.hollow(c.player, w[1] or ""); reply_result(c.say, n, why, "%d blocks changed.") end
function COMMANDS.sphere(c, w, hollow)
    local x, y, z = W.get_pos(c.player, 1)
    if not x then x, y, z = where(c.player) end
    if not x then c.say("Set //pos1 first."); return end
    local n, why = W.sphere(c.player, x, y, z, w[1], w[2] or "", w[3] == "hollow" or hollow); reply_result(c.say, n, why, "%d blocks changed.")
end
function COMMANDS.hollowsphere(c, w) COMMANDS.sphere(c, w, true) end
function COMMANDS.cylinder(c, w)
    local x, y, z = W.get_pos(c.player, 1)
    if not x then x, y, z = where(c.player) end
    if not x then c.say("Set //pos1 first."); return end
    local n, why = W.cylinder(c.player, w[1], x, y, z, w[2], w[3], w[4] or "", w[5] == "hollow"); reply_result(c.say, n, why, "%d blocks changed.")
end
function COMMANDS.copy(c) local px, py, pz = where(c.player); local n, why = W.copy(c.player, px, py, pz); reply_result(c.say, n, why, "%d blocks copied.") end
function COMMANDS.cut(c) local px, py, pz = where(c.player); local n, why = W.cut(c.player, px, py, pz); reply_result(c.say, n, why, "%d blocks cut.") end
function COMMANDS.paste(c, w)
    local x, y, z = where(c.player)
    if not x then c.say("I can't tell where you are."); return end
    local n, why = W.paste(c.player, x, y, z, { skip_air = w[1] == "airskip" or w[1] == "skipair" }); reply_result(c.say, n, why, "%d blocks pasted.")
end
function COMMANDS.rotate(c, w) local n, why = W.rotate(c.player, w[1]); reply_result(c.say, n, why, "Clipboard turned.") end
function COMMANDS.flip(c, w) local n, why = W.flip(c.player, w[1]); reply_result(c.say, n, why, "Clipboard flipped.") end
function COMMANDS.move(c, w) local _, _, _, look = where(c.player); local n, why = W.move(c.player, w[1], w[2], look); reply_result(c.say, n, why, "%d blocks moved.") end
function COMMANDS.stack(c, w) local _, _, _, look = where(c.player); local n, why = W.stack(c.player, w[1], w[2], look); reply_result(c.say, n, why, "%d blocks stacked.") end
function COMMANDS.undo(c, w)
    for _ = 1, math.max(1, fl(tonumber(w[1]) or 1)) do
        local label, why = W.undo(c.player)
        if not label then c.say(why); return end
        c.say("Undone: " .. label)
    end
end
function COMMANDS.redo(c, w)
    for _ = 1, math.max(1, fl(tonumber(w[1]) or 1)) do
        local label, why = W.redo(c.player)
        if not label then c.say(why); return end
        c.say("Redone: " .. label)
    end
end
function COMMANDS.save(c, w) local ok, why = W.save(c.player, w[1] or ""); c.say(ok and ("Saved as " .. w[1] .. ".") or why) end
function COMMANDS.load(c, w) local n, why = W.load(c.player, w[1] or ""); reply_result(c.say, n, why, "Loaded (%d blocks) into the clipboard. //paste it.") end
function COMMANDS.schems(c) local l = S.list(); c.say(#l == 0 and "No saved schematics." or table.concat(l, ", ")) end
function COMMANDS.delschem(c, w) c.say(S.delete(w[1] or "") and "Deleted." or "No schematic with that name.") end
function COMMANDS.wedit(c) for _, l in ipairs(HELP) do c.say(l) end end

function W.command(player, text, is_operator, say)
    local cmd, rest = text:match("^/(%w+)%s*(.*)$")
    if not cmd or not COMMANDS[cmd] or cmd:sub(1, 1) == "_" then return false end
    if not allowed(player, is_operator) then say("You may not use world editing here."); return true end
    local ok, err = pcall(COMMANDS[cmd], { player = player, say = say }, words(rest))
    if not ok then say("That went wrong: " .. tostring(err)) end
    return true
end

local ev = rawget(_G, "events")
if ev and ev.on then
    ev.on("chat_command", function(e)
        if W.command(e.player, e.text, e.is_operator, function(t) if e.reply then e.reply(t) end end) then e:handle() end
    end, { name = "worldedit" })
    ev.on("player_leave", function(e) sel[e.player], hist[e.player], clip[e.player] = nil, nil, nil end, { name = "worldedit" })
end

return W
