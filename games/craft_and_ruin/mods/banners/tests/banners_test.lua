-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Banner rules (colours, patterns, layers, splitting, capes) with the engine stubbed out.
-- Run from this folder:  lua banners_test.lua      (or python3 + lupa)
local noop = function() end
local registered = {}
engine = setmetatable({ register_item_use = noop, register_block = noop, is_creative = function() return true end,
                        load_model = function() return {} end }, { __index = function() return noop end })
events = setmetatable({}, { __index = function() return noop end })
-- a tiny entity world: spawn / in_radius / remove, enough for layers and splitting
local world, nextid = {}, 1
local function make(kind, x, y, z)
    local e = { name = kind, x = x, y = y, z = z, id = nextid, data = {}, models = {} }
    nextid = nextid + 1
    function e:get_pos() return self.x, self.y, self.z end
    function e:set_model(m, t) self.model, self.tex = m, t end
    function e:set_yaw(y) self.yaw = y end
    function e:remove() self.gone = true; for i, o in ipairs(world) do if o == self then table.remove(world, i) break end end end
    world[#world + 1] = e
    return e
end
entities = {
    register = function(name, def) registered[name] = def end,
    spawn = function(kind, x, y, z) return make(kind, x, y, z) end,
    in_radius = function(x, y, z, r, kind)
        local out = {}
        for _, e in ipairs(world) do
            if (not kind or e.name == kind) and (e.x - x) ^ 2 + (e.y - y) ^ 2 + (e.z - z) ^ 2 <= r * r then out[#out + 1] = e end
        end
        return out
    end,
}
banners = { mod_path = ".." }
dofile("../banners.lua")
local B = banners
local pass, fail = 0, 0
local function check(name, cond) if cond then pass = pass + 1 else fail = fail + 1 print("FAIL " .. name) end end

check("16 colours", #B.colours == 16)
check("6 layers", B.MAX_LAYERS == 6)
check("colour / pattern checks", B.valid_colour("red") and not B.valid_colour("teal") and B.valid_pattern("cross") and not B.valid_pattern("dragon"))
check("plain texture", B.texture("blue") == "banner_blue_plain.png" and B.texture("teal") == "banner_white_plain.png")
check("layer texture", B.layer_texture("cross", "yellow") == "banner_layer_cross_yellow.png")
check("next_pattern from nil is the first", B.next_pattern(nil) == B.patterns[1])
check("next_pattern wraps", B.next_pattern(B.patterns[#B.patterns]) == B.patterns[1])
check("item names", B.item("red") == "banner_red" and B.colour_of_item("banner_red") == "red" and B.colour_of_item("stick") == nil)

-- layers
local b = entities.spawn("banners:wall", 10, 70, 10); b.data = { base = "red", yaw = 90 }
B.refresh(b)
check("refresh sets the cloth picture", b.model == "banner_wall_straight_flat.geo.json" and b.tex == "banner_red_plain.png" and b.yaw == 90)
check("add a layer", B.add_layer(b, "cross", "yellow") == true and #B.layers(b) == 1)
local layerEnts = entities.in_radius(10, 70, 10, 0.2, "banners:layer")
check("one layer entity on the cloth", #layerEnts == 1 and layerEnts[1].tex == "banner_layer_cross_yellow.png" and layerEnts[1].model == "banner_layer_straight_flat_1.geo.json")
B.add_layer(b, "border", "black")
layerEnts = entities.in_radius(10, 70, 10, 0.2, "banners:layer")
check("layers stack with their own model number", #layerEnts == 2 and layerEnts[2].model == "banner_layer_straight_flat_2.geo.json")
check("bad pattern refused", B.add_layer(b, "dragon", "red") == false and #B.layers(b) == 2)
check("bad colour refused", B.add_layer(b, "cross", "teal") == false)
for i = 3, 6 do B.add_layer(b, "circle", "white") end
check("six layers at most", #B.layers(b) == 6 and B.add_layer(b, "cross", "red") == false)
local top = B.remove_layer(b)
check("remove_layer gives the top one back", top[1] == "circle" and #B.layers(b) == 5 and #entities.in_radius(10, 70, 10, 0.2, "banners:layer") == 5)
check("layers keep their order", B.layers(b)[1][1] == "cross" and B.layers(b)[2][1] == "border")
check("set_base keeps layers", B.set_base(b, "blue") and b.tex == "banner_blue_plain.png" and #B.layers(b) == 5)
B.set_layers(b, { { "cross", "red" }, { "nope", "red" }, { "circle", "white" } })
check("set_layers drops unknown ones", #B.layers(b) == 2 and #entities.in_radius(10, 70, 10, 0.2, "banners:layer") == 2)

-- shapes, tabs, codes
check("4 shapes, 2 tops", #B.shapes == 4 and #B.tops == 2)
check("emblems are patterns", B.valid_pattern("skull") and B.valid_pattern("anchor") and #B.patterns >= 30)
local sh = entities.spawn("banners:wall", 50, 70, 50); sh.data = { base = "red", yaw = 0 }; B.refresh(sh)
check("plain outline model", sh.model == "banner_wall_straight_flat.geo.json")
B.set_shape(sh, "swallow"); B.set_tabs(sh, true)
check("shape + tabs choose the model", sh.model == "banner_wall_swallow_tabs.geo.json")
B.add_layer(sh, "skull", "white")
local ly = entities.in_radius(50, 70, 50, 0.2, "banners:layer")
check("layers follow the outline", #ly == 1 and ly[1].model == "banner_layer_swallow_tabs_1.geo.json")
check("bad shape refused", B.set_shape(sh, "round") == false)
check("code round trip", B.code(sh) == "red|swallow|tabs|skull:white")
local other = entities.spawn("banners:wall", 60, 70, 60); other.data = { yaw = 0 }; B.refresh(other)
check("apply_code", B.apply_code(other, "blue|pointed|flat|cross:yellow,border:black") and other.model == "banner_wall_pointed_flat.geo.json" and #B.layers(other) == 2 and other.data.base == "blue")
check("bad codes are explained", select(2, B.apply_code(other, "nonsense")) ~= nil and B.apply_code(other, "teal|straight|flat|") == false and B.apply_code(other, "red|straight|flat|dragon:red") == false)
local allok = true
for name, code in pairs(B.presets) do if not B.parse_code(code) then allok = false; print("bad preset " .. name) end end
check("every preset parses", allok)

-- splitting in two smaller banners
local pieces = B.split(sh)
check("split in two", pieces and #pieces == 2 and sh.gone)
check("small copies keep the design", B.code(pieces[1]) == "red|swallow|tabs|skull:white" and pieces[1].data.scale == 0.5 and pieces[2].data.scale == 0.5)
check("side by side along the wall", math.abs(pieces[1].x - pieces[2].x) > 0.5 and math.abs(pieces[1].z - pieces[2].z) < 0.01 or math.abs(pieces[1].z - pieces[2].z) > 0.5)
check("their tops stay level", math.abs(pieces[1].y - 71.3125) < 1e-9)
check("the pair shares a group", pieces[1].data.group == pieces[2].data.group and pieces[1].data.group ~= nil)
check("each has its own layer", #entities.in_radius(pieces[1].x, pieces[1].y, pieces[1].z, 0.2, "banners:layer") == 1)
check("a small banner cannot be cut again", B.split(pieces[1]) == nil)
local s = entities.spawn("banners:standing", 30, 70, 30); s.data = { base = "red" }; B.refresh(s)
check("a standing banner cannot be cut", B.split(s) == nil)

-- the entity's click handler
local say = {}
engine.message_player = function(p, t) say[#say + 1] = t end
local d = registered["banners:wall"]
local w = entities.spawn("banners:wall", 40, 70, 40); w.data = { base = "white", yaw = 0 }; B.refresh(w)
d.on_right_click(w, "Me", "")
check("empty hand chooses the next pattern", w.data.sel == B.patterns[1] and #B.layers(w) == 0)
d.on_right_click(w, "Me", "wool_red")
check("wool puts the pattern on in its colour", #B.layers(w) == 1 and B.layers(w)[1][1] == B.patterns[1] and B.layers(w)[1][2] == "red")
d.on_right_click(w, "Me", "")
d.on_right_click(w, "Me", "wool_black")
check("another pattern, another layer", #B.layers(w) == 2 and B.layers(w)[2][1] == B.patterns[2])
d.on_right_click(w, "Me", "shears")
check("shears cut it", w.gone == true)

print(string.format("banners: %d passed, %d failed", pass, fail))
