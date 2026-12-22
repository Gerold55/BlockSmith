-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Chests (Craft & Ruin): wooden chests and double chests, one for every wood, built from the real planks and logs.
--
--   * CRAFT   8 planks round the edge of a workbench grid (the middle empty) make a chest of that wood. Oak planks make the plain
--             "chest" (the one castles and dungeons put their loot in); the others are "chest_birch", "chest_spruce"...
--   * LOOK    the corner posts are the wood's real log (bark and end grain), the panels its real planks, the seam round the lid
--             a band of bark, the latch its end grain. The models are models/chest_<wood>[_left|_right].json; they use the
--             textures of the planks and logs themselves, so a texture pack that changes the planks changes the chest.
--   * USE     right-click: a storage screen with 27 slots (54 for a double chest) above your inventory. Mouse moves are the
--             inventory's own: click to pick up / put down / swap, right-click for half / one, drag to spread, shift-click
--             to send a stack across. Close it with E or Esc. Breaking a chest drops everything in it.
--   * DOUBLE  put a chest next to another of the SAME wood that faces the same way (side by side, not behind) and they join into
--             one double chest; the model grows into one wide chest with one latch. Each half keeps its own 27 slots, so
--             breaking one half hands you its stuff and the other half simply becomes a single chest again. (Sneaking does not
--             stop the join yet; place the second chest turned another way, or one block apart, to keep two single chests.)
--   * SERVERS  the items live where the world does (the server, or the host's game); a joined player's right-click asks the server,
--             which sends the slots, checks every move and tells everybody else at the chest (net.lua has the message list).
--   * The items live in the block's data (lualib/containers.lua), saved with the chunk, so they work for loot tables
--     (loot.fill), hoppers, mods: containers.at(x, y, z):add("main", "apple", 3) works on every chest here.
--
-- For modders:
--   chests.register("willow", { description = "Willow Chest", planks = "planks_willow", texture = "willow_planks.png" })
--       a chest of your own wood. Models: models = { single = "models/x.json", left = ..., right = ... } (paths in YOUR mod;
--       tools/make_chest_models.py writes the nine we ship, copy it and change WOODS). Without models it borrows the oak chest's.
--       The block names are  chest_willow, chest_willow_left, chest_willow_right.  Craft: 8 `planks` in a ring (craft = false: none).
--   chests.is_chest(block) -> true for single and double halves      chests.info(block) -> { wood, kind = "single"|"left"|"right", single }
--   chests.partner(x, y, z) -> px, pz of the other half of a double chest (nil for a single one)
--   chests.slot_count(x, y, z) -> 27 or 54      chests.open(x, y, z) opens the screen      chests.names -> { wood = "chest_oak"... }
--   chests.on_join / chests.on_split (fn(x, y, z))   called when two chests join / a double chest falls apart
--
-- Docs: docs/guides/chests.md.  Tests: mods/chests/tests/chests_test.lua (and chests_net_test.lua for the server messages)

chests = chests or {}
local C = chests

local MODNAME = "chests"
C.names = C.names or {}                 -- wood -> single block name
local info = {}                         -- block name -> { wood, kind, single }
local wood_def = {}                     -- wood -> { single, left, right } block names
local join_cbs, split_cbs = {}, {}

local SINGLE_SLOTS = 27
-- meta 0..3 = the way the FRONT faces (the engine sets (look + 2) % 4: the front toward the placer). The placer's right, in x, z:
local RIGHT = { { -1, 0 }, { 0, -1 }, { 1, 0 }, { 0, 1 } }

local function have(name) return engine.get_block_id and (engine.get_block_id(name) or 0) ~= 0 end
local function facing_of(x, y, z)
    local m = engine.get_metadata and engine.get_metadata(x, y, z) or 0
    return (m or 0) % 4
end
local function block_at(x, y, z) return engine.get_block_name and engine.get_block_name(x, y, z) or "air" end

function C.is_chest(block) return info[block] ~= nil end
function C.info(block) return info[block] end
function C.on_join(fn) join_cbs[#join_cbs + 1] = fn end
function C.on_split(fn) split_cbs[#split_cbs + 1] = fn end
local function fire(list, x, y, z) for _, fn in ipairs(list) do pcall(fn, x, y, z) end end

-- The other half of a double chest: its x, z (nil when this is a single chest, or the partner is not there)
function C.partner(x, y, z)
    local i = info[block_at(x, y, z)]
    if not i or i.kind == "single" then return nil end
    local r = RIGHT[facing_of(x, y, z) + 1]
    local sign = (i.kind == "left") and 1 or -1            -- the left half's partner is on its right
    local px, pz = x + sign * r[1], z + sign * r[2]
    local o = info[block_at(px, y, pz)]                    -- the other half, whatever state its lid is in
    if o and o.wood == i.wood and o.kind == (i.kind == "left" and "right" or "left") and facing_of(px, y, pz) == facing_of(x, y, z) then return px, pz end
    return nil
end

local function containers_lib()
    local ok, c = pcall(require, "containers")
    return ok and c or nil
end

-- turn one half back into a single chest (its items stay)
local function make_single(x, y, z)
    local i = info[block_at(x, y, z)]
    if not i or i.kind == "single" then return end
    local cont = containers_lib()
    if cont then cont.swap(x, y, z, wood_def[i.wood].single) end
end

-- ---------------------------------------------------------------------------
-- Joining and splitting
-- ---------------------------------------------------------------------------
-- A chest was placed at x, y, z: join it with a single chest of the same wood and facing at its right or left
function C.try_join(x, y, z)
    local name = block_at(x, y, z)
    local i = info[name]
    if not i or i.kind ~= "single" then return false end
    local f = facing_of(x, y, z)
    local r = RIGHT[f + 1]
    local cont = containers_lib()
    if not cont then return false end
    for _, side in ipairs({ 1, -1 }) do                       -- right neighbour first: this one becomes the left half
        local nx, nz = x + side * r[1], z + side * r[2]
        if block_at(nx, y, nz) == name and facing_of(nx, y, nz) == f then
            local d = wood_def[i.wood]
            if side == 1 then cont.swap(x, y, z, d.left); cont.swap(nx, y, nz, d.right)
            else cont.swap(x, y, z, d.right); cont.swap(nx, y, nz, d.left) end
            fire(join_cbs, x, y, z)
            return true
        end
    end
    return false
end

-- A half was broken at x, y, z (facing f): its partner turns into a single chest again
function C.half_broken(x, y, z, block, meta)
    local i = info[block]
    if not i or i.kind == "single" then return end
    local f = (meta or 0) % 4
    local r = RIGHT[f + 1]
    local sign = (i.kind == "left") and 1 or -1
    local px, pz = x + sign * r[1], z + sign * r[2]
    local o = info[block_at(px, y, pz)]
    if o and o.wood == i.wood and o.kind == (i.kind == "left" and "right" or "left") then
        make_single(px, y, pz)
        fire(split_cbs, px, y, pz)
    end
end

-- ---------------------------------------------------------------------------
-- The lid: closed -> ajar -> open while a screen is open, and back. There are no animated block MODELS in the engine, so each
-- stage is its own block (chest_oak_ajar, chest_oak_open ...) that the chest is swapped to; the items and facing stay.
-- ---------------------------------------------------------------------------
C.lid_step = 0.07                  -- seconds between the stages
local function clock_lib() local ok, c = pcall(require, "clock") return ok and c or nil end

-- put the chest at x, y, z (and its other half) in lid stage 0 closed, 1 ajar, 2 open
local function set_lid(x, y, z, stage)
    local i = info[block_at(x, y, z)]
    local cont = containers_lib()
    if not i or not cont then return end
    local px, pz = C.partner(x, y, z)
    local function one(bx, bz)
        local bi = info[block_at(bx, y, bz)]
        local to = bi and wood_def[bi.wood].states[bi.kind][stage + 1]
        if to and bi.state ~= stage then cont.swap(bx, y, bz, to) end
    end
    one(x, z)
    if px then one(px, pz) end
end
C.set_lid = set_lid

local lid_token = {}                                          -- "x,y,z" -> the newest animation; older ones stop when it changes
function C.animate_lid(x, y, z, to)
    if engine.is_authority and not engine.is_authority() then return end
    local key = x .. "," .. y .. "," .. z
    local token = {}
    lid_token[key] = token
    local clock = clock_lib()
    local i = info[block_at(x, y, z)]
    if not i then return end
    local from = i.state
    if (to == 0) ~= (from == 0) then                          -- the lid starts to open or to close: its sound
        local snd = (C.sounds ~= false) and rawget(_G, "sound")
        if snd and snd.play then pcall(snd.play, (to == 0) and "chest_close" or "chest_open", { pos = { x + 0.5, y + 0.5, z + 0.5 }, gain = 0.8, pitch = 0.95 + math.random() * 0.1, group = "effects" }) end
    end
    if not clock or from == to then set_lid(x, y, z, to) return end
    local dir = (to > from) and 1 or -1
    local stage = from
    local function step()
        if lid_token[key] ~= token then return end
        stage = stage + dir
        set_lid(x, y, z, stage)
        if stage ~= to then clock.after(C.lid_step, step) else lid_token[key] = nil end
    end
    clock.after(C.lid_step, step)
end

-- ---------------------------------------------------------------------------
-- The screen
-- ---------------------------------------------------------------------------
-- The slots of the chest at x, y, z as one list of 27 (single) or 54 (double): left half first
local function halves(x, y, z)
    local cont = containers_lib()
    if not cont then return nil end
    local i = info[block_at(x, y, z)]
    if not i then return nil end
    local list = { cont.at(x, y, z) }
    if i.kind ~= "single" then
        local px, pz = C.partner(x, y, z)
        if px then
            local other = cont.at(px, y, pz)
            if i.kind == "left" then list = { list[1], other } else list = { other, list[1] } end
        else
            make_single(x, y, z)                              -- the partner is gone: repair
        end
    end
    for _, h in ipairs(list) do if h:size("main") < SINGLE_SLOTS then h:resize("main", SINGLE_SLOTS) end end
    return list
end

function C.slot_count(x, y, z)
    local h = halves(x, y, z)
    return h and #h * SINGLE_SLOTS or 0
end

local function title_for(block, n)
    local d = engine.get_block_description and engine.get_block_description(info[block] and wood_def[info[block].wood].single or block)
    d = (d and d ~= "") and d or "Chest"
    return n > SINGLE_SLOTS and ("Large " .. d) or d
end

function C.open(x, y, z)
    local block = block_at(x, y, z)
    if not info[block] then return false end
    if engine.is_authority and not engine.is_authority() then       -- joined to a server: it holds the chest, ask it (net.lua)
        if C.open_remote and C.open_remote(x, y, z) then return true end
        if chat and chat.send then chat.send("This chest can't be opened from here.", 1, 0.8, 0.4) end
        return true
    end
    local hs = halves(x, y, z)
    if not hs then return false end
    local inv = survival and survival.inventory
    if not (inv and inv.open_container) then return false end   -- no screen: containers.default_open lists them in chat
    local n = #hs * SINGLE_SLOTS
    if C.viewer_add then C.viewer_add(x, y, z, "\0local") else C.animate_lid(x, y, z, 2) end
    local opened = inv.open_container({
        title = title_for(block, n), size = n,
        get = function(i)
            local h = hs[math.floor((i - 1) / SINGLE_SLOTS) + 1]
            if not h then return nil end
            local item, count, meta = h:stack("main", (i - 1) % SINGLE_SLOTS + 1)
            if not item then return nil end
            return { name = item, count = count, meta = meta }
        end,
        set = function(i, s)
            local h = hs[math.floor((i - 1) / SINGLE_SLOTS) + 1]
            if not h then return end
            local slot = (i - 1) % SINGLE_SLOTS + 1
            if s and s.count > 0 then h:set_stack("main", slot, s.name, s.count, s.meta) else h:set_stack("main", slot) end
            if C.broadcast_slot then C.broadcast_slot(x, y, z, i, "\0local") end     -- guests looking into the same chest
        end,
        on_close = function()
            if C.viewer_remove then C.viewer_remove(x, y, z, "\0local") elseif info[block_at(x, y, z)] then C.animate_lid(x, y, z, 0) end
        end,
    })
    if not opened then if C.viewer_remove then C.viewer_remove(x, y, z, "\0local") else C.animate_lid(x, y, z, 0) end end
    return opened
end

-- ---------------------------------------------------------------------------
-- Registering a wood
-- ---------------------------------------------------------------------------
local function ring(p) return { { p, p, p }, { p, "", p }, { p, p, p } } end

function C.register(wood, def)
    def = def or {}
    local cont = containers_lib()
    if not cont then print("[Chests] lualib/containers.lua is missing: no chests") return false end
    local single = def.name or ((wood == "oak") and "chest" or ("chest_" .. wood))
    local left, right = single .. "_left", single .. "_right"
    local desc = def.description or ((wood:gsub("^%l", string.upper):gsub("_", " ")) .. " Chest")
    local tex = def.texture or (def.planks and (def.planks .. ".png")) or "planks_oak.png"
    local models = def.models or {}
    local STAGES = { [0] = "", [1] = "_ajar", [2] = "_open" }
    -- Own models: models = { single = "x.json", left = ..., right = ... }; for the lid add single_ajar, single_open, left_ajar ...
    -- (a chest without them simply does not open its lid). The chests we ship have all of them.
    local lid = (def.models == nil) or (models.single_ajar and models.single_open and true or false)
    local function model(kind, stage)
        local custom = models[kind .. STAGES[stage or 0]]
        if custom then return custom end
        return "models/chest_" .. ((def.model_wood) or wood) .. (kind == "single" and "" or ("_" .. kind)) .. STAGES[stage or 0] .. ".json"
    end
    local box = { 1 / 16, 0, 1 / 16, 15 / 16, 14 / 16, 15 / 16 }
    local function props(kind, stage)
        local p = {
            rotation = "facing", selection_box = box, collision_box = true,
            groups = { container = 1, chest = 1, wood = 1, flammable = 5 },
            model = model(kind, stage), item_model = (kind == "single") and model("single") or nil,
        }
        if kind == "left" then p.selection_box = { 0, 0, 1 / 16, 15 / 16, 14 / 16, 15 / 16 }
        elseif kind == "right" then p.selection_box = { 1 / 16, 0, 1 / 16, 1, 14 / 16, 15 / 16 } end
        return p
    end
    local states = { single = {}, left = {}, right = {} }
    for _, kind in ipairs({ "single", "left", "right" }) do
        local base = (kind == "single") and single or (kind == "left" and left or right)
        for stage = 0, (lid and 2 or 0) do
            local name = base .. STAGES[stage]
            local shown = (stage == 0) and (kind == "single")        -- only the closed single chest is in the creative menu
            cont.register(name, { description = desc, texture = { top = tex, sides = tex }, lists = { main = SINGLE_SLOTS },
                hardness = def.hardness or 2.5, tool = "axe", props = props(kind, stage),
                in_creative = shown or false,
                drops = (name ~= single) and single or nil })
            info[name] = { wood = wood, kind = kind, single = single, state = stage }
            states[kind][stage + 1] = name
        end
    end
    wood_def[wood] = { single = single, left = left, right = right, states = states }
    C.names[wood] = single
    if def.craft ~= false and def.planks and survival and survival.register_craft then
        survival.register_craft({ id = "chests:" .. single, output = single, count = 1, recipe = ring(def.planks) })
    end
    return true
end

local WOODS = { "oak", "birch", "spruce", "jungle", "acacia", "dark_oak", "mangrove", "cherry", "balsa" }
for _, w in ipairs(WOODS) do
    local planks = "planks_" .. w
    if have(planks) then
        local tex = ({ oak = "planks_oak.png", birch = "planks_birch.png", spruce = "cw_spruce_planks.png", jungle = "planks_jungle.png",
                       acacia = "acacia_planks.png", dark_oak = "planks_dark_oak.png", mangrove = "planks_mangrove.png",
                       cherry = "planks_cherry.png", balsa = "planks_balsa.png" })[w]
        C.register(w, { planks = planks, texture = tex })
    end
end

-- Chests on a server (joined players talk to the server in messages)
do
    local path = rawget(_G, "g_CurrentModPath")
    local ok, mk = pcall(dofile, (path or "..") .. "/net.lua")      -- ("..": the tests run from the tests folder)
    if ok and type(mk) == "function" then
        local ok2, err = pcall(mk, C, { halves = halves, title_for = title_for, info = info, block_at = block_at, SINGLE = SINGLE_SLOTS })
        if not ok2 then print("[Chests] net.lua: " .. tostring(err)) end
    else print("[Chests] net.lua: " .. tostring(mk)) end
end

-- The screen and the hooks (containers.install chains with the ones other mods made)
local cont = containers_lib()
if cont then
    cont.install()
    cont.on_open(function(x, y, z, block, player)
        if not info[block] then return false end
        return C.open(x, y, z)
    end)
    local prev_placed = _G.on_block_placed
    _G.on_block_placed = function(x, y, z, block, ...)
        if info[block] and info[block].kind == "single" and (not engine.is_authority or engine.is_authority()) then C.try_join(x, y, z) end
        if prev_placed then return prev_placed(x, y, z, block, ...) end
    end
    local prev_broken = _G.on_block_broken
    _G.on_block_broken = function(x, y, z, block, meta, ...)
        if info[block] and (not engine.is_authority or engine.is_authority()) and C.chest_gone then C.chest_gone(x, y, z) end
        if info[block] and info[block].kind ~= "single" and (not engine.is_authority or engine.is_authority()) then C.half_broken(x, y, z, block, meta) end
        if prev_broken then return prev_broken(x, y, z, block, meta, ...) end
    end
end

print("[Chests] " .. (function() local n = 0 for _ in pairs(C.names) do n = n + 1 end return n end)() .. " woods")
