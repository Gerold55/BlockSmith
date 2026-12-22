-- games/craft_and_ruin/mods/survival/inventory.lua: paste right after `function inv.get_screen() ... end` (below inv.open_workbench).
-- It lets other mods (the recipe viewer's "+" button) fill the crafting grid from your inventory.
--   survival.inventory.fill_grid(cells, w, h) -> true, or false and why
-- Opens the screen the recipe fits (inventory 2x2, workbench 3x3), empties the grid back into your bag, and moves ONE of each
-- ingredient in from the hotbar / storage (a "#tag" ingredient takes whichever matching item you hold).
function inv.fill_grid(cells, w, h)
    w, h = w or 1, h or 1
    local need_bench = w > 2 or h > 2
    if need_bench then inv.open_workbench("workbench")
    elseif not (open and (screen == "inventory" or screen == "workbench")) then
        screen = "inventory"; inv.set_open(true)
        if engine.set_inventory_open then engine.set_inventory_open(true) end
    end
    local gw = SCREENS[screen] and SCREENS[screen].grid_w or 2
    if w > gw or h > gw then return false, "That recipe needs a workbench" end
    for i = 1, 9 do                                    -- what is in the grid goes back first
        local s = grid[i]
        if s then give(s.name, s.count); grid[i] = nil end
    end
    local function accepts(ing, item) return recipes and recipes.accepts and recipes.accepts(ing, item) or ing == item end
    local function take_one(ing)
        for i = 1, hotbar.get_slot_count() do
            local n, c = hotbar.get_slot(i)
            if n and n ~= "" and c > 0 and accepts(ing, n) then hotbar.set_slot(i, c == 1 and "air" or n, c - 1); return n end
        end
        for i = 1, SIZE do
            local s = slots[i]
            if s and accepts(ing, s.name) then
                local n = s.name
                s.count = s.count - 1
                if s.count <= 0 then slots[i] = nil end
                save()
                return n
            end
        end
    end
    local taken, missing = {}, false
    for j = 0, h - 1 do
        for i = 0, w - 1 do
            local ing = cells[j * w + i + 1]
            if ing and ing ~= "" then
                local n = take_one(ing)
                if n then grid[j * gw + i + 1] = { name = n, count = 1 } else missing = true end
            end
        end
    end
    if missing then return false, "You do not have all the ingredients (the ones you have are placed)" end
    return true
end
