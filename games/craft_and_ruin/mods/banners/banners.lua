-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Banners: items, the entities (standing, on a wall, the pieces of a split one, the pattern layers), how they are placed, changed and taken down.
-- See init.lua for the overview and docs/guides/banners.md for the player's and the modder's side.
--
-- A banner is the plain cloth (entity banners:standing / banners:wall) plus up to B.MAX_LAYERS "layers": one extra entity per layer,
-- standing exactly on the cloth, wearing a transparent picture of one pattern in one colour (like Minecraft's banner patterns).
-- The design lives in the cloth entity's self.data: base (colour), layers ("pattern:colour" strings), sel (the pattern the next layer will use).
local B = banners
local designs = dofile(banners.mod_path .. "/designs.lua")
B.colours, B.patterns, B.MAX_LAYERS = designs.colours, designs.patterns, designs.layers or 6
B.shapes, B.tops = designs.shapes or { "straight" }, designs.tops or { "flat" }

local function index_of(list, v) for i, x in ipairs(list) do if x == v then return i end end return nil end
B.RGB = {                       -- the cloth colour of each banner item (r, g, b 0..1)
    white = { .93, .93, .94 }, orange = { .92, .5, .11 }, magenta = { .78, .31, .74 }, light_blue = { .23, .7, .85 }, yellow = { 1, .85, .24 },
    lime = { .5, .78, .12 }, pink = { .95, .55, .67 }, gray = { .28, .31, .32 }, light_gray = { .62, .62, .59 }, cyan = { .09, .61, .61 },
    purple = { .54, .2, .72 }, blue = { .24, .27, .67 }, brown = { .51, .33, .2 }, green = { .37, .49, .09 }, red = { .69, .18, .15 }, black = { .11, .11, .13 } }

-- ---- designs ----------------------------------------------------------------------------------------------------------------------
function B.valid_colour(c) return index_of(B.colours, c) ~= nil end
function B.valid_pattern(p) return index_of(B.patterns, p) ~= nil end
function B.valid_shape(p) return index_of(B.shapes, p) ~= nil end
--- banners.texture(base) -> the picture of the plain cloth;  banners.layer_texture(pattern, colour) -> the transparent picture of one layer
function B.texture(base) return string.format("banner_%s_plain.png", B.valid_colour(base) and base or "white") end
function B.layer_texture(pattern, colour) return string.format("banner_layer_%s_%s.png", pattern, colour) end
--- banners.next_pattern(pattern) -> the pattern after it in B.patterns (the first one for nil, wrapping round)
function B.next_pattern(p)
    local i = index_of(B.patterns, p) or 0
    return B.patterns[i % #B.patterns + 1]
end
--- banners.add_pattern(name, picture_by_colour): a pattern of your own. `picture_by_colour(colour)` returns the transparent 64x72 picture
--- (same layout as banner_layer_*.png) for each of B.colours.
local custom = {}
function B.add_pattern(name, picture_for)
    assert(type(name) == "string" and name:match("^[%w_]+$") and type(picture_for) == "function", "banners.add_pattern(name, function(colour) return picture end)")
    if not index_of(B.patterns, name) then B.patterns[#B.patterns + 1] = name end
    custom[name] = picture_for
end
function B.layer_texture(pattern, colour)
    if custom[pattern] then return custom[pattern](colour) end
    return string.format("banner_layer_%s_%s.png", pattern, colour)
end
local function pack(layers) local t = {}; for i, l in ipairs(layers) do t[i] = l[1] .. ":" .. l[2] end return t end
local function unpack_layers(list)
    local out = {}
    for _, s in ipairs(list or {}) do
        local p, c = tostring(s):match("^([%w_]+):([%w_]+)$")
        if p and B.valid_colour(c) then out[#out + 1] = { p, c } end
    end
    return out
end

-- ---- items ------------------------------------------------------------------------------------------------------------------------
local function title(c) return (c:gsub("_", " "):gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end)) end
B.title = title
for _, c in ipairs(B.colours) do
    local rgb = B.RGB[c] or { 1, 1, 1 }
    engine.register_block("banner_" .. c, rgb[1], rgb[2], rgb[3], "banner_item_" .. c .. ".png", nil,
        { description = title(c) .. " Banner", inventory_image = "banner_item_" .. c .. ".png" })
end
function B.item(base) return "banner_" .. base end
function B.colour_of_item(name) return name and name:match("^banner_(.+)$") end


-- ---- the entities -------------------------------------------------------------------------------------------------------------------
local KINDS = { standing = "banners:standing", wall = "banners:wall", layer = "banners:layer" }
B.KINDS = KINDS
local function say(player, text) if engine.message_player and player then pcall(engine.message_player, player, text) end end
local function sneaking(player)
    if engine.player_input and player then
        local ok, i = pcall(engine.player_input, player)
        if ok and type(i) == "table" then return i.sneak and true or false end
    end
    return false
end
local function shape_of(self) local d = self.data or {}; return B.valid_shape(d.shape) and d.shape or B.shapes[1], (d.tabs and "tabs" or "flat") end
local function base_model(self)
    local shape, top = shape_of(self)
    return string.format("banner_%s_%s_%s.geo.json", self.name == KINDS.standing and "standing" or "wall", shape, top)
end
local function apply_scale(self) local k = (self.data and self.data.scale) or 1; if k ~= 1 and self.set_scale then self:set_scale(k, true) end end

--- banners.layers(self) -> { {pattern, colour}, ... } from the bottom layer up
function B.layers(self) return unpack_layers(self.data and self.data.layers) end
--- banners.design(self) -> base colour, layers
function B.design(self) local d = self.data or {}; return d.base or "white", B.layers(self) end

local function layer_entities(self)
    if not (entities and entities.in_radius) then return {} end
    local x, y, z = self:get_pos()
    return entities.in_radius(x, y, z, 0.15, KINDS.layer)
end
local function clear_layers(self) for _, e in ipairs(layer_entities(self)) do e:remove() end end

-- put the cloth's own picture and rebuild the layer entities (only the world side spawns entities; on a joined client they arrive by themselves)
function B.refresh(self, keep_layers)
    self.data = self.data or {}
    local d = self.data
    d.base = B.valid_colour(d.base) and d.base or "white"
    self:set_model(base_model(self), B.texture(d.base))
    if d.yaw then self:set_yaw(d.yaw) end
    apply_scale(self)
    if keep_layers then return end
    clear_layers(self)
    local x, y, z = self:get_pos()
    local shape, top = shape_of(self)
    for i, l in ipairs(B.layers(self)) do
        local e = entities.spawn(KINDS.layer, x, y, z)
        if e then
            e.data = e.data or {}
            e.data.model = string.format("banner_layer_%s_%s_%d.geo.json", shape, top, i)
            e.data.texture = B.layer_texture(l[1], l[2])
            e.data.yaw, e.data.scale = d.yaw, d.scale
            e:set_model(e.data.model, e.data.texture)
            if d.yaw then e:set_yaw(d.yaw) end
            apply_scale(e)
        end
    end
end
--- banners.set_base(self, colour): repaint the cloth (the layers stay)
function B.set_base(self, colour)
    if not B.valid_colour(colour) then return false, "no such colour" end
    self.data = self.data or {}; self.data.base = colour
    B.refresh(self, true)
    return true
end
--- banners.add_layer(self, pattern, colour) -> true, or false + why  (up to B.MAX_LAYERS)
function B.add_layer(self, pattern, colour)
    if not B.valid_pattern(pattern) then return false, "no pattern called " .. tostring(pattern) end
    if not B.valid_colour(colour) then return false, "no colour called " .. tostring(colour) end
    local layers = B.layers(self)
    if #layers >= B.MAX_LAYERS then return false, "a banner holds " .. B.MAX_LAYERS .. " layers" end
    layers[#layers + 1] = { pattern, colour }
    self.data = self.data or {}; self.data.layers = pack(layers)
    B.refresh(self)
    return true
end
--- banners.remove_layer(self) -> the layer taken off the top, or nil
function B.remove_layer(self)
    local layers = B.layers(self)
    local top = table.remove(layers)
    if not top then return nil end
    self.data.layers = pack(layers)
    B.refresh(self)
    return top
end
--- banners.set_layers(self, { {pattern, colour}, ... }): replace the whole design
function B.set_layers(self, layers)
    local clean = {}
    for _, l in ipairs(layers or {}) do
        if B.valid_pattern(l[1]) and B.valid_colour(l[2]) and #clean < B.MAX_LAYERS then clean[#clean + 1] = l end
    end
    self.data = self.data or {}; self.data.layers = pack(clean)
    B.refresh(self)
end

--- banners.set_shape(self, shape) / banners.set_tabs(self, true|false): the outline of the cloth (straight, swallow, pointed, tattered) and
--- whether its top edge is cut into hanging tabs. The layers follow the new outline.
function B.set_shape(self, shape)
    if not B.valid_shape(shape) then return false, "no shape called " .. tostring(shape) end
    self.data = self.data or {}; self.data.shape = shape
    B.refresh(self)
    return true
end
function B.set_tabs(self, on)
    self.data = self.data or {}; self.data.tabs = on and true or nil
    B.refresh(self)
    return true
end

-- ---- design codes: a whole design as one line you can send to a friend or keep in a note ----------------------------------------------
--- banners.code(self) -> "red|swallow|tabs|cross:yellow,border:black";  banners.apply_code(self, code) -> true, or false + why
function B.code(self)
    local d = self.data or {}
    local shape, top = shape_of(self)
    return string.format("%s|%s|%s|%s", d.base or "white", shape, top, table.concat(d.layers or {}, ","))
end
--- banners.parse_code(code) -> { base =, shape =, tabs =, layers = { {pattern, colour}, ... } } or nil, why
function B.parse_code(code)
    local base, shape, top, rest = tostring(code or ""):match("^%s*([%w_]+)|([%w_]+)|([%w_]+)|?([%w_:,]*)%s*$")
    if not base then return nil, "a code looks like  red|swallow|tabs|cross:yellow,border:black" end
    if not B.valid_colour(base) then return nil, "no colour called " .. base end
    if not B.valid_shape(shape) then return nil, "no shape called " .. shape end
    if top ~= "tabs" and top ~= "flat" then return nil, "the third part is tabs or flat" end
    local layers = unpack_layers((function() local t = {}; for part in rest:gmatch("[^,]+") do t[#t + 1] = part end return t end)())
    for _, l in ipairs(layers) do if not B.valid_pattern(l[1]) then return nil, "no pattern called " .. l[1] end end
    while #layers > B.MAX_LAYERS do table.remove(layers) end
    return { base = base, shape = shape, tabs = top == "tabs", layers = layers }
end
function B.apply_code(self, code)
    local c, why = B.parse_code(code)
    if not c then return false, why end
    self.data = self.data or {}
    self.data.base, self.data.shape, self.data.tabs, self.data.layers = c.base, c.shape, c.tabs or nil, pack(c.layers)
    B.refresh(self)
    return true
end
--- banners.presets: ready-made designs { name = code }. Add your own: banners.presets.my_flag = "red|pointed|tabs|cross:white"
B.presets = {
    pirate   = "black|tattered|tabs|crossbones:white,skull:white",
    anchor   = "blue|swallow|tabs|wave:light_blue,anchor:white",
    royal    = "purple|swallow|tabs|border:yellow,fleur:yellow,crown:yellow",
    castle   = "green|pointed|tabs|border:yellow,tower:light_gray",
    sunburst = "yellow|swallow|tabs|border:white,sun:white",
    sabers   = "red|straight|tabs|border:yellow,swords:white",
    compass  = "red|pointed|tabs|border:yellow,compass:yellow",
    divided  = "blue|straight|tabs|half_right:red,swords:white",
    shark    = "gray|swallow|flat|stripe_bottom:blue,fish:white",
    crowned  = "black|straight|tabs|border:yellow,skull:yellow,crown:yellow",
}

local function along(yaw) local r = math.rad(yaw or 0); return -math.sin(r), math.cos(r) end

--- banners.split(self) -> the two new banners (or nil, why). A banner hanging on a wall (full size) is cut in two SMALLER banners with the same
--- design at half the size, side by side where it was, for castle decor. Taking either down gives back ONE banner once both are gone.
function B.split(self)
    if self.name ~= KINDS.wall then return nil, "only a banner hanging on a wall can be cut" end
    local d = self.data or {}
    if (d.scale or 1) < 0.99 then return nil, "it is already as small as it gets" end
    if not (entities and entities.spawn) then return nil, "no entities here" end
    local x, y, z = self:get_pos()
    local tx, tz = along(d.yaw)
    local group = math.floor(math.random() * 2 ^ 30)
    local made = {}
    for k = 1, 2 do
        local s = (k == 1) and 0.35 or -0.35
        local e = entities.spawn(KINDS.wall, x + tx * s, y + 1.3125, z + tz * s)       -- (half the height up, so the tops stay level)
        if e then
            e.data = e.data or {}
            for _, key in ipairs({ "base", "yaw", "shape", "tabs", "layers" }) do e.data[key] = d[key] end
            e.data.scale, e.data.group = 0.5, group
            made[#made + 1] = e
        end
    end
    if #made == 0 then return nil, "could not make the small banners" end
    clear_layers(self); self:remove()
    for _, e in ipairs(made) do B.refresh(e) end
    return made
end

local function held_wool(held)
    local c = held and tostring(held):match("^wool_(.+)$")
    return c and B.valid_colour(c) and c or nil
end
local function take_one(name)
    if engine.is_creative and engine.is_creative() then return true end
    if not (hotbar and hotbar.get_active_slot) then return false end
    local slot = hotbar.get_active_slot()
    local it, count = hotbar.get_slot(slot)
    if it ~= name then return false end
    if (count or 1) > 1 then hotbar.set_slot(slot, it, count - 1) else hotbar.set_slot(slot, "", 0) end
    return true
end
local function describe(self)
    local base, layers = B.design(self)
    local t = {}
    for _, l in ipairs(layers) do t[#t + 1] = B.title(l[2]) .. " " .. l[1]:gsub("_", " ") end
    return B.title(base) .. " banner" .. (#t > 0 and (": " .. table.concat(t, ", ")) or "")
end

local function others_of_group(self)
    local g = self.data and self.data.group
    if not g then return 0 end
    local x, y, z = self:get_pos()
    local n = 0
    for _, e in ipairs(entities.in_radius(x, y, z, 4, KINDS.wall)) do
        if e ~= self and e.data and e.data.group == g then n = n + 1 end
    end
    return n
end

local function define(kind, hitbox, model)
    entities.register(kind, {
        hitbox = hitbox, health = 100, gravity = false, collides = false, solid = false, knockback = false,
        model = model, texture = "banner_white_plain.png",
        on_spawn = function(self, saved) self.data = self.data or {}; if self.data.base then B.refresh(self, true) end end,
        on_step = function(self, dt) self:set_velocity(0, 0, 0) end,
        on_right_click = function(self, player, held)
            self.data = self.data or {}
            local d = self.data
            if held == "shears" then                                 -- cut a banner on a wall in two smaller ones
                local pieces, why = B.split(self)
                say(player, pieces and "Banner cut in two smaller ones" or ("Can't cut it: " .. tostring(why)))
                return
            end
            if held == "stick" then                                  -- stick: the next outline; sneak + stick: tabs on / off
                if sneaking(player) then
                    B.set_tabs(self, not d.tabs); say(player, d.tabs and "Top edge: tabs" or "Top edge: flat")
                else
                    local i = index_of(B.shapes, d.shape or B.shapes[1]) or 0
                    B.set_shape(self, B.shapes[i % #B.shapes + 1]); say(player, "Shape: " .. d.shape)
                end
                return
            end
            local wool = held_wool(held)
            if wool then
                if sneaking(player) then                             -- sneak + wool: repaint the cloth
                    if wool ~= d.base and take_one("wool_" .. wool) then B.set_base(self, wool); say(player, "Banner cloth: " .. B.title(wool)) end
                else                                                 -- wool: a new layer in the chosen pattern, in the colour of the wool
                    local pattern = d.sel or B.patterns[1]
                    if #B.layers(self) >= B.MAX_LAYERS then say(player, "A banner holds " .. B.MAX_LAYERS .. " layers (sneak + click with an empty hand takes the top one off)") return end
                    if take_one("wool_" .. wool) then
                        B.add_layer(self, pattern, wool)
                        say(player, string.format("%s %s (layer %d of %d)", B.title(wool), pattern:gsub("_", " "), #B.layers(self), B.MAX_LAYERS))
                    end
                end
                return
            end
            if sneaking(player) then                                 -- sneak + empty hand: take the top layer off
                local top = B.remove_layer(self)
                say(player, top and ("Took off: " .. B.title(top[2]) .. " " .. top[1]:gsub("_", " ")) or "No layers on it")
            else                                                     -- empty hand: choose the next pattern
                d.sel = B.next_pattern(d.sel)
                say(player, "Pattern: " .. d.sel:gsub("_", " ") .. "  (click with wool to put it on)")
            end
        end,
        on_punch = function(self, puncher)
            local x, y, z = self:get_pos()
            local last = others_of_group(self) == 0
            local base = B.design(self)
            clear_layers(self)
            self:remove()
            if last then
                if engine.drop_item then engine.drop_item(B.item(base), 1, x, y + 0.5, z) elseif entities.drop_item then entities.drop_item(B.item(base), 1, x, y + 0.5, z) end
            end
            return true
        end,
    })
end
if entities and entities.register then
    define(KINDS.standing, { 0.7, 2.7 }, "banner_standing_straight_flat.geo.json")
    define(KINDS.wall, { 1.4, 2.7 }, "banner_wall_straight_flat.geo.json")
    entities.register(KINDS.layer, {                           -- a layer: no hitbox worth the name, so clicks reach the cloth
        hitbox = { 0.05, 0.05 }, health = 100, gravity = false, collides = false, solid = false, knockback = false,
        model = "banner_layer_straight_flat_1.geo.json", texture = "banner_layer_stripe_bottom_white.png",
        on_spawn = function(self, saved)
            local d = self.data
            if d and d.model then self:set_model(d.model, d.texture) end
            if d and d.yaw then self:set_yaw(d.yaw) end
            apply_scale(self)
        end,
        on_step = function(self, dt) self:set_velocity(0, 0, 0) end,
    })
end

-- ---- placing ----------------------------------------------------------------------------------------------------------------------
local function snap90(deg) return (math.floor(deg / 90 + 0.5) * 90) % 360 end
--- banners.place(pointed, base [, who]) -> true if a banner was put up. pointed = { under = {x,y,z}, above = {x,y,z} } (what an item's use gets)
function B.place(pointed, base)
    if not (pointed and pointed.under and pointed.above and entities and entities.spawn) then return false end
    local u, a = pointed.under, pointed.above
    local nx, nz = a.x - u.x, a.z - u.z
    local made
    if a.y > u.y then                                                       -- the top of a block: a standing banner facing the player
        if engine.is_opaque and engine.is_opaque(a.x, a.y, a.z) then return false end
        local st = engine.get_player_state and engine.get_player_state()
        local look = st and math.rad(st.yaw or 0) or 0
        local yaw = snap90(math.deg(math.atan(-math.sin(look), -math.cos(look))))
        made = entities.spawn(KINDS.standing, a.x + 0.5, a.y, a.z + 0.5)
        if made then made.data = made.data or {}; made.data.yaw = yaw end
    elseif a.y == u.y and (nx == 0) ~= (nz == 0) then                       -- the side of a wall: hung on it
        made = entities.spawn(KINDS.wall, a.x + 0.5 - nx * 0.43, a.y - 1.0, a.z + 0.5 - nz * 0.43)
        if made then made.data = made.data or {}; made.data.yaw = math.deg(math.atan(nz, nx)) % 360 end
    else
        return false
    end
    if not made then return creatures and creatures.is_server or false end
    made.data.base = base
    B.refresh(made)
    return true
end
for _, c in ipairs(B.colours) do
    engine.register_item_use(B.item(c), function(pointed)
        if pointed and pointed.repeat_click then return false end
        if B.place(pointed, c) then take_one(B.item(c)) return true end
        return false
    end)
end

-- ---- recipes ------------------------------------------------------------------------------------------------------------------------
local done = false
events.on("update", function()
    if done then return end
    done = true
    if not (survival and survival.register_craft) then return end
    for _, c in ipairs(B.colours) do
        local w = "wool_" .. c
        if engine.get_block_id(w) ~= 0 and engine.get_block_id("stick") ~= 0 then
            survival.register_craft({ id = "banners:" .. c, output = B.item(c), count = 1,
                                      recipe = { { w, w, w }, { w, w, w }, { "", "stick", "" } } })
        end
    end
end, { name = "banners_recipes" })
if creative and creative.register_tab then
    local list = {}
    for _, c in ipairs(B.colours) do list[#list + 1] = B.item(c) end
    creative.register_tab({ name = "Banners", icon = "banner_red", items = list })
end
