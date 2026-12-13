-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/part_builder.lua: the part builder's screen. Choose a part on the left, click a material in your inventory (wood, stone, bone, diamond:
-- planks, cobble, bone, diamond), click the part on the right to build it. Metal parts are cast in the smeltery instead (parts.lua).
-- Nothing is taken from you until you click the finished part.
local F = forgecraft
local P = F.parts
local fui = require("forge_ui")
local RED = { 0.7, 0.1, 0.1 }

local form = fui.form{ id = "forgecraft:part_builder", width = 11.2, height = 12.9, draw = function(D, f, state)
    state.kind = state.kind or P.kinds[1].name
    D.panel(0, 0, 11.2, 12.9)
    D.label(0.3, 0.15, "Part Builder", 0.55)
    -- the parts
    for i, k in ipairs(P.kinds) do
        local y = 0.95 + (i - 1) * 1.05
        local sel = state.kind == k.name
        D.sunken(0.3, y, 4.1, 0.95, sel and { 0.7, 0.62, 0.3, 1 } or { 0.5, 0.5, 0.55, 1 })
        if D.hovered(0.3, y, 4.1, 0.95) then D.rect(0.35, y + 0.05, 4.0, 0.85, { 1, 1, 1, 0.2 }) end
        D.slot(0.38, y + 0.08, 0.8, P.part_name(k.name, "wood"), nil, nil)
        D.label(1.35, y + 0.28, k.title, 0.42, { 1, 1, 1 })
        if D.click(1.2, y, 3.2, 0.95) then state.kind = k.name; state.msg = nil end
    end
    local kind = P.by_name[state.kind]
    -- material -> part
    D.label(5.0, 0.95, "Material", 0.42)
    D.label(8.6, 0.95, "Part", 0.42)
    local matname = state.item
    local have = matname and P.count(matname) or 0
    if D.slot(5.0, 1.4, 1.3, matname, have > 0 and have or nil, matname) and matname then state.item = nil; matname = nil end
    D.rect(6.55, 1.95, 1.7, 0.18, { 0.3, 0.3, 0.3, 1 })
    for i = 0, 3 do D.rect(8.0 - i * 0.12, 1.65 + i * 0.1, 0.12, 0.8 - i * 0.2, { 0.3, 0.3, 0.3, 1 }) end
    local part, cost = nil, nil
    if matname then part, cost = P.build(state.kind, matname, have) end
    local why = (not part) and cost or nil
    local preview = part
    if not preview and matname then
        local mat = P.builder_items[matname]
        if mat and P.can_make(state.kind, mat) then preview = P.part_name(state.kind, mat) end
    end
    local click = D.slot(8.6, 1.4, 1.3, preview, nil, preview and (F.materials[P.builder_items[matname]].title .. " " .. kind.title) or nil, { dim = part == nil })
    if click then
        if not part then state.msg = why or "choose a material first"
        else
            local built, err = P.build_part(state.kind, matname)
            state.msg = built and ("Built " .. built:gsub("^forgecraft:part_", "")) or err
        end
    end
    -- what it takes
    D.label(5.0, 3.2, "Costs " .. kind.cost .. (kind.cost == 1 and " item." or " items."), 0.38)
    if matname then D.label(5.0, 3.75, string.format("You have %d.", have), 0.38) end
    D.label(5.0, 4.5, "Wood: planks   Stone: cobblestone", 0.34, { 0.35, 0.35, 0.35 })
    D.label(5.0, 4.95, "Bone: bone   Diamond: diamond", 0.34, { 0.35, 0.35, 0.35 })
    D.label(5.0, 5.4, "Metal parts are cast in a smeltery.", 0.34, { 0.35, 0.35, 0.35 })
    if state.msg then D.label(5.0, 6.15, state.msg, 0.4, RED) end
    fui.inventory(D, 1.1, 8.55, function(name)
        if P.builder_items[name] then state.item = name; state.msg = nil
        else state.msg = name .. " can't be used to build parts" end
    end)
end }
function F.open_part_builder() form:open({}) end
