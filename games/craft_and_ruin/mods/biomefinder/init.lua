-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Biome Finder
--   /biome                  the biome you stand in (and the climate numbers)
--   /biomes                 every biome name you can search for
--   /findbiome <name>       searches outward in a spiral and reports where the nearest one is; the HUD then shows an
--                           arrow and the distance until you get there (or /findbiome stop)
--   /findbiome <name> tp    the same, then takes you there (operators / single player only)
--   /biomehud on|off        the small "Biome: forest" line at the top of the screen
-- For other mods:
--   biomefinder.find(name, x, z, opts) -> a search object; call :step(budget) until it is done (see below)
--   biomefinder.find_now(name, x, z, opts) -> x, z, distance   (searches in one go; for tests/commands that can wait)
--   biomefinder.names()    -> sorted list of biome names;  biomefinder.resolve("deep ocean") -> "deep_ocean"
-- Searching reads get_biome (a cheap climate lookup, no chunks are generated). The search is spread over several frames
-- (opts.per_step probes each), so a big search never freezes the game. opts: step (spacing, 24), radius (max, 6000).
biomefinder = biomefinder or {}
local floor, sqrt, abs = math.floor, math.sqrt, math.abs

local NAMES = { "plains", "forest", "birch_forest", "dark_forest", "flower_forest", "taiga", "snowy_plains", "snowy_taiga",
    "windswept_hills", "meadow", "snowy_grove", "mountains", "savanna", "desert", "badlands", "jungle", "swamp",
    "basalt_hills", "sulfur_flats", "beach", "river", "frozen_river", "ocean", "deep_ocean", "cold_ocean", "warm_ocean", "frozen_ocean" }
local known = {}
for _, n in ipairs(NAMES) do known[n] = true end
function biomefinder.register_name(n) if not known[n] then known[n] = true; NAMES[#NAMES + 1] = n end end   -- for biomes other mods add
function biomefinder.names() local t = {}; for _, n in ipairs(NAMES) do t[#t + 1] = n end; table.sort(t); return t end

-- "Deep Ocean", "deep ocean", "deep-ocean" -> "deep_ocean"; a unique prefix works too ("sav" -> savanna)
function biomefinder.resolve(text)
    local s = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("[%s%-]+", "_")
    if known[s] then return s end
    local hit, n = nil, 0
    for _, name in ipairs(NAMES) do if name:sub(1, #s) == s and #s > 0 then hit = name; n = n + 1 end end
    if n == 1 then return hit end
    return nil, n
end

-- A spiral of square rings around the start: ring r holds the points at Chebyshev distance r*step.
-- Every ring is walked fully, so the first hit of the closest ring is within one step of the nearest.
local Search = {}; Search.__index = Search
function biomefinder.find(name, x, z, opts)
    opts = opts or {}
    return setmetatable({ name = name, cx = floor(x), cz = floor(z), spacing = opts.step or 24, max = opts.radius or 6000,
        ring = 0, i = 0, done = false, probes = 0, best = nil, per_step = opts.per_step or 300 }, Search)
end
local function ring_point(s, r, i)
    -- the i-th point (0-based) of ring r (r >= 1): 8r points around the square
    local side = 2 * r
    local k, t = floor(i / side), i % side
    local d = s.spacing
    if k == 0 then return s.cx - r * d + t * d, s.cz - r * d end          -- top edge, going +x
    if k == 1 then return s.cx + r * d, s.cz - r * d + t * d end          -- right edge, going +z
    if k == 2 then return s.cx + r * d - t * d, s.cz + r * d end          -- bottom edge, going -x
    return s.cx - r * d, s.cz + r * d - t * d                             -- left edge, going -z
end
function Search:step(budget)
    budget = budget or self.per_step
    while budget > 0 and not self.done do
        if self.ring == 0 then
            self.probes = self.probes + 1; budget = budget - 1
            if get_biome(self.cx, self.cz) == self.name then self.best = { self.cx, self.cz }; self.done = true end
            self.ring = 1; self.i = 0
        else
            local count = 8 * self.ring
            while self.i < count and budget > 0 do
                local px, pz = ring_point(self, self.ring, self.i)
                self.i = self.i + 1; self.probes = self.probes + 1; budget = budget - 1
                if get_biome(px, pz) == self.name then
                    local d = sqrt((px - self.cx) ^ 2 + (pz - self.cz) ^ 2)
                    if not self.best or d < self.best.d then self.best = { px, pz, d = d } end
                end
            end
            if self.i >= count then
                if self.best then self.done = true                              -- the ring is finished: the best of it wins
                else
                    self.ring = self.ring + 1; self.i = 0
                    if self.ring * self.spacing > self.max then self.done = true end
                end
            end
        end
    end
    return self.done
end
function Search:result()
    if not self.best then return nil end
    local x, z = self.best[1], self.best[2]
    return x, z, sqrt((x - self.cx) ^ 2 + (z - self.cz) ^ 2)
end
function biomefinder.find_now(name, x, z, opts)
    local s = biomefinder.find(name, x, z, opts)
    while not s:step(5000) do end
    return s:result()
end

-- compass text: "NE" etc. from the player's position to a target. yaw 0 looks +x, 90 looks +z.
local DIRS = { "east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east" }
function biomefinder.direction(dx, dz)
    local a = math.deg(math.atan(dz, dx)) % 360
    return DIRS[floor(a / 45 + 0.5) % 8 + 1]
end
-- the angle to turn (degrees, -180..180, positive = to the right) to face the target, given the look yaw
function biomefinder.turn(dx, dz, yaw)
    local d = (math.deg(math.atan(dz, dx)) - (yaw or 0) + 540) % 360 - 180
    return d
end

-- A survey: the nearest spot of EVERY biome around a point, found on a square grid (used by the Biome Compass).
--   local sv = biomefinder.survey(x, z, { radius = 480, step = 32 });  while not sv:step(300) do ... end
--   sv:result() -> list of { name=, x=, z=, d= } nearest first (each biome once)
local Survey = {}; Survey.__index = Survey
function biomefinder.survey(x, z, opts)
    opts = opts or {}
    local step = opts.step or 32
    local n = math.ceil((opts.radius or 480) / step)
    return setmetatable({ cx = floor(x), cz = floor(z), spacing = step, n = n, i = -n, j = -n, best = {}, done = false,
                          radius = n * step }, Survey)
end
function Survey:step(budget)
    budget = budget or 300
    while budget > 0 and not self.done do
        local px, pz = self.cx + self.i * self.spacing, self.cz + self.j * self.spacing
        local name = get_biome(px, pz)
        if name then
            local d = sqrt((px - self.cx) ^ 2 + (pz - self.cz) ^ 2)
            local b = self.best[name]
            if not b or d < b.d then self.best[name] = { name = name, x = px, z = pz, d = d } end
        end
        budget = budget - 1
        self.j = self.j + 1
        if self.j > self.n then self.j = -self.n; self.i = self.i + 1; if self.i > self.n then self.done = true end end
    end
    return self.done
end
function Survey:result()
    local t = {}
    for _, b in pairs(self.best) do t[#t + 1] = b end
    table.sort(t, function(a, b) if a.d ~= b.d then return a.d < b.d end return a.name < b.name end)
    return t
end

-- ------------------------------------------------------------------ the game side
if not (chat and chat.register_command and events and events.on and engine and engine.get_player_position) then return end
chat.register_command("biome", "/biome", "Which biome you are in")
chat.register_command("biomes", "/biomes", "List the biomes /findbiome knows")
chat.register_command("findbiome", "/findbiome <biome> [tp] | stop", "Find the nearest biome of a kind and point to it")
chat.register_command("biomehud", "/biomehud on|off", "Show the biome name at the top of the screen")

biomefinder.target = nil      -- { name=, x=, z= } while an arrow is showing
local searching = nil          -- { search=, name=, tp=, say= }
local hud_on = false      -- the biome name line at the top of the screen is OFF by default; /biomehud on turns it on

local function title(n) return (n:gsub("_", " ")) end
local function say_to(e) return e.reply or function(t) chat.send(t, 0.8, 0.95, 0.8) end end

events.on("chat_command", function(e)
    local text = e.text or ""
    local cmd, rest = text:match("^(%S+)%s*(.*)$")
    if cmd ~= "biome" and cmd ~= "biomes" and cmd ~= "findbiome" and cmd ~= "biomehud" then return false end
    local say = say_to(e)
    local px, py, pz = engine.get_player_position()
    if not px then return true end
    if cmd == "biome" then
        local b = get_biome(floor(px), floor(pz))
        local msg = "You are in: " .. title(b) .. string.format("  (x %d, z %d)", floor(px), floor(pz))
        if get_biome_parameters then
            local c, t, h = get_biome_parameters(floor(px), floor(pz))
            if c then msg = msg .. string.format("  continental %.2f, temperature %.2f, humidity %.2f", c, t or 0, h or 0) end
        end
        say(msg); return true
    elseif cmd == "biomes" then
        local t = {}; for _, n in ipairs(biomefinder.names()) do t[#t + 1] = n end
        say("Biomes: " .. table.concat(t, ", ")); return true
    elseif cmd == "biomehud" then
        hud_on = rest:lower() ~= "off"; say("Biome line " .. (hud_on and "on" or "off")); return true
    end
    -- findbiome
    local arg = rest:lower()
    if arg == "" then say("Usage: /findbiome <biome> [tp]  -  /biomes lists the names"); return true end
    if arg == "stop" then biomefinder.target = nil; searching = nil; say("Stopped"); return true end
    local tp = false
    if arg:match("%s+tp$") then tp = true; arg = arg:gsub("%s+tp$", "") end
    local name, count = biomefinder.resolve(arg)
    if not name then
        say(count and count > 1 and ("'" .. arg .. "' matches several biomes; /biomes lists them") or ("Unknown biome '" .. arg .. "'. /biomes lists them"))
        return true
    end
    if tp and e.is_operator == false then say("Only operators can teleport"); return true end
    if get_biome(floor(px), floor(pz)) == name then say("You are already in " .. title(name)); return true end
    searching = { search = biomefinder.find(name, px, pz), name = name, tp = tp, say = say }
    say("Searching for " .. title(name) .. "...")
    return true
end)

local function finish(job)
    local x, z, d = job.search:result()
    if not x then
        job.say("No " .. title(job.name) .. " within " .. job.search.max .. " blocks"); return
    end
    local px, _, pz = engine.get_player_position()
    biomefinder.target = { name = job.name, x = x, z = z }
    job.say(string.format("Nearest %s: x %d, z %d  (%d blocks %s)", title(job.name), x, z, floor(d + 0.5), biomefinder.direction(x - px, z - pz)))
    if job.tp and engine.set_player_position then
        local y = get_surface_height and get_surface_height(x, z) or 80
        engine.set_player_position(x + 0.5, math.max(y, terrain and terrain.SEA or 62) + 2, z + 0.5)
        job.say("Teleported")
    end
end

events.on("update", function(e)
    if not searching then return end
    local job = searching
    if job.search:step() then searching = nil; finish(job) end
end)

events.on("render_hud", function(e)
    if not (ui and ui.draw_text and e and e.W) then return end
    local px, _, pz = engine.get_player_position()
    if not px then return end
    local scale = 2
    if hud_on then
        local label = title(get_biome(floor(px), floor(pz)))
        local tw = ui.text_width and ui.text_width(label, scale) or #label * 6 * scale
        ui.draw_text(label, (e.W - tw) / 2 + 1, 9, scale, 0, 0, 0, 1)
        ui.draw_text(label, (e.W - tw) / 2, 8, scale, 0.95, 0.95, 0.85, 1)
    end
    local t = biomefinder.target
    if t then
        local dx, dz = t.x - px, t.z - pz
        local d = sqrt(dx * dx + dz * dz)
        if d < 12 then biomefinder.target = nil; return end
        local yaw = engine.get_player_look and engine.get_player_look() or 0
        local turn = biomefinder.turn(dx, dz, yaw)
        local arrow = abs(turn) < 20 and "^" or (turn > 0 and (abs(turn) > 135 and "v>" or ">") or (abs(turn) > 135 and "<v" or "<"))
        local label = string.format("%s %s  %d m", arrow, title(t.name), floor(d))
        local tw = ui.text_width and ui.text_width(label, scale) or #label * 6 * scale
        ui.draw_text(label, (e.W - tw) / 2 + 1, 9 + 10 * scale + 1, scale, 0, 0, 0, 1)
        ui.draw_text(label, (e.W - tw) / 2, 8 + 10 * scale, scale, 1, 0.85, 0.3, 1)
    end
end)

-- the Biome Compass item and its dial
if g_CurrentModPath then
    local ok, err = pcall(dofile, g_CurrentModPath .. "/compass.lua")
    if not ok then print("[BiomeFinder] compass.lua failed: " .. tostring(err)) end
end
