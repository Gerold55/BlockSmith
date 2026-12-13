-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- survival/tooltip.lua - item tooltips like Minecraft's: the name (coloured by rarity), enchantments, then what the item does
-- ("When in Main Hand: 7 Attack Damage, 1.6 Attack Speed", "When on Body: +6 Armor") and "Durability: 120 / 250".
--
-- What shows is DECIDED BY PROVIDERS - small functions any mod can add:
--
--   survival.register_tooltip(function(stack) ... end)
--       stack = { name = "iron_sword", count = 1, slot = "h3" }   (slot: "h1".. the hotbar, 1.. storage, "e:head" worn; nil elsewhere)
--       return nothing, one line, or a list of lines. A line is a string, or { text = "...", color = { r, g, b }, gap = true }
--       (gap = true leaves a blank half-line above it, to start a new section).
--   survival.set_tooltip("my_item", { "Forged in the deep.", { text = "Cursed", color = { 0.8, 0.2, 0.2 } } })    extra lines for one item
--   survival.set_rarity("my_item", "rare")           common (white), uncommon (yellow), rare (aqua), epic (light purple)
--   survival.get_tooltip(stack) -> the lines       survival.draw_tooltip(lines, mx, my, W, H, S)   draws them next to the pointer
--
-- Built in: the name and rarity, tool modifiers (enchantments) from the `tools` API, armour points and which slot, attack damage and
-- attack speed of tools and weapons, durability. Switch parts off with  survival.tooltip.show = { stats = false, durability = false }.

local tip = {
    show = { name = true, enchantments = true, armor = true, stats = true, durability = true },
    colors = {
        white = { 1, 1, 1 }, gray = { 0.67, 0.67, 0.67 }, dark_gray = { 0.4, 0.4, 0.4 },
        blue = { 0.45, 0.52, 1.0 }, green = { 0.38, 0.9, 0.38 }, aqua = { 0.33, 1, 1 },
        yellow = { 1, 1, 0.33 }, purple = { 1, 0.45, 1 }, red = { 1, 0.4, 0.4 },
    },
    -- How fast a type of tool swings (attacks per second), unless its definition has attack_speed
    attack_speed = { sword = 1.6, axe = 1.0, pickaxe = 1.2, shovel = 1.0, hoe = 1.0, scythe = 1.0, shears = 1.0 },
    default_attack_speed = 4.0,       -- a hand, and anything else
}
survival.tooltip = tip

local providers = {}
local rarities = {}
local extras = {}

local RARITY_COLOR = { common = tip.colors.white, uncommon = tip.colors.yellow, rare = tip.colors.aqua, epic = tip.colors.purple }
local BUMP = { common = "rare", uncommon = "rare", rare = "epic", epic = "epic" }       -- an enchanted item is a step up, as in Minecraft

local SLOT_TITLE = { head = "Head", chest = "Body", legs = "Legs", feet = "Feet", glove_left = "Hands", glove_right = "Hands",
                     glove = "Hands", pet = "Pet", backpack = "Back" }
local SLOT_LABEL = { pet = "Pet", head = "Head", chest = "Chestplate", legs = "Leggings", feet = "Boots", glove_left = "Left Glove",
                     glove_right = "Right Glove", backpack = "Backpack" }
function survival.slot_label(slot) return SLOT_LABEL[slot] or (slot:gsub("_", " ")) end

function survival.register_tooltip(fn) providers[#providers + 1] = fn end
function survival.set_rarity(item, rarity) rarities[item] = rarity end
function survival.set_tooltip(item, lines) extras[item] = lines end

local function roman(n)
    local map = { { 10, "X" }, { 9, "IX" }, { 5, "V" }, { 4, "IV" }, { 1, "I" } }
    local out = ""
    for _, p in ipairs(map) do while n >= p[1] do out = out .. p[2]; n = n - p[1] end end
    return out
end

local function number(n)
    if math.abs(n - math.floor(n + 0.5)) < 0.05 then return tostring(math.floor(n + 0.5)) end
    return string.format("%.1f", n)
end

local function pretty(name)
    return (name:gsub("_", " "):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local function hotbar_slot(stack)
    local id = stack.slot
    return type(id) == "string" and tonumber(id:match("^h(%d+)$")) or nil
end

local function modifiers_of(stack)
    local slot = hotbar_slot(stack)
    if not (slot and tools and tools.get_modifiers) then return nil end
    local ok, m = pcall(tools.get_modifiers, slot)
    if not ok or type(m) ~= "table" or next(m) == nil then return nil end
    -- (a modifier registered with hidden = true does its work but is never listed: forgecraft keeps a tool's part stats this way)
    local shown = {}
    for name, level in pairs(m) do
        local def = tools.get_modifier and tools.get_modifier(name)
        if not (def and def.hidden) then shown[name] = level end
    end
    if next(shown) == nil then return nil end
    return shown
end

-- ---------------------------------------------------------------------------
-- The built-in providers (in this order)
-- ---------------------------------------------------------------------------
local builtin = {}

builtin[#builtin + 1] = function(stack)                       -- the name
    if not tip.show.name then return nil end
    local text = (engine.get_block_description and engine.get_block_description(stack.name)) or pretty(stack.name)
    local rarity = rarities[stack.name] or "common"
    if modifiers_of(stack) then rarity = BUMP[rarity] end
    return { text = text, color = RARITY_COLOR[rarity] or tip.colors.white }
end

builtin[#builtin + 1] = function(stack)                       -- enchantments / modifiers
    if not tip.show.enchantments then return nil end
    local mods = modifiers_of(stack)
    if not mods then return nil end
    local names = {}
    for name in pairs(mods) do names[#names + 1] = name end
    table.sort(names)
    local lines = {}
    for _, name in ipairs(names) do
        local def = tools.get_modifier and tools.get_modifier(name)
        local title = def and def.title or pretty(name)
        local level = mods[name]
        local max = def and def.max_level or 1
        lines[#lines + 1] = { text = max > 1 and (title .. " " .. roman(level)) or title, color = tip.colors.gray }
    end
    return lines
end

builtin[#builtin + 1] = function(stack)                       -- armour: which slot and how many points
    if not tip.show.armor or not survival.get_equipment_def then return nil end
    local def = survival.get_equipment_def(stack.name)
    if not def then return nil end
    local slot = def.slot or (def.slots and def.slots[1])
    local title = SLOT_TITLE[def.slots and "glove" or slot] or "Worn"
    local lines = { { text = "When on " .. title .. ":", color = tip.colors.gray, gap = true } }
    if (def.armor or 0) > 0 then lines[#lines + 1] = { text = "+" .. number(def.armor) .. " Armor", color = tip.colors.blue } end
    return lines
end

builtin[#builtin + 1] = function(stack)                       -- tools and weapons: attack damage and speed
    if not tip.show.stats or not (tools and tools.is_tool and tools.is_tool(stack.name)) then return nil end
    local def = tools.get(stack.name)
    local damage = tools.damage_of and tools.damage_of(stack.name, hotbar_slot(stack)) or def.damage or 0
    local speed = def.attack_speed or tip.attack_speed[def.type] or tip.default_attack_speed
    return {
        { text = "When in Main Hand:", color = tip.colors.gray, gap = true },
        { text = " " .. number(damage + 1) .. " Attack Damage", color = tip.colors.green },     -- +1: the hand's own punch, as in Minecraft
        { text = " " .. number(speed) .. " Attack Speed", color = tip.colors.green },
    }
end

builtin[#builtin + 1] = function(stack)                       -- durability
    if not tip.show.durability or not (tools and tools.is_tool and tools.is_tool(stack.name)) then return nil end
    local max = tools.max_wear and tools.max_wear(stack.name) or 0
    if max <= 0 then return nil end
    local slot = hotbar_slot(stack)
    local left = max
    if slot and tools.remaining then left = tools.remaining(slot) or max end
    if slot and tools.get_wear then max = left + (tools.get_wear(slot) or 0) end            -- (modifiers can change the real maximum)
    return { text = "Durability: " .. left .. " / " .. max, color = tip.colors.gray, gap = true }
end

builtin[#builtin + 1] = function(stack)                       -- lines set for this one item
    local lines = extras[stack.name]
    if not lines then return nil end
    local out = {}
    for i, l in ipairs(lines) do
        if type(l) == "string" then l = { text = l, color = tip.colors.dark_gray } else l = { text = l.text, color = l.color, gap = l.gap } end
        if i == 1 and l.gap == nil then l.gap = true end
        out[#out + 1] = l
    end
    return out
end

-- ---------------------------------------------------------------------------
-- Putting the lines together
-- ---------------------------------------------------------------------------
local function add(out, result)
    if result == nil then return end
    if type(result) == "string" then out[#out + 1] = { text = result, color = tip.colors.gray }; return end
    if result.text then out[#out + 1] = { text = result.text, color = result.color or tip.colors.gray, gap = result.gap }; return end
    for _, l in ipairs(result) do add(out, l) end
end

function survival.get_tooltip(stack)
    local out = {}
    for _, fn in ipairs(builtin) do
        local ok, result = pcall(fn, stack)
        if ok then add(out, result) end
    end
    for _, fn in ipairs(providers) do
        local ok, result = pcall(fn, stack)
        if ok then add(out, result)
        else print("[Tooltip] " .. tostring(result)) end
    end
    return out
end

-- Draws lines next to the pointer, kept on the screen. S = the screen's scale (the inventory's pixel size)
function survival.draw_tooltip(lines, mx, my, W, H, S)
    if not lines or #lines == 0 then return end
    S = S or 2
    local scale = S * 0.32
    local th = ui.text_height(scale)
    local pad, line_gap, section_gap = 4 * S, 2 * S, 3 * S
    local w, h = 0, pad * 2
    for i, l in ipairs(lines) do
        w = math.max(w, ui.text_width(l.text, scale))
        h = h + th + (i < #lines and line_gap or 0) + ((l.gap and i > 1) and section_gap or 0)
    end
    w = w + pad * 2
    local x, y = mx + 12 * S, my - 12 * S
    if x + w > W - 2 then x = mx - 12 * S - w end
    if x < 2 then x = 2 end
    if y + h > H - 2 then y = H - 2 - h end
    if y < 2 then y = 2 end
    -- the box: dark with a purple edge (Minecraft's)
    ui.draw_rect(x, y, w, h, 0.07, 0.0, 0.12, 0.94)
    local b = math.max(1, math.floor(S * 0.6))
    ui.draw_rect(x, y, w, b, 0.32, 0.12, 0.62, 0.95)
    ui.draw_rect(x, y + h - b, w, b, 0.2, 0.06, 0.4, 0.95)
    ui.draw_rect(x, y, b, h, 0.28, 0.1, 0.55, 0.95)
    ui.draw_rect(x + w - b, y, b, h, 0.28, 0.1, 0.55, 0.95)
    local ty = y + pad
    for i, l in ipairs(lines) do
        if l.gap and i > 1 then ty = ty + section_gap end
        local c = l.color or tip.colors.white
        local baseline = ty + th                                           -- draw_text's y is the BASELINE of the text
        ui.draw_text(l.text, x + pad + 1, baseline + 1, scale, c[1] * 0.2, c[2] * 0.2, c[3] * 0.2)     -- the shadow
        ui.draw_text(l.text, x + pad, baseline, scale, c[1], c[2], c[3])
        ty = ty + th + line_gap
    end
end

return tip
