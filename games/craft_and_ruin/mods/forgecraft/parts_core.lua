-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/parts_core.lua: tool parts, plain Lua (stage 3). Given the core F (materials, tool types), it knows
--   * the kinds of part (pickaxe head, axe head, shovel head, sword blade, handle, binding) and what each costs,
--   * which items the part builder turns into parts (wood, stone, bone, diamond: not the metals, those are cast in the smeltery),
--   * the part items' names (forgecraft:part_<kind>_<material>) and the casts that make them,
--   * how a tool station checks three parts and what tool they make.
-- Another mod adds a material with F.add_material and the part items follow (call P.refresh() after adding one).
return function(F)
    local P = {}
    P.kinds = {}               -- list of { name, role = "head"|"handle"|"binding", tool = tool type (heads), cost = items, title }
    P.by_name = {}
    P.builder_items = {}       -- item -> material (what the part builder takes)
    P.INGOT = 144

    local function add_kind(name, role, tool, cost, title)
        local k = { name = name, role = role, tool = tool, cost = cost, title = title }
        P.kinds[#P.kinds + 1] = k
        P.by_name[name] = k
    end
    function P.refresh()
        P.kinds, P.by_name, P.builder_items = {}, {}, {}
        local order = {}
        for name, t in pairs(F.tool_types) do order[#order + 1] = name end
        table.sort(order)
        for _, tool in ipairs(order) do
            local t = F.tool_types[tool]
            add_kind(t.head, "head", tool, t.cost.head, (tool:gsub("^%l", string.upper)) .. (t.head:find("blade") and " Blade" or " Head"))
        end
        add_kind("handle", "handle", nil, 1, "Tool Handle")
        add_kind("binding", "binding", nil, 1, "Binding")
        for name, m in pairs(F.materials) do
            -- by hand: a material with an item to make it from and no liquid (wood, stone, bone, diamond)
            if m.source and not m.fluid then P.builder_items[m.source] = name end
        end
    end
    P.refresh()

    function P.part_name(kind, material) return "forgecraft:part_" .. kind .. "_" .. material end
    function P.cast_name(kind) return "forgecraft:cast_" .. kind end
    function P.cast_amount(kind) local k = P.by_name[kind]; return k and k.cost * P.INGOT or nil end

    -- "forgecraft:part_pickaxe_head_iron" -> "pickaxe_head", "iron"
    function P.parse(item)
        if type(item) ~= "string" then return nil end
        local rest = item:match("^forgecraft:part_(.+)$")
        if not rest then return nil end
        for _, k in ipairs(P.kinds) do
            local mat = rest:match("^" .. k.name .. "_(.+)$")
            if mat and F.materials[mat] then return k.name, mat end
        end
    end

    -- can this material make this part at all?
    function P.can_make(kind, material)
        local k, m = P.by_name[kind], F.materials[material]
        return k ~= nil and m ~= nil and m[k.role] ~= nil
    end

    -- All the part items: list of { name, kind, material, title }
    function P.all_parts()
        local out = {}
        for _, mat in ipairs(F.order) do
            for _, k in ipairs(P.kinds) do
                if P.can_make(k.name, mat) then
                    out[#out + 1] = { name = P.part_name(k.name, mat), kind = k.name, material = mat, title = F.materials[mat].title .. " " .. k.title }
                end
            end
        end
        return out
    end

    -- The part builder: what `count` of `item` makes for this kind of part -> part item, cost, or nil, why
    function P.build(kind, item, count)
        local k = P.by_name[kind]
        if not k then return nil, "no part called " .. tostring(kind) end
        local mat = P.builder_items[item]
        if not mat then return nil, tostring(item) .. " can't be used to build parts by hand" end
        if not P.can_make(kind, mat) then return nil, mat .. " can't make a " .. k.title end
        if (count or 0) < k.cost then return nil, "needs " .. k.cost .. " of " .. item end
        return P.part_name(kind, mat), k.cost
    end

    -- What a casting table makes when it is poured with `fluid` for the cast of `kind`: the part item, or nil
    function P.cast_product(kind, fluid)
        local m = F.materials[fluid]
        if m and m.fluid and P.can_make(kind, fluid) then return P.part_name(kind, fluid) end
    end

    -- The tool station: three part items for a tool type -> { tool_type, parts = { head=, handle=, binding= } } or nil, why
    function P.assemble(tool_type, head_item, handle_item, binding_item)
        local t = F.tool_types[tool_type]
        if not t then return nil, "no tool type called " .. tostring(tool_type) end
        local hk, hm = P.parse(head_item)
        if not hk then return nil, "needs a " .. t.head:gsub("_", " ") end
        if hk ~= t.head then return nil, "that head does not fit a " .. tool_type end
        local dk, dm = P.parse(handle_item)
        if dk ~= "handle" then return nil, "needs a handle" end
        local bk, bm = P.parse(binding_item)
        if bk ~= "binding" then return nil, "needs a binding" end
        local parts = { head = hm, handle = dm, binding = bm }
        local stats, why = F.stats(tool_type, parts)
        if not stats then return nil, why end
        return { tool_type = tool_type, parts = parts, stats = stats }
    end

    return P
end
