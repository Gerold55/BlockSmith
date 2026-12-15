-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- copperflow/logistics.lua - Copperflow's own hopper, dropper and dispenser: the FUNNEL, the DROPPER and the DISPENSER.
-- Like machines.lua they use ONLY the public part API (C.register_kind) and the capabilities library, so they are also a worked example.
--
--   return function(C, env)  registers the kinds. `env` is what they need from the world (all but W and cap are optional):
--     env.W, env.cap        the same adapter the core uses; the capabilities library (item containers)
--     env.swap(x, y, z, name [, meta])   change the block's name and keep what is inside it (containers.swap); default W.set
--     env.pickup(x, y, z, fn)     dropped items lying in the cell (x, y, z): fn(name, count, meta) -> true to take that stack (it is removed)
--     env.eject(name, x, y, z, vx, vy, vz)   drop one item into the world there, with that speed
--     env.can_place(name)    true when the dispenser may put that item down as a block
--     env.sneaking(who)      true when that player is sneaking (sneak + empty hand turns the machine)
--     env.say(text)          a short message for the player
--     env.random(n)          a whole number 1..n (default math.random)
--   and returns M, the settings and registries of the machines.
--
-- WHAT EACH ONE DOES (the player guide is docs/guides/copperflow.md):
--   Funnel      copperflow:funnel_open / funnel_shut (spout down) and funnel_side_open / funnel_side_shut (spout to one side, meta = the
--               way the player looked: the spout points away from them). It holds 9 stacks. Every M.funnel_period ticks it moves ONE item:
--               first from itself into the container its spout points at, then from the container above it (or a dropped item lying
--               there) into itself. A signal locks it ("shut"): nothing moves, like a hopper. Sneak + empty hand: down -> side -> turn -> ...
--   Dropper     copperflow:dropper_off / dropper_on, meta 0-3 = looks toward the player who placed it, 4 up, 5 down (rotation facing_all).
--               A signal that turns on pushes ONE item (a random slot) out of its front: into the container there, or onto the ground
--               when the cell is free. It fires once per signal (the "on" name remembers it, also across a save).
--   Dispenser   copperflow:dispenser_off / dispenser_on: a dropper that USES the item when it can. A block item is put down in the cell
--               in front; anything else falls back to dropping. Add your own with  M.behave["mymod:thing"] = function(info) ... end
--               (info = { x, y, z, tx, ty, tz, dx, dy, dz, name, stack, put = function(name, meta), take = function() }: do it and return true).
--   Sneak + empty hand on a dropper / dispenser turns it through the six directions.
return function(C, env)
    local W, cap = env.W, env.cap
    local M = { funnel_period = 4, idle_period = 8, slots = 9, behave = {}, place_blocks = true }
    local FACE = { [0] = { 0, -1 }, [1] = { 1, 0 }, [2] = { 0, 1 }, [3] = { -1, 0 } }      -- meta -> dx, dz  (what C.DIR / the sorter use)
    local SIDE_NAME = { [0] = "north", [1] = "east", [2] = "south", [3] = "west" }
    local OPP = { north = "south", south = "north", east = "west", west = "east", up = "down", down = "up" }
    local function powered(ctx, x, y, z) return ctx.input(x, y, z) > 0 end
    local function swap(x, y, z, name, meta)
        -- (the facing is the block's meta and a swap to another name resets it: always carry it over, or a machine that switches on or
        -- off turns to face north and fires/pours the wrong way)
        if meta == nil then meta = W.meta(x, y, z) end
        if env.swap then env.swap(x, y, z, name, meta) else W.set(x, y, z, name, meta) end
    end
    local function handler(x, y, z, side) return cap and cap.get({ x = x, y = y, z = z }, "item", side) or nil end

    C.register_kind("funnel", { match = function(rest)
        if rest == "funnel_open" then return 0, true elseif rest == "funnel_shut" then return 0, false
        elseif rest == "funnel_side_open" then return 1, true elseif rest == "funnel_side_shut" then return 1, false end
    end })
    C.register_kind("dropper", { match = function(rest) if rest == "dropper_off" then return 0, false elseif rest == "dropper_on" then return 0, true end end })
    C.register_kind("dispenser", { match = function(rest) if rest == "dispenser_off" then return 0, false elseif rest == "dispenser_on" then return 0, true end end })

    -- ---- moving one item -----------------------------------------------------------------------------------------------------
    -- one item from `src` into `dst` (both item handlers); true when it moved. Never loses an item: it is only taken when it fits.
    local function move_one(src, dst)
        for slot = 1, src.size() do
            local s = src.get(slot)
            if s and s.count > 0 then
                local one = { name = s.name, count = 1, meta = s.meta }
                if dst.insert(one, true) == 0 then
                    local got = src.extract(slot, 1)
                    if got then
                        local left = dst.insert(got)
                        if left > 0 then src.insert({ name = got.name, count = left, meta = got.meta }) end     -- (cannot happen after the check)
                        return left == 0
                    end
                end
            end
        end
        return false
    end
    M.move_one = move_one

    -- ---- the funnel ----------------------------------------------------------------------------------------------------------
    -- where the spout points: dx, dy, dz and the side of the target it touches
    local function spout(x, y, z, number)
        if number == 0 then return 0, -1, 0, "up" end
        local d = (W.meta(x, y, z) % 4 + 2) % 4
        return FACE[d][1], 0, FACE[d][2], OPP[SIDE_NAME[d]]
    end
    M.spout = spout
    local function funnel_cycle(x, y, z, number)
        local own = handler(x, y, z)
        local moved = false
        if own then
            local dx, dy, dz, side = spout(x, y, z, number)
            local target = handler(x + dx, y + dy, z + dz, side)
            if target and move_one(own, target) then moved = true end
            local above = handler(x, y + 1, z, "down")
            if above then
                if move_one(above, own) then moved = true end
            elseif env.pickup and not moved then
                env.pickup(x, y + 1, z, function(name, count, meta)
                    if own.insert({ name = name, count = count, meta = meta }, true) > 0 then return false end
                    own.insert({ name = name, count = count, meta = meta })
                    moved = true
                    return true
                end)
            end
        end
        return moved
    end
    M.funnel_cycle = funnel_cycle
    local function funnel_name(number, open) return "copperflow:funnel" .. (number == 1 and "_side" or "") .. (open and "_open" or "_shut") end
    C.extensions.funnel.on_change = function(ctx, x, y, z, info, number, on)
        local want = not powered(ctx, x, y, z)
        if want ~= on then swap(x, y, z, funnel_name(number, want)) end
        W.schedule(x, y, z, M.funnel_period)
    end
    C.extensions.funnel.on_tick = function(ctx, x, y, z, number, on)
        if not on then return end
        W.schedule(x, y, z, funnel_cycle(x, y, z, number) and M.funnel_period or M.idle_period)
    end
    C.extensions.funnel.on_use = function(ctx, x, y, z, number, on, held, who)
        if held or not (env.sneaking and env.sneaking(who)) then return false end            -- an ordinary click opens it
        local m = W.meta(x, y, z) % 4
        if number == 0 then swap(x, y, z, funnel_name(1, on), 0); if env.say then env.say("Funnel: spout to the side") end
        elseif m < 3 then swap(x, y, z, funnel_name(1, on), m + 1); if env.say then env.say("Funnel: turned") end
        else swap(x, y, z, funnel_name(0, on), 0); if env.say then env.say("Funnel: spout down") end end
        return true
    end

    -- ---- dropper and dispenser ----------------------------------------------------------------------------------------------
    -- the direction the front points: meta 0-3 as the sorter, 4 up, 5 down
    local function front(x, y, z)
        local m = W.meta(x, y, z)
        if m == 4 then return 0, 1, 0, "down" elseif m == 5 then return 0, -1, 0, "up" end
        local d = m % 4
        return FACE[d][1], 0, FACE[d][2], OPP[SIDE_NAME[d]]
    end
    M.front = front
    local function pick_slot(own)
        local filled = {}
        for slot = 1, own.size() do local s = own.get(slot); if s and s.count > 0 then filled[#filled + 1] = slot end end
        if #filled == 0 then return nil end
        return filled[(env.random or math.random)(#filled)]
    end
    local function fire(kind, x, y, z)
        local own = handler(x, y, z)
        if not own then return false end
        local slot = pick_slot(own)
        if not slot then return false end
        local stack = own.get(slot)
        local dx, dy, dz, side = front(x, y, z)
        local tx, ty, tz = x + dx, y + dy, z + dz
        local function take() return own.extract(slot, 1) end
        if kind == "dispenser" then
            local b = M.behave[stack.name]
            local info = { x = x, y = y, z = z, tx = tx, ty = ty, tz = tz, dx = dx, dy = dy, dz = dz, name = stack.name, stack = stack, take = take,
                           put = function(name, meta) swap(tx, ty, tz, name, meta or 0) end }
            if b and b(info) then return true end
            if M.place_blocks and not b and W.replaceable(tx, ty, tz) and env.can_place and env.can_place(stack.name) then
                if take() then W.set(tx, ty, tz, stack.name, 0); return true end
            end
        end
        local target = handler(tx, ty, tz, side)
        if target then return move_one(own, target) end                -- into the container in front (nothing happens when it is full)
        if env.eject and (W.replaceable(tx, ty, tz) or not W.opaque(tx, ty, tz)) then
            local got = take()
            if got then env.eject(got.name, x + 0.5 + dx * 0.7, y + 0.5 + dy * 0.7, z + 0.5 + dz * 0.7, dx * 3.5, dy * 3.5 + (dy == 0 and 1.2 or 0), dz * 3.5); return true end
        end
        return false
    end
    M.fire = fire
    for _, kind in ipairs({ "dropper", "dispenser" }) do
        local ext = C.extensions[kind]
        ext.on_change = function(ctx, x, y, z, info, number, on)
            local want = powered(ctx, x, y, z)
            if want == on then return end
            swap(x, y, z, "copperflow:" .. kind .. (want and "_on" or "_off"))
            if want then W.schedule(x, y, z, 2) end                      -- fire a moment later, once
        end
        ext.on_tick = function(ctx, x, y, z, number, on)
            if on then fire(kind, x, y, z) end
        end
        ext.on_use = function(ctx, x, y, z, number, on, held, who)
            if held or not (env.sneaking and env.sneaking(who)) then return false end
            local m = (W.meta(x, y, z) + 1) % 6
            swap(x, y, z, W.name(x, y, z), m)
            if env.say then env.say(({ [0] = "north", "east", "south", "west", "up", "down" })[m] and ("Facing: " .. ({ [0] = "north", "east", "south", "west", "up", "down" })[m]) or "") end
            return true
        end
    end
    return M
end
