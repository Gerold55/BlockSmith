-- Scaffolding (Craft & Ruin): a light building frame you can climb and stack, and a small climbing library.
--
-- SCAFFOLDING   Craft 6 sticks + 1 string -> 6 scaffolding. Place one, then keep placing on top of it (or on its side) to build
--               a tower; walk into it and hold Space or W to climb, hold Shift to hold on, let go to slide down slowly.
--               You can stand on the top plate. Breaking one is instant and gives it back. Villager builders put it up
--               around a house while they build and take it down again afterwards.
--
-- CLIMBING      climbing.register("mymod:ladder")   -> the block can be climbed the same way (ladders, vines, ropes...)
--               climbing.is_climbable(name)          climbing.speed = 3.2 (blocks/second up)
--               Works for the player who runs the game (singleplayer, LAN host). On a server you joined, the server checks your
--               movement, so climbing there needs the server to run it (see docs/guides/scaffolding.md).
--
-- Everything here is plain Lua on the public API: copy it into your own mod.

climbing = climbing or {}
local K = climbing
K.blocks = K.blocks or {}
K.speed = K.speed or 4.0     -- Minecraft: 0.2 blocks per tick going up
K.slide = K.slide or 3.0     -- ... and it never falls faster than 0.15 per tick (3 blocks/s) while in it
function K.register(name) K.blocks[name] = true end
function K.is_climbable(name) return K.blocks[name] == true end

local floor = math.floor
local clinging = false

local function me() return engine.get_player_name and engine.get_player_name() end
local function cell_has(x, y, z) return K.blocks[engine.get_block_name(floor(x), floor(y), floor(z))] end

if events and events.on and engine.set_player_position and engine.get_player_position then
    events.on("update", function(e)
        if not (engine.is_in_game and engine.is_in_game()) then clinging = false; return end
        if engine.is_paused and engine.is_paused() then return end
        local x, y, z = engine.get_player_position()
        -- the body spans feet..head; touching a climbable cell at the feet or at the chest counts
        local inside = cell_has(x, y + 0.1, z) or cell_has(x, y + 0.9, z)
        -- standing on the top plate and sneaking: sink into the frame (Minecraft: you go down through a scaffolding when you crouch on it)
        if not inside and K.blocks[engine.get_block_name(floor(x), floor(y - 0.05), floor(z))] and (y - floor(y)) < 0.1 then
            local inp0 = engine.player_input and engine.player_input(me()) or {}
            if inp0.sneak then engine.set_player_position(x, y - 0.25, z); return end
        end
        if not inside then
            if clinging then
                clinging = false
                if engine.set_player_physics then engine.set_player_physics(me(), { speed = 1, jump = 1, gravity = 1 }) end
            end
            return
        end
        local name = me()
        local inp = engine.player_input and engine.player_input(name) or {}
        local dt = math.min(e.dt or 0.016, 0.1)
        if not clinging then
            clinging = true
        end
        if engine.set_player_physics then engine.set_player_physics(name, { speed = 0.5, jump = 0, gravity = 0 }) end
        local dy
        if inp.jump or inp.forward then dy = K.speed * dt
        elseif inp.sneak then dy = 0
        else dy = -K.slide * dt end
        -- never lift the head into a solid block
        if dy > 0 and engine.is_opaque and engine.is_opaque(floor(x), floor(y + 1.95 + dy), floor(z)) then dy = 0 end
        if dy ~= 0 then engine.set_player_position(x, y + dy, z) end
    end)
end
K.register("scaffolding")

-- ---------------------------------------------------------------------------------------------------------------------------
-- The block: a deck on top, four poles, a cross-brace on each side (drawn by a model)
-- ---------------------------------------------------------------------------------------------------------------------------
-- Minecraft's stable scaffolding: a 2-pixel plate on top (y 14..16, the lattice picture on its top and underside, the bamboo picture on its
-- edges) and four 2x14x2 legs with nothing between them. Pictures are cut from the texture where the part sits, as Minecraft does.
local function box(from, to, tex, top)
    local x0, y0, z0, x1, y1, z1 = from[1], from[2], from[3], to[1], to[2], to[3]
    local uv = {
        north = { x0, 16 - y1, x1, 16 - y0 }, south = { x0, 16 - y1, x1, 16 - y0 },
        east = { z0, 16 - y1, z1, 16 - y0 }, west = { z0, 16 - y1, z1, 16 - y0 },
        up = { x0, z0, x1, z1 }, down = { x0, z0, x1, z1 },
    }
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west" }) do faces[s] = { texture = tex, uv = uv[s] } end
    local tt = top or tex
    faces.up, faces.down = { texture = tt, uv = uv.up }, { texture = tt, uv = uv.down }
    return { from = from, to = to, faces = faces }
end
engine.register_model("scaffolding_frame", {
    textures = { ["0"] = "scaffold_deck.png", ["1"] = "scaffold_pole.png" },
    elements = {
        box({ 0, 14, 0 }, { 16, 16, 16 }, "#1", "#0"),                                              -- the plate
        box({ 0, 0, 0 }, { 2, 14, 2 }, "#1"), box({ 14, 0, 0 }, { 16, 14, 2 }, "#1"),              -- the four legs
        box({ 0, 0, 14 }, { 2, 14, 16 }, "#1"), box({ 14, 0, 14 }, { 16, 14, 16 }, "#1"),
    } })

engine.register_block("scaffolding", 0.78, 0.69, 0.36, "scaffold_item.png", nil, {
    description = "Scaffolding", inventory_image = "scaffold_item.png", placeable = true, model = "scaffolding_frame",
    selection_box = { 0, 0, 0, 1, 1, 1 }, collision_box = { 0, 0.875, 0, 1, 1, 1 },     -- walk through the frame, stand on the deck
    transparent = true, hardness = 0, drops = "scaffolding", groups = { scaffolding = 1, climbable = 1, oddly_breakable_by_hand = 3 },
})

if survival and survival.register_craft then
    survival.register_craft({ id = "scaffolding:scaffolding", output = "scaffolding", count = 6,
        recipe = { { "stick", "string", "stick" }, { "stick", "", "stick" }, { "stick", "", "stick" } } })
end
if creative and creative.register_tab then
    creative.register_tab({ name = "Scaffolding", icon = "scaffolding", items = { "scaffolding" } })
end
