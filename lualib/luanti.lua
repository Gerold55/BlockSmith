-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- luanti.lua: the Luanti (Minetest) spelling on top of BlockSmith's own APIs.
--
--   local core = require("luanti")      -- the table; nothing global changes
--   require("luanti").install()         -- also makes the globals `core` and `minetest`, so an old mod runs as it is
--
-- It adds NO second system: every call here ends in the registries, events, recipes, entities and engine functions
-- that BlockSmith mods use directly. What is and isn't covered: docs/guides/luanti_compat.md.
--
-- Names. Luanti items are "modname:item". BlockSmith block and item names have no mod prefix, so the prefix is
-- dropped everywhere ("default:stone" -> "stone", "mymod:ruby" -> "ruby"; "group:wood" and "#tag" stay). That keeps
-- a Luanti game's recipes working with the blocks this game already has. Two mods with the same item name in
-- different prefixes would clash: use core.register_alias or rename one.

local core = {}

local function strip(name)
    if type(name) ~= "string" then return name end
    if name:sub(1, 6) == "group:" or name:sub(1, 1) == "#" then return name end
    return (name:gsub("^:?[%w_%-]+:", ""))
end
core.strip_modname = strip

local function item_string(s)
    -- "mod:item 3" -> "item 3"
    if type(s) ~= "string" then return s end
    local name, rest = s:match("^(%S+)(.*)$")
    return name and (strip(name) .. rest) or s
end

local function pos_xyz(pos) return pos.x, pos.y, pos.z end
local function vec(x, y, z) return { x = x, y = y, z = z } end

-- ---- tables the mods read ----------------------------------------------------------------------------------------
core.registered_nodes, core.registered_items, core.registered_craftitems, core.registered_tools = {}, {}, {}, {}
core.registered_entities, core.registered_abms, core.registered_chatcommands = {}, {}, {}
core.registered_aliases = {}
core.settings = { get = function() return nil end, get_bool = function(_, k, d) return d end, set = function() end }

local current_mod = nil
function core.get_current_modname() return current_mod or (registry and registry.who and registry.who()) end
function core.get_modpath(name) return nil end   -- (no mod folder path is given to mods here; load your own files with require / dofile)
function core.get_worldpath() return nil end
function core.get_game_info() return { id = "blocksmith", title = "BlockSmith" } end
function core.log(level, text) print("[" .. tostring(level) .. "] " .. tostring(text == nil and level or text)) end
function core.get_us_time() return math.floor((os and os.clock and os.clock() or 0) * 1e6) end

-- ---- nodes, items, tools -----------------------------------------------------------------------------------------
local DRAWTYPE = {
    normal = nil, allfaces = nil, allfaces_optional = nil, glasslike = nil, glasslike_framed = nil,
    plantlike = "plantlike", plantlike_rooted = "plantlike", torchlike = "plantlike", firelike = "plantlike",
    airlike = "plantlike", signlike = "plantlike", raillike = "plantlike", liquid = nil, flowingliquid = nil,
}

local function texture_of(tiles, fallback)
    if type(tiles) == "string" then return tiles end
    if type(tiles) ~= "table" then return fallback end
    local function t(i) local v = tiles[i]; if type(v) == "table" then v = v.name or v.image end; return v end
    local top, bottom, side = t(1), t(2) or t(1), t(3) or t(2) or t(1)
    if not top then return fallback end
    if top == bottom and bottom == side then return top end
    return { top = top, bottom = bottom, sides = side }
end

local function drops_of(drop)
    if drop == nil then return nil end
    if type(drop) == "string" then return item_string(drop) end
    if type(drop) ~= "table" then return nil end
    -- { max_items = n, items = { { items = {"a", "b"}, rarity = 5 }, ... } }
    local out = {}
    for _, row in ipairs(drop.items or {}) do
        local chance = row.rarity and row.rarity > 0 and 1 / row.rarity or 1
        for _, it in ipairs(row.items or {}) do
            local name, count = item_string(it):match("^(%S+)%s*(%d*)$")
            local n = tonumber(count) or 1
            out[#out + 1] = { name, n, n, chance = chance < 1 and chance or nil }
        end
    end
    return out
end

local CALLBACKS = { "on_construct", "after_destruct", "on_destruct", "on_rightclick", "on_punch", "on_timer",
                    "on_place", "after_place_node", "after_dig_node", "can_dig", "on_blast" }

function core.register_node(name, def)
    def = def or {}
    local bare = strip(name)
    local props = {
        description = def.description, groups = def.groups, drops = drops_of(def.drop),
        pattern = DRAWTYPE[def.drawtype], walkable = def.walkable, light = def.light_source,
        transparent = (def.paramtype == "light" and def.sunlight_propagates) or def.use_texture_alpha ~= nil or nil,
    }
    if def.walkable == nil then props.walkable = nil end
    if def.drop == "" then props.drops = {} end
    for _, cb in ipairs(CALLBACKS) do if def[cb] then props[cb] = def[cb] end end
    local tex = texture_of(def.tiles, bare .. ".png")
    engine.register_block(bare, 1, 1, 1, tex, nil, props)
    core.registered_nodes[name] = def; core.registered_items[name] = def
    def.name = name
    return bare
end

function core.register_craftitem(name, def)
    def = def or {}
    local bare = strip(name)
    local props = { description = def.description, inventory_image = def.inventory_image, stack_max = def.stack_max }
    if def.on_use then props.on_use = def.on_use end
    if def.on_place then props.on_place = def.on_place end
    engine.register_block(bare, 1, 1, 1, def.inventory_image or (bare .. ".png"), nil, props)
    core.registered_craftitems[name] = def; core.registered_items[name] = def
    def.name = name
    return bare
end

local TOOL_OF_GROUP = { cracky = "pickaxe", choppy = "axe", crumbly = "shovel", snappy = "sword" }
function core.register_tool(name, def)
    def = def or {}
    local bare = strip(name)
    local best_type, best_level, best_speed, best_uses
    for group, cap in pairs((def.tool_capabilities or {}).groupcaps or {}) do
        local ty = TOOL_OF_GROUP[group]
        if ty then
            local fastest = math.huge
            for _, t in pairs(cap.times or {}) do fastest = math.min(fastest, t) end
            local speed = fastest < math.huge and math.max(1, 3 / fastest) or 2
            if not best_speed or speed > best_speed then
                best_type, best_level, best_speed, best_uses = ty, cap.maxlevel or 1, speed, cap.uses
            end
        end
    end
    if best_type and tools and tools.register then
        tools.register{ name = bare, type = best_type, level = best_level, speed = best_speed,
                        durability = best_uses and best_uses * 3 or 100, image = def.inventory_image,
                        damage = ((def.tool_capabilities or {}).damage_groups or {}).fleshy or 1,
                        description = def.description }
    else
        engine.register_block(bare, 1, 1, 1, def.inventory_image or (bare .. ".png"), nil,
            { description = def.description, inventory_image = def.inventory_image })
    end
    core.registered_tools[name] = def; core.registered_items[name] = def
    def.name = name
    return bare
end

function core.register_item(name, def)
    if def and def.type == "node" then return core.register_node(name, def) end
    if def and def.type == "tool" then return core.register_tool(name, def) end
    return core.register_craftitem(name, def)
end

function core.register_alias(alias, original)
    core.registered_aliases[alias] = original
    local kind = registry and registry.get_kind and registry.get_kind("block")
    if kind and kind.alias then return pcall(kind.alias, strip(alias), strip(original)) end
end
core.register_alias_force = core.register_alias

function core.override_item(name, changes)
    local bare = strip(name)
    local c = {}
    for k, v in pairs(changes) do c[k] = v end
    if c.drop ~= nil then c.drops = drops_of(c.drop); c.drop = nil end
    if c.light_source ~= nil then c.light = c.light_source; c.light_source = nil end
    if c.tiles ~= nil then c.texture = texture_of(c.tiles); c.tiles = nil end
    registry.override(bare, c)
end
function core.unregister_item(name) registry.disable(strip(name)) end

-- ---- crafting ----------------------------------------------------------------------------------------------------
local function map_recipe(r)
    if type(r) == "string" then return item_string(r) end
    if type(r) ~= "table" then return r end
    local out = {}
    for k, v in pairs(r) do out[k] = map_recipe(v) end
    return out
end
function core.register_craft(def)
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.output = item_string(d.output)
    d.recipe = map_recipe(d.recipe)
    if d.replacements then d.replacements = map_recipe(d.replacements) end
    return recipes.register_craft(d)
end
function core.clear_craft(def)
    if def and def.output and recipes.remove_output then return recipes.remove_output(item_string(def.output)) end
end

-- ---- the world ---------------------------------------------------------------------------------------------------
function core.get_node_or_nil(pos)
    local name = engine.get_block_name(math.floor(pos.x), math.floor(pos.y), math.floor(pos.z))
    if name == nil then return nil end
    return { name = name, param1 = 0, param2 = engine.get_metadata and engine.get_metadata(math.floor(pos.x), math.floor(pos.y), math.floor(pos.z)) or 0 }
end
function core.get_node(pos) return core.get_node_or_nil(pos) or { name = "ignore", param1 = 0, param2 = 0 } end
function core.set_node(pos, node)
    local x, y, z = math.floor(pos.x), math.floor(pos.y), math.floor(pos.z)
    local name = strip(node.name)
    if node.param2 and engine.set_block_meta then engine.set_block_meta(x, y, z, name, node.param2)
    else engine.set_block(x, y, z, name) end
end
core.add_node, core.swap_node = core.set_node, core.set_node
function core.remove_node(pos) engine.set_block(math.floor(pos.x), math.floor(pos.y), math.floor(pos.z), "air") end
function core.dig_node(pos) core.remove_node(pos); return true end
function core.place_node(pos, node) core.set_node(pos, node) end
function core.get_item_group(name, group)
    local def = core.registered_items[name]
    if def and def.groups then return def.groups[group] or 0 end
    if groups and groups.level then return groups.level(strip(name), group) or 0 end
    return 0
end
function core.add_item(pos, item)
    local name, count = tostring(item_string(type(item) == "table" and item.name or item)):match("^(%S+)%s*(%d*)$")
    return entities.drop_item(name, tonumber(count) or 1, pos.x, pos.y, pos.z)
end
function core.add_entity(pos, name, staticdata)
    return entities.spawn(strip(name), pos.x, pos.y, pos.z, staticdata)
end

-- node timers
local timers = {}
function core.get_node_timer(pos)
    local x, y, z = math.floor(pos.x), math.floor(pos.y), math.floor(pos.z)
    local key = x .. "," .. y .. "," .. z
    local t = {}
    function t:start(seconds) timers[key] = seconds; if engine.start_block_timer then engine.start_block_timer(x, y, z, seconds) end end
    function t:stop() timers[key] = nil end
    function t:is_started() return timers[key] ~= nil end
    function t:get_timeout() return timers[key] or 0 end
    function t:set(seconds) self:start(seconds) end
    return t
end

-- node metadata is the block data of the engine (engine.get_block_data / set_block_data: text values by key)
function core.get_meta(pos)
    local x, y, z = math.floor(pos.x), math.floor(pos.y), math.floor(pos.z)
    local m = {}
    local function all() return (engine.get_block_data and engine.get_block_data(x, y, z)) or {} end
    local function get(k) return all()[k] end
    local function set(k, v)
        if not engine.set_block_data then return end
        local d = all()
        if v == nil or v == "" then d[k] = nil else d[k] = tostring(v) end
        engine.set_block_data(x, y, z, d)
    end
    function m:get_string(k) local v = get(k); return v == nil and "" or tostring(v) end
    function m:set_string(k, v) set(k, v) end
    function m:get_int(k) return math.floor(tonumber(get(k)) or 0) end
    function m:set_int(k, v) set(k, math.floor(v)) end
    function m:get_float(k) return tonumber(get(k)) or 0 end
    function m:set_float(k, v) set(k, v) end
    return m
end

-- ---- hooks -> events ---------------------------------------------------------------------------------------------
local function player(name) return core.get_player_by_name(name) end

function core.register_globalstep(fn) events.on("update", function(e) fn(e.dt) end) end
function core.register_on_joinplayer(fn) events.on("player_join", function(e) fn(player(e.player)) end) end
function core.register_on_leaveplayer(fn) events.on("player_leave", function(e) fn(player(e.player) or core.make_player(e.player)) end) end
function core.register_on_chat_message(fn)
    events.on("player_chat", function(e) if fn(e.player, e.text) == true then e:cancel() end end)
end
function core.register_on_dignode(fn)
    events.on("block_broken", function(e) fn(vec(e.x, e.y, e.z), { name = e.block, param1 = 0, param2 = e.meta or 0 }, player(e.player)) end)
end
function core.register_on_placenode(fn)
    events.on("block_placed", function(e) fn(vec(e.x, e.y, e.z), { name = e.block, param1 = 0, param2 = 0 }, player(e.player)) end)
end
function core.register_on_craft(fn)
    events.on("item_crafted", function(e) fn({ name = e.item, count = e.count }, player(e.player) or core.make_player(e.player or ""), {}, nil) end)
end
-- player health (events player_hpchange / player_died / player_respawned: they run where the survival screens run)
local function hp_reason(text)
    text = tostring(text or "")
    local t = "set_hp"
    if text:find("fell") then t = "fall" elseif text:find("drown") then t = "drown"
    elseif text:find("lava") or text:find("fire") or text:find("burn") then t = "node_damage" end
    return { type = t, text = text }
end
function core.register_on_dieplayer(fn)
    events.on("player_died", function(e) fn(player(e.player) or core.make_player(e.player or ""), hp_reason(e.reason)) end)
end
function core.register_on_respawnplayer(fn)       -- (a true result would mean "I placed them": here the engine always respawns them as well)
    events.on("player_respawned", function(e) fn(player(e.player) or core.make_player(e.player or "")) end)
end
function core.register_on_player_hpchange(fn, modifier)
    if modifier then core.log("warning", "luanti compat: register_on_player_hpchange(fn, true) cannot change the damage here; it is called as a notification") end
    events.on("player_hpchange", function(e) fn(player(e.player) or core.make_player(e.player or ""), e.change, hp_reason(e.reason)) end)
end
function core.register_on_shutdown(fn) events.on("server_stop", function() fn() end) end

function core.register_chatcommand(name, def)
    core.registered_chatcommands[name] = def
    chat.register_command(name, "/" .. name .. " " .. (def.params or ""), def.description or "")
    events.on("chat_command", function(e)
        local cmd, arg = e.text:match("^(%S+)%s*(.*)")
        if cmd ~= name then return end
        local ok, msg = def.func(e.player, arg)
        if msg and msg ~= "" then e.reply(msg) end
        e:handle()
    end)
end

function core.chat_send_player(name, text) engine.message_player(name, text) end
function core.chat_send_all(text) for _, p in ipairs(engine.get_online_players()) do engine.message_player(p.name, text) end end

-- core.after: a timer in seconds, run from the update event
local pending, clock = {}, 0
local after_listener
function core.after(seconds, fn, ...)
    local job = { at = clock + seconds, fn = fn, args = table.pack(...) }
    pending[#pending + 1] = job
    if not after_listener then
        after_listener = events.on("update", function(e)
            clock = clock + e.dt
            for i = #pending, 1, -1 do
                local j = pending[i]
                if j.at <= clock then table.remove(pending, i); j.fn(table.unpack(j.args, 1, j.args.n)) end
            end
        end)
    end
    return { cancel = function() for i, j in ipairs(pending) do if j == job then table.remove(pending, i); return end end end }
end

function core.register_abm(def)
    local names = {}
    for _, n in ipairs(def.nodenames or {}) do names[#names + 1] = strip(n) end
    core.registered_abms[#core.registered_abms + 1] = def
    engine.register_abm({
        nodenames = names, interval = def.interval or 1, chance = def.chance or 1,
        action = function(x, y, z, name) def.action(vec(x, y, z), { name = name, param1 = 0, param2 = 0 }, 0, 0) end,
    })
end
function core.register_lbm(def)
    local names = {}
    for _, n in ipairs(def.nodenames or {}) do names[#names + 1] = strip(n) end
    engine.register_lbm({ nodenames = names, action = function(x, y, z, name) def.action(vec(x, y, z), { name = name, param1 = 0, param2 = 0 }) end })
end

-- ---- players: a small ObjRef -------------------------------------------------------------------------------------
local Player = {}
Player.__index = Player
function Player:get_player_name() return self.name end
function Player:is_player() return true end
function Player:_info() return engine.get_player_info(self.name) or {} end
function Player:get_pos() local i = self:_info(); return vec(i.x or 0, i.y or 0, i.z or 0) end
function Player:set_pos(p) engine.teleport_player(self.name, p.x, p.y, p.z) end
function Player:get_look_dir() local l = self:_info().look or { x = 0, y = 0, z = 1 }; return vec(l.x, l.y, l.z) end
function Player:get_look_horizontal() return math.rad((self:_info().yaw or 0) + 90) end   -- Luanti: radians, 0 = +Z
function Player:get_look_vertical() return -math.rad(self:_info().pitch or 0) end
function Player:get_hp() return 20 end
function Player:send_chat_message(text) engine.message_player(self.name, text) end
function core.make_player(name) return setmetatable({ name = name }, Player) end
function core.get_player_by_name(name)
    if engine.get_player_info and engine.get_player_info(name) then return core.make_player(name) end
end
function core.get_connected_players()
    local out = {}
    for _, p in ipairs(engine.get_online_players()) do out[#out + 1] = core.make_player(p.name) end
    return out
end
function core.check_player_privs(name, privs)
    if type(privs) == "string" then privs = { [privs] = true } end
    if next(privs) == nil then return true end
    return engine.is_player_operator and engine.is_player_operator(name) or false
end

-- ---- helpers mods use all the time -------------------------------------------------------------------------------
function core.pos_to_string(p, decimals)
    if decimals then local f = "%." .. decimals .. "f"; return string.format("(" .. f .. "," .. f .. "," .. f .. ")", p.x, p.y, p.z) end
    return string.format("(%s,%s,%s)", p.x, p.y, p.z)
end
function core.string_to_pos(s)
    local x, y, z = tostring(s):match("^%s*%(?%s*(-?[%d%.]+)%s*,%s*(-?[%d%.]+)%s*,%s*(-?[%d%.]+)%s*%)?%s*$")
    if x then return vec(tonumber(x), tonumber(y), tonumber(z)) end
end
function core.hash_node_position(p) return (math.floor(p.z + 32768) * 65536 + math.floor(p.y + 32768)) * 65536 + math.floor(p.x + 32768) end
function core.get_position_from_hash(h)
    local x = h % 65536; h = (h - x) // 65536
    local y = h % 65536; local z = (h - y) // 65536
    return vec(x - 32768, y - 32768, z - 32768)
end
function core.write_json(v) return json and json.encode and json.encode(v) end
function core.parse_json(s) if json and json.decode then local ok, v = pcall(json.decode, s); if ok then return v end end end
function core.is_yes(v) v = tostring(v):lower(); return v == "y" or v == "yes" or v == "true" or v == "1" end
function core.colorize(color, text) return text end
function core.get_color_escape_sequence() return "" end
function core.formspec_escape(t) return tostring(t) end
core.is_singleplayer = function() return engine.is_authority and engine.is_authority() and not (engine.is_server and engine.is_server()) end

-- serialize / deserialize: a plain Lua literal (data only; deserialize runs it with no globals)
local function ser(v, out)
    local t = type(v)
    if t == "number" then out[#out + 1] = (v ~= v or v == math.huge or v == -math.huge) and "0" or string.format("%.17g", v)
    elseif t == "string" then out[#out + 1] = string.format("%q", v)
    elseif t == "boolean" or t == "nil" then out[#out + 1] = tostring(v)
    elseif t == "table" then
        out[#out + 1] = "{"
        for k, x in pairs(v) do out[#out + 1] = "["; ser(k, out); out[#out + 1] = "]="; ser(x, out); out[#out + 1] = "," end
        out[#out + 1] = "}"
    else error("core.serialize: cannot save a " .. t) end
end
function core.serialize(v) local out = { "return " }; ser(v, out); return table.concat(out) end
function core.deserialize(s)
    if type(s) ~= "string" then return nil end
    local f = load(s, "=(deserialize)", "t", {})
    if not f then return nil end
    local ok, v = pcall(f)
    if ok then return v end
end

-- vector.*
local V = {}
function V.new(x, y, z) if type(x) == "table" then return vec(x.x, x.y, x.z) end return vec(x or 0, y or 0, z or 0) end
function V.add(a, b) if type(b) == "number" then return vec(a.x + b, a.y + b, a.z + b) end return vec(a.x + b.x, a.y + b.y, a.z + b.z) end
function V.subtract(a, b) if type(b) == "number" then return vec(a.x - b, a.y - b, a.z - b) end return vec(a.x - b.x, a.y - b.y, a.z - b.z) end
V.sub = V.subtract
function V.multiply(a, s) return vec(a.x * s, a.y * s, a.z * s) end
function V.divide(a, s) return vec(a.x / s, a.y / s, a.z / s) end
function V.length(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
function V.distance(a, b) return V.length(V.subtract(a, b)) end
function V.normalize(a) local l = V.length(a); if l == 0 then return vec(0, 0, 0) end return V.divide(a, l) end
function V.direction(a, b) return V.normalize(V.subtract(b, a)) end
function V.equals(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
function V.floor(a) return vec(math.floor(a.x), math.floor(a.y), math.floor(a.z)) end
function V.round(a) local function r(n) return n >= 0 and math.floor(n + 0.5) or -math.floor(-n + 0.5) end return vec(r(a.x), r(a.y), r(a.z)) end
function V.dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
function V.cross(a, b) return vec(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) end
core.vector = V

-- PseudoRandom (a small LCG, same API; not bit-identical to Luanti's)
function core.PseudoRandom(seed)
    local state = (seed or 0) % 2147483647
    if state <= 0 then state = state + 2147483646 end
    local r = {}
    function r:next(lo, hi)
        state = (state * 48271) % 2147483647
        if lo == nil then return state end
        if hi == nil then lo, hi = 1, lo end
        return lo + (state % (hi - lo + 1))
    end
    return r
end

-- mod storage (per mod): engine.get_storage / set_storage hold strings
function core.get_mod_storage()
    local prefix = (core.get_current_modname() or "mod") .. "/"
    local s = {}
    function s:get_string(k) return engine.get_storage and engine.get_storage(prefix .. k) or "" end
    function s:set_string(k, v) if engine.set_storage then engine.set_storage(prefix .. k, v) end end
    function s:get_int(k) return math.floor(tonumber(self:get_string(k)) or 0) end
    function s:set_int(k, v) self:set_string(k, tostring(math.floor(v))) end
    return s
end

-- What a compat user can ask: which of the core.* names are real here
function core.supported() local out = {}; for k in pairs(core) do out[#out + 1] = k end; table.sort(out); return out end

-- Names that exist in Luanti but do nothing useful here: calling them is allowed and logged once, never an error,
-- so an old mod keeps loading. The audit (docs/guides/luanti_compat.md) lists them.
local warned = {}
local function noop(name) return function() if not warned[name] then warned[name] = true; core.log("warning", "luanti compat: core." .. name .. " is not supported (ignored)") end end end
for _, n in ipairs({ "register_on_punchnode",
        "register_on_punchplayer", "register_on_player_receive_fields", "register_on_generated", "register_decoration",
        "register_ore", "register_biome", "register_privilege", "register_on_newplayer", "register_on_item_eat",
        "register_on_cheat", "set_timeofday", "register_playerevent", "create_detached_inventory", "show_formspec",
        "register_on_mods_loaded", "register_biome", "set_node_light", "sound_play", "add_particle", "add_particlespawner",
        "register_on_protection_violation", "register_on_priv_grant", "register_on_authplayer", "register_authentication_handler",
        "register_allow_player_inventory_action", "register_on_player_inventory_action",
        "register_on_modchannel_message", "register_node_on_dig", "override_chatcommand", "unregister_chatcommand" }) do
    core[n] = core[n] or noop(n)
end

-- the ones that CAN be done another way here are real:
function core.register_on_mods_loaded(fn) fn() end
function core.sound_play(spec, params)
    local name = type(spec) == "table" and spec.name or spec
    if sounds and sounds.has and sounds.has(name) and params and params.pos then sounds.play(name, { pos = { params.pos.x, params.pos.y, params.pos.z } }) end
end
function core.add_particle(def)
    if particles and particles.emit and def and def.pos and def.texture then
        local id = "luanti:" .. def.texture
        if not particles.has(id) then pcall(particles.register, id, { texture = def.texture, life = def.expirationtime or 1, size = (def.size or 1) * 0.1, gravity = def.acceleration and -def.acceleration.y / 10 or 0 }) end
        particles.emit(id, { pos = { def.pos.x, def.pos.y, def.pos.z } })
    end
end

function core.install()
    _G.core = core
    _G.minetest = core
    if not _G.vector then _G.vector = core.vector end
    if not _G.PseudoRandom then _G.PseudoRandom = core.PseudoRandom end
    return core
end

return core
