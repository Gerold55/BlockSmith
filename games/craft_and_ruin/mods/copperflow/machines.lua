-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/machines.lua - the machines of Copperflow: Item Pipe + Pipe Intake + Item Sorter, Conveyor Belt, and the Drawbridge,
-- Elevator and Quarry Drill controllers. They are written ONLY with the public part API (C.register_kind, see core.lua) and the
-- capabilities library, so they are also the worked example for anyone adding a machine of their own.
--
--   return function(C, env)  registers the kinds. `env` is what the machines need from the world:
--     env.W            the same adapter the core uses (name/meta/set/replaceable/schedule/opaque/has_data ...)
--     env.cap          the capabilities library (item containers); nil = the pipes and the quarry cannot move items
--     env.data(x,y,z) / env.set_data(x,y,z,str)   a little text saved with a block (the sorter's filter)
--     env.drops(name)  what a block gives when mined: a list of { item = "cobble", count = 1 } (default: the block itself)
--     env.carry(x, y, z, dy)   move the players standing on the block at x,y,z by dy (the elevator's riders)
--     env.push(x, y, z, dx, dz, speed)   push what stands on the block at x,y,z (the belt)
--     env.immovable    { [block name] = true }: things a machine will not mine or push
--   and returns M, the table of the machines' own settings (M.pipe_rate, M.lengths ...), which you may change.
--
-- WHAT EACH MACHINE DOES (the player guide is docs/guides/copperflow.md):
--   Item Pipe        copperflow:pipe             carries nothing by itself: it joins containers into one network
--   Pipe Intake      copperflow:intake_open/shut takes items out of the container it touches and puts them into every OTHER container the
--                    pipes reach, 8 items a pass (M.pipe_rate), 4 passes a second. A signal locks it (it becomes "shut"), like a hopper.
--                    A container that touches an open intake only gives; every other container on the network only takes.
--   Item Sorter      copperflow:sorter           meta = facing. Items put into it go FORWARD if they match its filter, to the sides if
--                    they do not (left side first, then right). Right-click with an item: the filter becomes that item; empty hand: no filter
--                    (everything goes forward). It is a container to the pipes, so: intake -> pipe -> sorter -> chests.
--   Conveyor Belt    copperflow:belt             meta = direction (0 north 1 east 2 south 3 west). Pushes whatever stands on it (mobs, you).
--                    A signal stops it.
--   Drawbridge       copperflow:drawbridge_<4|8|12|16>_off/on   meta = facing. While powered it lays Bridge blocks in front of it, one
--                    every 2 ticks, up to its length or the first thing in the way; unpowered it takes them back, farthest first.
--                    Right-click: the length.
--   Elevator         copperflow:elevator_<4|8|16|32>_off/on  with a Lift Platform (copperflow:lift) in the cell above it. Powered, the
--                    platform rises up to the height, one block every 3 ticks (stopping at anything in the way) carrying the players
--                    on it; unpowered it comes back down. Right-click: the height.
--   Quarry Drill     copperflow:quarry_<2|4|6>_off/on  while powered it mines the square (radius 2/4/6) below it, top layer first, one
--                    block every 10 ticks, and puts what it gets into the containers beside it (it waits when they are full, and
--                    never mines bedrock, anything in env.immovable, or a block that holds items). Right-click: the radius.

return function(C, env)
    local W, cap = env.W, env.cap
    local M = { pipe_rate = 8, pipe_period = 5, belt_period = 2, belt_speed = 3.0, bridge_period = 2, lift_period = 3, quarry_period = 10,
                lengths = { 4, 8, 12, 16 }, heights = { 4, 8, 16, 32 }, radii = { 2, 4, 6 }, min_y = 1, pipe_limit = 256 }
    local DIR = C.DIR
    local FACE = { [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }      -- meta -> dx, dz
    local SIDE_NAME = { [0] = "north", [1] = "east", [2] = "south", [3] = "west" }
    local OPP_SIDE = { north = "south", south = "north", east = "west", west = "east", up = "down", down = "up" }
    local function index_of(list, v) for i, x in ipairs(list) do if x == v then return i end end return 1 end
    local function next_in(list, v) return list[index_of(list, v) % #list + 1] end

    -- ---- the names --------------------------------------------------------------------------------------------------------
    -- kind, number, on:   pipe -> "pipe"   intake_open -> "intake", 0, on   drawbridge_8_on -> "drawbridge", 8, true ...
    local function state_match(prefix)
        return function(rest)
            local n, st = rest:match("^" .. prefix .. "_(%d+)_(%a+)$")
            if n and (st == "on" or st == "off") then return tonumber(n), st == "on" end
        end
    end
    C.register_kind("pipe", { match = function(rest) if rest == "pipe" then return 0, true end end, joins = false })
    C.register_kind("intake", { match = function(rest) if rest == "intake_open" then return 0, true end if rest == "intake_shut" then return 0, false end end })
    C.register_kind("sorter", { match = function(rest) if rest == "sorter" then return 0, true end end })
    C.register_kind("belt", { match = function(rest) if rest == "belt" then return 0, true end if rest == "belt_stopped" then return 0, false end end })
    C.register_kind("bridge", { match = function(rest) if rest == "bridge" then return 0, true end end })
    C.register_kind("lift", { match = function(rest) if rest == "lift" then return 0, true end end })
    C.register_kind("drawbridge", { match = state_match("drawbridge") })
    C.register_kind("elevator", { match = state_match("elevator") })
    C.register_kind("quarry", { match = state_match("quarry") })

    local function is_pipe(name) return name == "copperflow:pipe" or name == "copperflow:intake_open" or name == "copperflow:intake_shut" end
    local function powered(ctx, x, y, z) return ctx.input(x, y, z) > 0 end
    -- a part whose state is in its name: switch to state `st` ("on"/"off") keeping the number and the facing
    local function set_state(ctx, x, y, z, kind, number, on)
        local name = "copperflow:" .. kind .. "_" .. number .. "_" .. (on and "on" or "off")
        if W.name(x, y, z) ~= name then ctx.put(x, y, z, name, W.meta(x, y, z)) end
    end

    -- ---- item pipes -------------------------------------------------------------------------------------------------------
    local cursors = {}                       -- intake position -> round-robin cursor over the sinks
    local function pump(x, y, z)
        if not cap then return 0 end
        local net = cap.network.find({ x = x, y = y, z = z }, function(name) return is_pipe(name) end, { cap = "item", limit = M.pipe_limit })
        if #net.endpoints == 0 then return 0 end
        -- a container that touches an open intake is a source (and only a source)
        local open = {}
        for _, n in ipairs(net.nodes) do if W.name(n.x, n.y, n.z) == "copperflow:intake_open" then open[n.x .. "," .. n.y .. "," .. n.z] = true end end
        local sources, sinks = {}, {}
        for _, e in ipairs(net.endpoints) do
            local o = cap.OFFSET[e.side]                             -- the pipe is on that side of the endpoint
            local node = (e.pos.x + o[1]) .. "," .. (e.pos.y + o[2]) .. "," .. (e.pos.z + o[3])
            if open[node] then
                if node == (x .. "," .. y .. "," .. z) then sources[#sources + 1] = e end   -- only this intake's own containers
                -- (the other intakes pump for themselves)
            else sinks[#sinks + 1] = e end
        end
        if #sources == 0 or #sinks == 0 then return 0 end
        local key = x .. "," .. y .. "," .. z
        cursors[key] = (cursors[key] or 0) + 1
        local left, moved = M.pipe_rate, 0
        for _, src in ipairs(sources) do
            local sh = cap.get(src.pos, "item", src.side)
            if sh then
                for i = 0, #sinks - 1 do
                    if left <= 0 then break end
                    local sink = sinks[(i + cursors[key]) % #sinks + 1]
                    local dh = cap.get(sink.pos, "item", sink.side)
                    if dh and not (sink.pos.x == src.pos.x and sink.pos.y == src.pos.y and sink.pos.z == src.pos.z) then
                        local m = cap.transfer.item(sh, dh, { count = left }) or 0
                        moved, left = moved + m, left - m
                    end
                end
            end
        end
        return moved
    end
    M.pump = pump

    C.extensions.intake.on_change = function(ctx, x, y, z, info)
        local locked = powered(ctx, x, y, z)
        local name = locked and "copperflow:intake_shut" or "copperflow:intake_open"
        if W.name(x, y, z) ~= name then ctx.put(x, y, z, name, W.meta(x, y, z)) end
        W.schedule(x, y, z, M.pipe_period)
    end
    C.extensions.intake.on_tick = function(ctx, x, y, z, v, on)
        if on then pump(x, y, z) end
        W.schedule(x, y, z, M.pipe_period)
    end

    -- ---- the sorter ---------------------------------------------------------------------------------------------------------
    local function filter_at(x, y, z) local d = env.data and env.data(x, y, z); if d == nil or d == "" then return nil end return d end
    -- where an item goes: forward when it matches, left then right when it does not
    local function sorter_targets(x, y, z, stack)
        local f = W.meta(x, y, z) % 4
        local filter = filter_at(x, y, z)
        local match = filter == nil or stack.name == filter
        local dirs = match and { f } or { (f + 3) % 4, (f + 1) % 4 }
        local out = {}
        for _, d in ipairs(dirs) do
            local dx, dz = FACE[d][1], FACE[d][2]
            out[#out + 1] = { pos = { x = x + dx, y = y, z = z + dz }, side = OPP_SIDE[SIDE_NAME[d]] }
        end
        return out
    end
    M.sorter_targets = sorter_targets
    local function sorter_insert(x, y, z, stack, simulate)
        local left = stack.count
        for _, t in ipairs(sorter_targets(x, y, z, stack)) do
            if left <= 0 then break end
            local h = cap.get(t.pos, "item", t.side)
            if h then left = h.insert({ name = stack.name, count = left, meta = stack.meta }, simulate) end
        end
        return left
    end
    if cap then
        cap.provide("copperflow:sorter", "item", function(ctx)
            local x, y, z = ctx.x, ctx.y, ctx.z
            return {                                                  -- the full item contract: it holds nothing, it only routes
                size = function() return 0 end, get = function() return nil end,
                insert = function(_, stack, simulate) return sorter_insert(x, y, z, stack, simulate) end,
                extract = function() return nil end, extract_item = function() return nil end,
                find = function() return nil end, count = function() return 0 end,
                can_insert = function(_, stack) return sorter_insert(x, y, z, stack, true) < stack.count end,
            }
        end, { id = "copperflow:sorter" })
    end
    C.extensions.sorter.on_use = function(ctx, x, y, z, v, on, held)
        if not env.set_data then return false end
        env.set_data(x, y, z, held or "")
        if env.say then env.say(held and ("Sorter filter: " .. held) or "Sorter filter cleared (everything goes forward)") end
        return true
    end

    -- ---- the conveyor belt --------------------------------------------------------------------------------------------------
    C.extensions.belt.on_change = function(ctx, x, y, z) W.schedule(x, y, z, 1) end
    C.extensions.belt.on_tick = function(ctx, x, y, z)
        local held = powered(ctx, x, y, z)          -- a signal holds the belt: it swaps to its stopped twin (the tread stands still) and back
        local nm = W.name(x, y, z)
        if held and nm == "copperflow:belt" then ctx.put(x, y, z, "copperflow:belt_stopped", W.meta(x, y, z))
        elseif not held and nm == "copperflow:belt_stopped" then ctx.put(x, y, z, "copperflow:belt", W.meta(x, y, z)) end
        if env.push and not held then
            local f = FACE[W.meta(x, y, z) % 4]
            env.push(x, y, z, f[1], f[2], M.belt_speed)
        end
        W.schedule(x, y, z, M.belt_period)
    end

    -- ---- the drawbridge -----------------------------------------------------------------------------------------------------
    local function line(x, y, z, k) local f = FACE[W.meta(x, y, z) % 4]; return x + f[1] * k, y, z + f[2] * k end
    C.extensions.drawbridge.on_change = function(ctx, x, y, z, info, len, on)
        local want = powered(ctx, x, y, z)
        if want ~= on then set_state(ctx, x, y, z, "drawbridge", len, want) end
        W.schedule(x, y, z, M.bridge_period)
    end
    C.extensions.drawbridge.on_tick = function(ctx, x, y, z, len, on)
        if on then                                              -- extend: the first cell that is not a bridge yet
            for k = 1, len do
                local bx, by, bz = line(x, y, z, k)
                local n = W.name(bx, by, bz)
                if n ~= "copperflow:bridge" then
                    if W.replaceable(bx, by, bz) then ctx.put(bx, by, bz, "copperflow:bridge", 0); W.schedule(x, y, z, M.bridge_period) end
                    return                                      -- placed one, or something is in the way: stop
                end
            end
        else                                                    -- retract: the farthest bridge first
            for k = len, 1, -1 do
                local bx, by, bz = line(x, y, z, k)
                if W.name(bx, by, bz) == "copperflow:bridge" then ctx.put(bx, by, bz, "air", 0); W.schedule(x, y, z, M.bridge_period); return end
            end
        end
    end
    C.extensions.drawbridge.on_use = function(ctx, x, y, z, len, on)
        local nl = next_in(M.lengths, len)
        ctx.put(x, y, z, "copperflow:drawbridge_" .. nl .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
        if env.say then env.say("Drawbridge length: " .. nl) end
        W.schedule(x, y, z, M.bridge_period)
        return true
    end

    -- ---- the elevator -------------------------------------------------------------------------------------------------------
    -- where the platform is: the first lift block in the column above the controller (0 = in the cell right above)
    local function lift_offset(x, y, z, h)
        for k = 0, h do if W.name(x, y + 1 + k, z) == "copperflow:lift" then return k end end
        return nil
    end
    M.lift_offset = lift_offset
    C.extensions.elevator.on_change = function(ctx, x, y, z, info, h, on)
        local want = powered(ctx, x, y, z)
        if want ~= on then set_state(ctx, x, y, z, "elevator", h, want) end
        W.schedule(x, y, z, M.lift_period)
    end
    C.extensions.elevator.on_tick = function(ctx, x, y, z, h, on)
        local cur = lift_offset(x, y, z, h)
        if not cur then return end                              -- no platform
        local target = on and h or 0
        if cur == target then return end
        local dy = target > cur and 1 or -1
        local from, to = y + 1 + cur, y + 1 + cur + dy
        if W.name(x, to, z) ~= "air" and not W.replaceable(x, to, z) then return end        -- something in the way: stay
        if env.carry and dy > 0 then env.carry(x, from, z, dy) end                            -- riders go up first, so they are not left inside it
        ctx.put(x, to, z, "copperflow:lift", 0)
        ctx.put(x, from, z, "air", 0)
        if env.carry and dy < 0 then env.carry(x, from, z, dy) end
        W.schedule(x, y, z, M.lift_period)
    end
    C.extensions.elevator.on_use = function(ctx, x, y, z, h, on)
        local nh = next_in(M.heights, h)
        ctx.put(x, y, z, "copperflow:elevator_" .. nh .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
        if env.say then env.say("Elevator height: " .. nh) end
        return true
    end

    -- ---- the quarry drill ---------------------------------------------------------------------------------------------------
    local progress = {}                                         -- controller position -> { n = how many cells were passed }
    -- the n-th cell of the dig: layer by layer downwards from just under the controller, row by row inside a layer
    local function cell(x, y, z, r, n)
        local side = 2 * r + 1
        local per = side * side
        local layer = (n - 1) // per
        local i = (n - 1) % per
        return x - r + i % side, y - 1 - layer, z - r + i // side
    end
    M.quarry_cell = cell
    local function can_mine(name)
        if name == "air" or name == "bedrock" then return false end
        if env.immovable and env.immovable[name] then return false end
        if env.is_fluid and env.is_fluid(name) then return false end
        return true
    end
    -- hand the item to a container beside the controller; false if none has room
    -- (all of the stacks, or nothing: a block whose drops do not all fit is left alone)
    local function deliver(x, y, z, stacks)
        if not cap then return false end
        local hs = {}
        for _, n in ipairs(cap.neighbors({ x = x, y = y, z = z }, "item")) do hs[#hs + 1] = n.handler end
        local function put_all(simulate)
            local taken = {}                     -- simulating twice into one container would count its room twice, so a real insert is rolled forward per stack
            for _, st in ipairs(stacks) do
                local left = st.count
                for _, h in ipairs(hs) do
                    if left <= 0 then break end
                    left = h.insert({ name = st.item, count = left }, simulate)
                end
                if left > 0 then return false end
            end
            return true
        end
        if #hs == 0 or not put_all(true) then return false end
        return put_all(false)
    end
    C.extensions.quarry.on_change = function(ctx, x, y, z, info, r, on)
        local want = powered(ctx, x, y, z)
        if want ~= on then set_state(ctx, x, y, z, "quarry", r, want) end
        W.schedule(x, y, z, M.quarry_period)
    end
    C.extensions.quarry.on_tick = function(ctx, x, y, z, r, on)
        if not on then return end
        local key = x .. "," .. y .. "," .. z
        local st = progress[key] or { n = 1, r = r }
        if st.r ~= r then st = { n = 1, r = r } end
        progress[key] = st
        local per = (2 * r + 1) ^ 2
        -- skip what needs no digging, up to a few hundred cells per tick
        for _ = 1, 400 do
            local cx, cy, cz = cell(x, y, z, r, st.n)
            if cy < M.min_y then return end                      -- the bottom: done
            local name = W.name(cx, cy, cz)
            if can_mine(name) and not W.has_data(cx, cy, cz) then
                local stacks = env.drops and env.drops(name) or { { item = name, count = 1 } }
                if #stacks > 0 and not deliver(x, y, z, stacks) then W.schedule(x, y, z, M.quarry_period * 2); return end   -- the containers are full: wait
                ctx.put(cx, cy, cz, "air", 0)
                st.n = st.n + 1
                W.schedule(x, y, z, M.quarry_period)
                return
            end
            st.n = st.n + 1
        end
        W.schedule(x, y, z, 1)                                   -- a long stretch of air: carry on next tick
    end
    C.extensions.quarry.on_use = function(ctx, x, y, z, r, on)
        local nr = next_in(M.radii, r)
        ctx.put(x, y, z, "copperflow:quarry_" .. nr .. "_" .. (on and "on" or "off"), W.meta(x, y, z))
        progress[x .. "," .. y .. "," .. z] = nil
        if env.say then env.say("Quarry radius: " .. nr .. " (" .. (2 * nr + 1) .. " x " .. (2 * nr + 1) .. ")") end
        return true
    end
    function M.quarry_progress(x, y, z) local p = progress[x .. "," .. y .. "," .. z]; return p and p.n or 0 end

    return M
end
