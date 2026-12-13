-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Transport (Craft & Ruin): boats, minecarts, rails.
--
-- BOATS       Right-click water with a boat to put it down. Right-click the boat to get in. The mouse steers, W goes forward,
--             Ctrl is a little faster. Shift gets out. Punch it (nobody in it) to pick it up. Slow on land.
-- RAILS       "rail" joins every rail beside it (straight lines, corners, T-junctions): it is a model block that draws a piece
--             of track towards each neighbouring rail (the same engine feature as fences). "booster_rail" is a rail that speeds a
--             cart up. No slopes yet: carts run on flat ground. Put one on any block; it is flat and you walk over it.
-- MINECART    Right-click a rail with a minecart to put it on. Right-click it to get in; W speeds up, S brakes, Shift gets out.
--             Punch it to give it a push the way you face; sneak + punch picks it up. At a corner it turns by itself, at the end
--             of the line it stops.
--
-- API (for other mods)
--   transport.register_boat("mymod:cherry", { description = "Cherry Boat", planks = "planks_cherry", color = {r, g, b} })  -- (needs a model + picture: see tools/make_assets.py)
--   transport.RAILS["mymod:rail_x"] = true                      -- a block carts may run on
--   transport.cart_speed = 8  transport.cart_boost = 12         -- tweakables (blocks per second)

transport = transport or {}
local T = transport
T.RAILS = T.RAILS or {}
T.cart_speed = T.cart_speed or 8
T.cart_boost = T.cart_boost or 12
local floor = math.floor

local function have(name) return engine.get_block_id and engine.get_block_id(name) ~= 0 end
local function item(name, picture, desc)
    engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture })
end
local function consume(name)
    if furnishings and furnishings.consume then return furnishings.consume(name) end
    if engine.is_creative and engine.is_creative() then return true end
    if not (hotbar and hotbar.get_active_slot) then return false end
    local slot = hotbar.get_active_slot()
    local it, count = hotbar.get_slot(slot)
    if it ~= name then return false end
    if (count or 1) > 1 then hotbar.set_slot(slot, it, count - 1) else hotbar.set_slot(slot, "", 0) end
    return true
end
local function player_input(name) return engine.player_input and engine.player_input(name) or nil end
local function is_water(x, y, z)
    return nav and nav.is_water and nav.is_water(x, y, z)
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Boats
-- ---------------------------------------------------------------------------------------------------------------------------
local boats = {}
function T.register_boat(wood, def)
    local name = "boat_" .. wood
    boats[name] = true
    item(name, "tr_boat_" .. wood .. ".png", def.description or (wood .. " boat"))
    entities.register("transport:boat_" .. wood, riding.apply({
        hitbox = { 1.4, 0.3 }, health = 8, knockback = false, step_height = 0.1,
        model = "boat_" .. wood .. ".geo.json", texture = "boat_" .. wood .. ".png", animations = "boat.animation.json",
        on_spawn = function(self) self:set_animation("idle", 1, true) end,
        on_step = function(self)
            if self._boat_anim == "paddle" then self._boat_anim = "idle"; self:set_animation("idle", 1, true) end   -- (only called while empty)
        end,
        on_punch = function(self, puncher)
            if self.rider then return true end
            local x, y, z = self:get_pos()
            if engine.drop_item then engine.drop_item(name, 1, x, y + 0.5, z) end
            self:remove()
            return true
        end,
    }, { seat_height = 0.2, pose = "oars", seats = 2, seat_spacing = 0.9, turn_rate = 70, accel = 3, decel = 2, speed = 4.2, sprint_speed = 6, jump = 0, can_ride = function() return true end,
         animate = function(self, fwd, side, sprint)
             local want = (fwd ~= 0 or side ~= 0) and "paddle" or "idle"          -- the paddles stroke while you steer
             if rawget(_G, "player_anim") and player_anim.sit then          -- the rider rows while you drive
                 local pw = want == "paddle" and "paddle" or "oars"
                 local cur = player_anim.get_pose and player_anim.get_pose()
                 if cur ~= (pw == "paddle" and "sit_paddle" or "sit_oars") then pcall(player_anim.sit, pw, true) end
             end
             if self._boat_anim ~= want then self._boat_anim = want; self:set_animation(want, sprint and 1.5 or 1, true) end
             local x, y, z = self:get_pos()
             if not is_water(x, y + 0.2, z) and not is_water(x, y - 0.3, z) then        -- on land: it drags
                 local vx, vy, vz = self:get_velocity()
                 self:set_velocity(vx * 0.25, vy, vz * 0.25)
             end
         end }))
    engine.register_item_use(name, function(pointed)
        if pointed.repeat_click or not entities.spawn then return false end
        local x, y, z
        if pointed.fluid then x, y, z = pointed.fluid.x + 0.5, pointed.fluid.y + 0.9, pointed.fluid.z + 0.5
        elseif pointed.above then x, y, z = pointed.above.x + 0.5, pointed.above.y, pointed.above.z + 0.5
        else return false end
        local made = entities.spawn("transport:boat_" .. wood, x, y, z, {})
        if made == nil and not (creatures and creatures.is_server) then return false end
        consume(name)
        return true
    end)
    if def.planks and survival and survival.register_craft then
        survival.register_craft({ id = "transport:" .. name, output = name,
                                  recipe = { { def.planks, "", def.planks }, { def.planks, def.planks, def.planks } } })
    end
end

local WOODS = { { "oak", "Oak Boat", "planks_oak" }, { "spruce", "Spruce Boat", "planks_spruce" }, { "birch", "Birch Boat", "planks_birch" },
                { "jungle", "Jungle Boat", "planks_jungle" }, { "acacia", "Acacia Boat", "planks_acacia" },
                { "dark_oak", "Dark Oak Boat", "planks_dark_oak" } }
if entities and entities.register and riding and riding.apply then
    for _, w in ipairs(WOODS) do
        T.register_boat(w[1], { description = w[2], planks = have(w[3]) and w[3] or "planks_oak" })
    end
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- Rails (a model block that draws track towards each neighbouring rail)
-- ---------------------------------------------------------------------------------------------------------------------------
local function box(from, to, tex)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end
    return { from = from, to = to, faces = faces }
end
local function rail_models(base, rail_tex)
    local tex = { ["0"] = "tr_sleeper.png", ["1"] = rail_tex }
    engine.register_model(base .. "_post", { textures = tex, elements = {
        box({ 6, 0, 6 }, { 10, 1, 10 }, "#0") } })
    -- the arm: from the middle (z 8) out to the edge (z 0): two rails on two ties, pointing north
    engine.register_model(base .. "_arm", { textures = tex, elements = {
        box({ 2, 0, 1 }, { 14, 1, 3 }, "#0"), box({ 2, 0, 5 }, { 14, 1, 7 }, "#0"),
        box({ 3, 1, 0 }, { 4.5, 1.6, 8 }, "#1"), box({ 11.5, 1, 0 }, { 13, 1.6, 8 }, "#1") } })
    engine.register_model(base .. "_none", { textures = tex, elements = { box({ 7.9, 0, 7.9 }, { 8.1, 0.1, 8.1 }, "#0") } })
end
local function register_rail(name, picture, rail_tex, desc)
    local base = "transport_" .. name
    rail_models(base, rail_tex)
    engine.register_block(name, 0.6, 0.6, 0.62, picture, nil, {
        description = desc, inventory_image = picture, placeable = true,
        model = base .. "_post", connect_model = base .. "_arm",
        connect_models = { up = base .. "_none", down = base .. "_none" },
        connects_to = { "rail" }, joins = "rail",
        selection_box = { 0, 0, 0, 1, 0.15, 1 }, walkable = false, transparent = true,
        hardness = 0.7, tool = "pickaxe", groups = { rail = 1, attached_node = 1 },
    })
    T.RAILS[name] = true
end
if not have("rail") then
    register_rail("rail", "tr_rail.png", "tr_iron.png", "Rail")
    register_rail("booster_rail", "tr_booster_rail.png", "tr_gold.png", "Booster Rail")
end
if survival and survival.register_craft then
    survival.register_craft({ id = "transport:rail", output = "rail", count = 16,
        recipe = { { "iron_ingot", "", "iron_ingot" }, { "iron_ingot", "stick", "iron_ingot" }, { "iron_ingot", "", "iron_ingot" } } })
    survival.register_craft({ id = "transport:booster_rail", output = "booster_rail", count = 6,
        recipe = { { "gold_ingot", "", "gold_ingot" }, { "gold_ingot", "stick", "gold_ingot" }, { "gold_ingot", "iron_ingot", "gold_ingot" } } })
    survival.register_craft({ id = "transport:minecart", output = "minecart",
        recipe = { { "iron_ingot", "", "iron_ingot" }, { "iron_ingot", "iron_ingot", "iron_ingot" } } })
end

-- ---------------------------------------------------------------------------------------------------------------------------
-- The minecart
-- ---------------------------------------------------------------------------------------------------------------------------
item("minecart", "tr_minecart.png", "Minecart")

local function rail_at(x, y, z) return T.RAILS[engine.get_block_name(x, y, z)] == true end
T.rail_at = rail_at

-- At a cell centre, going (dx, dz): where next? Straight on if there is track, else a side turn (left or right), else nil.
local function choose(cx, cy, cz, dx, dz)
    if rail_at(cx + dx, cy, cz + dz) then return dx, dz end
    local a, b = -dz, dx          -- one side
    local sa, sb = rail_at(cx + a, cy, cz + b), rail_at(cx - a, cy, cz - b)
    if sa and not sb then return a, b end
    if sb and not sa then return -a, -b end
    if sa and sb then return a, b end
    return nil
end
-- The axis direction nearest to a yaw (degrees; the same turn the riding library uses: x = cos, z = sin)
local function axis_of_yaw(yaw)
    local r = (yaw or 0) * math.pi / 180
    local x, z = math.cos(r), math.sin(r)
    if math.abs(x) >= math.abs(z) then return (x >= 0) and 1 or -1, 0 end
    return 0, (z >= 0) and 1 or -1
end
T._choose, T._axis_of_yaw = choose, axis_of_yaw

if entities and entities.register then
    entities.register("transport:minecart", {
        hitbox = { 0.95, 0.7 }, health = 10, gravity = false,
        knockback = false,          -- the engine shoves "pushable" bodies away from the player: that is what slid the cart (and its rider) off the rails
        model = "minecart.geo.json", texture = "minecart.png",
        on_spawn = function(self, saved)
            self.data = self.data or {}
            self.data.v = self.data.v or 0
            self.data.dx = self.data.dx or 0; self.data.dz = self.data.dz or 1
            self.mount_t = 0
            self._riding_opts = { pose = "cart" }
        end,
        on_step = function(self, dt)
            local d = self.data
            local x, y, z = self:get_pos()
            if self.rider then
                self.mount_t = (self.mount_t or 0) + dt
                local inp = player_input(self.rider)
                if not inp then riding.dismount(self); return end
                if self.mount_t > 0.5 and inp.sneak then riding.dismount(self); return end
                if inp.forward then
                    if d.v < 0.3 then
                        local ax, az = axis_of_yaw(inp.yaw)
                        local cx0, cy0, cz0 = floor(x), floor(y + 0.1), floor(z)
                        local nx, nz = choose(cx0, cy0, cz0, ax, az)
                        if nx then d.dx, d.dz = nx, nz end
                    end
                    d.v = math.min(T.cart_speed, d.v + 6 * dt)
                elseif inp.back then d.v = math.max(0, d.v - 10 * dt) end
            end
            local cx, cy, cz = floor(x), floor(y + 0.1), floor(z)
            if not rail_at(cx, cy, cz) then
                -- off the rails: stands still, falls if nothing is under it
                local _, vy = self:get_velocity()
                if self:is_on_ground() then vy = 0 else vy = math.max(-12, (vy or 0) - 25 * dt) end
                self:set_velocity(0, vy, 0)
                d.v = 0
            else
                if engine.get_block_name(cx, cy, cz) == "booster_rail" then
                    if d.v < 2 then d.v = 2 end
                    d.v = math.min(T.cart_boost, d.v + 16 * dt)
                end
                d.v = d.v * (1 - 0.12 * dt)
                if d.v < 0.05 then d.v = 0 end
                if d.v > 0 then
                    -- move in small pieces so a slow frame can't skip over the middle of a corner
                    local left = d.v * dt
                    local guard = 0
                    while left > 1e-4 and guard < 40 and d.v > 0 do
                        guard = guard + 1
                        local step = math.min(left, 0.2)
                        left = left - step
                        cx, cz = floor(x), floor(z)
                        local ccx, ccz = cx + 0.5, cz + 0.5
                        local old = (d.dx ~= 0) and x or z
                        local center = (d.dx ~= 0) and ccx or ccz
                        local nx, nz = x + d.dx * step, z + d.dz * step
                        local new = (d.dx ~= 0) and nx or nz
                        if (old - center) * (new - center) <= 0 and old ~= new then
                            -- passes the middle of this cell: pick the way on
                            local ax, az = choose(cx, cy, cz, d.dx, d.dz)
                            if not ax then
                                x, z = ccx, ccz; d.v = 0                  -- end of the line
                            elseif ax ~= d.dx or az ~= d.dz then
                                x, z = ccx, ccz; d.dx, d.dz = ax, az      -- a corner
                            else x, z = nx, nz end
                        else x, z = nx, nz end
                    end
                end
                -- keep to the middle of the track
                local ccx, ccz = floor(x) + 0.5, floor(z) + 0.5
                if d.dx ~= 0 then z = z + (ccz - z) * math.min(1, 12 * dt) else x = x + (ccx - x) * math.min(1, 12 * dt) end
                self:set_pos(x, cy + 0.07, z)
                self:set_velocity(0, 0, 0)
                self:set_yaw((d.dx ~= 0) and 90 or 0)
            end
            if self.rider then
                local px, py, pz = self:get_pos()
                if engine.teleport_player then engine.teleport_player(self.rider, px, py + 0.18, pz) end
            end
        end,
        on_right_click = function(self, player, held)
            if self.rider then return end
            if riding and riding.mount then riding.mount(self, player) end
        end,
        on_punch = function(self, puncher)
            if self.rider then return true end
            local inp = player_input(puncher)
            local x, y, z = self:get_pos()
            if inp and inp.sneak then
                if engine.drop_item then engine.drop_item("minecart", 1, x, y + 0.5, z) end
                self:remove()
                return true
            end
            local ax, az = axis_of_yaw(inp and inp.yaw or 0)
            local nx, nz = choose(floor(x), floor(y + 0.1), floor(z), ax, az)
            if nx then self.data.dx, self.data.dz = nx, nz; self.data.v = math.max(self.data.v or 0, 4) end
            return true
        end,
        on_death = function(self)
            if riding and riding.dismount then riding.dismount(self) end
        end,
    })
    engine.register_item_use("minecart", function(pointed)
        if pointed.repeat_click or not entities.spawn then return false end
        local u = pointed.under
        if not (u and rail_at(u.x, u.y, u.z)) then return false end
        local made = entities.spawn("transport:minecart", u.x + 0.5, u.y + 0.07, u.z + 0.5, {})
        if made == nil and not (creatures and creatures.is_server) then return false end
        consume("minecart")
        return true
    end)
end

if creative and creative.register_tab then
    local list = { "rail", "booster_rail", "minecart" }
    for _, w in ipairs(WOODS) do list[#list + 1] = "boat_" .. w[1] end
    creative.register_tab({ name = "Transport", icon = "minecart", items = list })
end
