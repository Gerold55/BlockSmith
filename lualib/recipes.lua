-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- recipes.lua - every recipe of the game, in one place, independent of any crafting screen.
--
-- This module only KNOWS recipes. A crafting screen (the survival mod's, or one of your own) asks it what a grid makes.
-- Any mod can add recipes whether or not a survival mod is installed.
--
-- Registering - the Luanti way (an id is made for you):
--
--   recipes.register_craft{ output = "planks 4", recipe = { { "log" } } }                       -- shaped (rows of names)
--   recipes.register_craft{ output = "stick 4", recipe = { { "planks" }, { "planks" } } }
--   recipes.register_craft{ type = "shapeless", output = "dye_red", recipe = { "poppy" } }
--   recipes.register_craft{ type = "cooking", output = "iron_ingot", recipe = "iron_ore", cooktime = 10 }   -- furnace
--   recipes.register_craft{ type = "fuel", recipe = "coal", burntime = 80 }
--   recipes.register_craft{ output = "bucket", recipe = { {"iron", "", "iron"}, {"", "iron", ""} },
--                           replacements = { { "bucket_water", "bucket" } } }                     -- what stays behind
--   recipes.register_craft{ output = "chest", recipe = ..., station = "workbench" }              -- only at a workbench
--   output = "name N" or output = "name", count = N.   Names can be an item, "#tag", or "group:name".
--
-- With an id (so it can be found, replaced or removed - the Minecraft way):
--
--   recipes.register("mymod:ruby_pickaxe", {
--       type = "shaped",
--       pattern = { "rrr", " s ", " s " },  key = { r = "ruby", s = "stick" },                  -- letters stand for items
--       output = { item = "ruby_pickaxe", count = 1 },
--   })
--   recipes.register("mymod:torch", { type = "shapeless", ingredients = { "coal", "stick" }, output = "torch 4" })
--
-- Taking recipes away or changing them:
--
--   recipes.remove("mymod:ruby_pickaxe")          -- by id (it stays in explain, marked removed)
--   recipes.remove_output("tnt")                  -- every recipe that makes tnt, from anything registered before
--   recipes.override("base:bread", { output = "bread 2" })       -- change fields of one recipe
--   recipes.get(id)  recipes.list{ type = "shaped", output = "planks" }  recipes.for_output("planks")  recipes.uses_of("log")
--
-- For a crafting screen:
--
--   local r = recipes.match{ w = 3, h = 3, cells = { "log", "", "", ... }, station = "workbench" }
--   -- r = { id, output = { item, count }, replacements = { [item] = what_it_leaves } }  or nil
--   local plan = recipes.craft{ w = 2, h = 2, cells = ..., station = nil }
--   -- plan = { recipe, output = { item, count }, take = { cell numbers, one of each }, give = { { item, count } ... } }
--   recipes.cooking_for("iron_ore") -> { output = { item, count }, time }      recipes.fuel_time("coal") -> seconds (0 if not fuel)
--
-- As data: recipes.load_file("recipes.json") with { "mymod:id": { ...same fields... }, ... }  (or a list of them)
--
-- New kinds of recipe (a brewing stand, an anvil): recipes.register_type("brewing", { title = "Brewing" }) and then
-- recipes.register("mymod:x", { type = "brewing", ... any fields ..., output = "potion" }); your machine finds them with
-- recipes.list{ type = "brewing" }. Crafting grids, cooking and fuel are built in.

local registry = registry or require("registry")
local tags = rawget(_G, "tags") or require("tags")

local recipes = {}
local Kind = registry.kind("recipe")      -- strict ids: namespace:name

local types = {}          -- name -> { title, ... }
local removals = {}       -- { output, owner, layer, rank, seq }
local rseq = 0
local active_cache = nil
local warned = {}

local function warn_once(key, text)
    if warned[key] then return end
    warned[key] = true
    registry.report_problem("Recipes", text)     -- printed AND shown on the loading screen
end

-- A bad recipe while mods are loading must not stop the mod file that registers it (the recipes after it would never
-- be read) and must not stop the game: say what is wrong (log + loading screen) and go on without that recipe.
-- After loading (a script registering a recipe at run time) the error is raised as before.
local function bad_recipe(message, level)
    if registry.loading() then
        local owner = registry.who()
        registry.report_problem("Recipes", "(mod " .. tostring(owner) .. ") " .. message:gsub("^%[Recipes%] ", "") .. " - that recipe was skipped")
        return nil
    end
    error(message, (level or 2) + 1)
end

local function invalidate() active_cache = nil end

-- ---- reading what a mod wrote ---------------------------------------------------------------------------------
-- "planks 4" -> "planks", 4          { item = "planks", count = 4 }  -> the same
local function parse_output(v, count)
    if type(v) == "string" then
        local item, n = v:match("^(.-)%s+(%d+)$")
        if item and item ~= "" then return { item = item, count = tonumber(n) } end
        return { item = v, count = count or 1 }
    elseif type(v) == "table" then
        local item = v.item or v.id or v[1]
        if type(item) ~= "string" then return nil end
        return { item = item, count = v.count or count or 1 }
    end
    return nil
end

local function ingredient(v)
    if type(v) == "table" then v = v.item or v.tag and ("#" .. v.tag) or v[1] end
    if v == nil or v == false then return "" end
    return v
end

local function stations_of(def)
    local st = def.station or def.stations
    if type(st) == "string" then return { st } end
    if type(st) == "table" and #st > 0 then return st end
    return nil
end

-- rows of names -> a padded grid
local function rows_to_grid(rows)
    local h, w = #rows, 0
    for _, row in ipairs(rows) do
        if type(row) ~= "table" then return nil, "each row of a shaped recipe is a list of names, like { \"log\", \"\" }" end
        w = math.max(w, #row)
    end
    local cells = {}
    for y, row in ipairs(rows) do
        for x = 1, w do cells[(y - 1) * w + x] = ingredient(row[x]) end
    end
    -- an empty row or column at the edge ({ "rrr", "   ", " s " } with a blank middle is fine, a blank last row is too) is not part of the
    -- shape: crafting grids are always trimmed to the smallest box that holds the items, so the recipe has to be as well
    local minr, maxr, minc, maxc = h + 1, 0, w + 1, 0
    for y = 1, h do for x = 1, w do
        local n = cells[(y - 1) * w + x]
        if n ~= nil and n ~= "" then minr, maxr, minc, maxc = math.min(minr, y), math.max(maxr, y), math.min(minc, x), math.max(maxc, x) end
    end end
    if maxr == 0 then return { w = 0, h = 0, cells = {} } end
    if minr > 1 or maxr < h or minc > 1 or maxc < w then
        local nw, nh, nc = maxc - minc + 1, maxr - minr + 1, {}
        for y = minr, maxr do for x = minc, maxc do nc[#nc + 1] = cells[(y - 1) * w + x] end end
        return { w = nw, h = nh, cells = nc }
    end
    return { w = w, h = h, cells = cells }
end

-- Every spelling of a recipe becomes one shape:
-- { type, output = {item,count}, w, h, cells (shaped), ingredients (shapeless), input (cooking/fuel), time, stations, mirror, replacements }
local function normalize(def)
    if type(def) ~= "table" then return nil, "a recipe is a table" end
    local t = def.type
    local out = {}
    for k, v in pairs(def) do out[k] = v end            -- keep any extra fields (custom types, titles, notes)
    out.station, out.stations = nil, nil
    out.stations = stations_of(def)

    local result = def.output or def.result
    if t == nil then
        if def.pattern then t = "shaped"
        elseif def.ingredients then t = "shapeless"
        elseif type(def.recipe) == "table" and type(def.recipe[1]) == "table" then t = "shaped"
        elseif type(def.recipe) == "table" then t = "shapeless"
        elseif def.burntime then t = "fuel"
        elseif def.cooktime or def.cookingtime then t = "cooking"
        else return nil, "say what it is: type = \"shaped\", \"shapeless\", \"cooking\" or \"fuel\" (or give a recipe = { { ... } })" end
    end
    if t == "crafting" then t = (def.shapeless and "shapeless") or (def.pattern or (type(def.recipe) == "table" and type(def.recipe[1]) == "table")) and "shaped" or "shapeless" end
    out.type = t

    if t ~= "fuel" then
        out.output = parse_output(result, def.count)
        if not out.output then return nil, "output is missing (output = \"planks 4\" or output = { item = \"planks\", count = 4 })" end
    else
        out.output = nil
    end
    out.result, out.count, out.recipe, out.station = nil, nil, nil, nil

    if t == "shaped" then
        local grid, err
        if def.pattern then
            local key = def.key or {}
            local rows = {}
            for _, line in ipairs(def.pattern) do
                local row = {}
                for ch in tostring(line):gmatch(".") do
                    if ch == " " or key[ch] == "" then row[#row + 1] = ""
                    else
                        local k = key[ch]
                        if k == nil then return nil, "pattern letter '" .. ch .. "' has no entry in key" end
                        row[#row + 1] = ingredient(k)
                    end
                end
                rows[#rows + 1] = row
            end
            grid, err = rows_to_grid(rows)
        else
            if type(def.recipe) ~= "table" then return nil, "recipe = { { \"a\", \"b\" }, { \"\", \"c\" } } (rows of names)" end
            grid, err = rows_to_grid(def.recipe)
        end
        if not grid then return nil, err end
        if grid.w == 0 or grid.h == 0 then return nil, "the shape is empty" end
        out.w, out.h, out.cells = grid.w, grid.h, grid.cells
        out.pattern, out.key = nil, nil
        if out.mirror == nil then out.mirror = true end
    elseif t == "shapeless" then
        local list = def.ingredients or def.recipe
        if type(list) ~= "table" or #list == 0 then return nil, "ingredients = { \"a\", \"b\" } (a list of names)" end
        out.ingredients = {}
        for i, v in ipairs(list) do out.ingredients[i] = ingredient(v) end
        out.ingredient = nil
    elseif t == "cooking" or t == "fuel" then
        local input = def.ingredient or def.input or def.recipe
        if type(input) == "table" then input = input.item or input[1] end
        if type(input) ~= "string" or input == "" then return nil, "recipe = \"item\" (the one thing that cooks / burns)" end
        out.input = input
        if t == "cooking" then out.time = def.cooktime or def.cookingtime or def.time or 10
        else out.time = def.burntime or def.time or 10 end
        out.cooktime, out.cookingtime, out.burntime, out.ingredient = nil, nil, nil, nil
    else
        if not types[t] then return nil, "unknown recipe type '" .. tostring(t) .. "' (types: shaped, shapeless, cooking, fuel" ..
            (next(types) and (", " .. (function() local l = {} for n in pairs(types) do l[#l + 1] = n end table.sort(l) return table.concat(l, ", ") end)()) or "") ..
            "; make your own with recipes.register_type)" end
    end

    -- replacements: Luanti { {"bucket_water", "bucket"} }  or  { bucket_water = "bucket" }
    if def.replacements then
        local map = {}
        for k, v in pairs(def.replacements) do
            if type(k) == "number" and type(v) == "table" then map[v[1]] = v[2] else map[k] = v end
        end
        out.replacements = map
    end
    return out
end

-- ---- registering ---------------------------------------------------------------------------------------------------
function recipes.register_type(name, def)
    if type(name) ~= "string" or name == "" then return bad_recipe("[Recipes] register_type(name, { title = ... })") end
    types[name] = def or {}
end

function recipes.register(id, def)
    local ok0, norm, err = pcall(normalize, def)
    if not ok0 then norm, err = nil, norm end                 -- (normalize itself tripped on something odd in the table)
    if not norm then return bad_recipe("[Recipes] recipe '" .. tostring(id) .. "': " .. tostring(err)) end
    local okr, rerr = pcall(Kind.register, id, norm)
    if not okr then return bad_recipe("[Recipes] recipe '" .. tostring(id) .. "': " .. tostring(rerr)) end
    invalidate()
    return id
end

local auto_count = {}
function recipes.register_craft(def)
    local ok0, norm, err = pcall(normalize, def)
    if not ok0 then norm, err = nil, norm end
    if not norm then return bad_recipe("[Recipes] register_craft: " .. tostring(err)) end
    local owner = registry.who()
    local name = norm.output and norm.output.item or ("fuel_" .. tostring(norm.input))
    name = name:gsub("^[%w_%-]+:", ""):gsub("[^%w_%-%./]", "_")
    local id
    if type(def.id) == "string" then id = def.id
    else
        local base = (owner:gsub("[^%w_%-]", "_")) .. ":" .. name
        if norm.type == "cooking" then base = base .. "_from_" .. tostring(norm.input):gsub("^[%w_%-]+:", "") end
        if norm.type == "fuel" then base = base .. "_fuel" end
        auto_count[base] = (auto_count[base] or 0) + 1
        id = auto_count[base] == 1 and base or (base .. "_" .. auto_count[base])
    end
    local okr, rerr = pcall(Kind.register, id, norm)
    if not okr then return bad_recipe("[Recipes] register_craft '" .. tostring(id) .. "': " .. tostring(rerr)) end
    invalidate()
    return id
end

-- ---- removing and changing --------------------------------------------------------------------------------------------
function recipes.remove(id) Kind.disable(id); invalidate() end
function recipes.restore(id) Kind.enable(id); invalidate() end
function recipes.override(id, patch, opts) Kind.override(id, patch, opts); invalidate() end

-- hides every recipe for an item that was registered BEFORE this call (by a lower layer, or earlier in the same layer);
-- a recipe the same mod adds afterwards stays, so "remove the old, add mine" works in either order
function recipes.remove_output(item)
    if type(item) ~= "string" then return bad_recipe("[Recipes] remove_output(item)") end
    local owner, layer = registry.who()
    rseq = rseq + 1
    removals[#removals + 1] = { output = item, owner = owner, layer = layer, rank = registry.LAYERS[layer] or 4,
                                seq = rseq, order = registry._order and registry._order() or 0 }
    invalidate()
end

-- ---- which recipes are in force ---------------------------------------------------------------------------------------------
-- A block somebody disabled (registry.disable("block", name)) is gone from the game, so a recipe that makes it or needs it
-- can never be used: it is left out of lookups (and comes back if the block is enabled again).
local function names_in(d)
    local list = {}
    if d.output then list[#list + 1] = d.output.item end
    for _, c in ipairs(d.cells or {}) do list[#list + 1] = c end
    for _, c in ipairs(d.ingredients or {}) do list[#list + 1] = c end
    if d.input then list[#list + 1] = d.input end
    return list
end
local function uses_disabled_block(d)
    local block = registry.get_kind("block")
    if not block then return false end
    for _, n in ipairs(names_in(d)) do
        if type(n) == "string" and n ~= "" and n:sub(1, 1) ~= "#" and n:sub(1, 6) ~= "group:" and block.exists(n) and block.is_disabled(n) then return true end
    end
    return false
end

local function is_removed(id, info)
    for _, r in ipairs(removals) do
        local def = Kind.raw(id)
        if def and def.output and def.output.item == r.output then
            local lr = registry.LAYERS[info.layer] or 4
            if lr < r.rank or (lr == r.rank and info.order < r.order) then return true end
        end
    end
    return false
end

-- A recipe changed with recipes.override(id, { ... }) carries the fields the way the modder wrote them
-- (output = "bread 2", count = 2, station = "workbench", pattern = {...}). Put them in the same shape register uses.
local function refine(def)
    local shape = def.pattern ~= nil or def.key ~= nil or type(def.recipe) == "table"
    local plain = shape or type(def.output) == "string" or def.result ~= nil or type(def.count) == "number"
        or def.station ~= nil or def.cooktime ~= nil or def.cookingtime ~= nil or def.burntime ~= nil
    if not plain then return def end
    local c = {}
    for k, v in pairs(def) do c[k] = v end
    if c.output ~= nil or c.result ~= nil or c.count ~= nil then
        local cur = c.result
        if cur == nil then cur = c.output end
        local o = parse_output(cur, c.count)
        if o and type(c.count) == "number" then o.count = c.count end      -- an explicit count wins over "name N"
        c.output, c.result, c.count = o, nil, nil
    end
    if c.cooktime ~= nil or c.cookingtime ~= nil or c.burntime ~= nil then
        c.time = c.cooktime or c.cookingtime or c.burntime
        c.cooktime, c.cookingtime, c.burntime = nil, nil, nil
    end
    if c.station ~= nil or c.stations ~= nil then
        c.stations = stations_of(c); c.station = nil
    end
    if shape then
        -- a new shape or ingredient list: read it again from scratch
        if c.type == "shaped" then c.cells, c.w, c.h = nil, nil, nil end
        local fresh = {}
        for k, v in pairs(c) do fresh[k] = v end
        local norm, err = normalize(fresh)
        if not norm then
            warn_once("refine:" .. tostring(c.output and c.output.item), "an override left a recipe unreadable (" .. tostring(err) .. "); the original is kept")
            return def
        end
        c = norm
        c.pattern, c.key, c.recipe = nil, nil, nil
    end
    return c
end

local function tag_count(def)
    local n = 0
    local function look(s) if type(s) == "string" and (s:sub(1, 1) == "#" or s:sub(1, 6) == "group:") then n = n + 1 end end
    for _, c in ipairs(def.cells or {}) do look(c) end
    for _, c in ipairs(def.ingredients or {}) do look(c) end
    look(def.input)
    return n
end

local function active()
    if active_cache then return active_cache end
    local list = {}
    for _, id in ipairs(Kind.list()) do
        local info = Kind.owner(id)
        if not is_removed(id, info) and not uses_disabled_block(Kind.raw(id)) then
            local def = refine(Kind.raw(id))
            list[#list + 1] = { id = id, def = def, order = info.order, score = tag_count(def) }
        end
    end
    -- exact names before tags, then registration order
    table.sort(list, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return a.order < b.order
    end)
    active_cache = list
    return list
end

local function with_id(entry)
    local c = registry.deep_copy(entry.def)
    c.id = entry.id
    return c
end

function recipes.get(id)
    local def = Kind.get(id)
    if not def then return nil end
    for _, e in ipairs(active()) do if e.id == id then local d = registry.deep_copy(e.def); d.id = id; return d end end
    return nil
end

-- recipes.list{ type = "shaped", output = "planks", owner = "mymod", uses = "log" }  (all fields optional)
function recipes.list(filter)
    filter = filter or {}
    local out = {}
    for _, e in ipairs(active()) do
        local d = e.def
        local keep = true
        if filter.type and d.type ~= filter.type then keep = false end
        if keep and filter.output and not (d.output and d.output.item == filter.output) then keep = false end
        if keep and filter.owner and Kind.owner(e.id).owner ~= filter.owner then keep = false end
        if keep and filter.station then
            local ok = d.stations == nil
            for _, s in ipairs(d.stations or {}) do if s == filter.station then ok = true end end
            keep = ok
        end
        if keep and filter.uses and not recipes._uses(d, filter.uses) then keep = false end
        if keep then out[#out + 1] = with_id(e) end
    end
    return out
end

function recipes.for_output(item) return recipes.list({ output = item }) end

-- does this ingredient name accept that item?
local function accepts(ing, item)
    if ing == "" then return item == "" or item == nil end
    if item == "" or item == nil then return false end
    if ing == item then return true end
    local c = ing:sub(1, 1)
    if c == "#" or ing:sub(1, 6) == "group:" then return tags.matches(item, ing) end
    return false
end
recipes.accepts = accepts

function recipes._uses(d, item)
    local function any(list) for _, c in ipairs(list or {}) do if c ~= "" and accepts(c, item) then return true end end return false end
    if d.type == "shaped" then return any(d.cells) end
    if d.type == "shapeless" then return any(d.ingredients) end
    if d.input then return accepts(d.input, item) end
    return false
end
function recipes.uses_of(item) return recipes.list({ uses = item }) end

-- ---- crafting grids ------------------------------------------------------------------------------------------------------------
local function station_ok(d, station)
    if not d.stations then return true end
    for _, s in ipairs(d.stations) do if s == station then return true end end
    return false
end

-- can a recipe (as returned by list/get) be made at this station? (a recipe without stations: anywhere)
function recipes.accepts_station(def, station) return station_ok(def, station) end

-- the smallest box that holds every filled cell: rows (lists of names) and the cell numbers of each
local function trim(grid)
    local w, h, cells = grid.w, grid.h or math.ceil(#grid.cells / grid.w), grid.cells
    local minr, maxr, minc, maxc = h + 1, 0, w + 1, 0
    for r = 1, h do for c = 1, w do
        local n = cells[(r - 1) * w + c]
        if n ~= nil and n ~= "" then
            minr, maxr = math.min(minr, r), math.max(maxr, r)
            minc, maxc = math.min(minc, c), math.max(maxc, c)
        end
    end end
    if maxr == 0 then return nil end
    local rows, index = {}, {}
    for r = minr, maxr do
        local row, irow = {}, {}
        for c = minc, maxc do
            local i = (r - 1) * w + c
            row[#row + 1] = cells[i] or ""
            irow[#irow + 1] = i
        end
        rows[#rows + 1], index[#index + 1] = row, irow
    end
    return rows, index
end

local function shaped_matches(d, rows, mirror)
    if d.h ~= #rows or d.w ~= #rows[1] then return false end
    for r = 1, d.h do
        for c = 1, d.w do
            local want = d.cells[(r - 1) * d.w + (mirror and (d.w - c + 1) or c)]
            if not accepts(want, rows[r][c]) then return false end
        end
    end
    return true
end

-- every ingredient needs a different item of the grid (tags allowed): small backtracking search
local function shapeless_matches(d, items)
    if #d.ingredients ~= #items then return false end
    local used = {}
    local function place(i)
        if i > #d.ingredients then return true end
        for j, it in ipairs(items) do
            if not used[j] and accepts(d.ingredients[i], it) then
                used[j] = true
                if place(i + 1) then return true end
                used[j] = false
            end
        end
        return false
    end
    return place(1)
end

-- recipes.match{ w, h, cells, station } -> the first recipe the grid makes (a copy), or nil
function recipes.match(grid)
    if type(grid) ~= "table" or type(grid.w) ~= "number" or type(grid.cells) ~= "table" then
        error("[Recipes] match{ w = 3, h = 3, cells = { names... }, station = \"workbench\" }", 2)
    end
    local rows, index = trim(grid)
    if not rows then return nil end
    local items = {}
    for _, row in ipairs(rows) do for _, n in ipairs(row) do if n ~= "" then items[#items + 1] = n end end end
    for _, e in ipairs(active()) do
        local d = e.def
        if (d.type == "shaped" or d.type == "shapeless") and station_ok(d, grid.station) then
            if d.type == "shapeless" then
                if shapeless_matches(d, items) then return with_id(e), rows, index end
            elseif shaped_matches(d, rows, false) or (d.mirror ~= false and shaped_matches(d, rows, true)) then
                return with_id(e), rows, index
            end
        end
    end
    return nil
end

-- recipes.craft(grid) -> { recipe, output, take = { cell numbers }, give = { { item, count } } } or nil
-- take: one of each of these cells is used up; give: what the recipe leaves behind (a bucket, a bottle...)
function recipes.craft(grid)
    local r, rows, index = recipes.match(grid)
    if not r then return nil end
    local take, give = {}, {}
    for y, row in ipairs(rows) do
        for x, n in ipairs(row) do
            if n ~= "" then
                take[#take + 1] = index[y][x]
                local back = r.replacements and r.replacements[n]
                if back then give[#give + 1] = { item = back, count = 1 } end
            end
        end
    end
    return { recipe = r, output = { item = r.output.item, count = r.output.count }, take = take, give = give }
end

-- ---- cooking and fuel -------------------------------------------------------------------------------------------------------------
function recipes.cooking_for(item)
    for _, e in ipairs(active()) do
        if e.def.type == "cooking" and accepts(e.def.input, item) then
            return { output = { item = e.def.output.item, count = e.def.output.count }, time = e.def.time, id = e.id }
        end
    end
    return nil
end

function recipes.fuel_time(item)
    for _, e in ipairs(active()) do
        if e.def.type == "fuel" and accepts(e.def.input, item) then return e.def.time end
    end
    return 0
end

-- ---- data ---------------------------------------------------------------------------------------------------------------------------
function recipes.load(t, label)
    if type(t) ~= "table" then error("[Recipes] load: expected a table (" .. tostring(label) .. ")", 2) end
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    for _, k in ipairs(keys) do
        local def = t[k]
        if type(k) == "string" then
            recipes.register(k, def)
        else
            recipes.register_craft(def)               -- a list: ids are made
        end
    end
end

function recipes.load_file(path)
    local ok, json = pcall(require, "json")
    if not ok or not engine.read_mod_file then error("[Recipes] load_file: json support is missing", 2) end
    local text, why = engine.read_mod_file(path)
    if not text then error("[Recipes] load_file(" .. tostring(path) .. "): " .. tostring(why or "file not found"), 2) end
    local t, err = json.decode(text)
    if type(t) ~= "table" then error("[Recipes] load_file(" .. path .. "): " .. tostring(err or "not a JSON object"), 2) end
    recipes.load(t, path)
end

-- ---- checking, once everything is loaded -----------------------------------------------------------------------------------------------
-- A recipe that names an item nobody registered is the commonest mistake: say which recipe, which mod, and what was probably meant.
registry.on_mods_loaded(function()
    invalidate()
    local block = registry.get_kind("block")
    if not block or block.count() == 0 then return end
    local function known(name)
        if name == "" then return true end
        local c = name:sub(1, 1)
        if c == "#" or name:sub(1, 6) == "group:" then return true end
        return block.exists(name)
    end
    local bad, shown, suggestions, seen_names = 0, 0, 0, {}
    local tick = rawget(engine or {}, "loading_tick")
    local list = active()
    for index, e in ipairs(list) do
        if tick and index % 40 == 1 then pcall(tick, "Checking recipes " .. index .. " / " .. #list) end   -- keeps the window alive
        local d, info = e.def, Kind.owner(e.id)
        local names = {}
        if d.output then names[#names + 1] = d.output.item end
        for _, c in ipairs(d.cells or {}) do names[#names + 1] = c end
        for _, c in ipairs(d.ingredients or {}) do names[#names + 1] = c end
        if d.input then names[#names + 1] = d.input end
        for _, n in ipairs(names) do
            if not known(n) then
                bad = bad + 1
                -- (the "did you mean" search compares the name with every block: done once per name, and only for the
                -- first few, so a mod pack with thousands of broken recipes does not freeze the loading screen)
                local near = seen_names[n]
                if near == nil then
                    near = {}
                    if suggestions < 30 then suggestions = suggestions + 1; near = registry.suggest(n, block._entries) end
                    seen_names[n] = near
                end
                if shown < 25 then
                    if not warned["unknown:" .. e.id .. n] then shown = shown + 1 end
                    warn_once("unknown:" .. e.id .. n, "recipe '" .. e.id .. "' (mod " .. info.owner .. ") uses '" .. n ..
                        "', which no mod registered" .. (#near > 0 and (" - did you mean " .. table.concat(near, ", ") .. "?") or "") ..
                        ". It can never be made.")
                end
            end
        end
    end
    print("[Recipes] " .. #active() .. " recipes" .. (bad > 0 and (", " .. bad .. " with unknown items (see above)") or ""))
    if bad > shown then
        registry.report_problem("Recipes", (bad - shown) .. " more places in recipes name items nobody registered (only the first " .. shown .. " are listed in the log)")
    end
end)

Kind.on_register(invalidate, false)
registry.on_change(invalidate)

-- the Luanti name, where nothing else uses it
if rawget(engine, "register_craft") == nil then engine.register_craft = recipes.register_craft end

_G.recipes = recipes
return recipes
