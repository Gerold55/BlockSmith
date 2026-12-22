-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft: our parts-based tools. Stage 1 (this file): materials, parts and tool stats, and the forged tools themselves.
-- See docs/guides/forgecraft.md. Stats live in core.lua (plain Lua); this file is the engine side.
--
--   forgecraft.add_material{ name = "ruby", head = { durability = 800, speed = 7, attack = 3, level = 3 }, handle = {...}, binding = {...} }
--   forgecraft.make_tool("pickaxe", { head = "iron", handle = "wood", binding = "bronze" }) -> item text "forgecraft:pickaxe_iron|forge_speed=100,..."
--   forgecraft.give("pickaxe", parts)           put one in the player's hotbar
--   forgecraft.describe(item_text) -> { head=, handle=, binding=, durability=, speed=, attack=, level= }  (what a tool is made of)
--   /forge pickaxe iron wood bronze             an operator gets one (until the part builder exists in stage 3)

local core = require("forgecraft_core")
local define_materials = require("forgecraft_materials")
forgecraft = forgecraft or {}
local F = forgecraft
for k, v in pairs(core) do F[k] = v end
define_materials(F)

local function has_item(name) return engine.get_block_def and engine.get_block_def(name) ~= nil end

-- ---- the hidden enchantments that carry a tool's handle and binding ---------------------------------------------------------
-- A head material is an engine tool tier with the head's own numbers. What the handle and binding change is kept in the stack as two
-- percentages. They are enchantments flagged hidden (they work, tooltips never list them) that no table can roll or anvil apply.
if enchantments and enchantments.register then
    enchantments.register("forge_speed", { title = "Forged speed", hidden = true, max_level = 100000, applies_to = function() return false end,
        speed = function(level) return level / 100 end })
    enchantments.register("forge_durability", { title = "Forged durability", hidden = true, max_level = 100000, applies_to = function() return false end,
        durability = function(level) return level / 100 end })
end

-- ---- the tools: one item for each tool type and head material -----------------------------------------------------------------
F.tool_names = {}
local TYPE_LABEL = { pickaxe = "Pickaxe", axe = "Axe", shovel = "Shovel", sword = "Sword" }
for _, mat in ipairs(F.list_materials("head")) do
    local m = F.materials[mat]
    tools.register_tier("forgecraft_" .. mat, { level = m.head.level, speed = m.head.speed, durability = m.head.durability, damage = m.head.attack })
    for kind, ty in pairs(F.tool_types) do
        local name = "forgecraft:" .. kind .. "_" .. mat
        tools.register{ name = name, type = kind, tier = "forgecraft_" .. mat, image = "forgecraft_" .. kind .. "_" .. mat .. ".png" }
        if engine.override_block then pcall(engine.override_block, name, { description = "Forged " .. m.title .. " " .. (TYPE_LABEL[kind] or kind) }) end
        F.tool_names[#F.tool_names + 1] = name
    end
end
table.sort(F.tool_names)

-- The data text a tool carries for these parts (nil, why if the parts don't fit)
function F.meta_for(tool_type, parts)
    local p, why = F.percentages(tool_type, parts)
    if not p then return nil, why end
    local meta = ""
    meta = enchantments.with(meta, "forge_speed", p.speed)
    meta = enchantments.with(meta, "forge_durability", p.durability)
    meta = tools.with_data(meta, "head", parts.head)
    meta = tools.with_data(meta, "handle", parts.handle)
    meta = tools.with_data(meta, "binding", parts.binding)
    return meta, p.stats
end

function F.make_tool(tool_type, parts)
    parts = parts or {}
    parts.handle = parts.handle or F.default_handle
    parts.binding = parts.binding or F.default_binding
    local meta, stats = F.meta_for(tool_type, parts)
    if not meta then return nil, stats end
    return "forgecraft:" .. tool_type .. "_" .. parts.head .. "|" .. meta, stats
end

function F.give(tool_type, parts)
    local item, stats = F.make_tool(tool_type, parts)
    if not item then return false, stats end
    return engine.give_item(item), stats
end

-- what a tool item text (or a stack's data text) is made of and what that makes it
function F.describe(item_text)
    local name, meta = item_text:match("^([^|]*)|?(.*)$")
    local data = tools.read_data(meta)
    local kind = name:match("^forgecraft:([%a]+)_")
    if not (kind and data.head and data.handle and data.binding) then return nil end
    return F.stats(kind, { head = data.head, handle = data.handle, binding = data.binding })
end

-- ---- the tooltip: what the tool is made of (for a stack in the hotbar, whose data holds the parts) -------------------------------
if survival and survival.register_tooltip then
    survival.register_tooltip(function(stack)
        if not stack.name:find("^forgecraft:") then return nil end
        local slot = type(stack.slot) == "string" and tonumber(stack.slot:match("^h(%d+)$")) or nil
        local data = slot and tools.data(slot) or {}
        local head = data.head or stack.name:match("_([%a]+)$")
        local function title(n) local m = F.materials[n]; return m and m.title or tostring(n) end
        local lines = { { text = "Head: " .. title(head), color = { 0.75, 0.75, 0.75 }, gap = true } }
        if data.handle then lines[#lines + 1] = { text = "Handle: " .. title(data.handle), color = { 0.75, 0.75, 0.75 } } end
        if data.binding then lines[#lines + 1] = { text = "Binding: " .. title(data.binding), color = { 0.75, 0.75, 0.75 } } end
        local m = F.materials[head]
        if m and m.head then lines[#lines + 1] = { text = "Harvest level " .. m.head.level, color = { 0.4, 0.8, 1 } } end
        return lines
    end)
end

-- ---- /forge <type> <head> [handle] [binding]  (operators; the part builder replaces this in stage 3) ------------------------
if chat and chat.register_command then
    chat.register_command("forge", "/forge <type> <head> [handle] [binding]", "Give yourself a forged tool made of the parts you choose")
end
events.on("chat_command", function(e)
    local args = {}
    for w in e.text:gmatch("%S+") do args[#args + 1] = w end
    if args[1] ~= "forge" then return false end
    local say = e.reply or function(t) if chat and chat.send then chat.send(t) end end
    if e.is_operator == false then say("Only operators can use /forge"); return true end
    if not args[2] then
        say("/forge <" .. table.concat((function() local t = {} for k in pairs(F.tool_types) do t[#t + 1] = k end table.sort(t) return t end)(), "|") .. "> <head> [handle] [binding]")
        say("heads: " .. table.concat(F.list_materials("head"), ", ") .. " | handles: " .. table.concat(F.list_materials("handle"), ", "))
        return true
    end
    local ok, stats = F.give(args[2], { head = args[3], handle = args[4], binding = args[5] })
    if not ok then say("Can't forge that: " .. tostring(stats)); return true end
    say(string.format("Forged: %d uses, speed %.1f, attack %.1f, level %d", stats.durability, stats.speed, stats.attack, stats.level))
    return true
end)

if creative and creative.register_tab then
    creative.register_tab({ name = "Forged tools", icon = "forgecraft_pickaxe_iron.png", items = F.tool_names })
end

local ok, err = pcall(require, "smeltery")
if not ok then print("[Forgecraft] smeltery failed to load: " .. tostring(err)) end

local ok2, err2 = pcall(require, "parts")
if not ok2 then print("[Forgecraft] parts failed to load: " .. tostring(err2)) end

print("[Forgecraft] Ready: " .. #F.list_materials() .. " materials, " .. #F.tool_names .. " forged tools")
