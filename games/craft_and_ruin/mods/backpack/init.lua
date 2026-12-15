-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Backpacks (Craft & Ruin): extra storage you wear on your back.
--
--   * WEAR   put a backpack in the Backpack slot of your inventory (E; the bottom right equipment slot, or shift-click it).
--   * OPEN   press B (Settings > Controls > Backpacks changes the key). A storage screen opens with the backpack's slots above your
--            own storage and hotbar. Moving things is the inventory's own: click, right-click, drag, shift-click. E or Esc closes it.
--   * TWO SIZES   "backpack" 27 slots, "large_backpack" 54 slots. A backpack cannot go inside a backpack.
--   * CRAFT  backpack:        8 leather round a chest (workbench).        large_backpack: 7 leather, an iron ore and a backpack.
--   * KEPT   the contents belong to YOU and are saved with the world, not with the item: take the backpack off and they wait
--            (closed to you) until you wear one again; a smaller pack shows only its first slots, the rest wait for a bigger one.
--            If you die and the world does not keep your inventory, the contents fall with the rest.
--
-- For modders:
--   backpack.register("quiver_pack", { description = "Quiver Pack", texture = "quiver.png", slots = 18,
--                                      accepts = function(stack) return stack.name:find("arrow") ~= nil end })
--       a backpack of your own (slots: a multiple of 9, up to 54; `accepts` filters what may go in; craft: a survival.register_craft
--       of your own).    Texture: a picture in your mod's textures folder.
--   backpack.is_backpack(name) -> true       backpack.worn() -> the item name in the Backpack slot, or nil
--   backpack.size() -> slots the worn backpack shows (0: none worn)
--   backpack.open() -> true if a screen opened (what B does)     backpack.close()
--   backpack.contents() -> { {name, count, meta}, ... } everything stored (all slots, even hidden ones)
--   backpack.add(name, count, meta) -> how many did NOT fit     (puts things in the worn backpack)
--   backpack.take(name, count) -> how many were taken            backpack.find({ names }) -> name, slot (the first stack of one of them)
--   backpack.on_open(fn()) / backpack.on_close(fn())
--
-- Docs: docs/guides/backpack.md.  Tests: mods/backpack/tests/backpack_test.lua

backpack = backpack or {}
local B = backpack

local defs = {}                   -- item name -> { slots, accepts }
local MAX_SLOTS = 54
local KEY_B = 66                  -- GLFW_KEY_B, in case the key table isn't there yet
local open_cbs, close_cbs = {}, {}
local cache                       -- while the screen is open: the slots as a table (slot -> { name, count, meta })

local function say(msg) if chat and chat.send then chat.send(msg, 1, 0.8, 0.4) end end
local function inv() return survival and survival.inventory end

-- ---------------------------------------------------------------------------
-- Saving: one line per slot, "name<TAB>count<TAB>meta" (the meta is %-encoded), kept with the world like the inventory is
-- ---------------------------------------------------------------------------
local STORAGE = "backpack:slots"
local function esc(s) return (tostring(s or ""):gsub("[%%\t\n;]", function(c) return string.format("%%%02X", c:byte()) end)) end
local function unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end

local function read()
    local slots = {}
    local raw = engine.get_storage and engine.get_storage(STORAGE) or nil
    if raw and raw ~= "" then
        local i = 0
        for line in (raw .. "\n"):gmatch("(.-)\n") do
            i = i + 1
            local name, count, meta = line:match("^([^\t]*)\t(%d+)\t?(.*)$")
            if name and name ~= "" and i <= MAX_SLOTS then slots[i] = { name = unesc(name), count = tonumber(count), meta = (meta ~= "") and unesc(meta) or nil } end
        end
    end
    return slots
end

local function write(slots)
    local lines, last = {}, 0
    for i = 1, MAX_SLOTS do if slots[i] then last = i end end
    for i = 1, last do
        local s = slots[i]
        lines[i] = s and (esc(s.name) .. "\t" .. s.count .. "\t" .. esc(s.meta)) or ""
    end
    if engine.set_storage then engine.set_storage(STORAGE, table.concat(lines, "\n")) end
end

local function slots_now() return cache or read() end

-- ---------------------------------------------------------------------------
-- What is worn
-- ---------------------------------------------------------------------------
function B.is_backpack(name) return defs[name] ~= nil end
function B.worn()
    local i = inv()
    local name = i and i.get_equipment and i.get_equipment("backpack")
    if name and defs[name] then return name end
    return nil
end
function B.size()
    local w = B.worn()
    return w and defs[w].slots or 0
end

function B.contents()
    local out, slots = {}, slots_now()
    for i = 1, MAX_SLOTS do local s = slots[i]; if s then out[#out + 1] = { name = s.name, count = s.count, meta = s.meta } end end
    return out
end

-- Put items into the worn backpack (stacking first); returns how many did not fit
function B.add(name, count, meta)
    local w = B.worn()
    if not w then return count end
    local d = defs[w]
    if defs[name] or (d.accepts and d.accepts({ name = name, count = count, meta = meta }) == false) then return count end
    if meta == "" then meta = nil end
    local max = (inv() and inv().stack_max and inv().stack_max(name)) or 64
    local slots = slots_now()
    for pass = 1, 2 do
        for i = 1, d.slots do
            if count <= 0 then break end
            local s = slots[i]
            if pass == 1 and s and s.name == name and (s.meta or "") == (meta or "") and s.count < max then
                local n = math.min(count, max - s.count); s.count = s.count + n; count = count - n
            elseif pass == 2 and not s then
                local n = math.min(count, max); slots[i] = { name = name, count = n, meta = meta }; count = count - n
            end
        end
    end
    if not cache then write(slots) end
    return count
end

-- Take items out of the worn backpack (first the stacks that come first); returns how many were taken
function B.take(name, count)
    local w = B.worn()
    if not w or (count or 0) <= 0 then return 0 end
    local slots, taken = slots_now(), 0
    for i = 1, defs[w].slots do
        local s = slots[i]
        if s and s.name == name and taken < count then
            local n = math.min(count - taken, s.count)
            s.count = s.count - n; taken = taken + n
            if s.count <= 0 then slots[i] = nil end
        end
    end
    if taken > 0 and not cache then write(slots) end
    return taken
end
-- The first stack of one of these items in the worn backpack: name, slot index (or nil)
function B.find(names)
    local w = B.worn()
    if not w then return nil end
    local slots = slots_now()
    for i = 1, defs[w].slots do
        local s = slots[i]
        if s and s.count > 0 then for _, n in ipairs(names) do if n == s.name then return s.name, i end end end
    end
end

-- ---------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------
function B.close()
    local i = inv()
    if cache and i and i.get_screen and i.get_screen() == "container" and i.set_open then i.set_open(false) end
end

function B.open()
    local i = inv()
    if not (i and i.open_container) then return false end
    local w = B.worn()
    if not w then
        say("Wear a backpack first: put it in the Backpack slot of your inventory (E).")
        return false
    end
    local d = defs[w]
    cache = read()
    local opened = i.open_container({
        title = (engine.get_block_description and engine.get_block_description(w)) or "Backpack",
        size = d.slots,
        get = function(n)
            local s = cache and cache[n]
            if not s then return nil end
            return { name = s.name, count = s.count, meta = s.meta }
        end,
        set = function(n, s)
            if not cache then return end
            if s and s.count > 0 then cache[n] = { name = s.name, count = s.count, meta = s.meta } else cache[n] = nil end
            write(cache)
        end,
        accepts = function(s)
            if defs[s.name] then return false end                         -- no backpack inside a backpack
            return not (d.accepts and d.accepts(s) == false)
        end,
        on_close = function()
            if cache then write(cache) end
            cache = nil
            for _, fn in ipairs(close_cbs) do pcall(fn) end
        end,
    })
    if not opened then cache = nil return false end
    for _, fn in ipairs(open_cbs) do pcall(fn) end
    return true
end

function B.on_open(fn) open_cbs[#open_cbs + 1] = fn end
function B.on_close(fn) close_cbs[#close_cbs + 1] = fn end

-- ---------------------------------------------------------------------------
-- Registering a backpack
-- ---------------------------------------------------------------------------
function B.register(name, def)
    def = def or {}
    local slots = math.floor((def.slots or 27) / 9) * 9
    if slots < 9 then slots = 9 end
    if slots > MAX_SLOTS then slots = MAX_SLOTS end
    defs[name] = { slots = slots, accepts = def.accepts }
    B.register_worn(name, def)
    local picture = def.texture or (name .. ".png")
    engine.register_block(name, 1, 1, 1, picture, nil, { description = def.description or name, inventory_image = picture })
    if survival and survival.register_equipment then survival.register_equipment(name, "backpack", { armor = 0 }) end
    if survival and survival.set_tooltip then
        pcall(survival.set_tooltip, name, { slots .. " slots", { text = "Wear it in the Backpack slot, press B to open", color = { 0.7, 0.7, 0.7 } } })
    end
    return true
end

-- The backpack on the player's BACK, seen by everyone (the engine's accessories: lualib/accessories.lua; docs/guides/accessories.md).
-- A pack of your own gets a look with  worn = { model = "my_pack.json", texture = "my_pack.png" }  (a model from Blockbench, made around
-- the middle of the back: +z goes away from it) or  worn = { boxes = { { from, size, uv } }, texture = "x.png", texture_size = { 64, 32 } };
-- without it you get the standard pack by size. worn = false: not drawn.
local accessories = rawget(_G, "accessories") or select(2, pcall(require, "accessories"))
if type(accessories) ~= "table" then accessories = nil end
B.worn_accessory = {}      -- item name -> accessory name
function B.register_worn(name, def)
    if not accessories or def.worn == false then return end
    local w = def.worn or {}
    local big = (defs[name] and defs[name].slots or 27) > 27
    local file = w.model or (big and "large_backpack_worn.json" or "backpack_worn.json")
    local picture = w.texture or (big and "large_backpack_worn.png" or "backpack_worn.png")
    local entry = { name = "backpack:" .. name, slot = "back", anchor = "back", texture = picture, description = (def.description or name) .. " (worn)" }
    -- the finished 3D model (tools/make_worn_model.py makes it); boxes of your own, or a plain sack if the model cannot be loaded
    if w.boxes then
        entry.boxes, entry.texture_size = w.boxes, w.texture_size or { 64, 32 }
    elseif accessories.available() then
        local model = engine.load_model(file, picture)
        if model and (not model.is_loaded or model:is_loaded()) then entry.model = model
        else
            print("[Backpack] the worn model " .. file .. " did not load: drawing a plain sack")
            entry.boxes, entry.texture_size = { { from = { -4, -5, 0 }, size = { 8, 10, 4 }, uv = { 0, 0 } } }, { 64, 32 }
        end
    else
        entry.boxes = { { from = { -4, -5, 0 }, size = { 8, 10, 4 }, uv = { 0, 0 } } }     -- (no models here: a dedicated server)
    end
    local ok, err = pcall(accessories.register, entry)
    if ok then B.worn_accessory[name] = "backpack:" .. name else print("[Backpack] could not make the worn model of " .. name .. ": " .. tostring(err)) end
end

B.register("backpack", { description = "Backpack", texture = "backpack.png", slots = 27 })
B.register("large_backpack", { description = "Large Backpack", texture = "large_backpack.png", slots = 54 })

if accessories then
    accessories.bind("back", function() local w = B.worn(); return w and B.worn_accessory[w] or nil end, { id = "backpack:worn", priority = 10 })
end

if survival and survival.register_craft then
    local have_chest = engine.get_block_id and (engine.get_block_id("chest") or 0) ~= 0
    survival.register_craft({ id = "backpack:backpack", output = "backpack",
        recipe = { { "leather", "leather", "leather" }, { "leather", have_chest and "chest" or "planks_oak", "leather" }, { "leather", "leather", "leather" } } })
    survival.register_craft({ id = "backpack:large_backpack", output = "large_backpack",
        recipe = { { "leather", "ore_iron", "leather" }, { "leather", "backpack", "leather" }, { "leather", "leather", "leather" } } })
end

-- Kept on a server between visits with the rest of your things (lualib/playerdata.lua)
do
    local pd = rawget(_G, "playerdata")
    if not pd then local ok, lib = pcall(require, "playerdata"); pd = ok and lib or nil end
    if pd and pd.register and not (engine.is_server and engine.is_server()) then
        pd.register("backpack:contents", {
            save = function() if cache then write(cache) end; return engine.get_storage and engine.get_storage(STORAGE) or "" end,
            load = function(text) if engine.set_storage then engine.set_storage(STORAGE, (text and text ~= "") and text or nil) end end,
        })
    end
end

-- Your items are your own: they fall when you die without keepInventory, and clear() empties them
if survival and survival.inventory and survival.inventory.add_stack_source then
    survival.inventory.add_stack_source({
        stacks = function() return B.contents() end,
        clear = function() cache = nil; write({}) end,
    })
end

-- B (a dedicated server has no keyboard: nothing to bind there)
if keybinds and keybinds.register and not (engine.is_server and engine.is_server()) then
    local key = (ui and type(ui.keys) == "table" and type(ui.keys.B) == "number") and ui.keys.B or KEY_B
    local PRESS = (ui and type(ui.actions) == "table" and type(ui.actions.PRESS) == "number") and ui.actions.PRESS or 1
    keybinds.register("open_backpack", { label = "Open Backpack", default = key, category = "Backpacks" }, function(action)
        if action ~= PRESS then return end
        if cache then B.close() else B.open() end
    end)
end

print("[Backpack] backpack (27 slots), large_backpack (54 slots)")
