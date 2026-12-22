-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/core.lua - the rules of Copperflow, with NO engine calls.
--
-- Copperflow is Craft & Ruin's own power system. It behaves like Minecraft's redstone where that is useful (power 0-15, wire
-- that fades one step per block, torches, relays, actuators, solid blocks that carry power) and adds its own parts:
-- wireless transmitters/receivers/lamps on 16 channels, a proximity sensor, a door sensor, a pressure plate and an inverter.
--
-- Everything the rules need from the world goes through an adapter `W` handed to copperflow_core.new(W, opts):
--   W.name(x,y,z)            block name ("air" for nothing)           W.meta(x,y,z)    metadata 0..255
--   W.set(x,y,z,name,meta)   change a block (the world tells the neighbours: that is what makes signals travel)
--   W.opaque(x,y,z)          a solid block that carries power (stone, planks), not glass or air
--   W.replaceable(x,y,z)     air, water, plants: a actuator may push into it
--   W.schedule(x,y,z,ticks)  call core.on_tick(x,y,z) in `ticks` game ticks (20 per second); one pending call per block
--   W.now()                  the game tick number (for the torch burn-out rule)
--   W.has_data(x,y,z)        the block holds items or text (a chest): a actuator will not move it
--   W.player_near(x,y,z,r)   is a player within r blocks of the middle of this block?          (sensors)
--   W.occupied(x,y,z)        is a player or creature standing on this block?                    (pressure plates)
--   W.player_in_line(ax,ay,az,bx,by,bz)  is a player crossing the line between two tripline hooks?   (optional: no function = never)
--   W.rotatable(x,y,z)       can the rotary actuator turn this block (it has a facing)?        (optional)
-- That split is the point: init.lua binds it to the engine, tests/copperflow_test.lua binds it to a fake world, and the same
-- rules run in both. One "tick" below is a game tick (20 per second). A redstone tick is 2 game ticks; Copperflow keeps that.
--
-- THE MODEL
--   Power is 0..15. A block is a *source*, a *carrier* or a *consumer*:
--     sources   switch, button, plate, sensors, charged block, torch, relay/inverter (front), resonance (back), receiver
--     carrier   dust (wire): its level, minus 1 per block; and any solid block, which holds the strongest power DIRECTLY
--               given to it (a source touching it, or a dust pointing into it)
--     consumers lamp, relay/inverter input, torch input, actuator, transmitter: read the power of the blocks around them
--   "Direct" (strong) power can pass through a solid block; power from a dust does not pass on to another dust through one.
--
-- LINEUP (Stage 1): dust (basic wire), conduit (advanced wire: loses 1 per TWO blocks, so it carries 30), relay (refresher/delay),
-- analyzer (compares or subtracts the signals at its sides), router (one input, three outputs), resonance sensor (a block changed),
-- echo sensor (hears blocks being broken/placed), pressure plate, signal plate (a latch you step on), tripline hooks (a wire across
-- a gap that trips when someone crosses it), actuators (push 12), gripping actuators (sticky), heavy actuators (push 36), rotary
-- actuators (turn the block in front), copper lamp, beacon and warning lamps (flash), crystal lantern (wireless lamp), transmitter/receiver
-- and the hand controller (a remote that switches a whole channel).
--
-- WIRELESS: a transmitter is ON while it is powered. A receiver or wireless lamp on the same channel (1-16) is ON while any
-- transmitter of that channel within `range` blocks is on (0 = no limit). No wire between them. The transmitter's chunk must be loaded.
--
-- DIRECTIONS: 1 west(-x)  2 east(+x)  3 down  4 up  5 north(-z)  6 south(+z).  FACING META: 0 north, 1 east, 2 south, 3 west.

local C = {}

local DIR = { { -1, 0, 0 }, { 1, 0, 0 }, { 0, -1, 0 }, { 0, 1, 0 }, { 0, 0, -1 }, { 0, 0, 1 } }
local OPP = { 2, 1, 4, 3, 6, 5 }
local FACING_TO_DIR = { [0] = 5, [1] = 2, [2] = 6, [3] = 1, [4] = 4, [5] = 3 }   -- meta -> direction index
C.DIR, C.OPP, C.FACING_TO_DIR = DIR, OPP, FACING_TO_DIR
C.CHANNELS = 16

local MAX_PUSH = 12            -- a actuator moves at most this many blocks (like Java). C.new(W, { push_limit = 50 }) changes it
local BURNOUT_COUNT, BURNOUT_WINDOW = 8, 60   -- a torch toggled 8 times in 60 game ticks burns out
local BUTTON_TICKS = 20        -- a button stays pressed 1 second
local SENSOR_POLL, PLATE_POLL = 5, 4   -- how often (game ticks) sensors and plates look again

-- What a block name means:  kind, number, on
--   dust_7 -> "dust", 7        relay_3_on -> "relay", 3, true       transmitter_5_off -> "transmitter", 5, false
--   switch_on -> "switch", 0, true   charged -> "charged", 0, true              gripper_ext -> "gripper", 0, true
local TWO_STATE = { echo = true, signalplate = true, tripline = true, rotary = true, switch = true, button = true, plate = true, sensor = true, doorsense = true, torch = true, inverter = true, booster = true,
                    lamp = true, resonance = true, note = true }
local RADIO = { transmitter = true, receiver = true, lantern = true, rift = true, dimbeacon = true, nexus = true }
-- which radio parts SEND (their channel list is core.tx) and which RECEIVE (core.rx)
local SENDER = { transmitter = true, dimbeacon = true, nexus = true }
C.SENDER = SENDER
function C.kind(name)
    local rest = name:match("^copperflow:(.+)$")
    if not rest then
        if next(C.extensions) then                           -- another mod's part (its own prefix)
            for _, d in ipairs(C.list_extensions()) do
                if d.prefix and name:sub(1, #d.prefix) == d.prefix then
                    local v, on, extra = d.match(name:sub(#d.prefix + 1))
                    if v ~= nil then return d.name, v, on, extra end
                end
            end
        end
        return nil
    end
    local lvl = rest:match("^dust_(%d+)$")
    if lvl then return "dust", tonumber(lvl) end
    local cl = rest:match("^conduit_(%d+)$")
    if cl then return "conduit", tonumber(cl) end
    local am, al = rest:match("^analyzer_(%a)_(%d+)$")
    if am then return "analyzer", tonumber(al), am == "s" end          -- level 0..15; "on" = subtract mode
    local rm, rs, rst = rest:match("^router_(%d)_(%d)_(%a+)$")
    if rm then return "router", tonumber(rm), rst == "on", tonumber(rs) end   -- mode 1 split / 2 rotate; 4th value: selected output
    local fk, fst = rest:match("^(%a+)_(%a+)$")
    if (fk == "beacon" or fk == "warning") and (fst == "off" or fst == "lit" or fst == "dim") then return fk, 0, fst == "lit", fst end
    local d, st = rest:match("^relay_(%d)_(%a+)$")
    if d then return "relay", tonumber(d), st == "on" end
    local k, ch, st2 = rest:match("^(%a+)_(%d+)_(%a+)$")
    if k and RADIO[k] then return k, tonumber(ch), st2 == "on" end
    local k2, st3 = rest:match("^(%a+)_(%a+)$")
    if k2 and TWO_STATE[k2] and (st3 == "on" or st3 == "off") then return k2, 0, st3 == "on" end
    if rest == "charged" then return "charged", 0, true end
    if rest == "tower" then return "tower", 0, true end              -- Relay Tower: extends the wireless range (no state)
    if rest == "crystal" then return "crystal", 0, true end          -- Resonance Crystal: doubles the range of radio parts touching it
    if rest == "netcore" then return "netcore", 0, true end          -- Ancient Network Core: links every tower near it into one network
    if rest == "actuator" then return "actuator", 0, false end
    if rest == "actuator_ext" then return "actuator", 0, true end
    if rest == "gripper" then return "gripper", 0, false end
    if rest == "gripper_ext" then return "gripper", 0, true end
    if rest == "heavy" then return "heavy", 0, false end
    if rest == "heavy_ext" then return "heavy", 0, true end
    if rest == "actuator_head" then return "head", 0, false end
    for _, d in ipairs(C.list_extensions()) do
        if not d.prefix or d.prefix == "copperflow:" then
            local v, on, extra = d.match(rest)
            if v ~= nil then return d.name, v, on, extra end
        end
    end
    return nil
end

-- ---- the part API: give Copperflow a part of your own ---------------------------------------------------------------------------------
-- C.register_kind(kind, def)  (call it BEFORE your blocks are registered, from your own mod, on copperflow.core's module: copperflow.C)
--   def.match(rest)                   rest = the block name without "copperflow:" (or the part after your own prefix; see def.prefix).
--                                     Return number, on, extra  when that name is yours (number may be 0), or nil when it is not.
--   def.prefix                        the mod prefix your blocks use; default "copperflow:". "mymod:" parts are recognised too.
--   def.on_change(ctx, x, y, z, info, number, on)    a neighbour or the part itself changed (info.from = where, nil = just placed)
--   def.on_tick(ctx, x, y, z, number, on)            a W.schedule(x, y, z, t) came due
--   def.on_use(ctx, x, y, z, number, on, held, who)  right-click (held = the name of the item in hand or nil, who = the player): return true when you used the click
--   def.out(ctx, x, y, z, d, number, on)             the power this part gives the block touching it on side d (1 west 2 east 3 down 4 up 5 north 6 south):
--                                                    return power 0-15, direct (true: can power a solid block it touches)
--   def.joins = true                                 wire reaches out to it (draws an arm, lets power pass)
-- ctx is the core: ctx.W (the adapter), ctx.kind_at(x,y,z), ctx.put(x,y,z,name,meta), ctx.set_name(x,y,z,name), ctx.input(x,y,z) (the power
-- the block receives, 0-15), ctx.at(x,y,z,d), ctx.opaque(x,y,z).
C.extensions = {}
function C.register_kind(kind, def)
    assert(type(kind) == "string" and type(def) == "table" and type(def.match) == "function", "register_kind(kind, { match = function(rest) ... })")
    def.name = kind
    C.extensions[kind] = def
    C.extension_list = nil
    return def
end
function C.list_extensions() if not C.extension_list then C.extension_list = {}; for _, d in pairs(C.extensions) do C.extension_list[#C.extension_list + 1] = d end table.sort(C.extension_list, function(a, b) return a.name < b.name end) end return C.extension_list end

function C.new(W, opts)
    opts = opts or {}
    local core = { toggles = {}, immovable = opts.immovable or {}, quasi = opts.quasi == true,
                   push_limit = opts.push_limit or MAX_PUSH, range = opts.range or 128,
                   sensor_radius = opts.sensor_radius or 4, tx = {}, rx = {},
                   heavy_limit = opts.heavy_limit or 36, echo_radius = opts.echo_radius or 8, echo = {}, occ = {},
                   hand = {}, tripline_length = opts.tripline_length or 8,
                   towers = {}, cores = {}, rift = {}, beacon_on = {}, netcore_radius = opts.netcore_radius or 64, crystal_boost = opts.crystal_boost or 2 }

    local function at(x, y, z, d) local v = DIR[d]; return x + v[1], y + v[2], z + v[3] end
    local function kind_at(x, y, z) return C.kind(W.name(x, y, z)) end
    local function facing_dir(x, y, z) return FACING_TO_DIR[W.meta(x, y, z) % 8] or 5 end
    local function key(x, y, z) return x .. "," .. y .. "," .. z end

    -- Every change of a part goes through here. A solid block carries power, so the blocks around the solid blocks that touch
    -- this part must hear about it too (W.update_around does that).
    local function put(x, y, z, name, meta)
        W.set(x, y, z, name, meta)
        if W.update_around then W.update_around(x, y, z) end
    end
    local function set_name(x, y, z, name) if W.name(x, y, z) ~= name then put(x, y, z, name, W.meta(x, y, z)) end end

    -- ---- wireless: who is on which channel -------------------------------------------------------------------------
    -- The lists are kept by the parts themselves (they sign in whenever they hear about a change) and checked before they are
    -- believed, so a broken or moved part drops out by itself. After a restart a load hook signs everything in again.
    -- Every entry is { x, y, z, dimension }: the same x,y,z in two dimensions are two different blocks. The adapter says where the
    -- code runs (W.dim(), default "overworld"). Nothing here ever LOOKS into another dimension (that would load it): a Dimensional Beacon
    -- writes its state into core.beacon_on, and a Rift Receiver reads that table and polls it once a second.
    local function dim_now() return W.dim and W.dim() or "overworld" end
    local function sign_in(list, ch, x, y, z)
        local d = dim_now()
        list[ch] = list[ch] or {}
        list[ch][key(x, y, z) .. "@" .. d] = { x, y, z, d }
    end
    local function sign_out(list, ch, x, y, z) if list[ch] then list[ch][key(x, y, z) .. "@" .. dim_now()] = nil end end
    core.sign_in, core.sign_out = sign_in, sign_out
    local function within(x, y, z, a, range)
        range = range or core.range
        if range <= 0 then return true end
        local dx, dy, dz = x - a[1], y - a[2], z - a[3]
        return dx * dx + dy * dy + dz * dz <= range * range
    end
    -- A radio part with a Resonance Crystal touching it reaches `crystal_boost` times as far.
    local function reach(p)
        if core.range <= 0 then return 0 end
        for d = 1, 6 do
            local nx, ny, nz = at(p[1], p[2], p[3], d)
            if kind_at(nx, ny, nz) == "crystal" then return core.range * core.crystal_boost end
        end
        return core.range
    end
    -- The live entries of a list in this dimension (broken ones are forgotten on the way).
    local function live(list, kinds)
        local out, here = {}, dim_now()
        for k, p in pairs(list or {}) do
            if p[4] == here then
                local kind = kind_at(p[1], p[2], p[3])
                if not kinds[kind] then list[k] = nil else out[#out + 1] = p end
            end
        end
        return out
    end
    local TOWER, CORE = { tower = true }, { netcore = true }
    -- Towers that carry the signal of channel `ch`: a tower is fed by a live sender in reach, or by a fed tower in reach; towers
    -- within `netcore_radius` of the same Network Core are one network (feeding one feeds them all).
    local function fed_towers(senders)
        local towers = live(core.towers[0], TOWER)
        if #towers == 0 then return {} end
        local cores = live(core.cores[0], CORE)
        local fed, queue = {}, {}
        local function feed(i) if not fed[i] then fed[i] = true; queue[#queue + 1] = i end end
        for i, t in ipairs(towers) do
            for _, s in ipairs(senders) do if within(t[1], t[2], t[3], s, reach(s)) then feed(i); break end end
        end
        while #queue > 0 do
            local i = table.remove(queue)
            local t = towers[i]
            for j, u in ipairs(towers) do
                if not fed[j] then
                    if within(u[1], u[2], u[3], t, math.max(reach(t), reach(u))) then feed(j)
                    else
                        for _, c in ipairs(cores) do
                            if within(t[1], t[2], t[3], c, core.netcore_radius) and within(u[1], u[2], u[3], c, core.netcore_radius) then feed(j); break end
                        end
                    end
                end
            end
        end
        local out = {}
        for i in pairs(fed) do out[#out + 1] = towers[i] end
        return out
    end
    -- The senders of channel `ch` that are ON in this dimension.
    local function live_senders(ch)
        local on_list, list, here = {}, core.tx[ch], dim_now()
        for k, p in pairs(list or {}) do
            if p[4] == here then
                local kind, c, on = kind_at(p[1], p[2], p[3])
                if not (SENDER[kind] and c == ch) then list[k] = nil elseif on then on_list[#on_list + 1] = { p[1], p[2], p[3], p[4], kind = kind } end
            end
        end
        return on_list
    end
    -- Is any transmitter of channel `ch` in range of (x,y,z) on right now?  `kind` is the asking part ("receiver", "lantern" or "rift").
    --   a Transmitter / Dimensional Beacon reaches `range` blocks (twice with a Resonance Crystal), further through Relay Towers
    --   a World Signal Nexus reaches every receiver of its channel in its dimension, with no range at all
    --   a Rift Receiver hears every Dimensional Beacon of its channel in ANY dimension (and nothing else)
    function core.channel_active(ch, x, y, z, kind)
        if core.hand[ch] and kind ~= "rift" then return true end    -- a hand controller holds this channel on
        if kind == "rift" then
            local here = dim_now()
            for k, p in pairs(core.beacon_on[ch] or {}) do
                if p[4] ~= here then return true end                                  -- another dimension: trust the table
                local bk, bc, bon = kind_at(p[1], p[2], p[3])
                if bk == "dimbeacon" and bc == ch and bon then return true end         -- this one: look (it may have been broken)
                core.beacon_on[ch][k] = nil
            end
            return false
        end
        local senders = live_senders(ch)
        if #senders == 0 then return false end
        local here = { x, y, z }
        for _, s in ipairs(senders) do
            if s.kind == "nexus" then return true end
            if within(x, y, z, s, reach(s)) then return true end
        end
        for _, t in ipairs(fed_towers(senders)) do if within(x, y, z, t, reach(t)) then return true end end
        return false
    end
    -- A transmitter changed: every receiver and wireless lamp on its channel looks again (a Rift Receiver in any dimension too)
    local function broadcast(ch)
        local list = core.rx[ch]
        if list then
            for k, p in pairs(list) do
                if p[4] == dim_now() then
                    local kind, c = kind_at(p[1], p[2], p[3])
                    if (kind ~= "receiver" and kind ~= "lantern" and kind ~= "rift") or c ~= ch then list[k] = nil
                    else W.schedule(p[1], p[2], p[3], 1) end
                end
            end
        end
        local rl = core.rift[ch]                  -- Rift Receivers of THIS dimension look at once; the others poll (once a second)
        if rl then
            for k, p in pairs(rl) do
                if p[4] == dim_now() then
                    local kind, c = kind_at(p[1], p[2], p[3])
                    if kind ~= "rift" or c ~= ch then rl[k] = nil else W.schedule(p[1], p[2], p[3], 1) end
                end
            end
        end
    end
    core.broadcast = broadcast
    -- a Dimensional Beacon is on / off: Rift Receivers in every dimension read this (they poll it once a second)
    function core.beacon_set(ch, x, y, z, on)
        local list = core.beacon_on[ch] or {}
        core.beacon_on[ch] = list
        local k = key(x, y, z) .. "@" .. dim_now()
        if on then list[k] = { x, y, z, dim_now() } else list[k] = nil end
    end
    -- A tower, crystal or network core was placed or BROKEN: every receiver looks again (init.lua calls this from its block_broken hook).
    function core.network_changed()
        for ch = 1, C.CHANNELS do if core.rx[ch] or core.rift[ch] then broadcast(ch) end end
    end

    -- ---- wire geometry -------------------------------------------------------------------------------------------
    local JOINS = { dust = true, switch = true, button = true, torch = true, resonance = true, plate = true, sensor = true,
                    doorsense = true, charged = true, transmitter = true, receiver = true, rift = true, dimbeacon = true, nexus = true,
                    router = true, echo = true, signalplate = true, tripline = true, conduit = true }
    local function connects(x, y, z, d)
        local nx, ny, nz = at(x, y, z, d)
        local k = kind_at(nx, ny, nz)
        if JOINS[k] or (C.extensions[k] and C.extensions[k].joins) then return true end
        if k == "relay" or k == "inverter" or k == "booster" or k == "analyzer" then local f = facing_dir(nx, ny, nz); return f == d or f == OPP[d] end
        if not W.opaque(x, y + 1, z) and (kind_at(nx, ny + 1, nz) == "dust" or kind_at(nx, ny + 1, nz) == "conduit") then return true end
        if not W.opaque(nx, ny, nz) and (kind_at(nx, ny - 1, nz) == "dust" or kind_at(nx, ny - 1, nz) == "conduit") then return true end
        return false
    end
    -- The horizontal sides a dust gives power to: where it is joined; a lone one gives to all four; one join also gives to the far side.
    local function points(x, y, z)
        local out, n = {}, 0
        for _, d in ipairs({ 1, 2, 5, 6 }) do if connects(x, y, z, d) then out[d] = true; n = n + 1 end end
        if n == 0 then for _, d in ipairs({ 1, 2, 5, 6 }) do out[d] = true end
        elseif n == 1 then for d in pairs(out) do out[OPP[d]] = true; break end end
        return out
    end
    core.points = points
    core.W, core.kind_at, core.put, core.set_name, core.at, core.opaque = W, kind_at, put, set_name, at, function(x, y, z) return W.opaque(x, y, z) end

    -- ---- what a block gives to a neighbour -----------------------------------------------------------------------
    -- out(n, d): the power the block at (nx,ny,nz) gives to the block touching it on side `d` (seen from n).
    -- Returns power, direct, is_dust.
    local ALL_SIDES = { switch = true, button = true, plate = true, sensor = true, doorsense = true, receiver = true,
                        echo = true, signalplate = true, tripline = true, rift = true }
    local function out(nx, ny, nz, d)
        local name = W.name(nx, ny, nz)
        local k, v, on = C.kind(name)
        if not k then return 0, false, false end
        if k == "charged" then return 15, true, false end
        if ALL_SIDES[k] and on then return 15, true, false end
        if k == "torch" and on then
            if d == 3 then return 0, false, false end        -- not into the block it stands on
            return 15, d == 4, false                           -- strongly up, weakly to the sides
        end
        if (k == "relay" or k == "inverter" or k == "booster") and on then
            if d == facing_dir(nx, ny, nz) then return 15, true, false end
            return 0, false, false
        end
        if k == "resonance" and on then
            if d == OPP[facing_dir(nx, ny, nz)] then return 15, true, false end
            return 0, false, false
        end
        if k == "dust" and v > 0 then
            if d == 3 then return v, true, true end
            if d ~= 4 and points(nx, ny, nz)[d] then return v, true, true end
        end
        if k == "conduit" and v > 0 then
            local p = (v + 1) // 2                                   -- the signal is kept in half steps: 30 = power 15
            if d == 3 then return p, true, true end
            if d ~= 4 and points(nx, ny, nz)[d] then return p, true, true end
        end
        if C.extensions[k] and C.extensions[k].out then
            local p, direct = C.extensions[k].out(core, nx, ny, nz, d, v, on)
            if p and p > 0 then return p, direct and true or false, false end
        end
        if k == "analyzer" and v > 0 and d == facing_dir(nx, ny, nz) then return v, true, false end
        if k == "router" and on then
            local f = W.meta(nx, ny, nz) % 4
            local sides = { [0] = FACING_TO_DIR[f], [1] = FACING_TO_DIR[(f + 3) % 4], [2] = FACING_TO_DIR[(f + 1) % 4] }   -- front, left, right
            local sel = select(4, C.kind(name))
            for i = 0, 2 do if d == sides[i] and (v == 1 or i == sel) then return 15, true, false end end
        end
        return 0, false, false
    end

    -- The power a solid block holds: the strongest DIRECT power given to it. `skip`: a side to ignore (the consumer asking);
    -- `no_dust`: ignore dusts (so power cannot chain from dust to dust through a block).
    local function block_power(x, y, z, skip, no_dust)
        local best = 0
        for d = 1, 6 do
            if d ~= skip then
                local nx, ny, nz = at(x, y, z, d)
                local p, direct, is_c = out(nx, ny, nz, OPP[d])
                if direct and p > best and not (no_dust and is_c) then best = p end
            end
        end
        return best
    end

    local function input_from(x, y, z, d)
        local nx, ny, nz = at(x, y, z, d)
        local p = out(nx, ny, nz, OPP[d])
        if W.opaque(nx, ny, nz) then p = math.max(p, block_power(nx, ny, nz, OPP[d], false)) end
        return p
    end
    local function input(x, y, z, skip)
        local best = 0
        for d = 1, 6 do if d ~= skip then best = math.max(best, input_from(x, y, z, d)) end end
        return best
    end
    core.input = input

    -- What a wire piece should hold. Dust keeps whole power levels (0-15); conduit keeps half steps (0-30, power = half of it
    -- rounded up) and loses 1 half step per block, so it carries twice as far. Where the two meet, levels are converted.
    local function wire_target(x, y, z, my_kind)
        local conduit = my_kind == "conduit"
        local best = 0
        for d = 1, 6 do
            local nx, ny, nz = at(x, y, z, d)
            local p, _, is_c = out(nx, ny, nz, OPP[d])
            if not is_c and p > best then best = p end
            if W.opaque(nx, ny, nz) then best = math.max(best, block_power(nx, ny, nz, OPP[d], true)) end
        end
        if conduit then best = best * 2 end
        local function from(k, v)                       -- what a neighbouring wire piece gives to me
            if k == "dust" then return conduit and 2 * (v - 1) or v - 1 end
            if k == "conduit" then return conduit and v - 1 or (v + 1) // 2 - 1 end
            return 0
        end
        for _, d in ipairs({ 1, 2, 5, 6 }) do
            local nx, ny, nz = at(x, y, z, d)
            local k, v = kind_at(nx, ny, nz)
            best = math.max(best, from(k, v))
            if not W.opaque(x, y + 1, z) then local k2, v2 = kind_at(nx, ny + 1, nz); best = math.max(best, from(k2, v2)) end
            if not W.opaque(nx, ny, nz) then local k3, v3 = kind_at(nx, ny - 1, nz); best = math.max(best, from(k3, v3)) end
        end
        return best
    end

    -- ---- the parts -----------------------------------------------------------------------------------------------
    local function torch_wanted_on(x, y, z) return block_power(x, y - 1, z, 4, false) == 0 end

    local function burned_out(k)
        local t, now = core.toggles[k] or {}, W.now()
        local keep = {}
        for _, at_t in ipairs(t) do if now - at_t < BURNOUT_WINDOW then keep[#keep + 1] = at_t end end
        core.toggles[k] = keep
        return #keep >= BURNOUT_COUNT
    end

    local function back_input(x, y, z) return input_from(x, y, z, OPP[facing_dir(x, y, z)]) end

    -- A part's neighbour changed (or its state): decide whether it has work to do.
    function core.on_change(x, y, z, info)
        local name = W.name(x, y, z)
        local k, v, on = C.kind(name)
        if not k then return end
        if k == "dust" or k == "conduit" then
            local want = wire_target(x, y, z, k)
            if want ~= v then put(x, y, z, "copperflow:" .. k .. "_" .. want, W.meta(x, y, z)) end
        elseif k == "analyzer" then
            W.schedule(x, y, z, 2)
        elseif k == "router" then
            if (back_input(x, y, z) > 0) ~= on then W.schedule(x, y, z, 2) end
        elseif k == "echo" then
            sign_in(core.echo, 0, x, y, z)
        elseif k == "signalplate" or k == "tripline" or k == "rotary" then
            W.schedule(x, y, z, 1)
        elseif k == "beacon" or k == "warning" then
            local powered = input(x, y, z) > 0
            if powered ~= (select(4, C.kind(name)) ~= "off") then W.schedule(x, y, z, 1) end
        elseif k == "torch" then
            if torch_wanted_on(x, y, z) ~= on then W.schedule(x, y, z, 2) end
        elseif k == "note" then                       -- sounds when it gets power (a rising edge), once; meta = the note 0..24
            local powered = input(x, y, z) > 0
            if powered and not on then
                put(x, y, z, "copperflow:note_on", W.meta(x, y, z))
                if W.play_note then W.play_note(x, y, z, W.meta(x, y, z)) end
            elseif not powered and on then put(x, y, z, "copperflow:note_off", W.meta(x, y, z)) end
        elseif k == "lamp" then
            local powered = input(x, y, z) > 0
            if info == nil then W.schedule(x, y, z, 1)               -- just placed: the engine is still placing it, so look a tick later
            elseif powered and not on then set_name(x, y, z, "copperflow:lamp_on")
            elseif not powered and on then W.schedule(x, y, z, 4) end
        elseif k == "relay" then
            if (back_input(x, y, z) > 0) ~= on then W.schedule(x, y, z, v * 2) end
        elseif k == "booster" then                   -- one-way signal booster: any live wire at its back -> full strength at its front
            if (back_input(x, y, z) > 0) ~= on then W.schedule(x, y, z, 1) end
        elseif k == "inverter" then
            if (back_input(x, y, z) == 0) ~= on then W.schedule(x, y, z, 2) end      -- lit while its back is NOT powered
        elseif k == "resonance" then
            if info and info.from and not on then
                local fx, fy, fz = at(x, y, z, facing_dir(x, y, z))
                if info.from.x == fx and info.from.y == fy and info.from.z == fz then W.schedule(x, y, z, 2) end
            end
        elseif k == "actuator" or k == "gripper" or k == "heavy" then
            W.schedule(x, y, z, 1)
        elseif SENDER[k] then
            sign_in(core.tx, v, x, y, z)
            if k == "dimbeacon" then core.beacon_set(v, x, y, z, on) end
            if (input(x, y, z) > 0) ~= on then W.schedule(x, y, z, 1) end
        elseif k == "receiver" or k == "lantern" then
            sign_in(core.rx, v, x, y, z)
            W.schedule(x, y, z, 1)
        elseif k == "rift" then
            sign_in(core.rift, v, x, y, z)
            W.schedule(x, y, z, 1)
        elseif k == "tower" or k == "netcore" or k == "crystal" then
            local list = k == "tower" and core.towers or core.cores
            if k ~= "crystal" then sign_in(list, 0, x, y, z) end
            core.network_changed()                                                                   -- the network changed: everyone looks again
        elseif k == "sensor" or k == "doorsense" then
            W.schedule(x, y, z, 1)
        elseif k == "plate" then
            W.schedule(x, y, z, 1)
        elseif C.extensions[k] and C.extensions[k].on_change then
            C.extensions[k].on_change(core, x, y, z, info, v, on)
        end
    end

    -- ---- actuators ---------------------------------------------------------------------------------------------------
    local function movable(x, y, z)
        local name = W.name(x, y, z)
        if name == "air" then return false end
        if core.immovable[name] or name == "copperflow:actuator_head" then return false end
        local k, _, ext = C.kind(name)
        if (k == "actuator" or k == "gripper" or k == "heavy") and ext then return false end   -- an extended actuator stays put
        if W.has_data and W.has_data(x, y, z) then return false end
        return true
    end

    local function push_list(px, py, pz, d, limit)
        local list = {}
        local x, y, z = at(px, py, pz, d)
        while true do
            if W.replaceable(x, y, z) then return list, x, y, z end
            if not movable(x, y, z) then return nil end
            list[#list + 1] = { x, y, z }
            if #list > (limit or core.push_limit) then return nil end
            x, y, z = at(x, y, z, d)
        end
    end

    local function actuator_powered(x, y, z, d)
        if input(x, y, z, d) > 0 then return true end
        if core.quasi then
            local ax, ay, az = at(x, y, z, 4)
            if input(ax, ay, az, 3) > 0 then return true end
        end
        return false
    end

    local function extend(x, y, z, kind, d)
        local list = push_list(x, y, z, d, kind == "heavy" and core.heavy_limit or nil)
        if not list then return false end
        for i = #list, 1, -1 do                    -- move the far block first
            local b = list[i]
            local nx, ny, nz = at(b[1], b[2], b[3], d)
            put(nx, ny, nz, W.name(b[1], b[2], b[3]), W.meta(b[1], b[2], b[3]))
        end
        local hx, hy, hz = at(x, y, z, d)
        put(hx, hy, hz, "copperflow:actuator_head", W.meta(x, y, z))
        put(x, y, z, "copperflow:" .. kind .. "_ext", W.meta(x, y, z))
        return true
    end

    local function retract(x, y, z, kind, d)
        local sticky = kind == "gripper"
        local hx, hy, hz = at(x, y, z, d)
        if W.name(hx, hy, hz) == "copperflow:actuator_head" then put(hx, hy, hz, "air", 0) end
        put(x, y, z, "copperflow:" .. kind, W.meta(x, y, z))
        if sticky then                              -- pull the block that was in front of the head one step back
            local bx, by, bz = at(hx, hy, hz, d)
            if movable(bx, by, bz) then
                put(hx, hy, hz, W.name(bx, by, bz), W.meta(bx, by, bz))
                put(bx, by, bz, "air", 0)
            end
        end
    end

    -- ---- scheduled work ----------------------------------------------------------------------------------------------
    function core.on_tick(x, y, z)
        local name = W.name(x, y, z)
        local k, v, on = C.kind(name)
        if not k then return end
        if k == "button" then
            if on then set_name(x, y, z, "copperflow:button_off") end
        elseif k == "torch" then
            local want = torch_wanted_on(x, y, z)
            if want ~= on then
                local kk = key(x, y, z)
                if want and burned_out(kk) then return end           -- burnt out: stays dark until it cools down
                local t = core.toggles[kk] or {}; t[#t + 1] = W.now(); core.toggles[kk] = t
                set_name(x, y, z, want and "copperflow:torch_on" or "copperflow:torch_off")
            end
        elseif k == "lamp" then
            local powered = input(x, y, z) > 0
            if on and not powered then set_name(x, y, z, "copperflow:lamp_off")
            elseif not on and powered then set_name(x, y, z, "copperflow:lamp_on") end
        elseif k == "relay" then
            local powered = back_input(x, y, z) > 0
            local base = "copperflow:relay_" .. v .. "_"
            if on and not powered then put(x, y, z, base .. "off", W.meta(x, y, z))
            elseif not on then
                put(x, y, z, base .. "on", W.meta(x, y, z))                          -- turns on even if the input has gone again ...
                if not powered then W.schedule(x, y, z, v * 2) end                     -- ... and then turns off after another delay
            end
        elseif k == "booster" then
            local want = back_input(x, y, z) > 0
            if want ~= on then set_name(x, y, z, want and "copperflow:booster_on" or "copperflow:booster_off") end
        elseif k == "inverter" then
            local want = back_input(x, y, z) == 0
            if want ~= on then set_name(x, y, z, want and "copperflow:inverter_on" or "copperflow:inverter_off") end
        elseif k == "resonance" then
            if not on then put(x, y, z, "copperflow:resonance_on", W.meta(x, y, z)); W.schedule(x, y, z, 2)
            else put(x, y, z, "copperflow:resonance_off", W.meta(x, y, z)) end
        elseif k == "actuator" or k == "gripper" or k == "heavy" then
            local d = facing_dir(x, y, z)
            local powered = actuator_powered(x, y, z, d)
            if powered and not on then extend(x, y, z, k, d)
            elseif not powered and on then retract(x, y, z, k, d) end
        elseif k == "analyzer" then
            local rear = back_input(x, y, z)
            local f = W.meta(x, y, z) % 4
            local left = input_from(x, y, z, FACING_TO_DIR[(f + 3) % 4])
            local right = input_from(x, y, z, FACING_TO_DIR[(f + 1) % 4])
            local side = math.max(left, right)
            local want
            if on then want = math.max(rear - side, 0)             -- subtract mode
            else want = (rear >= side) and rear or 0 end           -- compare mode: pass the rear signal unless a side is stronger
            if want ~= v then put(x, y, z, "copperflow:analyzer_" .. (on and "s" or "c") .. "_" .. want, W.meta(x, y, z)) end
        elseif k == "router" then
            local sel = select(4, C.kind(name))
            local want = back_input(x, y, z) > 0
            if want ~= on then
                if not want and v == 2 then sel = (sel + 1) % 3 end     -- rotate mode: the NEXT pulse goes to the next output
                put(x, y, z, "copperflow:router_" .. v .. "_" .. sel .. "_" .. (want and "on" or "off"), W.meta(x, y, z))
            end
        elseif k == "echo" then
            sign_in(core.echo, 0, x, y, z)
            if on then set_name(x, y, z, "copperflow:echo_off") end
        elseif k == "signalplate" then
            local kk = key(x, y, z)
            local occ = W.occupied(x, y, z)
            if occ and not core.occ[kk] then set_name(x, y, z, on and "copperflow:signalplate_off" or "copperflow:signalplate_on") end   -- a step flips it
            core.occ[kk] = occ
            W.schedule(x, y, z, PLATE_POLL)
        elseif k == "tripline" then
            local hit = false
            if W.player_in_line then
                for _, d in ipairs({ 1, 2, 5, 6 }) do
                    for i = 1, core.tripline_length do
                        local nx, ny, nz = x + DIR[d][1] * i, y, z + DIR[d][3] * i
                        if kind_at(nx, ny, nz) == "tripline" then
                            if W.player_in_line(x, y, z, nx, ny, nz) then hit = true end
                            break
                        elseif not W.replaceable(nx, ny, nz) then break end
                    end
                end
            end
            if hit ~= on then set_name(x, y, z, "copperflow:tripline_" .. (hit and "on" or "off")) end
            W.schedule(x, y, z, SENSOR_POLL)
        elseif k == "rotary" then
            local powered = input(x, y, z) > 0
            if powered and not on then
                local fx, fy, fz = at(x, y, z, facing_dir(x, y, z))
                if W.rotatable and W.rotatable(fx, fy, fz) and not (W.has_data and W.has_data(fx, fy, fz)) then
                    put(fx, fy, fz, W.name(fx, fy, fz), (W.meta(fx, fy, fz) + 1) % 4)      -- a quarter turn, clockwise seen from above
                end
                set_name(x, y, z, "copperflow:rotary_on")
            elseif not powered and on then set_name(x, y, z, "copperflow:rotary_off") end
        elseif k == "beacon" or k == "warning" then
            local state = select(4, C.kind(name))
            local powered = input(x, y, z) > 0
            local period = (k == "beacon") and 14 or 4                 -- a beacon blinks slowly, a warning lamp quickly
            if not powered then
                if state ~= "off" then set_name(x, y, z, "copperflow:" .. k .. "_off") end
            elseif state == "off" or state == "dim" then
                set_name(x, y, z, "copperflow:" .. k .. "_lit"); W.schedule(x, y, z, period)
            else
                set_name(x, y, z, "copperflow:" .. k .. "_dim"); W.schedule(x, y, z, period)
            end
        elseif SENDER[k] then
            sign_in(core.tx, v, x, y, z)
            local want = input(x, y, z) > 0
            if want ~= on then
                set_name(x, y, z, "copperflow:" .. k .. "_" .. v .. "_" .. (want and "on" or "off"))
                broadcast(v)
            end
            if k == "dimbeacon" then core.beacon_set(v, x, y, z, want) end
        elseif k == "receiver" or k == "lantern" or k == "rift" then
            sign_in(k == "rift" and core.rift or core.rx, v, x, y, z)
            local want = core.channel_active(v, x, y, z, k)
            if want ~= on then set_name(x, y, z, "copperflow:" .. k .. "_" .. v .. "_" .. (want and "on" or "off")) end
            if k == "rift" then W.schedule(x, y, z, 20) end
        elseif k == "sensor" or k == "doorsense" then
            local near = W.player_near(x, y, z, core.sensor_radius)
            local want = (k == "sensor") == near          -- sensor: on while someone is near. doorsense: on while NO ONE is
            if want ~= on then set_name(x, y, z, "copperflow:" .. k .. "_" .. (want and "on" or "off")) end
            W.schedule(x, y, z, SENSOR_POLL)
        elseif k == "plate" then
            local want = W.occupied(x, y, z)
            if want ~= on then set_name(x, y, z, "copperflow:plate_" .. (want and "on" or "off")) end
            W.schedule(x, y, z, PLATE_POLL)
        elseif C.extensions[k] and C.extensions[k].on_tick then
            C.extensions[k].on_tick(core, x, y, z, v, on)
        end
    end

    -- A player used it. Returns true if it was ours.
    function core.on_use(x, y, z, held, who)
        local k, v, on = kind_at(x, y, z)
        if k == "relay" then                      -- delay 1 -> 2 -> 3 -> 4 -> 1 (the facing stays)
            put(x, y, z, "copperflow:relay_" .. (v % 4 + 1) .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
            return true
        end
        if k == "analyzer" then                    -- compare <-> subtract
            put(x, y, z, "copperflow:analyzer_" .. (on and "c" or "s") .. "_" .. v, W.meta(x, y, z))
            W.schedule(x, y, z, 2)
            return true
        end
        if k == "router" then                      -- split (every output) <-> rotate (one output at a time)
            local sel = select(4, C.kind(W.name(x, y, z)))
            put(x, y, z, "copperflow:router_" .. (3 - v) .. "_" .. sel .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
            return true
        end
        if k == "note" then                          -- right-click: the next note (0..24 and round), and it plays so you can hear it
            local nxt = (W.meta(x, y, z) + 1) % 25
            put(x, y, z, W.name(x, y, z), nxt)
            if W.play_note then W.play_note(x, y, z, nxt) end
            return true
        end
        if k == "switch" then set_name(x, y, z, on and "copperflow:switch_off" or "copperflow:switch_on"); return true end
        if k == "button" then
            if not on then set_name(x, y, z, "copperflow:button_on"); W.schedule(x, y, z, BUTTON_TICKS) end
            return true
        end
        if C.extensions[k] and C.extensions[k].on_use then return C.extensions[k].on_use(core, x, y, z, v, on, held, who) and true or false end
        if RADIO[k] then                             -- right-click: the next channel (1 -> 2 ... 16 -> 1)
            local nxt = v % C.CHANNELS + 1
            local list = SENDER[k] and core.tx or (k == "rift" and core.rift or core.rx)
            sign_out(list, v, x, y, z)
            if k == "dimbeacon" then core.beacon_set(v, x, y, z, false) end
            put(x, y, z, "copperflow:" .. k .. "_" .. nxt .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
            sign_in(list, nxt, x, y, z)
            if k == "dimbeacon" and on then core.beacon_set(nxt, x, y, z, true) end
            if SENDER[k] then
                if on then broadcast(v); broadcast(nxt) end          -- it left one channel and joined another
            else
                W.schedule(x, y, z, 1)
            end
            return true
        end
        return false
    end

    -- A block was broken or placed at (x,y,z) (or something else made a sound there): every echo sensor within its radius pulses.
    function core.vibration(x, y, z)
        local list = core.echo[0]
        if not list then return 0 end
        local n = 0
        for k, p in pairs(list) do
            local kind, _, on = kind_at(p[1], p[2], p[3])
            if kind ~= "echo" then list[k] = nil
            else
                local dx, dy, dz = x - p[1], y - p[2], z - p[3]
                if not on and dx * dx + dy * dy + dz * dz <= core.echo_radius * core.echo_radius then
                    set_name(p[1], p[2], p[3], "copperflow:echo_on"); W.schedule(p[1], p[2], p[3], 6); n = n + 1
                end
            end
        end
        return n
    end

    -- The hand controller: hold a whole channel on (or off). Receivers, lanterns and anything fed by them follow.
    function core.set_hand(ch, on)
        local was = core.hand[ch] == true
        core.hand[ch] = on and true or nil
        if was ~= (on and true or false) then broadcast(ch) end
    end

    core.push_list, core.actuator_powered = push_list, actuator_powered
    return core
end

return C
