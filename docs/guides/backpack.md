# Backpacks (Craft & Ruin, `mods/backpack`)

Extra storage you wear on your back. Put a backpack in the **Backpack slot** of your inventory, press **B**, and its slots open above
your own storage and hotbar.

## Playing

| | |
|---|---|
| **Backpack** | 27 slots. Craft: 8 leather round a chest (workbench; plain oak planks if the chests mod is off). |
| **Large backpack** | 54 slots. Craft: 7 leather, 1 iron ore (top middle) and a backpack (centre). |
| **Wear it** | Open your inventory (E) and put it in the Backpack slot (bottom right of the equipment column), or shift-click it. |
| **Open** | Press **B**. E, Esc or B again closes it. Change the key in Settings > Controls under *Backpacks*. Without one worn, B says so in chat. |
| **Move items** | The inventory's own moves: click, right-click, drag to spread, shift-click to send a stack across. |
| **No nesting** | A backpack cannot be put inside a backpack. |

The contents belong to **you**, not to the item: they are saved with the world. Take the backpack off and the contents wait (you cannot
open them) until you wear one again. A smaller backpack shows only its first slots; the rest wait for a bigger one. If you die and the
world does not keep your inventory (`keepInventory` off), the contents fall with the rest of your things.

**Multiplayer:** the backpack works on a joined game, and its contents are kept by the server between visits with the rest of your things ([playerdata.md](playerdata.md)).

## For modders

```lua
backpack.register("quiver_pack", {
    description = "Quiver Pack",
    texture     = "quiver.png",                 -- a picture in your mod's textures folder
    slots       = 18,                           -- a multiple of 9, up to 54
    accepts     = function(stack) return stack.name:find("arrow") ~= nil end,   -- optional filter
})
survival.register_craft({ id = "mymod:quiver_pack", output = "quiver_pack", recipe = { ... } })   -- crafting is yours

backpack.is_backpack(name)        backpack.worn()          -- item in the Backpack slot, or nil
backpack.size()                   -- slots shown (0: none worn)
backpack.open()  backpack.close() -- what B does
backpack.contents()               -- { {name, count, meta}, ... } everything stored
backpack.add(name, count, meta)   -- into the worn backpack; returns how many did not fit
backpack.on_open(fn)  backpack.on_close(fn)
```

The data is one world-storage string (`backpack:slots`, a line per slot: name, count, meta). The screen is
`survival.inventory.open_container`, which now also takes `accepts = function(stack) -> false` to refuse items, and
`survival.inventory.add_stack_source{ stacks = fn, clear = fn }` lets any mod list items it keeps for the player so they fall on death
and are emptied with the inventory (the backpack uses both). See [chests.md](chests.md) for the container screen.

Pictures: `mods/backpack/tools/make_textures.py` (Pillow) draws the two 16x16 icons.

## Tests

`cd mods/backpack/tests && lua5.4 backpack_test.lua` (or run it with lupa): worn/not worn, 27 and 54 slots, saving with awkward
meta text, no nesting, stacking and overflow, a smaller pack hiding slots, filters, the death-drop source, non-host refusal.
Checked in the real client (software GL): B with nothing worn, wearing one, the screen with items; the mod loads on a dedicated server without errors (it binds no key there). Not checked: the keybind rebinding
in Settings > Controls, multiplayer, death drops in play, and the inventory's Backpack slot by mouse (the probe wore it from Lua).
