-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Resonance Table (Craft & Ruin): crystal enchanting and runic attunement, no random rolls. See docs/guides/resonance_forge.md.
--   Central Attunement Hearth = the tool, four corner crystal sockets = shards, stored Resonance Motes pay for it, the floating Prism Focus Crystal
--   and the levitating Runic Tome are part of the table (the Focus Lens you craft it with). Iron holds 1 attunement, bronze 2, diamond 3.
--   Right-click the table with an item to set it down (tool/shard/motes find their own place); right-click with an empty hand to channel when
--   everything is in place (otherwise the screen opens); sneak + empty hand lifts the newest attunement off and returns the shard (costs a mote).
--   (The block ids are still resonance:forge / forge_lit in old worlds: they turn into resonance:table / table_lit by themselves.)
-- Attunements are enchantments (stored in the tool's data, shown in its tooltip). The rules are in resonance_core.lua (plain Lua, tested).
local C = dofile(g_CurrentModPath .. "/resonance_core.lua")
local containers = require("containers")
resonance = resonance or {}
resonance.core = C
local function say(text) if chat and chat.send then chat.send(text) end end

-- ---- items ------------------------------------------------------------------------------------------------------------------------
local function item(name, picture, desc) engine.register_block(name, 1, 1, 1, picture, nil, { description = desc, inventory_image = picture }) end
item(C.MOTE, "resonance_mote.png", "Resonance Mote")
for id, s in pairs(C.shards) do item(s.item, "resonance_shard_" .. id .. ".png", s.title) end
function resonance.register_shard(def)            -- a mod's own shard: { id, title, item?, picture? }, then register_attunement for it
    C.register_shard(def); item(def.item, def.picture or ("resonance_shard_" .. def.id .. ".png"), def.title)
end
resonance.register_attunement = C.register_attunement

-- ---- the attunements themselves (enchantments + effects) --------------------------------------------------------------------------
local function once(name, def) if enchantments and not enchantments.exists(name) then enchantments.register(name, def) end end
local function fire(ctx, secs)
    local e = entities and entities.get and entities.get(ctx.target)
    if e and e.set_fire then e:set_fire(secs) end
end
once("sun_edge", { title = "Sun-Edge", types = { "sword", "axe" }, damage = function() return 1 end, on_hit = function(ctx) fire(ctx, 4) end })
once("solar_flare", { title = "Solar Flare", types = { "sword", "axe" }, on_hit = function(ctx)      -- every third hit, no dice
    local hits = (tonumber(ctx.get_data("flare")) or 0) + 1
    if hits >= 3 then hits = 0; ctx.damage = ctx.damage + 4 end
    ctx.set_data("flare", hits)
end })
once("tide_stride", { title = "Tide-Stride" })
once("abyssal_anchor", { title = "Abyssal Anchor" })
once("rift_reach", { title = "Rift-Reach" })
once("canopy_swiftness", { title = "Canopy Swiftness", speed = function() return 1.5 end })

if effects and effects.register then
    effects.register("resonance:tide", { title = "Tide-Stride", color = { 0.3, 0.8, 0.8 }, modifiers = { speed = 0.35 }, stack = "refresh" })
    effects.register("resonance:anchor", { title = "Abyssal Anchor", color = { 0.2, 0.4, 0.7 }, modifiers = { knockback = -1 }, stack = "refresh" })
    effects.register("resonance:reach", { title = "Rift-Reach", color = { 0.5, 0.2, 0.8 }, modifiers = { reach = 0.5 }, stack = "refresh" })
end
-- While the tool is in your hand: water effects only under water. (Rift-Reach sets effects value "reach", which your combat code can read;
-- the engine itself has no melee reach setting.)
local held_effects = { { "tide_stride", "resonance:tide", true }, { "abyssal_anchor", "resonance:anchor", true }, { "rift_reach", "resonance:reach", false } }
local acc = 0
events.on("update", function(e)
    acc = acc + (e.dt or 0)
    if acc < 0.5 or not (hotbar and hotbar.get_active_slot and enchantments and effects and engine.get_player_state) then return end
    acc = 0
    local st = engine.get_player_state()
    if not st then return end
    local wet = st.feet_fluid ~= nil and st.feet_fluid ~= "" and st.feet_fluid ~= "air" and st.feet_fluid ~= false
    local slot = hotbar.get_active_slot()
    for _, h in ipairs(held_effects) do
        if enchantments.has(slot, h[1]) and (wet or not h[3]) then effects.apply(nil, h[2], { duration = 1.5, level = 1 }) end
    end
end)

-- ---- the forge --------------------------------------------------------------------------------------------------------------------
local function boxed(from, to, tex)
    local faces = {}
    for _, s in ipairs({ "north", "east", "south", "west", "up", "down" }) do faces[s] = { texture = tex } end
    return { from = from, to = to, faces = faces }
end
local SIDES = { "north", "east", "south", "west" }
local function faced(from, to, side, top, bottom)
    local faces = {}
    for _, f in ipairs(SIDES) do faces[f] = { texture = side } end
    faces.up, faces.down = { texture = top or side }, { texture = bottom or side }
    return { from = from, to = to, faces = faces }
end
-- Like the poster: a carved obsidian-and-limestone block with glowing runes on every side, gold-capped corner sockets that each hold a crystal,
-- violet runic cloth round a gold-framed Attunement Hearth, and over it a floating Runic Tome (an entity, below). The crystals stand on the four corners.
-- Lit (while channelling) the runes glow brighter.
local function table_model(lit)
    local side = lit and "#rune_lit" or "#rune"
    local els = {
        faced({ 0, 0, 0 }, { 16, 10, 16 }, side, "#top"),                                             -- the carved base
        faced({ 3, 10, 3 }, { 13, 10.6, 13 }, "#cloth", "#cloth"),                                    -- the violet cloth over the top
        faced({ 4, 10.6, 4 }, { 12, 11.4, 12 }, "#gold", "#gold"),                                    -- the gold frame ...
        faced({ 5, 11.4, 5 }, { 11, 11.6, 11 }, "#hearth", "#hearth"),                                -- ... round the Attunement Hearth
        faced({ 0, 0, 0 }, { 3, 10.5, 3 }, "#gold"), faced({ 13, 0, 0 }, { 16, 10.5, 3 }, "#gold"),   -- the four corner sockets: gold caps ...
        faced({ 0, 0, 13 }, { 3, 10.5, 16 }, "#gold"), faced({ 13, 0, 13 }, { 16, 10.5, 16 }, "#gold"),
        faced({ 0.2, 10.5, 0.2 }, { 2.8, 16, 2.8 }, "#sun"), faced({ 13.2, 10.5, 0.2 }, { 15.8, 16, 2.8 }, "#void"),   -- ... each with a tall crystal
        faced({ 0.2, 10.5, 13.2 }, { 2.8, 16, 15.8 }, "#pearl"), faced({ 13.2, 10.5, 13.2 }, { 15.8, 16, 15.8 }, "#cyan"),
    }
    -- (the Runic Tome is an entity: see the end of this file)
    return { textures = { rune = "resonance_table_side", rune_lit = "resonance_table_side_lit", top = "resonance_stone", cloth = "resonance_table_cloth",
                          gold = "resonance_table_gold", hearth = "resonance_hearth", cover = "resonance_table_cover", page = "resonance_table_page",
                          page_lit = "resonance_table_page_lit", crystal = "resonance_table_crystal", crystal_lit = "resonance_table_crystal_lit",
                          sun = "resonance_table_c_sun", void = "resonance_table_c_void", pearl = "resonance_table_c_pearl",
                          cyan = "resonance_table_c_cyan" }, elements = els }
end
engine.register_model("resonance_table", table_model(false))
engine.register_model("resonance_table_lit", table_model(true))

local lists = { tool = 1, shard = 4, motes = 1 }
local function ensure_lists(h) for name, n in pairs(lists) do if h:size(name) == 0 then h:resize(name, n) end end end
local function first_shard(h)
    for i = 1, lists.shard do local it = h:stack("shard", i); local id = it and C.shard_of_item(it); if id then return id, i end end
end
local function tool_types(tool)
    if tools and tools.types_of then local ok, t = pcall(tools.types_of, tool); if ok and type(t) == "table" then return t end end
end
local function carried(meta)
    local have = {}
    for name, level in pairs(enchantments and enchantments.read and enchantments.read(meta or "") or {}) do if C.attunements[name] then have[name] = level end end
    return have
end
-- what the forge could do right now: attunement, or nil and the reason code
local function check(h)
    local tool, _, meta = h:stack("tool", 1)
    local id = first_shard(h)
    local mote, count = h:stack("motes", 1)
    return C.ready(tool, id, carried(meta), true, mote == C.MOTE and count or 0, tool_types(tool)), nil, id    -- (the focus crystal is part of the table)
end
local function forge_check(h) local a, why = check(h); if not a then local _, w = C.plan(h:stack("tool", 1), first_shard(h), carried(select(3, h:stack("tool", 1))), tool_types(h:stack("tool", 1))); return nil, w or why end; return a end
resonance.check = function(x, y, z) local h = containers.at(x, y, z); ensure_lists(h); return forge_check(h) end

local function take_one(h, list, i)
    local it, n = h:stack(list, i)
    if it then if n > 1 then h:set_stack(list, i, it, n - 1) else h:set_stack(list, i) end end
end
local function finish(h)
    local a, why = forge_check(h)
    if not a then return false, why end
    local tool, cnt, meta = h:stack("tool", 1)
    local _, slot = first_shard(h)
    take_one(h, "shard", slot)
    local mote, mc = h:stack("motes", 1)
    if mc - C.MOTE_COST > 0 then h:set_stack("motes", 1, mote, mc - C.MOTE_COST) else h:set_stack("motes", 1) end
    h:set_stack("tool", 1, tool, cnt, enchantments.with(meta or "", a.id, 1))
    return true, a
end
local function lift(h)                                   -- sneak + empty hand: take the newest attunement off, shard comes back
    local tool, cnt, meta = h:stack("tool", 1)
    if not tool then return false, "no_tool" end
    local have = carried(meta)
    local pick
    for id in pairs(have) do if not pick or id > pick then pick = id end end
    if not pick then return false, "nothing to lift" end
    local mote, mc = h:stack("motes", 1)
    if mote ~= C.MOTE or mc < C.RECLAIM_COST then return false, "no_motes" end
    local shard = C.shards[C.attunements[pick].shard].item
    for i = 1, lists.shard do
        if not h:stack("shard", i) then
            h:set_stack("shard", i, shard, 1)
            if mc - C.RECLAIM_COST > 0 then h:set_stack("motes", 1, mote, mc - C.RECLAIM_COST) else h:set_stack("motes", 1) end
            h:set_stack("tool", 1, tool, cnt, enchantments.with(meta or "", pick, nil))
            return true, C.attunements[pick]
        end
    end
    return false, "free a socket first"
end

local last_step = {}
local function step(x, y, z, dt)
    local h = containers.at(x, y, z)
    ensure_lists(h)
    local progress = h:number("progress", 0)
    if h:number("channel", 0) > 0 then
        if forge_check(h) then
            progress = progress + dt
            if progress >= C.ATTUNE_TIME then
                local ok, a = finish(h)
                progress = 0; h:set("channel", 0)
                if ok then say("The tome flares: " .. a.title .. " attuned.") end
            end
        else progress = 0; h:set("channel", 0) end
    else progress = math.max(0, progress - dt * 2) end
    h:set("progress", progress)
    local want = h:number("channel", 0) > 0 and "resonance:table_lit" or "resonance:table"
    if engine.get_block_name(x, y, z) ~= want then containers.swap(x, y, z, want) end
end
resonance.progress = function(x, y, z) return containers.at(x, y, z):number("progress", 0) / C.ATTUNE_TIME end

local function held_stack()
    if not (hotbar and hotbar.get_active_slot and hotbar.get_slot) then return nil end
    local slot = hotbar.get_active_slot()
    local name, count = hotbar.get_slot(slot)
    if not name or name == "" or name == "air" then return nil end
    return name, count or 1, slot, hotbar.get_slot_meta and hotbar.get_slot_meta(slot) or ""
end
local function list_for(item_name)
    if C.is_shard(item_name) then return "shard" elseif item_name == C.MOTE then return "motes"
    elseif C.capacity(item_name) > 0 then return "tool" end
end
local function sneaking() local st = engine.get_player_state and engine.get_player_state(); return st and st.sneaking end
local function on_open(x, y, z)
    local h = containers.at(x, y, z)
    ensure_lists(h)
    local held, count, slot, meta = held_stack()
    if held then
        local list = list_for(held)
        if not list then return false end
        for i = 1, lists[list] do
            local cur = h:stack(list, i)
            local same = cur == held and list == "motes"
            if (not cur or same) and h:can_add(list, held, 1, meta) then
                h:add(list, held, 1, meta)
                if not (engine.is_creative and engine.is_creative()) then
                    if count <= 1 then hotbar.set_slot(slot, "", 0) else hotbar.set_slot(slot, held, count - 1) end
                end
                say(list == "tool" and "The tool rests on the Attunement Hearth." or list == "shard" and "The shard clicks into a corner socket." or "The motes glow.")
                return true
            end
        end
        return false
    end
    if sneaking() then
        local ok, a = lift(h)
        if ok then say(a.title .. " lifted off; the shard returns to its socket.") else say("Can't lift: " .. tostring(C.reasons[a] or a)) end
        return ok or h:stack("tool", 1) ~= nil
    end
    local a, why = forge_check(h)
    if a then
        h:set("channel", 1); h:set("progress", 0)
        say("The tome rises and the runes begin to glow: " .. a.title .. ".")
        return true
    end
    if h:stack("tool", 1) and why then say(C.reasons[why] or why) end
    return false                                           -- (open the screen)
end

local function screen()
    return {
        title = "Resonance Table", height = 90,
        slots = { { "tool", 1, 70, 36 }, { "shard", 1, 24, 14 }, { "shard", 2, 116, 14 }, { "shard", 3, 24, 58 }, { "shard", 4, 116, 58 }, { "motes", 1, 70, 62 } },
        draw = function(c)
            local s, u = c.s, c.ui or {}
            local g = (u.arrow or 0) > 0 and (0.7 + 0.3 * math.sin(ui.get_time() * 6)) or 0.35
            ui.draw_rect(c.x + 94 * s, c.y + 40 * s, 14 * s, 6 * s, 0.35, 0.35, 0.35, 1)
            local w = math.floor(14 * s * (u.arrow or 0))
            if w > 0 then ui.draw_rect(c.x + 94 * s, c.y + 40 * s, w, 6 * s, 1.0, 0.7, 0.3, 1) end
            ui.draw_rect(c.x + 70 * s, c.y + 4 * s, 12 * s, 6 * s, 0.6 * g, 0.9 * g, 1.0 * g, 1)      -- the focus crystal
        end,
    }
end
-- ---- the Runic Tome: a book that floats over the table, turns to face you and flips its pages ---------------------------------------
-- An entity with its own model (models/resonance_tome.geo.json, made by tools/make_tome.py), bone animations ("idle": it bobs, sways, its covers
-- breathe and two pages turn over; "flip_fast": the same quickly, while the table channels) and a lit texture. It belongs to one table: the table
-- keeps one tome above it (the block's 1 s tick spawns it), the tome removes itself when its table is gone. Click it and you click the table.
local TOME_Y = 0.95                         -- above the block's bottom edge
local TOME_YAW_OFFSET = 0                   -- degrees; if the book's spine points at you instead of sideways, set 90
resonance.tome_range = 12                   -- it turns to the nearest player within this many blocks
local function table_name(n) return n == "resonance:table" or n == "resonance:table_lit" end
local function ensure_tome(x, y, z)
    if not (entities and entities.spawn and entities.in_radius) then return end
    local list = entities.in_radius(x + 0.5, y + TOME_Y, z + 0.5, 0.7, "resonance:tome")
    for i = 2, #list do list[i]:remove() end                          -- (one is enough)
    if #list == 0 then entities.spawn("resonance:tome", x + 0.5, y + TOME_Y, z + 0.5, { x = x, y = y, z = z }) end
end
resonance.ensure_tome = ensure_tome
if entities and entities.register then
    entities.register("resonance:tome", {
        hitbox = { 0.5, 0.4 }, health = 100, gravity = false, collides = false, solid = false, despawn = false, knockback = false,
        model = "resonance_tome.geo.json", texture = "resonance_tome.png", animations = "resonance_tome.animation.json",
        on_spawn = function(self, data)
            data = type(data) == "table" and data or {}
            self.home = data.x and { data.x, data.y, data.z } or nil
            self.mode, self.check = nil, 0
            self:set_animation("idle")
        end,
        on_punch = function() return true end,                                   -- (a book does not take damage)
        on_right_click = function(self)
            if self.home and resonance.on_open then resonance.on_open(self.home[1], self.home[2], self.home[3]) end
        end,
        on_step = function(self, dt)
            local x, y, z = self:get_pos()
            -- belongs to a table: gone with it
            self.check = (self.check or 0) - dt
            if self.check <= 0 then
                self.check = 0.5
                local hx, hy, hz = self.home and self.home[1] or math.floor(x), self.home and self.home[2] or math.floor(y - TOME_Y), self.home and self.home[3] or math.floor(z)
                local name = engine.get_block_name(hx, hy, hz)
                if not table_name(name) then self:remove(); return end
                local mode = name == "resonance:table_lit" and "lit" or "calm"      -- the table is channelling: quick flips, glowing pages
                if mode ~= self.mode then
                    self.mode = mode
                    self:set_animation(mode == "lit" and "flip_fast" or "idle")
                    if self.set_model then self:set_model(nil, mode == "lit" and "resonance_tome_lit.png" or "resonance_tome.png") end
                end
            end
            -- turn smoothly to face the nearest player (the way Minecraft's enchanting book does)
            local name, px, py, pz = entities.nearest_player(x, y, z, resonance.tome_range)
            if name then
                local want = math.deg(math.atan(pz - z, px - x)) + TOME_YAW_OFFSET
                local diff = (want - self:get_yaw() + 180) % 360 - 180
                self:set_yaw(self:get_yaw() + diff * math.min(1, 5 * dt))
            end
        end,
    })
end

local function variant(name, light, creative, desc, model)
    containers.register(name, { description = desc or "Resonance Table", texture = "resonance_table_side.png", hardness = 3, tool = "pickaxe",
        drops = "resonance:table", in_creative = creative, on_open = on_open, groups = { container = 1, stone = 1 }, light = light, lists = lists,
        accepts = { tool = function(i) return C.capacity(i) > 0 end, shard = function(i) return C.is_shard(i) end, motes = function(i) return i == C.MOTE end },
        quick_list = function(i) return list_for(i) end,
        ui_state = function(x, y, z) return { arrow = resonance.progress(x, y, z) } end,
        screen = screen(), props = { model = model, transparent = true } })
end
variant("resonance:table", nil, true, "Resonance Table", "resonance_table")
variant("resonance:table_lit", 11, false, "Resonance Table", "resonance_table_lit")
variant("resonance:forge", nil, false, "Resonance Forge (old)", "resonance_table")          -- old worlds: these turn into tables (below)
variant("resonance:forge_lit", 11, false, "Resonance Forge (old)", "resonance_table_lit")
if engine.register_abm then
    engine.register_abm({ label = "resonance table channels", nodenames = { "resonance:table", "resonance:table_lit" }, interval = 1, chance = 1,
        action = function(x, y, z)
            if engine.is_authority and not engine.is_authority() then return end
            local k = x .. "," .. y .. "," .. z
            local now = containers.now()
            local dt = last_step[k] and math.min(5, now - last_step[k]) or 1
            last_step[k] = now
            ensure_tome(x, y, z)
            if dt > 0 then step(x, y, z, dt) end
        end })
    engine.register_abm({ label = "old resonance forge becomes a table", nodenames = { "resonance:forge", "resonance:forge_lit" }, interval = 2, chance = 1,
        action = function(x, y, z)
            if engine.is_authority and not engine.is_authority() then return end
            containers.swap(x, y, z, "resonance:table")
        end })
end
resonance.step, resonance.on_open = step, on_open   -- (for tests and probes)

-- ---- recipes ----------------------------------------------------------------------------------------------------------------------
if survival and survival.register_craft then
    survival.register_craft({ id = "resonance:table", output = "resonance:table",
        recipe = { { "gold_ingot", "prism:focus_lens", "gold_ingot" }, { "obsidian", "prism:limestone_brick", "obsidian" }, { "obsidian", "obsidian", "obsidian" } } })
    survival.register_craft({ id = "resonance:mote", output = C.MOTE, count = 4, recipe = { { "gold_ingot", "glass" } } })
    local function shard_recipe(id, a, b) survival.register_craft({ id = "resonance:shard_" .. id, output = C.shards[id].item,
        recipe = { { "prism:focus_lens", a }, { b, "" } } }) end
    shard_recipe("sun_fused", "gold_ingot", "magma_block")
    shard_recipe("cyan_lantern", "copper_ingot", "glass")
    shard_recipe("verdigris_pearl", "star_coral", "copper_ingot")
    shard_recipe("void_rift", "obsidian", "iron_ingot")
end
local n = 0; for _ in pairs(C.attunements) do n = n + 1 end
print("[Resonance] Ready: " .. n .. " attunements")
