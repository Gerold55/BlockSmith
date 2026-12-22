-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/smeltery_core.lua: the smeltery's rules, in plain Lua (no engine), so tests/smeltery_test.lua can run them alone.
--
-- A smeltery is a hollow box of seared blocks with an open top. Things dropped into it heat up, melt into liquid metal that fills its
-- tank, liquids that make an alloy mix by themselves, and the liquid is poured out through a drain into casting tables and basins.
-- This file has: the tables (liquids, what melts into what, alloys, casts), the structure check (with error reports), and the state
-- of one smeltery (slots, tank) with the step that heats, melts, alloys and drains.
--
-- Units: liquid is counted in mB, like Tinkers' Construct: an ingot is 144, a nugget 16, a block of metal 1296.
-- Heat: degrees. Fuel has a temperature (lava 1000); a slot heats towards it and melts once it reaches the item's melting point.

local S = {}

S.INGOT, S.NUGGET, S.BLOCK = 144, 16, 1296
S.heat_rate = 40            -- degrees a slot warms each second
S.cool_rate = 20            -- degrees it loses when there is no fuel
S.fuel_use = 12             -- mB of fuel burned each second while something is melting
S.max_width = 9             -- the biggest interior, in blocks (each side)
S.max_height = 12
S.alloy_step = 16           -- alloys are made in portions of this many mB of the smallest part (a nugget)

S.CAPACITY_PER_BLOCK = 576   -- mB of liquid each inside block holds (4 ingots)
S.fluids = {}               -- name -> { title, color = {r,g,b}, ingot = item, block = item }
S.melting = {}              -- item -> { fluid, amount, temp }
S.alloys = {}               -- list of { result, out = parts out, parts = { fluid = parts in, ... } }
S.casts = {}                -- cast item -> { amount, time, product = function(fluid) -> item, count }
S.fuels = {}                -- fluid -> { temp, use }  (what a seared tank next to the smeltery burns)

function S.add_fluid(def)
    assert(type(def) == "table" and def.name, "smeltery.add_fluid{ name, title, color, ingot, block }")
    S.fluids[def.name] = { name = def.name, title = def.title or def.name, color = def.color or { 200, 200, 200 }, ingot = def.ingot, block = def.block }
    -- The liquid you SEE inside a formed smeltery (like Tinkers' Construct): 4 heights of a glowing block per liquid, "forgecraft:liquid_<name>_<quarters>".
    -- They are placed and removed by smeltery.lua; they are not solid, not selectable and not in the creative list.
    if engine and engine.register_block and engine.register_model then
        for q = 1, 4 do
            engine.register_model("forgecraft_liquid_" .. def.name .. "_" .. q, { textures = { l = "molten_" .. def.name }, elements = { {
                from = { 0.12, 0.06, 0.12 }, to = { 15.88, q * 4 - 0.06, 15.88 },   -- (a hair inside the cell: faces on the same plane as the glass or the floor would flicker)
                faces = { north = { texture = "#l" }, east = { texture = "#l" }, south = { texture = "#l" }, west = { texture = "#l" }, up = { texture = "#l" }, down = { texture = "#l" } } } } })
            engine.register_block("forgecraft:liquid_" .. def.name .. "_" .. q, { texture = "molten_" .. def.name .. ".png", description = "Molten " .. def.name,
                model = "forgecraft_liquid_" .. def.name .. "_" .. q, transparent = true, walkable = false, selectable = false, hardness = -1, behavior = "solid",
                light = 12, light_color = { (def.color or { 200, 200, 200 })[1] / 255, (def.color or { 200, 200, 200 })[2] / 255, (def.color or { 200, 200, 200 })[3] / 255 },
                in_creative = false })
        end
    end
end
function S.is_liquid_block(n) return type(n) == "string" and n:sub(1, 18) == "forgecraft:liquid_" end
-- add_melting("iron_ore", "iron", 288, 800): the item, the liquid it gives, how much, and the melting point
function S.add_melting(item, fluid, amount, temp)
    assert(S.fluids[fluid], "smeltery.add_melting: no liquid called " .. tostring(fluid))
    S.melting[item] = { fluid = fluid, amount = amount, temp = temp }
end
-- add_alloy("bronze", { copper = 3, tin = 1 }, 4): 3 parts copper and 1 part tin give 4 parts bronze
function S.add_alloy(result, parts, out)
    assert(S.fluids[result], "smeltery.add_alloy: no liquid called " .. tostring(result))
    local total = 0
    for f, n in pairs(parts) do assert(S.fluids[f], "smeltery.add_alloy: no liquid called " .. f); total = total + n end
    S.alloys[#S.alloys + 1] = { result = result, parts = parts, out = out or total }
end
-- add_cast("forgecraft:cast_ingot", { amount = 144, time = 4, product = function(fluid) return S.fluids[fluid].ingot end })
function S.add_cast(cast, def) S.casts[cast] = def end
function S.add_fuel(fluid, temp, use) S.fuels[fluid] = { temp = temp, use = use or S.fuel_use } end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The structure
-- ---------------------------------------------------------------------------------------------------------------------------
-- Which blocks may make the walls and floor (the seared blocks), and which are tanks (they give fuel when they touch the smeltery)
S.wall_blocks = {}
S.tank_blocks = {}
S.drain_blocks = {}
function S.add_wall_block(name, kind)
    S.wall_blocks[name] = true
    if kind == "tank" then S.tank_blocks[name] = true elseif kind == "drain" then S.drain_blocks[name] = true end
end

local function is_air(n) return n == nil or n == "air" or n == "" end

-- S.check_structure(get, cx, cy, cz, fx, fz): the smeltery whose controller is at (cx,cy,cz), its front towards (fx,fz) (one of them 0,
-- the other 1 or -1). get(x,y,z) gives the block name there.
-- Returns { ok = true, box = { x0, y0, z0, x1, y1, z1 } (the inside), volume, tanks = { {x,y,z}.. }, drains = { {x,y,z}.. } }
-- or { ok = false, errors = { { x, y, z, text }, ... } } (the first problems found, so the player can see what to fix).
function S.check_structure(get, cx, cy, cz, fx, fz)
    local errors = {}
    local function err(x, y, z, text) if #errors < 12 then errors[#errors + 1] = { x = x, y = y, z = z, text = text } end end
    local function wall_ok(x, y, z) return S.wall_blocks[get(x, y, z)] == true end
    local function wall_problem(x, y, z, what)
        local n = get(x, y, z)
        if is_air(n) then err(x, y, z, what .. " is missing here")
        else err(x, y, z, what .. ": " .. n .. " cannot be part of a smeltery") end
    end

    local sx, sy, sz = cx - fx, cy, cz - fz            -- the cell behind the controller
    if not is_air(get(sx, sy, sz)) then
        err(sx, sy, sz, "the controller must face an empty space (found " .. tostring(get(sx, sy, sz)) .. ")")
        return { ok = false, errors = errors }
    end
    -- the floor: down from there through empty space until a block
    local y0 = sy
    while y0 > sy - S.max_height and is_air(get(sx, y0 - 1, sz)) do y0 = y0 - 1 end
    if not wall_ok(sx, y0 - 1, sz) then
        wall_problem(sx, y0 - 1, sz, "the floor")
        return { ok = false, errors = errors }
    end
    -- the width and depth of the inside, along the controller's row and column at the floor level
    local function extent(dx, dz)
        local n = 0
        while n < S.max_width and is_air(get(sx + dx * (n + 1), y0, sz + dz * (n + 1))) do n = n + 1 end
        return n
    end
    local west, east, north, south = extent(-1, 0), extent(1, 0), extent(0, -1), extent(0, 1)
    if west + east + 1 > S.max_width or north + south + 1 > S.max_width then
        err(sx, y0, sz, "too big: an inside can be at most " .. S.max_width .. " blocks wide")
        return { ok = false, errors = errors }
    end
    local x0, x1, z0, z1 = sx - west, sx + east, sz - north, sz + south
    -- how many layers have a complete ring of walls
    local function ring_problems(y, report)
        local bad = 0
        local function need(x, z)
            if not wall_ok(x, y, z) then bad = bad + 1; if report then wall_problem(x, y, z, "a wall") end end
        end
        for x = x0, x1 do need(x, z0 - 1); need(x, z1 + 1) end
        for z = z0, z1 do need(x0 - 1, z); need(x1 + 1, z) end
        return bad
    end
    local h = 0
    while h < S.max_height and ring_problems(y0 + h, false) == 0 do h = h + 1 end
    if h == 0 or sy >= y0 + h then
        ring_problems(y0 + h, true)                      -- the first layer that is not finished
        if sy >= y0 + h and h > 0 and #errors == 0 then err(cx, cy, cz, "the walls do not reach up to the controller") end
        return { ok = false, errors = errors }
    end
    -- the floor under the whole inside, and nothing in the way inside
    for x = x0, x1 do
        for z = z0, z1 do
            if not wall_ok(x, y0 - 1, z) then wall_problem(x, y0 - 1, z, "the floor") end
            for y = y0, y0 + h - 1 do
                local n = get(x, y, z)
                if not is_air(n) and not (n:find("lava", 1, true) or n:find("water", 1, true)) then err(x, y, z, "something is in the way inside: " .. n) end
            end
        end
    end
    if #errors > 0 then return { ok = false, errors = errors } end

    -- tanks and drains: in the walls and floor, or touching them from outside
    local tanks, drains, seen = {}, {}, {}
    local function note(x, y, z)
        local k = x .. "," .. y .. "," .. z
        if seen[k] then return end
        seen[k] = true
        local n = get(x, y, z)
        if S.tank_blocks[n] then tanks[#tanks + 1] = { x = x, y = y, z = z } end
        if S.drain_blocks[n] then drains[#drains + 1] = { x = x, y = y, z = z } end
    end
    local function inside(x, y, z) return x >= x0 and x <= x1 and z >= z0 and z <= z1 and y >= y0 and y <= y0 + h - 1 end
    for x = x0 - 2, x1 + 2 do
        for z = z0 - 2, z1 + 2 do
            for y = y0 - 2, y0 + h do
                if not inside(x, y, z) then note(x, y, z) end
            end
        end
    end
    -- (only tanks that touch a wall or the floor count: a tank two blocks away is not part of it)
    local touching = {}
    for _, t in ipairs(tanks) do
        local near = false
        for _, d in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
            local nx, ny, nz = t.x + d[1], t.y + d[2], t.z + d[3]
            if inside(nx, ny, nz) then near = true break end
            -- touching a wall block that touches the inside
            for _, e in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
                if wall_ok(nx, ny, nz) and inside(nx + e[1], ny + e[2], nz + e[3]) then near = true break end
            end
            if near then break end
        end
        if near then touching[#touching + 1] = t end
    end
    local wall_drains = {}
    for _, d in ipairs(drains) do
        local near = false
        for _, e in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
            if inside(d.x + e[1], d.y + e[2], d.z + e[3]) then near = true break end
        end
        if near then wall_drains[#wall_drains + 1] = d end
    end
    return { ok = true, box = { x0, y0, z0, x1, y0 + h - 1, z1 }, volume = (x1 - x0 + 1) * (z1 - z0 + 1) * h,
             width = x1 - x0 + 1, depth = z1 - z0 + 1, height = h, tanks = touching, drains = wall_drains }
end

function S.describe_errors(res)
    if res.ok then return { "The smeltery is complete." } end
    local lines = {}
    for _, e in ipairs(res.errors) do lines[#lines + 1] = string.format("(%d, %d, %d) %s", e.x, e.y, e.z, e.text) end
    return lines
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- One smeltery's state
-- ---------------------------------------------------------------------------------------------------------------------------
-- { slots = { { item, count, heat }, ... (a slot is an empty table when it has nothing) }, tank = { { fluid, amount }, ... }, capacity, selected }
function S.new(volume)
    local sm = { slots = {}, tank = {}, capacity = volume * S.CAPACITY_PER_BLOCK, selected = nil }
    for i = 1, volume do sm.slots[i] = {} end
    return sm
end

-- the smeltery got bigger or smaller: the slots follow (a slot's contents that no longer fit are returned)
function S.resize(sm, volume)
    local lost = {}
    for i = volume + 1, #sm.slots do
        local s = sm.slots[i]
        if s and s.item then lost[#lost + 1] = { item = s.item, count = s.count } end
        sm.slots[i] = nil
    end
    for i = #sm.slots + 1, volume do sm.slots[i] = {} end
    sm.capacity = volume * S.CAPACITY_PER_BLOCK
    return lost
end

function S.total(sm) local t = 0 for _, f in ipairs(sm.tank) do t = t + f.amount end return t end
function S.amount(sm, fluid) for _, f in ipairs(sm.tank) do if f.fluid == fluid then return f.amount end end return 0 end

-- put liquid in the tank (what fits); returns how much went in
function S.fill(sm, fluid, amount)
    amount = math.min(amount, sm.capacity - S.total(sm))
    if amount <= 0 then return 0 end
    for _, f in ipairs(sm.tank) do if f.fluid == fluid then f.amount = f.amount + amount return amount end end
    sm.tank[#sm.tank + 1] = { fluid = fluid, amount = amount }
    return amount
end

-- take liquid out; returns how much came out
function S.drain(sm, fluid, amount)
    for i, f in ipairs(sm.tank) do
        if f.fluid == fluid then
            local n = math.min(amount, f.amount)
            f.amount = f.amount - n
            if f.amount <= 0 then table.remove(sm.tank, i) end
            return n
        end
    end
    return 0
end

-- which liquid a faucet pours: the one chosen in the screen, or else the first one in the tank
function S.pick_fluid(sm)
    if sm.selected and S.amount(sm, sm.selected) > 0 then return sm.selected end
    return sm.tank[1] and sm.tank[1].fluid or nil
end

-- can this go in? (only things that melt); returns how many did not fit. Stacks of one item share a slot (up to `stack`).
function S.insert(sm, item, count, stack)
    stack = stack or 64
    if not S.melting[item] then return count end
    for _, s in ipairs(sm.slots) do
        if count <= 0 then break end
        if s.item == item and s.count < stack then
            local n = math.min(count, stack - s.count); s.count = s.count + n; count = count - n
        end
    end
    for _, s in ipairs(sm.slots) do
        if count <= 0 then break end
        if not s.item then
            local n = math.min(count, stack); s.item, s.count, s.heat = item, n, 0; count = count - n
        end
    end
    return count
end

-- take what is in a slot back out
function S.take(sm, i)
    local s = sm.slots[i]
    if not s or not s.item then return nil end
    local item, count = s.item, s.count
    sm.slots[i] = {}
    return item, count
end

-- Is anything melting? (fuel is only burned then)
function S.heating(sm)
    for _, s in ipairs(sm.slots) do
        if s.item then
            local m = S.melting[s.item]
            if m and s.heat < m.temp then return true end
        end
    end
    return false
end

local function make_alloys(sm)
    local made = false
    for _, a in ipairs(S.alloys) do
        local portions = math.huge
        for f, n in pairs(a.parts) do portions = math.min(portions, math.floor(S.amount(sm, f) / (n * S.alloy_step))) end
        if portions ~= math.huge and portions >= 1 then
            -- as many portions as the room allows (the parts leave, the result comes in)
            local used, out = 0, a.out * S.alloy_step
            for _, n in pairs(a.parts) do used = used + n * S.alloy_step end
            local room = sm.capacity - S.total(sm)
            local fits = used >= out and portions or math.min(portions, math.floor((room + 0) / math.max(1, out - used)))
            portions = math.max(0, math.min(portions, fits))
            if portions >= 1 then
                for f, n in pairs(a.parts) do S.drain(sm, f, n * S.alloy_step * portions) end
                S.fill(sm, a.result, out * portions)
                made = true
            end
        end
    end
    return made
end
S.make_alloys = make_alloys

-- One step of dt seconds with fuel at `fuel_temp` degrees (0 = no fuel). Returns the list of things that melted:
-- { { item, fluid, amount }, ... }
function S.step(sm, dt, fuel_temp)
    local melted = {}
    for _, s in ipairs(sm.slots) do
        if s.item then
            local m = S.melting[s.item]
            if not m then
                -- (it cannot melt: it just sits there)
            elseif fuel_temp > 0 then
                s.heat = math.min(fuel_temp, s.heat + S.heat_rate * dt)
                if s.heat >= m.temp and S.total(sm) + m.amount <= sm.capacity then
                    S.fill(sm, m.fluid, m.amount)
                    melted[#melted + 1] = { item = s.item, fluid = m.fluid, amount = m.amount }
                    s.count = s.count - 1
                    s.heat = 0
                    if s.count <= 0 then s.item, s.count, s.heat = nil, nil, nil end
                end
            else
                s.heat = math.max(0, s.heat - S.cool_rate * dt)
            end
        end
    end
    -- (a slot that has just melted may have emptied: keep the table tidy)
    for i, s in ipairs(sm.slots) do if not s.item then sm.slots[i] = {} end end
    make_alloys(sm)
    return melted
end

-- how far an item is to melting: 0..1 (a slot's bar in the screen)
function S.progress(slot)
    if not slot.item then return 0 end
    local m = S.melting[slot.item]
    if not m then return 0 end
    return math.min(1, (slot.heat or 0) / m.temp)
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Saving a state as text (block data holds text): items and liquids, nothing else
-- ---------------------------------------------------------------------------------------------------------------------------
function S.encode(sm)
    local parts = {}
    for _, s in ipairs(sm.slots) do parts[#parts + 1] = s.item and (s.item .. "*" .. s.count .. "@" .. math.floor(s.heat or 0)) or "-" end
    local tank = {}
    for _, f in ipairs(sm.tank) do tank[#tank + 1] = f.fluid .. "=" .. f.amount end
    return table.concat(parts, ";") .. "|" .. table.concat(tank, ";") .. "|" .. (sm.selected or "")
end
function S.decode(text, volume)
    local sm = S.new(volume)
    local slots, tank, selected = (text or ""):match("^([^|]*)|([^|]*)|?(.*)$")
    if not slots then return sm end
    local i = 0
    for piece in slots:gmatch("[^;]+") do
        i = i + 1
        local item, count, heat = piece:match("^(.-)%*(%d+)@(%d+)$")
        if item and sm.slots[i] then sm.slots[i] = { item = item, count = tonumber(count), heat = tonumber(heat) } end
    end
    for piece in tank:gmatch("[^;]+") do
        local f, n = piece:match("^(.-)=(%d+)$")
        if f and S.fluids[f] then S.fill(sm, f, tonumber(n)) end
    end
    sm.selected = selected ~= "" and selected or nil
    return sm
end

return S
