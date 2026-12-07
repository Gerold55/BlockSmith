-- riding.lua - sit on a mob and steer it: singleplayer, hosting, and joined players on a dedicated server or LAN host.
--
--   entities.register("mymod:horse", riding.apply({
--       hitbox = { 1.3, 1.9 }, model = "horse.geo.json",
--       -- your own on_step, on_right_click, on_death keep working
--   }, { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9, can_ride = function(self, player, held) return held == "" end }))
--
--   Right-click mounts. W/S forward/back, A/D sidestep, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.
--   riding.mount(self, player)  riding.dismount(self)  riding.rider(self) -> player name or nil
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

function riding.rider(self) return self.rider end

function riding.dismount(self)
    if not self.rider then return end
    local who = self.rider
    self.rider = nil
    local x, y, z = self:get_pos()
    freeze(who, false)
    put(who, x + 1.2, y + 0.3, z)
    emit("riding:dismount", { mob = self, player = who })
end

function riding.mount(self, player)
    if self.rider then return false end
    if not (engine.teleport_player or engine.set_player_position) then return false end
    self.rider = player
    self.mount_t = 0
    freeze(player, true)
    emit("riding:mount", { mob = self, player = player })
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
        if self.rider then riding.dismount(self) end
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
            if prev_step then return prev_step(self, dt) end
            return
        end
        self.mount_t = (self.mount_t or 0) + dt
        local inp = input(self.rider)
        if not inp then riding.dismount(self) return end      -- the rider left the game
        if self.mount_t > 0.5 and inp.sneak then riding.dismount(self) return end
        local yaw = inp.yaw or 0
        self:set_yaw(yaw)
        local fwd = (inp.forward and 1 or 0) - (inp.back and 0.4 or 0)
        local side = (inp.right and 1 or 0) - (inp.left and 1 or 0)
        local v = inp.sprint and sprint or speed
        local r = yaw * math.pi / 180
        local vx = math.cos(r) * fwd * v + (-math.sin(r)) * side * v * 0.6
        local vz = math.sin(r) * fwd * v + math.cos(r) * side * v * 0.6
        local _, vy = self:get_velocity()
        if inp.jump and self:is_on_ground() then vy = jump end
        self:set_velocity(vx, vy, vz)
        if o.animate then o.animate(self, fwd, side, inp.sprint and true or false) end
        local x, y, z = self:get_pos()
        put(self.rider, x, y + seat, z)
    end
    entdef.on_right_click = function(self, player, held)
        if prev_click then prev_click(self, player, held) end
        if self.rider then return end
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
        riding.dismount(self)
        if prev_death then return prev_death(self, ...) end
    end
    return entdef
end

_G.riding = riding
return riding
