-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Survival inventory, drawn on the game's inventory picture (textures/survival_inventory.png):
--   8 equipment slots   pet, head, left glove, chest, right glove, feet, legs, backpack
--   2x2 crafting grid   with its output slot (recipes from survival.register_craft)
--   bin                 click to throw away what you're holding
--   27 storage slots and the hotbar
-- Opened with the inventory key (E) in survival; creative keeps the creative menu.
--
--   left click   pick up / put down a stack (same items merge, different ones swap)
--   right click  pick up half / put down one
--   hold + drag  with a stack on the pointer: left spreads it evenly over the slots you drag
--                across, right puts one in each (like Minecraft)
--   shift+click  move a stack between the hotbar and storage (on the output: craft all you can)
--
-- Items dug when the hotbar is full go into storage (engine hook on_hotbar_full).
--
-- For other mods:
--   survival.inventory.add(name, count)  -> how many didn't fit
--   survival.inventory.get(i)            -> name, count   (i = 1..size)
--   survival.inventory.set(i, name, count)
--   survival.inventory.size(), clear(), is_open()
--   survival.inventory.get_equipment(slot) -> name or nil   (slot = "head", "chest"...)
--   survival.inventory.pick(name)        -> true if it was put in the hand (pick block rules)
--   survival.inventory.equipment_slots()  -> { "pet", "head", ... } in screen order
--   survival.inventory.set_equipment(slot, name) -> false if it doesn't go there ("" / nil empties)
--   survival.inventory.fits_equipment(slot, name), stack_max(name), is_ready()
--   (the creative inventory's Inventory tab uses these)
--
--   survival.register_equipment(item, slot, { armor = points })  -- what each slot accepts
--   survival.on_equip(function(slot, item_or_nil) end)
--   survival.register_craft({ output = "planks", count = 4, recipe = { { "log_oak" } } })
--   survival.register_craft({ output = "stick", count = 4, recipe = { { "planks" }, { "planks" } } })
--   survival.register_craft({ type = "shapeless", output = "x", recipe = { "a", "b" } })
--   (recipes up to 2x2 work in the inventory; up to 3x3 at a workbench: the workbench takes both sizes)
--   survival.register_craft({ output = "x", station = "workbench", recipe = ... })   -- only at the workbench, even a small one
--   survival.find_recipe(cells, w, station) -> output, count      survival.list_recipes([station])
--   survival.register_workbench("my_table")   -- right-clicking that block opens the 3x3 grid
--   survival.inventory.open_workbench(), survival.inventory.get_screen() -> "inventory"|"workbench"|nil

local inv = {}
survival.inventory = inv

local SIZE = 27
local MAX_STACK = 64
local slots = {}            -- storage [1..27] = { name, count } or nil
local equipment = {}        -- [slot name] = { name, count = 1 }
local grid = {}             -- crafting [1..4] (2x2, row by row)
local held = nil            -- stack on the mouse pointer
local open = false

-- ---------------------------------------------------------------------------
-- The picture and where its slots are (in the picture's own pixels)
-- ---------------------------------------------------------------------------
local PIC_W, PIC_H = 178, 166
local SLOT = 16

local EQUIPMENT_SLOTS = {   -- id, x, y   (ids as used by register_equipment)
    { "pet", 9, 17 },   { "head", 27, 17 },
    { "glove_left", 9, 35 }, { "chest", 27, 35 }, { "glove_right", 45, 35 },
    { "feet", 9, 53 },  { "legs", 27, 53 },  { "backpack", 45, 53 },
}
local BIN = { x = 144, y = 60 }

-- Two screens on the same storage and hotbar: the inventory (E) with its 2x2 crafting grid,
-- and the workbench (right-click a workbench block) with a 3x3 grid
local SCREENS = {
    inventory = {
        pictures = { "inventory.png", "survival_inventory.png", "inventory_survival.png" },
        grid_w = 2, grid_x = 72, grid_y = 26,
        output = { x = 140, y = 31, size = 24 },
        equipment = true, bin = true,
    },
    workbench = {
        pictures = { "workbench_gui.png", "survival_workbench.png", "inventory_workbench.png" },
        grid_w = 3, grid_x = 30, grid_y = 17,
        output = { x = 124, y = 32, size = 24 },
        title = "Crafting",
    },
    -- the blacksmith's anvil (mods/blacksmith): the same 3x3 grid, recipes with station = "anvil" work only here
    anvil = {
        pictures = { "workbench_gui.png", "survival_workbench.png", "inventory_workbench.png" },
        grid_w = 3, grid_x = 30, grid_y = 17,
        output = { x = 124, y = 32, size = 24 },
        title = "Forging",
    },
}
-- A chest (or any container block): 9 columns of slots the block owns, above your storage and hotbar. It has no picture,
-- the plain panel is drawn. inv.open_container(spec) fills `container`; see there.
SCREENS.container = { grid_w = 0, title = "Container" }
local container = nil      -- { title, size, get(i) -> stack|nil, set(i, stack|nil), on_close() }
local screen = "inventory"
local STORAGE = { x = 9, y = 81 }      -- 9 x 3, 18 pixels apart
local HOTBAR = { x = 9, y = 142 }
local STEP = 18
-- An offhand slot on this screen (above the right glove). Off: the offhand is filled and emptied with the Swap Hands key (F) only,
-- like picking a torch up into the other hand; the slot and its code stay here for games that want the screen slot.
local SHOW_OFFHAND_SLOT = false
local SLOT_FILL = { 87 / 255, 87 / 255, 85 / 255 }   -- covers the outline icons when a slot is filled

do
    local resolve = survival.resolve_texture or function(n) return n end
    for id, sc in pairs(SCREENS) do
        for _, name in ipairs(sc.pictures or {}) do
            local found = engine.find_texture and engine.find_texture(name)
            if found then sc.picture = resolve(name); break end
        end
        if not sc.picture and sc.pictures then print("[Survival] No " .. id .. " picture found (" .. table.concat(sc.pictures, ", ") .. "): drawing a plain one") end
    end
end
local function grid_w() return SCREENS[screen].grid_w end

local function stack_max(name)
    local def = engine.get_block_def and engine.get_block_def(name)
    if def and def.tool_type and def.tool_type ~= "" then return 1 end   -- tools don't stack
    return MAX_STACK
end

-- ---------------------------------------------------------------------------
-- Equipment
-- ---------------------------------------------------------------------------
local equip_defs = {}      -- [item] = { slot = "head", armor = 2 }
local equip_callbacks = {}

function survival.register_equipment(item, slot, def)
    def = def or {}
    local slots = type(slot) == "table" and slot or nil          -- { "glove_left", "glove_right" }: fits either
    equip_defs[item] = { slot = slots and slots[1] or slot, slots = slots, armor = def.armor or 0 }
end
function survival.on_equip(fn) equip_callbacks[#equip_callbacks + 1] = fn end
function inv.get_equipment(slot) local e = equipment[slot] return e and e.name or nil end

local function update_armor()
    local points = 0
    for _, e in pairs(equipment) do
        local d = equip_defs[e.name]
        if d then points = points + (d.armor or 0) end
    end
    if survival.set_armor then survival.set_armor(points) end
end

local function fits_equipment(slot, item)
    local d = equip_defs[item]
    if d == nil then return false end
    if d.slots then
        for _, s in ipairs(d.slots) do if s == slot then return true end end
        return false
    end
    return d.slot == slot
end

-- What an item is worn as: { slot, slots, armor } or nil (for tooltips and other mods)
function survival.get_equipment_def(item)
    local d = equip_defs[item]
    return d and { slot = d.slot, slots = d.slots, armor = d.armor } or nil
end

-- ---------------------------------------------------------------------------
-- Crafting
-- ---------------------------------------------------------------------------
-- Recipes live in the base API (lualib/recipes.lua): any mod can add them, with or without this mod. This screen only asks
-- the base what the grid makes. survival.register_craft stays as the name this game's mods already use.
-- Give every recipe an id ("mymod:name"): that is what lets other mods remove or change it (recipes.remove / recipes.override).
-- Craft & Ruin's own recipes all have ids: see docs/guides/recipes.md.
--   survival.register_craft({ output = "planks", count = 4, recipe = { { "log_oak" } } })
--   survival.register_craft({ type = "shapeless", output = "x", recipe = { "a", "b" } })
--   survival.register_craft({ output = "x", station = "workbench", recipe = ... })       -- ingredient names may be "#tag" or "group:name"
function survival.register_craft(def)
    if not def or not def.output or not def.recipe then return end
    return recipes.register_craft{ output = def.output, count = def.count, recipe = def.recipe, type = def.type,
                                   station = def.station or def.stations, replacements = def.replacements, id = def.id }
end

-- The grid trimmed to its filled part: rows of names, and the sorted list of names
local function grid_shape()
    local w = grid_w()
    local cells = {}
    for i = 1, w * w do cells[i] = grid[i] and grid[i].name or "" end
    local minr, maxr, minc, maxc = w + 1, 0, w + 1, 0
    for r = 1, w do for c = 1, w do
        if cells[(r - 1) * w + c] ~= "" then
            minr, maxr = math.min(minr, r), math.max(maxr, r)
            minc, maxc = math.min(minc, c), math.max(maxc, c)
        end
    end end
    if maxr == 0 then return nil end
    local rows, list = {}, {}
    for r = minr, maxr do
        local row = {}
        for c = minc, maxc do
            local n = cells[(r - 1) * w + c]
            row[#row + 1] = n
            if n ~= "" then list[#list + 1] = n end
        end
        rows[#rows + 1] = row
    end
    table.sort(list)
    return rows, list
end

local function shaped_match(rows, want, mirror)
    if #rows ~= #want then return false end
    for r = 1, #want do
        local wr = want[r]
        if type(wr) ~= "table" then return false end
        if #rows[r] ~= #wr then return false end
        for c = 1, #wr do
            local w = wr[mirror and (#wr - c + 1) or c] or ""
            if (rows[r][c] or "") ~= w then return false end
        end
    end
    return true
end

-- The first recipe that `rows` (a trimmed grid, see grid_shape) makes at `station`: { output = name, count, replacements, id }.
-- The same table comes back for the same recipe, so "is it still the same recipe" can be tested with ~=.
local adapted = {}
local function match_recipe(rows, list, station)
    local w, h, cells = 0, #rows, {}
    for _, row in ipairs(rows) do w = math.max(w, #row) end
    for y, row in ipairs(rows) do for x = 1, w do cells[(y - 1) * w + x] = row[x] or "" end end
    local r = recipes.match({ w = w, h = h, cells = cells, station = station })
    if not r then return nil end
    local a = adapted[r.id]
    if not a or a.output ~= r.output.item or a.count ~= r.output.count then
        a = { output = r.output.item, count = r.output.count, id = r.id }
        adapted[r.id] = a
    end
    a.replacements = r.replacements
    return a
end

local function current_recipe()
    local rows, list = grid_shape()
    if not rows then return nil end
    return match_recipe(rows, list, screen)
end

-- survival.find_recipe(cells, w, station) -> output, count: what a w x w grid (cells: w*w names, "" = empty, row by row)
-- would make at a station ("inventory", "workbench"...). nil when nothing, or when it doesn't fit that station's grid.
function survival.find_recipe(cells, w, station)
    local sc = SCREENS[station]
    if sc and w > sc.grid_w then
        for i = 1, w * w do                     -- a bigger grid than the station has: only if the extra cells are empty
            local r, c = math.floor((i - 1) / w) + 1, (i - 1) % w + 1
            if (r > sc.grid_w or c > sc.grid_w) and (cells[i] or "") ~= "" then return nil end
        end
    end
    local minr, maxr, minc, maxc = w + 1, 0, w + 1, 0
    for r = 1, w do for c = 1, w do
        if (cells[(r - 1) * w + c] or "") ~= "" then
            minr, maxr = math.min(minr, r), math.max(maxr, r)
            minc, maxc = math.min(minc, c), math.max(maxc, c)
        end
    end end
    if maxr == 0 then return nil end
    local rows, list = {}, {}
    for r = minr, maxr do
        local row = {}
        for c = minc, maxc do
            local n = cells[(r - 1) * w + c] or ""
            row[#row + 1] = n
            if n ~= "" then list[#list + 1] = n end
        end
        rows[#rows + 1] = row
    end
    table.sort(list)
    local r = match_recipe(rows, list, station)
    if r then return r.output, r.count end
    return nil
end

-- survival.list_recipes([station]) -> every recipe that can be made at a station (all of them when left out)
function survival.list_recipes(station)
    local out = {}
    local gw = station and SCREENS[station] and SCREENS[station].grid_w
    for _, r in ipairs(recipes.list()) do
        if (r.type == "shaped" or r.type == "shapeless") and (not station or recipes.accepts_station(r, station)) and (not gw or not (r.w and (r.w > gw or r.h > gw))) then
            local rows
            if r.type == "shaped" then
                rows = {}
                for y = 1, r.h do
                    local row = {}
                    for x = 1, r.w do row[x] = r.cells[(y - 1) * r.w + x] end
                    rows[y] = row
                end
            end
            out[#out + 1] = { output = r.output.item, count = r.output.count, shapeless = r.type == "shapeless", rows = rows,
                              items = r.ingredients, width = r.w, height = r.h, stations = r.stations, id = r.id }
        end
    end
    return out
end

local function use_up_grid(r)
    local back = {}
    for i = 1, 9 do
        local s = grid[i]
        if s then
            local leaves = r and r.replacements and r.replacements[s.name]
            if leaves then back[#back + 1] = leaves end
            s.count = s.count - 1
            if s.count <= 0 then grid[i] = nil end
        end
    end
    return back
end

-- ---------------------------------------------------------------------------
-- Saving (storage and equipment; the crafting grid empties when the screen closes)
-- ---------------------------------------------------------------------------
local function save()
    local parts = {}
    for i = 1, SIZE do
        local s = slots[i]
        parts[#parts + 1] = s and (s.name .. "*" .. s.count .. ((s.meta and s.meta ~= "") and ("*" .. s.meta) or "")) or ""
    end
    engine.set_storage("survival:inventory", table.concat(parts, ";"))
    local eq = {}
    for id, e in pairs(equipment) do eq[#eq + 1] = id .. "=" .. e.name end
    engine.set_storage("survival:equipment", table.concat(eq, ";"))
end

local ready = false                 -- loaded for this world (before that, nothing may be saved)
function inv.is_ready() return ready end

function inv.load()
    slots, equipment, grid = {}, {}, {}
    held = nil
    local data = engine.get_storage("survival:inventory")
    if data then
        local i = 0
        for part in (data .. ";"):gmatch("([^;]*);") do
            i = i + 1
            local name, count, meta = part:match("^(.-)%*(%d+)%*?(.*)$")
            if name and i <= SIZE then slots[i] = { name = name, count = tonumber(count), meta = (meta ~= "") and meta or nil } end
        end
    end
    local eq = engine.get_storage("survival:equipment")
    if eq then
        for id, name in eq:gmatch("([%w_]+)=([^;]+)") do equipment[id] = { name = name, count = 1 } end
    end
    update_armor()
    ready = true
end

-- ---------------------------------------------------------------------------
-- Keeping it on a server (lualib/playerdata.lua): everything the player carries as one piece of text. A joined game sends it to the
-- server when it changes and loads it back on the next visit. (Singleplayer and the host's own game keep theirs in the world's storage.)
-- ---------------------------------------------------------------------------
function inv.export()
    local pd = rawget(_G, "playerdata")
    if not pd then return nil end
    local t, parts = {}, {}
    for i = 1, SIZE do parts[i] = pd.stack(slots[i]) end
    t.storage = table.concat(parts, ";")
    local eq = {}
    for _, e in ipairs(EQUIPMENT_SLOTS) do if equipment[e[1]] then eq[#eq + 1] = pd.esc(e[1]) .. ":" .. pd.stack(equipment[e[1]]) end end
    t.equipment = table.concat(eq, ";")
    if hotbar and hotbar.get_slot_count then
        local hb = {}
        for i = 1, hotbar.get_slot_count() do
            local name, count, meta = hotbar.get_slot(i)
            hb[i] = (name and name ~= "" and (count or 0) > 0) and pd.stack({ name = name, count = count, meta = (meta and meta ~= "") and meta or nil }) or ""
        end
        t.hotbar = table.concat(hb, ";")
        if hotbar.get_offhand then
            local name, count, meta = hotbar.get_offhand()
            if name and name ~= "" and (count or 0) > 0 then t.offhand = pd.stack({ name = name, count = count, meta = (meta and meta ~= "") and meta or nil }) end
        end
        if hotbar.get_active_slot then t.active = tostring(hotbar.get_active_slot()) end
    end
    return pd.encode(t)
end

function inv.import(text)
    local pd = rawget(_G, "playerdata")
    if not pd or not text or text == "" then return end
    local t = pd.decode(text)
    local list = {}
    for part in ((t.storage or "") .. ";"):gmatch("([^;]*);") do list[#list + 1] = part end
    for i = 1, SIZE do slots[i] = pd.unstack(list[i]) end
    equipment = {}
    for part in ((t.equipment or "") .. ";"):gmatch("([^;]*);") do
        local slot, stack = part:match("^([^:]+):(.*)$")
        local s = stack and pd.unstack(stack)
        if slot and s then equipment[pd.unesc(slot)] = { name = s.name, count = 1 } end
    end
    update_armor()
    if hotbar and hotbar.set_slot and t.hotbar then
        local hl = {}
        for part in (t.hotbar .. ";"):gmatch("([^;]*);") do hl[#hl + 1] = part end
        for i = 1, hotbar.get_slot_count() do
            local s = pd.unstack(hl[i])
            if s then hotbar.set_slot(i, s.name, s.count, s.meta or "") else hotbar.set_slot(i, "", 0) end
        end
        if hotbar.set_offhand then
            local o = pd.unstack(t.offhand)
            if o then hotbar.set_offhand(o.name, o.count, o.meta or "") else hotbar.set_offhand("") end
        end
        if hotbar.set_active_slot and tonumber(t.active) then pcall(hotbar.set_active_slot, tonumber(t.active)) end
    end
    save()
    for slot, e in pairs(equipment) do for _, fn in ipairs(equip_callbacks) do pcall(fn, slot, e.name) end end   -- armour models and the like follow
end

do
    local pd = rawget(_G, "playerdata")
    if not pd then local ok, lib = pcall(require, "playerdata"); pd = ok and lib or nil end
    if pd and pd.register then
        pd.register("survival:inventory", { save = inv.export, load = inv.import, ready = function() return ready end })
    end
end

function inv.size() return SIZE end
function inv.get(i) local s = slots[i] if s then return s.name, s.count, s.meta end return "", 0 end
function inv.set(i, name, count, meta)
    if i < 1 or i > SIZE then return end
    slots[i] = (name and name ~= "" and (count or 0) > 0) and { name = name, count = count, meta = (meta and meta ~= "") and meta or nil } or nil
    save()
end
local stack_sources = {}   -- { stacks = fn() -> list of { name, count, meta }, clear = fn() }
-- survival.inventory.add_stack_source{ stacks = fn, clear = fn }: items you keep somewhere else (the backpack mod's contents).
-- They are listed by all_stacks() (so they fall when you die) and emptied by clear().
function inv.add_stack_source(src) if type(src) == "table" and type(src.stacks) == "function" then stack_sources[#stack_sources + 1] = src end end
function inv.clear()
    slots = {}; equipment = {}; grid = {}; held = nil; update_armor(); save()
    for _, src in ipairs(stack_sources) do if src.clear then pcall(src.clear) end end
end
-- Everything in the inventory (storage, armour, the crafting grid, the cursor) as a list of
-- { name, count } - e.g. to drop it all when you die
function inv.all_stacks()
    local out = {}
    local function add(s) if s and s.name and s.name ~= "" and (s.count or 0) > 0 then out[#out + 1] = { name = s.name, count = s.count, meta = s.meta } end end
    for _, s in pairs(slots) do add(s) end
    for _, s in pairs(equipment) do add(s) end
    for _, s in pairs(grid) do add(s) end
    add(held)
    for _, src in ipairs(stack_sources) do                -- things kept elsewhere that belong to the player (a backpack's contents)
        local ok, list = pcall(src.stacks)
        if ok and type(list) == "table" then for _, s in ipairs(list) do add(s) end end
    end
    return out
end
function inv.is_open() return open end

-- Into storage: onto matching stacks first, then empty slots. Returns what didn't fit.
function inv.add(name, count, meta)
    local max = stack_max(name)
    if meta == "" then meta = nil end
    for i = 1, SIZE do
        local s = slots[i]
        if count > 0 and not meta and s and s.name == name and not s.meta and s.count < max then
            local n = math.min(count, max - s.count)
            s.count, count = s.count + n, count - n
        end
    end
    for i = 1, SIZE do
        if count > 0 and not slots[i] then
            local n = math.min(count, max)
            slots[i], count = { name = name, count = n, meta = meta }, count - n
        end
    end
    save()
    return count
end

-- Into the hotbar first, then storage. Returns what didn't fit.
local function give(name, count)
    for i = 1, hotbar.get_slot_count() do
        local hn, hc = hotbar.get_slot(i)
        if count > 0 and (hn == "" or hc <= 0 or (hn == name and hc < stack_max(name))) then
            local have = (hn == name) and hc or 0
            local n = math.min(count, stack_max(name) - have)
            hotbar.set_slot(i, name, have + n)
            count = count - n
        end
    end
    if count > 0 then count = inv.add(name, count) end
    return count
end

-- For other screens (the creative inventory's Inventory tab)
function inv.equipment_slots()
    local out = {}
    for i, e in ipairs(EQUIPMENT_SLOTS) do out[i] = e[1] end
    return out
end
function inv.fits_equipment(slot, item) return fits_equipment(slot, item) end
function inv.stack_max(name) return stack_max(name) end

-- ---------------------------------------------------------------------------
-- Slots: storage 1..27, hotbar "h1".., equipment "e:<slot>", crafting "g1".."g4"
-- ---------------------------------------------------------------------------
local function get_slot(id)
    if type(id) == "number" then return slots[id] end
    if id:sub(1, 2) == "e:" then return equipment[id:sub(3)] end
    if id:sub(1, 1) == "g" then return grid[tonumber(id:sub(2))] end
    if id:sub(1, 1) == "c" then   -- a slot of the open container
        local s = container and container.get(tonumber(id:sub(2)))
        if s and (s.count or 0) > 0 then return { name = s.name, count = s.count, meta = s.meta } end
        return nil
    end
    if id == "o" then                                  -- the offhand (engine: hotbar.get_offhand)
        local oname, ocount, ometa = hotbar.get_offhand()
        if oname == "" or ocount <= 0 then return nil end
        return { name = oname, count = ocount, meta = (ometa and ometa ~= "") and ometa or nil }
    end
    local name, count, meta = hotbar.get_slot(tonumber(id:sub(2)))
    if name == "" or count <= 0 then return nil end
    return { name = name, count = count, meta = (meta and meta ~= "") and meta or nil }
end

local function set_slot(id, s)
    if s and s.count <= 0 then s = nil end
    if type(id) == "number" then slots[id] = s; save()
    elseif id:sub(1, 2) == "e:" then
        local slot = id:sub(3)
        equipment[slot] = s
        update_armor()
        save()
        for _, fn in ipairs(equip_callbacks) do pcall(fn, slot, s and s.name or nil) end
    elseif id:sub(1, 1) == "g" then grid[tonumber(id:sub(2))] = s
    elseif id:sub(1, 1) == "c" then if container then container.set(tonumber(id:sub(2)), s) end
    elseif id == "o" then hotbar.set_offhand(s and s.name or "", s and s.count or 0, s and s.meta or "")
    else hotbar.set_slot(tonumber(id:sub(2)), s and s.name or "", s and s.count or 0, s and s.meta or "") end
end

-- survival.inventory.set_equipment(slot, name): put an item in an equipment slot ("" or nil
-- empties it). False if that item doesn't go there. Armour and on_equip follow, as when the
-- player does it.
function inv.set_equipment(slot, name)
    if name and name ~= "" and not fits_equipment(slot, name) then return false end
    set_slot("e:" .. slot, (name and name ~= "") and { name = name, count = 1 } or nil)
    return true
end

local function max_in(id, name)
    if type(id) == "string" and id:sub(1, 2) == "e:" then return 1 end   -- one item per equipment slot
    return stack_max(name)
end

-- May this stack go into this slot?
local function accepts(id, s)
    if not s then return true end
    if type(id) == "string" and id:sub(1, 2) == "e:" then return fits_equipment(id:sub(3), s.name) end
    if type(id) == "string" and id:sub(1, 1) == "c" and container and container.accepts then
        local ok, yes = pcall(container.accepts, s)
        return not ok or yes ~= false
    end
    return true
end

local function click_slot(id, button, shift)
    local s = get_slot(id)
    if shift and button == "left" and container and s and id ~= "output" and container.accepts and (type(id) == "number" or id:sub(1, 1) == "h")
       and not accepts("c1", s) then return end        -- the container refuses this item
    if shift and button == "left" and container and s and id ~= "output" then
        -- a container is open: your slots send the stack into it, its slots send it to you
        if type(id) == "string" and id:sub(1, 1) == "c" then
            local left = inv.add(s.name, s.count, s.meta)
            set_slot(id, left > 0 and { name = s.name, count = left, meta = s.meta } or nil)
        elseif type(id) == "number" or id:sub(1, 1) == "h" then
            local max = stack_max(s.name)
            for pass = 1, 2 do   -- matching stacks first, then empty slots
                for i = 1, container.size do
                    if s.count <= 0 then break end
                    local c = get_slot("c" .. i)
                    if pass == 1 and c and c.name == s.name and (c.meta or "") == (s.meta or "") and c.count < max then
                        local n = math.min(s.count, max - c.count)
                        c.count, s.count = c.count + n, s.count - n
                        set_slot("c" .. i, c)
                    elseif pass == 2 and not c then
                        local n = math.min(s.count, max)
                        set_slot("c" .. i, { name = s.name, count = n, meta = s.meta })
                        s.count = s.count - n
                    end
                end
            end
            set_slot(id, s.count > 0 and s or nil)
        end
        return
    end
    if shift and button == "left" then
        if not s then return end
        if type(id) == "number" then
            -- storage -> equipment it belongs in, else the hotbar
            local d = equip_defs[s.name]
            if d and not equipment[d.slot] then
                set_slot("e:" .. d.slot, { name = s.name, count = 1 })
                s.count = s.count - 1
                set_slot(id, s.count > 0 and s or nil)
                return
            end
            for i = 1, hotbar.get_slot_count() do
                local h = get_slot("h" .. i)
                if not h then set_slot("h" .. i, s); set_slot(id, nil); return end
                if h.name == s.name and h.count < stack_max(s.name) then
                    local n = math.min(s.count, stack_max(s.name) - h.count)
                    h.count, s.count = h.count + n, s.count - n
                    set_slot("h" .. i, h)
                    if s.count <= 0 then set_slot(id, nil); return end
                end
            end
            set_slot(id, s)
        else
            -- hotbar / equipment / crafting -> storage
            local left = inv.add(s.name, s.count)
            set_slot(id, left > 0 and { name = s.name, count = left } or nil)
        end
        return
    end
    if button == "left" then
        if not held then
            if s then held = s; set_slot(id, nil) end
        elseif not s then
            if not accepts(id, held) then return end
            local n = math.min(held.count, max_in(id, held.name))
            set_slot(id, { name = held.name, count = n, meta = held.meta })
            held.count = held.count - n
            if held.count <= 0 then held = nil end
        elseif s.name == held.name then
            local n = math.min(held.count, max_in(id, s.name) - s.count)
            if n <= 0 then return end
            s.count, held.count = s.count + n, held.count - n
            set_slot(id, s)
            if held.count <= 0 then held = nil end
        else
            if not accepts(id, held) or held.count > max_in(id, held.name) then return end
            set_slot(id, held); held = s     -- swap
        end
    else -- right
        if not held then
            if s then
                local take = math.ceil(s.count / 2)
                held = { name = s.name, count = take, meta = s.meta }
                s.count = s.count - take
                set_slot(id, s)
            end
        elseif not s then
            if not accepts(id, held) then return end
            set_slot(id, { name = held.name, count = 1, meta = held.meta })
            held.count = held.count - 1
            if held.count <= 0 then held = nil end
        elseif s.name == held.name and s.count < max_in(id, s.name) then
            s.count = s.count + 1
            set_slot(id, s)
            held.count = held.count - 1
            if held.count <= 0 then held = nil end
        end
    end
end

-- event item_crafted (lualib/events.lua): somebody took a crafting result
local function crafted(r, count)
    if events and events.emit then
        local who = engine.get_player_name and engine.get_player_name() or ""
        events.emit("item_crafted", { player = who, item = r.output, count = count or r.count, recipe = r.id })
    end
end

-- The output slot: take what the grid makes
local function click_output(button, shift)
    local r = current_recipe()
    if not r then return end
    if shift then
        -- as many as the grid allows, straight into the inventory
        for _ = 1, 64 do
            if current_recipe() ~= r then break end
            local left = give(r.output, r.count)
            for _, item in ipairs(use_up_grid(r)) do give(item, 1) end
            crafted(r)
            if left > 0 then held = { name = r.output, count = left }; break end
        end
        return
    end
    if held and (held.name ~= r.output or held.count + r.count > stack_max(r.output)) then return end
    held = { name = r.output, count = (held and held.count or 0) + r.count }
    for _, item in ipairs(use_up_grid(r)) do give(item, 1) end
    crafted(r)
end

-- The bin: left click throws away what you hold, right click one of it
local function click_bin(button)
    if not held then return end
    if button == "right" then held.count = held.count - 1 else held.count = 0 end
    if held.count <= 0 then held = nil end
end

-- Whatever is on the pointer, and in the crafting grid, goes back when the screen closes
local drag = nil   -- { button = "left"|"right", slots = { id, ... }, set = { [id] = true } }

local function put_back()
    for i = 1, 9 do
        local s = grid[i]
        if s then
            local left = give(s.name, s.count)
            if left > 0 then print("[Survival] No room for " .. left .. " " .. s.name .. " from the crafting grid") end
            grid[i] = nil
        end
    end
    if held then
        local left = give(held.name, held.count)
        if left > 0 then print("[Survival] No room for " .. left .. " " .. held.name) end
        held = nil
    end
end

function inv.set_open(want)
    if want == open then return open end
    open = want
    if not open then
        put_back()
        drag = nil
        screen = "inventory"
        if container then
            local c = container
            container = nil
            if c.on_close then pcall(c.on_close) end
        end
    end
    return open
end

-- survival.inventory.open_from_creative(): the creative inventory's Inventory tab. Closes the
-- creative inventory and opens this one; in creative mode a "Creative" button goes back.
function inv.open_from_creative()
    if hotbar.set_creative_open then hotbar.set_creative_open(false) end
    screen = "inventory"
    inv.set_open(true)
    if engine.set_inventory_open then engine.set_inventory_open(true) end
    return true
end

-- The "Creative" button above the screen (creative mode only): x, y, w, h or nil
local function creative_button(L)
    if not (engine.is_creative and engine.is_creative()) or screen ~= "inventory" then return nil end
    if not hotbar.set_creative_open then return nil end
    local h = math.max(18, 12 * L.s)
    local w = math.max(70, 52 * L.s)
    local y = L.y - h - 2 * L.s
    if y < 0 then y = 0 end
    return L.x, y, w, h
end

-- The workbench screen (3x3 crafting). Called when a workbench block is right-clicked.
function inv.open_workbench(which)
    if open then inv.set_open(false) end
    screen = SCREENS[which or "workbench"] and (which or "workbench") or "workbench"
    open = true
    if engine.set_inventory_open then engine.set_inventory_open(true) end
    return true
end
function inv.get_screen() return open and screen or nil end

-- survival.inventory.open_container{ title = "Chest", size = 27 | 54, get = function(i) -> {name,count,meta}|nil end,
--                                    set = function(i, stack|nil) end, on_close = function() end,
--                                    accepts = function(stack) -> false to refuse an item (optional) }
-- Opens the container screen: `size` slots (a multiple of 9) in rows above your storage and hotbar. The screen only calls
-- get / set; where the items live is the caller's business (mods/chests keeps them in block data). All the usual mouse
-- moves work, and shift-click sends a stack across.
function inv.open_container(spec)
    if open then inv.set_open(false) end
    container = { title = spec.title or "Container", size = math.max(9, math.floor((spec.size or 27) / 9) * 9),
                  get = spec.get, set = spec.set, on_close = spec.on_close, accepts = spec.accepts }
    SCREENS.container.title = container.title
    screen = "container"
    open = true
    if engine.set_inventory_open then engine.set_inventory_open(true) end
    return true
end

-- ---------------------------------------------------------------------------
-- Dragging a stack across slots
-- ---------------------------------------------------------------------------

local function can_take(id, item)
    local s = get_slot(id)
    if not accepts(id, { name = item, count = 1 }) then return false end
    return not s or (s.name == item and s.count < max_in(id, item))
end

local function drag_add(id)
    if not drag or not held or drag.set[id] then return end
    if not can_take(id, held.name) then return end
    drag.set[id] = true
    drag.slots[#drag.slots + 1] = id
end

-- How many each dragged slot would get right now (also shown while dragging)
local function drag_shares(d)
    local shares = {}
    if not d or not held or #d.slots == 0 then return shares end
    local n = #d.slots
    if d.button == "right" then
        for i = 1, math.min(n, held.count) do shares[d.slots[i]] = 1 end
    else
        local per = math.floor(held.count / n)
        if per == 0 then
            for i = 1, held.count do shares[d.slots[i]] = 1 end        -- fewer items than slots
        else
            for _, id in ipairs(d.slots) do shares[id] = per end
        end
    end
    for id, count in pairs(shares) do                                    -- never past a full stack
        local s = get_slot(id)
        shares[id] = math.min(count, max_in(id, held.name) - (s and s.count or 0))
    end
    return shares
end

local function drag_finish()
    local d = drag
    drag = nil
    if not d or not held then return end
    -- Only one slot (or none that could take it): an ordinary click where it started
    if #d.slots < 2 then
        click_slot(d.start, d.button, false)
        return
    end
    local item = held.name
    for id, n in pairs(drag_shares(d)) do
        if n > 0 and held then
            local s = get_slot(id)
            set_slot(id, { name = item, count = (s and s.count or 0) + n })
            held.count = held.count - n
            if held.count <= 0 then held = nil end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Screen
-- ---------------------------------------------------------------------------
-- The picture at a whole-number scale (crisp pixels), centred
local function layout(W, H)
    local ph, sy, hy = PIC_H, STORAGE.y, HOTBAR.y
    if screen == "container" and container then
        sy = 18 + (container.size / 9) * STEP + 14
        hy = sy + 3 * STEP + 4
        ph = hy + SLOT + 8
    end
    local s = math.max(1, math.floor(math.min(W * 0.9 / PIC_W, H * 0.85 / ph)))
    local L = { s = s, w = PIC_W * s, h = ph * s, rects = {} }
    L.x = math.floor((W - L.w) / 2)
    L.y = math.floor((H - L.h) / 2)
    local function add(id, px, py, size, kind)
        L.rects[#L.rects + 1] = { id = id, x = L.x + px * s, y = L.y + py * s, size = (size or SLOT) * s, kind = kind or "slot" }
    end
    local sc = SCREENS[screen]
    if sc.equipment then
        for _, e in ipairs(EQUIPMENT_SLOTS) do add("e:" .. e[1], e[2], e[3], SLOT, "equipment") end
        -- the offhand: the free corner above the right glove. The picture has no frame there, so it is drawn (see render_inventory)
        if SHOW_OFFHAND_SLOT and hotbar.get_offhand then add("o", 45, 17, SLOT, "slot") end
    end
    if screen == "container" and container then
        for i = 0, container.size - 1 do add("c" .. (i + 1), 9 + (i % 9) * STEP, 18 + math.floor(i / 9) * STEP) end
    end
    for r = 0, sc.grid_w - 1 do
        for c = 0, sc.grid_w - 1 do add("g" .. (r * sc.grid_w + c + 1), sc.grid_x + c * STEP, sc.grid_y + r * STEP) end
    end
    if sc.output then add("output", sc.output.x, sc.output.y, sc.output.size, "output") end
    if sc.bin then add("bin", BIN.x, BIN.y, SLOT, "bin") end
    for r = 0, 2 do
        for c = 0, 8 do add(r * 9 + c + 1, STORAGE.x + c * STEP, sy + r * STEP) end
    end
    for c = 0, math.min(9, hotbar.get_slot_count()) - 1 do add("h" .. (c + 1), HOTBAR.x + c * STEP, hy) end
    return L
end

function inv.get_rect(W, H) local L = layout(W, H); return L.x, L.y, L.w, L.h end

local function draw_stack(s, x, y, size)
    if not s then return end
    ui.draw_block_icon(s.name, x + size * 0.06, y + size * 0.06, size * 0.88)
    if s.count > 1 then
        local t = tostring(s.count)
        local scale = size / 40
        local tx, ty = x + size - ui.text_width(t, scale) - 1, y + size - ui.text_height(scale)
        ui.draw_text(t, tx + 1, ty + 1, scale, 0.15, 0.15, 0.15)   -- shadow
        ui.draw_text(t, tx, ty, scale, 1, 1, 1)
    end
end

local function draw_plain_panel(L)
    -- No picture: a plain panel with the same slots
    ui.draw_rect(L.x, L.y, L.w, L.h, 0.45, 0.44, 0.44, 0.97)
    if screen ~= "container" then ui.draw_text("Inventory", L.x + 70 * L.s, L.y + 3 * L.s, L.s * 0.45, 0.1, 0.1, 0.1) end
    for _, r in ipairs(L.rects) do
        ui.draw_rect(r.x - L.s, r.y - L.s, r.size + 2 * L.s, r.size + 2 * L.s, 0.6, 0.58, 0.58, 1)
        ui.draw_rect(r.x, r.y, r.size, r.size, SLOT_FILL[1], SLOT_FILL[2], SLOT_FILL[3], 1)
    end
end

local previous_render_inventory = render_inventory   -- another mod's screen (chained)
function render_inventory(W, H)
    if not open then
        if previous_render_inventory then return previous_render_inventory(W, H) end
        return
    end
    local L = layout(W, H)
    ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.45)                          -- dim the world
    local sc = SCREENS[screen]
    if sc.picture then ui.draw_image(sc.picture, L.x, L.y, L.w, L.h) else draw_plain_panel(L) end
    if sc.title then ui.draw_text(sc.title, L.x + 8 * L.s, L.y + 5 * L.s, L.s * 0.3, 0.25, 0.25, 0.25) end

    local mx, my, left_down, right_down = ui.get_mouse()
    if survival.effects_ui then   -- status effects: a panel beside the window, like Minecraft
        local ok, err = pcall(survival.effects_ui.draw_panel, L.x, L.y, L.w, L.h, L.s, mx, my, W, H)
        if not ok and not survival.effects_ui._warned then survival.effects_ui._warned = true; print("[Survival] effects panel: " .. tostring(err)) end
    end
    do  -- creative mode: a button back to the creative inventory
        local bx, by, bw, bh = creative_button(L)
        if bx then
            local hov = mx >= bx and mx < bx + bw and my >= by and my < by + bh
            local label, ts = "< Creative", L.s * 0.28
            if not (ui.draw_button and ui.draw_button(bx, by, bw, bh, hov and "hover" or "normal")) then
                ui.draw_rect(bx, by, bw, bh, 0.2, 0.2, 0.2, 0.9)
                ui.draw_rect(bx + 1, by + 1, bw - 2, bh - 2, hov and 0.45 or 0.35, hov and 0.45 or 0.35, hov and 0.5 or 0.38, 1)
            end
            local r, g, b = 1, 1, 1
            if ui.get_button_text_color then r, g, b = ui.get_button_text_color(hov) end
            local tw = ui.text_width and ui.text_width(label, ts) or #label * 8 * ts
            local th = ui.text_height and ui.text_height(ts) or 10 * ts
            ui.draw_text(label, bx + (bw - tw) / 2, by + (bh + th) / 2, ts, r, g, b)
        end
    end
    local hover = nil
    local result = current_recipe()

    -- A drag in progress: add the slots the pointer passes over; let go to share the stack out
    if drag then
        local still = (drag.button == "left") and left_down or right_down
        if still then
            for _, r in ipairs(L.rects) do
                if (r.kind == "slot" or r.kind == "equipment") and mx >= r.x and mx < r.x + r.size and my >= r.y and my < r.y + r.size then
                    drag_add(r.id)
                end
            end
        else
            drag_finish()
        end
    end
    local shares = drag and #drag.slots >= 2 and drag_shares(drag) or {}
    for _, r in ipairs(L.rects) do
        local over = mx >= r.x and mx < r.x + r.size and my >= r.y and my < r.y + r.size
        if over then hover = r end
        if r.id == "o" then   -- the offhand slot's frame (the picture has none): dark edge, light edge, the slot fill
            local e = L.s
            ui.draw_rect(r.x - e, r.y - e, r.size + 2 * e, r.size + 2 * e, 0.22, 0.22, 0.24, 1)
            ui.draw_rect(r.x, r.y, r.size + e, r.size + e, 0.78, 0.78, 0.80, 1)
            ui.draw_rect(r.x, r.y, r.size, r.size, SLOT_FILL[1], SLOT_FILL[2], SLOT_FILL[3], 1)
            if not get_slot("o") then   -- empty: a faint shield, the thing that goes here
                local u = r.size / 16
                ui.draw_rect(r.x + 4 * u, r.y + 3 * u, 8 * u, 6 * u, 0.30, 0.30, 0.33, 1)
                ui.draw_rect(r.x + 5 * u, r.y + 9 * u, 6 * u, 2 * u, 0.30, 0.30, 0.33, 1)
                ui.draw_rect(r.x + 6.5 * u, r.y + 11 * u, 3 * u, 2 * u, 0.30, 0.30, 0.33, 1)
            end
        end
        local s
        if r.kind == "output" then
            s = result and { name = result.output, count = result.count } or nil
        elseif r.kind ~= "bin" then
            s = get_slot(r.id)
        end
        -- a filled slot hides the picture's outline icon (equipment, output)
        if s and (r.kind == "equipment" or r.kind == "output") then
            ui.draw_rect(r.x, r.y, r.size, r.size, SLOT_FILL[1], SLOT_FILL[2], SLOT_FILL[3], 1)
        end
        -- while dragging, a slot shows what it would have after letting go
        if shares[r.id] and held then
            s = { name = held.name, count = (s and s.count or 0) + shares[r.id] }
        end
        draw_stack(s, r.x, r.y, r.size)
        if shares[r.id] then ui.draw_rect(r.x, r.y, r.size, r.size, 1, 1, 1, 0.18)
        elseif over then ui.draw_rect(r.x, r.y, r.size, r.size, 1, 1, 1, 0.25) end   -- highlight
    end

    -- What is under the pointer: a Minecraft-style tooltip (survival/tooltip.lua): name, enchantments, what it does
    if hover and not held then
        local stack
        if hover.kind == "output" then stack = result and { name = result.output, count = result.count }
        elseif hover.kind ~= "bin" then
            local s = get_slot(hover.id)
            stack = s and { name = s.name, count = s.count, slot = hover.id }
        end
        local lines
        if stack then lines = survival.get_tooltip(stack)
        elseif hover.kind == "equipment" then lines = { { text = survival.slot_label(hover.id:sub(3)), color = { 1, 1, 1 } } }
        elseif hover.id == "o" then lines = { { text = "Offhand", color = { 1, 1, 1 } }, { text = "Press F to swap with your hand", color = { 0.6, 0.6, 0.6 } } } end
        if lines then survival.draw_tooltip(lines, mx, my, W, H, L.s) end
    end
    if held then
        local left = held.count
        for _, n in pairs(shares) do left = left - n end
        if left > 0 then draw_stack({ name = held.name, count = left }, mx - 8 * L.s, my - 8 * L.s, SLOT * L.s) end
    end
end

local previous_inventory_click = handle_inventory_click
function handle_inventory_click(mx, my, W, H, button, shift)
    if not open then
        if previous_inventory_click then return previous_inventory_click(mx, my, W, H, button, shift) end
        return false
    end
    local L = layout(W, H)
    button = button or "left"
    do  -- back to the creative inventory (creative mode)
        local bx, by, bw, bh = creative_button(L)
        if bx and mx >= bx and mx < bx + bw and my >= by and my < by + bh then
            inv.set_open(false)                       -- what's on the cursor goes back first
            if engine.set_inventory_open then engine.set_inventory_open(false) end
            hotbar.set_creative_open(true)
            return true
        end
    end
    -- Outside the window while holding a stack: drop it into the world (left: all, right: one)
    if held and not (mx >= L.x and mx < L.x + L.w and my >= L.y and my < L.y + L.h) then
        local n = button == "right" and 1 or held.count
        if engine.drop_item then engine.drop_item(held.name .. ((held.meta and held.meta ~= "") and ("|" .. held.meta) or ""), n) end
        held.count = held.count - n
        if held.count <= 0 then held = nil end
        save()
        return true
    end
    for _, r in ipairs(L.rects) do
        if mx >= r.x and mx < r.x + r.size and my >= r.y and my < r.y + r.size then
            if r.kind == "output" then click_output(button, shift)
            elseif r.kind == "bin" then click_bin(button)
            elseif held and not shift then
                -- holding a stack: wait to see whether this is a click or a drag (render_inventory
                -- adds slots while the button stays down, and shares the stack out on release)
                drag = { button = button, start = r.id, slots = {}, set = {} }
                drag_add(r.id)                     -- only if this slot can take the stack
            else click_slot(r.id, button, shift) end
            return true
        end
    end
    return true
end

-- E in survival: open/close (the engine frees the mouse while it's open)
local previous_toggle = toggle_main_inventory
function toggle_main_inventory()
    -- E or Esc with a screen of ours open (the inventory or a workbench, in any mode): close it
    if open then return inv.set_open(false) end
    if survival.is_dead() then return false end
    if not survival.uses_survival_rules() then   -- v43
        if previous_toggle then return previous_toggle() end
        return false
    end
    return inv.set_open(true)
end

-- ---------------------------------------------------------------------------
-- Workbenches: right-click one to craft on a 3x3 grid (sneak + right-click with a block in
-- hand places it against the workbench instead, like Minecraft)
-- ---------------------------------------------------------------------------
local workbenches = {}
-- survival.register_workbench("my_table")            opens the 3x3 crafting screen
-- survival.register_workbench("anvil", "anvil")       opens a station screen of its own (SCREENS: "workbench", "anvil"); recipes
--                                                       registered with station = "anvil" are craftable only there
function survival.register_workbench(block, screen_id) workbenches[block] = screen_id or true end
survival.register_workbench("workbench")

events.on("right_click_block", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local block = e.block
    local held = e.item
    local sneaking = e.sneaking
    local repeat_click = e.repeating
    if workbenches[block] and not survival.is_dead() then
        local holding_something = held and held ~= "" and held ~= "air"
        if not (sneaking and holding_something) then
            if not repeat_click then inv.open_workbench(workbenches[block] ~= true and workbenches[block] or nil) end
            return true
        end
    end
    return false
end)

-- Pick block (middle mouse) in survival, like Minecraft: select the block if it's in the
-- hotbar; otherwise move it from storage into the hotbar (the selected slot if empty, else the
-- next empty one, else swap with the selected slot) and select it. Not in your inventory: nothing.
-- In creative the engine's own pick block runs instead (it gives you the block).
function inv.pick(name)
    local n = hotbar.get_slot_count()
    for i = 1, n do
        if hotbar.get_slot(i) == name then hotbar.set_active_slot(i) return true end
    end
    local from = nil
    for i = 1, SIZE do
        if slots[i] and slots[i].name == name then from = i break end
    end
    if not from then return false end

    local active = hotbar.get_active_slot()
    local to = active
    if hotbar.get_slot(active) ~= "" then
        for k = 1, n - 1 do
            local i = (active - 1 + k) % n + 1
            if hotbar.get_slot(i) == "" then to = i break end
        end
    end
    local old_name, old_count, old_meta = hotbar.get_slot(to)
    local s = slots[from]
    hotbar.set_slot(to, s.name, s.count, s.meta or "")
    slots[from] = (old_name ~= "" and old_count > 0) and { name = old_name, count = old_count, meta = (old_meta ~= "") and old_meta or nil } or nil
    hotbar.set_active_slot(to)
    save()
    return true
end

events.on("pick_block", function(e)
    local x = e.x
    local y = e.y
    local z = e.z
    local item = e.item
    local meta = e.meta
    if survival.uses_survival_rules() then   -- v43
        if not survival.is_dead() and not open then inv.pick(item) end
        return true                -- survival never conjures blocks, found or not
    end
    return false
end)

-- Dug items that don't fit in the hotbar
events.on("hotbar_full", function(e)
    local name = e.item
    local count = e.count
    -- a dropped tool comes as "name|data"
    local bar = name:find("|", 1, true)
    local item, data = name, nil
    if bar then item, data = name:sub(1, bar - 1), name:sub(bar + 1) end
    if survival.uses_survival_rules() then   -- v43
        local left = inv.add(item, count, data)
        if left < count then return true end
    end
    return false
end)

-- ---------------------------------------------------------------------------
-- Starting recipes, only for items this game has (games add their own with register_craft)
-- ---------------------------------------------------------------------------
local function has(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end
local woods = { "oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "cherry", "mangrove", "balsa" }
local planks_any = nil
for _, wood in ipairs(woods) do
    -- 1 log -> 4 planks of the same wood ("log_oak" or "oak_log" -> "planks_oak" or "oak_planks")
    local log = has("log_" .. wood) and ("log_" .. wood) or (has(wood .. "_log") and (wood .. "_log"))
    local planks = has("planks_" .. wood) and ("planks_" .. wood) or (has(wood .. "_planks") and (wood .. "_planks"))
    if log and planks then
        survival.register_craft({ id = "survival:" .. planks, output = planks, count = 4, recipe = { { log } } })
    end
    planks_any = planks_any or planks
    -- 4 planks in a square -> a workbench (fits the inventory's 2x2 grid, like Minecraft)
    if planks and has("workbench") then
        survival.register_craft({ id = "survival:workbench_from_" .. planks, output = "workbench", count = 1,
            recipe = { { planks, planks }, { planks, planks } } })
    end
    -- 2 planks stacked -> 4 sticks
    if planks and has("stick") then
        survival.register_craft({ id = "survival:sticks_from_" .. planks, output = "stick", count = 4,
            recipe = { { planks }, { planks } } })
    end
end

-- Slabs, stairs and signs (at a workbench): 3 in a row -> 6 slabs, 6 as a staircase -> 4 stairs,
-- 6 planks over a stick -> 3 signs. Only for the ones this game has.
for _, wood in ipairs(woods) do
    local planks = has("planks_" .. wood) and ("planks_" .. wood) or (has(wood .. "_planks") and (wood .. "_planks"))
    if planks and has("slab_" .. wood) then
        survival.register_craft({ id = "survival:slab_" .. wood, output = "slab_" .. wood, count = 6, recipe = { { planks, planks, planks } } })
    end
    if planks and has("stairs_" .. wood) then
        survival.register_craft({ id = "survival:stairs_" .. wood, output = "stairs_" .. wood, count = 4,
            recipe = { { planks, "", "" }, { planks, planks, "" }, { planks, planks, planks } } })
    end
    if planks and has("sign_" .. wood) and has("stick") then
        survival.register_craft({ id = "survival:sign_" .. wood, output = "sign_" .. wood, count = 3,
            recipe = { { planks, planks, planks }, { planks, planks, planks }, { "", "stick", "" } } })
    end
end
for _, stone in ipairs({ "stone", "andesite" }) do
    if has(stone) and has("slab_" .. stone) then
        survival.register_craft({ id = "survival:slab_" .. stone, output = "slab_" .. stone, count = 6, recipe = { { stone, stone, stone } } })
    end
    if has(stone) and has("stairs_" .. stone) then
        survival.register_craft({ id = "survival:stairs_" .. stone, output = "stairs_" .. stone, count = 4,
            recipe = { { stone, "", "" }, { stone, stone, "" }, { stone, stone, stone } } })
    end
end
