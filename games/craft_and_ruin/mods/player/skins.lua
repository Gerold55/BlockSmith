-- Copyright (c) 2026 Gerold55. All Rights Reserved - part of Craft & Ruin, NOT open source (see games/craft_and_ruin/LICENSE)
-- Custom skins: put your own skin on the player model.
--   * Drag a skin .png onto the game window: it is copied into the skins folder and worn at once.
--   * /skin list                 the skins you have            /skin <name>  or  /skin set <name>   wear one
--   * /skin import <path>        copy a .png from anywhere on your computer in (and wear it)
--   * /skin reset                back to the game's own skin
-- A skin is a PNG of at most 40000 bytes, 8 to 256 pixels a side, laid out like the player model's texture. Other players see it too
-- (it is sent to the server when you join, and again when you change it). See docs/guides/skins.md.
local function say(text) if chat and chat.send then chat.send(text) end end

-- a skin dropped on the window (engine side: Skins.h)
function on_skin_imported(name, err)
    if name then say("Skin added and worn: " .. name) else say("Can't use that skin: " .. tostring(err)) end
end

if chat and chat.register_command then
    chat.register_command("skin", "/skin [list | set <name> | import <path> | reset]", "Choose your skin, or import a .png of your own")
    events.on("chat_command", function(e)
        local cmd, rest = e.text:match("^(%S+)%s*(.*)$")
        if cmd ~= "skin" then return end
        e:handle()
        if not (engine.list_skins and engine.set_skin) then e.reply("This game build has no skin support."); return end
        local sub, arg = rest:match("^(%S*)%s*(.-)%s*$")
        if sub == "" or sub == "list" then
            local names, cur = engine.list_skins(), engine.get_skin()
            local out = {}
            for _, n in ipairs(names) do out[#out + 1] = (n == cur) and ("[" .. n .. "]") or n end
            e.reply(#out > 0 and ("Skins: " .. table.concat(out, ", ") .. "  (drop a .png on the window or /skin import <path> to add one)")
                or "No skins yet: drop a .png on the game window, or /skin import <path>")
        elseif sub == "reset" then
            engine.set_skin(nil); e.reply("Back to the game's own skin.")
        elseif sub == "import" then
            if arg == "" then e.reply("Usage: /skin import <path to a .png>"); return end
            arg = arg:gsub('^"(.*)"$', "%1")
            local name, why = engine.import_skin(arg)
            if name then engine.set_skin(name); e.reply("Skin added and worn: " .. name) else e.reply("Can't use that file: " .. tostring(why)) end
        else
            local name = (sub == "set") and arg or (sub .. (arg ~= "" and (" " .. arg) or ""))
            if engine.set_skin(name) then e.reply("Wearing skin: " .. name) else e.reply("No skin called '" .. name .. "'. /skin list shows them.") end
        end
    end, { name = "skin_command" })
end
