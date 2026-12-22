-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/forgecraft_core.lua: the numbers. No engine here (plain Lua), so it can be tested alone (tests/forgecraft_test.lua).
--
-- A tool is three parts: a HEAD (what hits: pickaxe head, axe head, shovel head, sword blade), a HANDLE and a BINDING.
-- Each part is made of a MATERIAL. A material says what it is like in each role:
--
--   head    = { durability, speed, attack, level }      what the head gives: uses, mining speed, damage, harvest level
--   handle  = { modifier, durability }                  a multiplier on speed and durability, and a flat durability bonus
--   binding = { durability }                            a flat durability bonus
--
-- The stats of a finished tool (core.stats):
--   durability = (head.durability + handle.durability + binding.durability) * handle.modifier     (at least 1)
--   speed      = head.speed * handle.modifier
--   attack     = head.attack                                      level = head.level
-- A material need not have every role (iron has no handle in the basic tier, say): a part can only be made of a material
-- that has that role.

local F = {}
F.materials = {}                       -- name -> definition
F.order = {}                           -- names in the order they were added
F.part_kinds = { head = true, handle = true, binding = true }
F.tool_types = {}                      -- name -> { head = "pickaxe_head", cost = { head = 2, handle = 1, binding = 1 } }

-- one ingot of a metal is this many units of liquid (stage 2's smeltery counts in these)
F.INGOT = 144

-- core.add_material{ name, title, color = {r,g,b}, source = "iron_ingot" (the item a part is made of by hand),
--     head = {...}, handle = {...}, binding = {...}, traits = { head = {"..."}, ... }, fluid = true (melts in the smeltery),
--     melt = 800 (its melting point, for the smeltery), tier = "basic"|"smeltery" }
function F.add_material(m)
    assert(type(m) == "table" and type(m.name) == "string", "forgecraft.add_material{ name = ..., head = {...} }")
    assert(m.head or m.handle or m.binding, "a material needs at least one of head, handle, binding")
    local def = { name = m.name, title = m.title or m.name:gsub("^%l", string.upper), color = m.color or { 200, 200, 200 },
                  source = m.source, traits = m.traits or {}, fluid = m.fluid == true, melt = m.melt, tier = m.tier or "basic" }
    if m.head then
        def.head = { durability = m.head.durability or 1, speed = m.head.speed or 1, attack = m.head.attack or 0, level = m.head.level or 0 }
    end
    if m.handle then def.handle = { modifier = m.handle.modifier or 1, durability = m.handle.durability or 0 } end
    if m.binding then def.binding = { durability = m.binding.durability or 0 } end
    if not F.materials[m.name] then F.order[#F.order + 1] = m.name end
    F.materials[m.name] = def
    return def
end
function F.get_material(name) return F.materials[name] end
function F.list_materials(role)
    local out = {}
    for _, n in ipairs(F.order) do if not role or F.materials[n][role] then out[#out + 1] = n end end
    return out
end

-- core.add_tool_type("pickaxe", { head = "pickaxe_head", cost = { head = 2, handle = 1, binding = 1 } })
-- (cost: ingots' worth of material for each part, for the smeltery's casts)
function F.add_tool_type(name, def)
    assert(type(name) == "string" and type(def) == "table" and def.head, "forgecraft.add_tool_type(name, { head = part_name })")
    F.tool_types[name] = { name = name, head = def.head, cost = def.cost or { head = 1, handle = 1, binding = 1 } }
end

-- core.stats("pickaxe", { head = "iron", handle = "wood", binding = "iron" }) -> table, or nil, "why not"
function F.stats(tool_type, parts)
    if not F.tool_types[tool_type] then return nil, "no tool type called " .. tostring(tool_type) end
    parts = parts or {}
    local h, d, b = F.materials[parts.head], F.materials[parts.handle], F.materials[parts.binding]
    if not (h and h.head) then return nil, tostring(parts.head) .. " can't make a head" end
    if not (d and d.handle) then return nil, tostring(parts.handle) .. " can't make a handle" end
    if not (b and b.binding) then return nil, tostring(parts.binding) .. " can't make a binding" end
    local durability = math.max(1, math.floor((h.head.durability + d.handle.durability + b.binding.durability) * d.handle.modifier + 0.5))
    return {
        durability = durability,
        speed = h.head.speed * d.handle.modifier,
        attack = h.head.attack,
        level = h.head.level,
        head = parts.head, handle = parts.handle, binding = parts.binding,
    }
end

-- What is kept with a tool. The engine's tool tier for a head material carries the head's own numbers; what the handle and
-- binding change is two percentages of those (so a tool with no data at all is simply a plain tool of its head material).
--   speed_pct      = 100 * speed / head.speed          durability_pct = 100 * durability / head.durability
function F.percentages(tool_type, parts)
    local s, why = F.stats(tool_type, parts)
    if not s then return nil, why end
    local h = F.materials[parts.head].head
    return {
        speed = math.max(1, math.floor(100 * s.speed / h.speed + 0.5)),
        durability = math.max(1, math.floor(100 * s.durability / h.durability + 0.5)),
        stats = s,
    }
end

-- the defaults a tool gets when nothing says otherwise (made by creative, a command, a recipe with no parts)
F.default_handle, F.default_binding = "wood", "wood"

return F
