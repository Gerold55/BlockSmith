-- containers: a chest and a furnace, built on the block data API.
--   engine.get_block_data / set_block_data   (the engine)       lualib/containers.lua   (handles, breaking drops the contents)
--   lualib/furnaces.lua                      (recipes, fuels, furnace blocks)
-- Other mods add recipes and fuels:   furnaces.register_recipe({ input = "iron_ore", output = "iron_ingot", time = 10 })
--                                     furnaces.register_fuel("coal", 80)
-- Right-click a container to open its screen (screen.lua): its slots above your inventory, moved with the mouse like the inventory
-- (left click a stack / right click half or one / shift-click to the other side). Chat commands too (the container you opened last):
--   /container put <list> <item> [count]   (creative players)     /container take <list> [item] [count]     /container list

containers = containers or require("containers")
furnaces = furnaces or require("furnaces")

local function exists(name) return (engine.get_block_id(name) or 0) ~= 0 end

-- --- the chest ---
containers.register("chest", {
    description = "Chest", texture = { top = "chest_top.png", bottom = "chest_top.png", sides = "chest_front.png" },
    lists = { main = 27 }, hardness = 2.5, tool = "axe",
})

-- --- the furnace ---
furnaces.register("furnace", {
    description = "Furnace",
    texture = { top = "furnace_top.png", bottom = "furnace_top.png", sides = "furnace_front.png" },
    lit_texture = { top = "furnace_top.png", bottom = "furnace_top.png", sides = "furnace_front_on.png" },
    speed = 1, light = 13,
})

-- --- what burns (seconds an item keeps a furnace lit) and what cooks into what: only items this game has ---
local fuels = { coal = 80, charcoal = 80, stick = 5, log_oak = 15, log_birch = 15, log_spruce = 15, log_jungle = 15, log_acacia = 15,
                planks_oak = 15, planks_birch = 15, planks_spruce = 15, planks_jungle = 15, workbench = 15, chest = 15, sapling_oak = 5, sapling_birch = 5 }
for item, seconds in pairs(fuels) do if exists(item) then furnaces.register_fuel(item, seconds) end end

local recipes = {
    { "cobble", "stone", 10 }, { "sand", "glass", 10 }, { "clay", "brick", 10 }, { "ore_iron", "iron_ingot", 10 },
    { "ore_gold", "gold_ingot", 10 }, { "ore_copper", "copper_ingot", 10 }, { "log_oak", "charcoal", 10 }, { "log_birch", "charcoal", 10 },
    { "stone", "stonebricks", 10 },
}
for _, r in ipairs(recipes) do
    if exists(r[1]) and exists(r[2]) then furnaces.register_recipe({ input = r[1], output = r[2], time = r[3] }) end
end

containers.install()

-- --- trying it without a screen ---
local last = {}
containers.on_open(function(x, y, z, block, player)
    last[player or engine.get_player_name() or "?"] = { x, y, z }
    return false                                            -- (the plain answer, the contents in chat, still follows)
end)

chat.register_command("container", "/container list | put <list> <item> [count] | take <list> [item] [count]", "Try the container you opened last")
local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply)
    local sub, rest = text:match("^container%s*(%S*)%s*(.-)%s*$")
    if sub then
        local who = player or engine.get_player_name()
        local pos = last[who]
        local say = reply or function(m) engine.message_player(who, m) end
        if not pos then say("Right-click a chest or furnace first."); return true end
        local h = containers.at(pos[1], pos[2], pos[3])
        local a, b, c = rest:match("^(%S*)%s*(%S*)%s*(%S*)$")
        if sub == "list" or sub == "" then
            containers.default_open(pos[1], pos[2], pos[3], engine.get_block_name(pos[1], pos[2], pos[3]), who)
        elseif sub == "put" then
            local creative = engine.get_player_mode and engine.get_player_mode(who) == "creative"
            if not creative then say("Moving items out of your inventory needs a screen (not made yet): creative players only for now."); return true end
            local n = tonumber(c) or 1
            if (engine.get_block_id(b) or 0) == 0 then say("No item called '" .. b .. "'"); return true end
            local left = h:add(a, b, n)
            say(string.format("Put %d x %s in %s", n - left, b, a))
        elseif sub == "take" then
            local item, n = nil, tonumber(c) or 1
            local list = a
            if b == "" then local all = h:contents(list); item = all[1] and all[1].item; n = all[1] and all[1].count or 0 else item = b end
            if not item then say("Nothing there."); return true end
            local taken = h:take(list, item, n)
            if taken > 0 then
                local ok = pcall(engine.give_item, item, taken)
                if not ok then engine.drop_item(item, taken, pos[1] + 0.5, pos[2] + 1.2, pos[3] + 0.5) end
            end
            say(string.format("Took %d x %s", taken, item))
        else
            say("/container list | put <list> <item> [count] | take <list> [item] [count]")
        end
        return true
    end
    if previous then return previous(text, player, is_operator, reply) end
    return false
end

dofile(g_CurrentModPath .. "/screen.lua")        -- the screen and its server messages

print("[Containers] chest and furnace ready")
