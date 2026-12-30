-- SPDX-License-Identifier: LGPL-2.1-or-later
-- Copyright (c) 2026 Gerold55 - part of the BlockSmith engine (see LICENSE and COPYING.LESSER)
-- riding.lua - sit on a mob and steer it: singleplayer, hosting, and joined players on a dedicated server or LAN host.
--
--   entities.register("mymod:horse", riding.apply({
--       hitbox = { 1.3, 1.9 }, model = "horse.geo.json",
--       -- your own on_step, on_right_click, on_death keep working
--   }, { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9, can_ride = function(self, player, held) return held == "" end }))
--
--   Option control(self, rider, input, dt) -> input changes what steers it (input = player_input's table).
--   Right-click mounts. W/S forward/back, A/D sidestep, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.
--   speed / sprint_speed may be function(self) for mounts that differ; jumper(self, input, dt) -> upward speed or nil
--   replaces the plain jump (a charged leap, say).
--   Options: turn_rate = degrees/second makes A/D turn the vehicle like a boat (accel/decel set how fast it speeds up and slows down).
--   Options: pose = "chair" sits the rider (player_anim.sit) while riding; stands them up again on dismount.
--   riding.mount(self, player)  riding.dismount(self [, name])  riding.dismount_all(self)  riding.rider(self) -> player name or nil
--   Option seats = 2 (seat_spacing = 0.8): a second player right-clicks to sit behind the driver; riding.riders(self) lists everyone.
--   If the driver gets off, the passenger takes the controls.
--   Mods can listen: events.on("mymod:mounted", ...) is emitted as events.emit("riding:mount" / "riding:dismount", { mob = self, player = name }).
--
-- A saddle (optional): riding.apply(def, { saddle = "mymod:saddle" }) - the mob can only be ridden once saddled.
--   Right-click with the saddle item in hand to put it on (one is used up), right-click with an empty hand to get on.
--   riding.saddled(self) -> true/false    riding.set_saddle(self, true|false)  (false drops the saddle item if `drop_saddle` isn't false)
--   saddle_model / saddle_texture (optional): the look the mob gets while saddled (self:set_model); saddled mobs keep it after a reload.
--   events: "riding:saddle" { mob, player, on = true|false }
--
-- While you ride, your own movement is switched off (engine.set_player_physics with speed, jump and gravity 0), your keys still reach
-- the engine / server (engine.player_input) and steer the mob, and the mob puts you at its seat every step (engine.teleport_player).
-- A mob with the saddle rule: can_ride(self, player, held) -> true/false (default: empty hand).

local riding = {}
local breeding = rawget(_G, "breeding")

-- What the rider holds and where they look: engine.player_input works for the local player and for joined players
-- (the server reads their newest input). Older engines: the local keys only.
local function input(name)
    if engine.player_input then
        local i = engine.player_input(name)
        if i then return i end
        return nil
    end
    if not (ui and ui.is_key_down and ui.keys) then return nil end
    local function k(n) return ui.keys[n] and ui.is_key_down(ui.keys[n]) or false end
    return { forward = k("W"), back = k("S"), left = k("A"), right = k("D"), jump = k("SPACE"), sneak = k("LEFT_SHIFT"),
             sprint = k("LEFT_CONTROL"), yaw = engine.get_player_look and engine.get_player_look() or 0, pitch = 0 }
end

-- Holding the rider still: their own movement is switched off (speed, jump and gravity 0) and the mob puts them at the seat
-- every step. Their keys still reach the engine (and the server), which is what steers the mob.
local function freeze(name, on)
    if engine.set_player_physics then
        engine.set_player_physics(name, on and { speed = 0, jump = 0, gravity = 0 } or { speed = 1, jump = 1, gravity = 1 })
    elseif engine.set_player_controls then
        engine.set_player_controls{ move = not on, jump = not on, sprint = not on, sneak = not on }
    end
end

local function put(name, x, y, z)
    if engine.teleport_player then engine.teleport_player(name, x, y, z)
    elseif engine.set_player_position then engine.set_player_position(x, y, z) end
end

local function emit(name, fields)
    if rawget(_G, "events") and events.emit then pcall(events.emit, name, fields) end
end

riding._active = riding._active or {}      -- player name -> the mob they sit on
function riding.rider(self) return self.rider end

-- One person leaves their seat (standing up, un-freezing, putting them beside the vehicle).
local function leave(self, who, o)
    if riding._active[who] == self then riding._active[who] = nil end
    local x, y, z = self:get_pos()
    freeze(who, false)
    if o.pose and rawget(_G, "player_anim") and player_anim.stand then pcall(player_anim.stand) end   -- (the local player's own model)
    put(who, x + (o.step_off or 1.2), y + 0.3, z)
    emit("riding:dismount", { mob = self, player = who })
end

-- riding.dismount(self)       the driver gets off (a passenger, if there is one, takes over the controls)
-- riding.dismount(self, name) that one person gets off, driver or passenger
-- riding.dismount_all(self)   everybody off (the vehicle died, lost its saddle...)
function riding.dismount(self, who)
    who = who or self.rider
    if not who then return end
    local o = self._riding_opts or {}
    if who == self.rider then
        self.rider = nil
        leave(self, who, o)
        local nxt = self.passengers and table.remove(self.passengers, 1)
        if nxt then self.rider = nxt; self.mount_t = 0 end              -- the front seat is taken over
        return
    end
    for i, n in ipairs(self.passengers or {}) do
        if n == who then table.remove(self.passengers, i); leave(self, who, o); return end
    end
end
function riding.dismount_all(self)
    local o = self._riding_opts or {}
    local ps = self.passengers or {}
    self.passengers = {}
    for _, n in ipairs(ps) do leave(self, n, o) end
    if self.rider then local who = self.rider; self.rider = nil; leave(self, who, o) end
end

-- All the people on board: the driver first
function riding.riders(self)
    local t = {}
    if self.rider then t[1] = self.rider end
    for _, n in ipairs(self.passengers or {}) do t[#t + 1] = n end
    return t
end

-- A vehicle made with { seats = 2 } has one more seat: a second player right-clicks it to sit behind the driver.
local function free_seat(self)
    local o = self._riding_opts or {}
    return (o.seats or 1) > 1 + #(self.passengers or {})
end

function riding.mount(self, player)
    if not (engine.teleport_player or engine.set_player_position) then return false end
    if self.rider == player then return false end
    for _, n in ipairs(self.passengers or {}) do if n == player then return false end end
    local passenger = false
    if self.rider then
        if not free_seat(self) then return false end
        passenger = true
    end
    if passenger then
        self.passengers = self.passengers or {}
        self.passengers[#self.passengers + 1] = player
    else
        self.rider = player
        self.mount_t = 0
    end
    riding._active[player] = self
    freeze(player, true)
    local o = self._riding_opts or {}
    if o.pose and rawget(_G, "player_anim") and player_anim.sit then pcall(player_anim.sit, o.pose, true) end
    emit("riding:mount", { mob = self, player = player, passenger = passenger })
    return true
end

local function saddle_look(self, o, on)
    if not (o.saddle_model or o.saddle_texture) or not self.set_model then return end
    if on then self:set_model(o.saddle_model, o.saddle_texture) else self:set_model("", "") end
end

function riding.saddled(self) return type(self.data) == "table" and self.data.saddle == true end

function riding.set_saddle(self, on, player)
    local o = self._riding_opts or {}
    self.data = self.data or {}
    local was = riding.saddled(self)
    on = on and true or false
    if on == was then return false end
    self.data.saddle = on or nil
    saddle_look(self, o, on)
    if not on then
        riding.dismount_all(self)
        if o.saddle and o.drop_saddle ~= false and engine.drop_item then
            local x, y, z = self:get_pos()
            engine.drop_item(o.saddle, 1, x, y + 0.8, z)
        end
    end
    emit("riding:saddle", { mob = self, player = player, on = on })
    return true
end

function riding.apply(entdef, o)
    o = o or {}
    local prev_spawn = entdef.on_spawn
    entdef.on_spawn = function(self, ...)
        self._riding_opts = o
        local r
        if prev_spawn then r = prev_spawn(self, ...) end
        if o.saddle and riding.saddled(self) then saddle_look(self, o, true) end
        return r
    end
    local seat, speed, sprint, jump = o.seat_height or 1.3, o.speed or 6.5, o.sprint_speed or 11, o.jump or 9
    local prev_step, prev_click, prev_death = entdef.on_step, entdef.on_right_click, entdef.on_death
    entdef.on_step = function(self, dt)
        if not self.rider then
            if self._unpushed then self:set_pushable(true) self._unpushed = nil end
            if prev_step then return prev_step(self, dt) end
            return
        end
        self.mount_t = (self.mount_t or 0) + dt
        local inp = input(self.rider)
        if not inp then riding.dismount(self) return end      -- the rider left the game
        -- o.control(self, rider, inp) -> inp: a mod decides what steers (something held, a mount with a will of its own)
        if o.control then inp = o.control(self, self.rider, inp, dt) or inp end
        if self.mount_t > 0.5 and inp.sneak then riding.dismount(self) return end
        local yaw = inp.yaw or 0
        local fwd = (inp.forward and 1 or 0) - (inp.back and 0.4 or 0)
        local side = (inp.right and 1 or 0) - (inp.left and 1 or 0)
        local v = inp.sprint and sprint or speed
        if type(v) == "function" then v = v(self) end
        if o.turn_rate then
            -- boat-style steering: A/D turn the vehicle, W drives it along its heading, the camera stays free; speed eases up and down
            self._hyaw = self._hyaw or (self:get_yaw() or yaw)
            self._hyaw = self._hyaw + side * o.turn_rate * math.min(dt, 0.1) * (0.4 + 0.6 * math.min(1, math.abs(self._hv or 0) / math.max(v, 0.01) + 0.3))
            yaw = self._hyaw
            side = 0
            local want = fwd * v
            local cur = self._hv or 0
            local rate = (math.abs(want) > math.abs(cur) and (o.accel or 5) or (o.decel or 3)) * math.min(dt, 0.1)
            cur = cur + math.max(-rate, math.min(rate, want - cur))
            self._hv = cur
            fwd, v = 1, cur
        end
        if self.stop then self:stop() end     -- (its own wandering must not fight the rider's steering: the view shook)
        -- (the riders sit inside its box: without this, "players and mobs push apart" shoved it about every step)
        if self.set_pushable and not self._unpushed then self:set_pushable(false) self._unpushed = true end
        self:set_yaw(yaw)
        local r = yaw * math.pi / 180
        local vx = math.cos(r) * fwd * v + (-math.sin(r)) * side * v * 0.6
        local vz = math.sin(r) * fwd * v + math.cos(r) * side * v * 0.6
        local _, vy = self:get_velocity()
        if o.jumper then vy = o.jumper(self, inp, dt) or vy
        elseif inp.jump and self:is_on_ground() then vy = jump end
        self:set_velocity(vx, vy, vz)
        if o.animate then o.animate(self, fwd, side, inp.sprint and true or false) end
        local x, y, z = self:get_pos()
        local seats2 = (o.seats or 1) > 1
        -- seats: the driver sits a little forward, passengers behind them (o.seat_spacing blocks apart)
        local gap = o.seat_spacing or 0.8
        local n = 1 + #(self.passengers or {})
        local function seat_at(i)
            local f = seats2 and ((n - 1) * gap / 2 - (i - 1) * gap) or 0
            return x + math.cos(r) * f, z + math.sin(r) * f
        end
        local sx, sz = seat_at(1)
        put(self.rider, sx, y + seat, sz)
        for i = #(self.passengers or {}), 1, -1 do
            local who = self.passengers[i]
            local pin = input(who)
            self._pass_t = self._pass_t or {}
            self._pass_t[who] = (self._pass_t[who] or 0) + dt
            if not pin or (self._pass_t[who] > 0.5 and pin.sneak) then
                self._pass_t[who] = nil
                riding.dismount(self, who)
            else
                local px, pz = seat_at(i + 1)
                put(who, px, y + seat, pz)
            end
        end
    end
    entdef.on_right_click = function(self, player, held)
        if prev_click then prev_click(self, player, held) end
        if self.rider then
            -- a second seat: sit behind the driver
            if free_seat(self) and (not o.can_ride or o.can_ride(self, player, held)) then riding.mount(self, player) end
            return
        end
        if o.saddle then
            if not riding.saddled(self) then
                if held == o.saddle and not (self.data and self.data.baby) and breeding and breeding.consume(player, held) then
                    riding.set_saddle(self, true, player)
                end
                return
            end
        end
        local ok
        if o.can_ride then ok = o.can_ride(self, player, held) else ok = (held == "" or held == nil) end
        if ok then riding.mount(self, player) end
    end
    entdef.on_death = function(self, ...)
        riding.dismount_all(self)
        if prev_death then return prev_death(self, ...) end
    end
    return entdef
end

_G.riding = riding


-- Leaving the game while riding must not leave the player frozen and seated: a mob's rider is not saved, so after you come back
-- nothing would ever let you go. On leaving we dismount; on joining we make sure nobody is held by a ride that no longer exists.
local function reset_rider(name)
    local mob = riding._active[name]
    if mob then pcall(riding.dismount, mob, name) end
    riding._active[name] = nil
end
local function release(name)
    if riding._active[name] then return end
    freeze(name, false)
    if rawget(_G, "player_anim") and player_anim.stand and (not engine.get_player_name or engine.get_player_name() == name) then pcall(player_anim.stand) end
end
local previous_leave = rawget(_G, "on_player_leave")
function on_player_leave(name, ...)
    reset_rider(name)
    if previous_leave then return previous_leave(name, ...) end
end
local previous_join = rawget(_G, "on_player_join")
function on_player_join(name, ...)
    if previous_join then previous_join(name, ...) end
    release(name)
end

-- Quitting to the title screen runs no leave hook, so watch for it: out of the game = nobody rides any more; and a vehicle pose with
-- no vehicle under it (left over from a saved or reloaded game) is dropped.
local VEHICLE_POSES = { sit_cart = true, sit_oars = true, sit_paddle = true }
local watch_t = 0
if rawget(_G, "events") and events.on then
    events.on("update", function(e)
        watch_t = watch_t + (e.dt or 0)
        if watch_t < 0.5 then return end
        watch_t = 0
        -- (a dedicated server has no title screen, and is_in_game says nothing there: it is always in its world)
        if engine.is_in_game and not engine.is_in_game() and not (engine.is_server and engine.is_server()) then
            for name, mob in pairs(riding._active) do
                riding._active[name] = nil
                pcall(function() mob.rider = nil; mob.passengers = {} end)
                pcall(freeze, name, false)
            end
            if rawget(_G, "player_anim") and VEHICLE_POSES[player_anim.get_pose and player_anim.get_pose() or ""] then pcall(player_anim.stand) end
            return
        end
        local me = engine.get_player_name and engine.get_player_name()
        if me and not riding._active[me] and rawget(_G, "player_anim") and player_anim.get_pose
           and VEHICLE_POSES[player_anim.get_pose() or ""] then
            pcall(player_anim.stand)
            pcall(freeze, me, false)
        end
    end)
end

return riding
