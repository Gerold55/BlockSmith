-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- forgecraft/smeltery.lua: the smeltery, the engine side (stage 2). The rules are in smeltery_core.lua / smeltery_data.lua (plain Lua, tested);
-- this file has the blocks, the recipes, the controller, the fuel tanks, the drain and faucet, the casting table and basin, and the screen.
-- See docs/guides/forgecraft.md ("Stage 2: the smeltery") for how to build and use it.
--
--   Grout (clay + sand + gravel) --furnace--> seared brick --craft--> seared bricks, seared glass, seared tank, drain, faucet, controller...
--   Build a hollow box of seared blocks with an open top and a floor, the controller in one wall, lava in a seared tank beside it.
--   Right-click the controller: the screen. Put ores and ingots in; they heat up and melt into the tank; alloys mix by themselves.
--   Seared drain in the wall + faucet beside it + casting table/basin underneath: right-click the faucet to pour.

local S = require("smeltery_core")
require("smeltery_data")(S)
local containers = require("containers")
local furnaces = require("furnaces")
local ok_kit, kit = pcall(require, "ui_kit")
forgecraft = forgecraft or {}
forgecraft.smeltery = S

local function has(name) return engine.get_block_def and engine.get_block_def(name) ~= nil end
local function say(player, text)
    if chat and chat.send then chat.send(text) end
end
local function key(x, y, z) return x .. "," .. y .. "," .. z end
local function authority() return not engine.is_authority or engine.is_authority() end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Items and plain blocks
-- ---------------------------------------------------------------------------------------------------------------------------
local function item(name, def)
    if has(name) then return end
    engine.register_item(name, def)
end
item("forgecraft:grout", { image = "grout.png", description = "Grout" })
item("forgecraft:seared_brick", { image = "seared_brick.png", description = "Seared Brick" })
item("forgecraft:cast_ingot", { image = "cast_ingot.png", description = "Ingot Cast" })
for _, m in ipairs({ "tin", "bronze", "steel", "riftsteel" }) do
    item(m .. "_ingot", { image = m .. "_ingot.png", description = m:gsub("^%l", string.upper) .. " Ingot" })
end

local function block(name, def)
    if has(name) then return end
    def.walkable = def.walkable ~= false
    def.behavior = def.behavior or "solid"
    engine.register_block(name, def)
end
local SEARED = { hardness = 3, tool = "pickaxe", groups = { stone = 1, seared = 1 } }
local function seared(extra) local t = {}; for k, v in pairs(SEARED) do t[k] = v end; for k, v in pairs(extra or {}) do t[k] = v end; return t end

block("forgecraft:seared_bricks", seared{ texture = "seared_bricks.png", description = "Seared Bricks" })
block("forgecraft:seared_glass", seared{ texture = "seared_glass.png", description = "Seared Glass", transparent = true, hardness = 1 })
block("forgecraft:seared_drain", seared{ texture = "seared_drain.png", description = "Seared Drain" })

-- metal blocks (9 ingots), and tin ore
local METALS = { "iron", "gold", "copper", "tin", "bronze", "steel", "riftsteel" }
for _, m in ipairs(METALS) do
    local bname = m .. "_block"
    if not has(bname) then
        engine.register_block(bname, { texture = bname .. ".png", description = m:gsub("^%l", string.upper) .. " Block", hardness = 5, tool = "pickaxe",
            needs_tool = true, harvest_level = 1, groups = { metal = 1 }, walkable = true, behavior = "solid" })
    end
    local ingot = m .. "_ingot"
    if has(ingot) then
        survival.register_craft({ id = "forgecraft:" .. bname, output = bname, recipe = { { ingot, ingot, ingot }, { ingot, ingot, ingot }, { ingot, ingot, ingot } } })
        survival.register_craft({ id = "forgecraft:" .. ingot .. "_from_block", output = ingot, count = 9, recipe = { { bname } } })
    end
end
if not has("ore_tin") then
    engine.register_block("ore_tin", { texture = "tin_ore.png", description = "Tin Ore", hardness = 3, tool = "pickaxe", needs_tool = true, harvest_level = 1,
        groups = { ore = 1, stone = 1 }, walkable = true, behavior = "solid" })
end
if terrain and terrain.register_ore then terrain.register_ore("tin", { block = "ore_tin", count = 5, radius = 1.7, y = { 2, 60 } }) end
furnaces.register_recipe({ input = "ore_tin", output = "tin_ingot", time = 10 })

-- ---------------------------------------------------------------------------------------------------------------------------
-- Models: the controller (a front), the faucet, the casting table and the basin (each with a liquid in it)
-- ---------------------------------------------------------------------------------------------------------------------------
local function cube_model(id, front, side)
    local function face(t) return { texture = t } end
    engine.register_model(id, { textures = { front = front, side = side }, elements = { {
        from = { 0, 0, 0 }, to = { 16, 16, 16 },
        faces = { north = face("#front"), east = face("#side"), south = face("#side"), west = face("#side"), up = face("#side"), down = face("#side") } } } })
end
cube_model("forgecraft_controller", "smeltery_controller_front", "seared_bricks")
cube_model("forgecraft_controller_on", "smeltery_controller_front_on", "seared_bricks")

local function boxed(from, to, tex)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end
    return { from = from, to = to, faces = faces }
end
-- The faucet, built from the user's own model (faucet.geo.json: a base 8 x 2 x 8 with a 2 x 2 rail along each side = a low open
-- channel). Here it is turned so the channel runs from the drain (the back, z = 16) to the middle of the block (z = 8), where
-- it is open: while it pours the metal runs along the channel and falls from its open end onto the cast below. The model's FRONT
-- (north) is the open end; with rotation = "facing" it is placed facing you, so the channel points away from the wall.
local function faucet_model(liquid)
    local els = {
        boxed({ 4, 0, 8 }, { 12, 2, 16 }, "#a"),             -- the base of the channel
        boxed({ 4, 2, 8 }, { 6, 4, 16 }, "#a"),              -- the rail on one side
        boxed({ 10, 2, 8 }, { 12, 4, 16 }, "#a"),            -- the rail on the other side
    }
    if liquid then
        els[#els + 1] = boxed({ 6, 2, 8 }, { 10, 3, 16 }, "#liquid")           -- the metal running along the channel
        els[#els + 1] = boxed({ 7, 0, 6 }, { 9, 2, 8 }, "#liquid")             -- ... and falling off its open end
    end
    return { textures = { a = "seared_bricks", liquid = liquid and ("molten_" .. liquid) or "seared_bricks" }, elements = els }
end
engine.register_model("forgecraft_faucet", faucet_model(nil))
local function table_model(liquid)
    local els = { boxed({ 0, 12, 0 }, { 16, 16, 16 }, "#top"),
                  boxed({ 1, 0, 1 }, { 4, 12, 4 }, "#side"), boxed({ 12, 0, 1 }, { 15, 12, 4 }, "#side"),
                  boxed({ 1, 0, 12 }, { 4, 12, 15 }, "#side"), boxed({ 12, 0, 12 }, { 15, 12, 15 }, "#side") }
    if liquid then els[#els + 1] = boxed({ 2, 16, 2 }, { 14, 16.01, 14 }, "#liquid") end
    return { textures = { top = "casting_table_top", side = "casting_table_side", liquid = liquid and ("molten_" .. liquid) or "casting_table_top" }, elements = els }
end
local function basin_model(liquid, stream)
    local els = { boxed({ 0, 0, 0 }, { 16, 3, 16 }, "#side"), boxed({ 0, 3, 0 }, { 16, 12, 2 }, "#side"), boxed({ 0, 3, 14 }, { 16, 12, 16 }, "#side"),
                  boxed({ 0, 3, 2 }, { 2, 12, 14 }, "#side"), boxed({ 14, 3, 2 }, { 16, 12, 14 }, "#side") }
    if liquid then els[#els + 1] = boxed({ 2, 3, 2 }, { 14, 11, 14 }, "#liquid") end
    if liquid and stream then els[#els + 1] = boxed({ 7, 11, 6 }, { 9, 16, 8 }, "#liquid") end   -- (the falling stream, from the faucet above)
    return { textures = { side = "seared_bricks", liquid = liquid and ("molten_" .. liquid) or "seared_bricks" }, elements = els }
end
engine.register_model("forgecraft_table", table_model(nil))
engine.register_model("forgecraft_basin", basin_model(nil))
for name in pairs(S.fluids) do
    engine.register_model("forgecraft_table_" .. name, table_model(name))
    engine.register_model("forgecraft_basin_" .. name, basin_model(name))
    engine.register_model("forgecraft_basin_" .. name .. "_pour", basin_model(name, true))
    engine.register_model("forgecraft_faucet_" .. name, faucet_model(name))
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The controller
-- ---------------------------------------------------------------------------------------------------------------------------
local CONTROLLER, CONTROLLER_ON = "forgecraft:smeltery_controller", "forgecraft:smeltery_controller_on"
local formed = {}                         -- "x,y,z" of a working controller -> { res = the structure, checked = clock }
local DIRS = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }      -- the way a block's front points: meta 0 north, 1 east, 2 south, 3 west

local function front_of(x, y, z)
    local m = (engine.get_metadata and engine.get_metadata(x, y, z) or 0) % 4
    return DIRS[m + 1][1], DIRS[m + 1][2]
end
local function get_name(x, y, z)
    local n = engine.get_block_name(x, y, z)
    if S.is_liquid_block(n) then return "air" end        -- the liquid we drew inside is not "in the way"
    return n
end
local function structure_at(x, y, z)
    local fx, fz = front_of(x, y, z)
    return S.check_structure(get_name, x, y, z, fx, fz)
end

-- Block data is small (a value holds 256 bytes, a list 64 slots, at most 24 values and 6 lists), and a big smeltery has over a hundred slots.
-- So the state text is packed (a run of empty slots is "~N") and kept in pieces state1, state2 ...; the items are mirrored in lists
-- items, items2 ... of 64 slots each (so breaking the controller drops them all). A smeltery has room for 384 stacks at most.
local PIECE, MAX_PIECES, LIST_SLOTS, MAX_LISTS = 200, 20, 64, 6
local function pack(text)
    local slots, rest = text:match("^([^|]*)(|.*)$")
    if not slots then return text end
    local out, run = {}, 0
    local function flush() if run == 1 then out[#out + 1] = "-" elseif run > 1 then out[#out + 1] = "~" .. run end run = 0 end
    for piece in slots:gmatch("[^;]+") do
        if piece == "-" then run = run + 1 else flush(); out[#out + 1] = piece end
    end
    flush()
    return table.concat(out, ";") .. rest
end
local function unpack_state(text)
    local slots, rest = text:match("^([^|]*)(|.*)$")
    if not slots then return text end
    local out = {}
    for piece in slots:gmatch("[^;]+") do
        local n = piece:match("^~(%d+)$")
        if n then for _ = 1, tonumber(n) do out[#out + 1] = "-" end else out[#out + 1] = piece end
    end
    return table.concat(out, ";") .. rest
end
local function read_text(h)
    local parts = {}
    for i = 1, MAX_PIECES do
        local v = h:get("state" .. i, nil)
        if v == nil then break end
        parts[#parts + 1] = v
    end
    if #parts == 0 then return h:get("state", "") end       -- (a smeltery saved by an older version)
    return unpack_state(table.concat(parts))
end
local function load_state(x, y, z, volume)
    return S.decode(read_text(containers.at(x, y, z)), volume)
end
local function list_name(i) return i == 1 and "items" or ("items" .. i) end
local function save_state(x, y, z, sm)
    local h = containers.at(x, y, z)
    local text = pack(S.encode(sm))
    local n = 0
    for i = 1, MAX_PIECES do
        local piece = text:sub((i - 1) * PIECE + 1, i * PIECE)
        if piece == "" then
            if h:get("state" .. i, nil) ~= nil then h:set("state" .. i, nil) else break end
        else
            n = i
            if h:get("state" .. i, nil) ~= piece then h:set("state" .. i, piece) end
        end
    end
    if #text > MAX_PIECES * PIECE then print("[Forgecraft] smeltery state too big to save: " .. #text .. " bytes") end
    if h:get("state", nil) ~= nil then h:set("state", nil) end
    -- the items are also kept in lists, so breaking the controller drops them (containers.lua does that)
    local slots = math.min(#sm.slots, LIST_SLOTS * MAX_LISTS)
    for li = 1, MAX_LISTS do
        local want = math.max(0, math.min(LIST_SLOTS, slots - (li - 1) * LIST_SLOTS))
        local name = list_name(li)
        if want > 0 and h:size(name) ~= want then h:resize(name, want) end
        for j = 1, want do
            local s = sm.slots[(li - 1) * LIST_SLOTS + j]
            local cur, cnt = h:stack(name, j)
            if (s.item or nil) ~= cur or (s.count or 0) ~= (cnt or 0) then
                if s.item then h:set_stack(name, j, s.item, s.count) else h:set_stack(name, j) end
            end
        end
    end
end

-- fuel: the seared tanks that touch the smeltery
local function tank_read(t) local h = containers.at(t.x, t.y, t.z); return h:get("fuel", ""), h:number("fuel_mb", 0) end
local TANK_CAPACITY = 4000
local function tank_write(x, y, z, fuel, mb)
    local h = containers.at(x, y, z)
    h:set("fuel", mb > 0 and fuel or ""); h:set("fuel_mb", mb)
    local want = (mb > 0) and "forgecraft:seared_tank_lava" or "forgecraft:seared_tank"
    local have = get_name(x, y, z)
    if have ~= want then containers.swap(x, y, z, want) end
    if mb > 0 then engine.set_block_meta(x, y, z, want, math.max(1, math.min(16, math.ceil(mb / TANK_CAPACITY * 16)))) end
end
local function fuel_status(res)
    local best, total = 0, 0
    for _, t in ipairs(res.tanks) do
        local f, mb = tank_read(t)
        if mb > 0 and S.fuels[f] then best = math.max(best, S.fuels[f].temp); total = total + mb end
    end
    return best, total
end
local function burn_fuel(res, mb)
    for _, t in ipairs(res.tanks) do
        local f, have = tank_read(t)
        if have > 0 and S.fuels[f] then
            local n = math.min(have, mb)
            tank_write(t.x, t.y, t.z, f, have - n)
            mb = mb - n
            if mb <= 0 then return end
        end
    end
end

-- ---- the liquid you can see inside (the walls' glass shows it), like Tinkers' Construct: it fills the inside from the floor up in quarter blocks,
-- the first liquid at the bottom; each layer shows the liquid at its top.
local shown = {}                                   -- controller key -> what is drawn now (a string), so nothing is redrawn when nothing changed
local function show_liquid(k, res, sm)
    local b = res.box; if not b then return end
    local per_layer = res.width * res.depth * S.CAPACITY_PER_BLOCK
    local total = S.total(sm)
    local quarters = total > 0 and math.min(res.height * 4, math.max(1, math.ceil(total * 4 / per_layer - 0.0001))) or 0
    local layers, sig, acc, fi = {}, {}, 0, 1
    local owner = {}                               -- quarter -> liquid
    for q = 1, quarters do
        local limit = q * per_layer / 4
        while sm.tank[fi] and acc + sm.tank[fi].amount < limit - per_layer / 8 and sm.tank[fi + 1] do acc = acc + sm.tank[fi].amount; fi = fi + 1 end
        owner[q] = sm.tank[fi] and sm.tank[fi].fluid or nil
    end
    for ly = 0, res.height - 1 do
        local n = math.max(0, math.min(4, quarters - ly * 4))
        local name = "air"
        if n > 0 and owner[ly * 4 + n] and S.fluids[owner[ly * 4 + n]] then name = "forgecraft:liquid_" .. owner[ly * 4 + n] .. "_" .. n end
        layers[ly] = name; sig[#sig + 1] = name
    end
    local text = table.concat(sig, ",")
    if shown[k] == text then return end
    shown[k] = text
    for ly = 0, res.height - 1 do
        for x = b[1], b[4] do for z = b[3], b[6] do
            local y = b[2] + ly
            local cur = engine.get_block_name(x, y, z)
            if (cur == "air" or S.is_liquid_block(cur)) and cur ~= layers[ly] then engine.set_block(x, y, z, layers[ly], { update = false }) end
        end end
    end
end
local function clear_liquid(k, res)
    shown[k] = nil
    local b = res and res.box; if not b then return end
    for x = b[1], b[4] do for y = b[2], b[5] do for z = b[3], b[6] do
        if S.is_liquid_block(engine.get_block_name(x, y, z)) then engine.set_block(x, y, z, "air", { update = false }) end
    end end end
end

if events and events.on then
    events.on("block_broken", function(e)
        if e.block ~= CONTROLLER_ON then return end
        local k = key(e.x, e.y, e.z); local ent = formed[k]
        if ent then clear_liquid(k, ent.res) end
    end, { name = "forgecraft_clear_liquid" })
end

local function collapse(x, y, z, why)
    do local e = formed[key(x, y, z)]; clear_liquid(key(x, y, z), e and e.res) end
    formed[key(x, y, z)] = nil
    local h = containers.at(x, y, z)
    for _, s in ipairs(h:contents()) do
        if engine.drop_item then engine.drop_item(s.item, s.count, x + 0.5, y + 0.6, z + 0.5) end
    end
    h:clear()
    containers.swap(x, y, z, CONTROLLER)
    if chat and chat.send and why then chat.send("The smeltery fell apart: " .. why) end
end

local function form(x, y, z, res)
    local h = containers.at(x, y, z)
    local sm = S.new(res.volume)
    containers.swap(x, y, z, CONTROLLER_ON)
    h = containers.at(x, y, z)
    save_state(x, y, z, sm)
    formed[key(x, y, z)] = { res = res, checked = containers.now() }
end

-- for tests and tools: form the smeltery whose controller is at x,y,z, and pour liquid into it
function S.debug_form(x, y, z) local res = structure_at(x, y, z); if res.ok then form(x, y, z, res); return true end return false, S.describe_errors(res) end
function S.debug_fill(x, y, z, fluid, amount)
    local e = formed[key(x, y, z)]; if not e then return false end
    local sm = load_state(x, y, z, e.res.volume); S.fill(sm, fluid, amount); save_state(x, y, z, sm); return true
end

local last_tick, since_check = {}, {}
local function tick(x, y, z, dt)
    local k = key(x, y, z)
    since_check[k] = (since_check[k] or 0) + dt
    local entry = formed[k]
    if not entry or since_check[k] >= 4 then
        since_check[k] = 0
        local res = structure_at(x, y, z)
        if not res.ok then collapse(x, y, z, (res.errors[1] and res.errors[1].text) or "the walls are broken"); return end
        entry = { res = res, checked = containers.now() }
        formed[k] = entry
    end
    local res = entry.res
    local sm = load_state(x, y, z, res.volume)
    if #sm.slots ~= res.volume then
        for _, lost in ipairs(S.resize(sm, res.volume)) do if engine.drop_item then engine.drop_item(lost.item, lost.count, x + 0.5, y + 1, z + 0.5) end end
    end
    -- Tinkers' Construct: things dropped (thrown) into the open top fall in and are melted
    if res.box and entities and entities._in_radius and entities._item and entities._pos then
        local b = res.box
        local cxm, czm = (b[1] + b[4] + 1) / 2, (b[3] + b[6] + 1) / 2
        local rad = math.max(b[4] - b[1] + 1, b[6] - b[3] + 1) / 2 + 1.5 + (b[5] - b[2] + 2)
        for _, id in ipairs(entities._in_radius(cxm, (b[2] + b[5] + 2) / 2, czm, rad, "__item")) do
            local ix, iy, iz = entities._pos(id)
            local nm, cnt = entities._item(id)
            if ix and nm and S.melting[nm] and ix >= b[1] and ix <= b[4] + 1 and iz >= b[3] and iz <= b[6] + 1 and iy >= b[2] and iy <= b[5] + 2 then
                local left = S.insert(sm, nm, cnt or 1)
                if left < (cnt or 1) then
                    entities._remove(id)
                    if left > 0 and engine.drop_item then engine.drop_item(nm, left, ix, iy + 1.2, iz) end
                end
            end
        end
    end
    local temp = fuel_status(res)
    local heating = S.heating(sm)
    if heating and temp > 0 then burn_fuel(res, S.fuel_use * dt) end
    local melted = S.step(sm, dt, (temp > 0 and heating) and temp or (temp > 0 and temp or 0))
    save_state(x, y, z, sm)
    show_liquid(k, res, sm)
    return melted
end

if engine.register_abm then
    engine.register_abm({
        label = "smeltery works", nodenames = { CONTROLLER_ON }, interval = 1, chance = 1,
        action = function(x, y, z)
            if not authority() then return end
            local k = key(x, y, z)
            local now = containers.now()
            local dt = last_tick[k] and math.min(5, now - last_tick[k]) or 1
            last_tick[k] = now
            if dt > 0 then tick(x, y, z, dt) end
        end,
    })
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------------------------------------------------------
local function held_stack()
    if not (hotbar and hotbar.get_active_slot and hotbar.get_slot) then return nil end
    local slot = hotbar.get_active_slot()
    local name, count = hotbar.get_slot(slot)
    if not name or name == "" or name == "air" then return nil end
    return name, count or 1, slot
end
local function take_held(slot, name, count, n)
    if engine.is_creative and engine.is_creative() then return end
    if count - n <= 0 then hotbar.set_slot(slot, "", 0) else hotbar.set_slot(slot, name, count - n) end
end
local function heat_color(p) return { 0.25 + 0.75 * p, 0.35 + 0.35 * p * p, 0.9 - 0.8 * p } end
local function title_of(f) return S.fluids[f] and S.fluids[f].title or f end

local screen
-- The smeltery screen, drawn like Tinkers' Construct's: the item slots in a column at the left (a heat bar beside each), the big liquid tank in
-- the middle (the liquids stacked in their colours, a scale on its edge, click one to choose what the faucet pours), the bucket slots, the fuel tank
-- with its flames at the right, and your inventory underneath. Click a slot of yours to put its item in (right-click: one); click a smeltery slot to take it out.
local PANEL, SLOT_BG, DARK, LIGHT = { 0.776, 0.776, 0.776, 1 }, { 0.545, 0.545, 0.545, 1 }, { 0.22, 0.22, 0.22, 1 }, { 1, 1, 1, 1 }
local LW, LH = 12.6, 12.2                           -- the whole layout in slot units
local function make_screen()
    if not (ok_kit and kit) then return nil end
    return kit.form{ id = "forgecraft:smeltery", fullscreen = true, title = "Smeltery", draw = function(f, state)
        local x, y, z = state.x, state.y, state.z
        if get_name(x, y, z) ~= CONTROLLER_ON then f:close(); return end
        local entry = formed[key(x, y, z)]
        local res = entry and entry.res or structure_at(x, y, z)
        if not res.ok then f:label(1, 1, "The smeltery is broken", { color = { 1, 0.5, 0.5 } }); return end
        local sm = load_state(x, y, z, res.volume)
        local temp, fuel_mb = fuel_status(res)
        local k = math.min(f.w_units * 0.94 / LW, f.h_units * 0.94 / LH)
        local ox, oy = (f.w_units - LW * k) / 2, (f.h_units - LH * k) / 2
       
        -- drawing helpers in layout units, for any frame (the scroll area's child has its own origin)
        local function mk(fr, bx, by)
            local D = {}
            function D.rect(rx, ry, w, h, c) fr:rect(bx + rx * k, by + ry * k, w * k, h * k, c) end
            function D.label(rx, ry, text, size, c) fr:label(bx + rx * k, by + ry * k, text, { size = size * k, color = c or { 0.25, 0.25, 0.25 } }) end
            function D.panel(rx, ry, w, h)
                D.rect(rx - 0.04, ry - 0.04, w + 0.08, h + 0.08, { 0, 0, 0, 1 })
                D.rect(rx, ry, w, h, PANEL)
                D.rect(rx, ry, w, 0.05, LIGHT); D.rect(rx, ry, 0.05, h, LIGHT)
                D.rect(rx, ry + h - 0.05, w, 0.05, { 0.33, 0.33, 0.33, 1 }); D.rect(rx + w - 0.05, ry, 0.05, h, { 0.33, 0.33, 0.33, 1 })
            end
            function D.sunken(rx, ry, w, h, c)
                D.rect(rx, ry, w, h, c or SLOT_BG)
                D.rect(rx, ry, w, 0.05, DARK); D.rect(rx, ry, 0.05, h, DARK)
                D.rect(rx, ry + h - 0.05, w, 0.05, LIGHT); D.rect(rx + w - 0.05, ry, 0.05, h, LIGHT)
            end
            -- a slot: returns the click { button, shift } if there was one
            function D.slot(rx, ry, w, name, count, tip)
                D.sunken(rx, ry, w, w)
                local hot = fr:hovered(bx + rx * k, by + ry * k, w * k, w * k)
                if name and name ~= "" then
                    local px, py = fr:px(bx + (rx + w * 0.08) * k, by + (ry + w * 0.08) * k)
                    if ui.draw_block_icon then ui.draw_block_icon(name, px, py, w * 0.84 * k * fr.u) end
                    if count and count > 1 then
                        local s = 0.36 * k
                        local tw = fr:text_width(tostring(count), s)
                        fr:label(bx + (rx + w) * k - tw - 0.06 * k, by + (ry + w - 0.38) * k, tostring(count), { size = s, color = { 1, 1, 1 } })
                    end
                    if hot and tip then fr:tooltip(bx + rx * k, by + ry * k, w * k, w * k, tip) end
                end
                if hot then D.rect(rx + 0.05, ry + 0.05, w - 0.1, w - 0.1, { 1, 1, 1, 0.35 }) end
                local c = fr:take_click(bx + rx * k, by + ry * k, w * k, w * k, "any")
                return c
            end
            return D
        end
        local D = mk(f, ox, oy)

        -- the frames
        D.panel(0, 0.28, 2.95, 6.55)
        D.panel(2.95, 0, 9.6, 12.05)
        D.label(3.25, 0.12, "Smeltery", 0.5)
        D.label(3.25, 6.78, "Inventory", 0.42)

        -- the item slots (a scrolling column pair), a heat bar beside each
        local n = #sm.slots
        local rows = math.ceil(n / 2)
        f:scroll_area("slots", ox + 0.12 * k, oy + 0.4 * k, 2.75 * k, 6.3 * k, rows * 1.0 * k, function(sf)
            local S2 = mk(sf, 0, 0)
            for i, slot in ipairs(sm.slots) do
                local cx, cy = ((i - 1) % 2) * 1.2, math.floor((i - 1) / 2) * 1.0
                S2.sunken(cx, cy + 0.04, 0.2, 0.92, { 0.15, 0.15, 0.15, 1 })
                local p = slot.item and S.progress(slot) or 0
                if p > 0 then
                    local top = cy + 0.04 + 0.92 * (1 - p)
                    for j = 0, 9 do                                  -- yellow at the top of a full bar, red at the bottom
                        local y0 = cy + 0.04 + 0.92 - (j + 1) * 0.092
                        if y0 + 0.092 > top then S2.rect(0.03, math.max(y0, top), 0.14, y0 + 0.092 - math.max(y0, top), { 1, 0.15 + 0.07 * j, 0.1, 1 }) end
                    end
                end
                local tip = slot.item and (slot.item .. (S.melting[slot.item] and string.format("  %d / %d degrees", math.floor(slot.heat or 0), math.floor(S.melting[slot.item].temp)) or ""))
                local click = S2.slot(cx + 0.24, cy + 0.04, 0.92, slot.item, slot.count, tip)
                if click and slot.item then
                    local fresh = load_state(x, y, z, res.volume)
                    local item_name, cnt = S.take(fresh, i)
                    if item_name then engine.give_item(item_name, cnt) end
                    save_state(x, y, z, fresh)
                end
            end
        end)

        -- the liquid tank
        local TX, TY, TW, TH = 3.22, 0.78, 6.0, 5.95
        D.sunken(TX, TY, TW, TH)
        local picked = S.pick_fluid(sm)
        local total, cap = S.total(sm), math.max(1, sm.capacity)
        local filled = 0
        local layers = {}
        for _, fl in ipairs(sm.tank) do                              -- the first liquid sits at the bottom
            local h = TH * fl.amount / cap
            layers[#layers + 1] = { fl = fl, y = TY + TH - filled - h, h = h }
            filled = filled + h
        end
        for _, ly in ipairs(layers) do
            local c = S.fluids[ly.fl.fluid].color
            local tex = "molten_" .. ly.fl.fluid .. ".png"
            local ty = ly.y
            local left = ly.h
            while left > 0.001 do                                    -- tiled 1x1, the top tile cut off
                local th = math.min(1, left)
                local px, py = f:px(ox + TX * k, oy + (ty + (ly.h - left)) * k)
                local tx = 0
                while tx < TW - 0.001 do
                    local tw = math.min(1, TW - tx)
                    f:image(ox + (TX + tx) * k, oy + (ty + (ly.h - left)) * k, tw * k, th * k, tex, 0, 1 - th, tw, 1)
                    tx = tx + 1
                end
                left = left - th
            end
            D.rect(TX, ly.y, TW, 0.04, { 0, 0, 0, 0.35 })
            if ly.fl.fluid == picked then
                D.rect(TX, ly.y, TW, 0.06, { 1, 1, 1, 0.9 }); D.rect(TX, ly.y + ly.h - 0.06, TW, 0.06, { 1, 1, 1, 0.9 })
            end
            if f:hovered(ox + TX * k, oy + ly.y * k, TW * k, ly.h * k) then
                f:tooltip(ox + TX * k, oy + ly.y * k, TW * k, ly.h * k, string.format("%s: %d mB", title_of(ly.fl.fluid), math.floor(ly.fl.amount + 0.5)))
            end
            if f:take_click(ox + TX * k, oy + ly.y * k, TW * k, ly.h * k) then
                local fresh = load_state(x, y, z, res.volume); fresh.selected = ly.fl.fluid
                for ti, tf in ipairs(fresh.tank) do                  -- it also sinks to the bottom, like Tinkers'
                    if tf.fluid == ly.fl.fluid then table.remove(fresh.tank, ti); table.insert(fresh.tank, 1, tf); break end
                end
                save_state(x, y, z, fresh)
            end
        end
        for i = 0, 39 do                                             -- the scale on the left edge
            local len = (i % 10 == 0) and 1.6 or (i % 5 == 0) and 0.8 or 0.12
            D.rect(TX, TY + TH - (i + 1) * TH / 40 - 0.01, len, 0.04, { 0.1, 0.1, 0.65, 1 })
        end
        if #sm.tank == 0 then D.label(TX + 2.0, TY + 2.7, "Empty", 0.5, { 0.3, 0.3, 0.3 }) end
        D.label(TX + 0.1, TY + 0.05, string.format("%d / %d mB", math.floor(total + 0.5), math.floor(cap + 0.5)), 0.36, { 0.15, 0.15, 0.15 })

        -- the bucket slots: shown like Tinkers' Construct's, not used yet
        D.sunken(9.6, 2.45, 1.2, 1.2)
        D.rect(10.12, 3.7, 0.16, 0.5, { 0.3, 0.3, 0.3, 1 })
        D.slot(9.7, 3.9, 1.0, "bucket", nil, "Bucket (not used yet)")
        D.rect(10.12, 4.95, 0.16, 0.45, { 0.3, 0.3, 0.3, 1 })
        for i = 0, 5 do D.rect(9.9 + i * 0.12, 5.35 + i * 0.0, 0.6 - i * 0.12 * 1.0, 0.12, { 0.3, 0.3, 0.3, 1 }) end
        D.sunken(9.6, 5.55, 1.2, 1.2)

        -- the fuel tank and its flames
        local FX, FY, FW, FH = 11.25, 1.67, 0.95, 5.05
        D.sunken(FX, FY, FW, FH)
        local fuel_cap = math.max(1, #res.tanks * TANK_CAPACITY)
        local fh = FH * math.min(1, fuel_mb / fuel_cap)
        if fh > 0 then
            D.rect(FX, FY + FH - fh, FW, fh, { 0.95, 0.45, 0.05, 1 })
            for r = 0, math.floor(fh / 0.5) do for c = 0, 1 do
                local yy = FY + FH - fh + r * 0.5 + (c * 0.25)
                if yy + 0.25 <= FY + FH then D.rect(FX + 0.1 + c * 0.4, yy, 0.35, 0.22, { 1, 0.7 - 0.2 * ((r + c) % 2), 0.1, 1 }) end
            end end
        end
        if f:hovered(ox + FX * k, oy + FY * k, FW * k, FH * k) then
            f:tooltip(ox + FX * k, oy + FY * k, FW * k, FH * k, string.format("Fuel: %d mB, %d degrees", math.floor((fuel_mb or 0) + 0.5), math.floor((temp or 0) + 0.5)))
        end
        local burning = temp > 0 and S.heating(sm)
        for i = 0, 2 do                                              -- three small flames
            local fx = 11.3 + i * 0.3
            local bump = burning and ((math.floor(containers.now() * 6) + i) % 2) * 0.1 or 0
            D.rect(fx, 1.05 - bump, 0.22, 0.5 + bump, burning and { 1, 0.55, 0.05, 1 } or { 0.45, 0.35, 0.3, 1 })
            D.rect(fx + 0.05, 1.25 - bump, 0.12, 0.3 + bump, burning and { 1, 0.9, 0.2, 1 } or { 0.55, 0.45, 0.4, 1 })
        end
        if #res.tanks == 0 then D.label(3.25, 6.45, "No fuel tank touches the smeltery", 0.34, { 0.7, 0.1, 0.1 }) end

        -- your inventory: click puts the item into the smeltery (right-click: one)
        local inv = survival and survival.inventory
        local function try_put(get_fn, set_fn, click)
            local name, count, meta = get_fn()
            if not name or name == "" or count <= 0 then return end
            if not S.melting[name] then say(nil, "That does not melt."); return end
            local fresh = load_state(x, y, z, res.volume)
            local put = click.button == "right" and 1 or count
            local function have(sm) local n = 0 for _, sl in ipairs(sm.slots) do if sl.item == name then n = n + (sl.count or 0) end end return n end
            local before = have(fresh)
            local left = S.insert(fresh, name, put)
            if left < put then
                save_state(x, y, z, fresh)
                -- only take the items from you once the smeltery really holds them (a stack must never just vanish)
                local after = have(load_state(x, y, z, res.volume))
                if after - before >= (put - left) then
                    set_fn(name, count - (put - left), meta)
                else
                    say(nil, "The smeltery did not take that (try again).")
                end
            else
                say(nil, "The smeltery has no free slot for that.")
            end
        end
        if inv and inv.size then
            for i = 1, inv.size() do
                local cx, cy = 3.22 + ((i - 1) % 9), 7.55 + math.floor((i - 1) / 9)
                local name, count = inv.get(i)
                local click = D.slot(cx, cy, 1.0, name, count, name)
                if click then try_put(function() return inv.get(i) end, function(nm, c, meta) inv.set(i, c > 0 and nm or "", c, meta) end, click) end
            end
        end
        for i = 1, hotbar.get_slot_count() do
            local cx, cy = 3.22 + (i - 1), 10.78
            local name, count, meta = hotbar.get_slot(i)
            if name == "" then name = nil end
            local click = D.slot(cx, cy, 1.0, name, count, name)
            if click then try_put(function() return hotbar.get_slot(i) end, function(nm, c, m) hotbar.set_slot(i, c > 0 and nm or "", c, m or "") end, click) end
        end
    end }
end
local function open_screen(x, y, z)
    screen = screen or make_screen()
    if not screen then return false end
    screen:open({ x = x, y = y, z = z })
    return true
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Registering the controller and the other blocks that keep data (containers.lua drops their items when they are broken)
-- ---------------------------------------------------------------------------------------------------------------------------
S.add_wall_block("forgecraft:seared_bricks"); S.add_wall_block("forgecraft:seared_glass"); S.add_wall_block("forgecraft:seared_drain", "drain")
S.add_wall_block(CONTROLLER); S.add_wall_block(CONTROLLER_ON)
S.add_wall_block("forgecraft:seared_tank", "tank"); S.add_wall_block("forgecraft:seared_tank_lava", "tank")

local function on_controller(x, y, z, name, player)
    if name == CONTROLLER then
        local res = structure_at(x, y, z)
        if res.ok then
            form(x, y, z, res)
            say(player, string.format("Smeltery formed: %d x %d x %d inside. Right-click the controller again.", res.width, res.depth, res.height))
        else
            say(player, "The smeltery is not complete:")
            for _, line in ipairs(S.describe_errors(res)) do say(player, "  " .. line) end
        end
        return true
    end
    if not open_screen(x, y, z) then say(player, "The smeltery screen is not available here.") end
    return true
end
local CTRL_COMMON = { description = "Smeltery Controller", hardness = 3, tool = "pickaxe", model = "forgecraft_controller", rotation = "facing",
    transparent = true, groups = { seared = 1, stone = 1 }, props = {} }
containers.register(CONTROLLER, { description = "Smeltery Controller", texture = "seared_bricks.png", hardness = 3, tool = "pickaxe", lists = { items = 1 },
    groups = { container = 1, seared = 1, stone = 1 }, on_open = on_controller,
    props = { model = "forgecraft_controller", rotation = "facing", transparent = true } })
containers.register(CONTROLLER_ON, { description = "Smeltery Controller (working)", texture = "seared_bricks.png", hardness = 3, tool = "pickaxe", lists = { items = 1 },
    drops = CONTROLLER, in_creative = false, light = 12, groups = { container = 1, seared = 1, stone = 1 }, on_open = on_controller,
    props = { model = "forgecraft_controller_on", rotation = "facing", transparent = true } })

-- the fuel tank: a seared tank holds lava (a bucket is 1000 mB); right-click with a lava bucket to fill, with an empty bucket to take it out
local function register_tank(name, fluid, meta_note)
    containers.register(name, { description = "Seared Tank", texture = "seared_tank.png", hardness = 3, tool = "pickaxe", lists = {},
        drops = "forgecraft:seared_tank", in_creative = fluid == "", light = fluid ~= "" and 13 or nil, groups = { container = 1, seared = 1, stone = 1 },
        on_open = function(x, y, z, _, player)
            local f, mb = tank_read({ x = x, y = y, z = z })
            local held, hcount, hslot = held_stack()
            local creative = engine.is_creative and engine.is_creative()
            if held == "lava_bucket" and mb + 1000 <= TANK_CAPACITY and (f == "" or f == "lava") then
                tank_write(x, y, z, "lava", mb + 1000)
                if not creative then hotbar.set_slot(hslot, "bucket", 1) end
                return true
            elseif held == "bucket" and mb >= 1000 then
                tank_write(x, y, z, f, mb - 1000)
                if not creative then
                    if hcount <= 1 then hotbar.set_slot(hslot, "lava_bucket", 1) else hotbar.set_slot(hslot, "bucket", hcount - 1); engine.give_item("lava_bucket", 1) end
                end
                return true
            end
            say(player, mb > 0 and (string.format("Seared tank: %d / %d mB of %s", math.floor(mb + 0.5), math.floor(TANK_CAPACITY), f)) or "Seared tank: empty (right-click with a lava bucket)")
            return true
        end,
        props = { pattern = "tank", transparent = true, tank = { fluid = fluid, box = { 0, 0, 0, 16, 16, 16 }, inset = 2, shell = true } } })
end
register_tank("forgecraft:seared_tank", "")
register_tank("forgecraft:seared_tank_lava", "lava")
-- (the bucket's own right-click would pour the lava beside the tank: let the click reach the tank instead)
if buckets and buckets.pass_through then buckets.pass_through("forgecraft:seared_tank"); buckets.pass_through("forgecraft:seared_tank_lava") end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Casting: the table (needs a cast) and the basin; the faucet pours into whatever is under it
-- ---------------------------------------------------------------------------------------------------------------------------
local function cast_kind(name)
    if name:find("^forgecraft:casting_table") then return "table" end
    if name:find("^forgecraft:basin") then return "basin" end
end
local function cast_def(x, y, z, kind)
    if kind == "basin" then return S.casts["forgecraft:basin"] end
    local cast = containers.at(x, y, z):stack("cast", 1)
    return cast and S.casts[cast] or nil, cast
end
local function cast_set_visual(x, y, z, kind, fluid, stream)
    local want = "forgecraft:" .. (kind == "table" and "casting_table" or "basin") .. (fluid and fluid ~= "" and ("_" .. fluid) or "")
    if stream and kind == "basin" and fluid and fluid ~= "" then want = want .. "_pour" end   -- (a basin shows the stream falling into it)
    if get_name(x, y, z) ~= want then
        local m = engine.get_metadata and engine.get_metadata(x, y, z) or 0
        containers.swap(x, y, z, want)
    end
end

-- pour `amount` mB of `fluid` in; returns how much was taken
function S.pour_into(x, y, z, fluid, amount, stream)
    local name = get_name(x, y, z)
    local kind = cast_kind(name)
    if not kind then return 0 end
    local def = cast_def(x, y, z, kind)
    if not def then return 0 end
    local h = containers.at(x, y, z)
    if h:get("done", "") == "1" then return 0 end
    local cur = h:get("fluid", "")
    if cur ~= "" and cur ~= fluid then return 0 end
    if not def.product(fluid) then return 0 end
    local have = h:number("amount", 0)
    local take = math.min(amount, def.amount - have)
    if take <= 0 then return 0 end
    h:set("fluid", fluid); h:set("amount", have + take)
    if have + take >= def.amount then h:set("done", "1"); h:set("ready_at", containers.now() + def.time) end
    cast_set_visual(x, y, z, kind, fluid, stream)
    return take
end

-- The cast shows flat on the table top (like Tinkers' Construct): a small entity with the cast's picture, kept in step with the cast list.
local DISPLAY = "forgecraft:cast_display"
local function sync_cast_display(x, y, z)
    if not (entities and entities.in_radius and entities.spawn) then return end
    for _, e in ipairs(entities.in_radius(x + 0.5, y + 1.02, z + 0.5, 0.4, DISPLAY)) do e:remove() end
    if cast_kind(get_name(x, y, z)) ~= "table" then return end
    local cast = containers.at(x, y, z):stack("cast", 1)
    if cast then
        local e = entities.spawn(DISPLAY, x + 0.5, y + 1.02, z + 0.5)
        if e then e.data = { cast = cast }; e:set_model("cast_plate.geo.json", (cast:gsub("^forgecraft:cast_", "cast_")) .. ".png") end
    end
end
S.sync_cast_display = sync_cast_display
if entities and entities.register then
    entities.register(DISPLAY, {
        hitbox = { 0.05, 0.05 }, health = 100, gravity = false, collides = false, solid = false, knockback = false,
        model = "cast_plate.geo.json", texture = "cast_ingot.png",
        on_spawn = function(self, saved)
            local c = self.data and self.data.cast
            if c then self:set_model("cast_plate.geo.json", (c:gsub("^forgecraft:cast_", "cast_")) .. ".png") end
        end,
        on_step = function(self, dt)
            self:set_velocity(0, 0, 0)
            local x, y, z = self:get_pos()                   -- the table was broken: the plate goes with it
            if x and cast_kind(get_name(math.floor(x), math.floor(y - 1.02 + 0.5), math.floor(z))) ~= "table" then self:remove() end
        end,
    })
end

local function on_cast_block(x, y, z, name, player)
    local kind = cast_kind(name)
    local h = containers.at(x, y, z)
    local held, count, hslot = held_stack()
    local def, cast = cast_def(x, y, z, kind)
    if h:get("done", "") == "1" then
        if containers.now() < h:number("ready_at", 0) then say(player, "Still cooling..."); return true end
        local product = def and def.product(h:get("fluid", ""))
        if product then engine.give_item(product, 1) end
        h:set("done", ""); h:set("fluid", ""); h:set("amount", 0)
        cast_set_visual(x, y, z, kind, nil)
        return true
    end
    if h:number("amount", 0) > 0 then
        say(player, string.format("Filling: %d / %d mB", h:number("amount", 0), def and def.amount or 0)); return true
    end
    if kind == "table" then
        if h:size("cast") == 0 then h:resize("cast", 1) end      -- (a table that was not placed the usual way has no slot yet)
        if not cast and held and S.casts[held] and not S.casts[held].no_cast then
            if h:set_stack("cast", 1, held, 1) then
                take_held(hslot, held, count, 1); sync_cast_display(x, y, z)
            else say(player, "The cast did not fit on the table.") end
            return true
        elseif cast then
            h:set_stack("cast", 1); engine.give_item(cast, 1); sync_cast_display(x, y, z); return true
        end
        say(player, "Put a cast on the table first (an Ingot Cast).")
        return true
    end
    say(player, "A basin: pour a full ingot block's worth (1296 mB) into it.")
    return true
end
local function register_cast_block(base, kind, desc, fluid, pour)
    local name = "forgecraft:" .. base .. (fluid and ("_" .. fluid) or "") .. (pour and "_pour" or "")
    containers.register(name, { description = desc, texture = "seared_bricks.png", hardness = 3, tool = "pickaxe", lists = kind == "table" and { cast = 1 } or {},
        drops = "forgecraft:" .. base, in_creative = fluid == nil and not pour, groups = { container = 1, seared = 1, stone = 1 }, on_open = on_cast_block,
        props = { model = "forgecraft_" .. (kind == "table" and "table" or "basin") .. (fluid and ("_" .. fluid) or "") .. (pour and "_pour" or ""), transparent = true } })
end
register_cast_block("casting_table", "table", "Casting Table")
register_cast_block("basin", "basin", "Casting Basin")
for name in pairs(S.fluids) do
    register_cast_block("casting_table", "table", "Casting Table", name)
    register_cast_block("basin", "basin", "Casting Basin", name)
    register_cast_block("basin", "basin", "Casting Basin", name, true)
end

-- the faucet: next to a drain in the smeltery's wall; right-click to pour what the screen has chosen into the cast under it
local pouring = {}
local function find_drain_controller(fx, fy, fz)
    local drain
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        if get_name(fx + d[1], fy, fz + d[2]) == "forgecraft:seared_drain" then drain = { x = fx + d[1], y = fy, z = fz + d[2] } break end
    end
    if not drain then return nil, "The faucet must be put against a seared drain in the smeltery's wall." end
    for k, e in pairs(formed) do
        for _, d in ipairs(e.res.drains) do
            if d.x == drain.x and d.y == drain.y and d.z == drain.z then
                local cx, cy, cz = k:match("^(-?%d+),(-?%d+),(-?%d+)$")
                return { x = tonumber(cx), y = tonumber(cy), z = tonumber(cz) }
            end
        end
    end
    -- not seen yet (the world was just loaded): look for working controllers near the drain
    for dx = -9, 9 do for dz = -9, 9 do for dy = -6, 6 do
        local cx, cy, cz = drain.x + dx, drain.y + dy, drain.z + dz
        if get_name(cx, cy, cz) == CONTROLLER_ON then
            local res = structure_at(cx, cy, cz)
            if res.ok then
                formed[key(cx, cy, cz)] = { res = res, checked = containers.now() }
                for _, d in ipairs(res.drains) do if d.x == drain.x and d.y == drain.y and d.z == drain.z then return { x = cx, y = cy, z = cz } end end
            end
        end
    end end end
    return nil, "That drain is not part of a working smeltery."
end

local FAUCET = "forgecraft:seared_faucet"
local function is_faucet(n) return n == FAUCET or (n and n:find("^forgecraft:seared_faucet_") ~= nil) end
for fname in pairs(S.fluids) do        -- the faucet while it pours (shows the metal falling)
    engine.register_block(FAUCET .. "_" .. fname, { texture = "seared_bricks.png", placeable = false, description = "Seared Faucet", in_creative = false,
        model = "forgecraft_faucet_" .. fname, rotation = "facing", transparent = true, walkable = true, hardness = 2, tool = "pickaxe", drops = FAUCET, light = 8,
        groups = { seared = 1, stone = 1 }, behavior = "solid" })
end
local function faucet_visual(x, y, z, fluid)
    local want = fluid and (FAUCET .. "_" .. fluid) or FAUCET
    if get_name(x, y, z) ~= want and is_faucet(get_name(x, y, z)) then local m = engine.get_metadata and engine.get_metadata(x, y, z) or 0
        engine.set_block(x, y, z, want, { update = false }); if m ~= 0 and engine.set_block_meta then engine.set_block_meta(x, y, z, want, m) end end
end
engine.register_block(FAUCET, { texture = "seared_bricks.png", inventory_image = "seared_faucet.png", placeable = true, description = "Seared Faucet",
    model = "forgecraft_faucet", rotation = "facing", transparent = true, walkable = true, hardness = 2, tool = "pickaxe", groups = { seared = 1, stone = 1 },
    behavior = "solid" })
events.on("right_click_block", function(e)
    if not is_faucet(e.block) or not authority() then return false end
    local k = key(e.x, e.y, e.z)
    if pouring[k] then pouring[k] = nil; faucet_visual(e.x, e.y, e.z, nil); return true end
    local ctrl, why = find_drain_controller(e.x, e.y, e.z)
    if not ctrl then say(nil, why); return true end
    local target = cast_kind(get_name(e.x, e.y - 1, e.z))
    if not target then say(nil, "Put a casting table or basin under the faucet."); return true end
    pouring[k] = { ctrl = ctrl }
    return true
end, { priority = "early" })

local pour_clock = 0
events.on("update", function(e)
    if next(pouring) == nil then return end
    pour_clock = pour_clock + (e.dt or 0)
    if pour_clock < 0.25 then return end
    pour_clock = 0
    for k, p in pairs(pouring) do
        local x, y, z = k:match("^(-?%d+),(-?%d+),(-?%d+)$"); x, y, z = tonumber(x), tonumber(y), tonumber(z)
        local c = p.ctrl
        local stop
        if not is_faucet(get_name(x, y, z)) or get_name(c.x, c.y, c.z) ~= CONTROLLER_ON then stop = true
        else
            local entry = formed[key(c.x, c.y, c.z)]
            local sm = load_state(c.x, c.y, c.z, entry and entry.res.volume or 1)
            local fluid = S.pick_fluid(sm)
            if not fluid then stop = true
            else
                local want = math.min(36, S.amount(sm, fluid))
                local drained = S.drain(sm, fluid, want)
                local taken = S.pour_into(x, y - 1, z, fluid, drained, true)
                if taken > 0 then faucet_visual(x, y, z, fluid) end
                if taken < drained then S.fill(sm, fluid, drained - taken) end        -- (what the cast could not take goes back)
                save_state(c.x, c.y, c.z, sm)
                if taken <= 0 then stop = true end
            end
        end
        if stop then
            pouring[k] = nil
            faucet_visual(x, y, z, nil)
            local below = get_name(x, y - 1, z)
            local kind = cast_kind(below)
            if kind then local f = containers.at(x, y - 1, z):get("fluid", ""); cast_set_visual(x, y - 1, z, kind, f ~= "" and f or nil) end
        end
    end
end)

-- ---------------------------------------------------------------------------------------------------------------------------
-- Recipes
-- ---------------------------------------------------------------------------------------------------------------------------
local B = "forgecraft:seared_brick"
local function craft(id, output, count, recipe) survival.register_craft({ id = "forgecraft:" .. id, output = output, count = count, recipe = recipe }) end
if has("clay") and has("sand") and has("gravel") then craft("grout", "forgecraft:grout", 2, { { "clay", "sand", "gravel" } }) end
furnaces.register_recipe({ input = "forgecraft:grout", output = B, time = 10 })
craft("seared_bricks", "forgecraft:seared_bricks", 1, { { B, B }, { B, B } })
if has("glass") then craft("seared_glass", "forgecraft:seared_glass", 1, { { "", B, "" }, { B, "glass", B }, { "", B, "" } }) end
local G = "forgecraft:seared_glass"
craft("seared_tank", "forgecraft:seared_tank", 1, { { G, G, G }, { G, "", G }, { G, G, G } })
craft("seared_drain", "forgecraft:seared_drain", 1, { { B, "", B }, { B, B, B }, { B, "", B } })
craft("seared_faucet", FAUCET, 1, { { B, "", B }, { "", B, "" } })
craft("casting_table", "forgecraft:casting_table", 1, { { B, B, B }, { B, "", B }, { B, "", B } })
craft("basin", "forgecraft:basin", 1, { { B, "", B }, { B, "", B }, { B, B, B } })
if has("blacksmith:furnace") then
    craft("smeltery_controller", CONTROLLER, 1, { { B, B, B }, { B, "blacksmith:furnace", B }, { B, B, B } })
end
craft("cast_ingot", "forgecraft:cast_ingot", 1, { { "gold_ingot", B } })

if creative and creative.register_tab then
    local list = { CONTROLLER, "forgecraft:seared_bricks", "forgecraft:seared_glass", "forgecraft:seared_tank", "forgecraft:seared_drain", FAUCET,
                   "forgecraft:casting_table", "forgecraft:basin", "forgecraft:cast_ingot", "forgecraft:grout", B, "ore_tin" }
    for _, m in ipairs({ "tin", "bronze", "steel", "riftsteel" }) do list[#list + 1] = m .. "_ingot" end
    for _, m in ipairs(METALS) do list[#list + 1] = m .. "_block" end
    creative.register_tab({ name = "Smeltery", icon = "seared_bricks.png", items = list })
end

-- /smeltery: what the smeltery under your feet says (for testing and for finding what is wrong)
function S.report(x, y, z) local res = structure_at(x, y, z); return res, S.describe_errors(res) end

print("[Forgecraft] Smeltery ready: " .. (function() local n = 0 for _ in pairs(S.fluids) do n = n + 1 end return n end)() .. " liquids, "
      .. #S.alloys .. " alloys")
