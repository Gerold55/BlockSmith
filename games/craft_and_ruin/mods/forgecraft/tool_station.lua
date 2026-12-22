-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/tool_station.lua: the tool station's screen. Choose a tool, click a head, a handle and a binding in your inventory, read what the tool will be,
-- click it to build. The three parts are only taken from you when you click the finished tool.
local F = forgecraft
local P = F.parts
local fui = require("forge_ui")
local RED = { 0.7, 0.1, 0.1 }
local TOOLS = {}
for name in pairs(F.tool_types) do TOOLS[#TOOLS + 1] = name end
table.sort(TOOLS)
local function title(m) return F.materials[m] and F.materials[m].title or tostring(m) end
local function cap(s) return (s:gsub("^%l", string.upper)) end

local form = fui.form{ id = "forgecraft:tool_station", width = 11.2, height = 11.9, draw = function(D, f, state)
    state.tool = state.tool or TOOLS[1]
    D.panel(0, 0, 11.2, 11.9)
    D.label(0.3, 0.15, "Tool Station", 0.55)
    for i, name in ipairs(TOOLS) do
        local y = 0.95 + (i - 1) * 1.05
        local sel = state.tool == name
        D.sunken(0.3, y, 3.6, 0.95, sel and { 0.7, 0.62, 0.3, 1 } or { 0.5, 0.5, 0.55, 1 })
        if D.hovered(0.3, y, 3.6, 0.95) then D.rect(0.35, y + 0.05, 3.5, 0.85, { 1, 1, 1, 0.2 }) end
        D.slot(0.38, y + 0.08, 0.8, "forgecraft:" .. name .. "_iron", nil, nil)
        D.label(1.35, y + 0.28, cap(name), 0.42, { 1, 1, 1 })
        if D.click(1.2, y, 2.7, 0.95) then state.tool = name; state.msg = nil end
    end
    local t = F.tool_types[state.tool]
    -- the three parts and the tool
    local roles = { { "head", 4.3 }, { "handle", 5.65 }, { "binding", 7.0 } }
    for _, r in ipairs(roles) do
        local role, x = r[1], r[2]
        D.label(x, 0.95, cap(role), 0.38)
        local item = state[role]
        if item and P.count(item) < 1 then state[role] = nil; item = nil end
        if D.slot(x, 1.4, 1.2, item, nil, item) and item then state[role] = nil end
    end
    local result, why = P.assemble(state.tool, state.head, state.handle, state.binding)
    D.label(8.7, 0.95, "Tool", 0.38)
    local preview = result and ("forgecraft:" .. state.tool .. "_" .. result.parts.head) or nil
    if D.slot(8.7, 1.4, 1.2, preview, nil, preview and ("Forged " .. title(result.parts.head) .. " " .. cap(state.tool)) or nil, { dim = result == nil }) then
        if not result then state.msg = why
        else
            local tool, err = P.craft_tool(state.tool, state.head, state.handle, state.binding)
            state.msg = tool and ("Built a " .. title(result.parts.head) .. " " .. state.tool .. ".") or err
        end
    end
    -- what it will be
    if result then
        local s = result.stats
        D.label(4.3, 3.1, string.format("%s %s", title(s.head), cap(state.tool)), 0.5, { 0.15, 0.15, 0.15 })
        D.label(4.3, 3.8, string.format("Head %s   Handle %s   Binding %s", title(s.head), title(s.handle), title(s.binding)), 0.34)
        D.label(4.3, 4.5, string.format("Durability   %d", s.durability), 0.42)
        D.label(4.3, 5.1, string.format("Mining speed   %.1f", s.speed), 0.42)
        D.label(4.3, 5.7, string.format("Attack   %.1f", s.attack), 0.42)
        D.label(4.3, 6.3, string.format("Harvest level   %d", s.level), 0.42)
    else
        D.label(4.3, 3.1, "Needs a head, a handle and a binding.", 0.4, { 0.35, 0.35, 0.35 })
        if state.head or state.handle or state.binding then D.label(4.3, 3.8, why or "", 0.36, { 0.35, 0.35, 0.35 }) end
    end
    if state.msg then D.label(4.3, 6.85, state.msg, 0.4, RED) end
    fui.inventory(D, 1.1, 7.45, function(name)
        local kind = P.parse(name)
        if not kind then state.msg = name .. " is not a tool part"; return end
        local k = P.by_name[kind]
        state.msg = nil
        if k.role == "head" then state.tool = k.tool end
        state[k.role] = name
    end)
end }
function F.open_tool_station() form:open({}) end
