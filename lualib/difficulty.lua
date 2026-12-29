-- difficulty.lua - Peaceful, Easy, Normal and Hard for any game. Nothing happens until a game asks for it:
--
--   difficulty.enable({ default = "normal" })
--   difficulty.register_hostile({ "mygame:ghoul", "mygame:bat" })    -- or hostile = true in entities.register
--
-- From then on:
--   * the level is saved with the world and every player's game knows it
--   * entities.damage_player is scaled: none on Peaceful, about half on Easy, half as much again on Hard
--   * on Peaceful hostile mobs are removed and nothing of the "monster" spawn category appears
--   * the pause menu gets a "Difficulty: ..." button and the chat gets /difficulty (both for whoever runs the world)
--
-- difficulty.get() -> "peaceful" | "easy" | "normal" | "hard"      difficulty.set(id) -> true / false
-- difficulty.title([id])          difficulty.peaceful()            difficulty.at_least(id)
-- difficulty.value(key [, default])      a field of the current level's definition (your own: see register)
-- difficulty.damage(amount)              what a hit of that size becomes at this level
-- difficulty.register(id, def)           def = { title, order, hostiles = bool, damage = function(amount), ... }
--                                        (registering an existing id changes only the fields you give)
-- difficulty.lock(function() return "hard" end)    hold a level (nil = not held), e.g. for a hardcore mode
-- difficulty.on_change(function(id) end)
-- difficulty.choice([default])           the Create World choice (world_select.choices)
-- enable options: default, damage = false (scale it yourself), button = false, command = false

local M = {}
local floor = math.floor

local levels = {
    peaceful = { title = "Peaceful", order = 1, hostiles = false, text = "No monsters, and no harm from them",
                 damage = function() return 0 end },
    easy     = { title = "Easy", order = 2, hostiles = true, text = "Monsters hit softly",
                 damage = function(a) return math.min(a, floor(a / 2) + 1) end },
    normal   = { title = "Normal", order = 3, hostiles = true, text = "The standard game",
                 damage = function(a) return a end },
    hard     = { title = "Hard", order = 4, hostiles = true, text = "Monsters hit half as hard again",
                 damage = function(a) return a * 1.5 end },
}

local opts                                   -- set by enable
local chosen                                 -- set() before the world's storage has it
local hold                                   -- lock function
local listeners = {}
local hostile, wrapped = {}, {}
local button

local function authority() return not engine.is_authority or engine.is_authority() end

function M.register(id, def)
    local l = levels[id] or { order = 3, hostiles = true, damage = function(a) return a end }
    for k, v in pairs(def or {}) do l[k] = v end
    l.title = l.title or id
    levels[id] = l
end

function M.levels()                          -- ids, gentlest first
    local out = {}
    for id in pairs(levels) do out[#out + 1] = id end
    table.sort(out, function(a, b) return levels[a].order < levels[b].order end)
    return out
end

function M.enabled() return opts ~= nil end

function M.locked()
    local id = hold and hold()
    return id and levels[id] and id or nil
end

function M.get()
    local id = M.locked()
    if id then return id end
    if authority() then
        id = chosen or engine.get_storage("difficulty")
        if not levels[id] then id = engine.get_storage("world:difficulty") end
    else
        id = engine.get_shared and engine.get_shared("difficulty")
    end
    if levels[id] then return id end
    return opts and opts.default or "normal"
end

function M.title(id) return levels[id or M.get()].title end
function M.peaceful() return opts ~= nil and not levels[M.get()].hostiles end
function M.at_least(id) return levels[M.get()].order >= levels[id].order end
function M.value(key, default)
    local v = levels[M.get()][key]
    if v == nil then return default end
    return v
end
function M.damage(amount)
    if not opts or amount <= 0 then return amount end
    return floor(levels[M.get()].damage(amount) + 0.5)
end

function M.lock(fn) hold = fn end
function M.on_change(fn) listeners[#listeners + 1] = fn end

-- ---- spawning: the game's own settings, with no monsters on Peaceful ----
local spawning, spawn_calls = {}, entities and entities.set_spawning
local function apply_spawning()
    if not spawn_calls then return end
    local t, caps = {}, {}
    for k, v in pairs(spawning) do t[k] = v end
    for k, v in pairs(spawning.caps or {}) do caps[k] = v end
    if M.peaceful() then caps.monster = 0 end
    t.caps = caps
    spawn_calls(t)
end
if spawn_calls then
    function entities.set_spawning(settings)
        for k, v in pairs(settings) do spawning[k] = v end
        if opts then apply_spawning() else spawn_calls(settings) end
    end
end

local last
local function refresh()
    if not opts then return end
    local id = M.get()
    if button then
        button.label = "Difficulty: " .. levels[id].title
        button.disabled = not authority() or M.locked() ~= nil
    end
    if authority() and engine.set_shared and engine.get_shared("difficulty") ~= id then engine.set_shared("difficulty", id) end
    if id == last then return end
    last = id
    apply_spawning()
    for _, fn in ipairs(listeners) do fn(id) end
end

function M.set(id)
    if not levels[id] or not authority() or M.locked() then return false end
    chosen = id
    engine.set_storage("difficulty", id)
    refresh()
    return true
end

function M.cycle()
    local list, at = M.levels(), 1
    for i, id in ipairs(list) do if id == M.get() then at = i end end
    return M.set(list[at % #list + 1])
end

-- ---- hostile mobs ----
function M.register_hostile(names)
    if type(names) ~= "table" then names = { names } end
    for _, n in ipairs(names) do hostile[n] = true end
end
function M.is_hostile(name) return hostile[name] == true end

local function wrap_hostiles()               -- (done late, so it doesn't matter which mod registered first)
    for name in pairs(hostile) do
        local def = not wrapped[name] and entities._defs and entities._defs[name]
        if def then
            wrapped[name] = true
            local step = def.on_step
            def.on_step = function(self, ...)
                if M.peaceful() then self:remove() return end
                if step then return step(self, ...) end
            end
        end
    end
end

if entities and entities.register then
    local register = entities.register
    function entities.register(name, def, ...)
        if type(def) == "table" and def.hostile then hostile[name] = true end
        return register(name, def, ...)
    end
end

-- ---- damage ----
if entities and entities.damage_player then
    local hurt = entities.damage_player
    function entities.damage_player(name, amount, ...)
        if opts and opts.damage ~= false then
            amount = M.damage(amount)
            if amount <= 0 then return end
        end
        return hurt(name, amount, ...)
    end
end

-- ---- menus and chat ----
function M.choice(default)
    local list = {}
    for _, id in ipairs(M.levels()) do list[#list + 1] = { id = id, label = levels[id].title, text = levels[id].text } end
    return { id = "difficulty", label = "Difficulty", default = default or "normal", choices = list }
end

local function say(text, r, g, b) if chat and chat.send then chat.send(text, r or 1, g or 1, b or 1) end end

local function command(text)
    local word = text:match("^/?difficulty%s*(%a*)%s*$")
    if not word then return false end
    if word == "" then say("Difficulty: " .. M.title())
    elseif not levels[word:lower()] then say("Levels: " .. table.concat(M.levels(), ", "), 1, 0.6, 0.4)
    elseif M.set(word:lower()) then say("Difficulty set to " .. M.title())
    elseif M.locked() then say("The difficulty is locked to " .. M.title(), 1, 0.6, 0.4)
    else say("Only whoever runs the world can change the difficulty", 1, 0.6, 0.4) end
    return true
end

local since = 0
function M.enable(o)
    local first = not opts
    opts = o or {}
    if not first then return end
    if opts.button ~= false and pause_menu then
        pause_menu.extra = pause_menu.extra or {}
        button = { label = "Difficulty: " .. levels[opts.default or "normal"].title, action = function() M.cycle() end }
        table.insert(pause_menu.extra, button)
    end
    if events then
        events.on("update", function(e)
            wrap_hostiles()
            since = since + (e.dt or 0)
            if since < 0.25 then return end
            since = 0
            refresh()
        end)
    end
    if opts.command ~= false and chat and chat.register_command then
        chat.register_command("difficulty", "/difficulty [peaceful|easy|normal|hard]", "Show or change the difficulty")
        local previous = on_chat_command                -- (game mods loaded later chain to this one)
        function on_chat_command(text, ...)
            if command(text) then return true end
            if previous then return previous(text, ...) end
            return false
        end
    end
end

return M
