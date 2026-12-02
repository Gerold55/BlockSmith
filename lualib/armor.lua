-- armor.lua: armour that is WORN: it protects (survival armour points) and it SHOWS on the player model, for you and for everyone else,
-- in Minecraft's armour layout.
--
--   local armor = require("armor")
--
--   -- one piece
--   armor.register("ruby_helmet", { description = "Ruby Helmet", slot = "head", defense = 3,
--                                   image = "ruby_helmet.png",        -- its picture in the hotbar and inventory
--                                   texture = "ruby",                 -- ruby_layer_1.png / ruby_layer_2.png: what is drawn on the player
--                                   recipe = { { "ruby", "ruby", "ruby" }, { "ruby", "", "ruby" } } })
--
--   -- a whole set (helmet, chestplate, leggings, boots) that shares its pictures
--   armor.register_set("ruby", { material = "ruby", texture = "ruby",
--                                defense = { head = 3, chest = 8, legs = 6, feet = 3 } })
--      -> ruby_helmet, ruby_chestplate, ruby_leggings, ruby_boots, with item pictures ruby_helmet.png ... and Minecraft's recipes
--
--   armor.install{ models = { outer = "models/armor_outer.json", inner = "models/armor_inner.json" } }
--      -- once: the worn pictures follow what the survival inventory's slots hold (and are told to the server and everyone)
--
-- THE WORN PICTURES are Minecraft's armour pictures (64 x 32): <name>_layer_1.png is drawn on the head, chest and feet, and
-- <name>_layer_2.png on the legs. `texture = "iron"` means iron_layer_1.png and iron_layer_2.png, so any Minecraft armour set drops in.
-- (`texture = { outer = "a.png", inner = "b.png" }` names the two files; a plain "x.png" is one picture used for every slot.)
-- The engine draws them on the armour models (tools: gen_armor_models.py makes them for your player model), which take the player's
-- pose every frame, so armour follows every animation.
--
-- Other things you can do:
--   armor.get(name) -> { slot, defense, texture, ... } or nil        armor.worn(slot) -> that piece for what you wear in a slot, or nil
--   armor.on_wear(function(slot, piece_or_nil) end)                  armor.refresh()   (re-reads the slots; install() does it for you)
--   engine.set_worn(slot, picture)                                   (the engine call underneath: any game can use it without this library)
local armor = { pieces = {}, slots = { "head", "chest", "legs", "feet", "glove_left", "glove_right" } }
local listeners = {}
local last = {}

local function valid_slot(slot)
    if slot == "glove" then return true end                 -- one item that fits either hand
    for _, s in ipairs(armor.slots) do if s == slot then return true end end
    return false
end

-- Which picture a piece wears: "iron" -> iron_layer_1.png (legs: iron_layer_2.png, gloves: iron_gloves_layer.png);
-- a table names them (outer, inner, glove); "x.png" is used as it is
local function worn_picture(texture, slot)
    local glove = slot == "glove" or slot == "glove_left" or slot == "glove_right"
    if type(texture) == "table" then
        if glove then return texture.glove or texture.outer end
        if slot == "legs" then return texture.inner or texture.outer end
        return texture.outer or texture.inner
    end
    if type(texture) ~= "string" or texture == "" then return nil end
    if texture:find("%.png$") then return texture end
    if glove then return texture .. "_gloves_layer.png" end
    return texture .. (slot == "legs" and "_layer_2.png" or "_layer_1.png")
end

function armor.register(name, def)
    assert(type(name) == "string" and type(def) == "table", "armor.register(name, def)")
    assert(valid_slot(def.slot), "armor.register: slot must be head, chest, legs or feet")
    local image = def.image or (name .. ".png")
    engine.register_block(name, 1, 1, 1, image, nil, {
        description = def.description or name, inventory_image = image, in_creative = def.in_creative ~= false,
    })
    armor.pieces[name] = { name = name, slot = def.slot, defense = def.defense or 0, texture_src = def.texture, image = image }
    if survival and survival.register_equipment then
        -- gloves fit the left or the right hand (needs the survival patch that lets an item name several slots)
        survival.register_equipment(name, def.slot == "glove" and { "glove_left", "glove_right" } or def.slot, { armor = def.defense or 0 })
    end
    if def.recipe and survival and survival.register_craft then survival.register_craft({ output = name, recipe = def.recipe }) end
    return armor.pieces[name]
end

local SET_RECIPES = {
    helmet     = function(m) return { { m, m, m }, { m, "", m } } end,
    chestplate = function(m) return { { m, "", m }, { m, m, m }, { m, m, m } } end,
    leggings   = function(m) return { { m, m, m }, { m, "", m }, { m, "", m } } end,
    boots      = function(m) return { { m, "", m }, { m, "", m } } end,
    gloves     = function(m) return { { m, m }, { m, m } } end,
}
local SET_SLOT = { helmet = "head", chestplate = "chest", leggings = "legs", boots = "feet", gloves = "glove" }
local SET_TITLE = { helmet = "Helmet", chestplate = "Chestplate", leggings = "Leggings", boots = "Boots", gloves = "Gloves" }

function armor.register_set(prefix, def)
    local made = {}
    for piece, slot in pairs(SET_SLOT) do
        local name = prefix .. "_" .. piece
        made[slot] = armor.register(name, {
            description = (def.title or (prefix:sub(1, 1):upper() .. prefix:sub(2))) .. " " .. SET_TITLE[piece],
            slot = slot, defense = (def.defense or {})[slot] or 0, texture = def.texture,
            image = (def.images and def.images[slot]) or (name .. ".png"),
            recipe = def.material and SET_RECIPES[piece](def.material) or nil,
        })
    end
    return made
end

function armor.get(name) return armor.pieces[name] end

function armor.worn(slot)
    if not (survival and survival.inventory and survival.inventory.get_equipment) then return nil end
    local item = survival.inventory.get_equipment(slot)
    return item and armor.pieces[item] or nil
end

function armor.on_wear(fn) listeners[#listeners + 1] = fn end

-- Tells the engine what the slots hold now (it passes it on to the server and everyone else)
function armor.refresh()
    for _, slot in ipairs(armor.slots) do
        local ok, piece = pcall(armor.worn, slot)
        piece = ok and piece or nil
        local texture = piece and worn_picture(piece.texture_src, slot) or ""
        if last[slot] ~= texture then
            last[slot] = texture
            if engine.set_worn then engine.set_worn(slot, texture) end
            for _, fn in ipairs(listeners) do pcall(fn, slot, piece) end
        end
    end
end

function armor.install(opts)
    if armor.installed then return end
    armor.installed = true
    local models = opts and opts.models
    if not engine.set_worn then
        -- the usual reason armour "does not show": the game was not rebuilt with Equipment.h, so nothing can be drawn
        print("[Armor] This game has no worn-armour support (engine.set_worn is missing): apply apply_worn_armor.py, copy Equipment.h into source/ and rebuild. Armour still protects, but is not drawn.")
    end
    if models and engine.set_armor_models and engine.load_model then
        local ok, outer = pcall(engine.load_model, models.outer)
        local ok2, inner = pcall(engine.load_model, models.inner or models.outer)
        if ok and ok2 and outer then engine.set_armor_models(outer, inner) else print("[Armor] could not load the armour models") end
    end
    if survival and survival.on_equip then survival.on_equip(function() armor.refresh() end) end
    -- /armor: what the armour system sees (for finding out why nothing shows)
    if chat and chat.register_command then
        chat.register_command("armor", "/armor", "Shows what you wear and whether it can be drawn")
        local previous_command = on_chat_command
        function on_chat_command(text, player, is_operator, reply, ...)
            if text:match("^armor%s*$") then
                local say = reply or function(t) chat.send(t, 0.6, 0.9, 1) end
                local st = engine.get_armor_status and engine.get_armor_status() or nil
                if not st then say("[Armor] the engine has no worn armour support (apply apply_worn_armor.py and rebuild).") return true end
                say("[Armor] armour models loaded: " .. tostring(st.models) .. (st.models and "" or "  (engine.set_armor_models was not called or the models failed to load)"))
                for _, slot in ipairs(armor.slots) do
                    local piece = armor.worn(slot)
                    say(string.format("  %-11s item: %-22s picture: %s", slot, piece and piece.name or "-", st.worn[slot] or "-"))
                end
                return true
            end
            if previous_command then return previous_command(text, player, is_operator, reply, ...) end
            return false
        end
        _G.on_chat_command = on_chat_command
    end
    -- The slots load after the world does and /clear empties them, so look again now and then. A player who joined a server
    -- does not get on_update (the server runs that): render_hud runs in every player's game, every frame, so use both.
    local frames = 0
    local function tick() frames = frames + 1; if frames >= 20 then frames = 0; armor.refresh() end end
    local previous_update, previous_hud = on_update, render_hud
    function on_update(dt, ...)
        tick()
        if previous_update then return previous_update(dt, ...) end
    end
    function render_hud(W, H, ...)
        if previous_hud then previous_hud(W, H, ...) end
        tick()
    end
    _G.on_update = on_update
    _G.render_hud = render_hud
end

return armor
