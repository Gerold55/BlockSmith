-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Capes: a sheet hanging from the player's shoulders, seen by everybody, in the colour and layered patterns of a banner. See init.lua.
--
--   banners.cape.wear(base [, layers])    put it on (this game's player). layers = { {pattern, colour}, ... } (up to B.MAX_LAYERS)
--   banners.cape.off()                    take it off                      banners.cape.worn() -> base, layers (or nil)
--   banners.cape.base_name(base), banners.cape.layer_name(pattern, colour, n)   -> the accessories' names (layer n)
-- A cape is one accessory for the cloth (slot "cape") and one per layer (slots "cape_l1" .. "cape_l6", each a slightly bigger copy of the
-- sheet wearing a transparent picture), all registered at load so another player's game can draw them too (they need this mod, like every
-- accessory). A dedicated server has no models and only passes the choice on.
local B = banners
local K = {}
B.cape = K
local accessories = rawget(_G, "accessories") or select(2, pcall(require, "accessories"))
if type(accessories) ~= "table" then accessories = nil end

function K.base_name(base) return "banners:cape_" .. base end
function K.layer_name(pattern, colour, i) return string.format("banners:cl%d_%s_%s", i or 1, pattern, colour) end
local function slot_of(i) return "cape_l" .. i end

local function register_all()
    if not (accessories and accessories.available()) then return 0 end
    local n = 0
    local cloth = engine.load_model("cape.geo.json", "banner_white_plain.png")
    if not (cloth and (not cloth.is_loaded or cloth:is_loaded())) then print("[Banners] cape.geo.json did not load: no capes") return 0 end
    for _, base in ipairs(B.colours) do
        accessories.register{ name = K.base_name(base), slot = "cape", anchor = "cape", model = cloth, texture = B.texture(base), description = B.title(base) .. " cape" }
        n = n + 1
    end
    for i = 1, B.MAX_LAYERS do
        local model = engine.load_model("cape_layer_" .. i .. ".geo.json", "banner_layer_stripe_bottom_white.png")
        if model and (not model.is_loaded or model:is_loaded()) then
            for _, p in ipairs(B.patterns) do
                for _, c in ipairs(B.colours) do
                    accessories.register{ name = K.layer_name(p, c, i), slot = slot_of(i), anchor = "cape", model = model,
                                          texture = B.layer_texture(p, c), description = B.title(c) .. " " .. p:gsub("_", " ") .. " (cape layer " .. i .. ")" }
                    n = n + 1
                end
            end
        end
    end
    return n
end
K.count = register_all()

-- ---- wearing ----------------------------------------------------------------------------------------------------------------------------
function K.wear(base, layers)
    if not B.valid_colour(base) then return false, "no such colour" end
    if not (accessories and accessories.available()) then return false, "capes are drawn by the game, not by a server" end
    accessories.choose("cape", K.base_name(base))
    local worn = 0
    for i = 1, B.MAX_LAYERS do
        local l = layers and layers[i]
        if l and B.valid_pattern(l[1]) and B.valid_colour(l[2]) then
            accessories.choose(slot_of(i), K.layer_name(l[1], l[2], i)); worn = i
        else
            accessories.choose(slot_of(i), nil); accessories.remove(slot_of(i))
        end
    end
    return true
end
function K.off()
    if not (accessories and accessories.available()) then return false end
    accessories.choose("cape", nil); accessories.remove("cape")
    for i = 1, B.MAX_LAYERS do accessories.choose(slot_of(i), nil); accessories.remove(slot_of(i)) end
    return true
end
function K.worn()
    local n = accessories and accessories.worn and accessories.worn("cape")
    local base = n and n:match("^banners:cape_(.+)$")
    if not base then return nil end
    local layers = {}
    for i = 1, B.MAX_LAYERS do
        local w = accessories.worn(slot_of(i))
        local rest = w and w:match("^banners:cl%d_(.+)$")
        if rest then
            for _, c in ipairs(B.colours) do                        -- (pattern and colour names both hold "_", so match known colours)
                local p = rest:match("^(.+)_" .. c .. "$")
                if p and B.valid_pattern(p) then layers[#layers + 1] = { p, c } break end
            end
        end
    end
    return base, layers
end

-- ---- the /cape command -------------------------------------------------------------------------------------------------------------------
local function words(text) local a = {}; for w in tostring(text or ""):gmatch("%S+") do a[#a + 1] = w end return a end
local function describe(base, layers)
    local t = {}
    for _, l in ipairs(layers or {}) do t[#t + 1] = B.title(l[2]) .. " " .. l[1]:gsub("_", " ") end
    return B.title(base) .. " cape" .. (#t > 0 and (" with " .. table.concat(t, ", ")) or "")
end
local function encode(base, layers)
    local t = {}
    for _, l in ipairs(layers or {}) do t[#t + 1] = l[1] .. ":" .. l[2] end
    return base .. "|" .. table.concat(t, ",")
end
local function decode(text)
    local base, rest = tostring(text):match("^([%w_]+)|(.*)$")
    if not base then return nil end
    local layers = {}
    for p, c in rest:gmatch("([%w_]+):([%w_]+)") do layers[#layers + 1] = { p, c } end
    return base, layers
end

-- the banner entity (the cloth, standing or on a wall, or a piece of one) nearest to a position, within `range`
local function nearest_banner(x, y, z, range)
    if not (entities and entities.in_radius) then return nil end
    local best, bd
    for _, kind in ipairs({ B.KINDS.standing, B.KINDS.wall }) do
        for _, e in ipairs(entities.in_radius(x, y, z, range, kind)) do
            local ex, ey, ez = e:get_pos()
            local d = (ex - x) ^ 2 + (ey - y) ^ 2 + (ez - z) ^ 2
            if not bd or d < bd then best, bd = e, d end
        end
    end
    return best
end

-- Choose a design for `player`: here when this game draws the cape, otherwise tell that player's game (server_message below)
local function apply(player, base, layers)
    local me = engine.get_player_name and engine.get_player_name()
    if accessories and accessories.available() and (player == nil or player == me) then return K.wear(base, layers) end
    if engine.send_to_player and player then engine.send_to_player(player, "banners:cape", encode(base, layers)) return true end
    return false, "no way to reach that player"
end
events.on("server_message", function(e)
    if e.channel ~= "banners:cape" then return end
    if tostring(e.data) == "off" then K.off() return end
    local base, layers = decode(e.data)
    if base then K.wear(base, layers) end
end)

-- what an old-style /cape <colour> <crest> <crest colour> meant, in patterns
local OLD = { stripe = "stripe_center", band = "stripe_middle", disc = "circle", diamond = "rhombus" }
local USAGE = "/cape <colour>   /cape add <pattern> <colour>   /cape undo   /cape from (the banner nearest to you)   /cape off   /cape list"
if chat and chat.register_command and events and events.on then
    chat.register_command("cape", "/cape <colour> | add <pattern> <colour> | undo | from | off | list", "Wear a cape in a banner's colour and patterns")
    events.on("chat_command", function(e)
        local a = words(e.text)
        if a[1] ~= "cape" then return false end
        local say = e.reply or function(t) if chat.send then chat.send(t, 0.8, 0.9, 1) end end
        local me = engine.get_player_name and engine.get_player_name()
        local player = e.player or me
        local mine = accessories and accessories.available() and player == me
        local sub = a[2]
        local base, layers = K.worn()
        if not sub then
            say(base and ("You wear a " .. describe(base, layers) .. ".  " .. USAGE) or USAGE)
        elseif sub == "list" then
            say("Colours: " .. table.concat(B.colours, ", ") .. ".  Patterns: " .. table.concat(B.patterns, ", "))
        elseif sub == "off" then
            if mine then K.off() elseif engine.send_to_player and player then engine.send_to_player(player, "banners:cape", "off") end
            say("Cape taken off")
        elseif sub == "from" then
            local x, y, z
            if engine.get_player_info then local i = engine.get_player_info(player); if i then x, y, z = i.x, i.y, i.z end end
            if not x and engine.get_player_position then x, y, z = engine.get_player_position() end
            local b = x and nearest_banner(x, y + 1, z, 6)
            if not b then say("No banner within 6 blocks of you") else
                local bb, ll = B.design(b)
                local ok, why = apply(player, bb, ll)
                say(ok and ("Cape from the banner: " .. describe(bb, ll)) or ("Can't: " .. tostring(why)))
            end
        elseif sub == "add" then
            if not mine then say("Add layers in your own game (the server only passes a whole design on)") return true end
            if not base then say("Choose a colour first: /cape <colour>") return true end
            local p, c = a[3], a[4]
            if not B.valid_pattern(p) then say("No pattern called '" .. tostring(p) .. "'. /cape list shows them") return true end
            if not B.valid_colour(c) then say("No colour called '" .. tostring(c) .. "'. /cape list shows them") return true end
            if #layers >= B.MAX_LAYERS then say("A cape holds " .. B.MAX_LAYERS .. " layers (/cape undo takes the top one off)") return true end
            layers[#layers + 1] = { p, c }
            K.wear(base, layers); say("Cape: " .. describe(base, layers))
        elseif sub == "undo" then
            if not (mine and base) then say("No cape to change") return true end
            table.remove(layers); K.wear(base, layers); say("Cape: " .. describe(base, layers))
        else
            local colour, pattern, pc = sub, a[3], a[4]
            if not B.valid_colour(colour) then say("No colour called '" .. colour .. "'. /cape list shows them") return true end
            local ls = {}
            if pattern and pattern ~= "plain" and pattern ~= "none" then            -- (the old form: /cape <colour> <crest> <crest colour>)
                pattern = OLD[pattern] or pattern
                if not B.valid_pattern(pattern) then say("No pattern called '" .. pattern .. "'. /cape list shows them") return true end
                if not B.valid_colour(pc or "") then say("Give the pattern's colour too: /cape " .. colour .. " " .. pattern .. " <colour>") return true end
                ls[1] = { pattern, pc }
            end
            local ok, why = apply(player, colour, ls)
            say(ok and ("Cape: " .. describe(colour, ls)) or ("Can't: " .. tostring(why)))
        end
        return true
    end)
end
