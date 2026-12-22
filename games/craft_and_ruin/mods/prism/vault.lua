-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- The Sunken Prism Vault: an overworld dungeon (the way to the Prism Chasm).  Docs: docs/guides/prism.md, "The Sunken Prism Vault".
--   surface  a ring of broken limestone pillars round a dark stair-pit
--   stair    a 3-wide stair down (10 steps) into the Refraction Atrium
--   atrium   a Sun Lens under a sun-shaft fires a ray east. Flip the Bronze Mirrors (right-click) so it bounces north, then west, onto the Sun Seal;
--            the Seal glows and the Vault Gates on the east wall slide open. A Prism Splitter on the way throws rays across the hall.
--   tunnel   gate, a stair 12 steps down, a corridor
--   sanctum  the Guardian Sanctum: the Vault Watcher (a golem boss) wakes here. Beat it: its gate to the portal chamber opens and it drops the loot
--   portal   the Portal Chamber: a finished sun-well, four corner mirror pylons, the lens pedestal; ignite it with the Prism Focus Lens
-- It is built in a virtual voxel table (so a chunk stage can cut it into chunk pieces) from the 3x3-chunk block (48x48) it sits in.
-- Settings (PRISM.*): vault_chance 0.03 (per 48x48 block; 0 = none)
PRISM = PRISM or {}
local P = PRISM
P.vault_chance = P.vault_chance or 0.03
local V = {}; P.vault = V
V.SIZE = 48

-- pure builder: returns a table "x,y,z" -> block name, plus a list of marks. G = the ground level at the shaft, ox/oz the world corner.
function V.build(ox, oz, G, well, Gs)
    local B, marks = {}, {}
    local function S(x, y, z, b) B[x .. "," .. y .. "," .. z] = b end
    local function fill(x1, y1, z1, x2, y2, z2, b) for x = x1, x2 do for y = y1, y2 do for z = z1, z2 do S(ox + x, y, oz + z, b) end end end end
    local function wallmix(u, v, y) return ((u * 7 + v * 13 + y * 3) % 11 == 0) and "prism:moss_brick" or (((u + y) % 5 == 0) and "prism:bronze" or "prism:limestone") end
    local function room(u1, v1, u2, v2, y1, y2)        -- hollow room: solid shell (1 thick), air inside, floor y1-1
        for u = u1 - 1, u2 + 1 do for v = v1 - 1, v2 + 1 do for y = y1 - 1, y2 + 1 do
            local edge = u < u1 or u > u2 or v < v1 or v > v2 or y < y1 or y > y2
            S(ox + u, y, oz + v, edge and wallmix(u, v, y) or "air")
        end end end
    end
    local F1 = G - 10                                   -- atrium floor (top block)
    local F2 = F1 - 12                                  -- sanctum floor
    -- ---- the atrium: u 14..33, v 10..24, floor F1, height 9
    room(14, 10, 33, 24, F1 + 1, F1 + 9)
    fill(14, F1, 10, 33, F1, 24, "prism:limestone")
    for u = 14, 33 do for v = 10, 24 do if (u + v) % 2 == 0 and u % 4 ~= 0 then S(ox + u, F1, oz + v, "prism:travertine") end end end
    -- ---- stair (north entrance), 3 wide at u 23..25, running +v from the surface pit down to the atrium
    for k = 0, 9 do
        local v = 1 + k; local top = G - k
        for u = 22, 26 do for y = top - 1, G + 6 do local wall = (u == 22 or u == 26)
            if y <= top and not wall then S(ox + u, y, oz + v, wallmix(u, v, y)) elseif wall and y <= G then S(ox + u, y, oz + v, wallmix(u, v, y)) elseif not wall then S(ox + u, y, oz + v, "air") end end end
        for u = 23, 25 do for y = G - 11, top - 1 do S(ox + u, y, oz + v, "prism:limestone") end end
    end
    -- sun-shaft: a 5x5 aperture straight up to the sky over (u 16..20, v 16..20); the lens stands under it
    for u = 16, 20 do for v = 16, 20 do for y = F1 + 9, G + 8 do S(ox + u, y, oz + v, "air") end end end
    for u = 15, 21 do for v = 15, 21 do if u == 15 or u == 21 or v == 15 or v == 21 then for y = F1 + 9, G do S(ox + u, y, oz + v, "prism:limestone") end end end end
    S(ox + 18, F1 + 1, oz + 18, "prism:sun_lens_e")
    marks[#marks + 1] = { "lens", ox + 18, F1 + 1, oz + 18 }
    -- the ray's road, east along v=18: a splitter at u=24, mirror (backslash first: wrong way) at u=30, the second mirror at (30, 12), the seal at (16,12)
    S(ox + 24, F1 + 1, oz + 18, "prism:splitter")
    S(ox + 30, F1 + 1, oz + 18, "prism:mirror_b")
    S(ox + 30, F1 + 1, oz + 12, "prism:mirror_b")
    S(ox + 16, F1 + 1, oz + 12, "prism:seal_off")
    for _, p in ipairs({ { 30, 18 }, { 30, 12 }, { 24, 18 }, { 18, 18 }, { 16, 12 } }) do S(ox + p[1], F1, oz + p[2], "prism:bronze") end
    -- the east wall gate: u 34, v 17..19
    for v = 17, 19 do for y = F1 + 1, F1 + 3 do S(ox + 34, y, oz + v, "prism:vault_gate") end end
    -- ---- tunnel east of the gate: a stair down 12 steps (u 35..46), 3 wide v 17..19
    for k = 0, 11 do
        local u = 35 + k; local top = F1 - k
        for v = 16, 20 do for y = top - 1, top + 4 do local wall = (v == 16 or v == 20)
            if wall or y == top - 1 then S(ox + u, y, oz + v, wallmix(u, v, y)) elseif y <= top then S(ox + u, y, oz + v, "prism:limestone") else S(ox + u, y, oz + v, "air") end end end
    end
    -- bottom corridor: south along u 45..47 from v 17 to v 27 at floor F2
    room(45, 17, 47, 27, F2 + 1, F2 + 4); fill(45, F2, 17, 47, F2, 27, "prism:limestone")
    for u = 45, 47 do for y = F2 + 1, F2 + 4 do S(ox + u, y, oz + 16, "air") end end
    -- ---- the guardian sanctum: u 28..44, v 28..46, floor F2, height 10
    room(28, 28, 44, 46, F2 + 1, F2 + 10); fill(28, F2, 28, 44, F2, 46, "prism:limestone")
    for u = 28, 44 do for v = 28, 46 do if (u + v) % 4 == 0 then S(ox + u, F2, oz + v, "prism:bronze") end end end
    for u = 45, 47 do for y = F2 + 1, F2 + 4 do S(ox + u, y, oz + 28, "air"); S(ox + 44, y, oz + 28, "air") end end
    for _, c in ipairs({ { 31, 31 }, { 41, 31 }, { 31, 43 }, { 41, 43 } }) do for y = F2 + 1, F2 + 9 do S(ox + c[1], y, oz + c[2], "prism:limestone") end S(ox + c[1], F2 + 9, oz + c[2], "prism:solar_glass") end
    for u = 31, 41, 5 do for v = 31, 43, 6 do S(ox + u, F2 + 11, oz + v, "prism:solar_glass") end end     -- ceiling lamps (they glow)
    for v = 33, 43, 5 do S(ox + 28, F2 + 5, oz + v, "prism:solar_glass") end
    marks[#marks + 1] = { "watcher", ox + 36, F2 + 1, oz + 37 }
    S(ox + 36, F2 + 1, oz + 37, "prism:watcher_seed")
    -- the door to the portal chamber (west wall of the sanctum): opens when the Watcher falls
    for v = 36, 38 do for y = F2 + 1, F2 + 3 do S(ox + 27, y, oz + v, "prism:vault_gate") end end
    -- ---- the portal chamber: u 12..26, v 31..45 (15 square), a finished sun-well in the middle
    room(12, 31, 26, 45, F2 + 1, F2 + 8); fill(12, F2, 31, 26, F2, 45, "prism:limestone")
    for v = 36, 38 do for y = F2 + 1, F2 + 3 do S(ox + 27, y, oz + v, "prism:vault_gate") end end
    for u = 14, 24, 5 do for v = 33, 43, 5 do S(ox + u, F2 + 9, oz + v, "prism:solar_glass") end end
    for u = 14, 24, 5 do S(ox + u, F2 + 5, oz + 31, "prism:solar_glass") end
    -- the aligned sun-shaft: a 5x5 well of air from the chamber's ceiling up past the surface (Gs = the ground above it), so the sun reaches the pool
    for u = 17, 21 do for v = 36, 40 do for y = F2 + 9, (Gs or G) + 4 do S(ox + u, y, oz + v, "air") end end end
    if well then
        well(ox + 19, F2, oz + 38, function(x, y, z, b) S(x, y, z, b) end)
    end
    -- a way out: the gate, once open, is the only door; cairn marks and torches are left to the player
    return B, marks
end

-- ---- the world: place a vault into chunks -----------------------------------------------------------------------------------------
-- ---- the world: registered with the dungeon system (dungeons.lua), which finds the spot and writes it chunk by chunk ---------------
local D = P.dungeons
if D then
    local def = D.register({
        id = "prism:sunken_vault", size = { V.SIZE, V.SIZE }, anchor = { 24, 4 }, ground = { min = 41, max = 119, above_sea = 2 },
        chance = function() return P.vault_chance end, salt = 310, shaft_at = { 19, 38 },
        -- the same builder as V.build, plus the broken pillars round the pit (placed above the ground of each column)
        build = function(ox, oz, G, Gs, ctx)
            local B = V.build(ox, oz, G, ctx.well, Gs)
            local H = P.hash
            if H and ctx.column then
                for i = 1, 8 do
                    local a = i / 8 * math.pi * 2
                    local px, pz = ox + 24 + math.floor(math.cos(a) * 5 + 0.5), oz + 5 + math.floor(math.sin(a) * 4 + 0.5)
                    local h = 1 + math.floor(H(px, pz, 311) * 4)
                    local top = (ctx.column(px, pz) or { y = G }).y or G
                    for y = top + 1, top + h do B[px .. "," .. y .. "," .. pz] = (y == top + h and H(px, pz, 312) < 0.5) and "prism:moss_brick" or "prism:limestone" end
                end
            end
            return B
        end,
    })
    if def then
        V.at = function(bx, bz) return D.cell(def, bx, bz) end
        -- the nearest vault to x, z within `radius` blocks: returns { x, z, G } (the head of its stair, where the broken pillars stand) and the distance, or nil
        function V.find(x, z, radius) return D.find("prism:sunken_vault", x, z, radius) end
    end
end

-- ---- the Vault Watcher ----------------------------------------------------------------------------------------------------------
-- A limestone golem. Slow, hits hard (melee, with a stomp that throws you), enrages under half health (faster). When it falls the Sanctum's gate
-- to the portal chamber opens and it drops the vault's treasures.
if not engine then return end
engine.register_block("prism:watcher_seed", 1, 1, 1, "prism_ray.png", nil, { description = "Watcher Seed", transparent = true, walkable = false, selectable = false, hardness = -1,
    in_creative = false, behavior = "solid", model = "prism_gate_open_m" })
if entities and entities.register then
    local random = math.random
    local function open_doors(x, y, z)
        for gx = x - 14, x + 14 do for gy = y - 3, y + 6 do for gz = z - 14, z + 14 do
            if engine.get_block_name(gx, gy, gz) == "prism:vault_gate" and gx < x - 4 then engine.set_block(gx, gy, gz, "prism:gate_open") end
        end end end
    end
    P.open_watcher_doors = open_doors
    entities.register("prism:vault_watcher", {
        hitbox = { 1.4, 3.6 }, health = 120, despawn = false,
        model = "vault_watcher.geo.json", texture = "prism_watcher.png", animations = "vault_watcher.animation.json",
        on_spawn = function(self) self.cd = 2; self.hurt_t = 0; self:set_scale(1.9, true) end,
        on_punch = function(self) self.hurt_t = 0.25; self.awake = true end,
        on_death = function(self)
            local x, y, z = self:get_pos()
            open_doors(math.floor(x), math.floor(y), math.floor(z))
            local function give(item, n) if n > 0 then entities.drop_item(item, n, x, y + 0.6, z) end end
            give("prism:focus_lens", 1); give("prism:ancient_gear", random(2, 4)); give("prism:limestone_brick", random(8, 16))
            give("prism:mirror_a", 2); give("prism:runic_blueprint", 1); give("prism:sun_crystal", random(2, 5))
            return false
        end,
        on_step = function(self, dt)
            self.cd = self.cd - dt
            local x, y, z = self:get_pos()
            local name, px, py, pz, d = entities.nearest_player(x, y, z, 24)
            if not name then self:stop(); self:set_animation("idle"); return end
            local rage = self:get_health() < self:get_max_health() * 0.5
            if self.awake or d < 12 then
                self.awake = true
                if d > 2.6 then self:go_to(px, py, pz, rage and 3.4 or 2.2); self:set_animation("walk")
                else
                    self:stop(); self:look_at(px, pz)
                    if self.cd <= 0 then
                        entities.damage_player(name, rage and 9 or 6, "was crushed by the Vault Watcher")
                        if engine.add_player_velocity then pcall(engine.add_player_velocity, name, (px - x) * 2, 6, (pz - z) * 2) end
                        self.cd = rage and 1.1 or 1.8
                    end
                end
            else self:stop(); self:set_animation("idle") end
        end,
    })
end
-- the seed block turns into a Watcher the first time its chunk loads
if engine.register_lbm then
    engine.register_lbm({ name = "prism:watcher_wake", nodenames = { "prism:watcher_seed" }, run_at_every_load = true,
        action = function(x, y, z)
            engine.set_block(x, y, z, "air")
            if entities and entities.spawn then entities.spawn("prism:vault_watcher", x + 0.5, y, z + 0.5) end
        end })
end
