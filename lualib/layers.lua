-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- layers.lua - layered blocks (snow, and anything like it) for every mod.
--
--   local layers = require("layers")
--   layers.register("moss_carpet_thick", {
--       description = "Thick Moss", texture = "textures/moss.png",
--       max = 8,              -- how many layers fit in one block (1..16, default 8)
--       soft = true,          -- you sink into the top layer, like Minecraft's snow (default); false = solid shape
--       hardness = 0.1, tool = "shovel",
--       drops = "moss_clump", -- item dropped PER LAYER (default: the block itself)
--       support = "solid",    -- "solid" (default: needs a full block below), "any", or function(x, y, z, below) -> bool
--       melt = { light = 12, interval = 8, chance = 4, to = "water" },  -- optional: block light that melts it
--   })
--
-- Placing a layer on top of the same layer block adds one (the engine does that when you click the top of it),
-- breaking it gives back every layer. The functions below let a mod do the same by script:
--   layers.is_layers(name)        layers.max(name)
--   layers.get(x, y, z)           -> name, count          (nil when there are no layers there)
--   layers.set(x, y, z, name, n)  n layers (0 = air, more than max = max)
--   layers.add(x, y, z, name, n)  adds layers, returns the ones that did not fit; starts a new block from air
--   layers.remove(x, y, z, n)     takes layers away (the block goes at 0), returns how many were taken
--   layers.on_melt(fn)            fn(x, y, z, name, count_left) after a layer melted
--
-- The game mod wires two hooks so breaking returns all the layers (on a server the hook sees the layer count only
-- from can_edit_block):
--   local prev_edit = can_edit_block
--   function can_edit_block(...) local ok, why = layers.can_edit_block(...) if ok == false then return false, why end
--       if prev_edit then return prev_edit(...) end end
--   local prev_broken = on_block_broken
--   function on_block_broken(...) layers.on_block_broken(...) if prev_broken then return prev_broken(...) end end

local layers = {}

local defs = {}          -- name -> def
local melt_listeners = {}
local stash = {}         -- "x,y,z" -> { count, name, tick } : layers a player is about to break
local tick = 0

local function key(x, y, z) return x .. "," .. y .. "," .. z end

function layers.is_layers(name) return defs[name] ~= nil end
function layers.max(name) local d = defs[name]; return d and d.max or nil end
function layers.def(name) return defs[name] end

function layers.get(x, y, z)
    local name = engine.get_block_name(x, y, z)
    local d = defs[name]
    if not d then return nil end
    local st = engine.get_block_state and engine.get_block_state(x, y, z)
    if st and st.layers then return name, st.layers end
    return name, 1
end

function layers.set(x, y, z, name, n)
    local d = defs[name]
    if not d then return false end
    n = math.floor(n)
    if n <= 0 then engine.set_block(x, y, z, "air"); return true end
    if n > d.max then n = d.max end
    engine.place_block(x, y, z, name, { layers = n })
    return true
end

function layers.add(x, y, z, name, n)
    local d = defs[name]
    if not d then return n end
    local cur, have = layers.get(x, y, z)
    if cur == name then
        local room = d.max - have
        local add = math.min(room, n)
        if add > 0 then layers.set(x, y, z, name, have + add) end
        return n - add
    end
    if cur ~= nil or engine.get_block_name(x, y, z) ~= "air" then return n end
    local add = math.min(d.max, n)
    layers.set(x, y, z, name, add)
    return n - add
end

function layers.remove(x, y, z, n)
    local name, have = layers.get(x, y, z)
    if not name then return 0 end
    local take = math.min(have, n)
    layers.set(x, y, z, name, have - take)
    return take
end

function layers.on_melt(fn) melt_listeners[#melt_listeners + 1] = fn end

local function drop(name, x, y, z, count)
    local d = defs[name]
    local item = d and d.drops or name
    if item and item ~= "" and count > 0 and engine.drop_item then
        engine.drop_item(item, count, x + 0.5, y + 0.3, z + 0.5)
    end
end

-- A layers block needs something to stand on
local function supported(d, x, y, z)
    if d.support == "any" then return true end
    local below = engine.get_block_name(x, y - 1, z)
    if type(d.support) == "function" then return d.support(x, y, z, below) and true or false end
    if below == "air" then return false end
    local bd = defs[below]
    if bd then
        local _, n = layers.get(x, y - 1, z)
        return n >= bd.max
    end
    return engine.is_opaque(x, y - 1, z) and true or false
end

local function block_light(x, y, z)
    local _, r, g, b = engine.get_light(x, y, z)
    return math.max(r or 0, g or 0, b or 0)
end

function layers.register(name, def)
    def = def or {}
    local max = math.max(1, math.min(16, math.floor(def.max or 8)))
    local d = { max = max, soft = def.soft ~= false, drops = def.drops or name,
                support = def.support or "solid", melt = def.melt }
    defs[name] = d
    local props = {
        pattern = "layers", layers = { max = max, soft = d.soft },
        description = def.description or name, walkable = true, behavior = "solid",
        hardness = def.hardness or 0.1, tool = def.tool, groups = def.groups, sounds = def.sounds,
        drops = d.drops, light = def.light, inventory_image = def.inventory_image,
    }
    for k, v in pairs(def.props or {}) do props[k] = v end
    local c = def.color or { 1.0, 1.0, 1.0 }
    engine.register_block(name, c[1], c[2], c[3], def.texture, def.overlay, props)

    if engine.register_abm then
        -- falls apart with nothing under it
        engine.register_abm({
            label = name .. " needs support", nodenames = { name }, interval = 2, chance = 1,
            action = function(x, y, z)
                if not engine.is_authority() then return end
                if supported(d, x, y, z) then return end
                local _, have = layers.get(x, y, z)
                engine.set_block(x, y, z, "air")
                drop(name, x, y, z, have or 1)
            end,
        })
        local m = d.melt
        if m then
            engine.register_abm({
                label = name .. " melts", nodenames = { name }, interval = m.interval or 8, chance = m.chance or 4,
                action = function(x, y, z)
                    if not engine.is_authority() then return end
                    if block_light(x, y, z) < (m.light or 12) then return end
                    local _, have = layers.get(x, y, z)
                    have = (have or 1) - 1
                    if have <= 0 then
                        engine.set_block(x, y, z, m.to or "air")
                    else
                        layers.set(x, y, z, name, have)
                    end
                    for _, fn in ipairs(melt_listeners) do fn(x, y, z, name, have) end
                end,
            })
        end
    end
    return d
end

-- --- hooks (the game mod calls these from its own can_edit_block / on_block_broken) ---

local function is_air_name(n) return n == nil or n == "air" or n == 0 end

function layers.can_edit_block(player, x, y, z, old_block, new_block, old_meta, new_meta)
    tick = tick + 1
    local d = defs[old_block]
    if d and is_air_name(new_block) then
        stash[key(x, y, z)] = { count = (math.floor(old_meta or 0) % 16) + 1, tick = tick }
        if tick % 64 == 0 then            -- forget old entries (a refused edit leaves one behind)
            for k, v in pairs(stash) do if tick - v.tick > 64 then stash[k] = nil end end
        end
    end
    return true
end

function layers.on_block_broken(x, y, z, block, meta, player)
    local d = defs[block]
    if not d then return end
    if not engine.is_authority() then return end
    local k = key(x, y, z)
    local s = stash[k]
    stash[k] = nil
    local count = s and s.count or ((math.floor(meta or 0) % 16) + 1)
    if count > d.max then count = d.max end
    if player and engine.get_player_mode and engine.get_player_mode(player) == "creative" then return end
    -- the engine gives one item itself (the block's "drops"); the rest come from here
    drop(block, x, y, z, count - 1)
end

return layers
