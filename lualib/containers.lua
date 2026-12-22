-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- containers.lua - blocks that hold things: chests, furnaces, shelves, a mod's own storage.
--
--   local containers = require("containers")
--   containers.register("chest", { description = "Chest", texture = { top = "chest_top.png", sides = "chest_side.png" },
--                                  lists = { main = 27 } })       -- a block with 27 slots in a list called "main"
--   containers.install()                                          -- once: breaking drops the contents, placing sets it up
--
--   local c = containers.at(x, y, z)          -- a handle on any block's data (the block need not be registered here)
--   c:add("main", "cobble", 70)               -> how many did not fit (70 - 64 fit in one stack...)
--   c:take("main", "cobble", 10)              -> how many were taken
--   c:stack("main", 1)                        -> item, count, meta   (nil when the slot is empty)
--   c:set_stack("main", 1, "iron", 3)         c:set_stack("main", 1)  empties it
--   c:contents("main")                        -> { { item, count, meta, slot }, ... }
--   c:count("main", "cobble")  c:is_empty("main")  c:size("main")  c:resize("main", 9)  c:clear()
--   c:get("owner") / c:set("owner", "Gerold") / c:number("fuel", 0)    -- text values (numbers and booleans are saved as text)
--   c:drop_all()                              -- everything on the ground (what breaking a chest does)
--
-- Data lives where the world is decided: singleplayer, a hosted game, the dedicated server (engine.get_block_data /
-- set_block_data). On a joined game the functions do nothing and return nil / false: the screen mods ask the server
-- (see mods/chests/net.lua for how a chest does it). The data is saved with the chunk and goes
-- when the block is replaced - set_block of another block. To swap a block for a variant AND keep the data (a lit furnace), use
-- containers.swap(x, y, z, "other_block").
--
-- Screens: the containers mod draws them (screen.lua). When a player right-clicks a container block it calls  containers.on_open(fn)  listeners:
--   fn(x, y, z, block_name, player)   -> return true to say "I opened a screen"
-- so a UI mod can draw the slots. containers.default_open writes the contents in chat when nothing else answers.

local containers = {}

containers.defs = {}                  -- block name -> its definition
containers.stack_sizes = {}           -- item -> how many fit in one slot (default 64)
local open_listeners = {}
local stash = {}                      -- "x,y,z" -> data of a container about to be dug
local tick = 0

local function key(x, y, z) return x .. "," .. y .. "," .. z end
function containers.max_stack(item) return containers.stack_sizes[item] or 64 end
function containers.set_stack_size(item, n) containers.stack_sizes[item] = math.max(1, math.floor(n)) end

-- --- handles ---

local H = {}
H.__index = H

local function read(h)
    local d = engine.get_block_data and engine.get_block_data(h.x, h.y, h.z)
    return d or { values = {}, lists = {} }
end
local function write(h, d) return engine.set_block_data and engine.set_block_data(h.x, h.y, h.z, d) or false end

function containers.at(x, y, z) return setmetatable({ x = math.floor(x), y = math.floor(y), z = math.floor(z) }, H) end

function H:data() return read(self) end
function H:get(k, default) local v = read(self).values[k]; if v == nil then return default end return v end
function H:number(k, default) return tonumber(read(self).values[k]) or default or 0 end
function H:set(k, v) local d = read(self); d.values[k] = v; return write(self, d) end
function H:size(list) local l = read(self).lists[list]; return l and #l or 0 end
function H:resize(list, n)
    local d = read(self)
    local l = d.lists[list] or {}
    for i = #l + 1, n do l[i] = { item = "", count = 0 } end
    for i = #l, n + 1, -1 do l[i] = nil end
    d.lists[list] = l
    return write(self, d)
end

local function slot_of(l, i) local s = l and l[i]; if s and s.item ~= "" and s.count > 0 then return s end end

function H:stack(list, i)
    local s = slot_of(read(self).lists[list], i)
    if s then return s.item, s.count, s.meta end
end

function H:set_stack(list, i, item, count, meta)
    local d = read(self)
    local l = d.lists[list]
    if not l or i < 1 or i > #l then return false end
    if not item or item == "" or not count or count <= 0 then l[i] = { item = "", count = 0 }
    else l[i] = { item = item, count = math.min(math.floor(count), 4096), meta = meta } end
    return write(self, d)
end

-- how many of `count` could go into the list (stacks of the same item first, then empty slots)
local function plan_add(l, item, count, meta)
    local max = containers.max_stack(item)
    local left = count
    local steps = {}
    for i, s in ipairs(l) do
        if left <= 0 then break end
        if s.item == item and s.count < max and (s.meta or "") == (meta or "") then
            local n = math.min(left, max - s.count); steps[#steps + 1] = { i, s.count + n }; left = left - n
        end
    end
    for i, s in ipairs(l) do
        if left <= 0 then break end
        if s.item == "" or s.count <= 0 then
            local n = math.min(left, max); steps[#steps + 1] = { i, n }; left = left - n
        end
    end
    return left, steps
end

function H:can_add(list, item, count, meta)
    local l = read(self).lists[list]
    if not l then return false end
    local left = plan_add(l, item, count or 1, meta)
    return left == 0
end

function H:add(list, item, count, meta)
    count = math.floor(count or 1)
    local d = read(self)
    local l = d.lists[list]
    if not l or not item or item == "" or count <= 0 then return count end
    local left, steps = plan_add(l, item, count, meta)
    for _, st in ipairs(steps) do l[st[1]] = { item = item, count = st[2], meta = meta } end
    if #steps > 0 then write(self, d) end
    return left
end

function H:take(list, item, count)
    count = math.floor(count or 1)
    local d = read(self)
    local l = d.lists[list]
    if not l then return 0 end
    local taken = 0
    for i = #l, 1, -1 do                         -- (the last slots first, like emptying a chest from the bottom)
        local s = l[i]
        if taken >= count then break end
        if s.item == item and s.count > 0 then
            local n = math.min(s.count, count - taken)
            s.count = s.count - n; taken = taken + n
            if s.count <= 0 then l[i] = { item = "", count = 0 } end
        end
    end
    if taken > 0 then write(self, d) end
    return taken
end

function H:take_from_slot(list, i, count)
    local d = read(self)
    local l = d.lists[list]
    local s = slot_of(l, i)
    if not s then return nil, 0 end
    local n = math.min(s.count, math.floor(count or s.count))
    local item, meta = s.item, s.meta
    s.count = s.count - n
    if s.count <= 0 then l[i] = { item = "", count = 0 } end
    write(self, d)
    return item, n, meta
end

function H:count(list, item)
    local n = 0
    for _, s in ipairs(read(self).lists[list] or {}) do if s.item == item then n = n + s.count end end
    return n
end

function H:contents(list)
    local out = {}
    local d = read(self)
    local function add(l) for i, s in ipairs(l or {}) do if s.item ~= "" and s.count > 0 then out[#out + 1] = { item = s.item, count = s.count, meta = s.meta, slot = i } end end end
    if list then add(d.lists[list]) else for _, l in pairs(d.lists) do add(l) end end
    return out
end

function H:is_empty(list) return #self:contents(list) == 0 end
function H:clear() return engine.set_block_data and engine.set_block_data(self.x, self.y, self.z, nil) end

local function drop(data, x, y, z)
    -- (the game has engine.drop_item; the dedicated server has no player, so it uses the entities library)
    local put = engine.drop_item or (rawget(_G, "entities") and entities.drop_item)
    if not data or not put then return end
    for _, l in pairs(data.lists or {}) do
        for _, s in ipairs(l) do
            if s.item ~= "" and s.count > 0 then put(s.item, s.count, x + 0.5, y + 0.4, z + 0.5) end
        end
    end
end
function H:drop_all() drop(read(self), self.x, self.y, self.z); self:clear() end

-- Another block in this cell, with its data kept (setting a different block would remove the data)
function containers.swap(x, y, z, name)
    local d = engine.get_block_data(x, y, z)
    local meta = engine.get_metadata and engine.get_metadata(x, y, z)
    engine.set_block(x, y, z, name)
    if meta and engine.set_block_meta and meta ~= 0 then engine.set_block_meta(x, y, z, name, meta) end
    if d then engine.set_block_data(x, y, z, d) end
end

-- --- registering container blocks ---

-- name: the block. def: description, texture, color, hardness, tool, sounds, light, drops, in_creative, props (more block
-- properties), lists = { list_name = slots, ... }, on_place(x, y, z), on_open(x, y, z, block, player)
-- The screen (containers_mod/screen.lua draws it): screen = { title, slots = { { list, i, x, y }, ... }, height, draw = function(ctx) end },
-- accepts = { list = function(item) return bool end } (what a list takes), quick_list = function(item) -> list (where a shift-click
-- from the player's inventory goes), ui_state = function(x, y, z) -> { name = number } (shown by screen.draw, e.g. a furnace's arrow)
function containers.register(name, def)
    def = def or {}
    local c = def.color or { 1, 1, 1 }
    local props = {
        description = def.description or name, walkable = true, behavior = "solid", hardness = def.hardness or 2.5,
        tool = def.tool or "axe", sounds = def.sounds, light = def.light, drops = def.drops,
        groups = def.groups or { container = 1 }, in_creative = def.in_creative,
    }
    for k, v in pairs(def.props or {}) do props[k] = v end
    engine.register_block(name, c[1], c[2], c[3], def.texture, def.overlay, props)
    containers.defs[name] = { lists = def.lists or {}, on_open = def.on_open, on_place = def.on_place, drops = def.drops,
        description = def.description or name, screen = def.screen, accepts = def.accepts, ui_state = def.ui_state, quick_list = def.quick_list }
end

function containers.is_container(name) return containers.defs[name] ~= nil end

function containers.on_open(fn) open_listeners[#open_listeners + 1] = fn end

-- A player opened a container (right-click). Returns true if something answered.
function containers.open(x, y, z, block, player)
    local d = containers.defs[block]
    if d and d.on_open and d.on_open(x, y, z, block, player) then return true end
    for _, fn in ipairs(open_listeners) do if fn(x, y, z, block, player) then return true end end
    return false
end

-- the plain answer: the contents, in chat (a UI mod's listener comes first and replaces this)
function containers.default_open(x, y, z, block, player)
    local who = player or (engine.get_player_name and engine.get_player_name())
    local lines = {}
    for list, _ in pairs(containers.at(x, y, z):data().lists) do
        for _, s in ipairs(containers.at(x, y, z):contents(list)) do lines[#lines + 1] = string.format("%s[%d]: %d x %s", list, s.slot, s.count, s.item) end
    end
    if #lines == 0 then lines[1] = "empty" end
    local say = engine.message_player or function() end
    say(who, (engine.get_block_description and engine.get_block_description(block) or block) .. ": " .. table.concat(lines, ", "))
    return true
end

-- --- hooks (the engine calls these; install() chains them with the ones other mods made) ---

function containers.on_can_edit(player, x, y, z, old_block, new_block, old_meta, new_meta)
    if containers.defs[old_block] and (new_block == "air" or new_block ~= old_block) then
        tick = tick + 1
        stash[key(x, y, z)] = { data = engine.get_block_data(x, y, z), tick = tick }
        if tick % 64 == 0 then for k, v in pairs(stash) do if tick - v.tick > 64 then stash[k] = nil end end end
    end
    return true
end

function containers.on_broken(x, y, z, block, meta, player)
    local def = containers.defs[block]
    if not def then return end
    if not engine.is_authority or not engine.is_authority() then return end
    local s = stash[key(x, y, z)]
    stash[key(x, y, z)] = nil
    if player and engine.get_player_mode and engine.get_player_mode(player) == "creative" then return end
    if s and s.data then drop(s.data, x, y, z) end
end

function containers.on_placed(x, y, z, block, player)
    local def = containers.defs[block]
    if not def or not engine.is_authority or not engine.is_authority() then return end
    local h = containers.at(x, y, z)
    for list, n in pairs(def.lists) do if h:size(list) == 0 then h:resize(list, n) end end
    if def.on_place then def.on_place(x, y, z, player) end
end

-- the world's clock in seconds: it counts on_update(dt), so it only runs while the world does (a furnace doesn't cook while
-- the game is paused or nobody is near)
local clock = 0
function containers.now() return clock end

local installed = false
function containers.install()
    if installed then return end
    installed = true
    local prev_update = _G.on_update
    _G.on_update = function(dt, ...)
        clock = clock + (dt or 0)
        if prev_update then return prev_update(dt, ...) end
    end
    local prev_edit = _G.can_edit_block
    _G.can_edit_block = function(...)
        containers.on_can_edit(...)
        if prev_edit then return prev_edit(...) end
    end
    local prev_broken = _G.on_block_broken
    _G.on_block_broken = function(...)
        containers.on_broken(...)
        if prev_broken then return prev_broken(...) end
    end
    local prev_placed = _G.on_block_placed
    _G.on_block_placed = function(...)
        containers.on_placed(...)
        if prev_placed then return prev_placed(...) end
    end
    local prev_click = _G.on_right_click_block
    _G.on_right_click_block = function(x, y, z, block, held, sneaking, repeat_click, ...)
        if containers.defs[block] and not sneaking and not repeat_click then
            if not containers.open(x, y, z, block, ...) then containers.default_open(x, y, z, block, ...) end
            return true
        end
        if prev_click then return prev_click(x, y, z, block, held, sneaking, repeat_click, ...) end
        return false
    end
end

return containers
