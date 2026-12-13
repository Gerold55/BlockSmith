-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/parts.lua: tool parts, the engine side (stage 3). Rules are in parts_core.lua (plain Lua, tested).
--   * 60 part items, forgecraft:part_<kind>_<material>   (kinds: pickaxe_head, axe_head, shovel_head, sword_blade, handle, binding)
--   * 6 casts (forgecraft:cast_<kind>): the casting table pours a metal into one and a part comes out
--   * the part builder and the tool station (part_builder.lua, tool_station.lua), their blocks and recipes
-- Parts of wood, stone, bone and diamond are built by hand at the part builder; metals only come out of the smeltery (copper, iron, gold,
-- bronze, steel, riftsteel). To make a cast: a part of that kind in any material + a gold ingot, in the crafting grid.
local F = forgecraft
local S = F.smeltery
local P = require("parts_core")(F)
F.parts = P

local function has(name) return engine.get_block_def and engine.get_block_def(name) ~= nil end

for _, part in ipairs(P.all_parts()) do
    if not has(part.name) then
        engine.register_item(part.name, { image = "part_" .. part.kind .. "_" .. part.material .. ".png", description = part.title })
    end
end
for _, k in ipairs(P.kinds) do
    local cast = P.cast_name(k.name)
    if not has(cast) then engine.register_item(cast, { image = "cast_" .. k.name .. ".png", description = k.title .. " Cast" }) end
    if S then
        S.add_cast(cast, { amount = P.cast_amount(k.name), time = 4 + 2 * k.cost, product = function(fluid) return P.cast_product(k.name, fluid) end })
    end
    -- the cast: a part of this kind (a wooden one is the cheapest) and a gold ingot; the part is used up
    survival.register_craft({ id = "forgecraft:cast_" .. k.name, type = "shapeless", output = cast, recipe = { P.part_name(k.name, "wood"), "gold_ingot" } })
end

-- ---- the two stations' blocks -------------------------------------------------------------------------------------------------
local containers = require("containers")
local function station(name, title, texture, recipe, on_open)
    if not has(name) then
        containers.register(name, { description = title, texture = texture, hardness = 2.5, tool = "axe", lists = {}, on_open = on_open,
            groups = { container = 1, wood = 1 } })
    end
    survival.register_craft({ id = name, output = name, recipe = recipe })
end
local function open_part_builder(x, y, z, _, player) if F.open_part_builder then F.open_part_builder() end return true end
local function open_tool_station(x, y, z, _, player) if F.open_tool_station then F.open_tool_station() end return true end
station("forgecraft:part_builder", "Part Builder", "part_builder.png",
    { { "planks_oak", "planks_oak" }, { "log_oak", "log_oak" } }, open_part_builder)
station("forgecraft:tool_station", "Tool Station", "tool_station.png",
    { { "planks_oak", "planks_oak", "planks_oak" }, { "log_oak", "", "log_oak" }, { "log_oak", "", "log_oak" } }, open_tool_station)

-- ---- inventory helpers (used by both screens): your storage and your hotbar ---------------------------------------------------------
local inv = survival and survival.inventory
function P.count(item)
    local n = 0
    if inv and inv.size then for i = 1, inv.size() do local nm, c = inv.get(i); if nm == item then n = n + c end end end
    for i = 1, hotbar.get_slot_count() do local nm, c = hotbar.get_slot(i); if nm == item then n = n + c end end
    return n
end
function P.take(item, count)                      -- removes `count` of `item` (hotbar last); false if you do not have that many
    if P.count(item) < count then return false end
    local left = count
    if inv and inv.size then
        for i = 1, inv.size() do
            local nm, c, meta = inv.get(i)
            if left > 0 and nm == item then local n = math.min(c, left); inv.set(i, n == c and "" or nm, c - n, meta); left = left - n end
        end
    end
    for i = 1, hotbar.get_slot_count() do
        local nm, c, meta = hotbar.get_slot(i)
        if left > 0 and nm == item then local n = math.min(c, left); hotbar.set_slot(i, n == c and "" or nm, c - n, meta or ""); left = left - n end
    end
    return true
end

-- the part builder, without the screen: builds one part of `kind` from `item` (cost taken from your inventory)
function P.build_part(kind, item)
    local part, cost = P.build(kind, item, P.count(item))
    if not part then return nil, cost end
    if not P.take(item, cost) then return nil, "not enough " .. item end
    engine.give_item(part, 1)
    return part
end
-- the tool station, without the screen: makes a tool from three part items (one of each is taken from your inventory)
function P.craft_tool(tool_type, head, handle, binding)
    local r, why = P.assemble(tool_type, head, handle, binding)
    if not r then return nil, why end
    local need = {}
    for _, it in ipairs({ head, handle, binding }) do need[it] = (need[it] or 0) + 1 end
    for it, n in pairs(need) do if P.count(it) < n then return nil, "you do not have " .. it end end
    local tool, stats = F.make_tool(tool_type, r.parts)
    if not tool then return nil, stats end
    for it, n in pairs(need) do P.take(it, n) end
    engine.give_item(tool, 1)
    return tool, r.stats
end

require("part_builder")
require("tool_station")

if creative and creative.register_tab then
    local items = { "forgecraft:part_builder", "forgecraft:tool_station" }
    for _, k in ipairs(P.kinds) do items[#items + 1] = P.cast_name(k.name) end
    for _, part in ipairs(P.all_parts()) do items[#items + 1] = part.name end
    creative.register_tab({ name = "Tool parts", icon = "part_pickaxe_head_iron.png", items = items })
end
print("[Forgecraft] Parts ready: " .. #P.all_parts() .. " parts, " .. #P.kinds .. " casts")
