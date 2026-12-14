-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Light rays for the Prism Chasm and the Sunken Prism Vault: a Sun Lens fires a visible ray along the ground; Bronze Mirrors bend it 90 degrees
-- (right-click to flip "/" <-> "\"); a Prism Splitter sends it on and out both sides; a Sun Seal that a ray reaches glows and opens the Vault Gates
-- nearby. The ray is made of real blocks (prism:ray_x / ray_z / ray_xz, glowing), so it is lit, saved and seen by everyone.
-- Modders: prism.beams.trace(x,y,z,dx,dz,mode) is pure logic over a get/set pair (see tests/beams_test.lua); prism.beams.recompute(x,y,z) redraws.
-- The pure part runs in the test with stubs; the block part needs the engine. Docs: docs/guides/prism.md ("Rays of light").
prism = prism or {}
local B = {}; prism.beams = B
B.max_cells = 40        -- one straight run
B.max_steps = 600       -- one emitter, all branches together
B.reach = 48            -- a click redraws the emitters this near
B.emitters = {}         -- "x,y,z" -> { x, y, z, dx, dz }, filled when a lens is built or its chunk loads
B.DIRS = { e = { 1, 0 }, s = { 0, 1 }, w = { -1, 0 }, n = { 0, -1 } }
B.ORDER = { "e", "s", "w", "n" }

local function key(x, y, z) return x .. "," .. y .. "," .. z end
-- what a ray passes through
local function open(n) return n == "air" or (PRISM and PRISM.is_light and PRISM.is_light(n)) or n == "prism:shaft" or n == "prism:beam" or (n and n:sub(1, 10) == "prism:ray_") end

-- Eight directions, 45 degrees apart: 0 east, 1 south-east, 2 south, 3 south-west, 4 west, 5 north-west, 6 north, 7 north-east (x east, z south).
local DIRIDX = { ["1,0"] = 0, ["1,1"] = 1, ["0,1"] = 2, ["-1,1"] = 3, ["-1,0"] = 4, ["-1,-1"] = 5, ["0,-1"] = 6, ["1,-1"] = 7 }
local IDXDIR = { [0] = { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 } }
-- A mirror is a pane at step k = 0..7 (k * 22.5 degrees): it turns a ray from direction i to direction (k - i) mod 8.
-- prism:mirror_a is "/" (k = 6, east becomes north), prism:mirror_b is "\" (k = 2, east becomes south); the others are prism:mirror_<k>.
local function mirror_k(n)
    if n == "prism:mirror_a" then return 6 elseif n == "prism:mirror_b" then return 2 end
    local d = n and n:match("^prism:mirror_(%d)$"); return d and tonumber(d)
end
local function mirror_name(k) k = k % 8; if k == 6 then return "prism:mirror_a" elseif k == 2 then return "prism:mirror_b" end return "prism:mirror_" .. k end
B.mirror_k, B.mirror_name = mirror_k, mirror_name
-- A cell can hold up to four rays: bit 1 east-west, 2 north-south, 4 "\" (towards +x +z), 8 "/" (towards +x -z). 1, 2, 3 keep their old names.
local function ray_bit(dx, dz) if dz == 0 then return 1 elseif dx == 0 then return 2 elseif dx == dz then return 4 else return 8 end end
local function ray_mask(n)
    if n == "prism:ray_x" then return 1 elseif n == "prism:ray_z" then return 2 elseif n == "prism:ray_xz" then return 3 end
    local m = n and n:match("^prism:ray_m(%d+)$"); return m and tonumber(m) or 0
end
local function ray_name(m) if m == 0 then return "air" elseif m == 1 then return "prism:ray_x" elseif m == 2 then return "prism:ray_z" elseif m == 3 then return "prism:ray_xz" end return "prism:ray_m" .. m end
B.ray_name = ray_name
-- add (place) or take away (erase) one ray bit in a cell
local function put_bit(io, x, y, z, n, bit, mode)
    local m = (n == "air" or (n and n:sub(1, 10) == "prism:shaf") or (n and n:sub(1, 10) == "prism:beam")) and 0 or ray_mask(n)
    local nm = (mode == "place") and (m | bit) or (m & ~bit)
    if nm ~= m then io.set(x, y, z, ray_name(nm)) end
end

-- trace one emitter. io = { get = function(x,y,z) -> name, set = function(x,y,z,name) }. mode "place" or "erase".
-- Returns the table of seals reached, and the table of Focus Lens Pedestals reached.
function B.trace(io, x0, y0, z0, dx0, dz0, mode)
    local hits, peds, seen, steps, stack = {}, {}, {}, 0, { { x0, z0, dx0, dz0 } }
    while #stack > 0 do
        local r = table.remove(stack); local x, z, dx, dz = r[1], r[2], r[3], r[4]
        for _ = 1, B.max_cells do
            x, z = x + dx, z + dz; steps = steps + 1
            if steps > B.max_steps then return hits, peds end
            local k = x .. "," .. z .. "," .. dx .. "," .. dz
            if seen[k] then break end; seen[k] = true
            local n = io.get(x, y0, z)
            local mk = mirror_k(n)
            if mk then
                local d = IDXDIR[(mk - DIRIDX[dx .. "," .. dz]) % 8]; dx, dz = d[1], d[2]
            elseif n == "prism:splitter" then
                stack[#stack + 1] = { x, z, dz, -dx }; stack[#stack + 1] = { x, z, -dz, dx }   -- both sides, and straight on
            elseif n == "prism:seal_off" or n == "prism:seal_on" then hits[key(x, y0, z)] = { x, y0, z }; break
            elseif n == "prism:lens_socket" then peds[key(x, y0, z)] = { x, y0, z }; break
            elseif open(n) then put_bit(io, x, y0, z, n, ray_bit(dx, dz), mode)
            else break end
        end
    end
    return hits, peds
end

-- A lit Focus Lens Pedestal joins every other pedestal within B.link_radius: a ray along the row, and along the column when they are not in line (an L).
B.link_radius = 12
function B.link(io, a, b, mode)
    local cells, x, z = {}, a[1], a[3]
    local sx = b[1] > x and 1 or -1
    while x ~= b[1] do x = x + sx; cells[#cells + 1] = { x, z, 1 } end
    if z ~= b[3] then
        if #cells > 0 then cells[#cells][3] = 3 end                      -- the corner carries both
        local sz = b[3] > z and 1 or -1
        while z ~= b[3] do z = z + sz; cells[#cells + 1] = { x, z, 2 } end
    end
    cells[#cells] = nil                                                   -- the last cell is the pedestal itself
    for _, c in ipairs(cells) do
        local n = io.get(c[1], a[2], c[2])
        if open(n) then
            if c[3] & 1 ~= 0 then put_bit(io, c[1], a[2], c[2], n, 1, mode); n = io.get(c[1], a[2], c[2]) end
            if c[3] & 2 ~= 0 then put_bit(io, c[1], a[2], c[2], n, 2, mode) end
        elseif mode == "place" then break end
    end
end

-- ---- the world side ------------------------------------------------------------------------------------------------------------
if not (engine and engine.register_block and engine.get_block_name) then return end
local function box(f, t, faces) return { from = f, to = t, faces = faces } end
local function all(tex) local f = {}; for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do f[s] = { texture = tex } end return f end
local function model(id, tex, el) engine.register_model(id, { textures = tex, elements = el }) end

-- Rays are SOFT light (v2): a bright core in a glow that fades to nothing at the edges (the picture does it: prism_ray.png has the glow across its rows,
-- prism_ray_t.png the same across its columns), in a box 10 pixels thick, so a ray reads as light in the air and not as a glass tube. Still open-ended:
-- no end caps, so where one block joins the next there is no see-through wall in the middle of the ray.
-- Texture #0 = glow across the rows (the faces where u runs along the ray), #1 = glow across the columns (the up/down faces of a ray along z).
local TH0, TH1 = 3, 13                                   -- the ray's thickness: pixels 3..13 of the cell (centre 8)
local function armx(x0, x1)
    local uv = { x0, 0, x1, 16 }
    local f = {}; for _, s in ipairs({ "north", "south", "up", "down" }) do f[s] = { texture = "#0", uv = uv } end
    return box({ x0, TH0, TH0 }, { x1, TH1, TH1 }, f)
end
local function armz(z0, z1)
    local f = {}
    for _, s in ipairs({ "east", "west" }) do f[s] = { texture = "#0", uv = { z0, 0, z1, 16 } } end
    for _, s in ipairs({ "up", "down" }) do f[s] = { texture = "#1", uv = { 0, z0, 16, z1 } } end
    return box({ TH0, TH0, z0 }, { TH1, TH1, z1 }, f)
end
-- the middle of a crossing: open on all four sides (no walls inside), a soft pad above and below
local function hub()
    local f = {}; for _, s in ipairs({ "up", "down" }) do f[s] = { texture = "#0", uv = { TH0, 0, TH1, 16 } } end
    return box({ TH0, TH0, TH0 }, { TH1, TH1, TH1 }, f)
end
local RAYTEX = { ["0"] = "prism_ray", ["1"] = "prism_ray_t" }
local function ray_model(id, el) engine.register_model(id, { textures = RAYTEX, elements = el }) end
ray_model("prism_ray_x_m", { armx(0, 16) })
ray_model("prism_ray_z_m", { armz(0, 16) })
ray_model("prism_ray_xz_m", { armx(0, TH0), armx(TH1, 16), armz(0, TH0), armz(TH1, 16), hub() })
-- Diagonal rays (45 degrees): a tube rotated about the cell's middle. Built along z, turned by (90 - line angle): "\\" 45 degrees -> +45, "/" 135 -> -45.
local function diag(rot)
    local f = {}
    for _, s in ipairs({ "east", "west" }) do f[s] = { texture = "#0", uv = { 0, 0, 16, 16 } } end
    for _, s in ipairs({ "up", "down" }) do f[s] = { texture = "#1", uv = { 0, 0, 16, 16 } } end
    local e = box({ TH0, TH0, -3.3 }, { TH1, TH1, 19.3 }, f)
    e.rotation = { origin = { 8, 8, 8 }, axis = "y", angle = rot }; return e
end
local function ray_block(name, mdl, creative_model)
    engine.register_block(name, 1, 1, 1, "prism_ray.png", nil, { description = "Light Ray", model = mdl, transparent = true, blend = true, selectable = false,
        walkable = false, hardness = -1, light = 13, light_color = { 1.0, 0.92, 0.55 }, in_creative = false, behavior = "solid" })
end
for _, a in ipairs({ "x", "z", "xz" }) do ray_block("prism:ray_" .. a, "prism_ray_" .. a .. "_m") end
for m = 4, 15 do          -- every mix of east-west (1), north-south (2), "\\" (4), "/" (8)
    local el = {}
    if m & 1 ~= 0 and m & 2 ~= 0 then
        el = { armx(0, TH0), armx(TH1, 16), armz(0, TH0), armz(TH1, 16), hub() }
    elseif m & 1 ~= 0 then el[#el + 1] = armx(0, 16)
    elseif m & 2 ~= 0 then el[#el + 1] = armz(0, 16) end
    if m & 4 ~= 0 then el[#el + 1] = diag(45) end
    if m & 8 ~= 0 then el[#el + 1] = diag(-45) end
    ray_model("prism_ray_m" .. m .. "_m", el)
    ray_block("prism:ray_m" .. m, "prism_ray_m" .. m .. "_m")
end

-- the mirrors: a bronze foot and a pane of silver glass, turned in steps of 22.5 degrees (k = 0..7). k = 6 is "/" (mirror_a) and k = 2 is "\\" (mirror_b).
-- Right-click turns a mirror one step; eight clicks make a full half-turn. The pane is built along z and turned by (90 - k * 22.5) degrees (the engine turns models the other way round).
local function mirror_model(id, k)
    local pane = box({ 7, 2, 1 }, { 9, 15, 15 }, all("#0"))
    local rot = 90 - k * 22.5
    if rot ~= 0 then pane.rotation = { origin = { 8, 8, 8 }, axis = "y", angle = rot } end
    model(id, { ["0"] = "prism_mirror", ["1"] = "prism_bronze" }, { box({ 3, 0, 3 }, { 13, 2, 13 }, all("#1")), pane })
end
for k = 0, 7 do
    mirror_model("prism_mirror_" .. k .. "_m", k)
    engine.register_block(B.mirror_name(k), 1, 1, 1, "prism_mirror.png", nil, { description = "Refracting Mirror Block", model = "prism_mirror_" .. k .. "_m", transparent = true,
        hardness = 2.0, tool = "pickaxe", behavior = "solid", walkable = true, light = 4, light_color = { 0.8, 0.9, 1.0 }, drops = "prism:mirror_a", in_creative = (k == 6),
        groups = { metal = 1, prism = 1 }, on_rightclick = function(pos) return B.click(pos) end })
end
model("prism_splitter_m", { ["0"] = "prism_splitter", ["1"] = "prism_bronze" }, { box({ 3, 0, 3 }, { 13, 2, 13 }, all("#1")), box({ 4, 2, 4 }, { 12, 14, 12 }, all("#0")) })
engine.register_block("prism:splitter", 1, 1, 1, "prism_splitter.png", nil, { description = "Prism Splitter", model = "prism_splitter_m", transparent = true, hardness = 2.0, tool = "pickaxe",
    behavior = "solid", walkable = true, light = 8, light_color = { 0.95, 0.9, 1.0 }, groups = { prism = 1 } })
-- the Sun Lens: faces one way, right-click turns it
model("prism_sunlens_m", { ["0"] = "prism_sun_lens", ["1"] = "prism_limestone" }, { box({ 2, 0, 2 }, { 14, 4, 14 }, all("#1")), box({ 4, 4, 4 }, { 12, 12, 12 }, all("#0")) })
for d in pairs(B.DIRS) do
    engine.register_block("prism:sun_lens_" .. d, 1, 1, 1, "prism_sun_lens.png", nil, { description = "Sun Lens", model = "prism_sunlens_m", transparent = true, hardness = 2.5,
        tool = "pickaxe", behavior = "solid", walkable = true, light = 11, light_color = { 1.0, 0.9, 0.5 }, drops = "prism:sun_lens_e", in_creative = (d == "e"), groups = { prism = 1 }, on_rightclick = function(pos) return B.click(pos) end })
end
for _, s in ipairs({ "off", "on" }) do
    engine.register_block("prism:seal_" .. s, 1, 1, 1, "prism_seal_" .. s .. ".png", nil, { description = "Sun Seal", hardness = 3.0, tool = "pickaxe", behavior = "solid", walkable = true,
        light = s == "on" and 12 or 0, light_color = { 1.0, 0.9, 0.5 }, drops = "prism:seal_off", in_creative = (s == "off"), groups = { prism = 1 } })
end
engine.register_block("prism:vault_gate", 1, 1, 1, "prism_vault_gate.png", nil, { description = "Vault Gate", hardness = 6.0, tool = "pickaxe", harvest_level = 2, behavior = "solid", walkable = true, groups = { prism = 1 } })
model("prism_gate_open_m", { ["0"] = "prism_vault_gate" }, { box({ 0, 0, 0 }, { 16, 1, 1 }, all("#0")) })   -- a hairline of the slab; the doorway reads as open
engine.register_block("prism:gate_open", 1, 1, 1, "prism_vault_gate.png", nil, { description = "Vault Gate (open)", transparent = true, blend = true, walkable = false, selectable = false, hardness = -1,
    in_creative = false, behavior = "solid", model = "prism_gate_open_m" })
engine.register_block("prism:limestone_brick", 1, 1, 1, "prism_limestone_brick.png", nil, { description = "Carved Limestone Brick", inventory_image = "prism_limestone_brick.png" })
engine.register_block("prism:ancient_gear", 1, 1, 1, "prism_ancient_gear.png", nil, { description = "Ancient Bronze Gear", inventory_image = "prism_ancient_gear.png" })
engine.register_block("prism:runic_blueprint", 1, 1, 1, "prism_runic_blueprint.png", nil, { description = "Ancient Runic Blueprint", inventory_image = "prism_runic_blueprint.png" })

local get = engine.get_block_name
local io = { get = function(x, y, z) return get(x, y, z) end, set = function(x, y, z, n) engine.set_block(x, y, z, n, { update = false }) end }

local function lit_from_sky(x, y, z)       -- a lens only fires with open sky or a sun shaft above it
    for yy = y + 1, math.min(y + 120, 255) do
        local n = get(x, yy, z)
        if not ((n == "air" or n == "prism:shaft" or n == "prism:beam" or (PRISM and PRISM.is_light and PRISM.is_light(n))) or n == "prism:gilded_glass" or n == "prism:solar_glass") then return false end
    end
    return true
end
local function dir_of(name) return name and name:match("^prism:sun_lens_(%a)$") end
local function set_seal(x, y, z, on)
    local want = on and "prism:seal_on" or "prism:seal_off"
    if get(x, y, z) ~= want then engine.set_block(x, y, z, want, { update = false }) end
    for gx = x - 20, x + 20 do for gy = y - 6, y + 6 do for gz = z - 20, z + 20 do
        local n = get(gx, gy, gz)
        if on and n == "prism:vault_gate" then engine.set_block(gx, gy, gz, "prism:gate_open")
        elseif (not on) and n == "prism:gate_open" then engine.set_block(gx, gy, gz, "prism:vault_gate") end
    end end end
end
local function near(e, x, y, z) return math.abs(e.x - x) <= B.reach and math.abs(e.y - y) <= B.reach and math.abs(e.z - z) <= B.reach end

-- Focus Lens Pedestals on the row/column of (x, y, z), within r
local function sockets_near(x, y, z, r)
    local list = {}
    for gx = x - r, x + r do for gz = z - r, z + r do if get(gx, y, gz) == "prism:lens_socket" then list[#list + 1] = { gx, y, gz } end end end
    return list
end
-- draw (or wipe) the links between every pedestal near `seed`
local function link_group(seed, mode, done)
    local list = sockets_near(seed[1], seed[2], seed[3], B.link_radius)
    while #list > 10 do list[#list] = nil end
    for i = 1, #list do for j = i + 1, #list do
        local a, b = list[i], list[j]
        local kk = key(a[1], a[2], a[3]) .. ">" .. key(b[1], b[2], b[3])
        if not done[kk] then done[kk] = true; B.link(io, a, b, mode) end
    end end
end

-- redraw every lens near (x,y,z): wipe the old rays, then draw the new ones; seals that lost their ray close again.
-- A pedestal a ray reaches lights up and joins every other pedestal around it with rays.
function B.recompute(x, y, z)
    local list = {}
    for k, e in pairs(B.emitters) do
        local d = dir_of(get(e.x, e.y, e.z))
        if not d then B.emitters[k] = nil elseif near(e, x, y, z) then e.dx, e.dz = B.DIRS[d][1], B.DIRS[d][2]; list[#list + 1] = e end
    end
    local seals, peds, done = {}, {}, {}
    for _, e in ipairs(list) do for k, s in pairs((B.trace(io, e.x, e.y, e.z, e.dx, e.dz, "erase"))) do seals[k] = { s, false } end end
    for _, e in ipairs(list) do for _, s in ipairs(sockets_near(e.x, e.y, e.z, 24)) do link_group(s, "erase", done) end end
    for _, e in ipairs(list) do
        if lit_from_sky(e.x, e.y, e.z) then
            local hs, ps = B.trace(io, e.x, e.y, e.z, e.dx, e.dz, "place")
            for k, s in pairs(hs) do seals[k] = { s, true } end
            for k, p in pairs(ps) do peds[k] = p end
        end
    end
    done = {}
    for _, p in pairs(peds) do link_group(p, "place", done) end
    for _, v in pairs(seals) do set_seal(v[1][1], v[1][2], v[1][3], v[2]) end
end
function B.register_emitter(x, y, z) B.emitters[key(x, y, z)] = { x = x, y = y, z = z } end

local function click(pos)
    local n = get(pos.x, pos.y, pos.z)
    local mk = B.mirror_k(n)
    if mk then B.recompute_after(pos, function() engine.set_block(pos.x, pos.y, pos.z, B.mirror_name(mk + 1), { update = false }) end); return true end
    local d = dir_of(n)
    if d then
        local i = 1; for j, v in ipairs(B.ORDER) do if v == d then i = j end end
        B.register_emitter(pos.x, pos.y, pos.z)
        B.recompute_after(pos, function() engine.set_block(pos.x, pos.y, pos.z, "prism:sun_lens_" .. B.ORDER[i % 4 + 1], { update = false }) end); return true
    end
end
function B.recompute_after(pos, change)
    -- erase with the old shape, change, draw with the new shape: so no stale ray is left behind
    local before = {}
    for k, e in pairs(B.emitters) do if near(e, pos.x, pos.y, pos.z) then before[#before + 1] = e end end
    for _, e in ipairs(before) do local d = dir_of(get(e.x, e.y, e.z)); if d then B.trace(io, e.x, e.y, e.z, B.DIRS[d][1], B.DIRS[d][2], "erase") end end
    change(); B.recompute(pos.x, pos.y, pos.z)
end
B.click = click

-- Breaking a Focus Lens Pedestal wipes its links, and the rays are drawn again without it
local prev_broken_ped = on_block_broken
function on_block_broken(x, y, z, block, ...)
    if block == "prism:lens_socket" then
        pcall(function()
            for _, t in ipairs(sockets_near(x, y, z, B.link_radius)) do B.link(io, { x, y, z }, t, "erase") end
            B.recompute(x, y, z)
        end)
    end
    if prev_broken_ped then return prev_broken_ped(x, y, z, block, ...) end
end

if engine.register_lbm then
    local names = { "prism:sun_lens_e", "prism:sun_lens_s", "prism:sun_lens_w", "prism:sun_lens_n" }
    engine.register_lbm({ name = "prism:lens_wake", nodenames = names, run_at_every_load = true,
        action = function(x, y, z) B.register_emitter(x, y, z) end })
end
