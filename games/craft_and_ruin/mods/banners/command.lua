-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- /banner: design the banner nearest to you (within 6 blocks) with words instead of clicks, and share designs as one-line codes.
--   /banner                      what it looks like now, and its code          /banner shape <straight|swallow|pointed|tattered>
--   /banner colour <colour>      repaint the cloth                              /banner tabs <on|off>
--   /banner add <pattern> <colour>   one more layer (up to 6)                  /banner undo      take the top layer off
--   /banner clear                no layers                                      /banner code      the design as one line
--   /banner use <code>           put a design on it                             /banner preset <name>    a ready-made design
--   /banner list                 colours, patterns, shapes and presets          /banner cape      wear a cape of this banner's colours
local B = banners
local function words(text) local a = {}; for w in tostring(text or ""):gmatch("%S+") do a[#a + 1] = w end return a end

local function nearest(x, y, z, range)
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
local function sorted(t) local o = {}; for k in pairs(t) do o[#o + 1] = k end table.sort(o) return o end

if chat and chat.register_command and events and events.on then
    chat.register_command("banner", "/banner shape|colour|tabs|add|undo|clear|code|use|preset|list|cape", "Design the banner nearest to you")
    events.on("chat_command", function(e)
        local a = words(e.text)
        if a[1] ~= "banner" then return false end
        local say = e.reply or function(t) if chat.send then chat.send(t, 0.8, 0.9, 1) end end
        local player = e.player or (engine.get_player_name and engine.get_player_name())
        local sub = a[2]
        if sub == "list" then
            say("Colours: " .. table.concat(B.colours, ", "))
            say("Patterns: " .. table.concat(B.patterns, ", "))
            say("Shapes: " .. table.concat(B.shapes, ", ") .. ".  Presets: " .. table.concat(sorted(B.presets), ", "))
            return true
        end
        local x, y, z
        if engine.get_player_info then local i = engine.get_player_info(player); if i then x, y, z = i.x, i.y, i.z end end
        if not x and engine.get_player_position then x, y, z = engine.get_player_position() end
        local b = x and nearest(x, y + 1, z, 6)
        if not b then say("No banner within 6 blocks of you (/banner list shows the choices)") return true end
        if not sub then say("Banner: " .. B.code(b) .. "   (/banner list, /banner use <code>)") return true end
        local ok, why = true, nil
        if sub == "shape" then ok, why = B.set_shape(b, a[3])
        elseif sub == "colour" or sub == "color" then ok, why = B.set_base(b, a[3])
        elseif sub == "tabs" then B.set_tabs(b, a[3] ~= "off")
        elseif sub == "add" then ok, why = B.add_layer(b, a[3], a[4])
        elseif sub == "undo" then if not B.remove_layer(b) then ok, why = false, "no layers on it" end
        elseif sub == "clear" then B.set_layers(b, {})
        elseif sub == "code" then say("Code: " .. B.code(b)) return true
        elseif sub == "use" then ok, why = B.apply_code(b, table.concat(a, " ", 3))
        elseif sub == "preset" then
            local code = B.presets[a[3] or ""]
            if code then ok, why = B.apply_code(b, code) else ok, why = false, "no preset called '" .. tostring(a[3]) .. "' (/banner list)" end
        elseif sub == "cape" then
            local c, why2 = B.parse_code(B.code(b))
            if c and B.cape then ok, why = B.cape.wear(c.base, c.layers) end
        else
            say("/banner shape <name> | colour <colour> | tabs on|off | add <pattern> <colour> | undo | clear | code | use <code> | preset <name> | list | cape")
            return true
        end
        say(ok and ("Banner: " .. B.code(b)) or ("Can't: " .. tostring(why)))
        return true
    end)
end
