-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Furnishings (Craft & Ruin): flower pots, saddles, armor stands, gunpowder.
--
-- FLOWER POTS   Right-click an empty pot with a flower, fern, sapling... to plant it; right-click a planted pot with an empty hand
--               to take the plant back. Add your own plants: furnishings.register_pot_plant("mymod:violet", "violet.png").
-- SADDLES       The creatures mod lets you put a saddle on a horse or a pig (right-click it with the saddle), then right-click
--               it with an empty hand to ride. W/S/A/D move, mouse steers, Ctrl gallops, Space jumps, Shift gets off.
-- ARMOR STANDS  Right-click the item to place one on the ground. Right-click the stand: turn it 45 degrees. Sneak + right-click:
--               change its pose. Punch it to pick it up. (It does not show worn armor yet: see docs/guides/furnishings.md.)
-- GUNPOWDER     Craft it: coal + bone meal + sand makes 2. Also found in the Rift's castle chests. (docs: furnishings.md)
--
-- Everything here is plain Lua on the public API: copy any part into your own mod.

furnishings = furnishings or {}
local F = furnishings

local function have(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end
local function item(name, picture, desc, extra)
    local opts = { description = desc, inventory_image = picture }
    for k, v in pairs(extra or {}) do opts[k] = v end
    engine.register_block(name, 1, 1, 1, picture, nil, opts)
end

-- A player in creative keeps their stack. Otherwise one item of the one in the hand goes (singleplayer / hosting: where the hotbar is).
local function consume(name)
    if engine.is_creative and engine.is_creative() then return true end
    if not (hotbar and hotbar.get_active_slot) then return false end
    local slot = hotbar.get_active_slot()
    local it, count = hotbar.get_slot(slot)
    if it ~= name then return false end
    if (count or 1) > 1 then hotbar.set_slot(slot, it, count - 1) else hotbar.set_slot(slot, "", 0) end
    return true
end
F.consume = consume

local function held_name(itemstack, clicker)
    if type(itemstack) == "table" then return itemstack.name or "" end
    if type(itemstack) == "string" then return itemstack end
    if hotbar and hotbar.get_active_slot then return (hotbar.get_slot(hotbar.get_active_slot())) or "" end
    return ""
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Gunpowder and the saddle (items)
-- ---------------------------------------------------------------------------------------------------------------------------
item("gunpowder", "furn_gunpowder.png", "Gunpowder")
item("saddle", "furn_saddle.png", "Saddle")
item("armor_stand", "furn_armor_stand.png", "Armor Stand")

if survival and survival.register_craft then
    -- No creepers in this game, so powder is made: charcoal-like coal, ground bone (the saltpetre) and sand
    survival.register_craft({ id = "furnishings:gunpowder", type = "shapeless", output = "gunpowder", count = 2,
                              recipe = { "coal", "bone_meal", "sand" } })
    -- ... or the real thing, from the saltpeter and sulfur flats around the volcanoes (core_blocks)
    survival.register_craft({ id = "furnishings:gunpowder_brimstone", type = "shapeless", output = "gunpowder", count = 3,
                              recipe = { "coal", "saltpeter", "sulfur" } })
    survival.register_craft({ id = "furnishings:saddle", output = "saddle",
                              recipe = { { "leather", "leather", "leather" }, { "string", "ore_iron", "string" } } })
    survival.register_craft({ id = "furnishings:armor_stand", output = "armor_stand",
                              recipe = { { "stick", "stick", "stick" }, { "", "stick", "" }, { "stick", "stone", "stick" } } })
end
-- Found in the Rift's ruins too
if loot and loot.add_entry then
    for _, tbl in ipairs({ "rift:chests/castle", "rift:chests/tower", "rift:chests/abyss" }) do
        pcall(loot.add_entry, tbl, { item = "gunpowder", count = { 2, 5 }, weight = 6 }, 1)
        pcall(loot.add_entry, tbl, { item = "saddle", weight = 2 }, 1)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Flower pots
-- ---------------------------------------------------------------------------------------------------------------------------
-- The pot is a small model block. Every plant has its own block, "furnishings:pot_<name>", whose model is the pot with the plant
-- crossed above it. (Models can't change with the block's data, so one block per plant is the simple way.)
local POT_BOX = { { from = { 5, 0, 5 }, to = { 11, 6, 11 }, faces = (function()
    local f = {}
    for _, s in ipairs({ "north", "east", "south", "west" }) do f[s] = { texture = "#0", uv = { 5, 0, 11, 6 } } end
    f.down = { texture = "#0" }
    return f
end)() },
  { from = { 6, 5.5, 6 }, to = { 10, 6, 10 }, faces = { up = { texture = "#1" }, down = { texture = "#1" } } } }   -- the soil, just under the rim

local function pot_model(id, plant_tex)
    local el = {}
    for _, e in ipairs(POT_BOX) do el[#el + 1] = e end
    if plant_tex then
        for _, ang in ipairs({ 45, -45 }) do
            el[#el + 1] = { from = { 3, 6, 7.99 }, to = { 13, 16, 8.01 },
                            rotation = { origin = { 8, 6, 8 }, axis = "y", angle = ang },
                            faces = { north = { texture = "#2" }, south = { texture = "#2" } } }
        end
    end
    engine.register_model(id, { textures = { ["0"] = "furn_pot.png", ["1"] = "furn_pot_soil.png", ["2"] = plant_tex or "furn_pot.png" }, elements = el })
end

local PLANTS = {}          -- plant item -> pot block name
local POTS = {}            -- pot block name -> plant item

local pot_props
local function pot_click(pos, node, clicker, itemstack)
    local x, y, z = pos.x, pos.y, pos.z
    local here = engine.get_block_name(x, y, z)
    local plant = POTS[here]
    local held = held_name(itemstack, clicker)
    if plant then                                      -- take the plant back
        if held ~= "" then return false end
        engine.set_block(x, y, z, "furnishings:pot")
        if engine.drop_item then engine.drop_item(plant, 1, x + 0.5, y + 0.9, z + 0.5) end
        return true
    end
    local target = PLANTS[held]
    if target and consume(held) then
        engine.set_block(x, y, z, target)
        return true
    end
    return false
end

F.pot_click = pot_click
pot_model("furnishings_pot", nil)
engine.register_block("furnishings:pot", 0.62, 0.33, 0.23, "furn_pot.png", nil, {
    description = "Flower Pot", model = "furnishings_pot", inventory_image = "furn_pot.png", placeable = true,
    selection_box = { 0.3125, 0, 0.3125, 0.6875, 0.375, 0.6875 }, collision_box = true,
    hardness = 0.2, transparent = true, on_rightclick = pot_click,
    groups = { crumbly = 1, flower_pot = 1 },
})
-- the item in the hotbar: a fired-clay pot from clay and a fire (the smelting recipe type is the furnace's job)
if survival and survival.register_craft then
    survival.register_craft({ id = "furnishings:pot", output = "furnishings:pot",
                              recipe = { { "clay", "", "clay" }, { "", "clay", "" } } })
end

--- furnishings.register_pot_plant(item, picture)  -> the plant can be put in a flower pot.
function F.register_pot_plant(plant, picture)
    if PLANTS[plant] then return end
    local safe = (plant:gsub("[^%w_]", "_"))
    local name = "furnishings:pot_" .. safe
    pot_model("furnishings_pot_" .. safe, picture)
    engine.register_block(name, 0.62, 0.33, 0.23, "furn_pot.png", nil, {
        description = "Flower Pot", model = "furnishings_pot_" .. safe,
        selection_box = { 0.3125, 0, 0.3125, 0.6875, 0.9, 0.6875 }, collision_box = true, hardness = 0.2, transparent = true,
        drops = "furnishings:pot", pick = "furnishings:pot", in_creative = false, on_rightclick = pot_click,
        groups = { crumbly = 1, flower_pot = 1 },
    })
    PLANTS[plant] = name
    POTS[name] = plant
end
-- breaking a planted pot also gives the plant back
if events and events.on then
    events.on("block_broken", function(e)
        local plant = POTS[e.block or ""]
        if plant and e.pos and engine.drop_item then engine.drop_item(plant, 1, e.pos.x + 0.5, e.pos.y + 0.8, e.pos.z + 0.5) end
    end)
end

-- Which plants fit: the flowers the plants mod made. (Ferns and grass are left out: their pictures are grey until the biome tints them,
-- and a model can't be tinted. Add more with furnishings.register_pot_plant.)
local CANDIDATES = {
    { "poppy", "cw_flower_poppy.png" }, { "flower_daisy", "cw_flower_daisy.png" }, { "flower_bluebell", "cw_flower_bluebell.png" },
    { "flower_azure_bluet", "cw_flower_azure_bluet.png" }, { "flower_allium", "cw_flower_allium.png" },
    { "flower_tulip_white", "cw_flower_tulip_white.png" }, { "flower_tulip_red", "cw_flower_tulip_red.png" },
    { "flower_tulip_pink", "cw_flower_tulip_pink.png" }, { "dandelion", "plants_dandelion.png" },
    { "cornflower", "plants_cornflower.png" }, { "lily_of_the_valley", "plants_lily_of_the_valley.png" },
}
for _, c in ipairs(CANDIDATES) do
    if have(c[1]) then F.register_pot_plant(c[1], c[2]) end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Armor stands
-- ---------------------------------------------------------------------------------------------------------------------------
local POSES = { "idle", "pose_out", "pose_wave", "pose_march" }
F.POSES = POSES

if entities and entities.register then
    entities.register("furnishings:armor_stand", {
        hitbox = { 0.6, 1.9 }, health = 6,
        model = "armor_stand.geo.json", texture = "armor_stand.png", animations = "armor_stand.animation.json",
        drops = { { "armor_stand", 1, 1 } },
        on_spawn = function(self, saved)
            self.data = self.data or {}
            self.data.pose = self.data.pose or 1
            self.data.turn = self.data.turn or 0
            self:set_animation(POSES[self.data.pose], 1, true)
            self:set_yaw(self.data.turn)
        end,
        on_step = function(self, dt)
            -- a stand stays where it was put
            self:set_velocity(0, select(2, self:get_velocity()), 0)
        end,
        on_right_click = function(self, player, held)
            self.data = self.data or {}
            local sneaking = false
            if engine.player_input then local i = engine.player_input(player); sneaking = i and i.sneak end
            if sneaking then
                self.data.pose = (self.data.pose % #POSES) + 1
                self:set_animation(POSES[self.data.pose], 1, true)
            else
                self.data.turn = ((self.data.turn or 0) + 45) % 360
                self:set_yaw(self.data.turn)
            end
        end,
        on_punch = function(self, puncher)
            local x, y, z = self:get_pos()
            if engine.drop_item then engine.drop_item("armor_stand", 1, x, y + 0.5, z) end
            self:remove()
            return false
        end,
    })
    engine.register_item_use("armor_stand", function(pointed)
        if pointed.repeat_click or not pointed.above then return false end
        if not entities.spawn then return false end
        local a = pointed.above
        local made = entities.spawn("furnishings:armor_stand", a.x + 0.5, a.y, a.z + 0.5, { egg = true })
        if made == nil and not (creatures and creatures.is_server) then return false end
        consume("armor_stand")
        return true
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Paintings
-- ---------------------------------------------------------------------------------------------------------------------------
-- An entity hung on a wall (flat panel, 1/16 thick). One kind per size so each has the right hit shape; the picture is the
-- instance's texture. Right-click: next picture of the same size. Punch: take it down. Place: right-click a wall's side with the item;
-- it picks a random picture whose size fits the free wall (1x1, 2x1, 1x2 or 2x2: needs that much free wall, to the right and up).
-- Add yours: furnishings.register_painting("mymod_sky", 2, 1, "my_picture.png")  (a texture made like tools/make_assets.py's: see docs)
F.paintings = {}          -- name -> { w, h, texture }
F.painting_sizes = {}     -- "2x1" -> list of names
local function size_key(w, h) return w .. "x" .. h end
function F.register_painting(name, w, h, texture)
    F.paintings[name] = { w = w, h = h, texture = texture or ("painting_" .. name .. ".png") }
    local k = size_key(w, h)
    F.painting_sizes[k] = F.painting_sizes[k] or {}
    table.insert(F.painting_sizes[k], name)
end
for _, p in ipairs({ { "moon", 1, 1 }, { "pine", 1, 1 }, { "lantern", 1, 1 }, { "sunset", 2, 1 }, { "mountains", 2, 1 }, { "dunes", 2, 1 },
                     { "tower", 1, 2 }, { "waterfall", 1, 2 }, { "rift", 2, 2 }, { "village", 2, 2 }, { "archway", 2, 2 } }) do
    F.register_painting(p[1], p[2], p[3])
end
item("painting", "furn_painting.png", "Painting")
if survival and survival.register_craft then
    survival.register_craft({ id = "furnishings:painting", output = "painting",
                              recipe = { { "stick", "stick", "stick" }, { "stick", "wool_white", "stick" }, { "stick", "stick", "stick" } } })
end

local function painting_kind(w, h) return "furnishings:painting_" .. size_key(w, h) end
-- put the picture and the turn in self.data on the entity (what it shows is kept in self.data, which the world saves)
local function apply_painting(self)
    local w, h = (self.name or ""):match("painting_(%d)x(%d)")
    if not w then return end
    local art = self.data and self.data.art
    if art and F.paintings[art] then self:set_model("painting_" .. w .. "x" .. h .. ".geo.json", F.paintings[art].texture) end
    if self.data and self.data.yaw then self:set_yaw(self.data.yaw) end
end
F.apply_painting = apply_painting
if entities and entities.register then
    for _, sz in ipairs({ { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 } }) do
        local w, h = sz[1], sz[2]
        entities.register(painting_kind(w, h), {
            hitbox = { 1.0, h * 1.0 }, health = 100, gravity = false, collides = false, solid = false, knockback = false,
            model = "painting_" .. size_key(w, h) .. ".geo.json", texture = "painting_" .. (F.painting_sizes[size_key(w, h)][1]) .. ".png",
            on_spawn = function(self, saved) apply_painting(self) end,
            on_step = function(self, dt) self:set_velocity(0, 0, 0) end,
            on_right_click = function(self, player, held)
                -- a painting hung over a sign passes a plain click to the sign behind it (sneak changes the picture)
                local s = self.data and self.data.sign
                local sneak = false
                if engine.player_input then local ok, i = pcall(engine.player_input, player); sneak = ok and i and i.sneak or false end
                if s and not sneak and signs and signs.by_block[engine.get_block_name(s.x, s.y, s.z)] then
                    local msg = string.format("%d %d %d front", s.x, s.y, s.z)
                    if creatures and creatures.is_server and signs._click then signs._click(player, msg)
                    elseif engine.send_to_server then engine.send_to_server("signs:click", msg)
                    elseif signs._click then signs._click(player, msg) end
                    return
                end
                local list = F.painting_sizes[size_key(w, h)]
                local cur = 1
                for i, n in ipairs(list) do if n == self.data.art then cur = i end end
                local nxt = list[(cur % #list) + 1]
                self.data.art = nxt
                self:set_model("painting_" .. size_key(w, h) .. ".geo.json", F.paintings[nxt].texture)
            end,
            on_punch = function(self, puncher)
                local x, y, z = self:get_pos()
                if engine.drop_item then engine.drop_item("painting", 1, x, y + 0.3, z) end
                self:remove()
                return true
            end,
        })
    end
    local function spawn_painting(a, nx, nz, rx, rz, sz, art, depth, sign)
        local cx = a.x + 0.5 + rx * (sz[1] - 1) / 2 - nx * depth
        local cz = a.z + 0.5 + rz * (sz[1] - 1) / 2 - nz * depth
        local yaw = math.deg(math.atan(nz, nx))
        local made = entities.spawn(painting_kind(sz[1], sz[2]), cx, a.y, cz)
        if made == nil then return creatures and creatures.is_server or false end
        made.data = made.data or {}
        made.data.art, made.data.yaw, made.data.sign = art, yaw, sign
        apply_painting(made)
        return true
    end
    local function air_here(x, y, z) return not engine.is_opaque(x, y, z) end
    -- Something a painting can hang on: a solid block, or a sign. A doorway filled with signs (a hidden door) counts as wall, so a painting
    -- hangs over it instead of treating the signs as an opening.
    local function is_sign_at(x, y, z)
        local b = engine.get_block_name(x, y, z)
        return signs ~= nil and signs.by_block ~= nil and signs.by_block[b] ~= nil
    end
    local function solid_here(x, y, z) return engine.is_opaque(x, y, z) or is_sign_at(x, y, z) end
    --- furnishings.place_painting(pointed [, art]) -> true if one was hung. `pointed` = { under = {x,y,z}, above = {x,y,z} } (the item calls this).
    function F.place_painting(pointed, want)
        if not (pointed.under and pointed.above and entities.spawn) then return false end
        local u, a = pointed.under, pointed.above
        local nx, nz = a.x - u.x, a.z - u.z
        if a.y ~= u.y or (nx == 0) == (nz == 0) then return false end              -- only the side of a wall
        local rx, rz = nz, -nx                                                      -- to the right of someone facing the wall
        local fits = {}
        for _, sz in ipairs({ { 1, 1 }, { 2, 1 }, { 1, 2 }, { 2, 2 } }) do
            local ok = true
            for i = 0, sz[1] - 1 do
                for j = 0, sz[2] - 1 do
                    local cx, cy, cz = a.x + rx * i, a.y + j, a.z + rz * i
                    if not air_here(cx, cy, cz) or not solid_here(cx - nx, cy, cz - nz) then ok = false end
                end
            end
            if ok then fits[#fits + 1] = sz end
        end
        if #fits == 0 then return false end
        local sz = fits[math.random(#fits)]
        if want and F.paintings[want] then sz = { F.paintings[want].w, F.paintings[want].h } end
        local list = F.painting_sizes[size_key(sz[1], sz[2])]
        local art = want or list[math.random(#list)]
        return spawn_painting(a, nx, nz, rx, rz, sz, art, 0.46)
    end
    --- furnishings.hang_over_sign(x, y, z [, art]) -> true if a 2x2 painting now hangs over the wall sign at x, y, z.
    --- It stands out in front of the board, covers the sign, and a plain right-click on it clicks the sign behind (a hidden switch /
    --- doorway: /sign teleport or /sign toggle); sneak + right-click changes the picture, a punch takes it down.
    function F.hang_over_sign(x, y, z, want)
        local block = engine.get_block_name(x, y, z)
        local def = signs and signs.by_block and signs.by_block[block]
        if not def or block ~= def.wall_name then return false end
        local meta = (engine.get_metadata and engine.get_metadata(x, y, z) or 0) % 4
        local nx, nz = 0, -1
        if meta == 1 then nx, nz = 1, 0 elseif meta == 2 then nx, nz = 0, 1 elseif meta == 3 then nx, nz = -1, 0 end
        local rx, rz = nz, -nx
        -- plane 0: the sign hangs on a wall behind it (the usual case; the painting stands out in front of the board).
        -- plane 1: the sign is IN the wall (a doorway filled with signs, the hidden door): the painting hangs one block further out,
        --          on the wall's face, covering the signs and the wall around them.
        for plane = 0, 1 do
            for _, off in ipairs({ { 0, 0 }, { -1, 0 }, { 0, -1 }, { -1, -1 } }) do     -- where the sign sits in the 2x2: try each corner
                local ox, oy, oz = x + rx * off[1], y + off[2], z + rz * off[1]
                local ok = true
                for i = 0, 1 do for j = 0, 1 do
                    local cx, cy, cz = ox + rx * i, oy + j, oz + rz * i
                    if plane == 0 then
                        if engine.is_opaque(cx, cy, cz) or not solid_here(cx - nx, cy, cz - nz) then ok = false end
                    else
                        if engine.is_opaque(cx + nx, cy, cz + nz) or not solid_here(cx, cy, cz) then ok = false end
                    end
                end end
                if ok then
                    local list = F.painting_sizes["2x2"]
                    if not list then return false end
                    local art = want or list[math.random(#list)]
                    local sgn = { x = x, y = y, z = z }
                    if plane == 0 then return spawn_painting({ x = ox, y = oy, z = oz }, nx, nz, rx, rz, { 2, 2 }, art, 0.36, sgn) end
                    return spawn_painting({ x = ox + nx, y = oy, z = oz + nz }, nx, nz, rx, rz, { 2, 2 }, art, 0.46, sgn)
                end
            end
        end
        return false
    end
    if signs and signs.item_on_sign then
        signs.item_on_sign["painting"] = function(x, y, z)
            if F.hang_over_sign(x, y, z) then consume("painting"); return true end
            return false
        end
    end
    engine.register_item_use("painting", function(pointed)
        if pointed.repeat_click then return false end
        if F.place_painting(pointed) then consume("painting"); return true end
        return false
    end)
end

if creative and creative.register_tab then
    local list = { "gunpowder", "saddle", "armor_stand", "painting", "furnishings:pot" }
    for plant, _ in pairs(PLANTS) do end
    creative.register_tab({ name = "Furnishings", icon = "armor_stand", items = list })
end
