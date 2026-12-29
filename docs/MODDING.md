# Making games and mods with BlockSmith

BlockSmith is a voxel engine. Everything that makes it a *game* is written in Lua: blocks and items, world generation, menus and the HUD, chat commands, fluids, weather and the sky. You can build a whole new game, or add a mod to an existing one, without touching C++.

**This guide has four parts:**

| Part | Read it when | What's in it |
|---|---|---|
| [Part 1: Learn](#part-1-learn) | you're new to BlockSmith modding | how mods run, a first mod step by step, hooks and chaining, blocks and metadata, multiplayer, debugging, client mods, the Lua API |
| [Part 2: Cookbook](#part-2-cookbook) | you want to make something specific | 31 complete mods to copy: blocks, ores, lamps, food, tools, armour, items, commands, HUD, screens, weather, mobs, terrain, timers, signs, lights, mirrors, moving builds, animated blocks, a client mod |
| [Part 3: Reference](#part-3-reference) | you need the details of a function | every table and function, the hooks, and an A–Z function index |
| [Part 4: The native API](#part-4-the-native-api) | you want the modern way to react to events, add recipes, loot and tags, change other mods, and use the base libraries | events, registries, overrides, tags, recipes, loot, block updates, mob libraries, physics, particles and sounds, effects, map generation, structures, Luanti compatibility |

**New to Lua?** You need only the basics: variables (`local x = 5`), tables (`{ a = 1 }`), `if`, `for` and `function`. The free book [*Programming in Lua*](https://www.lua.org/pil/contents.html) covers them in its first chapters. BlockSmith uses Lua 5.4.

> **Always up to date:** at startup the engine writes **`lua_api.txt`** next to the
> executable. It lists every function your build has, which hooks your mods use, the APIs
> other mods offer, and every block and fluid. If this guide and `lua_api.txt` ever
> disagree, trust `lua_api.txt`. Rewrite it at any time with <a id="fn-engine-write_api_reference"></a>`engine.write_api_reference()`.

> **Reading this nicely:** open **`MODDING.html`** (next to this file) in any web browser. It has a contents sidebar, a function search box and a dark theme.

## Contents

1. [Part 1: Learn](#part-1-learn)
   - [L1. How BlockSmith runs your mod](#l1-how-blocksmith-runs-your-mod)
   - [L2. Your first mod, step by step](#l2-your-first-mod-step-by-step)
   - [L3. Hooks, and why you must chain them](#l3-hooks-and-why-you-must-chain-them)
   - [L4. Blocks, items, names and metadata](#l4-blocks-items-names-and-metadata)
   - [L5. Coordinates and chunks](#l5-coordinates-and-chunks)
   - [L6. Pictures, sounds and models: how files are found](#l6-pictures-sounds-and-models-how-files-are-found)
   - [L7. Who decides? Singleplayer, LAN and servers](#l7-who-decides-singleplayer-lan-and-servers)
   - [L8. Mods working together, and saving data](#l8-mods-working-together-and-saving-data)
   - [L9. Debugging when something goes wrong](#l9-debugging-when-something-goes-wrong)
   - [L10. Client mods: scripts for your own game](#l10-client-mods-scripts-for-your-own-game)
   - [L11. Screens and menus: how BlockSmith UI works](#l11-screens-and-menus-how-blocksmith-ui-works)
   - [L12. The Lua API: tables, functions and context](#l12-the-lua-api-tables-functions-and-context)
2. [Part 2: Cookbook](#part-2-cookbook)
   - [C1. A decorative block with different faces](#c1-a-decorative-block-with-different-faces)
   - [C2. A glowing ore that generates underground](#c2-a-glowing-ore-that-generates-underground)
   - [C3. A lamp you switch on and off](#c3-a-lamp-you-switch-on-and-off)
   - [C4. Food](#c4-food)
   - [C5. A tool](#c5-a-tool)
   - [C6. Armour](#c6-armour)
   - [C7. Crafting recipes](#c7-crafting-recipes)
   - [C8. A jump pad](#c8-a-jump-pad)
   - [C9. An item that does something](#c9-an-item-that-does-something)
   - [C10. A chat command with arguments and permissions](#c10-a-chat-command-with-arguments-and-permissions)
   - [C11. A HUD piece](#c11-a-hud-piece)
   - [C12. Your own screen](#c12-your-own-screen)
   - [C13. A new weather](#c13-a-new-weather)
   - [C14. A mob with a model and an animation](#c14-a-mob-with-a-model-and-an-animation)
   - [C15. Your own terrain](#c15-your-own-terrain)
   - [C16. Doing something later (timers)](#c16-doing-something-later-timers)
   - [C17. Growing plants (world changes over time)](#c17-growing-plants-world-changes-over-time)
   - [C18. A light that follows something](#c18-a-light-that-follows-something)
   - [C19. A client mod: light level and coordinates](#c19-a-client-mod-light-level-and-coordinates)
   - [C20. A rearrangeable inventory (drag and drop)](#c20-a-rearrangeable-inventory-drag-and-drop)
   - [C21. A laptop with its own desktop (windows)](#c21-a-laptop-with-its-own-desktop-windows)
   - [C22. A minigame HUD: timers, scoreboards and titles](#c22-a-minigame-hud-timers-scoreboards-and-titles)
   - [C23. A new dimension with a portal](#c23-a-new-dimension-with-a-portal)
   - [C24. Signs that greet players](#c24-signs-that-greet-players)
   - [C25. A spotlight run from a lighting console (Art-Net)](#c25-a-spotlight-run-from-a-lighting-console-art-net)
   - [C26. Mirrors](#c26-mirrors)
   - [C27. Moving a build](#c27-moving-a-build)
   - [C28. Animated blocks and items](#c28-animated-blocks-and-items)
<!-- NEW:CONTENTS-COOK -->
   - [C29. React to the game without chaining hooks](#c29-react-to-the-game-without-chaining-hooks)
   - [C30. Change another mod's recipes and drops](#c30-change-another-mods-recipes-and-drops)
   - [C31. A recipe pack in JSON, no Lua logic at all](#c31-a-recipe-pack-in-json-no-lua-logic-at-all)
<!-- /NEW:CONTENTS-COOK -->
3. [Part 3: Reference](#part-3-reference)
   - [Function index](#function-index): every function and hook, A to Z per table
   - [1. Folders](#1-folders)
   - [2. Your first mod](#2-your-first-mod)
   - [3. Blocks and items](#3-blocks-and-items)
   - [4. Changing the world](#4-changing-the-world) (and [random ticks, ABMs, LBMs](#abm))
   - [5. World generation](#5-world-generation)
   - [6. Items that do things](#6-items-that-do-things)
   - [7. Fluids](#7-fluids)
   - [8. Chat commands](#8-chat-commands)
   - [9. Sky, weather, fog, clouds, underwater](#9-sky-weather-fog-clouds-underwater)
   - [10. Light](#10-light)
   - [11. Survival: health, hunger, digging](#11-survival-health-hunger-digging)
   - [12. Sound](#12-sound)
   - [13. Models](#13-models)
   - [13a. Mobs and other entities](#13a-mobs-and-other-entities)
   - [14. UI: menus and screens](#14-ui-menus-and-screens)
   - [15. Hotbar](#15-hotbar)
   - [16. Hooks the engine calls](#16-hooks-the-engine-calls)
   - [17. Multiplayer and servers](#17-multiplayer-and-servers)
   - [18. Engine screens and settings](#18-engine-screens-and-settings)
   - [19. Tips](#19-tips)
   - [20. Client mods](#20-client-mods)
   - [21. Online content](#21-online-content)
   - [22. Dimensions](#22-dimensions)
   - [23. Trees and saplings](#23-trees-and-saplings)
   - [24. Advancements](#24-advancements)
   - [25. Languages](#25-languages)
   - [26. Explosions](#26-explosions)
   - [27. Accessibility and the narrator](#27-accessibility-and-the-narrator)
   - [28. Voice chat](#28-voice-chat)
   - [29. Glossary](#29-glossary)
   - [24. Engine API map](#24-engine-api-map)

<!-- NEW:CONTENTS -->
4. [Part 4: The native API](#part-4-the-native-api)
   - [N0. The native API at a glance](#n0-the-native-api-at-a-glance)
   - [N1. Registries and ids](#n1-registries-and-ids)
   - [N2. Changing things you do not own (overrides)](#n2-changing-things-you-do-not-own-overrides)
   - [N3. Events](#n3-events)
   - [N4. Tags](#n4-tags)
   - [N5. Recipes](#n5-recipes)
   - [N6. Loot tables](#n6-loot-tables)
   - [N7. Block updates: neighbours, ticks, observers](#n7-block-updates-neighbours-ticks-observers)
   - [N8. Mob upgrades: saved data, size, projectiles, breeding, riding](#n8-mob-upgrades-saved-data-size-projectiles-breeding-riding)
   - [N9. Physics bodies](#n9-physics-bodies)
   - [N10. Particles, sounds and animated textures](#n10-particles-sounds-and-animated-textures)
   - [N11. Status effects, potions and item data](#n11-status-effects-potions-and-item-data)
   - [N12. Map generation and biomes](#n12-map-generation-and-biomes)
   - [N13. Structures, villages and biomes](#n13-structures-villages-and-biomes)
   - [N14. Luanti compatibility](#n14-luanti-compatibility)
   - [N15. Luanti and BlockSmith side by side](#n15-luanti-and-blocksmith-side-by-side)
   - [N16. Ranged: throwing, bows and fishing](#n16-ranged-throwing-bows-and-fishing)
   - [N17. Reading and commenting the code](#n17-reading-and-commenting-the-code)
   - [N18. Circuits: a redstone-like mod](#n18-circuits-a-redstone-like-mod)
   - [N19. The stress pack](#n19-the-stress-pack)
   - [N20. The clock: time, timers and cooldowns](#n20-the-clock-time-timers-and-cooldowns)
   - [N21. Start here: the path for a new modder](#n21-start-here-the-path-for-a-new-modder)
   - [N22. Old way or native way? A decision guide](#n22-old-way-or-native-way-a-decision-guide)
   - [N23. Concepts that trip people up](#n23-concepts-that-trip-people-up)
   - [N24. A complete mod from zero: amber_mod](#n24-a-complete-mod-from-zero-amber_mod)
   - [N25. Patterns and performance](#n25-patterns-and-performance)
   - [N26. Troubleshooting and FAQ](#n26-troubleshooting-and-faq)
   - [N27. Models that change: model_by_meta and vertical facing](#n27-models-that-change-model_by_meta-and-vertical-facing)
   - [N28. Library reference (generated from the source)](#n28-library-reference-generated-from-the-source)
   - [N29. Glossary](#n29-glossary)
   - [N30. Chiseled blocks: a Chisel & Bits style API](#n30-chiseled-blocks-a-chisel--bits-style-api)
   - [N31. Graphics settings and low-spec play](#n31-graphics-settings-and-low-spec-play)
   - [N32. Copperflow: Craft & Ruin's power mod](#n32-copperflow-craft--ruins-power-mod)
   - [N33. Creatures in depth](#n33-creatures-in-depth)
   - [N34. Water, new terrain and personal looks](#n34-water-new-terrain-and-personal-looks)
   - [N35. Engine reference (every call)](#n35-engine-reference-every-call)
<!-- /NEW:CONTENTS -->
---

# Part 1: Learn

This part explains how modding works, one idea at a time. Read it once from top to bottom. Each chapter builds on the one before.

## L1. How BlockSmith runs your mod

BlockSmith is split in two:

- **The engine** (C++) handles drawing, physics, light, sound, networking and saving. It provides *mechanics*: "a block can give off light", "a player can take damage", "a picture can be drawn here".
- **Lua mods** decide what the game *is*: which blocks exist, how much a fall hurts, what the HUD looks like, how terrain is shaped. Craft & Ruin, the default game, is just a set of Lua mods.

When you start a world, this happens in order:

1. The engine starts with no blocks and no rules.
2. It runs the **global mods** in `mods/` that are switched on for this world (see [Which mods a world runs](#which-mods-a-world-runs)), in alphabetical order by folder name.
3. It runs the **game's mods** in `games/<game>/mods/`, also alphabetically.
   - Folder names are sorted the same way on every computer, ignoring capitals.
   - Mods with an `init.lua` run first, then single-file mods (a loose `something.lua` in `mods/`).
   - A mod whose `mod.conf` says `depends = other_mod` runs after `other_mod`, wherever that is.
4. It writes `lua_api.txt` next to the executable, listing everything that's loaded.
5. The world loads, and the engine starts calling your **hooks** (the functions you defined) as things happen.

A mod's code runs at two different times, and it matters which one you're in:

| When | What you do there | Example |
|---|---|---|
| **Load time:** the top level of your file, running once at startup | *Register* things: blocks, recipes, commands, sounds, settings | `engine.register_block(...)` |
| **Run time:** inside hooks the engine calls later | *React* to things: a click, a frame, a new chunk | `function on_update(dt) ... end` |

> **Rule of thumb:** register at load time, act at run time. Calling `engine.set_block` at the top level of your file does nothing useful, because there's no world yet.

<a id="which-mods-a-world-runs"></a>
### Which mods a world runs

Like Luanti, each world has its own mod list, and a game sets the defaults for its worlds.

- **A game's own mods** (`games/<game>/mods/`) always run with that game.
- **Mods in the `mods/` folder** run only where they're switched on:
  - **For a game:** tick it on the **Mods** screen on the title screen. Every world of that game runs it, unless the world chose otherwise. Saved in `mods/game_mods_<game>.txt`.
  - **For one world:** pick the world under **Singleplayer** and click **Mods**. Tick or untick mods for that world alone; **Use Game's Mods** clears its own choices. Saved in `saves/<world>/world_mods.txt`. A mod the world doesn't mention follows the game.
  - A mod neither list mentions is **off**, so installing a new mod changes no world until you switch it on.
  - `base`, and any mod whose `mod.conf` says `required = true`, always runs.
- **No restart.** Opening a world whose mods (or game) differ from the ones loaded reloads everything behind the loading screen, then opens the world. All mods start again from scratch, exactly as at startup: the Lua state, blocks, items, textures, sounds and entities are made anew, so a mod needs nothing special to support it. Worlds save blocks by name, so a world opened with a mod missing just shows air where its blocks were.
- Upgrading from an older BlockSmith: the first time a game's list is needed it starts from `mods/mod_settings.txt` (every mod on unless switched off there), so existing worlds keep the mods they had.
- Client mods (`clientmods/`) are separate: they're yours, not the world's (see [L10](#l10-client-mods-scripts-for-your-own-game)).

## L2. Your first mod, step by step

We'll make a mod that adds a ruby block and a `/ruby` command that gives you some.

**Step 1: make the folder.** Create `mods/ruby/`. The folder name is the mod's name: use lowercase letters, digits and underscores.

**Step 2: describe it.** Create `mods/ruby/mod.conf`:

```text
title = Ruby
author = You
description = A shiny red block.
version = 1.0
```

**Step 3: add a picture.** Draw a 16×16 PNG called `ruby_block.png` and put it in `mods/ruby/textures/`.

**Step 4: write the code.** Create `mods/ruby/init.lua`:

```lua
-- Load time: register the block
engine.register_block("ruby_block", 1, 1, 1, "ruby_block.png", nil, {
    hardness = 3,          -- seconds to dig by hand
    tool = "pickaxe",      -- a pickaxe digs it faster
})

-- Load time: list the command in /help
chat.register_command("ruby", "/ruby [count]", "Gives you ruby blocks")

-- Run time: answer the command when someone types it
local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply)
    local count = text:match("^ruby%s*(%d*)$")
    if count then
        engine.give_item("ruby_block", tonumber(count) or 8)
        chat.send("Here you go!", 1, 0.3, 0.3)
        return true
    end
    if previous then return previous(text, player, is_operator, reply) end
    return false
end

print("[Ruby] loaded")
```

**Step 5: try it.**
1. Start BlockSmith and open a world.
2. Look in the console for `[Ruby] loaded`.
3. Type `/ruby 5` in chat. Five ruby blocks appear in your hotbar.
4. In creative mode, the block is also in the creative inventory.

**Step 6: if it doesn't work,** see [Debugging](#l9-debugging-when-something-goes-wrong). A typo in Lua shows up in the console with the file name and line number, and on the Mods screen.

What you just used:
- `engine.register_block`: see [Reference §3](#3-blocks-and-items)
- `chat.register_command`, `on_chat_command`: see [Reference §8](#8-chat-commands)
- `engine.give_item`: see [Reference §6](#6-items-that-do-things)
- The `previous` pattern: explained in the next chapter. **It is the most important thing in this guide.**

## L3. Hooks, and why you must chain them

<!-- NEW:POINTER l3-hooks-and-why-you-must-chain-them -->
> **Newer way:** Most hooks below also exist as events: `events.on("block_broken", function(e) ... end)`. Any number of mods listen at once, so there is nothing to chain and nobody can overwrite anybody. Old hooks keep working. See [N3. Events](#n3-events).
<!-- /NEW:POINTER l3-hooks-and-why-you-must-chain-them -->

A **hook** is a global function with a special name, like `on_update` or `on_right_click_block`. The engine calls it when something happens.

Every mod shares the same global names, so there is only one `on_right_click_block` at a time. If two mods both write

```lua
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click)
    -- this mod's code
end
```

the second one **replaces** the first, and the first mod silently stops working.

> **A real bug this caused:** the farming mod defined `on_right_click_block` for its hoe without keeping the old one. The doors mod had loaded first, so after farming loaded, doors could no longer be placed or opened. Nothing printed an error; doors just did nothing.

**The fix: chaining.** Before you define a hook, save the one that's already there. Then call it when your mod isn't interested:

```lua
local previous = on_right_click_block               -- 1. remember whoever was there
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if block == "my_button" then                    -- 2. handle what's yours
        chat.send("Click!")
        return true                                 --    true = handled, stop here
    end
    if previous then                                -- 3. pass everything else on
        return previous(x, y, z, block, held, sneaking, repeat_click, ...)
    end
    return false
end
```

Copy this shape for **every** hook. A few details:

- **Pass every argument on, plus `...`.** If the engine adds a new argument later, your chain still forwards it.
- **Hooks that return something** (`true` = handled) should return what `previous` returned.
- **Hooks that just do work** (`on_update`, `render_hud`, `on_block_broken`) should call `previous` *and* do their own work:

```lua
local previous_update = on_update
function on_update(dt)
    if previous_update then previous_update(dt) end
    -- your per-frame work here
end
```

- **Errors in one mod shouldn't break the others.** For hooks that run every frame, you can wrap the old one: `if previous_update then pcall(previous_update, dt) end`.

**Load order matters for chaining.** Mods load alphabetically, global mods first. The *last* mod to load gets called *first*, and it decides whether to pass the call on. If your mod must load after another one, list it in `mod.conf` and the engine will load it after those mods. Use `optional_depends` for mods that may not be installed:

```text
depends = survival
optional_depends = doors, weather
```

The full list of hooks is in [Reference §16](#16-hooks-the-engine-calls).

## L4. Blocks, items, names and metadata

**Everything in a hotbar is a block.** An *item* (a pickaxe, an apple, a bucket) is just a block registered with `inventory_image`. That makes it show as a flat picture, and right-clicking never places it.

```lua
engine.register_block("apple", 1, 1, 1, "apple.png", nil, { inventory_image = "apple.png" })
```

**Names and ids.**
- You always refer to blocks by **name**, such as `"stone"` or `"ruby_block"`.
- Inside, each block also gets an **id** from 1 to 65535 (`"air"` is 0). `engine.get_block_id(name)` returns it, or 0 if there's no such block.
- Worlds are saved by name, and multiplayer sends names, so ids can change between runs without breaking anything. Never save an id; save the name.
- Use ids only where speed matters, mainly in `generate_chunk`.

**Metadata.** Every block in the world also has one extra number from 0 to 255, its *metadata*. The block decides what it means:

| Block | What its metadata means |
|---|---|
| Water | flow level |
| Plants | bit 1 = waterlogged |
| Doors | facing (bits 0–1), open (4), upper half (8), hinge side (16) |
| Leaves | bit 128 = placed by a player (never decays) |
| Your blocks | anything you like: a growth stage, a colour, a direction |

Read it with `engine.get_metadata(x, y, z)` and set it with `engine.set_block_meta(x, y, z, name, meta)`. To use parts of the number as separate on/off flags ("bits"), Lua 5.4 has bit operators:

```lua
local meta = engine.get_metadata(x, y, z)
local facing = meta & 3            -- bits 0-1: a number 0..3
local is_open = (meta & 4) ~= 0    -- bit 4: true/false
meta = meta | 4                    -- turn "open" on
meta = meta & ~4                   -- turn "open" off
```

## L5. Coordinates and chunks

- **x** runs east and west, **z** north and south, and **y** is **up**.
- The world is 256 blocks tall, from y = 0 (bedrock) to y = 255.
- A whole block at `(x, y, z)` fills the space from `x` to `x + 1`, and so on. The player's position is the point between their feet.
- The world is made of **chunks**: columns 16 × 256 × 16. Chunk `(cx, cz)` covers x from `cx * 16` to `cx * 16 + 15`, and the same for z.
- In `generate_chunk`, coordinates are **inside the chunk**: x and z from 0 to 15. Add `cx * 16` and `cz * 16` to get world coordinates.

```lua
local cx = math.floor(x / 16)      -- which chunk a world x is in
local lx = x - cx * 16             -- position inside that chunk (0..15)
```

## L6. Pictures, sounds and models: how files are found

You give only a **file name**, never a path.

- **Pictures** (`.png`): at startup the engine indexes every PNG in the game's folder and in every mod folder, including subfolders, ignoring capitals. `"ruby_block.png"` works wherever that file is. Your own mod's folder is checked first.
- **Sounds** (`.ogg` or 16-bit `.wav`): `"ruby_hit"` finds `ruby_hit.ogg` in your mod's folder or its `sounds/` folder, the game's `sounds/` folder, or `./sounds/`. Add `ruby_hit.1.ogg`, `ruby_hit.2.ogg`... and one is picked at random each time.
- **Models** (`.bbmodel` straight from Blockbench, Bedrock `.json`, or `.b3d` from Luanti) and **animations** (`.animation.json`, or the ones saved in a `.bbmodel`): found in your mod's folder or its `models/` folder. Loaded after startup (from a command, say), every mod's folder is looked in too, your own first.
- **Texture packs** replace any picture with one of the same file name.

> **Name clashes:** if two mods both have `icon.png`, each finds its own while loading, but anything looked up later (like a HUD picture drawn every frame) could find the other one. Give files names only your mod uses: `ruby_icon.png`, not `icon.png`.

Look a picture up while your mod loads, and keep the result:

```lua
local HEART = engine.find_texture("ruby_heart.png") or "ruby_heart.png"   -- full path, found now
```

**Pictures put together.** Where a model or a creature takes a picture name, you can name several to lay over one another, each with a colour to multiply it by: `"cloth.png#b02e26+stripe.png#ffffff"`. The first is the bottom layer; all must be the same size; `#rrggbb` is optional. Each combination is made once and kept. Use it for dyed flags, team colours or layered patterns without drawing every combination.

## L7. Who decides? Singleplayer, LAN and servers

The same mod runs in three situations:

| Situation | Who runs the world | Where your mod runs |
|---|---|---|
| Singleplayer | your game | your game |
| Hosting a LAN game | your game (the host) | the host and every player who joined |
| Dedicated server | `BlockSmithServer` | the server **and** every player's game |

So in multiplayer **your code runs in more than one place at once**. If your mod changes the world from a hook, every copy would make the change. The rule:

> **Only the authority changes the world.** `engine.is_authority()` is true in singleplayer, for a LAN host, and on the dedicated server. It's false for players who joined.

```lua
local previous = on_block_broken
function on_block_broken(x, y, z, block, meta, ...)
    if block == "ruby_ore" and engine.is_authority() then
        engine.set_block(x, y + 1, z, "fire")         -- happens once, on the authority
    end
    if previous then previous(x, y, z, block, meta, ...) end
end
```

What runs where:

| Thing | Runs on |
|---|---|
| Drawing (`ui.*`, `render_hud`), sound, sky, hotbar, the hand | each player's game. Does nothing on a dedicated server (`engine.is_server()` is true there). |
| World changes (`engine.set_block`), weather decisions, mob logic | the authority. It sends the results to everyone. |
| World generation (`generate_chunk`) | the authority, on background threads |
| Light | each player's game works it out from the blocks |

**Sharing a decision with everyone.** When the authority decides something every player must see (the weather, a boss's health), use **shared values**:

```lua
if engine.is_authority() then engine.set_shared("ruby:bossfight", "on") end

local previous = on_shared_changed
function on_shared_changed(key, value, ...)
    if key == "ruby:bossfight" then sky.set_sky_tint(0.6, 0, 0, 0.3) end
    if previous then previous(key, value, ...) end
end
```

Put your mod's name in front of keys (`"ruby:..."`) so they don't clash with other mods.

Players who join a server must have the **same mods** as the server, because blocks are sent by name.

## L8. Mods working together, and saving data

<!-- NEW:POINTER l8-mods-working-together-and-saving-data -->
> **Newer way:** Mods share things by id through registries, and can change each other's blocks, recipes and loot without editing files. See [N1. Registries and ids](#n1-registries-and-ids) and [N2. Overrides](#n2-changing-things-you-do-not-own-overrides).
<!-- /NEW:POINTER l8-mods-working-together-and-saving-data -->

**Offering functions to other mods.** Put them in one global table named after your mod:

```lua
ruby = {}
function ruby.is_gem(name) return name == "ruby_block" or name == "ruby" end
```

**Using another mod's functions.** It might not be installed, so check first:

```lua
if survival then survival.register_food("ruby_candy", 2) end
```

The engine itself offers no gameplay tables: they come from whichever game and mods are loaded. Craft & Ruin's own mods (`games/craft_and_ruin/mods/`) offer `survival`, `survival.inventory`, `weather`, `doors`, `leafdecay` and `default_sounds`. The example `buckets` mod in the `mods/` folder offers `buckets`. Another game may offer none of these, so check before using one (`if survival then ... end`). `lua_api.txt` lists every table your loaded mods offer.

**Saving data with the world.** `engine.set_storage(key, text)` and `engine.get_storage(key)` keep text with the world, the same idea as Luanti's mod storage. Store numbers and lists as text:

```lua
-- save
engine.set_storage("ruby:spawn", string.format("%d,%d,%d", x, y, z))

-- load
local s = engine.get_storage("ruby:spawn")
if s then
    local x, y, z = s:match("(-?%d+),(-?%d+),(-?%d+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
end
```

## L9. Debugging when something goes wrong

1. **Read the console.** Lua errors show the file and line: `mods/ruby/init.lua:12: attempt to call a nil value (field 'regsiter_block')`. The Mods screen shows them too. One broken mod doesn't stop the others.
2. **Use `print`.** `print("[Ruby] clicked", x, y, z, block)` writes to the console.
3. **Press F3** in the game to see the block you're looking at, with its name, id and metadata.
4. **Check `lua_api.txt`.** If a function you're calling isn't listed there, your build doesn't have it. It also shows which hooks your mods define, which helps you find two mods fighting over one.
5. **Something stopped working after you added a mod?** It's almost always an unchained hook. Search your mods for `function on_` and check each one keeps `previous`.

<a id="reloading-mods"></a>**Seeing your changes without restarting.** Edit a mod's Lua file (or a picture, sound or model), then reload, and the world opens again with your changes, right where you were standing:

- <a id="fn-engine-reload_mods"></a>Type **`/reload`** in chat, or call `engine.reload_mods()` from a mod (it returns `true`, or `false` and why).
- **Automatically:** put `auto_reload_mods = true` in `settings.txt`. While you play, saving a file in the mods folders (`mods/`, the game's `mods/`, `lualib/`, `clientmods/`) reloads by itself, about a second after your editor finishes saving. Chat says which file changed.

What happens: the world is saved, every mod starts again from scratch (a fresh Lua state, blocks, items, textures, sounds, models and entities, exactly as when the game starts), and the world opens again. Your position and everything saved with the world (blocks, [storage](#l8-mods-working-together-and-saving-data), entities) are kept; anything a mod only held in Lua variables starts over, as it would after a restart.

It works in your own world: in singleplayer, or a LAN game you host while nobody else is connected. On someone else's server, the server's owner decides when its mods change. A [dedicated server](#17-multiplayer-and-servers) picks up changed mods when it restarts.

Common error messages:

| Message | What it usually means |
|---|---|
| `attempt to call a nil value (field 'x')` | a typo in a function name, or a function your build doesn't have |
| `attempt to index a nil value (global 'survival')` | the other mod isn't loaded (yet). Check `if survival then` or add `depends`. |
| `attempt to perform arithmetic on a nil value` | a function returned nothing; for example, `engine.get_player_state()` before the player exists |
| `'end' expected near <eof>` | a missing `end`. Count your `function`, `if` and `for` lines. |
| Nothing happens, no error | an unchained hook in another mod, or your hook's name is misspelled, so the engine never calls it |

## L10. Client mods: scripts for your own game

Everything so far has been about **game mods**: they decide how the game works, and every player on a server needs the same ones. Some things aren't the game's business at all, though: a minimap, waypoints, a light-level display, a chat helper. In many games you'd add those to your own copy of the game. BlockSmith has **client mods** for this, like Luanti's client-side mods (CSM).

| | Game mods (`mods/`, `games/<game>/mods/`) | Client mods (`clientmods/`) |
|---|---|---|
| Who has them | everyone on a server (the server's own) | only you |
| Where they run | the server and every player's game | only your game |
| What they can do | anything: blocks, rules, the world | look and show: draw on screen, read the world near you, read chat, add `.commands` |
| Can they change the world? | yes | no |
| Lua | the full game API (`engine.*`...) | a sandbox with the `client.*` API, `ui.*` and `sound.*` |
| Who switches them on | always on (the server owner chooses) | **you**, on the Mods screen: client mods are off until you switch them on. **The server** then decides what they may do there. |

**Your first client mod.** Make `clientmods/hello/init.lua` (the `clientmods` folder sits next to `mods`):

```lua
client.register_chat_command("hello", {
    description = "Say hello to yourself",
    func = function(param)
        return true, "Hello, " .. client.get_player_name() .. "!"
    end,
})

client.register_on_hud(function(W, H)
    ui.draw_text("Client mods work!", 10, H - 30, 0.3, 1, 1, 0.5)
end)
```

Open **Mods** on the title screen, find *hello* (marked *Client mod*), press **Enable** and restart the game. Client mods never run until you switch them on, so nothing you download runs by surprise. Then start a world and type `.hello`. Client mod commands start with a **dot**, so they never clash with the game's `/commands`, and they're never sent to the server. `.help` lists them.

**What's different from game mods:**
- **Register, don't define.** Client mods use `client.register_on_update(fn)`, `client.register_on_hud(fn)` and so on, instead of global hooks. Every mod's function runs, so there's nothing to chain.
- **A sandbox.** There's no `io`, no `os.execute` and no `require`. `client.dofile("file.lua")` loads files from the mod's own folder, while it loads. Saved data goes through `client.get_mod_storage()`.
- **Mistakes are contained.** If a callback errors, that callback stops, a red line in chat says which mod and why, and everything else carries on.

**The server decides.** Servers set five rules in `server.conf`, and your game keeps to them while you play there:

| Rule | Default | Meaning |
|---|---|---|
| `client_mods` | `true` | client mods run at all |
| `client_mods_chat` | `false` | they may send chat messages and commands for you (`client.send_chat_message`) |
| `client_mods_players` | `true` | they may see other players' names and positions (`client.get_players`) |
| `client_mods_block_range` | `64` | how far from you they can read blocks; 0 = any distance |
| `client_mods_messages` | `true` | they may send messages to the server's mods (`client.send_to_server`), which check them like anything from a player's game |

In singleplayer there are no limits. A LAN host has no limits either, and the friends who join get the host's `lan_client_mods...` settings (no limits unless changed). `client.get_rules()` tells your mod what's allowed right now. Plan for `nil`: when a block is out of range, `client.get_block` returns nil.

> **Honest games only.** The server can't see what runs in your game, so it can't *force* these rules. Like Luanti's, they're kept by the game itself, which stops honest client mods from becoming accidental cheats. Servers that need real protection must check things on the server, as BlockSmith already does for digging and game modes.

The complete client API is in [Reference §20](#20-client-mods). The example client mod `clientmods/minimap` is a complete one to copy from. Switch it on on the Mods screen, then press **M** to show or hide it, and use `.wp add home` to set a waypoint.

## L11. Screens and menus: how BlockSmith UI works

If you've modded Luanti, you know **formspecs**: you write a description of a window (`size[8,9] button[1,1;2,1;ok;OK]`), send it, and wait for a "fields" message when the player clicks something. BlockSmith works differently, and once you've seen it, it's simpler.

### Drawn every frame, by you

BlockSmith UI is **immediate mode**. While your screen is open, the engine calls your draw function every frame (60 times a second), and your function draws the whole screen from scratch: rectangles, text, pictures, buttons. There's no window object to create, update or destroy. To change what's shown, change your variables; the next frame draws it.

```lua
local count = 0
function draw_my_screen(W, H)                     -- the engine calls this every frame
    ui.draw_rect(100, 100, 300, 120, 0.1, 0.1, 0.1, 0.9)
    ui.draw_text("Clicked " .. count .. " times", 120, 150, 0.5, 1, 1, 1)
end
-- ...and when a click arrives, you change `count`. That's all "updating the UI" means.
```

Why this is nice:
- **What you see is always your data.** A stack count, a timer, a player list: draw it from your variables, and it's never out of date.
- **No messages back and forth.** Clicks arrive as a function call with the mouse position. You check what's there, and do something.
- **Anything goes.** Animations, hover effects and live previews are just more drawing.

### Three places UI can go

| | what | how |
|---|---|---|
| **HUD** | always on screen while playing: hearts, a compass, a timer | define `render_hud(W, H)`. It's only drawn, never clicked. [C11](#c11-a-hud-piece) |
| **In-game screen** | a window over the world that takes the mouse: a chest, a shop, a notice board | one shared slot: `render_inventory` + `handle_inventory_click` + friends. **Easiest: the `ui_kit` library**, below. [C12](#c12-your-own-screen) |
| **Menus** | the title screen's pages and the pause menu: Settings, Singleplayer, Multiplayer, Mods | replace the engine's own: `render_pause_menu`, `render_settings`... [§14](#14-ui-menus-and-screens) |

### The quickest way: `ui_kit` (BlockSmith's formspecs)

BlockSmith comes with `lualib/ui_kit.lua`, a small library that gives you formspec-style building blocks (buttons, labels, text fields, checkboxes, sliders, lists, item slots, pictures, tooltips) and does all the plumbing for you: opening, closing, scaling, typing, scrolling, and sharing the screen slot with other mods.

```lua
local kit = require("ui_kit")

local greeting = kit.form{
    id = "hello:greeting", width = 10, height = 4, title = "Hello!",
    draw = function(f, state)
        f:label(0, 0, "What's your name?")
        state.name = f:field("name", 0, 1, 10, 1, state.name, { placeholder = "Type here" })
        if f:button("ok", 6, 2.75, 4, 1, "Say hi") then
            engine.send_chat("Hi, I'm " .. (state.name or "?"))
            f:close()
        end
    end,
}

-- Open it with /hello
chat.register_command("hello", "/hello", "Says hello")
local previous = on_chat_command
function on_chat_command(text, ...)
    if text == "hello" then greeting:open({}) return true end
    if previous then return previous(text, ...) end
end
```

Here's what happens:
- `kit.form{...}` describes the form once: its size in **units** (here 10 × 4) and a `draw` function.
- Each frame while it's open, `draw(f, state)` runs. `f:label`, `f:field` and `f:button` draw a widget **and** report what the player did with it: the field returns its current text, and the button returns `true` on the frame it's clicked.
- `state` is your table. It's kept while the form is open, and it's where typed text and choices live.
- **Units, not pixels.** The kit picks a unit size that fits the window, so the form looks the same at any resolution. `(0, 0)` is the top-left below the title.

Formspec elements and their `ui_kit` equivalents:

| Luanti formspec | ui_kit |
|---|---|
| `size[w,h]` | `kit.form{ width = w, height = h }` |
| `label[x,y;text]` | `f:label(x, y, text)` (and `f:text(x, y, w, text)` for wrapped paragraphs) |
| `button[x,y;w,h;name;label]` | `if f:button("name", x, y, w, h, "label") then ... end` |
| `field[x,y;w,h;name;label;default]` | `state.v = f:field("name", x, y, w, h, state.v)` |
| `pwdfield[...]` | `f:field(..., { password = true })` |
| `checkbox[x,y;name;label;selected]` | `state.on = f:checkbox("name", x, y, "label", state.on)` |
| `scrollbar` | `state.v = f:slider("name", x, y, w, state.v, { min = 0, max = 100 })` |
| `textlist[...]` | `state.i = f:list("name", x, y, w, h, items, state.i)` |
| `item_image[x,y;w,h;item]` / `list[...]` | `f:item(x, y, size, "item_name", { count = 5 })` |
| `image[x,y;w,h;file]` | `f:image(x, y, w, h, "file.png")` |
| `tooltip[...]` | `{ tooltip = "..." }` on most widgets, or `f:tooltip(x, y, w, h, text)` |
| receiving `fields` | the widget's return value, on the same line |

### Going further: windows, drag and drop, any screen

The same kit also has what you need for UI that behaves like a computer's:
- **windows** the player moves, resizes, stacks, minimizes and closes, plus frameless panels for taskbars;
- **drag and drop**: an inventory becomes rearrangeable by giving its slots `drag` and `drop`;
- **scroll areas, desktop icons (double-click), right-click menus**, the right mouse cursor over each thing, copy and paste in text fields;
- **`kit.embed`**, to use all of it in any screen: the HUD, the creative inventory, menus.

See [§14.6](#146-ui_kit-windows-drag-and-drop-and-the-kit-in-any-screen), the `ui_showcase` mod (type `/uikit` in game: every feature in one desktop), and two complete examples: [C20](#c20-a-rearrangeable-inventory-drag-and-drop) (a backpack) and [C21](#c21-a-laptop-with-its-own-desktop-windows) (a laptop with a desktop). Underneath, the engine gives every screen shapes and clipping ([§14.2](#142-drawing)) and the mouse, wheel, keys and typing of each frame ([§14.3](#143-mouse-and-keyboard)), if you'd rather build your own.

### Doing it by hand

`ui_kit` is plain Lua on top of the engine's `ui.*` functions, and you can use those directly for anything it doesn't cover: a custom layout, a mini-game, a map. Three things to know:
1. **One function decides the layout, and both drawing and clicking use it.** Then a click always lands on what's drawn.
2. **`ui.draw_text`'s `y` is the text's baseline**, the line the letters sit on, not its top. To put text with its top at `y`, draw it at `y + ui.text_height(scale)`.
3. **The in-game screen slot is shared** with the survival inventory and other mods, so chain every hook and only act while your screen is open. [C12](#c12-your-own-screen) shows it.

The full list of drawing functions, input, keys and hooks is in [Reference §14](#14-ui-menus-and-screens).

## L12. The Lua API: tables, functions and context

The **Lua API** is the set of functions and values that the engine and loaded mods make
available to Lua. It is not one giant module: BlockSmith exposes named tables such as
`engine`, `world`, `ui`, `chat` and `sound`; game mods may add their own tables such as
`survival` or `doors`; and the engine calls global hooks such as `on_update`.

### Three kinds of interface

| Kind | Example | Who calls it |
|---|---|---|
| **Function on an API table** | `engine.get_block_name(x, y, z)` | Your mod calls it to ask the engine to do something or return data. |
| **Hook** | `function on_block_broken(...) ... end` | Your mod defines it; the engine calls it when that event happens. Save and call the previous hook when replacing one. |
| **Object method** | `chunk:set_block(x, y, z, id)` or `region:get(x, y, z)` | The engine gives your code an object for a particular operation; the methods are valid only for that object and context. |

These are different contracts. For example, `engine.register_item_use(name, fn)` registers
a callback through an engine function, while `on_right_click_block` is a global hook shared
by all game mods. `chunk:set_block` changes the chunk being generated; it is not the same
operation as `engine.set_block` in a running world.

### Native API namespaces

Across the game and client-mod Lua states, the engine provides these families. The exact
tables and functions available depend on the context; use the reference sections and the
generated `lua_api.txt` for the game build you are running.

| Table or interface | Use it for | Read next |
|---|---|---|
| `engine.*` | Core engine operations: content registration, block and player queries, world changes, storage, multiplayer, settings and game flow. | [Blocks](#3-blocks-and-items), [changing the world](#4-changing-the-world), [multiplayer](#17-multiplayer-and-servers) |
| `world.*` | World-level utilities such as caves, regions and schematics. These still act on the authoritative world when they change it. | [Changing the world](#4-changing-the-world), [dimensions](#22-dimensions) |
| `chunk:*` | Read or write the chunk buffer during `generate_chunk`; coordinates are local to that chunk. | [World generation](#5-world-generation) |
| `ui.*` | Drawing, screen input and interface helpers in the player's game. | [UI](#14-ui-menus-and-screens) |
| `hotbar.*` | Read and change the local player's hotbar and creative inventory. | [Hotbar](#15-hotbar) |
| `chat.*` | Register chat commands and send chat messages. | [Chat commands](#8-chat-commands) |
| `sky.*`, `clouds.*`, `fog.*`, `underwater.*` | Set the sky, weather presentation, fog and underwater appearance. | [Sky and weather](#9-sky-weather-fog-clouds-underwater) |
| `sound.*` | Play and inspect sounds available to the game. | [Sound](#12-sound) |
| `menu.*` | Read or change the selected game and menu state. | [Engine screens and settings](#18-engine-screens-and-settings) |
| `client.*` | The separate, restricted API for client mods. It is not the game-mod `engine.*` API. | [Client mods](#20-client-mods) |

Game mods can also publish their own global tables. Those are **mod APIs**, not engine APIs:
`survival.register_food` exists only when the survival mod has loaded; `buckets.register`
exists only when the buckets mod has loaded. Check the table before calling it, and declare a
dependency in `mod.conf` when your mod requires it. The generated API reference lists the
tables that actually loaded in that game.

### Player presentation

| Call | What it does |
|---|---|
| `engine.set_dig_speed(factor)` | How fast this player digs: 1 is normal, 1.2 is a fifth faster. Reset on leaving the world. |
| `engine.set_player_hidden(on)` | Hides this player's body from everyone (the name tag stays). Reset on leaving the world. |

`riding.apply` takes `control = function(self, rider, input, dt) return input end`, so a mod can decide what steers a mount.

### One API, different execution contexts

The same mod may be loaded in the player's game, on the authority (singleplayer, LAN host or
dedicated server), and on background world-generation threads. Those contexts do not have
the same job:

| Context | Typical work | Important boundary |
|---|---|---|
| **Authority** | Validate player actions, change blocks, run game rules, save world data. | Only the authority should make a gameplay change that must happen once. Check `engine.is_authority()`. |
| **Player's game** | Draw the HUD, play sounds, handle local input, show menus. | A display or inventory change here is local; it does not grant items or change the server's world. |
| **World generator** | Fill a new chunk deterministically from the seed and coordinates. | Runs on worker threads with their own Lua state. Use `chunk:*`; do not rely on UI, sound, hotbar or runtime world calls. Check `engine.is_world_generator()`. |
| **Client mod** | Read allowed nearby data and add local presentation or chat helpers. | It uses `client.*` in a sandbox and cannot make authoritative world changes. The server may restrict what it can read or send. |

`engine.is_server()` answers whether this Lua state is the dedicated server. It is not a
replacement for `engine.is_authority()`: the singleplayer game and a LAN host are authorities
too. Use the narrowest check for the decision you are making.

**A client call is not automatically a server call.** A joined player's `engine.set_block`
cannot be used to bypass server checks. Use the request or message API intended for that
action, then validate the request on the authority. For example, `engine.request_harvest`
asks the server to process a harvest; `engine.send_to_server(channel, data)` delivers data to
the server mods, where `on_mod_message` receives it. Treat every message as untrusted input:
check the player, range, rate, item and current world state before changing anything.

### Reading signatures and return values

- **Square brackets mean optional arguments** in this guide:
  `world.move_region(p1, p2, offset [, { seconds = 1.5 }])`. They are notation, not Lua
  syntax. `...` in an example means other
  arguments are passed through or omitted from the excerpt.
- **Lua can return more than one value.** Capture each one explicitly:
  `local ok, reason = engine.set_world_mod(world, id, enabled)`.
- **`nil` usually means there is no value**, such as no block definition or no loaded player.
  A function that can fail may return a reason as another value; check the function's entry
  rather than treating every `nil` the same way.
- **A successful setter may return a boolean.** Use it when the operation can be refused or
  has a precondition; for example, `engine.set_waterlogged` reports whether it changed the
  block.
- **Coordinates are block coordinates** unless the function says otherwise. `x` and `z`
  span the ground; `y` is up. Chunk methods use chunk-local `x` and `z`, while world
  functions use world coordinates.
- **Registration is usually load-time work.** Register blocks, callbacks and definitions at
  the top level of your mod. Read or change a world only from a hook or a callback where a
  world exists.

### Find the exact API in your running build

The function index in Part 3 is a navigable map, not a promise that every API exists in every
game or Lua state. At startup, the engine writes `lua_api.txt` beside the game executable.
It lists the native function tables, hooks defined by loaded mods, APIs those mods offer to
one another, and registered blocks and fluids. Run `engine.write_api_reference()` to rewrite
it after mods have loaded.

When a call is missing:

1. Check the spelling and table name in `lua_api.txt`.
2. Check that the mod which provides a mod API is installed, enabled and loaded before yours.
3. Check that the function is available in this context (game, authority, generator or client
   mod).
4. Check its return values and any required hook or registration order in its reference
   section.

If you are writing a library for other mods, publish a small, stable table and document its
arguments, return values, side effects and required dependency. Keep engine APIs and optional
mod APIs clearly separate so a game can replace a mod without pretending the engine provides
its functions.

---

# Part 2: Cookbook

Complete, working examples. Each one is a whole mod: make a folder in `mods/`, paste the code into `init.lua`, and add the pictures it names. Swap in your own names and numbers.

All of them follow the rules from Part 1: they register at load time, chain every hook, and check `engine.is_authority()` before changing the world on their own.

## C1. A decorative block with different faces

A carved stone block with its own top, bottom and sides, stone sounds, and a recipe.

```lua
engine.register_block("carved_stone", 1, 1, 1, {
    top    = "carved_stone_top.png",
    bottom = "carved_stone_top.png",
    sides  = "carved_stone_side.png",
}, nil, {
    hardness = 1.5, tool = "pickaxe", needs_tool = true,   -- like stone
})

-- Sounds: borrow the stone set from default_sounds, if it's installed
if default_sounds then
    engine.override_block("carved_stone", { sounds = default_sounds.sets.stone })
end

-- 4 stone in a square make 4 carved stone (needs the survival mod)
if survival then
    survival.register_craft({ output = "carved_stone", count = 4,
        recipe = { { "stone", "stone" },
                   { "stone", "stone" } } })
end
```

**Variations:**
- **A see-through block** (glass): add `transparent = true`.
- **Leaves-style cut-out holes:** use `cutout = true` instead. It's faster and has no blending.
- **A flower:** `pattern = "plantlike", walkable = false, transparent = true`.
- **Falls like sand:** `gravity = true`.
- **Hidden from the creative menu:** `in_creative = false`.

## C2. A glowing ore that generates underground

An ore that gives off a dim red light, needs a pickaxe, drops a gem, and appears in stone below y = 40.

```lua
engine.register_block("ruby_ore", 1, 1, 1, "ruby_ore.png", nil, {
    hardness = 3, tool = "pickaxe", needs_tool = true,
    drops = "ruby",
    light = 5, light_color = { 255, 60, 60 },      -- a faint red glow in caves
})
engine.register_block("ruby", 1, 1, 1, "ruby.png", nil, { inventory_image = "ruby.png" })

-- World generation: sprinkle ore into the stone after the game's terrain is made.
local seed = 0
local previous_seed = set_world_seed
function set_world_seed(s, ...)
    seed = s
    if previous_seed then previous_seed(s, ...) end
end

local previous_generate = generate_chunk
function generate_chunk(chunk, cx, cz, ...)
    if previous_generate then previous_generate(chunk, cx, cz, ...) end   -- terrain first

    local stone = engine.get_block_id("stone")
    local ore = engine.get_block_id("ruby_ore")
    if stone == 0 or ore == 0 then return end

    -- The same chunk must always get the same ore, so seed the dice from the world seed
    -- and the chunk's position (never from the clock).
    math.randomseed(math.floor(seed) ~ (cx * 73856093) ~ (cz * 19349663))

    for _ = 1, 6 do                                   -- 6 veins per chunk
        local x, y, z = math.random(0, 15), math.random(5, 40), math.random(0, 15)
        for _ = 1, math.random(3, 6) do               -- 3 to 6 blocks per vein
            if chunk:get_block(x, y, z) == stone then chunk:set_block(x, y, z, ore) end
            x = math.min(15, math.max(0, x + math.random(-1, 1)))
            y = math.min(255, math.max(1, y + math.random(-1, 1)))
            z = math.min(15, math.max(0, z + math.random(-1, 1)))
        end
    end
end
```

**Things to know:**
- `generate_chunk` runs on background threads. Use only `engine.get_block_id`, the `chunk` functions and maths there.
- <a id="fn-chunk-keep_caves_out"></a>`chunk:keep_caves_out(x1, y1, z1, x2, y2, z2)`: the cave carver leaves those cells alone (local coordinates, clipped to the chunk). For buildings your generator puts underground, so caves do not eat through their walls.
- Chunks that were already generated keep what they had. Explore new land to see your ore.
- Caves are carved *after* `generate_chunk`, so some ore ends up in cave walls.

## C3. A lamp you switch on and off

Right-click a lamp to toggle it. "On" and "off" are two separate blocks, and the "on" one gives off light.

```lua
engine.register_block("ruby_lamp", 1, 1, 1, "ruby_lamp_off.png", nil, { hardness = 0.3 })
engine.register_block("ruby_lamp_on", 1, 1, 1, "ruby_lamp_on.png", nil, {
    hardness = 0.3,
    light = 15, light_color = "#ff8080",
    drops = "ruby_lamp",            -- breaking a lit lamp gives the normal lamp
    in_creative = false,
})

local SWITCH = { ruby_lamp = "ruby_lamp_on", ruby_lamp_on = "ruby_lamp" }

local previous = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    local other = SWITCH[block]
    -- Sneak + right-click with a block in hand places against the lamp instead
    local holding = held and held ~= "" and held ~= "air"
    if other and not (sneaking and holding) then
        if not repeat_click then                  -- one toggle per click, not every 0.2 s
            engine.set_block(x, y, z, other)
            sound.play("default_place", { pos = { x + 0.5, y + 0.5, z + 0.5 } })
        end
        return true                               -- handled: don't place the held block
    end
    if previous then return previous(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end
```

This works in multiplayer as written: a change made in response to the player's own click is sent to the server like their own building, and the server checks it. Light updates by itself.

**Variation: one block, metadata for the state.** If the off and on states don't need different light, keep one block and store the state in its metadata with `engine.set_block_meta(x, y, z, "my_block", meta ~ 1)` (`~` flips bit 1). The doors mod works this way.

## C4. Food

An apple pie that restores 4 hunger points (two drumsticks). The survival mod does the eating: right-click with it in hand.

```lua
engine.register_block("apple_pie", 1, 1, 1, "apple_pie.png", nil, { inventory_image = "apple_pie.png" })

if survival then
    survival.register_food("apple_pie", 4, 3)     -- food points, saturation
    survival.register_craft({ type = "shapeless", output = "apple_pie",
        recipe = { "apple", "apple", "wheat" } })
end
```

- **Food points:** 2 = one drumstick. A full bar is 20.
- **Saturation:** how long it keeps you full. Leave it out for food × 0.6.
- You can't eat when your hunger bar is full.

## C5. A tool

A ruby pickaxe that digs pickaxe blocks 8 times faster than a hand.

```lua
engine.register_block("ruby_pickaxe", 1, 1, 1, "ruby_pickaxe.png", nil, {
    inventory_image = "ruby_pickaxe.png",
    tool_type = "pickaxe",      -- digs blocks whose `tool` is "pickaxe" faster...
    tool_speed = 8,             -- ...this many times faster than a hand
})

if survival then
    survival.register_craft({ output = "ruby_pickaxe", recipe = {
        { "ruby", "ruby",  "ruby" },
        { "",     "stick", ""     },
        { "",     "stick", ""     },
    } })                        -- 3x3: craft it at a workbench
end
```

- A block's `tool` says which tool type helps. With `needs_tool = true`, digging it without that tool is 3.3 times slower and drops nothing.
- Other tool types: `"axe"`, `"shovel"`, and `"shears"` (shears make leaves drop themselves).
- For complete control of dig times, define the `get_dig_time(block, item)` hook. See [Reference §11](#11-survival-health-hunger-digging).

## C6. Armour

A ruby helmet that goes in the head slot of the survival inventory and blocks 12% of damage.

```lua
engine.register_block("ruby_helmet", 1, 1, 1, "ruby_helmet.png", nil, { inventory_image = "ruby_helmet.png" })

if survival then
    survival.register_equipment("ruby_helmet", "head", { armor = 3 })   -- 3 points x 4% = 12%
    survival.register_craft({ output = "ruby_helmet", recipe = {
        { "ruby", "ruby", "ruby" },
        { "ruby", "",     "ruby" },
    } })

    survival.on_equip(function(slot, item)
        if slot == "head" and item == "ruby_helmet" then chat.send("You feel protected.") end
    end)
end
```

Slots: `pet`, `head`, `glove_left`, `chest`, `glove_right`, `feet`, `legs`, `backpack`.

**Showing it on your own screen.** A screen that draws the player with [`ui.draw_player_preview`](#fn-ui-draw_player_preview) can dress the figure with its `worn` option:

```lua
ui.draw_player_preview(x, y, w, h, yaw, nil, { worn = true })                               -- what you have on
ui.draw_player_preview(x, y, w, h, yaw, nil, { worn = { head = "ruby_layer_1.png" } })      -- try a piece on
```

## C7. Crafting recipes

<!-- NEW:POINTER c7-crafting-recipes -->
> **Newer way:** Give every recipe an id with `recipes.register("mymod:name", {...})` so it can be removed or changed later, or write recipes as JSON. `survival.register_craft` still works. See [N5. Recipes](#n5-recipes) and [C31](#c31-a-recipe-pack-in-json-no-lua-logic-at-all).
<!-- /NEW:POINTER c7-crafting-recipes -->

```lua
if not survival then return end      -- no survival mod, no crafting

-- Shaped: the pattern must match (mirrored also works). "" = an empty square.
survival.register_craft({ output = "torch", count = 4, recipe = {
    { "coal"  },
    { "stick" },
} })

-- Shapeless: the ingredients can be anywhere in the grid
survival.register_craft({ type = "shapeless", output = "mushroom_stew",
    recipe = { "bowl", "mushroom_red", "mushroom_brown" } })
```

- **Where a recipe can be made.** The inventory's grid is 2×2 and the workbench's is 3×3, and a recipe is matched by its shape wherever it sits in the grid. So small recipes (up to 2×2) can be made in the inventory **and** at a workbench, and bigger ones (up to 3×3) only at a workbench.
- **`station`** says where a recipe may be made, even a small one: `station = "workbench"` (only there), `station = "inventory"` (only in the 2×2 inventory), or a list, `station = { "workbench", "my_forge" }`. Without it: anywhere the recipe fits.
- `survival.find_recipe(cells, w, station)` returns what a `w` × `w` grid (`cells`: `w*w` names, row by row, `""` = empty) would make at a station: `output, count`, or `nil`. `survival.list_recipes([station])` lists the recipes that can be made at a station (`output`, `count`, `width`, `height`, `rows` or `items`, `stations`), for recipe books.
- Make your own crafting table: `survival.register_workbench("ruby_table")`. Right-clicking that block then opens the 3×3 grid.
- Shift-click the output to craft as many as you can.

## C8. A jump pad

Step on it and you're launched into the air. This uses `on_update`, which runs every frame, to check what's under the player.

```lua
engine.register_block("jump_pad", 1, 1, 1, { top = "jump_pad_top.png", bottom = "jump_pad_side.png",
                                             sides = "jump_pad_side.png" }, nil, { hardness = 1 })

local cooldown = 0
local previous_update = on_update
function on_update(dt, ...)
    if previous_update then previous_update(dt, ...) end

    cooldown = math.max(0, cooldown - dt)
    local p = engine.get_player_state()
    if not p or not p.on_ground or cooldown > 0 then return end

    local under = engine.get_block_name(math.floor(p.x), math.floor(p.y - 0.1), math.floor(p.z))
    if under == "jump_pad" then
        engine.add_player_velocity(0, 18, 0)
        sound.play("default_place", { pitch = 1.6 })
        cooldown = 0.5
    end
end
```

`engine.add_player_velocity` works in singleplayer and for a LAN host. When you've joined a server, your movement is checked by the server, so it returns `false` and nothing happens.

## C9. An item that does something

A teleport wand: right-click a block to jump on top of it, with a sound and a hand swing.

```lua
engine.register_block("teleport_wand", 1, 1, 1, "teleport_wand.png", nil, {
    inventory_image = "teleport_wand.png",
})

engine.register_item_use("teleport_wand", function(pointed)
    if not pointed.under or pointed.repeat_click then return false end   -- no block, or button held
    local u = pointed.under
    engine.set_player_position(u.x + 0.5, u.y + 1, u.z + 0.5)
    engine.swing_hand()
    sound.play("ruby_teleport")                                     -- ruby_teleport.ogg
    return true
end)
```

What `pointed` holds:
- `pointed.under` is the block you're looking at, `{ x, y, z, name }`, or nil.
- `pointed.above` is the empty space in front of the face you clicked, `{ x, y, z }`. Place blocks there.
- `pointed.fluid` is the fluid you're looking at, if any.
- `pointed.slot` and `pointed.count` are the hotbar slot and how many you have. Use `hotbar.set_slot(pointed.slot, name, count - 1)` to use one up.

## C10. A chat command with arguments and permissions

`/setwarp name` saves a place and `/warp name` takes you back to it. Only operators may set warps on a server.

```lua
chat.register_command("warp", "/warp <name>", "Go to a saved place")
chat.register_command("setwarp", "/setwarp <name>", "Save this place (operators)")

local function key(name) return "warps:" .. name end

local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    local say = reply or function(t) chat.send(t, 0.6, 0.9, 1) end
    local cmd, arg = text:match("^(%S+)%s*(%S*)")

    if cmd == "setwarp" then
        if not is_operator then say("Only operators can set warps.") return true end
        if arg == "" then say("Usage: /setwarp <name>") return true end
        local x, y, z = engine.get_player_position()
        engine.set_storage(key(arg), string.format("%.1f,%.1f,%.1f", x, y, z))
        say("Warp '" .. arg .. "' saved.")
        return true
    elseif cmd == "warp" then
        local s = engine.get_storage(key(arg))
        if not s then say("No warp called '" .. arg .. "'.") return true end
        local x, y, z = s:match("([^,]+),([^,]+),([^,]+)")
        engine.set_player_position(tonumber(x), tonumber(y), tonumber(z))
        return true
    end

    if previous then return previous(text, player, is_operator, reply, ...) end
    return false
end
```

- `text` arrives without the `/`: `"setwarp home"`.
- `is_operator` is always true in singleplayer.
- `reply` answers just the player who typed the command (on a server). In singleplayer it can be nil, hence `say`.
- In multiplayer, commands your game doesn't handle (`return false`) are sent on to the server. Its mods get the same call there.

## C11. A HUD piece

A compass in the top-right corner that shows which way you're facing and your coordinates.

```lua
local DIRECTIONS = { "East", "South-east", "South", "South-west", "West", "North-west", "North", "North-east" }

local previous_hud = render_hud
function render_hud(W, H, ...)
    if previous_hud then previous_hud(W, H, ...) end    -- keep the hearts, hunger and other HUD pieces

    local p = engine.get_player_state()
    if not p then return end
    local i = math.floor(((p.yaw % 360) + 22.5) / 45) % 8 + 1   -- yaw 0 = east (+x)
    local line1 = DIRECTIONS[i]
    local line2 = string.format("%d, %d, %d", math.floor(p.x), math.floor(p.y), math.floor(p.z))

    local scale = 0.35
    local w = math.max(ui.text_width(line1, scale), ui.text_width(line2, scale)) + 16
    local h = ui.text_height(scale) * 2 + 14
    local x, y = W - w - 10, 10
    ui.draw_rect(x, y, w, h, 0, 0, 0, 0.45)
    ui.draw_text(line1, x + 8, y + 5, scale, 1, 1, 0.6)
    ui.draw_text(line2, x + 8, y + 9 + ui.text_height(scale), scale, 1, 1, 1)
end
```

- `render_hud` runs every frame while you're in the game. Keep it light: no file reads, no `engine.find_texture`.
- `W` and `H` are the window's size in pixels. Place things relative to them so the HUD fits any window.
- To place something next to the hotbar, `local bx, by, bw, bh = hotbar.get_rect(W, H)`.
- Pictures: `ui.draw_image("compass.png", x, y, 32, 32)`. Look up its path while your mod loads, as in [L6](#l6-pictures-sounds-and-models-how-files-are-found).
- For timers, scoreboards and titles a **server** shows to its players, use the `hud` library instead: [C22](#c22-a-minigame-hud-timers-scoreboards-and-titles).

## C12. Your own screen

A notice board you can write on: right-click it to open a screen showing the notes. Each note needs a name and a message, and the board shows the newest notes first. The mouse is freed while it's open, and E or Escape closes it.

### With `ui_kit` (recommended)

```lua
local kit = require("ui_kit")
engine.register_block("notice_board", 1, 1, 1, "notice_board.png", nil, { hardness = 1, tool = "axe" })

local notes = {}                      -- { { name = ..., text = ... }, ... }, newest first

local board = kit.form{
    id = "notice:board", width = 14, height = 8, title = "Town notice board",
    draw = function(f, state)
        -- The notes, as a scrolling list
        local rows = {}
        for i, n in ipairs(notes) do rows[i] = n.name .. ": " .. n.text end
        if #rows == 0 then rows[1] = { text = "(nothing yet - be the first!)", color = { 0.6, 0.6, 0.65 } } end
        f:list("notes", 0, 0, 14, 4.5, rows, nil)

        -- Writing one
        state.name = f:field("name", 0, 5, 4, 1, state.name, { placeholder = "Your name", max_length = 16 })
        local submitted
        state.text, submitted = f:field("text", 4.5, 5, 9.5, 1, state.text, { placeholder = "Your note", max_length = 80 })
        local ready = (state.name or "") ~= "" and (state.text or "") ~= ""
        if f:button("pin", 9.5, 6.75, 4.5, 1, "Pin it", { disabled = not ready, tooltip = "Adds your note" })
           or (submitted and ready) then
            table.insert(notes, 1, { name = state.name, text = state.text })
            state.text = ""
        end
        if f:button("close", 0, 6.75, 3, 1, "Close") then f:close() end
    end,
}

local previous_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if block == "notice_board" and not sneaking then
        if not repeat_click then board:open({}) end
        return true
    end
    if previous_right_click then return previous_right_click(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end
```

That's the whole mod. The kit opens the screen, frees the mouse, sends typing to the focused field (so typing "e" doesn't close it), scrolls the list with the wheel, and closes on E or Escape. It also passes everything on to the survival inventory and other mods when the board isn't open.

To keep the notes when the game restarts, save them with `engine.set_storage("notice:notes", ...)` (one string; join the notes with a separator) and load them when the mod starts. In multiplayer, each player's game has its own `notes`; sharing a board between players needs the server to keep it (see [§17](#17-multiplayer-and-servers)).

### By hand, without the kit

This is what the kit does for you, shown for a simple board with a Close button. Use it to understand the engine's screen slot, or for a screen the kit can't make.

```lua
engine.register_block("notice_board", 1, 1, 1, "notice_board.png", nil, { hardness = 1, tool = "axe" })

local open = false
local function set_open(on)
    open = on
    engine.set_inventory_open(on)          -- the engine frees or captures the mouse
end

-- Where the panel and button are, for drawing and for clicks alike
local function layout(W, H)
    local w, h = 360, 200
    local x, y = (W - w) / 2, (H - h) / 2
    return { x = x, y = y, w = w, h = h, bx = x + w / 2 - 60, by = y + h - 44, bw = 120, bh = 30 }
end

local previous_render = render_inventory
function render_inventory(W, H, ...)
    if not open then
        if previous_render then return previous_render(W, H, ...) end
        return
    end
    local L = layout(W, H)
    ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.5)                          -- dim the world
    ui.draw_rect(L.x, L.y, L.w, L.h, 0.22, 0.16, 0.10, 0.95)         -- the board
    -- (text y is the baseline: top + the capital height puts the text's top at `top`)
    ui.draw_text("Town notice", L.x + 16, L.y + 14 + ui.text_height(0.5), 0.5, 1, 0.9, 0.6)
    ui.draw_text("No digging under the church.", L.x + 16, L.y + 60 + ui.text_height(0.35), 0.35, 1, 1, 1)

    local mx, my = ui.get_mouse()
    local hover = mx >= L.bx and mx < L.bx + L.bw and my >= L.by and my < L.by + L.bh
    ui.draw_button(L.bx, L.by, L.bw, L.bh, hover and "hover" or "normal")
    local r, g, b = ui.get_button_text_color(hover)
    local label, s = "Close", 0.35
    ui.draw_text(label, L.bx + (L.bw - ui.text_width(label, s)) / 2,
                 L.by + (L.bh + ui.text_height(s)) / 2, s, r, g, b)    -- centred: baseline below the middle
end

local previous_click = handle_inventory_click
function handle_inventory_click(mx, my, W, H, ...)
    if not open then
        if previous_click then return previous_click(mx, my, W, H, ...) end
        return false
    end
    local L = layout(W, H)
    if mx >= L.bx and mx < L.bx + L.bw and my >= L.by and my < L.by + L.bh then set_open(false) end
    return true
end

-- E and Escape: close ours if it's open, otherwise let the survival inventory have the key
local previous_toggle = toggle_main_inventory
function toggle_main_inventory(...)
    if open then set_open(false) return false end
    if previous_toggle then return previous_toggle(...) end
    return false
end

local previous_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if block == "notice_board" and not sneaking then
        if not repeat_click then set_open(true) end
        return true
    end
    if previous_right_click then return previous_right_click(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end
```

A hand-made screen that takes typing also chains `handle_inventory_key` (returning `true` while a box has focus) and `on_char_input`; one with a scrolling list chains `handle_inventory_scroll`. See [§14.4](#144-where-ui-goes) and [§14.6](#147-patterns-and-mistakes).

**Menus** (the pause menu, Settings and the like) are replaced instead: define `render_pause_menu` and its `handle_pause_click`. See [Reference §14](#14-ui-menus-and-screens).

## C13. A new weather

A sandstorm: orange sky, dim light, sideways dust and wind. The weather mod decides when it comes; you only describe it.

```lua
if not weather then return end

weather.register("sandstorm", {
    light = 0.7,                              -- sunlight: 1 = normal
    sky_tint = { 0.8, 0.6, 0.4, 0.6 },        -- r, g, b, strength
    precipitation = {
        type = "dust", texture = "sand.png",  -- any picture as particles
        intensity = 0.8, streaks = false,
        fall_speed = 2, size = 0.08,
    },
    wind = { 8, 1 },                          -- x, z
    chance = 5,                               -- how often it's picked (rain is about 20)
    duration = { 120, 300 },                  -- seconds, picked at random between these
    sound = "sandstorm_loop", sound_gain = 0.5,
})

weather.on_change(function(old, new)
    if new == "sandstorm" then chat.send("A sandstorm is coming!", 1, 0.7, 0.3) end
end)
```

Try it with `/weather sandstorm`. The weather mod already sends the change to everyone in multiplayer.

## C14. A mob with a model and an animation

A cow that wanders around, plays its walk animation, runs away when you hit it, and drops beef when it dies. Make the model and animation in Blockbench: export the model as *Bedrock Geometry* (`cow.geo.json`) and the animations with *Export Bedrock Animations* (`cow.animation.json`). Put both in your mod's `models/` folder and the skin in `textures/`. (Or skip the exporting: put the `cow.bbmodel` Blockbench saves in `models/` and use `model = "cow.bbmodel", animations = "cow.bbmodel"` with no `texture`; its own picture is used.) Build it facing north (-z), the way Blockbench starts a Bedrock entity.

```lua
entities.register("mymod:cow", {
    hitbox = { 0.9, 1.4 },                      -- width, height in blocks
    health = 10,
    model = "cow.geo.json", texture = "cow.png", animations = "cow.animation.json",
    drops = { { "beef", 1, 3 } },               -- item, fewest, most

    on_spawn = function(self)
        self.timer = 0                           -- your own fields: self stays the same table
    end,

    on_step = function(self, dt)                 -- every tick
        if self.panic and self.panic > 0 then    -- just hit: run
            self.panic = self.panic - dt
            if self:path_state() ~= "following" then self:wander(8, 3) end   -- run somewhere
            self:set_animation("walk", 2)        -- twice as fast
            return
        end
        self.timer = self.timer - dt
        if self.timer <= 0 and self:path_state() ~= "following" then
            self.timer = math.random(3, 7)       -- every few seconds: go somewhere else
            if math.random() < 0.5 then self:wander(10, 1) end   -- a spot it can reach, round trees
        end
        self:set_animation(self:path_state() == "following" and "walk" or "idle")
    end,

    on_punch = function(self, player, item, damage)
        self.panic = 3
        self:stop()
        -- return true here to stop the engine taking the damage and knocking it back
    end,
})

-- Cows spawn by themselves on grass in daylight, a few at a time
entities.register_spawn({ name = "mymod:cow", on = { "grass" }, min_light = 9, sky = true,
                          chance = 0.25, group = { 2, 4 }, max_nearby = 6 })
```

**Things to know:**
- **Yaw** is in degrees. Yaw 0 faces +x (east), 90 faces +z (south).
- **The engine does the hard parts:** finding a way round trees and walls (`wander`, `go_to`), gravity, bumping into blocks, bumping into each other and into players (overlapping mobs are nudged apart), jumping 1-block steps, floating in water, knockback, the red flash when hit, saving, and showing it to every player in multiplayer.
- **Each cow animates on its own.** Animations play from when you set them, so cows walk out of step.
- **Spawn one yourself:** `entities.spawn("mymod:cow", x, y, z)`.
- The example `mobs` mod in the `mods/` folder has a full cow and a zombie (one that chases you and burns in the sun) to copy from. Everything is in [Reference §13a](#13a-mobs-and-other-entities).

### Turning bones from Lua, and tails that follow

| Call | What it does |
|---|---|
| `self:set_bone_rotation(bone, x, y, z)` | Turns one bone of this mob's model by so many degrees, on top of its animation; every player sees it. `0, 0, 0` lets go. |
| `mob_trail.record(self, dt)` | Call once a step: remembers which way the mob faced and how high it was. |
| `mob_trail.chain(self, { "tail0", "tail1" }, options)` | Bends a chain of bones after the mob's turns and climbs (options are listed at the top of `lualib/mob_trail.lua`). |

**Block pictures.** A game can use up to 16,384 block and item pictures (on graphics cards that hold 2,048 layers per picture array, which nearly all current ones do; older ones hold less). Past the first 2,048 the engine adds further arrays by itself: mods need no changes. A shader pack that samples the block array itself should use `blockTex(uv, layer)`.

```lua
on_step = function(self, dt)
    mob_trail.record(self, dt)
    mob_trail.chain(self, { "tail0", "tail1", "tail2" }, { delay = 0.05, spacing = 0.05 })
end,
```

An animation's speed can be changed while it plays (`self:set_animation("fly", 1.5)`): it carries on from where it was.

### Characters, hats and capes on the Skins screen

Put a `cosmetics.lua` in a mod and what it registers is listed on the Skins screen: a **Character** tab for player models and one
tab for each accessory slot (`hat`, `cape`, or any name you choose). It works for any game and any model. The file is run on the
title screen and again in the world, so use only `wardrobe.*` and `accessories.register` in it. Files are found in that mod's
`models/` and `textures/`. An add-on in `mods/` must be switched on for the game (Mods screen).

```lua
accessories.register{ name = "mymod:top_hat", label = "Top hat", slot = "hat", texture = "top_hat.png", texture_size = { 64, 32 },
    boxes = { { from = { -5, 0, -5 }, size = { 10, 1, 10 }, uv = { 0, 0 } },
              { from = { -3, 1, -3 }, size = { 6, 7, 6 }, uv = { 0, 12 } } } }

wardrobe.register_model{ name = "mymod:robot", label = "Robot", model = "robot.geo.json", texture = "robot.png",
    height = 30,                                  -- pixels, so the preview frames it
    user_skins = false,                           -- true (default): the player's skin PNG replaces the picture
    bones = { head = "dome", upper_body = "chassis" },   -- where hats and capes go, if the bones have other names
    shift = { dome = { 0, -4, 0 } },              -- nudge what hangs there (pixels)
    animations = "robot.animation.json",          -- "idle" and "walk"; or animate = function(model, state) end
    first_person_arm = { right = "arm_right", left = "arm_left" } }
```

A character without `animations` or `animate` is moved by the game's own player code, which finds bones by name.
A game describes its own figure the same way with `default = true` (and `on_preview(model, skin)` to adjust it for a skin):
see `games/mineclonia/mods/mcl_player/cosmetics.lua`. `mods/wardrobe_example` is a complete add-on to copy.

The player's picks are kept in `settings.txt` and everyone on a server sees them; each game draws them from its own copy of the
add-on, so a server sends it with its other mods. Hats and capes you give out yourself with `accessories.register` outside
`cosmetics.lua` are not listed unless you add `menu = true`. A rule (`accessories.bind`) or `accessories.choose` in the same slot
wins over the player's pick.

### Replacing part of a game

An add-on can stand in for a mod of the game (or another add-on): put `replaces = mcl_inventory` in its `mod.conf` (several names
separated by commas). The replaced mod is not run, yours runs where it would have, and mods that depend on it are satisfied by
yours. `base` can't be replaced. Easiest way to make, say, your own inventory:

1. Copy `games/mineclonia/mods/mcl_inventory` to `mods/my_inventory`.
2. Add `replaces = mcl_inventory` to its `mod.conf`.
3. Switch it on on the Mods screen, and change what you like.

The rest of the game calls functions of the mod you replace (`mcl.give`, `mcl.register_screen`, ... for the inventory), so keep
them. To change only a little, don't replace: write `depends = mcl_inventory` and redefine or wrap just what you want.

Capes and the like take `swing = 45`: how many degrees they lift away when the wearer runs.

### 3D items

An item (registered with `inventory_image`) can also have `item_model = "models/my_item.json"`: the hotbar, inventory, hand and
the dropped item then show that model instead of the flat picture. It stays an item: it isn't placed as a block.

`item_display` says how that model is held. Each entry is optional; `translation` is in blocks, `rotation` in degrees,
written for the right hand (the left is mirrored). Without it the model is held as before.

```lua
item_display = {
    first_person        = { scale = 1.7, translation = { 0.1, -0.58, -0.02 }, rotation = { 0, 8, -5 } },
    third_person        = { scale = 1.25, translation = { 0.17, 0.22, -0.02 }, rotation = { 0, -90, 0 } },
    third_person_raised = { scale = 1.25, translation = { -0.12, 0.30, -0.28 }, rotation = { 0, 10, 0 } },
}
```

`third_person_raised` is what others see after `engine.set_held_item_raised(true)` (a guard being held up); call it with
`false` when it comes down. A second argument of `true` means the offhand.

## C15. Your own terrain

A complete world generator: rolling grass hills, sand beaches and a sea. It replaces the game's terrain, so put it in a new game, or in a mod that loads after the game's terrain mod.

For a much bigger example, read Craft & Ruin's own generator, `games/craft_and_ruin/mods/terrain_gen/mapgen.lua`. Smooth noise picks each column's continentalness, erosion, temperature and humidity, and the biome follows from those. Its biomes are oceans, beaches, rivers, plains, forests, birch forests, taiga, snowy plains and taiga, hills, mountains with snowy peaks, savannas, deserts, badlands mesas, jungles, swamps and basalt hills. The basalt hills are volcanoes with their tops blown off, a lava pool in the crater and a lava river down one side. While that game runs, other mods can call `get_biome(x, z)` (the biome's name), `get_surface_height(x, z)` and `find_volcano(x, z)` (the nearest volcano's `x, z`, rim height and radius, or nil).

```lua
local SEA = 62
local seed = 0
function set_world_seed(s) seed = s end

-- Smooth noise from sine waves: fine for a start; real mapgens use Perlin or simplex noise
local function height_at(x, z)
    local h = math.sin((x + seed % 1000) * 0.02) * 8 + math.cos((z - seed % 777) * 0.025) * 8
            + math.sin((x + z) * 0.07) * 3
    return math.floor(SEA + 2 + h)
end

function generate_chunk(chunk, cx, cz)
    local id = engine.get_block_id
    local bedrock, stone, dirt = id("bedrock"), id("stone"), id("dirt")
    local grass, sand, water = id("grass"), id("sand"), id("water")

    for x = 0, 15 do
        for z = 0, 15 do
            local top = height_at(cx * 16 + x, cz * 16 + z)
            local beach = top <= SEA + 1
            chunk:set_block(x, 0, z, bedrock)
            for y = 1, top do
                local b = stone
                if y > top - 4 then b = beach and sand or dirt end
                if y == top and not beach then b = grass end
                chunk:set_block(x, y, z, b)
            end
            for y = top + 1, SEA do chunk:set_block(x, y, z, water) end
        end
    end
end
```

This version doesn't chain `generate_chunk` on purpose: it *replaces* the terrain. Caves are still carved afterwards. Switch them off with `world.set_caves_enabled(false)`, or tune them with `world.set_cave_settings{...}`. See [Reference §5](#5-world-generation).

## C16. Doing something later (timers)

Lua has no built-in "wait". Keep a list of things to do and count down in `on_update`:

```lua
local jobs = {}

function after(seconds, fn, ...)            -- a global: other files of your mod can use it
    jobs[#jobs + 1] = { left = seconds, fn = fn, args = { ... } }
end

local previous_update = on_update
function on_update(dt, ...)
    if previous_update then previous_update(dt, ...) end
    local due = {}
    for i = #jobs, 1, -1 do                 -- backwards, so removing is safe
        local j = jobs[i]
        j.left = j.left - dt
        if j.left <= 0 then due[#due + 1] = j; table.remove(jobs, i) end
    end
    for _, j in ipairs(due) do              -- run them after the loop: a job may add new jobs
        local ok, err = pcall(j.fn, table.unpack(j.args))
        if not ok then print("[Timers] " .. tostring(err)) end
    end
end

-- Example: a bomb block that explodes 3 seconds after you place it
local previous_placed = on_block_placed
function on_block_placed(x, y, z, block, ...)
    if block == "bomb" and engine.is_authority() then
        after(3, function()
            for dx = -1, 1 do for dy = -1, 1 do for dz = -1, 1 do
                if engine.get_block_name(x + dx, y + dy, z + dz) ~= "bedrock" then
                    engine.set_block(x + dx, y + dy, z + dz, "air")
                end
            end end end
        end)
    end
    if previous_placed then previous_placed(x, y, z, block, ...) end
end
```

Timers are lost when the game closes. For something that must survive a restart, such as a crop growing over an hour, save it with `engine.set_storage`.

## C17. Growing plants (world changes over time)

Saplings that grow into a small tree after a while, on the authority only, so it happens exactly once in multiplayer. It uses `after` from C16.

```lua
local function grow_tree(x, y, z)
    if engine.get_block_name(x, y, z) ~= "sapling_oak" then return end   -- dug up meanwhile
    for i = 0, 4 do engine.set_block(x, y + i, z, "log_oak") end
    for dx = -2, 2 do for dz = -2, 2 do for dy = 3, 5 do
        if math.abs(dx) + math.abs(dz) + (dy - 3) <= 3 and engine.is_replaceable(x + dx, y + dy, z + dz) then
            engine.set_block(x + dx, y + dy, z + dz, "leaves_oak")
        end
    end end end
end

local previous_placed = on_block_placed
function on_block_placed(x, y, z, block, ...)
    if block == "sapling_oak" and engine.is_authority() then
        after(math.random(60, 180), grow_tree, x, y, z)
    end
    if previous_placed then previous_placed(x, y, z, block, ...) end
end
```

`engine.is_replaceable` is true for air, fluids and plants, so the tree never deletes solid blocks.

## C18. A light that follows something

Point lights glow without being a block: a magic missile, a glowing mob, a lantern you carry. Here, a soft blue light floats above the player at night.

```lua
local glow = nil
local previous_update = on_update
function on_update(dt, ...)
    if previous_update then previous_update(dt, ...) end
    local x, y, z = engine.get_player_position()
    local night = sky.get_time() < 0.5        -- time 0..1: 0.25 is midnight, 0.75 is midday
    if night and not glow then
        glow = sky.add_light(x, y + 2.5, z, 0.4, 0.6, 1.0, 8, 1.0)     -- r, g, b, radius, intensity
    elseif not night and glow then
        sky.remove_light(glow); glow = nil
    end
    if glow then sky.move_light(glow, x, y + 2.5, z) end
end
```

Up to 16 point lights show at once, and they shine through walls. For lights that stay in one place, use a block with `light = ...` instead (C2, C3).

## C19. A client mod: light level and coordinates

A small HUD that shows your coordinates and the light level where you stand, red when it's dark enough for monsters (7 or less). Press **L** or type `.light` to show or hide it. It's a **client mod**: put it in `clientmods/lightlevel/init.lua`, then switch it on on the Mods screen. It works on any server that allows client mods, because it only reads and draws.

```lua
local storage = client.get_mod_storage()
local shown = storage:get("shown") ~= "false"

local function toggle()
    shown = not shown
    storage:set("shown", tostring(shown))           -- remembered next time
    return true, shown and "Light level on" or "Light level off"
end

client.register_chat_command("light", { description = "Show or hide the light level", func = toggle })

client.register_on_key(function(key, action)
    if key == ui.keys.L and action == ui.actions.PRESS then toggle() end
end)

client.register_on_hud(function(W, H)
    if not shown then return end
    local x, y, z = client.get_player_position()
    local bx, by, bz = math.floor(x), math.floor(y), math.floor(z)
    local level = client.get_light_level(bx, by, bz)      -- nil if the server limits the range
    local s = 0.32
    local line1 = string.format("XYZ  %d  %d  %d", bx, by, bz)
    local line2 = level and ("Light  " .. level) or "Light  ?"
    local w = math.max(ui.text_width(line1, s), ui.text_width(line2, s)) + 16
    local h = ui.text_height(s) * 2 + 18
    ui.draw_rect(10, 10, w, h, 0, 0, 0, 0.45)
    ui.draw_text(line1, 18, 16, s, 1, 1, 1)
    local dark = level and level <= 7
    ui.draw_text(line2, 18, 22 + ui.text_height(s), s, 1, dark and 0.35 or 1, dark and 0.35 or 0.6)
end)
```

**Ideas for more:**
- **Chest tracker:** `client.register_on_right_click_block` sees every block you right-click. Remember where your chests are in the mod storage, and list them with a `.chests` command.
- **Waypoints and minimap:** see `clientmods/minimap`.
- **Chat highlighter:** `client.register_on_chat_message(function(text) ... end)` sees every chat line. Play a sound when someone says your name.

## C20. A rearrangeable inventory (drag and drop)

A backpack with 27 slots that opens with **B**. Drag items between the backpack and the hotbar; the same item stacks (up to 64), anything else swaps; Shift+click sends an item to the other side. It's saved with the world. Uses [drag and drop](#drag-and-drop) and [frame input](#everything-that-happened-this-frame).

```lua
-- mods/backpack/init.lua
local kit = require("ui_kit")

-- The backpack's 27 slots, kept with the world: one "name*count" per line
local SLOTS = 27
local pack = {}

local function load_pack()
    pack = {}
    local i = 0
    for line in ((engine.get_storage("backpack:slots") or "") .. "\n"):gmatch("(.-)\n") do
        i = i + 1
        local name, count = line:match("^(.-)%*(%d+)$")
        if name and name ~= "" then pack[i] = { name = name, count = tonumber(count) } end
    end
end

local function save_pack()
    local lines = {}
    for i = 1, SLOTS do
        local s = pack[i]
        lines[i] = s and (s.name .. "*" .. s.count) or ""
    end
    engine.set_storage("backpack:slots", table.concat(lines, "\n"))
end

-- One way to read and write any slot, wherever it lives
local function get(where, i)
    if where == "pack" then return pack[i] end
    local name, count = hotbar.get_slot(i)
    if name == "" then return nil end
    return { name = name, count = count }
end

local function put(where, i, s)
    if where == "pack" then pack[i] = s
    else hotbar.set_slot(i, s and s.name or "air", s and s.count or 0) end
end

-- Dropping slot A on slot B: the same item stacks (up to 64), anything else swaps
local function move(from, to)
    if from.where == to.where and from.i == to.i then return end
    local a, b = get(from.where, from.i), get(to.where, to.i)
    if a and b and a.name == b.name then
        local n = math.min(64 - b.count, a.count)
        b.count, a.count = b.count + n, a.count - n
        put(to.where, to.i, b)
        put(from.where, from.i, a.count > 0 and a or nil)
    else
        put(to.where, to.i, a)
        put(from.where, from.i, b)
    end
    save_pack()
end

local backpack = kit.form{
    id = "backpack:main", width = 9.8, height = 5.2, title = "Backpack",
    on_open = load_pack,
    draw = function(f)
        local function slot(where, i, x, y)
            local s = get(where, i)
            local here = { where = where, i = i }
            local click, dropped = f:item(x, y, 1, s and s.name, {
                id = where .. i,
                count = s and s.count,
                drag = here,          -- this slot can be picked up...
                drop = true,          -- ...and things can be put down on it
            })
            if dropped then move(dropped, here) end
            if click and click.shift and s then           -- Shift+click: to the first free slot on the other side
                local other = where == "pack" and "hotbar" or "pack"
                local n = other == "pack" and SLOTS or hotbar.get_slot_count()
                for j = 1, n do
                    if not get(other, j) then move(here, { where = other, i = j }) break end
                end
            end
        end
        for i = 1, SLOTS do
            slot("pack", i, ((i - 1) % 9) * 1.1, math.floor((i - 1) / 9) * 1.1)
        end
        f:label(0, 3.55, "Hotbar", { color = kit.theme.muted })
        for i = 1, math.min(9, hotbar.get_slot_count()) do
            slot("hotbar", i, (i - 1) * 1.1, 4.2)
        end
    end,
}

-- Open it with B (key events only arrive while chat is closed, so typing "b" in chat is safe)
local previous_update = on_update
function on_update(dt, ...)
    for _, k in ipairs(ui.get_key_events()) do
        if k.key == ui.keys.B and k.action == "press" and not engine.is_inventory_open() then
            backpack:open()
        end
    end
    if previous_update then return previous_update(dt, ...) end
end
```

How it works:
- **Every slot is both a thing you can pick up and a place you can drop on** (`drag = here, drop = true`). The payload says where the slot is, `{ where = "pack" | "hotbar", i = n }`, so one `move(from, to)` handles every combination: backpack to hotbar, hotbar to backpack, within either.
- **`get` and `put` hide where slots live.** The backpack is a Lua table, saved with `engine.set_storage`; the hotbar is the engine's (`hotbar.get_slot` / `set_slot`). Add a chest, armour slots or a crafting grid the same way: a new `where` in `get` and `put`.
- **The kit tells drags and clicks apart:** pressing and letting go without moving is a click (`click.shift` for Shift+click); moving a few pixels while held is a drag.
- **Making any existing inventory rearrangeable** is the same few lines: in its draw function, give each `f:item` a `drag` payload naming the slot and `drop = true`, and when `dropped` comes back, swap (or stack) the two slots in your data. If the screen is drawn by hand rather than as a form, wrap it with [`kit.embed`](#the-kit-in-any-screen-kitembed).

Ideas: a slot that only takes some items (`accept = function(p) return is_armour(get(p.where, p.i)) end`); right-click to split a stack in half (`click.button == "right"`); a trash slot that's only a `f:drop_target`.

## C21. A laptop with its own desktop (windows)

Right-click a laptop block and its screen fills yours: a wallpaper, desktop icons (double-click to open), windows you can move, resize, minimize, maximize and close, a taskbar with a Start menu, one button per open window and a clock. Two apps come with it, Notes and Paint, and adding one is adding a function. Uses [windows](#windows), [icons and menus](#scroll-areas-icons-and-menus) and the new [shapes](#142-drawing).

```lua
-- mods/laptop/init.lua
local kit = require("ui_kit")
engine.register_block("laptop", 1, 1, 1, "laptop.png", nil, { hardness = 1 })

local apps = {
    { id = "notes", name = "Notes", icon = "laptop_notes.png", w = 10, h = 8 },
    { id = "paint", name = "Paint", icon = "laptop_paint.png", w = 11, h = 9 },
    { id = "about", name = "About", icon = "laptop_about.png", w = 8, h = 4 },
}

-- What each app draws inside its window. wf is the window's frame: (0, 0) is its top-left.
local draw_app = {}

function draw_app.notes(wf, win, s)
    s.notes = s.notes or {}
    wf:list("lines", 0.3, 0.3, win.w - 0.6, win.h - 2, s.notes, nil)
    local submitted
    s.draft, submitted = wf:field("new", 0.3, win.h - 1.4, win.w - 0.6, 1, s.draft,
                                  { placeholder = "Type a note, press Enter" })
    if submitted and s.draft ~= "" then
        s.notes[#s.notes + 1] = s.draft
        s.draft = ""
    end
end

local palette = { { 0, 0, 0, 1 }, { 1, 1, 1, 1 }, { 0.9, 0.2, 0.2, 1 }, { 0.2, 0.7, 0.3, 1 }, { 0.2, 0.4, 0.9, 1 }, { 1, 0.85, 0.2, 1 } }
function draw_app.paint(wf, win, s)
    s.pixels = s.pixels or {}
    s.color = s.color or 1
    for i, c in ipairs(palette) do
        wf:box(0.3 + (i - 1) * 0.9, 0.3, 0.7, 0.7, c, s.color == i and kit.theme.focus_border or nil)
        if wf:take_click(0.3 + (i - 1) * 0.9, 0.3, 0.7, 0.7) then s.color = i end
    end
    local cols, rows = 24, 14
    local cell = math.min((win.w - 0.6) / cols, (win.h - 1.5) / rows)
    local ox, oy = 0.3, 1.2
    wf:rect(ox, oy, cols * cell, rows * cell, { 1, 1, 1, 1 })
    -- Start painting with a click on the canvas; keep painting while the button is held
    if wf:take_click(ox, oy, cols * cell, rows * cell) then s.painting = true end
    if not ui.is_mouse_down("left") then s.painting = false end
    for y = 0, rows - 1 do
        for x = 0, cols - 1 do
            local key = x .. "," .. y
            if s.painting and wf:hovered(ox + x * cell, oy + y * cell, cell, cell) then s.pixels[key] = s.color end
            if s.pixels[key] then wf:rect(ox + x * cell, oy + y * cell, cell, cell, palette[s.pixels[key]]) end
        end
    end
    if wf:hovered(ox, oy, cols * cell, rows * cell) then ui.set_cursor("crosshair") end
end

function draw_app.about(wf, win)
    wf:text(0.4, 0.4, win.w - 0.8, "BlockOS 1.0\nMade with ui_kit windows.")
end

local desktop = kit.form{
    id = "laptop:desktop", fullscreen = true,
    draw = function(f, s)
        local W, H = f.w_units, f.h_units
        -- wallpaper
        local x0, y0 = f:px(0, 0)
        ui.draw_gradient(x0, y0, f:pw(W), f:pw(H), { 0.10, 0.25, 0.45, 1 }, { 0.30, 0.10, 0.35, 1 })
        f:set_work_area(0, 0, W, H - 1.2)      -- maximized windows stop above the taskbar

        -- desktop icons: double-click opens the app (a second open just brings it to the front)
        for i, app in ipairs(apps) do
            local what = f:icon(app.id, 1, 1 + (i - 1) * 3, 1.6, app.icon, app.name, { selected = s.selected == app.id })
            if what == "select" then s.selected = app.id end
            if what == "open" then s.open[app.id] = true; f:focus_window(app.id) end
        end

        -- one window per open app
        for _, app in ipairs(apps) do
            if s.open[app.id] then
                local still_open = f:window(app.id, { title = app.name, x = 5, y = 2, w = app.w, h = app.h }, function(wf, win)
                    s.apps[app.id] = s.apps[app.id] or {}
                    draw_app[app.id](wf, win, s.apps[app.id])
                end)
                if not still_open then s.open[app.id] = false end
            end
        end

        -- the taskbar: a frameless window that's always on top
        f:window("taskbar", { frame = false, topmost = true, x = 0, y = H - 1.2, w = W, h = 1.2,
                              background = { 0.08, 0.08, 0.10, 0.95 } }, function(tb)
            if tb:button("start", 0.1, 0.1, 3, 1, "Start") then tb:open_popup("start", 0.1, -3.7) end
            local choice = tb:popup("start", { "Notes", "Paint", "About", "-", "Shut down" })
            if choice == 5 then f:close()
            elseif choice then s.open[apps[choice].id] = true; f:focus_window(apps[choice].id) end
            for i, w in ipairs(f:window_list()) do               -- a button per window
                if tb:button("task_" .. w.id, 3.3 + (i - 1) * 4.1, 0.1, 4, 1, w.title, { selected = w.focused }) then
                    if w.focused then f:minimize_window(w.id) else f:focus_window(w.id) end
                end
            end
            local minutes = math.floor((sky.get_time() - 0.25) * 24 * 60) % (24 * 60)   -- 0.25 is midnight
            tb:label(W - 3, 0.4, string.format("%02d:%02d", minutes // 60, minutes % 60))
        end)
    end,
}

-- Each laptop keeps its own files while the game runs
local laptops = {}
local previous_right_click = on_right_click_block
function on_right_click_block(x, y, z, block, held, sneaking, repeat_click, ...)
    if block == "laptop" and not sneaking then
        if not repeat_click then
            local key = x .. "," .. y .. "," .. z
            laptops[key] = laptops[key] or { open = {}, apps = {} }
            desktop:open(laptops[key])
        end
        return true
    end
    if previous_right_click then return previous_right_click(x, y, z, block, held, sneaking, repeat_click, ...) end
    return false
end
```

How it works:
- **The desktop is a `fullscreen` form.** Everything is in units, and `f.w_units`, `f.h_units` say how many fit on this player's screen, so the layout works at any window size.
- **An app is a window whose content is a function.** `s.open[app]` says which apps are open; each frame, every open app calls `f:window`, and when its close button is clicked, `f:window` returns `false` and the app is marked closed. Window positions, sizes and stacking are kept by the kit.
- **The taskbar is a window too**, frameless (`frame = false`) and always on top (`topmost = true`), so other windows go under it. `f:set_work_area` makes maximized windows stop above it. `f:window_list()` gives it one button per window: click to bring a window forward, or click the front one to minimize it, as on a real desktop.
- **Paint** starts painting on a click in the canvas (`take_click`) and keeps going while the button is held (`ui.is_mouse_down`), for every cell the mouse passes over. Because input goes to the window on top, painting never happens through another window.
- **Each laptop has its own state** (`laptops[x,y,z]`): open apps, notes and drawings, while the game runs. Save it with `engine.set_storage` to keep it across restarts.

Ideas: a file manager (icons + [drag and drop](#drag-and-drop) onto folder icons, right-click menus); a terminal (a `f:scroll_area` of lines and a field); a web browser that shows pages from your GitHub repository with [`remote.fetch`](#21-online-content) (JSON and pictures only: nothing downloaded is ever run); a chat app that talks to other players' laptops through server-side code.

---

## C22. A minigame HUD: timers, scoreboards and titles

A round of "last one standing": a countdown everyone sees, a deaths scoreboard, a big title when the round starts, and a line above the hotbar for each death. It runs wherever the world is: the dedicated server, or your game in singleplayer and when hosting. **Players need nothing of their own**: the `hud` library is part of the base mod, so their games draw what the server sends.

```lua
-- mods/last_standing/init.lua
local deaths = {}

local function scoreboard()
    local lines = {}
    for name, n in pairs(deaths) do lines[#lines + 1] = { name, n } end
    hud.sidebar("*", "Deaths", lines, { sort = "asc" })      -- "*" = everyone
end

local function start_round()
    deaths = {}
    for _, p in ipairs(engine.get_online_players()) do deaths[p.name] = 0 end
    scoreboard()
    hud.title("*", "Round start!", "Die the least to win", { color = "#ffcc33" })
    hud.timer("*", "round", 300, {
        label = "Round ends in",
        on_done = function()                              -- runs here, on the server
            local best, fewest = nil, math.huge
            for name, n in pairs(deaths) do if n < fewest then best, fewest = name, n end end
            hud.title("*", (best or "Nobody") .. " wins!", fewest .. " deaths", { duration = 6 })
            hud.hide("*", "round")
        end,
    })
end

chat.register_command("round", "/round", "Starts a round")
local prev_cmd = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    if text == "round" then
        if is_operator then start_round() elseif reply then reply("Only operators can start a round.") end
        return true
    end
    if prev_cmd then return prev_cmd(text, player, is_operator, reply, ...) end
    return false
end

-- Craft & Ruin's survival mod tells the server when a player dies
local prev_death = on_player_death
function on_player_death(name, reason, ...)
    if deaths[name] then
        deaths[name] = deaths[name] + 1
        scoreboard()
        hud.actionbar(name, "Deaths: " .. deaths[name])  -- only them
    end
    if prev_death then return prev_death(name, reason, ...) end
end
```

- **Who sees it:** the first argument is a player's name, a list of names (`{ "Alex", "Sam" }`), or `"*"` for everyone. Pieces shown to everyone are remembered, so a player who joins in the middle of a round sees the timer with the right time left.
- **Changing a piece:** `hud.update("*", "round", { label = "Overtime!" })` changes only those fields; `hud.hide(who, id)` removes one, `hud.clear(who)` removes all of them.
- **Timers count down by themselves** in each player's game: the server sends a timer once, not every second. `on_done` runs on the server when it reaches 0.
- **Your own look:** every kind of piece is drawn by Lua you can replace or add to; see [14.8](#148-hud-pieces-from-the-server-hud).
- **Deaths:** `on_player_death(name, reason)` comes from Craft & Ruin's survival mod (each player's game works out its own health and tells the server). Another game can do the same with [mod messages](#mod-messages-between-the-server-and-players-games).

## C23. A new dimension with a portal

A hot underground dimension, reached through an obsidian frame you light with a flint and steel, set up as a classic "underworld" portal: 4 seconds in the portal (at once in creative), 1 block there = 8 here, an existing portal nearby is used, otherwise one is built. Every one of those is a setting you can change ([22.4](#224-portals-portals)). Put this in a mod the server **and** its players have (it registers blocks).

```lua
-- mods/ashlands/init.lua
dimensions.register("ashlands:depths", {
    generate_chunk = function(chunk, cx, cz, seed)       -- runs on the generator threads
        local rock = engine.get_block_id("basalt")
        local lava = engine.get_block_id("lava")
        for x = 0, 15 do
            for z = 0, 15 do
                local wx, wz = cx * 16 + x, cz * 16 + z
                local floor_y = 40 + math.floor(math.sin(wx * 0.05) * 6 + math.cos(wz * 0.07) * 6)
                for y = 0, floor_y do chunk:set_block(x, y, z, rock) end
                for y = 31, 34 do if y > floor_y then chunk:set_block(x, y, z, lava) end end   -- lava seas
                for y = 112, 127 do chunk:set_block(x, y, z, rock) end                        -- the roof
            end
        end
    end,
    has_skylight = false,   -- only lava and torches light it
    has_ceiling = true,     -- no sky, no weather
    ultrawarm = true,       -- (buckets should refuse water here: dimensions.get(...).ultrawarm)
    natural = false,        -- beds and compasses don't work (your game decides what that means)
    bed_works = false,
    coordinate_scale = 8,   -- 1 block here = 8 in the overworld
    ambient_light = 0.1,    -- never pitch black
    logical_height = 112,   -- portals and teleports stay under the roof
    fixed_time = 0.5,
    effects = "nether",     -- no sun, moon, stars or clouds: only fog
    fog_color = "#3a0c08",
})

-- The portal block: see-through, walk into it, glowing purple
engine.register_block("ashlands:portal", 0.5, 0.2, 0.8, "ashlands_portal.png", nil,
    { transparent = true, walkable = false, light = 11, light_color = { 0.6, 0.3, 1 } })

portals.register("ashlands:portal", {
    frame = "obsidian", block = "ashlands:portal",
    from = "overworld", to = "ashlands:depths",
    igniters = { "flint_and_steel" },   -- right-click the inside of a frame with it
    delay = 4, creative_delay = 0,      -- 4 seconds in it (at once in creative)
    cooldown = 0, mob_cooldown = 15,
    -- (the rest are the defaults: 1:8 by the dimensions' coordinate_scale, the nearest portal
    --  there or a new one built, frames 2x3 up to 21x21 standing either way)
})

-- Mobs: only these spawn there (the overworld's stay in the overworld)
entities.register_spawn{ name = "ashlands:ember", on = { "basalt" }, max_light = 15,
                         dimensions = { "ashlands:depths" } }

-- A message when someone arrives
local prev = on_player_change_dimension
function on_player_change_dimension(name, from, to, ...)
    if to == "ashlands:depths" then engine.message_player(name, "It's hot down here...") end
    if prev then return prev(name, from, to, ...) end
end
```

- Build a frame of obsidian 4 wide and 5 tall (or up to 23 x 23), stand back and use the flint and steel on the inside.
- A frame with water inside (shore, pond) still lights: the portal pushes the water out. Lava or any other block inside stops it.
- **Several players:** each is in their own dimension. Someone in the overworld doesn't see someone in the depths, and both worlds keep running. A dimension nobody is in is saved and unloaded after 30 seconds.
- **Saving:** the dimension is saved in the world's folder (`saves/<world>/dimensions/ashlands_depths/`), and players come back in the dimension they left in.
- **Dying** sends you back to the overworld's spawn (or your own spawn point), wherever you died.
- More: [22. Dimensions](#22-dimensions).

## C24. Signs that greet players

Signs for your game, a dye that colours their text, and a welcome sign the server writes by itself at spawn. Put it in a mod the server **and** its players have.

```lua
-- mods/townsigns/init.lua
signs.register("townsigns:sign", { texture = "planks_birch.png", description = "Birch Sign" })
signs.register_style_item("townsigns:blue_ink", { color = "#1d4fb8" })

-- No rude words: the server checks every player's text
local banned = { "rude", "words" }
function can_edit_text(name, x, y, z, side, lines)
    for _, line in ipairs(lines) do
        for _, w in ipairs(banned) do
            if line:lower():find(w, 1, true) then return false, "Keep it friendly!" end
        end
    end
end

-- A sign at spawn, written by the server and waxed so nobody changes it
local placed = false
local prev = on_server_start
function on_server_start(...)
    if not placed then
        placed = true
        engine.set_block_meta(10, 70, 8, "townsigns:sign", 0)
        engine.set_block_text(10, 70, 8, {
            front = { lines = { "Welcome to", "Oakvale", "", "Be nice!" }, color = "#1d4fb8" },
            waxed = true,
        })
    end
    if prev then return prev(...) end
end
```

- Players place the sign item on the ground or on a wall, and write on it in the screen that opens. Right-clicking a sign edits the side they're looking at; right-clicking with the blue ink colours that side.
- `engine.get_block_text(x, y, z)` reads any sign: a shop mod can read prices from signs, a minigame can use them as buttons.

## C25. A spotlight run from a lighting console (Art-Net)

A light in the game run from real lighting control (QLC+, grandMA onPC, MagicQ, a desk with an Art-Net node), the same for every player on a server. Three pieces work together:

1. **The player's lighting software** sends Art-Net (DMX over the network) to their own game.
2. **A client mod** in that player's game receives it ([network input](#network-input)) and passes the channels on to the server's mods with [`client.send_to_server`](#fn-client-send_to_server).
3. **The game mod**, where the world runs, checks who sent it and drives the spotlight in every player's game.

Game and server mods never touch the network: only the player's own client mod receives anything, and only after the player turned **Network input** on in Settings.

**The client mod** (`clientmods/my_artnet/init.lua`): reads Art-Net's DMX packets on port 6454 and sends universe 0's first six channels, when they change.

```lua
local PORT = 6454
local listening = false
local last_sent = ""

client.register_on_join(function()
    local why
    listening, why = client.udp_listen(PORT)
    if not listening then client.display_chat_message("Art-Net: " .. tostring(why)) end
end)

client.register_on_update(function(dt)
    if not listening then return end
    for _, p in ipairs(client.udp_receive(PORT)) do
        local d = p.data
        -- ArtDmx: "Art-Net\0", opcode 0x5000 (little-endian), ..., universe at 15-16,
        -- length at 17-18 (big-endian), the channels from byte 19
        if #d >= 24 and d:sub(1, 8) == "Art-Net\0" and d:byte(9) == 0x00 and d:byte(10) == 0x50 then
            local universe = d:byte(15) | ((d:byte(16) & 0x7F) << 8)
            if universe == 0 then
                local v = { d:byte(19, 24) }               -- channels 1-6
                local text = table.concat(v, ",")
                if text ~= last_sent then
                    last_sent = text
                    client.send_to_server("mylights:dmx", text)
                end
            end
        end
    end
end)
```

**The game mod**: where the world runs, it decides whose DMX to believe and passes it to every player's game; every game sets its spotlight from it.

```lua
-- where the world runs: one player at a time runs the lights (here: operators)
local prev_msg = on_mod_message
function on_mod_message(name, channel, data, ...)
    if channel == "mylights:dmx" then
        if not engine.is_player_operator(name) then return end
        local v = {}
        for n in tostring(data):gmatch("%d+") do v[#v + 1] = math.min(255, tonumber(n)) end
        if #v == 6 then engine.send_to_all("mylights:look", table.concat(v, ",")) end
        return
    end
    if prev_msg then return prev_msg(name, channel, data, ...) end
end

-- every player's game: the spotlight
local spot
local prev_srv = on_server_message
function on_server_message(channel, data, ...)
    if channel == "mylights:look" and lights then
        local v = {}
        for n in tostring(data):gmatch("%d+") do v[#v + 1] = tonumber(n) end
        spot = spot or lights.add_spot{ x = 0.5, y = 80, z = 0.5, angle = 20, range = 40 }
        lights.set(spot, {
            pan = (v[1] / 255 - 0.5) * 540,        -- 540 degrees across the channel
            tilt = -90 + v[2] / 255 * 180,         -- straight down .. straight up
            dimmer = v[3] / 255,
            color = { v[4] / 255, v[5] / 255, v[6] / 255 },
        })
        return
    end
    if prev_srv then return prev_srv(channel, data, ...) end
end
```

In singleplayer it all happens in your own game: `client.send_to_server` reaches your world's `on_mod_message`, and `engine.send_to_all` your own `on_server_message`.

**Going further:**
- **Fine channels.** Consoles send pan and tilt as two channels each (coarse and fine) for smooth movement: `(coarse * 256 + fine) / 65535` gives 0..1.
- **Being found.** Consoles discover nodes with ArtPoll packets (opcode `0x2000`). A client mod can answer with an ArtPollReply through [`client.udp_reply`](#fn-client-udp_reply), so the game shows up in the console's node list (on "Network").
- **Limits.** A player's game may send 20 messages a second (4 KB each): about 15 a second, only when something changed, leaves room. Smooth movement between updates in each game (move a little toward the newest pan and tilt every frame).
- **Trust.** What a player's game sends is a claim: decide where the world runs who may run the lights (an operator, whoever took control at a desk), and check every value.
- **The patch.** Keep which universe and address each light reads with the world ([`engine.set_storage`](#fn-engine-set_storage)) and share it ([`engine.set_shared`](#fn-engine-set_shared)), so the client mod can send just those channels.
- **Setting up the software:** on the same PC, send its Art-Net output to 127.0.0.1 and choose **This computer**; if the software also listens for Art-Net on that address, switch its input off, or both programs fight over the port. From a desk or another PC: **Network**, and send to this PC's address or broadcast (2.255.255.255 or 10.255.255.255).

## C26. Mirrors

Mirrors that reflect the room, the player included, made with the base mod's [`mirrors`](#mirrors) library. Register them in a mod the server **and** its players have, so both know the blocks.

**A mirror in one line.** The library makes the item and the block, gives it a frame, and handles placing.

```lua
mirrors.register("mymod:mirror", { description = "Mirror" })    -- silver frame (frame = "thin")
```

**Ready-made frames and the look of the glass.**

```lua
mirrors.register("mymod:wood_mirror",   { frame = "wood", description = "Wooden Mirror" })
mirrors.register("mymod:gold_mirror",   { frame = "gold", tint = "#f2cf98", description = "Bronze Mirror" })  -- a warm reflection
mirrors.register("mymod:mirror_wall",   { frame = "none", description = "Mirror Wall" })                    -- frameless
mirrors.register("mymod:misted_mirror", { frame = "thin", clarity = 0.45, glass = "#b4c2cc", description = "Misted Mirror" })
mirrors.register("mymod:wall_only",     { frame = "wood", stand = false })                                 -- never on floors
```

- `tint` colours the reflection; `clarity` (1 clear .. 0 fogged over) fades it toward the `glass` colour.
- Frameless mirrors side by side make one seamless mirror wall; framed ones join into one frame round the group.

**Your own frame.** A 16×16 picture: the frame in the border, the middle fully see-through (see-through pixels are the glass). Use the picture directly, or register it by name so any mod can use it:

```lua
mirrors.register("mymod:stone_mirror", { frame = "mymod_stone_frame.png", inventory_image = "mymod_stone_mirror.png" })

mirrors.register_frame("marble", { picture = "mymod_marble_frame.png", item = "mymod_marble_mirror.png" })
mirrors.register("othermod:hall_mirror", { frame = "marble", description = "Hall Mirror" })
```

**Placing from a mod** (structures, a house that builds itself, a command). The facing is the way the glass looks:

```lua
mirrors.place(x, y, z, "mymod:mirror", "south")
```

**Reading and changing mirrors in the world.**

```lua
if mirrors.is_mirror(x, y, z) then
    local facing = mirrors.get_facing(x, y, z)                       -- "north", "east", "south" or "west"
    engine.rotate_block(x, y, z)                                      -- a quarter turn clockwise
    engine.set_block_state(x, y, z, { facing = "east" })              -- or set it
end
```

**Swapping one mirror for another** keeps where it hangs: a mirror that steams up, cracks, or is uncovered by a lever.

```lua
local function swap_mirror(x, y, z, to)
    local facing = mirrors.get_facing(x, y, z)
    if facing then engine.place_block(x, y, z, to, { facing = facing }) end
end
swap_mirror(x, y, z, "mymod:misted_mirror")    -- steamed up
swap_mirror(x, y, z, "mymod:mirror")           -- clear again
```

- Players turn reflections off in Settings (Mirror Reflections) on slow computers; mirrors then show their glass colour. Mods can't change that setting, so pick a `glass` colour that looks right on its own.
- Without the library: `engine.register_block(name, 1, 1, 1, "frame.png", nil, { mirror = { tint = ..., clarity = ..., glass = ... } })` ([mirrors](#mirrors)).

## C27. Moving a build

A drawbridge that rises and lowers when a lever is used, and a command that sends a house sliding to wherever you point. Put it in a mod the server **and** its players have.

```lua
-- mods/bridge/init.lua
local BRIDGE = { { x = 10, y = 64, z = 0 }, { x = 12, y = 64, z = 8 } }   -- its two corners, lowered
local raised = false

engine.register_block("bridge:lever", 1, 1, 1, "lever.png", nil, { description = "Bridge Lever" })

local prev = on_right_click_block
function on_right_click_block(x, y, z, block, item, sneaking, rep, ...)
    if block == "bridge:lever" and not rep then
        if world.is_moving() then return true end                  -- (still going: wait)
        local up = raised and -6 or 6                                -- six blocks up, or back down
        local id, why = world.move_region(BRIDGE[1], BRIDGE[2], { x = 0, y = up, z = 0 }, {
            seconds = 2.5,
            on_done = function() chat.send(raised and "The bridge is up" or "The bridge is down") end,
        })
        if id then
            raised = not raised
            BRIDGE[1].y, BRIDGE[2].y = BRIDGE[1].y + up, BRIDGE[2].y + up   -- where it is now
        else
            chat.send("It won't move: " .. why)
        end
        return true
    end
    if prev then return prev(x, y, z, block, item, sneaking, rep, ...) end
    return false
end
```

- The lever runs where the world runs in singleplayer. On a server, have the lever's click send a [mod message](#fn-engine-send_to_server) and move the bridge in the server's `on_mod_message`, as the WorldEdit wand does. Every player sees it rise.
- Keep the bridge's position with the world ([`engine.set_storage`](#fn-engine-set_storage)) so it's right after a restart.

**A build you copy, turn and set down somewhere else:**

```lua
local house = world.read_region({ x = 0, y = 64, z = 0 }, { x = 8, y = 72, z = 10 })
if house then
    world.write_region(house:rotate(90), { x = 40, y = 64, z = 0 })     -- a turned copy
    world.save_schematic("cottage", house)                               -- any world of this game can load it
end
local cottage = world.load_schematic("cottage")
if cottage then world.write_region(cottage, { x = -20, y = 70, z = 5 }, { air = false }) end
```

## C28. Animated blocks and items

A glowing crystal that pulses in the world and in the hotbar, and a coin item that spins in the inventory.

**1.** Draw the frames one under another, top frame first. `mymod_crystal.png` is 16 wide and 64 tall: 4 frames. `mymod_coin.png` is 16x128: 8 frames of a coin turning.

**2.** Register them with `animation`:

```lua
engine.register_block("mymod:crystal", 1, 1, 1, "mymod_crystal.png", nil, {
    description = "Pulsing Crystal",
    light = 10,
    animation = { frame_time = 0.25 },
})

engine.register_block("mymod:coin", 1, 1, 1, "mymod_coin.png", nil, {
    description = "Gold Coin",
    inventory_image = "mymod_coin.png",   -- an item: its picture animates in the hotbar
    animation = 0.08,                     -- (a number is the frame time)
})
```

That's all: the engine plays them wherever they're drawn. To slow a frame down (the crystal resting dim between pulses), put it in the strip more than once. See [Animated pictures](#animated-pictures).

<!-- NEW:COOKBOOK -->

## C29. React to the game without chaining hooks

You want: when a player breaks a diamond ore, tell everyone, and make a creeper-free zone around the spawn.

```lua
-- mods/proud/init.lua
-- 1. A "notify" event: something happened, nothing to answer.
events.on("block_broken", function(e)
    if e.block == "ore_diamond" then
        engine.send_chat(e.player .. " found diamonds!")      -- a message to everyone
    end
end)

-- 2. A "veto" event: say no. Nobody may change blocks within 8 blocks of the spawn (0, y, 0).
events.on("before_block_edit", function(e)
    if math.abs(e.x) < 8 and math.abs(e.z) < 8 then
        e:cancel("This is the spawn: no building here.")      -- or: return false
    end
end)

-- 3. Run first, so you see the event before other mods change it:
events.on("player_chat", function(e)
    e.text = e.text:gsub("darn", "****")
end, { priority = "early" })
```

What to know:

- You never write `local old = on_block_broken` or call it. Any number of mods listen at once.
- The listener gets **one table**, `e`, with the values by name (`e.x`, `e.player`...). `events.describe("block_broken")`
  lists them; `events.list()` lists every event.
- Return values: in a *veto* event `return false` (or `e:cancel(reason)`) says no. In a *handled* event `return true`
  (or `e:handle()`) says "I took care of it" and later listeners are skipped. Returning nothing, or `false` in a handled
  event, means "not mine". Pass `{ always = true }` to run even after somebody handled it.
- An error in your listener is reported with your mod's name and the others carry on.
- Make your own events: `events.register("mymod:ruby_found", { description = "...", fields = { "player", "x", "y", "z" } })`
  then `events.emit("mymod:ruby_found", { player = name, x = 1, y = 2, z = 3 })`. Others listen with `events.on`.

More in chapter N3.

## C30. Change another mod's recipes and drops

You want: no TNT, stone hoes that cost iron, saplings dropping from every kind of leaf more often, and two wool from shearing.
You do not want to edit anybody's files, and you want it to work on a server.

```lua
-- mods/hardcore/init.lua   (mod.conf: depends = base)

-- Recipes are found by id (list them: for _, r in ipairs(recipes.list()) do print(r.id) end)
recipes.remove_output("tnt")                                       -- no TNT, however it was added
recipes.override("farming:stone_hoe", {                            -- Craft & Ruin's recipe, made harder
    pattern = { "ss", " i", " s" }, key = { s = "stone", i = "iron_ingot" },
})
recipes.register("hardcore:iron_hoe", {                            -- and a new one
    type = "shaped", pattern = { "ii", " s", " s" }, key = { i = "iron_ingot", s = "stick" }, output = "iron_hoe",
})

-- Loot is a table per block, mob or event (leaf decay, shearing...)
loot.add_entry("leafdecay:decay/leaves_oak", { item = "sapling_oak", chance = 0.05 })    -- 5% more
loot.set("creatures:shear/white", { { "wool_white", 2, 2 } })                           -- shearing: exactly 2
loot.remove_item("block:gravel", "flint")                                                -- no flint from gravel

-- Tags: one line makes a block count everywhere "any planks" is meant
tags.add("planks", "hardcore:cedar_planks")
```

What to know:

- `override` takes the fields the way you would write a recipe or loot line. Anything you do not mention stays as it was.
- A wrong id is not an error (the thing may arrive later). Check with `/explain farming:stone_hoe` in chat.
- `remove_output` only removes recipes registered *before* it; recipes your own mod adds afterwards stay.
- All of this works from a mod that loads *before* the game's mods too.

Details: N5 (recipes), N6 (loot), N4 (tags), N2 (overrides).

## C31. A recipe pack in JSON, no Lua logic at all

You want: a pack that adds recipes and tags without any code beyond three lines. People who do not write Lua can then edit it.

```
mods/ruby_pack/
  mod.conf          title = Ruby pack / depends = base
  init.lua          the three lines below
  recipes.json
  tags.json
```

`init.lua`:
```lua
recipes.load_file("recipes.json")
tags.load_file("tags.json")
```

`recipes.json` (the same fields as in Lua; the key is the recipe's id):
```json
{
  "ruby_pack:pickaxe": { "type": "shaped", "pattern": ["rrr", " s ", " s "], "key": { "r": "ruby", "s": "stick" }, "output": "ruby_pickaxe" },
  "ruby_pack:block":   { "type": "shaped", "pattern": ["rrr", "rrr", "rrr"], "key": { "r": "ruby" }, "output": "ruby_block" },
  "ruby_pack:smelt":   { "type": "cooking", "input": "ruby_ore", "output": "ruby", "cooktime": 12 },
  "ruby_pack:fuel":    { "type": "fuel", "input": "#gems_burnable", "burntime": 40 }
}
```

`tags.json`:
```json
{ "gems": { "values": ["ruby", "sapphire"], "title": "Gems" },
  "gems_burnable": { "values": ["#gems"] } }
```

What to know:

- A typo in an item name is reported after loading, with the recipe id, the mod and a guess: `recipe 'ruby_pack:block' (mod ruby_pack) uses 'rubi', which no mod registered - did you mean ruby?`
- The same recipes can be changed later by anybody: `recipes.remove("ruby_pack:block")`.
- Loot tables work the same way: `loot.load_file("loot.json")`.

Details: N5 (recipes), N4 (tags), N6 (loot).


## C32. A block that flickers and smokes for every player

Goal: a candle block with a flame and a thread of smoke that players who **joined a server** see too (`particles.register_ambient` only works in the game of the player who runs your mod).

`init.lua`:
```lua
engine.register_block("candle", 0.95, 0.9, 0.7, nil, nil, { light = 12 })

particles.register("candles:flame", { texture = "particle_flame.png", velocity = { 0, 0.03, 0 },
                                     life = 0.6, size = 0.08, size_end = 0.02, glow = true, collide = false })
particles.register("candles:smoke", { texture = "particle_smoke_4.png", velocity = { 0, 0.3, 0 }, gravity = -0.2,
                                     life = 1.5, size = 0.12, size_end = 0.05, color = { 0.5, 0.5, 0.5 }, collide = false })

ambient_fx.register("candles:candle", {
    nodenames = { "candle" },                                   -- or  match = "candle"  for every block with that in its name
    emitters = {
        { type = "candles:flame", offset = { 0.5, 1.0, 0.5 }, rate = 4 },     -- offset from the block's corner
        { type = "candles:smoke", offset = { 0.5, 1.1, 0.5 }, rate = 1 },
    },
})
```

What to know:

- It runs on the server (or the host / singleplayer game): it looks at the blocks around each player once a second and starts an emitter *for that player*. When the block is broken, the player walks off or leaves, the emitter is removed.
- Only a particle type's name and a position travel over the network, never code.
- At most 40 emitters per player (the nearest blocks win); change `ambient_fx.settings`. `needs_air_above = true` limits an effect to blocks with air on top (lava surfaces, furnace tops).
- Silence or change another mod's effect: `ambient_fx.disable("core_blocks:lava")`, `ambient_fx.override(id, { ... })`.
- Sounds work the same way: register a sound event and call `sounds.play(id, { pos = ... })` from your server code.

Example mod: `examples/ambient_candles`. Details: the particles guide (presentation).
<!-- /NEW:COOKBOOK -->
---

# Part 3: Reference

Every function, grouped by what it's for. Each section is complete on its own, so you can jump straight in from the index.

## Function index

Type in the search box (in `MODDING.html`) or use your browser's find (Ctrl+F) to jump to any function.

Every function and hook, by table, each linking to where it's explained. `lua_api.txt` (written by the engine at startup) lists what your build has.

**engine** (140)

[`engine.add_model`](#fn-engine-add_model) · [`engine.add_player_velocity`](#fn-engine-add_player_velocity) · [`engine.allow_firewall`](#fn-engine-allow_firewall) · [`engine.back_to_title`](#fn-engine-back_to_title) · [`engine.cancel_join`](#fn-engine-cancel_join) · [`engine.close_settings`](#fn-engine-close_settings) · [`engine.create_server_profile`](#fn-engine-create_server_profile) · [`engine.create_world`](#fn-engine-create_world) · [`engine.delete_server_profile`](#fn-engine-delete_server_profile) · [`engine.delete_world`](#fn-engine-delete_world) · [`engine.draw_text`](#fn-engine-draw_text) · [`engine.find_texture`](#fn-engine-find_texture) · [`engine.get_active_world`](#fn-engine-get_active_world) · [`engine.get_block_def`](#fn-engine-get_block_def) · [`engine.get_block_description`](#fn-engine-get_block_description) · [`engine.set_block_name_display`](#fn-engine-set_block_name_display) · [`engine.get_block_id`](#fn-engine-get_block_id) · [`engine.get_block_name`](#fn-engine-get_block_name) · [`engine.get_block_text`](#fn-engine-get_block_text) · [`engine.set_block_text`](#fn-engine-set_block_text) · [`engine.edit_block_text`](#fn-engine-edit_block_text) · [`engine.get_connection_status`](#fn-engine-get_connection_status) · [`engine.get_dig_progress`](#fn-engine-get_dig_progress) · [`engine.get_fluid`](#fn-engine-get_fluid) · [`engine.get_game_info`](#fn-engine-get_game_info) · [`engine.get_keybinds`](#fn-engine-get_keybinds) · [`engine.get_lan_games`](#fn-engine-get_lan_games) · [`engine.get_light`](#fn-engine-get_light) · [`engine.get_light_level`](#fn-engine-get_light_level) · [`engine.get_metadata`](#fn-engine-get_metadata) · [`engine.get_network_info`](#fn-engine-get_network_info) · [`engine.get_online_players`](#fn-engine-get_online_players) · [`engine.get_player_info`](#fn-engine-get_player_info) · [`engine.get_player_list`](#fn-engine-get_player_list) · [`engine.get_player_mode`](#fn-engine-get_player_mode) · [`engine.get_player_name`](#fn-engine-get_player_name) · [`engine.get_player_position`](#fn-engine-get_player_position) · [`engine.get_player_state`](#fn-engine-get_player_state) · [`engine.get_server_game_mode`](#fn-engine-get_server_game_mode) · [`engine.get_server_info`](#fn-engine-get_server_info) · [`engine.get_server_profile`](#fn-engine-get_server_profile) · [`engine.get_server_settings`](#fn-engine-get_server_settings) · [`engine.get_server_status`](#fn-engine-get_server_status) · [`engine.get_shared`](#fn-engine-get_shared) · [`engine.get_storage`](#fn-engine-get_storage) · [`engine.get_swing`](#fn-engine-get_swing) · [`engine.get_texture_pack`](#fn-engine-get_texture_pack) · [`engine.get_video_settings`](#fn-engine-get_video_settings) · [`engine.get_ui_setting`](#fn-engine-get_ui_setting) · [`engine.set_ui_setting`](#fn-engine-set_ui_setting) · [`engine.get_worlds`](#fn-engine-get_worlds) · [`engine.give_item`](#fn-engine-give_item) · [`engine.has_player_password`](#fn-engine-has_player_password) · [`engine.has_server_build`](#fn-engine-has_server_build) · [`engine.has_server_icon`](#fn-engine-has_server_icon) · [`engine.host_game`](#fn-engine-host_game) · [`engine.is_authority`](#fn-engine-is_authority) · [`engine.is_creative`](#fn-engine-is_creative) · [`engine.is_fluid_source`](#fn-engine-is_fluid_source) · [`engine.is_flying`](#fn-engine-is_flying) · [`engine.is_in_game`](#fn-engine-is_in_game) · [`engine.is_inventory_open`](#fn-engine-is_inventory_open) · [`engine.is_left_handed`](#fn-engine-is_left_handed) · [`engine.is_opaque`](#fn-engine-is_opaque) · [`engine.is_operator`](#fn-engine-is_operator) · [`engine.is_player_operator`](#fn-engine-is_player_operator) · [`engine.is_outdoors`](#fn-engine-is_outdoors) · [`engine.is_paused`](#fn-engine-is_paused) · [`engine.is_replaceable`](#fn-engine-is_replaceable) · [`engine.is_scanning_lan`](#fn-engine-is_scanning_lan) · [`engine.is_server`](#fn-engine-is_server) · [`engine.is_third_person`](#fn-engine-is_third_person) · [`engine.get_camera_mode`](#fn-engine-get_camera_mode) · [`engine.set_camera_mode`](#fn-engine-set_camera_mode) · [`engine.set_player_look`](#fn-engine-set_player_look) · [`engine.get_player_look`](#fn-engine-get_player_look) · [`engine.set_hud_visible`](#fn-engine-set_hud_visible) · [`engine.is_hud_visible`](#fn-engine-is_hud_visible) · [`engine.is_world_generator`](#fn-engine-is_world_generator) · [`engine.join_server`](#fn-engine-join_server) · [`engine.key_name`](#fn-engine-key_name) · [`engine.kick_player`](#fn-engine-kick_player) · [`engine.list_blocks`](#fn-engine-list_blocks) · [`engine.list_fluids`](#fn-engine-list_fluids) · [`engine.list_games`](#fn-engine-list_games) · [`engine.list_mods`](#fn-engine-list_mods) · [`engine.list_mods_for_game`](#fn-engine-list_mods_for_game) · [`engine.get_world_mods`](#fn-engine-get_world_mods) · [`engine.set_world_mod`](#fn-engine-set_world_mod) · [`engine.list_server_profiles`](#fn-engine-list_server_profiles) · [`engine.list_servers`](#fn-engine-list_servers) · [`engine.list_texture_packs`](#fn-engine-list_texture_packs) · [`engine.list_worlds`](#fn-engine-list_worlds) · [`engine.load_animations`](#fn-engine-load_animations) · [`engine.message_player`](#fn-engine-message_player) · [`engine.player_set_block`](#fn-engine-player_set_block) · [`engine.load_model`](#fn-engine-load_model) · [`engine.move_model`](#fn-engine-move_model) · [`engine.open_mods_folder`](#fn-engine-open_mods_folder) · [`engine.open_server_profile_folder`](#fn-engine-open_server_profile_folder) · [`engine.open_settings`](#fn-engine-open_settings) · [`engine.open_texture_packs_folder`](#fn-engine-open_texture_packs_folder) · [`engine.override_block`](#fn-engine-override_block) · [`engine.pause`](#fn-engine-pause) · [`engine.ping_server`](#fn-engine-ping_server) · [`engine.play_world`](#fn-engine-play_world) · [`engine.quit`](#fn-engine-quit) · [`engine.quit_to_menu`](#fn-engine-quit_to_menu) · [`engine.reload_mods`](#fn-engine-reload_mods) · [`engine.register_abm`](#fn-engine-register_abm) · [`engine.register_random_tick`](#fn-engine-register_random_tick) · [`engine.drop_item`](#fn-engine-drop_item) · [`engine.register_block`](#fn-engine-register_block) · [`engine.register_lbm`](#fn-engine-register_lbm) · [`engine.register_fluid`](#fn-engine-register_fluid) · [`engine.register_fluid_reaction`](#fn-engine-register_fluid_reaction) · [`engine.register_item_use`](#fn-engine-register_item_use) · [`engine.remove_model`](#fn-engine-remove_model) · [`engine.request_harvest`](#fn-engine-request_harvest) · [`engine.reset_keybinds`](#fn-engine-reset_keybinds) · [`engine.respawn_player`](#fn-engine-respawn_player) · [`engine.resume`](#fn-engine-resume) · [`engine.save_server_profile`](#fn-engine-save_server_profile) · [`engine.save_servers`](#fn-engine-save_servers) · [`engine.save_world`](#fn-engine-save_world) · [`engine.send_chat`](#fn-engine-send_chat) · [`engine.send_to_all`](#fn-engine-send_to_all) · [`engine.send_to_player`](#fn-engine-send_to_player) · [`engine.send_to_server`](#fn-engine-send_to_server) · [`engine.set_player_dimension`](#fn-engine-set_player_dimension) · [`engine.get_player_dimension`](#fn-engine-get_player_dimension) · [`engine.set_active_world`](#fn-engine-set_active_world) · [`engine.set_ambient_occlusion`](#fn-engine-set_ambient_occlusion) · [`engine.set_block`](#fn-engine-set_block) · [`engine.set_block_meta`](#fn-engine-set_block_meta) · [`engine.set_creative`](#fn-engine-set_creative) · [`engine.set_dig_crack_texture`](#fn-engine-set_dig_crack_texture) · [`engine.set_first_person_arm`](#fn-engine-set_first_person_arm) · [`engine.set_first_person_hand`](#fn-engine-set_first_person_hand) · [`engine.set_third_person_item`](#fn-engine-set_third_person_item) · [`engine.set_fly_allowed`](#fn-engine-set_fly_allowed) · [`engine.set_flying`](#fn-engine-set_flying) · [`engine.set_footstep_distance`](#fn-engine-set_footstep_distance) · [`engine.set_fov`](#fn-engine-set_fov) · [`engine.set_inventory_open`](#fn-engine-set_inventory_open) · [`engine.set_keybind`](#fn-engine-set_keybind) · [`engine.set_mod_enabled`](#fn-engine-set_mod_enabled) · [`engine.set_model_visible`](#fn-engine-set_model_visible) · [`engine.set_moon_texture`](#fn-engine-set_moon_texture) · [`engine.set_place_repeat`](#fn-engine-set_place_repeat) · [`engine.set_player_controls`](#fn-engine-set_player_controls) · [`engine.set_player_name`](#fn-engine-set_player_name) · [`engine.set_player_mode`](#fn-engine-set_player_mode) · [`engine.set_player_password`](#fn-engine-set_player_password) · [`engine.set_player_position`](#fn-engine-set_player_position) · [`engine.set_server_setting`](#fn-engine-set_server_setting) · [`engine.set_shared`](#fn-engine-set_shared) · [`engine.set_smooth_lighting`](#fn-engine-set_smooth_lighting) · [`engine.set_storage`](#fn-engine-set_storage) · [`engine.set_sun_texture`](#fn-engine-set_sun_texture) · [`engine.set_texture_pack`](#fn-engine-set_texture_pack) · [`engine.set_video_setting`](#fn-engine-set_video_setting) · [`engine.start_game`](#fn-engine-start_game) · [`engine.start_server_profile`](#fn-engine-start_server_profile) · [`engine.stop_hosting`](#fn-engine-stop_hosting) · [`engine.stop_server_profile`](#fn-engine-stop_server_profile) · [`engine.swing_hand`](#fn-engine-swing_hand) · [`engine.take_world_error`](#fn-engine-take_world_error) · [`engine.teleport_player`](#fn-engine-teleport_player) · [`engine.write_api_reference`](#fn-engine-write_api_reference)

[`engine.register_biome`](#fn-engine-register_biome) · [`engine.set_mapgen_style`](#fn-engine-set_mapgen_style)

**remote** (8)  
[`remote.check_url`](#fn-remote-check_url) · [`remote.fetch`](#fn-remote-fetch) · [`remote.get_cached`](#fn-remote-get_cached) · [`remote.is_available`](#fn-remote-is_available) · [`remote.null`](#fn-remote-null) · [`remote.refresh`](#fn-remote-refresh) · [`remote.unwatch`](#fn-remote-unwatch) · [`remote.watch`](#fn-remote-watch)

**creative** (the creative inventory, from the game's inventory mod)  
[`creative.get_held`](#fn-creative-hold) · [`creative.hold`](#fn-creative-hold) · [`creative.register_category`](#fn-creative-register_category) · [`creative.register_tab`](#fn-creative-register_tab) · [`creative.set_category`](#fn-creative-set_category)

**ui_kit** (`require("ui_kit")`)  
[`kit.embed`](#fn-uikit-embed) · [`kit.form`](#fn-uikit-form) · [`kit.theme`](#fn-uikit-theme) · [`form:open`](#fn-uikit-open) · [`f:button`](#fn-uikit-button) · [`f:button_width`](#fn-uikit-button_width) · [`f:text_width`](#fn-uikit-text_width) · [`f:checkbox`](#fn-uikit-checkbox) · [`f:draggable`](#fn-uikit-draggable) · [`f:dragging`](#fn-uikit-dragging) · [`f:drop_target`](#fn-uikit-drop_target) · [`f:field`](#fn-uikit-field) · [`f:focus_window`](#fn-uikit-focus_window) · [`f:icon`](#fn-uikit-icon) · [`f:image`](#fn-uikit-image) · [`f:item`](#fn-uikit-item) · [`f:label`](#fn-uikit-label) · [`f:list`](#fn-uikit-list) · [`f:maximize_window`](#fn-uikit-maximize_window) · [`f:window_state`](#fn-uikit-window_state) · [`f:popup`](#fn-uikit-popup) · [`f:scroll_area`](#fn-uikit-scroll_area) · [`f:set_work_area`](#fn-uikit-set_work_area) · [`f:slider`](#fn-uikit-slider) · [`f:take_click`](#fn-uikit-take_click) · [`f:take_scroll`](#fn-uikit-take_scroll) · [`f:text`](#fn-uikit-text) · [`f:window`](#fn-uikit-window) · [`f:window_list`](#fn-uikit-window_list) · [`kit.selection`](#fn-uikit-selection) · [`kit.icon_grid`](#fn-uikit-icon_grid) · [`kit.overlaps`](#fn-uikit-overlaps) · [`f:marquee`](#fn-uikit-marquee) · [`f:selected_windows`](#fn-uikit-selected_windows)

**world** (11)  
[`world.get_cave_settings`](#fn-world-get_cave_settings) · [`world.get_caves_enabled`](#fn-world-get_caves_enabled) · [`world.get_falling_blocks`](#fn-world-get_falling_blocks) · [`world.get_loaded_chunks`](#fn-world-get_loaded_chunks) · [`world.get_pending_chunks`](#fn-world-get_pending_chunks) · [`world.get_render_distance`](#fn-world-get_render_distance) · [`world.set_cave_settings`](#fn-world-set_cave_settings) · [`world.set_caves_enabled`](#fn-world-set_caves_enabled) · [`world.set_load_budget`](#fn-world-set_load_budget) · [`world.set_mesh_budget`](#fn-world-set_mesh_budget) · [`world.set_render_distance`](#fn-world-set_render_distance)

**ui** (37)  
[`ui.draw_block_icon`](#fn-ui-draw_block_icon) · [`ui.draw_button`](#fn-ui-draw_button) · [`ui.draw_circle`](#fn-ui-draw_circle) · [`ui.draw_gradient`](#fn-ui-draw_gradient) · [`ui.draw_image`](#fn-ui-draw_image) · [`ui.draw_line`](#fn-ui-draw_line) · [`ui.draw_pie`](#fn-ui-draw_pie) · [`ui.draw_player_preview`](#fn-ui-draw_player_preview) · [`ui.draw_polygon`](#fn-ui-draw_polygon) · [`ui.draw_rect`](#fn-ui-draw_rect) · [`ui.draw_rect_outline`](#fn-ui-draw_rect_outline) · [`ui.draw_ring`](#fn-ui-draw_ring) · [`ui.draw_rounded_rect`](#fn-ui-draw_rounded_rect) · [`ui.draw_server_icon`](#fn-ui-draw_server_icon) · [`ui.draw_text`](#fn-ui-draw_text) · [`ui.draw_triangle`](#fn-ui-draw_triangle) · [`ui.get_all_blocks`](#fn-ui-get_all_blocks) · [`ui.get_block_info`](#fn-ui-get_block_info) · [`ui.get_button_text_color`](#fn-ui-get_button_text_color) · [`ui.get_clipboard`](#fn-ui-get_clipboard) · [`ui.get_image_size`](#fn-ui-get_image_size) · [`ui.get_key_events`](#fn-ui-get_key_events) · [`ui.get_mouse`](#fn-ui-get_mouse) · [`ui.get_mouse_events`](#fn-ui-get_mouse_events) · [`ui.get_mouse_pos`](#fn-ui-get_mouse_pos) · [`ui.get_scroll`](#fn-ui-get_scroll) · [`ui.get_time`](#fn-ui-get_time) · [`ui.get_typed_text`](#fn-ui-get_typed_text) · [`ui.is_key_down`](#fn-ui-is_key_down) · [`ui.is_mouse_down`](#fn-ui-is_mouse_down) · [`ui.keys`](#fn-ui-keys) · [`ui.mods`](#fn-ui-mods) · [`ui.pop_clip`](#fn-ui-pop_clip) · [`ui.push_clip`](#fn-ui-push_clip) · [`ui.set_clipboard`](#fn-ui-set_clipboard) · [`ui.set_cursor`](#fn-ui-set_cursor) · [`ui.text_height`](#fn-ui-text_height) · [`ui.text_width`](#fn-ui-text_width)

**dimensions** (8)  
[`dimensions.register`](#fn-dimensions-register) · [`dimensions.get`](#fn-dimensions-get) · [`dimensions.list`](#fn-dimensions-get) · [`dimensions.exists`](#fn-dimensions-get) · [`dimensions.current`](#fn-dimensions-current) · [`dimensions.run_in`](#fn-dimensions-run_in) · [`dimensions.load_area`](#fn-dimensions-load_area) · [`portals.register`](#fn-portals-register)

**signs** (9, mods/base/signs.lua)  
[`signs.register_action`](#fn-signs-register_action) · [`signs.set_action`](#fn-signs-register_action) · [`signs.get_action`](#fn-signs-register_action) · [`signs.register`](#fn-signs-register) · [`signs.register_style_item`](#fn-signs-register) · [`signs.open_editor`](#fn-signs-register) · [`signs.is_sign`](#fn-signs-register) · [`signs.get_text`](#fn-signs-register) · [`signs.set_text`](#fn-signs-register)

**mirrors** (5, mods/base/mirrors.lua)  
[`mirrors.register`](#fn-mirrors-register) · [`mirrors.register_frame`](#fn-mirrors-register_frame) · [`mirrors.place`](#fn-mirrors-place) · [`mirrors.get_facing`](#fn-mirrors-get_facing) · [`mirrors.is_mirror`](#fn-mirrors-is_mirror)

**trees** (10, mods/base/trees.lua)  
[`trees.register`](#fn-trees-register) · [`trees.register_json`](#fn-trees-register_json) · [`trees.grow`](#fn-trees-grow) · [`trees.can_grow`](#fn-trees-can_grow) · [`trees.build`](#fn-trees-build) · [`trees.place_in_chunk`](#fn-trees-place_in_chunk) · [`trees.for_biome`](#fn-trees-for_biome) · [`trees.pick`](#fn-trees-pick) · [`trees.register_sapling`](#fn-trees-register_sapling) · [`trees.register_decorator`](#fn-trees-register_decorator)

**advancements** (14, mods/base/advancements.lua)  
[`advancements.register`](#fn-advancements-register) · [`advancements.register_json`](#fn-advancements-register_json) · [`advancements.trigger`](#fn-advancements-trigger) · [`advancements.grant`](#fn-advancements-grant) · [`advancements.revoke`](#fn-advancements-revoke) · [`advancements.reset`](#fn-advancements-reset) · [`advancements.has`](#fn-advancements-has) · [`advancements.progress`](#fn-advancements-progress) · [`advancements.completed`](#fn-advancements-completed) · [`advancements.list`](#fn-advancements-list) · [`advancements.get`](#fn-advancements-get) · [`advancements.on_grant`](#fn-advancements-on_grant) · [`advancements.register_trigger`](#fn-advancements-register_trigger) · [`advancements.open`](#fn-advancements-open)

**lang** (12, mods/base/lang.lua)  
[`lang.t`](#fn-lang-t) · [`lang.t_or`](#fn-lang-t_or) · [`lang.has`](#fn-lang-has) · [`lang.gettext`](#fn-lang-gettext) · [`lang.add_file`](#fn-lang-add_file) · [`lang.add_files`](#fn-lang-add_files) · [`lang.add`](#fn-lang-add) · [`lang.translator`](#fn-lang-translator) · [`lang.set`](#fn-lang-set) · [`lang.get`](#fn-lang-get) · [`lang.list`](#fn-lang-list) · [`lang.on_change`](#fn-lang-on_change) · [`lang.open_picker`](#fn-lang-open_picker)

**aurora** (6, mods/aurora)  
[`aurora.set_options`](#fn-aurora-set_options) · [`aurora.start`](#fn-aurora-start) · [`aurora.stop`](#fn-aurora-stop) · [`aurora.is_active`](#fn-aurora-is_active) · [`aurora.is_visible`](#fn-aurora-is_visible) · [`aurora.on_change`](#fn-aurora-on_change)

**hud** (21, mods/base/hud.lua)  
[`hud.actionbar`](#fn-hud-actionbar) · [`hud.bossbar`](#fn-hud-bossbar) · [`hud.clear`](#fn-hud-show) · [`hud.decode`](#fn-hud-encode) · [`hud.encode`](#fn-hud-encode) · [`hud.get`](#fn-hud-get) · [`hud.hide`](#fn-hud-hide) · [`hud.hide_here`](#fn-hud-show_here) · [`hud.image`](#fn-hud-image) · [`hud.is_visible`](#fn-hud-set_visible) · [`hud.list`](#fn-hud-get) · [`hud.register_type`](#fn-hud-register_type) · [`hud.set_visible`](#fn-hud-set_visible) · [`hud.show`](#fn-hud-show) · [`hud.show_here`](#fn-hud-show_here) · [`hud.shown`](#fn-hud-shown) · [`hud.sidebar`](#fn-hud-sidebar) · [`hud.style`](#fn-hud-style) · [`hud.text`](#fn-hud-text) · [`hud.timer`](#fn-hud-timer) · [`hud.title`](#fn-hud-title) · [`hud.update`](#fn-hud-update)

**hotbar** (17)  
[`hotbar.get_active_slot`](#fn-hotbar-get_active_slot) · [`hotbar.get_rect`](#fn-hotbar-get_rect) · [`hotbar.get_size`](#fn-hotbar-get_size) · [`hotbar.get_slot_block`](#fn-hotbar-get_slot_block) · [`hotbar.get_slot_count`](#fn-hotbar-get_slot_count) · [`hotbar.get_slot`](#fn-hotbar-get_slot) · [`hotbar.is_creative_open`](#fn-hotbar-is_creative_open) · [`hotbar.set_active_slot`](#fn-hotbar-set_active_slot) · [`hotbar.set_creative_open`](#fn-hotbar-set_creative_open) · [`hotbar.set_position`](#fn-hotbar-set_position) · [`hotbar.set_selected_texture`](#fn-hotbar-set_selected_texture) · [`hotbar.set_size`](#fn-hotbar-set_size) · [`hotbar.set_slot_size`](#fn-hotbar-set_slot_size) · [`hotbar.set_slot`](#fn-hotbar-set_slot) · [`hotbar.set_texture_scale`](#fn-hotbar-set_texture_scale) · [`hotbar.set_texture`](#fn-hotbar-set_texture) · [`hotbar.toggle_creative`](#fn-hotbar-toggle_creative)

**chat** (2)  
[`chat.register_command`](#fn-chat-register_command) · [`chat.send`](#fn-chat-send)

**entities** (13, and the `self` functions)  
[`entities.register`](#fn-entities-register) · [`entities.spawn`](#fn-entities-spawn) · [`entities.get`](#fn-entities-get) · [`entities.get_all`](#fn-entities-get) · [`entities.in_radius`](#fn-entities-in_radius) · [`entities.nearest_player`](#fn-entities-nearest_player) · [`entities.get_players`](#fn-entities-get_players) · [`entities.damage_player`](#fn-entities-damage_player) · [`entities.drop_item`](#fn-entities-drop_item) · [`entities.get_attack_damage`](#fn-entities-get_attack_damage) · [`entities.register_spawn`](#fn-entities-register_spawn) · [`entities.line_of_sight`](#fn-entities-line_of_sight) · [`entities.find_path`](#fn-entities-find_path) · [`self:go_to`](#fn-entity-go_to) · [`self:wander`](#fn-entity-wander) · [`self:path_state`](#fn-entity-path_state) · [`self:can_see`](#fn-entity-can_see) · [`self:find_land`](#fn-entity-find_land) · [`self:is_blocked`](#fn-entity-is_blocked) · [`self:walk`](#fn-entity-walk) · [`self:walk_to`](#fn-entity-walk_to) · [`self:set_animation`](#fn-entity-set_animation) · [`self:damage`](#fn-entity-damage) · [`self:get_pos`](#fn-entity-get_pos)

**sky** (38)  
[`world.read_region`](#fn-world-read_region) · [`world.write_region`](#fn-world-write_region) · [`world.fill`](#fn-world-fill) · [`world.replace`](#fn-world-replace) · [`world.count`](#fn-world-count) · [`world.move_region`](#fn-world-move_region) · [`world.is_moving`](#fn-world-is_moving) · [`world.new_region`](#fn-world-new_region) · [`world.region_from_text`](#fn-world-region_from_text) · [`world.save_schematic`](#fn-world-save_schematic) · [`world.load_schematic`](#fn-world-load_schematic) · [`world.list_schematics`](#fn-world-list_schematics) · [`world.delete_schematic`](#fn-world-delete_schematic) · [`engine.set_outline`](#fn-engine-set_outline) · [`engine.clear_outline`](#fn-engine-clear_outline)

[`sky.add_light`](#fn-sky-add_light) · [`sky.set_bloom`](#fn-sky-set_bloom) · [`sky.get_bloom`](#fn-sky-get_bloom) · [`sky.set_sun_shafts`](#fn-sky-set_sun_shafts) · [`sky.add_time`](#fn-sky-add_time) · [`sky.flash`](#fn-sky-flash) · [`sky.lightning_bolt`](#fn-sky-lightning_bolt) · [`sky.get_clock`](#fn-sky-get_clock) · [`sky.get_day`](#fn-sky-get_day) · [`sky.get_day_length`](#fn-sky-get_day_length) · [`sky.get_light`](#fn-sky-get_light) · [`sky.get_moon_phase`](#fn-sky-get_moon_phase) · [`sky.get_precipitation`](#fn-sky-get_precipitation) · [`sky.get_rain_intensity`](#fn-sky-get_rain_intensity) · [`sky.get_stars`](#fn-sky-get_stars) · [`sky.set_aurora`](#fn-sky-set_aurora) · [`sky.get_aurora`](#fn-sky-get_aurora) · [`sky.get_time`](#fn-sky-get_time) · [`sky.get_time_speed`](#fn-sky-get_time_speed) · [`sky.move_light`](#fn-sky-move_light) · [`sky.remove_light`](#fn-sky-remove_light) · [`sky.reset`](#fn-sky-reset) · [`sky.set_ambient_color`](#fn-sky-set_ambient_color) · [`sky.set_ambient_intensity`](#fn-sky-set_ambient_intensity) · [`sky.set_block_light_strength`](#fn-sky-set_block_light_strength) · [`sky.set_brightness`](#fn-sky-set_brightness) · [`sky.set_celestial`](#fn-sky-set_celestial) · [`sky.set_day_length`](#fn-sky-set_day_length) · [`sky.set_fog_color`](#fn-sky-set_fog_color) · [`sky.set_held_light`](#fn-sky-set_held_light) · [`sky.set_light`](#fn-sky-set_light) · [`sky.set_min_light`](#fn-sky-set_min_light) · [`sky.set_moon_phase`](#fn-sky-set_moon_phase) · [`sky.set_moon_textures`](#fn-sky-set_moon_textures) · [`sky.set_precipitation`](#fn-sky-set_precipitation) · [`sky.set_rain_intensity`](#fn-sky-set_rain_intensity) · [`sky.set_sky_tint`](#fn-sky-set_sky_tint) · [`sky.set_stars`](#fn-sky-set_stars) · [`sky.set_sun_color`](#fn-sky-set_sun_color) · [`sky.set_sun_intensity`](#fn-sky-set_sun_intensity) · [`sky.set_time`](#fn-sky-set_time) · [`sky.set_time_speed`](#fn-sky-set_time_speed)

**lights** (11, spotlights)  
[`lights.add_spot`](#fn-lights-add_spot) · [`lights.set`](#fn-lights-set) · [`lights.get`](#fn-lights-get) · [`lights.aim`](#fn-lights-aim) · [`lights.remove`](#fn-lights-remove) · [`lights.list`](#fn-lights-list) · [`lights.clear`](#fn-lights-clear) · [`lights.set_haze`](#fn-lights-set_haze) · [`lights.get_haze`](#fn-lights-get_haze) · [`lights.get_quality`](#fn-lights-get_quality)

**clouds** (9)  
[`clouds.set_cell_size`](#fn-clouds-set_cell_size) · [`clouds.set_clump`](#fn-clouds-set_clump) · [`clouds.set_color`](#fn-clouds-set_color) · [`clouds.set_height`](#fn-clouds-set_height) · [`clouds.set_night_color`](#fn-clouds-set_night_color) · [`clouds.set_scroll_speed`](#fn-clouds-set_scroll_speed) · [`clouds.set_texture`](#fn-clouds-set_texture) · [`clouds.set_thickness`](#fn-clouds-set_thickness) · [`clouds.set_threshold`](#fn-clouds-set_threshold) · [`clouds.set_weather`](#fn-clouds-set_weather)

**fog** (10)  
[`fog.clear_veil`](#fn-fog-clear_veil) · [`fog.set_day_color`](#fn-fog-set_day_color) · [`fog.set_density`](#fn-fog-set_density) · [`fog.set_enabled`](#fn-fog-set_enabled) · [`fog.set_exponential`](#fn-fog-set_exponential) · [`fog.set_night_color`](#fn-fog-set_night_color) · [`fog.set_rain_scale`](#fn-fog-set_rain_scale) · [`fog.set_range`](#fn-fog-set_range) · [`fog.set_sunset_color`](#fn-fog-set_sunset_color) · [`fog.set_veil`](#fn-fog-set_veil)

**underwater** (6)  
[`underwater.set_deep_color`](#fn-underwater-set_deep_color) · [`underwater.set_fade`](#fn-underwater-set_fade) · [`underwater.set_full_depth`](#fn-underwater-set_full_depth) · [`underwater.set_shallow_color`](#fn-underwater-set_shallow_color) · [`underwater.set_tint_strength`](#fn-underwater-set_tint_strength) · [`underwater.set_visibility`](#fn-underwater-set_visibility)

**sound** (14)  
[`sound.exists`](#fn-sound-exists) · [`sound.fade`](#fn-sound-fade) · [`sound.get_music`](#fn-sound-get_music) · [`sound.get_volume`](#fn-sound-get_volume) · [`sound.is_available`](#fn-sound-is_available) · [`sound.is_playing`](#fn-sound-is_playing) · [`sound.play`](#fn-sound-play) · [`sound.play_music`](#fn-sound-play_music) · [`sound.set_gain`](#fn-sound-set_gain) · [`sound.set_pitch`](#fn-sound-set_pitch) · [`sound.set_position`](#fn-sound-set_position) · [`sound.set_volume`](#fn-sound-set_volume) · [`sound.stop`](#fn-sound-stop) · [`sound.stop_music`](#fn-sound-stop_music)

**menu** (3)  
[`menu.get_active_game`](#fn-menu-get_active_game) · [`menu.get_games`](#fn-menu-get_games) · [`menu.set_active_game`](#fn-menu-set_active_game)

**Block light properties** (4)  
[`light`, `light_color`, `light_filter`, `light_absorb`](#fn-block-light)

**chunk (in generate_chunk)** (6)  
[`chunk:get_block`](#fn-chunk-get_block) · [`chunk:get_metadata`](#fn-chunk-get_metadata) · [`chunk:set_block`](#fn-chunk-set_block) · [`chunk:set_block_with_meta`](#fn-chunk-set_block_with_meta) · [`chunk:set_metadata`](#fn-chunk-set_metadata) · [`chunk:set_tint`](#fn-chunk-set_tint)

**model, bone and animation objects** (12)  
[`model:get_bone`](#fn-model-get_bone) · [`model:reset_pose`](#fn-model-reset_pose) · [`model:is_loaded`](#fn-model-is_loaded) · [`bone:get_rotation`](#fn-bone-get_rotation) · [`bone:set_position`](#fn-bone-set_position) · [`bone:set_rotation`](#fn-bone-set_rotation) · [`bone:set_visible`](#fn-bone-set_visible) · [`anims:get`](#fn-animationset-get) · [`anims:names`](#fn-animationset-names) · [`anim:apply`](#fn-animation-apply) · [`anim:get_length`](#fn-animation-get_length) · [`anim:get_name`](#fn-animation-get_name) · [`anim:is_looping`](#fn-animation-is_looping) · [`anim:set_loop`](#fn-animation-set_loop)

**Hooks (functions you define)** (42)  
[`can_edit_block`](#fn-hooks-can_edit_block) · [`can_edit_text`](#fn-hooks-can_edit_text) · [`generate_chunk`](#fn-hooks-generate_chunk) · [`get_dig_time`](#fn-hooks-get_dig_time) · [`get_foliage_color`](#fn-hooks-get_foliage_color) · [`get_grass_color`](#fn-hooks-get_grass_color) · [`get_water_color`](#fn-hooks-get_water_color) · [`handle_inventory_click`](#fn-hooks-handle_inventory_click) · [`handle_inventory_key`](#fn-hooks-handle_inventory_key) · [`handle_inventory_scroll`](#fn-hooks-handle_inventory_scroll) · [`handle_pause_click`](#fn-hooks-handle_pause_click) · [`handle_settings_mouse`](#fn-hooks-handle_settings_mouse) · [`on_block_broken`](#fn-hooks-on_block_broken) · [`on_block_placed`](#fn-hooks-on_block_placed) · [`on_char_input`](#fn-hooks-on_char_input) · [`can_pick_up_item`](#fn-hooks-can_pick_up_item) · [`on_chat_command`](#fn-hooks-on_chat_command) · [`on_player_drop`](#fn-hooks-on_player_drop) · [`on_chat_complete`](#fn-hooks-on_chat_complete) · [`on_dig_block`](#fn-hooks-on_dig_block) · [`on_dimension_change`](#fn-hooks-on_dimension_change) · [`on_player_change_dimension`](#fn-hooks-on_player_change_dimension) · [`on_game_mode`](#fn-hooks-on_game_mode) · [`on_hotbar_full`](#fn-hooks-on_hotbar_full) · [`on_mod_message`](#fn-hooks-on_mod_message) · [`on_pick_block`](#fn-hooks-on_pick_block) · [`on_player_chat`](#fn-hooks-on_player_chat) · [`on_player_click`](#fn-hooks-on_player_click) · [`on_player_death`](#fn-hooks-on_player_death) · [`on_player_harvest`](#fn-hooks-on_player_harvest) · [`on_player_join`](#fn-hooks-on_player_join) · [`on_player_leave`](#fn-hooks-on_player_leave) · [`on_right_click_block`](#fn-hooks-on_right_click_block) · [`on_scroll_input`](#fn-hooks-on_scroll_input) · [`on_server_message`](#fn-hooks-on_server_message) · [`on_server_start`](#fn-hooks-on_server_start) · [`on_server_stop`](#fn-hooks-on_server_stop) · [`on_shared_changed`](#fn-hooks-on_shared_changed) · [`on_update`](#fn-hooks-on_update) · [`on_use_hoe`](#fn-hooks-on_use_hoe) · [`on_use_scythe`](#fn-hooks-on_use_scythe) · [`render_creative_inventory`](#fn-hooks-render_creative_inventory) · [`render_hud`](#fn-hooks-render_hud) · [`render_hud_under`](#fn-hooks-render_hud_under) · [`render_inventory`](#fn-hooks-render_inventory) · [`render_mods`](#fn-hooks-render_mods) · [`render_multiplayer`](#fn-hooks-render_multiplayer) · [`render_pause_menu`](#fn-hooks-render_pause_menu) · [`render_player_list`](#fn-hooks-render_player_list) · [`render_settings`](#fn-hooks-render_settings) · [`render_texture_packs`](#fn-hooks-render_texture_packs) · [`render_world_select`](#fn-hooks-render_world_select) · [`set_world_seed`](#fn-hooks-set_world_seed) · [`toggle_main_inventory`](#fn-hooks-toggle_main_inventory) · [`update_player_animation`](#fn-hooks-update_player_animation)

**weather (mods/weather)** (11)  
[`weather.get`](#fn-weather-get) · [`weather.get_def`](#fn-weather-get_def) · [`weather.is_cold`](#fn-weather-is_cold) · [`weather.is_cycling`](#fn-weather-is_cycling) · [`weather.list`](#fn-weather-list) · [`weather.on_change`](#fn-weather-on_change) · [`weather.on_lightning`](#fn-weather-on_lightning) · [`weather.register`](#fn-weather-register) · [`weather.set`](#fn-weather-set) · [`weather.set_cycle`](#fn-weather-set_cycle) · [`weather.time_left`](#fn-weather-time_left)

**survival (mods/survival)** (21)  
[`survival.damage`](#fn-survival-damage) · [`survival.feed`](#fn-survival-feed) · [`survival.get_air`](#fn-survival-get_air) · [`survival.get_armor`](#fn-survival-get_armor) · [`survival.get_food`](#fn-survival-get_food) · [`survival.get_hp`](#fn-survival-get_hp) · [`survival.get_mode`](#fn-survival-get_mode) · [`survival.heal`](#fn-survival-heal) · [`survival.is_dead`](#fn-survival-is_dead) · [`survival.on_damage`](#fn-survival-on_damage) · [`survival.on_death`](#fn-survival-on_death) · [`survival.on_equip`](#fn-survival-on_equip) · [`survival.on_respawn`](#fn-survival-on_respawn) · [`survival.register_craft`](#fn-survival-register_craft) · [`survival.register_equipment`](#fn-survival-register_equipment) · [`survival.register_food`](#fn-survival-register_food) · [`survival.register_workbench`](#fn-survival-register_workbench) · [`survival.respawn`](#fn-survival-respawn) · [`survival.set_armor`](#fn-survival-set_armor) · [`survival.set_mode`](#fn-survival-set_mode) · [`survival.settings`](#fn-survival-settings)

**survival.inventory** (7)  
[`survival.inventory.add`](#fn-survival-inventory-add) · [`survival.inventory.clear`](#fn-survival-inventory-clear) · [`survival.inventory.get`](#fn-survival-inventory-get) · [`survival.inventory.is_open`](#fn-survival-inventory-is_open) · [`survival.inventory.pick`](#fn-survival-inventory-pick) · [`survival.inventory.set`](#fn-survival-inventory-set) · [`survival.inventory.size`](#fn-survival-inventory-size)

**buckets (Craft & Ruin's buckets mod)** (1)
[`buckets.register`](#fn-buckets-register)

**leafdecay (mods/leafdecay)** (1)  
[`leafdecay.on_decay`](#fn-leafdecay-on_decay)

**doors (mods/doors)** (4)  
[`doors.is_door`](#fn-doors-is_door) · [`doors.is_open`](#fn-doors-is_open) · [`doors.register`](#fn-doors-register) · [`doors.set_open`](#fn-doors-set_open)

**client (client mods)** (36)  
[`client.display_chat_message`](#fn-client-display_chat_message) · [`client.dofile`](#fn-client-dofile) · [`client.get_active_slot`](#fn-client-get_active_slot) · [`client.get_block`](#fn-client-get_block) · [`client.get_block_color`](#fn-client-get_block_color) · [`client.get_block_def`](#fn-client-get_block_def) · [`client.get_current_modname`](#fn-client-get_current_modname) · [`client.get_dig_progress`](#fn-client-get_dig_progress) · [`client.get_hotbar_size`](#fn-client-get_hotbar_size) · [`client.get_hotbar_slot`](#fn-client-get_hotbar_slot) · [`client.get_light_level`](#fn-client-get_light_level) · [`client.get_mod_names`](#fn-client-get_mod_names) · [`client.get_mod_storage`](#fn-client-get_mod_storage) · [`client.get_modpath`](#fn-client-get_modpath) · [`client.get_player_name`](#fn-client-get_player_name) · [`client.get_player_position`](#fn-client-get_player_position) · [`client.get_player_state`](#fn-client-get_player_state) · [`client.get_players`](#fn-client-get_players) · [`client.get_rules`](#fn-client-get_rules) · [`client.get_server_info`](#fn-client-get_server_info) · [`client.get_surface`](#fn-client-get_surface) · [`client.get_time`](#fn-client-get_time) · [`client.is_creative`](#fn-client-is_creative) · [`client.is_left_handed`](#fn-client-is_left_handed) · [`client.key_name`](#fn-client-key_name) · [`client.list_blocks`](#fn-client-list_blocks) · [`client.register_chat_command`](#fn-client-register_chat_command) · [`client.register_on_chat_message`](#fn-client-register_on_chat_message) · [`client.register_on_dig_block`](#fn-client-register_on_dig_block) · [`client.register_on_hud`](#fn-client-register_on_hud) · [`client.register_on_join`](#fn-client-register_on_join) · [`client.register_on_key`](#fn-client-register_on_key) · [`client.register_on_leave`](#fn-client-register_on_leave) · [`client.register_on_right_click_block`](#fn-client-register_on_right_click_block) · [`client.register_on_update`](#fn-client-register_on_update) · [`client.send_chat_message`](#fn-client-send_chat_message)

**default_sounds (mods/default_sounds)** (3)  
[`default_sounds.material`](#fn-default_sounds-material) · [`default_sounds.rules`](#fn-default_sounds-rules) · [`default_sounds.sets`](#fn-default_sounds-sets)

---

## 1. Folders

```text
BlockSmith.exe
BlockSmithServer.exe            dedicated server (see section 17)
lua_api.txt                     written at startup: what this build can do
games/
  craft_and_ruin/               a game: pick it on the title screen
    game.conf                   title = ..., author = ..., description = ...
    mods/                       the game's own mods (always loaded with it)
    lualib/                     this game's shared Lua modules (optional)
      ...
lualib/                         shared Lua modules for require() (json.lua, inspect.lua...) - never run on their own
mods/                           global mods: loaded with any game, can be switched off
  buckets/
    mod.conf                    title, author, description, version, depends, optional_depends, required = true|false,
                                image = preview image path relative to the mod (optional),
                                remote_sources = https://... (online content, section 21)
    preview.png                 optional image shown in the Mods screen
    init.lua                    if present, the ONLY file the engine runs (it loads the rest)
    textures/  models/
texturepacks/
  MyPack/pack.conf              title, author, description, image (optional path relative to the pack)
  MyPack/preview.png            optional image shown in the texture pack picker
                                any other image with a game's texture file name replaces it
saves/<world>/                  worlds
servers/<profile>/              dedicated server setups (engine.create_server_profile)
```

**How a mod's files run:**
- Mods run in a fixed order: global mods first, then the game's mods, each alphabetically by folder name. Mods with an `init.lua` run before loose `.lua` files. A mod whose `mod.conf` has `depends = a, b` (or `optional_depends`) runs after those mods.
- If a folder contains `init.lua`, only that file runs. Load your other files from it with `require("other")` or `dofile(g_CurrentModPath .. "/other.lua")`. See [Lua modules: require](#lua-modules-require).
- Otherwise every `.lua` file in the folder runs.
- While a file runs, `g_CurrentModPath` is its mod's folder. Textures and models are looked for there first, then in its `textures/` or `models/` folder.
- Players can switch global mods off on the Mods screen. A mod with `required = true` in `mod.conf` can't be switched off.

### Lua modules: require

<a id="fn-require"></a>`require("name")` loads a Lua file **once** and returns what it returns (later calls get the same value). It's the tidy way to split a mod into files, share code between mods, and use libraries other people wrote. It's looked for in this order:

| `require(...)` | finds |
|---|---|
| `require("helpers")` | `helpers.lua` (or `helpers/init.lua`) next to **the file that calls it**, so in your own mod |
| `require("util.vec")` | `util/vec.lua` in your mod: dots are folders |
| `require("json")` | a shared library: `lualib/json.lua` or `lualib/json/init.lua`, next to `mods/` (or the game's own `games/<game>/lualib/`) |
| `require("doors.api")` | `api.lua` in the **doors** mod: one mod can use another mod's files |

```lua
-- mods/claims/init.lua
local regions = require("regions")      -- mods/claims/regions.lua
local json    = require("json")         -- lualib/json.lua (a library you downloaded)

-- mods/claims/regions.lua
local M = {}
function M.inside(x, z) return math.abs(x) < 16 and math.abs(z) < 16 end
return M
```

- Put downloaded pure-Lua libraries (json.lua, inspect.lua, serpent...) in `lualib/`. Files there never run by themselves, only when a mod asks for them. Libraries that need a compiled DLL can't be used.
- `require("doors")` doesn't run another mod's `init.lua` again; ask for one of its files (`require("doors.api")`), and list the mod in your `depends` so it has loaded first.
- Module names are letters, digits, `_`, `-` and dots. `require` returns the module and the file it came from.

**What mods may load** (the same in the game, on LAN games and on the dedicated server):
- `require`, `dofile` and `loadfile` only read files inside the game's folder, the `mods/` folder and the `lualib/` folders. `..`, other drives and links pointing outside are refused. So a mod from the internet can't read your other files.
- `load` only takes Lua source text, never precompiled bytecode (which can crash the game).
- There's no `io`, `os` or `debug` library, and no way to load native DLLs (`package.loadlib` and C modules are gone). `coroutine` and `utf8` are there.
- Client mods have their own, stricter rules: see [Client mods](#20-client-mods).

**To make a new game:**
1. Make a folder in `games/` with a `game.conf`.
2. Put its mods in `games/<yours>/mods/`.
3. Pick it on the title screen.

Worlds remember which game made them.

## 2. Your first mod

A step-by-step version with explanations is in [Your first mod, step by step](#l2-your-first-mod-step-by-step).


`mods/hello/init.lua`:

<a id="fn-chat-register_command"></a><a id="fn-chat-send"></a><a id="fn-engine-register_block"></a><a id="fn-hooks-on_chat_command"></a>
```lua
-- A block
engine.register_block("ruby_block", 1, 1, 1, "ruby_block.png")

-- A chat command
chat.register_command("hello", "/hello", "Says hello")
local previous = on_chat_command          -- keep any other mod's handler
function on_chat_command(text)
    if text == "hello" then
        chat.send("Hello from my mod!", 1, 0.8, 0.2)
        return true                       -- handled
    end
    return previous and previous(text) or false
end

print("[Hello] loaded")
```

Put `ruby_block.png` (16×16) in `mods/hello/textures/` and start the game. The block appears
in the creative inventory, and `/hello` works in chat.

## 3. Blocks and items

<!-- NEW:POINTER 3-blocks-and-items -->
> **Drops, groups and recipes:** What a block drops is a loot table you can change from any mod ([N6. Loot tables](#n6-loot-tables)); groups are also tags ([N4. Tags](#n4-tags)); recipes have ids ([N5. Recipes](#n5-recipes)).
<!-- /NEW:POINTER 3-blocks-and-items -->

```lua
engine.register_block(name, r, g, b, texture [, overlay [, properties]])
```

**Colour (`r, g, b`):** a tint, from 0 to 1 (or 0 to 255). It only applies to faces marked for tinting, like grass.

**`texture`** is one of:
- `"stone.png"`: the same picture on every face
- `{ top = "log_top.png", bottom = "log_top.png", sides = "log.png" }`

**`overlay`** (optional) is a picture drawn over the side faces, like the grass edge on dirt: `"grass_side_overlay.png"` or `{ sides = "..." }`.

**`properties`** (all optional):

| key | default | meaning |
|---|---|---|
| `walkable` | true | solid: you collide with it |
| `selectable` | true | the crosshair can target and break it |
| `transparent` | false | see-through; drawn blended (glass, water) |
| `cutout` | false | see-through pixels cut out, no blending (leaves) |
| `pattern` | `"cube"` | `"plantlike"` = two crossed pictures (flowers, grass); `"slab"`, `"stairs"` ([slabs and stairs](#slabs-and-stairs)); `"door"`, `"sign"`, `"wall_sign"` |
| `rotation` | none | `"axis"`: a log, lying along the face it's put against ([logs](#turned-blocks)) |
| `mirror` | false | a mirror: a thin panel on the wall whose front reflects the room, players included. The picture is its frame. `true`, or a table `{ tint, clarity, glass }` ([mirrors](#mirrors)) |
| `waterloggable` | true | slabs and stairs can hold water; `false` stops it |
| `stairs_connect` | true | stairs join into corners with the stairs around them; `false`: always straight unless a shape is set ([corners](#stair-corners)) |
| `gravity` | false | falls like sand: with nothing solid below, it drops smoothly (speeding up as it falls) and lands on the first solid block. It falls through air, fluids and things you walk through (grass, flowers, torches are crushed). See [`world.get_falling_blocks`](#fn-world-get_falling_blocks). |
| `slipperiness` | 0 | players slide on it, as on Minecraft's ice (`0.98`): speed builds up and dies away slowly, and carries through a jump. `0` is an ordinary block. `engine.override_block` can set it too. Creatures and dropped items don't slide. |
| `bounce` | 0 | how much of the speed of a fall comes back: players, creatures and dropped items bounce off it (`0.8` is very springy). Sneaking players don't bounce. `engine.override_block` can set it too. |
| `tint` | false | tint all faces with r, g, b |
| `in_creative` | true | listed in the creative inventory |
| `description` | made from the name | the name players see, like Luanti's: `"Oak Log"`. It's shown above the hotbar for a moment when it's picked, in the inventory, and in `/give`'s answer. Without one, `log_oak` shows as "Log Oak". |
| `inventory_image` | none | shows a flat picture in the inventory and hotbar. The block becomes an **item**: right-click never places it |
| `animation` | none | the block's pictures are [animated](#animated-pictures): `{ frame_time = 0.15 }` (seconds each frame shows), or just `0.15` |
| `pick` | the block itself | what [pick block](#pick-block) gives for this block, e.g. `"wheat_seeds"` for a crop, or `"ruby_lamp"` for a lit lamp |

**Rules:**
- Up to 65535 blocks (ids are 16 bits; worlds save blocks by name, so the number never limits old worlds).
- Registering the same name twice keeps its first id and updates its settings. The console says so.
- Worlds save blocks by **name**, so the order you register them in doesn't matter.

**Metadata:** each block has one extra byte, 0–255. Water uses it for its flow level. Plants use bit 1 to mean "waterlogged". Slabs, stairs and logs keep their state in it (use [`engine.get_block_state`](#fn-engine-get_block_state) rather than the numbers). Your other blocks can use it for anything.

<a id="animated-pictures"></a>### Animated pictures

```lua
engine.register_block("mymod:lava_lamp", 1, 1, 1, "mymod_lava_lamp.png", nil, {
    description = "Lava Lamp",
    animation = { frame_time = 0.2 },   -- each frame shows for 0.2 seconds
})
```

An animated picture is a **vertical strip of square frames**, the top one first: four 16x16 frames make a 16x64 picture. With `animation` set, every picture the block has plays through its frames, over and over: its faces (one picture, or `top`, `bottom` and `sides`), its overlay and its `inventory_image`.

- It plays **everywhere the block is drawn**: placed in the world, in the hotbar and inventory icons, in the player's hand, as a dropped item, and while falling or being moved.
- All blocks with the same `frame_time` stay in step, and every player sees the same frame at the same time (the clock is the game's, not the block's).
- From 2 to 64 frames. A picture that isn't a strip (as tall as it is wide) just doesn't animate.
- Without `animation`, a strip shows its top frame only. So the same picture can be used still by one block and animated by another.
- Texture packs can replace a strip with their own: give it the same number of frames.
- Each frame takes a place in the texture list (1024 places, or fewer on old graphics cards, which the console reports when they run out). Long strips on many blocks use them up quickly.

`frame_time` is from 0.02 to 60 seconds. To show frames for different lengths of time, repeat a frame in the strip.

<a id="slabs-and-stairs"></a>### Slabs, stairs and logs

```lua
engine.register_block("mymod:oak_slab", 1, 1, 1, "oak_planks.png", nil, { pattern = "slab", description = "Oak Slab" })
engine.register_block("mymod:oak_stairs", 1, 1, 1, "oak_planks.png", nil, { pattern = "stairs", description = "Oak Stairs" })
engine.register_block("mymod:oak_log", 1, 1, 1, { top = "log_top.png", bottom = "log_top.png", sides = "log.png" }, nil, { rotation = "axis" })
```

That's all a game needs. The engine draws them, players and mobs collide with their real shape (and step up onto them without jumping), the crosshair outline fits them, and placing works like this:

- **Slabs** go on the bottom or top half of a block: the bottom half when put on a block's top or on the lower half of its side, the top half when put under a block or on the upper half of its side. A second slab of the same kind put on a slab's open side, or into its cell, makes a **double slab** (a full block, which drops two).
- **Stairs** face the way the player looks, so you walk up them going forward. Put under a block or on the upper half of a side, they're **upside down**. Stairs that meet another flight at a right angle join into an **inner or outer corner** by themselves ([corners](#stair-corners)).
- <a id="turned-blocks"></a>**Logs** (`rotation = "axis"`) stand upright, or lie along X or Z: along the face they were put against. Their `top` and `bottom` pictures are the ends, and turn with them.
- In the inventory, hotbar and hand slabs and stairs show in their shape (a bottom slab, a flight of stairs).

<a id="stair-corners"></a>**Stair corners.** A stair's shape is one of `"straight"`, `"inner_left"`, `"inner_right"`, `"outer_left"` and `"outer_right"`. Left and right are as you walk up it (looking the way it faces): an outer left corner keeps only the left quarter of the step, and an inner left corner adds the front-left quarter. By default it's worked out from the stairs around it each time they change:
- **outer**: the stair behind it (on its step side) faces left or right of it, and doesn't just continue a flight beside it;
- **inner**: the stair in front of it faces left or right of it, likewise.

Build with that and corners take care of themselves. To choose one yourself (a structure, a roof edge, a corner the automatic rule doesn't make), set it: `engine.set_block_state(x, y, z, { shape = "outer_left" })`. A set shape stays whatever is built around it; `shape = "auto"` goes back to joining. `engine.get_block_state` says the shape it has now and `shape_auto` (whether it's worked out). Stairs registered with `stairs_connect = false` never join by themselves (only a set shape turns them).

<a id="waterlogging"></a>**Waterlogging.** Slabs and stairs can hold water. A slab or stairs placed into a water source holds it; a water bucket used on one fills it, and an empty bucket takes the water back (the `buckets` mods do this). The water in it is a **source**: it flows out sideways like any source, but not down through a solid bottom (a bottom slab, upright stairs), and breaking the block leaves the water behind. Lava touching it reacts as with water but never replaces the block. A double slab is a full block and holds none. `waterloggable = false` turns this off for a block.

**Other blocks that hold water.** Any block can be registered (or `engine.override_block`ed) with:
- `waterlog = true`: it can hold water like a slab does (fences, chests, signs, coral).
- `always_wet = true`: it is always full of water (seaweed). The water is a source, so only place it in water.
- `current = 1` (or `-1`): a column that lifts (or drags down) whoever is in it.

`biome_tint = "water"` colours a block with the biome's water colour, from the optional hook `get_water_tint(x, z) -> r, g, b` (0 to 1).
The view under water is coloured by `get_water_color`.

**Swimming.** `engine.set_player_params` takes `swim_sprint` (how fast sprint-swimming is) and `swim_height` (how low the eyes drop while
swimming; 0 keeps the game's players upright). `engine.get_player_state()` has `swimming`. `engine.set_player_physics` also takes
`max_fall` (the fastest a player falls, 0 = no limit); a status effect can set it with `max_fall` in its definition.

**Newly made chunks.** `engine.register_lbm` with `run_on_generate = true` also runs on chunks as they are generated, not only on
chunks read from a save.

<a id="fn-engine-get_block_state"></a><a id="fn-engine-set_block_state"></a><a id="fn-engine-place_block"></a><a id="fn-engine-rotate_block"></a><a id="fn-engine-is_waterlogged"></a><a id="fn-engine-can_waterlog"></a><a id="fn-engine-set_waterlogged"></a>
| function | |
|---|---|
| `engine.get_block_state(x, y, z)` | `{ block, facing, upside_down, shape, shape_auto, axis, half, waterlogged, can_waterlog }` (only the fields that block has), or nil for air. Stairs: `facing` `"north"`, `"east"`, `"south"` or `"west"`, `upside_down`, `shape` ([corners](#stair-corners)). Logs: `axis` `"x"`, `"y"` or `"z"`. Slabs: `half` `"bottom"`, `"top"` or `"double"`. Mirrors: `facing`, `mirror = true`. |
| `engine.set_block_state(x, y, z, state)` | changes only the fields given: `engine.set_block_state(x, y, z, { facing = "east", shape = "inner_right", waterlogged = true })`. A field the block can't have is an error. |
| `engine.place_block(x, y, z, block [, state])` | a block with its state in one change: `engine.place_block(x, y, z, "mymod:oak_stairs", { facing = "north", upside_down = true })` |
| `engine.rotate_block(x, y, z [, turns])` | stairs and mirrors: a quarter turn clockwise seen from above (negative turns go the other way; a set shape turns with them); a log lying down swaps X and Z. False for a block that doesn't turn. |
| `engine.is_waterlogged(x, y, z)`, `engine.can_waterlog(x, y, z)` | |
| `engine.set_waterlogged(x, y, z, bool)` | true if it changed |

They work where the world runs and in a player's game (a joined player's changes go to the server like any edit). A player placing a block sets its state for you; use these for world generation, structures and tools (a wrench that turns blocks: `engine.rotate_block`).

### Doors

<a id="fn-doors-register"></a>The `doors` mod adds doors: two blocks tall, opened and closed with right-click, swinging toward their hinge. Place two side by side and they make a double door that opens from the middle. Add your own:

```lua
doors.register("door_birch", {
    top = "birch_door_top.png", bottom = "birch_door_bottom.png",   -- upper / lower half
    inventory_image = "door_birch_item.png",                         -- picture in the hotbar
    hardness = 3, tool = "axe",                                      -- optional
    sound_open = "default_wood_dig", sound_close = "default_wood_dig",
})
```

<a id="fn-doors-is_door"></a><a id="fn-doors-is_open"></a><a id="fn-doors-set_open"></a>`doors.is_door(name)`, `doors.is_open(x, y, z)` and `doors.set_open(x, y, z, open)` let other mods work doors, for example a pressure plate or a redstone-like mod.

**How it works:** the engine draws any block registered with `pattern = "door"` as a thin panel (3 pixels thick) and collides with only that panel, on the game and the server alike. You can aim through an open door's empty part. Transparent pixels in the picture (windows) show through. The block's metadata says where the panel is:

| Bit | Meaning |
|---|---|
| 0-1 (`meta % 4`) | facing: 0 north, 1 east, 2 south, 3 west (the way the placer looked) |
| 4 | open |
| 8 | upper half |
| 16 | hinge on the right |

The mod sets these with `engine.set_block_meta`, so any mod can make door-like blocks such as trapdoors, gates or shutters the same way.

### Signs and block text

<a id="fn-signs-register"></a>The base mod's **`signs`** library gives any game signs: placed on the top of a block they stand on a post, turned toward the player in 16 steps; placed on a side they hang on the wall. Each has text on its **front and back**, written in a small screen that opens when it's placed, or when a sign is right-clicked (the side you're looking at). Sneak to place a block against a sign instead.

```lua
signs.register("mymod:oak_sign", {
    texture = "oak_planks.png",           -- the board and post
    inventory_image = "oak_sign.png",     -- the item (default: the texture)
    description = "Oak Sign",
    -- optional: lines = 4, max_chars = 20, edit_on_place = true, hardness, tool
})

-- Items that style a sign when used on it (one is used up outside creative)
signs.register_style_item("mymod:blue_dye", { color = "#1d4fb8" })
signs.register_style_item("mymod:glow_ink", { glowing = true })   -- full brightness, with an outline
signs.register_style_item("mymod:wax", { waxed = true })          -- nobody can edit it any more
```

<a id="clickable-signs"></a>**Clickable signs** (servers: rules, teleports, warps, a shop's "buy" sign). An operator types a `/sign` command, then right-clicks a sign to give it that action; anyone who right-clicks it afterwards runs it. The sign keeps whatever is written on it, so write what it does ("Spawn", "Rules"). Clicks are checked where the world runs (near the sign, really a sign, not too fast), and the action runs there, never in a player's game.

| command | the sign then |
|---|---|
| `/sign message <text>` | tells them the text in chat (`|` starts a new line) |
| `/sign show <title> \| <line> \| <line>...` | opens a window with the text: rules, help, a map key |
| `/sign teleport <x> <y> <z> [dimension]` | teleports them (to another dimension too) |
| `/sign warp <name>` | sends them to a warp made with `/sign setwarp <name>` (where you stand); `/sign delwarp <name>`, `/sign warps` |
| `/sign <action> <args>` | any action a mod registered |
| `/sign clear`, `/sign info`, `/sign edit`, `/sign cancel` | then click a sign: remove its action, say what it is, write on it (an action sign doesn't open the editor otherwise) |

<a id="fn-signs-register_action"></a>Mods add actions, where the world runs. `run` gets the player's name, the text after the action's name, and where the sign is; a string it returns is told to the player:

```lua
signs.register_action("heal", { description = "Heal fully", usage = "",
    run = function(player, args, pos)
        survival.set_health(player, 20)        -- (your game's own function)
        return "You feel better"
    end })
-- set or read a sign's action from code (a structure with ready-made signs)
signs.set_action(x, y, z, "warp", "market")    -- (nil removes it); signs.get_action(x, y, z) -> action, args
```

Actions are kept with the world and removed when the sign is broken. Only operators can give signs actions (in singleplayer, you are one).

`signs.register` makes two blocks: `mymod:oak_sign` (standing, the item) and `mymod:oak_sign_wall` (on a wall; it drops the item). A sign whose block underneath, or wall behind, is broken drops as its item. Other functions: `signs.open_editor(x, y, z [, side])` (opens the screen for this game's player), `signs.is_sign(block)`, `signs.get_text` / `signs.set_text`.

**Sign properties.** A game decides how its signs behave. Give any of these to `signs.register`, set `signs.defaults.<name>` for every sign registered afterwards, or change a sign that already exists with `signs.set(name, { ... })`.

| property | default | |
|---|---|---|
| `max_chars`, `lines` | 20, 4 | size of the text |
| `floor`, `wall` | true | where it may be put |
| `rotations` | 16 | ways a standing sign can turn: 4, 8 or 16 |
| `replaces` | false | true: put on grass or snow, it takes its place |
| `needs_support` | true | drops when the block under or behind it is broken |
| `editable`, `edit_on_place` | true | whether players write on it, and the editor opening as it is placed |
| `back` | true | the back can be written on too |
| `owner_only` | false | only whoever placed it (or an operator) may write on it |
| `operators_only` | false | only operators may write on it |
| `styles` | true | dyes and the like: true, false, or a list of item names |
| `actions` | true | operators can give it a `/sign` action |
| `text_color`, `glowing` | | how its text starts out |
| `light`, `hardness`, `tool`, `drops` | | the block's own |
| `can_place(pos, floor)` | | return false to refuse the place |
| `on_place(player, pos)` | | called where the world runs |
| `on_edit(player, pos, side, lines)` | | return false to refuse, or new lines |
| `on_click(player, pos, side)` | | return true: you handled the click |

<a id="fn-engine-get_block_text"></a>**Block text in the engine.** Any block can hold text; signs are one use (labels, gravestones, a lectern's page). It's saved with the chunk, sent to players with it, and removed when the block there changes. A block that players may write on is registered with `text = true` (sign patterns have it).

| function / hook | |
|---|---|
| `engine.get_block_text(x, y, z)` | `{ front = { lines = {...}, color = "#rrggbb", glowing = bool }, back = {...}, waxed = bool }`, or nil |
| <a id="fn-engine-set_block_text"></a>`engine.set_block_text(x, y, z, text)` | where the world runs: sets it (any block, any text: a mod's own labels); `nil` removes it. Fields left out keep what's there. |
| <a id="fn-engine-edit_block_text"></a>`engine.edit_block_text(x, y, z, side, lines)` | this game's player writes `lines` on `"front"` or `"back"`. On a server it's sent there and checked: within reach, a block with `text = true`, not waxed, then `can_edit_text`. |
| <a id="fn-hooks-can_edit_text"></a>`can_edit_text(name, x, y, z, side, lines)` | where the world runs, before a player's text is written: `false[, reason]` refuses (the reason is shown to them), a table of lines writes those instead (a word filter), nothing allows it |

Up to 8 lines a side, 96 bytes a line. Text is drawn by the engine on blocks with `pattern = "sign"` (standing; metadata 0..15 = its turn in steps of 22.5°, 0 facing south) or `"wall_sign"` (metadata 0..3 = the way the front faces: north, east, south, west), centred and squeezed to fit, lit like the block (glowing text at full brightness).

<a id="mirrors"></a><a id="fn-mirrors-register"></a>### Mirrors

Any game can have mirrors that show the room reflected, the player included. The quickest way is the base mod's **`mirrors`** library: one call makes the item, its frame, and placing.

```lua
mirrors.register("mymod:mirror", { frame = "wood", description = "Mirror" })
```

| option | default | meaning |
|---|---|---|
| `frame` | `"thin"` | a ready-made frame: `"thin"` (silver), `"wood"`, `"gold"`, `"none"` (frameless); a frame your mod added with `mirrors.register_frame`; or a picture of your own, `"myframe.png"` (below) |
| `description` | `"Mirror"` | the name players see |
| `inventory_image` | the frame's | its picture in the hotbar and inventory |
| `tint` | none | colours the reflection: `"#f2cf98"` a warm bronze mirror, `"#8a9098"` smoked glass |
| `clarity` | 1 | how clearly it reflects: 1 clear, 0.5 misted, 0 fogged over completely (shows only the glass colour) |
| `glass` | `"#9eabb8"` | the glass's own colour: what shows where nothing is reflected, and what a misted mirror fades to |
| `stand` | true | `false`: only on walls (not on floors and ceilings) |
| `hardness`, `tool`, `sounds`, `light`, `walkable`, `in_creative` | | as for any block |

**Placing.** On the side of a block, a mirror hangs on that wall, facing out. On a floor or ceiling, it stands facing the player (unless `stand = false`).

<a id="fn-mirrors-place"></a><a id="fn-mirrors-get_facing"></a><a id="fn-mirrors-is_mirror"></a><a id="fn-mirrors-register_frame"></a><a id="fn-mirrors-get"></a>
| function | |
|---|---|
| `mirrors.register(name, def)` | a mirror item and block (above); returns `def` |
| `mirrors.register_frame(id, { picture = "...png", item = "...png" })` | a frame other mods can use by name: `frame = id`. `item` is the hotbar picture for mirrors with it. |
| `mirrors.place(x, y, z, name [, facing])` | puts one in the world, the glass looking `"north"`, `"east"`, `"south"` (default) or `"west"`. Where the world runs: world generation, structures, commands. |
| `mirrors.get_facing(x, y, z)` | the way the mirror there looks, or nil if there's none |
| `mirrors.is_mirror(x, y, z)` | true if there's a mirror there (any kind, also ones made with `register_block`) |
| `mirrors.get(name)` | the definition given to `mirrors.register`, or nil |
| `mirrors.registered`, `mirrors.frames` | every mirror registered (name -> definition), every frame (id -> `{ picture, item }`) |

Mirrors also work with the [block state functions](#slabs-and-stairs): `engine.get_block_state` gives `facing` and `mirror = true`; `engine.set_block_state(x, y, z, { facing = "east" })`, `engine.place_block(x, y, z, name, { facing = "west" })` and `engine.rotate_block` (a quarter turn clockwise seen from above) turn one.

**How a mirror looks:**
- **Shape.** A thin panel (1/16 of a block) against the back of its cell, like a picture on a wall. You can walk up to it; `walkable = true` makes the cell solid instead.
- **The picture is the frame.** Where the picture is see-through (alpha under half), there's glass; where it's drawn, there's frame. A 16×16 picture with a 2-pixel border and an empty middle gives a framed mirror; an empty picture, a frameless one. Anything drawn in the middle (a crack, a sticker) sits on the glass.
- **Mirrors side by side are one mirror.** Mirrors next to each other on the same wall, facing the same way, make one big mirror, and their frames join up: on a side where another mirror carries on, the middle of the picture is stretched to the edge, so the frame goes round the whole group instead of around every block.
- **What it reflects.** The world (blocks, water and glass), the sky, the player looking into it (in first person too: it's their reflection), other players, mobs and models. Not reflected: particles, clouds, and the hand and held item of first person.
- **Which mirror is live.** The mirror you're looking at reflects: the one in the middle of the screen, otherwise the one covering most of it, within 40 blocks. Other mirrors in view at the same time (on another wall) show plain glass in their `glass` colour, as does the live one's reflection of them. Mirrors out of view or further away cost nothing.
- **Cost.** While a live mirror is in view, the scene is drawn a second time, but only the part of the screen the mirror covers. It works on any graphics card and with every Lighting setting.
- **The player's choice.** Settings > Video > **Mirror Reflections** (On by default; listed with **Advanced** on) turns reflections off on slow computers: mirrors then show plain glass. Like Lighting and Bloom, only the player can change it (`engine.set_video_setting("mirrors", ...)` is refused for mods).

**Without the library.** The engine's part is the block option `mirror`: `engine.register_block(name, 1, 1, 1, "frame.png", nil, { mirror = true })`, or `mirror = { tint = "#f2cf98", clarity = 0.8, glass = "#9eabb8" }`. A block like that is placed by hand the same way (on a wall facing out, on a floor facing the player), as long as it has no `inventory_image` (which makes a block an item that's never placed: the library gives its mirrors a picture and places them itself). Its metadata 0..3 is the way the front faces: 0 north (-Z), 1 east (+X), 2 south (+Z), 3 west (-X), the same as wall signs.

## 4. Changing the world

| function | |
|---|---|
| <a id="fn-engine-get_block_id"></a>`engine.get_block_id(name)` | block id, or 0 if there's no such block |
| <a id="fn-engine-get_block_name"></a>`engine.get_block_name(x, y, z)` | `"stone"`, `"air"`... |
| <a id="fn-engine-set_block"></a>`engine.set_block(x, y, z, name)` | changes a block (it is saved, sent to other players, and fluids react) |
| <a id="fn-engine-get_metadata"></a>`engine.get_metadata(x, y, z)` | 0–255 |
| <a id="fn-engine-set_block_meta"></a>`engine.set_block_meta(x, y, z, name, meta)` | block and metadata in one change |
| <a id="fn-engine-is_replaceable"></a>`engine.is_replaceable(x, y, z)` | air, a fluid or a plant: there's room to put something |
| <a id="fn-engine-is_opaque"></a>`engine.is_opaque(x, y, z)` | a solid block light can't get through (stone, dirt, planks); false for air, water, plants, leaves and glass |
| <a id="fn-world-get_render_distance"></a><a id="fn-world-set_render_distance"></a>`world.set_render_distance(chunks)` / `get_render_distance()` | |
| <a id="fn-world-get_falling_blocks"></a>`world.get_falling_blocks()` | the blocks falling right now (sand, gravel...): `{ { name, x, y, z }, ... }`. `x, y, z` is the block's bottom corner; `y` has a fraction while it falls. A falling block isn't in the world (`engine.get_block_name` says air) until it lands. |
| <a id="fn-world-get_caves_enabled"></a><a id="fn-world-set_caves_enabled"></a>`world.set_caves_enabled(bool)` / `get_caves_enabled()` | built-in caves (turn them off if your mapgen makes its own) |
| <a id="fn-world-get_loaded_chunks"></a><a id="fn-world-get_pending_chunks"></a>`world.get_loaded_chunks()` / `get_pending_chunks()` | |
| <a id="fn-world-set_load_budget"></a><a id="fn-world-set_mesh_budget"></a>`world.set_load_budget(ms)` / `set_mesh_budget(ms)` | how much time per frame goes to loading and meshing |

<a id="abm"></a>### Blocks that change by themselves: random ticks, ABMs and LBMs

There are three ways, and all of them run only where the world is decided: singleplayer, the game when hosting, and the dedicated server. Everyone else just sees the blocks change.

<a id="fn-engine-register_random_tick"></a>**Random ticks: the smoothest.** Every game tick (20 a second), the engine picks 3 random blocks in every 16×16×16 section of the chunks near players. If a picked block is a kind with a random tick, its action runs. On average each block is picked about every 68 seconds. Because the work is spread evenly over every tick, grass creeps outwards a block at a time and crops grow steadily, rather than everything changing at once every few seconds. This is how grass, crops, saplings, leaves and ice are best done. The `randomTickSpeed` game rule (3 by default, 0 = off) sets how many blocks are picked: `/gamerule randomTickSpeed 10` makes everything grow about three times faster.

```lua
engine.register_random_tick({
    label = "grass spreads and dies",
    nodenames = { "grass" },
    action = function(x, y, z, name, meta)
        if engine.is_opaque(x, y + 1, z) then engine.set_block(x, y, z, "dirt") return end   -- covered
        if engine.get_light_level(x, y + 1, z) < 9 then return end
        for _ = 1, 4 do                                       -- 4 tries nearby
            local tx, ty, tz = x + math.random(-1, 1), y + math.random(-3, 1), z + math.random(-1, 1)
            if engine.get_block_name(tx, ty, tz) == "dirt" and not engine.is_opaque(tx, ty + 1, tz) then
                engine.set_block(tx, ty, tz, "grass")
            end
        end
    end,
})
```
Use random ticks for slow, natural change. Use an ABM (below) when a block should check its surroundings every few seconds, or when porting a Luanti mod.

<a id="fn-engine-register_abm"></a>**ABM (Active Block Modifier):** every `interval` seconds, each block of the given kinds near a player (within 3 chunks) has a 1-in-`chance` chance of running your action. Grass spreading, crops growing, fire, lava cooling and moss creeping are typical jobs.

```lua
engine.register_abm({
    label = "grass spreads onto dirt",       -- shown if the action has an error
    nodenames = { "dirt" },                  -- the blocks it acts on
    neighbors = { "grass" },                 -- only if one of these is among the 26 around it (optional)
    without_neighbors = { "lava" },          -- ...and none of these (optional)
    interval = 6,                            -- seconds between rounds
    chance = 15,                             -- 1 in 15 matching blocks each round
    min_y = 0, max_y = 255,                  -- (optional)
    action = function(x, y, z, name, meta)
        if not engine.is_opaque(x, y + 1, z) and engine.get_light_level(x, y + 1, z) >= 9 then
            engine.set_block(x, y, z, "grass")
        end
    end,
})
```
The engine looks through the area around players a few chunks per tick, so lots of blocks and lots of ABMs don't cause a lag spike. A block changed by one action is checked again before the next runs on it.

<a id="fn-engine-register_lbm"></a>**LBM (Loading Block Modifier):** runs on blocks of the given kinds when their chunk is **loaded from its save file**.
- With `run_at_every_load = false` (the default) it runs **once per chunk, ever**: for upgrading old worlds, such as replacing a block your mod renamed. Chunks generated after the LBM existed never need it, so they're only noted. Which chunks it has done is kept with the world (`lbm_done.txt`), so give each LBM a lasting, unique `name`.
- With `run_at_every_load = true` it runs every time such a chunk is loaded from disk: to catch up on things like timers.

```lua
engine.register_lbm({
    name = "mymod:old_lamps",                -- unique, and never change it
    nodenames = { "mymod:lamp_old" },
    run_at_every_load = false,
    action = function(x, y, z, name, meta)
        engine.set_block(x, y, z, "mymod:lamp")
    end,
})
```

Craft & Ruin's `grass` mod (`games/craft_and_ruin/mods/grass`) spreads grass on a random tick:
- a grass block with something solid (or water, or lava) on top turns back to dirt;
- with light 9 or more above it, it tries 4 random spots nearby (one block each way, from 3 below to 1 above), and dirt there with an open top and light 4 or more becomes grass.

On a dedicated server, which keeps no light, `engine.get_light_level` is open sky (sunlight for the time of day) or dark under cover.

<a id="regions"></a>### Editing in boxes: regions, filling, moving builds

<a id="fn-world-read_region"></a><a id="fn-world-write_region"></a><a id="fn-world-fill"></a><a id="fn-world-replace"></a><a id="fn-world-count"></a><a id="fn-world-move_region"></a><a id="fn-world-is_moving"></a><a id="fn-world-new_region"></a><a id="fn-world-region_from_text"></a>
Whole boxes of blocks at once: copy a build, write it somewhere else, fill, replace, and **move a build while everyone watches it glide there**. Positions are tables, `{ x = 1, y = 2, z = 3 }` or `{ 1, 2, 3 }`. A box's two corners are included and can be in any order, and every chunk in it must be loaded. These run where the world runs (singleplayer, the host, the server); a joined player's game asks its server through a mod, as the [WorldEdit mod](#worldedit) does.

| function | |
|---|---|
| `world.read_region(p1, p2)` | a **region**: the blocks, their states and sign text. `nil, why` if part isn't loaded or it's too big (4,096,000 blocks at most) |
| `world.write_region(region, pos [, { air = true }])` | writes it with its lowest corner at `pos`; returns how many blocks changed. `air = false` leaves what's there where the region has air |
| `world.fill(p1, p2, block [, meta])` | fills the box; `"air"` clears it. Returns how many changed |
| `world.replace(p1, p2, from, to [, meta])` | one block for another in the box |
| `world.count(p1, p2 [, block])` | every block but air, or just that one |
| `world.move_region(p1, p2, offset [, { seconds = 1.5, on_done = function(id) end }])` | moves the box by `offset` (whole blocks). Returns an id, or `nil, why` |
| `world.is_moving([id])` | any move (or that one) still under way |
| `world.new_region(sx, sy, sz)` | an empty region (air) to fill with `region:set` |
| `world.region_from_text(text)` | a region from `region:to_text()`: `region`, or `nil, why`; third, a list of blocks this game doesn't have (they become air) |

**Moving a build, seen moving.** `world.move_region` lifts the blocks out and glides them as one piece, drawn exactly as they look in the world (doors, slabs, plants, glass and all), easing in and out. Then it sets them down at the new place, replacing what was there. Every player in that world sees the same thing. On a server the movement is sent once, and each player's game draws it. The blocks leaving and arriving are ordinary block changes, so nothing is lost if a player joins halfway. Up to 262,144 blocks (64 × 64 × 64) per move and 16 moves at once; moves can't overlap. `seconds = 0` moves it at once. When it's placed, its `on_done(id)` runs, and so does the hook `on_region_moved(id)`. A world that's closed or saved mid-move places it first. Players and mobs standing on a moving build aren't carried along.

<a id="fn-region"></a>**Regions** (what `read_region` gives):

| method | |
|---|---|
| `region:size()` | `sx, sy, sz` |
| `region:get(x, y, z)` | `block, meta` (0-based, inside the region) |
| `region:set(x, y, z, block [, meta])` | |
| `region:count([block])` | |
| `region:rotate(degrees)` | a new region, turned clockwise seen from above (90, 180, 270, -90...). Stairs, doors, signs, mirrors and logs turn with it |
| `region:flip("x" \| "y" \| "z")` | a new region, mirrored. Stair corners and door hinges swap sides; `"y"` turns slabs and stairs over |
| `region:copy()` | |
| `region:to_text()` | JSON you can save (the schematic format below). **Data only**: loading it never runs anything |

<a id="fn-world-save_schematic"></a><a id="fn-world-load_schematic"></a><a id="fn-world-list_schematics"></a><a id="fn-world-delete_schematic"></a>**Schematics: builds shared between worlds.** A region saved as a schematic is a file every world of the same game can load: a **JSON file**, `schematics/<game>/<name>.json`, next to the mods folder (on a dedicated server, next to where it runs). Copy a file to another player's same folder to give them the build; other tools can read and write it too:

```json
{
  "format": "blocksmith-region", "version": 1,
  "size": [5, 5, 5],
  "palette": ["air", "terracotta_red", "planks_birch"],
  "cells": [[1, 0, 5], [0, 0, 3], ...],
  "texts": [{ "cell": 12, "waxed": false, "front": { "color": "#000000", "glowing": false, "lines": ["Hello"] }, "back": { ... } }]
}
```

`palette` names the blocks (so ids never matter: a block another game calls the same loads the same). `cells` are runs of `[palette index, metadata, how many]` through the box in x, then y, then z order: cell (x, y, z) is number `(x * sy + y) * sz + z`. `region:to_text()` gives the same JSON, and `world.region_from_text` reads it. Names are letters, numbers, `_` and `-` (up to 40).

| function | |
|---|---|
| `world.save_schematic(name, region)` | `true`, or `nil, why` (replaces one with that name) |
| `world.load_schematic(name)` | `region`, or `nil, why`; third, the blocks this game lacks |
| `world.list_schematics()` | `{ name, ... }`, sorted |
| `world.delete_schematic(name)` | `true` if there was one |

<a id="fn-engine-set_outline"></a><a id="fn-engine-clear_outline"></a><a id="fn-engine-clear_outlines"></a>**Outline boxes.** `engine.set_outline(key, p1, p2 [, color])` draws an outline round the blocks from `p1` to `p2` in this game, faintly visible through walls: a selection, a plot, a build site. `color` is `"#rrggbb"` or `{ r, g, b [, a] }` (0..1), default white. Setting a key again moves it; up to 64 at once. `engine.clear_outline(key)`, `engine.clear_outlines()`. They're only drawn in the game that sets them: a server mod sends its players what to draw ([mod messages](#fn-engine-send_to_player)).

<a id="worldedit"></a>**The WorldEdit mod** (`mods/worldedit`, switch it on for your game) is all of this for players, in the style of Luanti's WorldEdit. **Creative mode only**, and on a server operators only. Select a box with the **WorldEdit Wand** (in the creative inventory: right-click a block for corner 1, sneak + right-click for corner 2), or `//pos1` and `//pos2` where you stand; the selection shows as a yellow outline.

| command | |
|---|---|
| `//pos1`, `//pos2`, `//sel`, `//desel` | corners, what's selected, clear it |
| `//set <block>`, `//replace <from> <to>`, `//count [block]` | |
| `//copy`, `//cut`, `//paste` | paste goes where you stand, as it was to you when you copied |
| `//move <n> <up\|down\|north\|south\|east\|west>` or `//move <dx> <dy> <dz>` | moves it, seen moving; the selection follows |
| `//stack <times> <direction>` | copies in a row |
| `//rotate <90\|180\|270>`, `//flip <x\|y\|z>` | turns or mirrors it where it stands |
| `//undo`, `//redo` | 10 steps each, per player |
| `//save <name>`, `//load <name>`, `//schematics`, `//delschem <name>` | schematics every world of this game shares |

<a id="fn-worldedit-register_command"></a><a id="fn-worldedit-get_selection"></a><a id="fn-worldedit-set_selection"></a>Other mods: `worldedit.get_selection(name)` → `p1, p2`, `worldedit.set_selection(name, p1, p2)`, and `worldedit.register_command(name, { params, description, func = function(player, args, reply) end })` adds a `//name` command (run where the world runs, with the same checks).

## 5. World generation

Define these globals. The engine calls them.

<a id="fn-hooks-generate_chunk"></a><a id="fn-hooks-set_world_seed"></a>
```lua
function set_world_seed(seed)          -- once per world, before any chunk
    my_noise_seed = seed
end

function generate_chunk(chunk, cx, cz) -- every new chunk (16 x 256 x 16)
    local stone = engine.get_block_id("stone")
    for x = 0, 15 do
        for z = 0, 15 do
            local wx, wz = cx * 16 + x, cz * 16 + z
            local height = 60 + math.floor(math.sin(wx * 0.05) * 4)
            for y = 0, height do chunk:set_block(x, y, z, stone) end
        end
    end
end
```

<a id="fn-engine-register_biome"></a>

### Simple Luanti-inspired mapgen

Games can keep their custom `generate_chunk` for complete control, or explicitly select the
simple biome mapgen for an easier, declarative setup. The simple layer offers `v6`- and
`v7`-inspired terrain styles; these are BlockSmith implementations, not binary-compatible
reproductions of Luanti's generators. Both use the registered biomes' heat and humidity points
and lay down top, filler, stone and water blocks. The `v6` style makes gentler rolling terrain;
`v7` adds broader height variation and ridges.

<a id="fn-engine-set_mapgen_style"></a>**Selecting a style:** `engine.set_mapgen_style("v6")` or
`engine.set_mapgen_style("v7")` opts into that simple generator. It returns `true`, or
`false, error` for an unsupported style. Call it before generation begins.

Select the simple style and register the biomes in a game mod:

```lua
local ok, err = engine.set_mapgen_style("v7") -- or "v6"
if not ok then error(err) end

local ok, err = engine.register_biome{
    name = "example:temperate",
    node_top = "grass",
    node_filler = "dirt",
    node_stone = "stone",
    depth_filler = 3,
    heat_point = 55,
    humidity_point = 60,
}
if not ok then error(err) end

engine.register_biome{
    name = "example:dry",
    node_top = "sand",
    node_filler = "sand",
    heat_point = 85,
    humidity_point = 20,
}
```

`name` and `node_top` are required. `node_filler` and `node_stone` default to `dirt` and
`stone`; `depth_top` and `depth_filler` default to 1 and 3. `node_water` defaults to `water`
and is placed when that block exists.
`heat_point` and `humidity_point` are numbers from 0 to 100 (default 50); `y_min` and `y_max`
limit where a biome can appear (default 0 to 255). The top, filler and stone block names must
exist when the world is generated. `engine.register_biome` returns `true`, or `false, error`
for an invalid definition.
Keep the style selection and registrations in game mods loaded by both the game and server. If
the engine cannot resolve a required block, it reports the problem and does not silently replace
the selected mapgen.

The simple mapgen does not add trees, ores or custom structures. Add a `generate_chunk` for those,
or for complete control over terrain; see the example above and [chunk functions](#fn-chunk-get_block).
A custom `generate_chunk` always takes precedence over the simple style. If neither a custom
generator nor a simple style is configured, new overworld chunks remain empty; the engine does not
silently create generic terrain. The simple mapgen uses `terrain_version = 1` unless your game
sets a version itself.

<a id="terrain-version"></a>**When you change the terrain: `terrain_version`.** Set a global number in your world generator, and raise it whenever the terrain it makes changes (heights, biomes, rivers...):

```lua
terrain_version = 2   -- 1: first version; 2: smoother hills
```

Saved chunks remember which version made them, and whether anything but nature changed them since. A player digging or building, a bucket, a mod placing a structure: all of those count as building in it. Flowing fluids, falling blocks, ABMs, LBMs and random ticks (grass spreading, leaves decaying, crops growing) don't. When a world opens, a saved chunk **nobody built in** that an **older version** made is generated again, so old terrain doesn't stand next to new as steps and pits. A chunk anyone built in is always kept exactly as it was. Chunks saved before the engine recorded this (BlockSmith 0.1-alpha) are kept too. Without `terrain_version`, nothing is ever regenerated.

**Opening another world in the same session.** `set_world_seed` is called again with the new
seed. The background threads start from fresh copies of your mods for it, but the main thread's
copy (it makes the chunks around the spawn and answers `get_grass_color`, `get_biome` and so
on) carries on. So if you keep anything worked out from the seed (a cache of where structures
or volcanoes are, a noise table), clear it in `set_world_seed`, or the new world's chunks won't
match each other.

**If `set_world_seed` raises an error.** New terrain is never generated without a seed: those
chunks wait. The world generator runs on background threads, each with its own copy of your
mods. When the hook fails on one, that copy is thrown away and rebuilt from scratch, exactly as
it was before the first attempt. A retry never sees tables your failed call half-filled. The
game tries again after 0.5 s, then 1, 2, 4 and 8 s. Saved chunks keep loading from disk
meanwhile. After 6 failed attempts it gives up. The game closes the world and shows your error
on the world list, and a dedicated server stops with the error in its console. So:

- keep `set_world_seed` quick and only derive state from `seed`: it can run several times
  (once per thread, and again after a failure);
- don't count on globals it set in an earlier, failed call: a retry starts from your mod's
  freshly loaded files;
- an error that persists (a typo, a missing dependency) closes the world with that message:
  fix it and open the world again.

<a id="fn-chunk-get_block"></a><a id="fn-chunk-get_metadata"></a><a id="fn-chunk-set_block"></a><a id="fn-chunk-set_block_with_meta"></a><a id="fn-chunk-set_metadata"></a>`chunk` provides `set_block(x, y, z, id)`, `get_block(x, y, z)`,
`set_block_with_meta(x, y, z, id, meta)`, `set_metadata(x, y, z, meta)` and
`get_metadata(x, y, z)`. Coordinates are 0–15 across and 0–255 up.

**Important:**
- `generate_chunk` runs on **background threads**, each with its own copy of your mod files.
- <a id="fn-engine-is_world_generator"></a>On those threads only world-generation functions work. `engine.get_block_id` and math work. Drawing, chat, `engine.set_block` and the hotbar do nothing. `engine.is_world_generator()` returns true there, if a mod needs to know.
- Don't rely on global variables changed elsewhere at runtime. Compute everything from the seed and the coordinates.
- Use a custom `generate_chunk`, or explicitly select `engine.set_mapgen_style("v6")` / `"v7"` and register biomes. If neither is configured, new overworld chunks remain empty.
- After your terrain, the engine carves caves unless you turn them off (see [Caves](#caves) below).

### Caves

After `generate_chunk`, the engine carves caves into stone, dirt and other solid ground:

- **Tunnels:** classic winding caves. They wander, change width, split into branches and open into round rooms. Some climb to the surface as cave entrances, and the dirt at the mouth turns to grass.
- **Ravines:** rare, deep, narrow canyons with jagged walls.
- **Caverns:** big open caves deep down, with stone pillars.
- **Noodles:** thin twisty tunnels in some regions.
- **Lava:** open cave space at y 10 and below fills with lava, if the game has a `lava` block.

Caves never cut through water (so no holes in the sea floor), logs, leaves, planks, glass or bedrock (y 0–4). Plants and other non-solid blocks (`walkable = false`) left standing over a hole are removed, so no grass or flowers float above cave entrances. Where a cave passes under a tree, the ground under its trunk is left in place (a pillar down to the cave floor), so trees never hang in the air. Blocks named *log*, *leaves*, *trunk* or *cactus* count as trees. They come from the world seed, so a seed always gives the same caves. The game and the dedicated server make exactly the same ones.

<a id="fn-world-get_cave_settings"></a><a id="fn-world-set_cave_settings"></a>Change them from your mod while it loads (only the keys you give change):

```lua
world.set_cave_settings({
    tunnels = true,  tunnel_frequency = 1,  tunnel_width = 1,   -- 2 = twice as many / wide
    ravines = true,  ravine_frequency = 1,
    caverns = true,  cavern_size = 1,
    noodles = true,
    lava_level = 10,  -- -1 = no lava
    max_y = 200,      -- nothing carved above this height
})
local s = world.get_cave_settings()   -- the current settings, plus `enabled`
world.set_caves_enabled(false)        -- no built-in caves at all (your mapgen makes its own)
```

Put these in a mod that both the game and the server load (any game mod is), so both make the same caves. Chunks already saved keep the caves they had.

### Biome colours (grass and leaves)

Grass and leaves can change colour from place to place. Define these in your mapgen; they return `r, g, b` (0–255):

<a id="fn-hooks-get_foliage_color"></a><a id="fn-hooks-get_grass_color"></a>
```lua
function get_grass_color(x, z)   -- e.g. from your biome temperature and humidity
    local _, temp, hum = get_biome_parameters(x, z)
    return 80 + 110 * temp * (1 - hum), 190 + 25 * hum, 120 - 60 * temp
end
function get_foliage_color(x, z) ... end   -- optional, for leaves
```

- **When it's asked:** the engine asks every 4 blocks of each new chunk, on the generator threads, and blends smoothly in between and from block to block.
- **Where colours are kept:** with the chunk, so they're saved and sent to players.
- <a id="fn-chunk-set_tint"></a>**Setting colours directly:** a mapgen can instead call `chunk:set_tint(x, z, r, g, b [, "foliage"])` inside `generate_chunk`.
- **Which blocks use them:** blocks with `biome_tint = "grass"`, `"foliage"` or `"none"`. Tinted blocks named *grass* use grass colours and tinted *leaves* use foliage colours automatically. The colour replaces the block's tint colour only where the block is tinted (for grass: the top and the side overlay).

## 6. Items that do things

<a id="fn-engine-register_item_use"></a>
```lua
engine.register_block("magic_wand", 1, 1, 1, "wand.png", nil, { inventory_image = "wand.png" })

engine.register_item_use("magic_wand", function(pointed)
    -- pointed.item, pointed.slot, pointed.count, pointed.player = {x,y,z}
    -- pointed.under = {x,y,z,name}: the block looked at (nil if none)
    -- pointed.above = {x,y,z}: the space in front of that face
    -- pointed.fluid = {x,y,z,name,block,source,falling,level}: fluid looked at first (or nil)
    if pointed.under then
        engine.set_block(pointed.under.x, pointed.under.y, pointed.under.z, "gold_block")
    end
    return true        -- the click was used
end)
```

<a id="fn-engine-give_item"></a>`engine.give_item(name [, count])` adds items to the hotbar and returns false if they didn't fit. Craft & Ruin's [buckets mod](../games/craft_and_ruin/mods/buckets/init.lua) is a working example.

Older hooks still work:
- <a id="fn-hooks-on_right_click_block"></a>`on_right_click_block(x, y, z, block, held_item, sneaking, repeat)`: return true to stop placing. `sneaking` is true while the player holds Sneak; a block you can use, such as a door, should then let the held block be placed against it. `repeat` is true when the call comes from holding the button rather than a new click (see below).
- <a id="fn-engine-set_place_repeat"></a>**Holding right-click** keeps placing blocks and using items, every 0.2 s. `engine.set_place_repeat(seconds)` changes the interval (0 = one per click). Item uses get `pointed.repeat_click` and `pointed.sneaking` too (`repeat` is a Lua keyword, so `pointed.repeat` can't be written; `pointed["repeat"]` is the same value). While sneaking, players don't walk off edges, so they can stand at the edge of a block and keep building out from it.
- <a id="fn-hooks-on_block_broken"></a>`on_block_broken(x, y, z, block, meta, player)`: a player broke a block, in creative or survival. It runs after the block is gone; `meta` is what its metadata was (on a server: 0). `player` is who did it. The doors mod uses it to remove the other half.
- <a id="fn-hooks-on_block_placed"></a>`on_block_placed(x, y, z, block, player)`: a player placed a block. To stop players changing blocks somewhere, use [`can_edit_block`](#fn-hooks-can_edit_block).

Both run where the world is decided too: in singleplayer, for every player's edits when you host a LAN game, and on the dedicated server. A mod that changes the world from them, like leaf decay, should check `engine.is_authority()` so it only acts once.

<a id="fn-leafdecay-on_decay"></a>**Leaf decay** (the `leafdecay` mod): when a tree is cut down, its leaves fade away over the next few seconds. A leaf stays while a log is within 6 steps of it through other leaves, and leaves a player placed never decay. You can change `leafdecay.settings.distance` and `leafdecay.settings.delay`, or which blocks count with `leafdecay.is_leaves` and `leafdecay.is_log`. `leafdecay.on_decay(function(x, y, z, leaves) end)` runs when a leaf goes.

Leaves break instantly by hand. Broken or decaying leaves can drop a sapling (5%), 1–2 sticks (2%), and from oak leaves an apple (0.5%), but only items the game has. The leaves themselves drop only with shears (a tool with `tool_type = "shears"`). Change the drops with `leafdecay.register_drops("leaves_oak", { { item = "sapling_oak", chance = 0.05 }, { item = "stick", chance = 0.02, min = 1, max = 2 } })`. Decaying leaves give their drops to the player if they're within 32 blocks.

<a id="farming"></a>### Farming: hoes, crops and the scythe

Two hooks drive the tools. A hoe or scythe is any item whose `tool_type` is `"hoe"` or `"scythe"`, or whose name contains the word:
- <a id="fn-hooks-on_use_hoe"></a>`on_use_hoe(x, y, z, block)`: right-click with a hoe. Return true if it did something (tilled the ground); otherwise the right-click carries on as usual, so doors still open with a hoe in hand.
- <a id="fn-hooks-on_use_scythe"></a>`on_use_scythe(x, y, z, block)`: left-click with a scythe. Return true if it reaped something. Otherwise the scythe digs the block like any tool.

On a server, a player's game must not hand out a harvest itself: dropping the items and asking for the block change separately would give the items even when the change is refused, for example on a protected field. So when joined, call <a id="fn-engine-request_harvest"></a>`engine.request_harvest(item, x, y, z)`. It sends only the item name and the block position, as data. The server's copy of your mod then gets <a id="fn-hooks-on_player_harvest"></a>`on_player_harvest(name, item, x, y, z)`. The server has already checked that the block is loaded, within the player's reach, and that requests come no faster than 10 a second. It works out what happens from its own world. Use [`engine.player_set_block`](#fn-engine-player_set_block) for each change, and create the reward only when that returns true, so the change and its reward happen together. In singleplayer, or for the host's own player, `engine.request_harvest` returns false and nothing is sent: do the work right there, as before. Craft & Ruin's farming mod does exactly this:

```lua
-- in on_use_scythe
if engine.is_authority() then return reap(x, y, z) > 0 end   -- singleplayer / host: here
engine.request_harvest("scythe", x, y, z)                     -- joined: the server decides
return true

-- on the server
function on_player_harvest(name, item, x, y, z)
    -- for each ripe crop in the 3x3 patch:
    local ok, why = engine.player_set_block(name, cx, y, cz, first_stage)
    if ok then --[[ drop its harvest ]] end
end
```

Craft & Ruin's `farming` mod:
- **Tilling:** a hoe (wooden or stone) right-clicked on grass or dirt with air above makes farmland.
- **Farmland:** it's wet (darker) with water within 4 blocks and dries out without. Bare dry farmland turns back to dirt, and jumping or falling onto farmland tramples it to dirt.
- **Seeds:** they plant only on farmland. You get them by breaking tall grass (1 in 8).
- **Growing:** crops grow on [random ticks](#abm), a stage at a time. They grow faster on wet farmland and in fields, need light 9 or more, and pop off if the farmland under them goes.
- **Harvesting by hand:** breaking a ripe crop gives its harvest (wheat: 1 wheat and 0–3 seeds); an unripe one gives its seed back.
- **The scythe:** left-click a ripe crop and the scythe reaps every ripe crop in the 3×3 patch around it, then replants them. Each one keeps back a seed from its harvest to go back in the ground. On anything else the scythe is an ordinary tool. On a server, the server does the reaping. Spawn protection and `can_edit_block` are checked for each crop, and a crop you may not touch stays ripe and gives nothing. A reap's harvest is dropped as one batch. If the world can't take an item yet (it's at its entity limit), the item waits and is dropped again every second until it arrives. Items that were already dropped are never given twice.
- **Recipes:**
  - wooden and stone hoes have the classic hoe shape;
  - the scythe is 3 stone across the top, with a stick under the right end and one in the middle of the bottom row;
  - bread is 3 wheat in a row (5 food).
- **Creative:** everything is in the "Farming" tab.

<a id="fn-farming-register_crop"></a>Add your own crops with `farming.register_crop`:
```lua
farming.register_crop({
    name = "carrot",
    stages = { "mymod:carrot_1", "mymod:carrot_2", "mymod:carrot_3", "mymod:carrot_ripe" },  -- block names
    textures = { "carrot_1.png", "carrot_2.png", "carrot_3.png", "carrot_4.png" },  -- registers the stages
    seed = "mymod:carrot",                         -- what plants it (an item: give it an inventory_image)
    harvest = { { "mymod:carrot", 2, 4 } },        -- a ripe one: item, fewest, most
    scythe_replants = true,                        -- a scythe reaps and replants it
})
```
The last stage is the ripe one. It grows the same way as wheat. `farming.is_crop(name)` and `farming.is_ripe(name)` tell you about a block.

## 7. Fluids

Any fluid (lava, molten metal, oil) flows like water, with its own spread distance, speed, reactions and bucket:

<a id="fn-engine-register_fluid"></a><a id="fn-engine-register_fluid_reaction"></a>
```lua
engine.register_fluid{ name = "lava", source = "lava", flowing = "flowing_lava",
                       spread = 3, tick = 1.5, infinite = false }
engine.register_fluid_reaction{ fluid = "lava", touching = "water",
                                source_becomes = "obsidian", flowing_becomes = "cobblestone" }
```

<a id="fn-engine-get_fluid"></a><a id="fn-engine-is_fluid_source"></a><a id="fn-engine-list_fluids"></a>`engine.get_fluid(x, y, z)`, `engine.is_fluid_source(x, y, z)` and `engine.list_fluids()` read fluids. The full guide is **`docs/FLUIDS.md`**. Craft & Ruin registers lava in [core_blocks/biome_blocks.lua](../games/craft_and_ruin/mods/core_blocks/biome_blocks.lua); see its [buckets mod](../games/craft_and_ruin/mods/buckets/init.lua) for a complete fluid-item integration.

<a id="tanks"></a>### Tanks and liquid containers

The engine draws blocks with <a id="fn-block-tank"></a>`pattern = "tank"` as a see-through box with liquid inside. The block's metadata says how full it is, from 0 (empty) to 16 (full). The liquid is drawn with the fluid block's own pictures, so a water tank looks like water and a lava tank like lava, and it rises and falls as the metadata changes:

```lua
engine.register_block("mymod:vat_water", 1, 1, 1, "vat.png", nil, {
    pattern = "tank",
    tank = {
        fluid = "water",                  -- the block whose pictures fill it ("" or nothing: empty)
        box = { 0, 0, 0, 16, 16, 16 },    -- the outer box, in pixels (0..16): any size, e.g. a small vat
        inset = 1,                        -- wall thickness in pixels: the liquid sits this far inside
        stream = false,                   -- true: a thin stream falls out of the bottom (a spout pouring)
        floor = 1,                        -- where the liquid starts, in pixels (default: the inset); 13 = a
                                          --   shallow mould near the top, like a casting table
        shell = true,                     -- false: draw only the liquid, no box
        fluid2 = nil,                     -- a second liquid layered on top of `fluid` (see below)
    },
    light = 13, light_color = "#ff9a40",  -- optional: a lava tank glows
})
engine.set_block_meta(x, y, z, "mymod:vat_water", 8)    -- half full
```

The box's picture is cut to size like other non-cube blocks, and see-through pixels show the liquid. Give the block one entry per liquid ("vat_water", "vat_lava"...) and change block and metadata together with `engine.set_block_meta`. On the server, block and metadata are saved and sent like any other block.

<a id="fn-block-tank-layers"></a>**Two liquids in one block (layers):** with `fluid2`, the block shows `fluid` at the bottom and `fluid2` on top of it. The metadata then holds both heights, in 16ths of the block:
- the low 4 bits are where the lower liquid ends (1 to 15);
- the high 4 bits are where the upper liquid ends, minus 1 (0 to 15, meaning 1 to 16).

For example, `engine.set_block_meta(x, y, z, "mymod:layer_gold__iron", 6 + 16 * 15)` puts gold up to 6/16, then iron up to the top. A container taller than one block uses one block per height, so any number of layers can be stacked. Each block shows the one or two that meet inside it.

**Engine API:** `engine.register_block` registers the tank shape, and `engine.set_block_meta(x, y, z, block, level)` sets its fill level from 0 to 16. The engine draws the tank; interactions such as filling, emptying, or pouring must be implemented by a game or mod.

<a id="fn-buckets-register_target"></a>**Buckets on your own blocks:** the buckets mod passes clicks on other mods' blocks to them. `buckets.register_target(function(pointed, bucket_item, fluid) ... end)` is asked first: `fluid` is the bucket's fluid, or nil for an empty bucket, and returning true means you used the click. Helpers:
- <a id="fn-buckets-swap_held"></a>`buckets.swap_held(pointed, new_item)` turns the held bucket into another item, so a full bucket becomes `buckets.EMPTY` and the other way round;
- `buckets.fluid_of(bucket_item)` and `buckets.bucket_of(fluid)` convert between them.

## 8. Chat commands

<a id="fn-engine-send_chat"></a>
```lua
chat.register_command(name, usage, description)   -- listed in /help
chat.send(text [, r, g, b])                       -- a message in your own chat
engine.send_chat(text)                            -- a message to everyone (multiplayer)
function on_chat_command(text) ... end            -- "/give stone 5" arrives as "give stone 5"
```

In multiplayer, commands the client doesn't handle go to the server. Server operators have their own commands there (see section 17).

**Links.** Web addresses in chat (`https://...`, `http://...` or `www....`) are drawn as blue, underlined links: a server's voting site, its rules or its forum. With the chat open, clicking one asks first: *Open this link in your browser?*, with the website's name shown on its own so players can see where it really goes. **Open** (Enter) hands it to the player's own browser, **Copy** puts it on the clipboard, **Cancel** (Esc) does nothing. The game itself never downloads or runs anything from a link.

That works for anything that ends up in chat: players' messages, the server's `say` and message of the day, and mods' `chat.send` lines and command replies. For example, a server mod for voting:

```lua
chat.register_command("vote", "/vote", "Where to vote for this server")
local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    if text == "vote" then
        reply("Vote for us every day at https://vote.example.com/server/123 - thanks!")
        return true
    end
    if previous then return previous(text, player, is_operator, reply, ...) end
    return false
end
```

Only plain `http`/`https` addresses with an ordinary site name become links. Addresses with spaces, quotes or other unusual characters, and ones like `https://real.site@other.site` (which hide where they really go), are left as plain text.

**Scrolling back.** With the chat open, the mouse wheel or Page Up / Page Down scroll through the last 200 lines; the bar at the right shows where you are. New messages don't move what you're reading. Closing the chat goes back to the newest lines.

<a id="fn-hooks-on_chat_complete"></a>**Tab completion.** In chat, typing `/` lists the commands that fit (with their usage) and Tab fills in the highlighted one; Up/Down pick another (the list scrolls, so every match can be reached). After the command, Tab completes its arguments: game rules, item names, players, `~`. In ordinary chat, Tab completes the names of players online (the first Tab shows the list, or fills the name in if only one fits). On a server, the server is asked as well, so its commands and their arguments show up too, but only the ones your operator level lets you use.

Your commands' arguments come from `on_chat_complete`. Return everything that could go where the word is being typed; the game keeps only what starts with what's been typed so far, so you don't need to filter:

```lua
-- words: the words before the one being typed ("/warp ho" -> { "warp" }, word = "ho")
local previous_complete = on_chat_complete              -- keep the other mods' completions
function on_chat_complete(words, word, player)
    local out = previous_complete and previous_complete(words, word, player) or {}
    if words[1] == "warp" and #words == 1 then
        for name in pairs(warps) do out[#out + 1] = name end
    end
    return out
end
```

The same hook runs in server mods, where `player` is who pressed Tab (in the game it's `nil`). A server mod's `chat.register_command` commands are listed in players' chat with their usage and description, like the game's own, to players whose operator level allows them (commands only a mod knows about are listed for everyone; check `is_operator` in `on_chat_command` as usual). The base mod completes `/time`, `/gamerule`, `/give` and `/tp`, and the weather mod completes `/weather`.

## 9. Sky, weather, fog, clouds, underwater

**Weather** is decided entirely in Lua by `mods/weather`. By default: long clear spells, rain, thunderstorms, and snow where your game says it's cold. The engine only draws what that mod asks for:

| function | |
|---|---|
| <a id="fn-sky-set_precipitation"></a>`sky.set_precipitation{ type, intensity, fall_speed, size, length, sway, wind_x, wind_z, color = {r,g,b,a}, texture, radius, height, max_particles, streaks, sheets, tile }` | rain, snow or anything else (ash, leaves) with your own picture. `type = "rain"` or `"snow"` starts from a preset; other fields change only what you give. Particles stop on roofs and water. Two kinds at once: `other = { type = "snow", ... }` with `column = function(x, z, y) return "rain" end` picks, for each column (`y` is its top), which of the two falls there, or `nil` for neither. `sheets = true` draws it as upright curtains, one for each column around the player, scrolling `texture` down them, instead of as particles; `tile` is how many blocks tall one copy of the picture is (default 4). |
| <a id="fn-sky-get_precipitation"></a>`sky.get_precipitation()` | `{ type, intensity }` |
| <a id="fn-sky-set_celestial"></a>`sky.set_celestial(v)` | how much of the sun, moon and stars shows: 1 all (the start), 0 none. For bad weather, ash clouds and the like. |
| <a id="fn-sky-set_sky_tint"></a>`sky.set_sky_tint(r, g, b, a)` | colour laid over the sky (grey rain, dark storm) |
| <a id="fn-sky-get_light"></a><a id="fn-sky-set_light"></a>`sky.set_light(level)` / `get_light()` | sunlight on the world: 1 = normal, 0.5 = stormy |
| <a id="fn-sky-flash"></a>`sky.flash(strength, seconds)` | a lightning flash |
| <a id="fn-sky-lightning_bolt"></a>`sky.lightning_bolt(x, z [, top_y [, seconds]])` | a visible lightning bolt from the clouds (or `top_y`) down to the ground at x, z. It is jagged and branching and flickers for `seconds` (default 0.45). It is only drawn: it starts no fire and does no damage. The weather mod's thunderstorms use it with `sky.flash`. |
| <a id="fn-engine-is_outdoors"></a>`engine.is_outdoors(x, y, z)` | nothing above, so rain reaches it |

Using the weather mod:

<a id="fn-weather-get"></a><a id="fn-weather-is_cold"></a><a id="fn-weather-list"></a><a id="fn-weather-on_change"></a><a id="fn-weather-on_lightning"></a><a id="fn-weather-register"></a><a id="fn-weather-set"></a><a id="fn-weather-set_cycle"></a><a id="fn-weather-is_cycling"></a><a id="fn-weather-time_left"></a><a id="fn-weather-get_def"></a>
```lua
weather.register("sandstorm", { light = 0.7, sky_tint = { 0.8, 0.65, 0.45, 0.6 },
    precipitation = { type = "dust", texture = "sand.png", intensity = 0.7, streaks = false },
    wind = { 6, 1 }, chance = 5, duration = { 120, 300 } })
weather.set("rain", 10)          -- fade over 10 s (singleplayer, host or server only)
weather.get(), weather.list(), weather.set_cycle(false)
weather.is_cycling(), weather.time_left()   -- seconds until the next change
weather.get_def("rain")          -- the table it was registered with
weather.on_change(function(old, new) end)
weather.on_lightning(function(x, z) end)
weather.is_cold = function(x, z) return my_temperature(x, z) < 0.25 end   -- rain becomes snow
```

The `/weather [type [seconds]] | list | cycle on|off` command works in singleplayer and for operators on servers.

<a id="aurora"></a><a id="fn-aurora-set_options"></a><a id="fn-aurora-start"></a><a id="fn-aurora-stop"></a><a id="fn-aurora-is_active"></a><a id="fn-aurora-is_visible"></a><a id="fn-aurora-on_change"></a>**Aurora nights** come from `mods/aurora` (switch it on for your game). Now and then a night has an aurora; whoever runs the world decides which nights, so every player on a server sees the same one, and each player's game shows it where your game says it can be seen, under a clear sky. Your game tunes it, like `weather.register`:

```lua
aurora.set_options({
    chance = 0.12,                               -- the chance a night has one (0..1)
    where = function(x, y, z)                    -- where it can be seen (default: everywhere)
        local b = get_biome(math.floor(x), math.floor(z))
        return b == "snowy_plains" or b == "snowy_taiga"
    end,
    strength = { 0.7, 1.3 },                     -- picked each aurora night
    palettes = { { "#4cf2d1", "#8c57ff" }, { "#59ff7a", "#a24cff" } },   -- one picked each night
    speed = 1, size = 1, direction = 0,          -- as for sky.set_aurora
    style = "smooth", pixels = 80,               -- as for sky.set_aurora ("pixel": square sky pixels)
    haze = 1, light = 1,                         -- the glow round it in the sky, and on the land
    fade = 20,                                   -- seconds to fade in and out (walking into or out of `where` too)
    hidden_by = { "cloudy", "rain", "thunder", "snow", "blizzard" },     -- weathers whose clouds hide it
})
aurora.start([palette]) / aurora.stop()          -- tonight (where the world runs); by day: the coming night
aurora.is_active()                               -- is tonight an aurora night
aurora.is_visible()                              -- is it showing in this game now
aurora.on_change(function(active) end)
```

`/aurora` says whether tonight has one; operators can use `/aurora on [palette]` and `/aurora off`. A night is decided once, at dusk, and kept if the world is reloaded. Craft & Ruin's terrain sets `where` to its snowy biomes, about one night in eight.

**Sky:**
- <a id="fn-sky-get_time"></a><a id="fn-sky-set_time"></a>**The time of day.** `sky.get_time()` goes from 0 to 1 over a whole day: `0.25` midnight, `0.5` sunrise, `0.75` midday, `0` sunset. `sky.set_time(t [, forward])` jumps there and the clock keeps running; with `forward = true` it goes on to the *next* time it's `t` (so the day count goes up, like `/time set`).
  - <a id="fn-sky-get_day"></a><a id="fn-sky-get_clock"></a>`sky.get_day()`: days since the world began (0 is the first; it goes up at midnight). `sky.get_clock()`: the time as `"07:15"`.
  - <a id="fn-sky-add_time"></a>`sky.add_time(hours)` moves the clock on (or back).
  - <a id="fn-sky-set_time_speed"></a><a id="fn-sky-get_time_speed"></a>`sky.set_time_speed(x)` / `get_time_speed()`: 1 normal, 2 twice as fast, 0 stops time.
  - <a id="fn-sky-set_day_length"></a><a id="fn-sky-get_day_length"></a>`sky.set_day_length(seconds)` / `get_day_length()`: a whole day lasts 1200 seconds (20 minutes) unless changed.

  The time is saved with the world and carries on where it was. **On a server, the server's clock is the one everyone sees.** It sends it to players when they join and every few seconds, and at once when it jumps. Server mods use the same `sky.get_time` / `set_time` / `add_time` / `set_time_speed` (the rest of `sky.*` does nothing on a server). A player's own mods can't change the time there: the next update from the server puts it back. When you host a LAN game, your game is the server. The moon's phase (`sky.get_moon_phase`) changes every day, so it's the same for everyone too.

  In chat: `/time` (what time and day it is), `/time set day|noon|night|midnight|sunrise|sunset|<hh:mm>`, `/time add <hours>`, `/time speed <x>`. On a dedicated server these go to the server (operators only); its console has the same `time` command.
- <a id="fn-sky-get_moon_phase"></a><a id="fn-sky-set_moon_phase"></a><a id="fn-sky-set_moon_textures"></a>`sky.set_moon_phase(n)` / `get_moon_phase()`, `sky.set_moon_textures({ ... })`, `sky.set_moon_size(scale)` / `get_moon_size()` (the moon's size on screen: 1 = usual, 0.2 to 8)
- <a id="fn-sky-set_stars"></a><a id="fn-sky-get_stars"></a>`sky.set_stars(density [, brightness [, size]])` / `get_stars()`: how starry the night is. `density` 0–1 (default 0.06), `brightness` 0 = no stars (default 0.9), `size` 0.3–2 (1 = normal). Stars are fixed, steady dots that fade in at dusk.
- <a id="fn-sky-set_aurora"></a><a id="fn-sky-get_aurora"></a>**Aurora.** `sky.set_aurora(def)` puts an aurora in this game's sky, drawn the way the real thing looks: thin, see-through sheets of light hanging high over the land like curtains - a ring of them all round the sky, folding in and out, and a ribbon curling overhead. A sheet seen face on is a faint veil; where it folds and is seen edge on it glows bright, and where sheets overlap they add up. Fine streaks run up through them, shimmering slowly, and their lower edge wanders up and down. Each glows in the low colour at its bright lower edge and fades up into the high colour (teal below, violet above, by default). Like the real thing it gives off light: a soft haze glows in the sky round the curtains, and the land below, wherever it's open to the sky (snow most of all), is faintly lit in its colour, with every Lighting setting. Caves and roofed rooms stay dark. `style = "pixel"` draws it on square sky pixels in a few flat steps of colour instead, for a pixel-art sky. Like the rest of `sky.*` it's what each player's own game shows, so mods decide when and where (the [aurora mod](#aurora) is one way). Every field is optional; one left out keeps what's set:

  ```lua
  sky.set_aurora({
      strength = 1,                         -- 0 = none .. 1 strong (up to 2)
      fade = 20,                            -- seconds to get there (default 0: at once)
      colors = { "#4cf2d1", "#8c57ff" },    -- the bottom of the curtains, the top ("#rrggbb" or {r, g, b})
      speed = 1,                            -- how fast it ripples (0 = still)
      size = 1,                             -- how big its folds are
      direction = 0,                        -- turns it round the sky (compass degrees: where the overhead ribbon heads)
      night_only = true,                    -- false: by day too (a strange dimension's sky)
      style = "smooth",                     -- "smooth" (the default), or "pixel": square sky pixels and
                                            -- flat steps of colour, for a pixel-art sky
      pixels = 80,                          -- the pixel style's grid: sky pixels across 90 degrees
      haze = 1,                             -- the soft glow it spreads into the sky round it (0 = none, up to 3)
      light = 1,                            -- how much it lights the land below (0 = none, up to 3)
  })
  sky.set_aurora(0)                         -- a number is short for { strength = n }: off
  local a = sky.get_aurora()                -- the same fields, and `shown`: the strength on screen mid-fade
  ```

  With `night_only` it fades out at dawn and back in at dusk by itself. The weather's sky tint covers it (clouds hide it), and it's in mirrors too. It isn't saved: mods set it again when a world loads.
- <a id="fn-engine-set_moon_texture"></a><a id="fn-engine-set_sun_texture"></a>`engine.set_sun_texture(path)`, `engine.set_moon_texture(path)`
- <a id="fn-engine-set_picture"></a>`engine.set_picture(name, width, height, pixels)` makes or replaces a picture while the game runs, for model textures (maps, painted signs, screens). `name` starts with `@`; `pixels` is a string of `width * height * 4` bytes (red, green, blue, alpha, rows from the top), up to 512 x 512. Use the name as a model texture, `entity:set_model("frame.geo.json", "@mymod:board")`: it is white until you fill it and follows every later call. Each player's game makes its own, so send them the data and call this on their side.
- <a id="fn-sky-set_ambient_color"></a><a id="fn-sky-set_fog_color"></a><a id="fn-sky-set_sun_color"></a>`sky.set_sun_color(r,g,b)`, `set_ambient_color(r,g,b)`, `set_fog_color(r,g,b)`, `sky.clear_fog_color()` (back to the engine's own fog)
- <a id="fn-sky-set_palette"></a>`sky.set_palette({ zenith, mid, horizon, below })` - the sky's own colours from straight up down to the horizon (`"#rrggbb"` or `{r,g,b}`; fields left out keep what is set). It replaces the day/night sky **and** the colour the fog fades to, so distant land melts into the same colours. A glowing haze band is drawn along the horizon in the `horizon` colour. `sky.clear_palette()` goes back to the normal sky. Stars always show while a palette is set.
- <a id="fn-sky-set_nebula"></a>`sky.set_nebula({ strength = 0..2, colors = { a, b }, scale = 1, speed = 1 })` - soft drifting nebula clouds in two colours (a bare number is the strength; 0 = off).
- <a id="fn-sky-set_vortex"></a>`sky.set_vortex({ strength = 0..1.5, direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up, size = degrees (outer radius, 2..80), colors = { arm, bright }, spin = 1 })` - a black core with a bright rim and spiral arms of colour winding in (a bare number is the strength; 0 = off). None of the three is saved: mods set them again when a world loads, per dimension (the `skycolors` mod does this for you with a look's `sky = { palette = ..., nebula = ..., vortex = ... }`).
- <a id="fn-sky-set_layer"></a>`sky.set_layer(id, def)` - a **picture in the sky**, drawn over the sky and under the world, so a mod can paint its own moons, planets, galaxies, a vortex, or a whole sky. Same `id` again = change that layer (fields left out keep what is set); at most 32 layers. Fields: `texture` (`"textures/x.png"`, found like any mod picture; needed the first time), `mode` = `"sprite"` (default: a picture of a set size in one place) or `"dome"` (an equirectangular picture wrapped round the whole sky: left edge = north, width = 360 degrees, top = straight up), `direction` (compass degrees, 0 north = -z, 90 east = +x) and `elevation` (degrees up) for a sprite, `size` (a sprite's width in degrees, default 24), `aspect` (width / height, default the picture's), `rotation` (degrees) and `spin` (degrees per second), `color` (a tint), `strength` (brightness, default 1), `blend` = `"add"` (default: adds light: glows, stars, nebulae) or `"alpha"` (normal transparency: planets, silhouettes), `pulse` (0..1, how much the brightness breathes) with `pulse_speed`, `frame_time` (seconds per frame for a vertical strip of square frames) and `order` (draw order, lowest first). `sky.remove_layer(id)`, `sky.clear_layers()`, `sky.get_layers()` (a list of ids). Not saved: mods set them again when a world loads; in a skycolors look use `sky = { layers = { ["my:layer"] = {...} } }`.
- <a id="fn-sky-set_ambient_intensity"></a><a id="fn-sky-set_sun_intensity"></a>`sky.set_sun_intensity(v)`, `set_ambient_intensity(v)`
- <a id="fn-sky-reset"></a>`sky.reset()`

<a id="fn-sky-get_rain_intensity"></a><a id="fn-sky-set_rain_intensity"></a>**Rain:** `sky.set_rain_intensity(0..1)` / `get_rain_intensity()`

**Lights:** torches, lamps, coloured light and moving lights are in [section 10](#10-light).

**Clouds:**
- <a id="fn-clouds-set_color"></a><a id="fn-clouds-set_night_color"></a>`clouds.set_color(r,g,b)`, `set_night_color(r,g,b)`
- <a id="fn-clouds-set_cell_size"></a><a id="fn-clouds-set_height"></a><a id="fn-clouds-set_scroll_speed"></a><a id="fn-clouds-set_thickness"></a><a id="fn-clouds-set_threshold"></a>`clouds.set_height(y)`, `set_thickness(t)`, `set_cell_size(c)`, `set_threshold(t)`, `set_scroll_speed(v)`
- <a id="fn-clouds-set_texture"></a>`clouds.set_texture(path)`
- <a id="fn-clouds-set_weather"></a>`clouds.set_weather(name, seconds)` fades to a weather's clouds over that many seconds, and returns false for an unknown name. During the change, clouds form or melt away cell by cell. The weathers:
  - `"clear"`: no clouds at all.
  - `"cloudy"`: scattered white clouds.
  - `"rain"`: thicker grey clouds.
  - `"thunder"` (or `"storm"`): one huge, dark, low, thick storm cloud over everything.
  - `"snow"`: clouds bunched together into big soft-grey masses.
  - `"blizzard"`: like snow, thicker and darker.

  The weather mod does this for you: each weather it registers names its clouds (`clouds = "rain"`).
- <a id="fn-clouds-set_clump"></a>`clouds.set_clump(0..1)`: how bunched together the clouds are, from 0 (scattered puffs) to 1 (big masses).

**Fog:**
- <a id="fn-fog-set_enabled"></a><a id="fn-fog-set_exponential"></a>`fog.set_enabled(bool)`, `set_exponential(bool)`
- <a id="fn-fog-set_density"></a><a id="fn-fog-set_rain_scale"></a><a id="fn-fog-set_range"></a>`fog.set_range(start, end)` (blocks), `fog.set_relative(startFraction, endFraction)` (fractions of the render distance, followed live: `0.75, 1.0` is Minecraft-like and makes 16 chunks a 256-block view; `set_range` switches it off), `set_density(d)`, `set_rain_scale(s)`
- <a id="fn-fog-set_veil"></a><a id="fn-fog-clear_veil"></a>`fog.set_veil(start, end, r, g, b [, strength])`: a nearer fog laid over the game's own for a while (deep places, smoke, a sandstorm, blindness). It only ever shortens the view; `strength` (0..1) is how far the colour goes to `r, g, b`. `fog.clear_veil()` puts things back. Each player's own game shows it.
- <a id="fn-fog-set_day_color"></a><a id="fn-fog-set_night_color"></a><a id="fn-fog-set_sunset_color"></a>`fog.set_day_color(r,g,b)`, `set_sunset_color(r,g,b)`, `set_night_color(r,g,b)`

**Underwater:**
- <a id="fn-underwater-set_deep_color"></a><a id="fn-underwater-set_shallow_color"></a>`underwater.set_shallow_color(r,g,b)`, `set_deep_color(r,g,b)`
- <a id="fn-underwater-set_full_depth"></a><a id="fn-underwater-set_visibility"></a>`underwater.set_visibility(shallow_blocks, deep_blocks)`, `set_full_depth(blocks)`
- <a id="fn-underwater-set_fade"></a><a id="fn-underwater-set_tint_strength"></a>`underwater.set_fade(in_seconds, out_seconds)`, `set_tint_strength(0..1)`. The tint colours everything like the water, however close, so a small pool looks underwater too. The fog only shows on things far away. The default strength is 0.42.

<a id="particles"></a>**Particles**. The engine makes these on its own:
- **Blocks:** bits when a block breaks (also when another player breaks one), and chips flying off the face you're digging.
- **Movement:** dust kicked up while sprinting, and a puff when you land from a fall (more the harder you land).
- **Water:** a splash when you drop in, and bubbles while your head is under.
- **Mobs:** crit sparks bursting round a mob when it's hit, and a white "poof" when one dies.

The pictures are part of Craft & Ruin's `core_blocks` (`games/craft_and_ruin/mods/core_blocks/textures/`: `particle_smoke_0.png` to `particle_smoke_7.png`, `particle_flame.png`, `_lava`, `_spark`, `_bubble`, `_splash`, `_drip`, `_crit`, `_heart`, `_happy`, `_note`), so a texture pack can replace them, and another game can ship its own with the same names. `core_blocks/particles.lua` also gives blocks effects of their own: torches flicker and smoke, lava pops, leaves drift down, and water drips through ceilings. Particles are drawn by each player's game only: they're lit by the light where they are (coloured light too) unless they glow, and fog and the underwater tint apply to them.

<a id="fn-particles-spawn"></a>`particles.spawn{ ... }` makes some. Everything but `pos` and a picture is optional:

```lua
particles.spawn{
    pos = { x, y, z },
    velocity = { 0, 1, 0 },        -- blocks a second
    gravity = 12,                  -- or acceleration = { x, y, z }
    drag = 0,                      -- speed lost a second (air resistance)
    life = 1, size = 0.1, size_end = 0.03,          -- seconds, blocks across
    color = "#ff8800", color_end = { 0.2, 0.2, 0.2 },
    texture = "particle_flame.png",                 -- or { frames... } played over its life
    -- block = "stone",            -- instead of a texture: bits of that block
    glow = false,                  -- full bright, whatever the light
    collide = true, bounce = false,                 -- stop on (or bounce off) blocks
    amount = 1, spread = { 0.3, 0, 0.3 }, velocity_spread = { 1, 1, 1 },   -- several, scattered
}
```

<a id="fn-particles-add_spawner"></a><a id="fn-particles-remove_spawner"></a>`particles.add_spawner{ ... }` keeps making them: the same fields, plus `rate` (per second), `time` (seconds, 0 means until removed), `follow_player`, and `life` and `size` as `{ min, max }`. It returns an id for `particles.remove_spawner(id)`.

<a id="fn-particles-register_ambient"></a>`particles.register_ambient{ nodenames = { "mymod:candle" }, action = function(x, y, z, block) ... end }` is an "animate tick". Each frame, random blocks near the player are looked at, roughly 3 times a second for each block within 16. For the listed kinds, `action` runs and can spawn particles (a candle's flame, a cauldron's bubbles). Use `math.random` in it to make effects rarer.

<a id="fn-particle_effects"></a>Ready-made effects from `core_blocks/particles.lua`: `particle_effects.hearts(x, y, z)`, `.happy`, `.smoke`, `.flame`, `.notes`, `.sparks`.

<a id="fn-hooks-get_water_color"></a>Define `get_water_color(x, z)` to return `{ r, g, b, deep_r, deep_g, deep_b }` per place, for example by biome.

<a id="fn-engine-is_third_person"></a><a id="fn-engine-set_fov"></a><a id="fn-engine-get_camera_mode"></a><a id="fn-engine-set_camera_mode"></a>**Camera:** `engine.set_fov(degrees)`, `engine.is_third_person()` (true behind or in front). F5 cycles: first person, then behind the player, then in front of them looking back (no crosshair in that view). `engine.get_camera_mode()` returns `"first"`, `"back"` or `"front"`. `engine.set_camera_mode(mode)` switches to one of those and returns false for any other name.
<a id="fn-engine-set_player_look"></a><a id="fn-engine-get_player_look"></a><a id="fn-engine-set_hud_visible"></a><a id="fn-engine-is_hud_visible"></a>`engine.set_player_look(yaw, pitch)` turns the player's view, in degrees: yaw −90 looks north (−Z), 0 east (+X); pitch 90 is straight up, kept within ±89.9. `engine.get_player_look()` returns `yaw, pitch`. **F1** hides the HUD, crosshair and hand for screenshots. `engine.set_hud_visible(on)` and `engine.is_hud_visible()` do the same from a mod.

## 10. Light

The engine has block light, with colour. Every block space holds four light levels from 0 to 15: **sunlight**, and **red**, **green** and **blue** block light.

- **Sunlight** comes straight down from the sky at full strength, then spreads sideways into caves and under overhangs, losing 1 per block. It follows the time of day and the weather (`sky.set_light`).
- **Block light** spreads out from light sources the same way, each colour on its own. A red lamp and a blue lamp side by side make purple where their light meets. A torch fades from white-yellow to orange, because its blue runs out first.
- Solid blocks stop light. Water and leaves dim sunlight by 1 level per block, so it reaches about 15 blocks down into the sea. Glass lets light through, and stained glass can colour it.
- Light updates as soon as a block changes: dig into a cave and the sun shines in; place a torch and the room lights up.
- Chunks are drawn with **smooth lighting** (light blends from corner to corner) and **ambient occlusion** (soft shadows where blocks meet).
- In multiplayer, every player works out light from the blocks, so it never needs to be sent.

### Light sources and see-through blocks

Give a block these properties in `register_block` (or change one with `engine.override_block`):

<a id="fn-block-light"></a>
```lua
engine.register_block("torch", 1, 1, 1, "torch.png", nil, {
    pattern = "plantlike", transparent = true, walkable = false,
    light = 14,                          -- 0..15, how far it reaches
    light_color = { 255, 220, 160 },     -- 0..255 (or 0..1), or "#ffdca0"
})
engine.register_block("ruby_lamp", 1, 1, 1, "ruby_lamp.png", nil, {
    light = { 15, 2, 4 },                -- or red, green and blue levels directly
})
engine.register_block("red_stained_glass", 1, 1, 1, "red_glass.png", nil, {
    transparent = true,
    light_filter = { 1, 0.15, 0.15 },    -- the colour let through (0..1 or 0..255)
})
engine.register_block("murky_water", 1, 1, 1, "murky.png", nil, {
    transparent = true,
    light_absorb = 3,                    -- light lost per block passing through (water is 1)
})
```

| Property | What it does |
|---|---|
| `light` | Light the block gives off: a level 0–15 (coloured by `light_color`), or `{ r, g, b }` levels. `light = 0` turns off a guessed light (below). |
| `light_color` | Colour of `light`: `{ r, g, b }` (0–255 or 0–1) or `"#rrggbb"`. Default white. |
| `light_filter` | Colour of light let through, for stained glass: `{ r, g, b }`. Default `{ 1, 1, 1 }`. |
| `filter_sunlight` | `true`: sunlight passing through takes `light_filter`'s colour too, by day, through roofs and windows, with shaders on or off. The colour fades to nothing at night with the sun. Off by default. |
| `random_offset` | `true`: each one of this block is drawn a little to one side, by where it is (grass and flowers that don't stand in rows). |
| `tint_view` | Looking through the block tints everything behind it in its picture's colour, like stained glass. Blocks, water, mobs and the sky are all tinted, at any time of day, and several panes in a row multiply. On by default for a see-through (`transparent`) block with a `light_filter`; `tint_view = false` turns it off and `true` turns it on without a filter. How strong the tint is depends on how opaque the picture is: a half-transparent picture tints fully, and white or fully clear pixels let everything through. Light from lamps passing through is coloured by `light_filter`; sunlight only with `filter_sunlight`. |
| `light_absorb` | Light lost per block passing through (the block's light opacity). Sunlight going straight down loses only this; sideways, at least 1 is always lost. Default 1 for water, other fluids and leaves (sunlight reaches about 15 blocks deep), otherwise 0. Set `0` for crystal-clear water. |

**Which blocks stop light:** solid, non-transparent blocks with `pattern = "cube"`. Transparent blocks, cutout blocks (leaves), plants, fluids, doors and models let light through.

**Guessed lights:** blocks registered without `light` glow if their name says so: *torch* (14, warm), *lantern*, *glowstone*, *fire* (15), *lava* (15, orange), *sea_lantern* (15, cool). Set `light = 0` to stop that.

### Reading light

- <a id="fn-engine-get_light"></a>`engine.get_light(x, y, z)` returns `sun, red, green, blue` (0–15 each), the light stored at that block.
- <a id="fn-engine-get_light_level"></a>`engine.get_light_level(x, y, z)` returns 0–15: how bright it is there right now. It takes the brightest of the block light and the sunlight, with sunlight 11 lower at night. Use it for mob spawning, crops and so on:

```lua
if engine.get_light_level(x, y + 1, z) <= 7 then spawn_zombie(x, y + 1, z) end
```

### How light looks

- <a id="fn-sky-set_brightness"></a>`sky.set_brightness(v)`: 0 = moody (dark nights and caves), 1 = bright, like a brightness slider. Default 0.35. This is the *game's* brightness. Players also have a **Brightness** slider (Settings > Video & Sound, saved as `brightness` in settings.txt): in the middle ("Default") they see exactly the game's look; to the left it goes down to fully moody; to the right it lifts the final light, so caves and nights get brighter too (a pitch-black cave is about 28% lit at "Bright", a night about 73%), while daylight stays the same. So a dark, spooky game can set a low value, and a player who finds it too dark can still brighten it.
- <a id="fn-sky-set_min_light"></a>`sky.set_min_light(v)`: the darkest anything gets, 0–1. Default 0.02; 0 makes sealed caves pitch black.
- <a id="fn-sky-set_block_light_strength"></a>`sky.set_block_light_strength(v)`: how strong light sources look (default 1; 1.3 for a cosier game, 0.7 for horror).
- <a id="fn-engine-set_ambient_occlusion"></a><a id="fn-engine-set_smooth_lighting"></a>`engine.set_smooth_lighting(on)`, `engine.set_ambient_occlusion(on)`: both on by default. Changing one redraws every chunk.

### Moving lights

Lights that aren't a block (a glowing mob, a magic spell, a lightning bolt) are point lights. Up to 16 show at once.

- <a id="fn-sky-add_light"></a>`sky.add_light(x, y, z, r, g, b, radius, intensity)` returns an id (`r, g, b` are 0–1, `radius` in blocks).
- <a id="fn-sky-move_light"></a>`sky.move_light(id, x, y, z [, r, g, b, radius, intensity])` moves it, and changes anything else you pass.
- <a id="fn-sky-remove_light"></a>`sky.remove_light(id)` removes it. Ids never change while other lights come and go.
- <a id="fn-sky-set_held_light"></a>`sky.set_held_light(on)`: holding a light source in the hotbar lights up around the player as they walk (on by default).

With the player's **Lighting** setting on Low or High, point lights cast shadows: a wall between a light and a surface keeps the light off it ([traced lighting](#traced-lighting)). With it Off they shine through walls, so keep them small either way, and use blocks for lights that stay put.

<a id="spotlights"></a>### Spotlights

Stage lights for any mod: a light with a position, a direction, a colour and a beam. It lights the blocks inside its cone (and things drawn like blocks: dropped items, falling blocks), casts shadows, can project a picture (a **gobo**), and shows as a **beam** in the air when there's haze. Beams stop at blocks. Models (mobs, players) aren't lit by spotlights yet.

<a id="fn-lights-add_spot"></a><a id="fn-lights-set"></a><a id="fn-lights-get"></a><a id="fn-lights-aim"></a><a id="fn-lights-remove"></a><a id="fn-lights-list"></a><a id="fn-lights-clear"></a>
```lua
local spot = lights.add_spot{
    x = 10.5, y = 72, z = 4.5,        -- where the lamp is
    color = "#ff3030",                -- or { 1, 0.2, 0.2 } or { 255, 50, 50 }
    angle = 25, softness = 0.3,       -- beam width (degrees) and how soft its edge is
    range = 30, intensity = 2,        -- how far it reaches, how bright
    gobo = "my_gobo_star.png", gobo_spin = 30,
}
lights.aim(spot, 10, 64, -6)          -- point it at a place (sets pan and tilt)
lights.set(spot, { dimmer = 0.5, strobe = 8 })    -- change anything, any time
lights.set_haze(0.6)                  -- how much beams show in the air
```

| field | default | |
|---|---|---|
| `x`, `y`, `z` | 0 | where the lamp is |
| `pan`, `tilt` | 0, -90 | which way it points, in degrees: pan 0 is north (-z), 90 east (+x); tilt 0 is level, -90 straight down, 90 straight up |
| `color` | white | `"#rrggbb"`, or `{ r, g, b }` as 0–1 or 0–255 |
| `dimmer` | 1 | 0–1 |
| `intensity` | 1 | brightness; above 1 for strong lights |
| `angle` | 30 | the beam's full width in degrees (1–170) |
| `softness` | 0.25 | 0 = a hard edge, 1 = fading all the way from the centre |
| `range` | 32 | how far it reaches, in blocks (up to 256) |
| `beam` | 1 | how strongly its beam shows in the air (times the haze); 0 = no beam, only the light |
| `strobe` | 0 | flashes a second (0 = steady, up to 30) |
| `gobo` | none | a picture the light shines through: white lets light through, black blocks it. Any PNG from your mod, like a block texture; `false` removes it |
| `gobo_rotation`, `gobo_spin` | 0 | the gobo's turn (degrees) and how fast it spins (degrees a second) |
| `shadows` | true | `false`: this light shines through blocks (cheaper) |

- `lights.add_spot(fields)` returns an id. `lights.set(id, fields)` changes only the fields given and returns false for an unknown id. `lights.get(id)` returns them (and `has_gobo`).
- `lights.aim(id, x, y, z)` turns it toward a point. `lights.remove(id)`, `lights.list()` (the ids), `lights.clear()`.
- <a id="fn-lights-set_haze"></a><a id="fn-lights-get_haze"></a>`lights.set_haze(amount [, color])`: haze in the air (0 = none, default 0.35, up to 4), which is what makes beams visible. `lights.get_haze()` returns amount, colour.
- Up to **16** spotlights are drawn at once: the brightest ones near the camera. Add as many as you like; the far and dim ones wait their turn.
- Spotlights belong to the player's game (like `sky.add_light`). A mod that runs in every player's game shows the same lights to everyone: keep the lights' settings where the world runs and share them ([`engine.set_shared`](#fn-engine-set_shared)), so every game makes the same ones.

<a id="traced-lighting"></a>### Traced lighting: shadows, sunlight through leaves, sun shafts

With **Lighting** on Low or High (the player's choice, in Settings), light finds its way to each surface the way a path is found through the world: block by block. A ray goes from the surface toward the light, through the blocks in between, and each block it passes takes some of the light. That's how spotlights, point lights and the sun get real shadows.

| block | how much light it stops |
|---|---|
| full solid blocks | all of it |
| slabs, stairs | most of it |
| leaves and other cut-out blocks (`cutout = true`) | they have gaps: rays get through some and not others, so sunlight comes through a tree in spots |
| clear glass (`transparent`) | very little; coloured glass (`light_filter`) more |
| water | a little each block (deep water is dim and blue) |
| lava and other glowing or thick liquids | all of it |
| plants, signs, doors | none |

- **The sun.** Trees, walls and roofs cast shadows at the sun's angle, long in the morning and evening. Under trees the shade is broken up by sun spots where light gets between the leaves. Leaves themselves glow a little with the sun behind them, the way real leaves do. Plants (grass, flowers) are lit like the ground they stand on.
- **How the light adds up.** Each surface gets warm sunlight if it faces the sun and a ray reaches it, the sky's soft bluish light (less in corners, crevices and under overhangs), a little sunlight bounced off the ground, moonlight at night, and the light of torches and lamps. These are added as real amounts of light, brighter than a screen can show, and then brought to the screen like a camera does (see Filmic below). So shade is a cool sky blue, never black, and caves stay dark. The sky is drawn a little deeper with Lighting Low or High, so it sits right with the land, with a soft glow around the sun (none with Lighting Off).
- **The moon.** At night the moon casts slight, soft shadows the same way: strongest under a full moon high in the sky, none at new moon, weaker in rain, and none in a dimension without a moon. The edges are soft, as moonlight's are.
- <a id="fn-sky-set_sun_shafts"></a>**Sun shafts (High only).** Where sunlight gets past leaves and edges, the air glows a little: beams of light between the trees, strongest when looking toward the sun. They fade in rain and when the sun is low. `sky.set_sun_shafts(strength)` sets how strong they are for your game (0 = none, default 0.5, up to 2).
- **Water.** The ground under water shows **caustics**, the moving net of light that ripples focus onto a pool floor, fading with depth, and light gets bluer and dimmer the deeper it goes. When you swim, the water around you is only as bright as the light that reaches it: darker the deeper you are, and much darker at dusk and at night. On the surface, small moving waves catch the sun (and the moon) in glints, and the water reflects more the flatter you look across it: the sky in that direction, and on **High** the world itself (trees, hills, a bridge across the river), found by following the reflected ray across the picture. From under the water, the whole surface overhead is see-through (the sky and anything above show through it, tinted by the water, less clearly the deeper you are) and shimmers all over with the light coming down through the moving waves. On High, beams of sunlight reach down through the water wherever it gets past whatever's above.
- **Filmic** (the player's choice, Settings > Video > Filmic Look with **Advanced** on, on by default). With Lighting Low or High, the light is brought to the screen through a film-like curve (deep shadows, bright highlights that roll off softly instead of clipping), and exposure adjusts like an eye: up a little at night so moonlit land is still readable (dark, and fading toward a cool blue-grey the way colours do by moonlight; torchlit places keep their colour), and set for torchlight when the camera is in a cave or a closed room. Off: a flatter, gentler curve with less contrast. It doesn't change anything with Lighting Off.
- **How far.** Light is traced through the blocks within about 64 blocks of the camera, the whole height of the world (mountain tops and deep caves included). Shadows fade out before that edge, so there's no hard line; past it, open sky means sunlit. The blocks around the camera are refreshed as it moves, and land that has just come into range isn't shaded until its blocks are in (never by the blocks that were there before).
- Nothing to do in a mod: blocks are traced by what they are. Register blocks with the right `transparent`, `cutout` and `light_filter` and they behave.

<a id="bloom"></a>### Bloom

<a id="fn-sky-set_bloom"></a><a id="fn-sky-get_bloom"></a>With **Bloom** on (the player's choice, in Settings), bright things glow into their surroundings: lamps, spotlights and beams, lava, sunlit snow, glints on water. The glow is built at several sizes and added together, so it has a tight bright core and a wide soft halo, like light in a camera lens, and it's blended so it brightens without washing anything out to flat white. Only things nearer than the fog glow, so bright fog and sky in the distance don't wash the view out.

- `sky.set_bloom(strength [, threshold])`: how much it glows (0–2, default 0.6) and how bright something must be to glow (0–1, default 0.75). A neon city might use 1.2 and 0.6; a gloomy game 0.3 and 0.85.
- `sky.get_bloom()` returns on (the player has it on), strength, threshold.
- It only changes how bloom looks for players who turned it on. It never turns it on.

<a id="lighting-quality"></a>### Lighting quality and the graphics card check

Players choose in **Settings > Video > Lighting**:

| setting | what it does |
|---|---|
| Lighting: Off | the standard look (the default): light as it always was, no traced shadows; point lights and spotlights shine through blocks; beams don't stop at walls |
| Lighting: Low | the realistic light above (the player turns it on): traced shadows for spotlights, point lights, the sun and moon (shorter rays), sky light that's less in corners, sun spots through leaves, caustics and glints on water; beams stop at walls |
| Lighting: High | longer rays, shadows inside beams, sun shafts, light beams in water, and water that reflects the world |
| Filmic Look: Off / On | how Low and High light is brought to the screen (above) |
| Bloom: Off / On | the glow above |
| Mirror Reflections: Off / On | mirrors reflect the room ([mirrors](#mirrors)); off: plain glass |

<a id="fn-lights-get_quality"></a>**Protecting players' computers.** When the game starts, it checks the graphics card:
- With no graphics driver (the computer draws in software), Lighting and Bloom aren't available.
- Otherwise it runs a short test of the tracing on the card itself, the worst case (four spotlights and the sun on every pixel), and times it. Cards fast enough get High; a bit slower, Low only; slower still, Off only. It goes by speed, never by brand: NVIDIA, AMD and Intel cards are all judged the same way.
- What a card can't run is **greyed out** in Settings, with the reason shown when the player points at it or clicks it. The engine refuses it however it's asked.
- `gpu_check = off` in `settings.txt` skips the test and allows everything, for players who know their card can take it.

**The player's choice, never a mod's.** Lighting, Filmic Look and Bloom change only when the player clicks them in Settings. `engine.set_video_setting("light_quality", ...)`, `("filmic", ...)` and `("bloom", ...)` are refused for mods, in singleplayer and on servers alike: a server's mods can't switch them on for players who join. So:
- Make your game look right with Lighting **Off**; traced lighting, filmic and bloom are extras on top.
- **Fog and sky match** in every setting: far-off land fades into the colour of the sky behind it (orange toward a sunset, dusky blue the other way), so there's no grey wall or hard edge where the loaded world ends. Clouds, rain, snow and storms grey the fog exactly as they grey the sky (the weather's sky tint, drawn firmly: a flat overcast grey, not a pale glow at the horizon), so under a storm far-off land fades into dark grey, not blue. Under water, the sky is what you see through the surface overhead. A game's own fog colour (§9) still applies under water and in dimensions with their own sky.
- `lights.get_quality()` returns `"off"`, `"low"` or `"high"`, if you want to go easy on lights where it's off (fewer spotlights, `shadows = false`).

<a id="shaders"></a>### Shaders

The shaders that draw the world are the engine's own. Mods don't write shader code; they control what those shaders do through the functions in this section and §9: spotlights, haze, gobos, bloom, sun shafts, fog, sky and light colours.

Players can also choose a **shader pack**, which changes the finished picture and can change how water, waving plants and sun shadows look. A game can ship packs in `games/<game>/shaderpacks/`, but only the player can switch one on. See [SHADER_PACKS.md](SHADER_PACKS.md).

Why mods don't run shader code:
- **It works on every computer.** The engine's shaders are tested to run on any graphics card that has OpenGL 3.3, and the lighting check above keeps the heavy parts off cards that can't take them. Shader code from a mod could look fine on its author's card and fail, or overload, someone else's.
- **Same on every card.** The tracing is plain shader work, not one company's ray-tracing hardware, so it runs the same on NVIDIA, AMD and Intel, and your mod uses the same `lights.*` functions everywhere. If the engine one day draws with hardware ray tracing, these functions stay the same and mods get it for free.
- **The player controls rendering.** Nothing a mod (or a server's mod) sends can switch on code on a player's graphics card.

## 11. Survival: health, hunger, digging

The engine has the mechanics; **`mods/survival`** has the rules (health, hunger, armour, digging), and a game can tune or replace them:
- 10 hearts and 10 hunger (with saturation)
- fall damage, drowning (with air bubbles) and lava damage
- regeneration and starvation
- no sprinting when hungry
- eating, a death screen and respawning
- `/gamemode survival|creative`

<a id="fn-engine-set_creative"></a>**Creative or survival:** `engine.set_creative(bool)`.
- Creative: blocks break with one click, placing is free, and the creative menu opens.
- Survival: you **hold** to dig, with a crack overlay that darkens in stages. Placing uses one from the stack, and dug blocks go into the hotbar.

<a id="fn-engine-override_block"></a>**How long a block takes to dig**, as `register_block` properties or with `engine.override_block(name, {...})` for blocks another mod made:

| property | meaning |
|---|---|
| `hardness` | seconds to dig by hand (0 = instant, -1 = can't be dug). If it's not set, the engine guesses from the name: dirt 0.6, logs 2, stone 1.5... |
| `tool` | the tool type that digs it fastest: `"pickaxe"`, `"axe"`, `"shovel"` |
| `needs_tool` | without that tool it's 3.3× slower and drops nothing (stone, ores) |
| `harvest_level` | the lowest tool level that gets the drops (0 = any tool of the `tool` type, 2 = a level 2 tool...). A tool's level comes from its tier (the [tools API](#28b-tools)). |
| `description` | the name players see ("Acacia Log"). Without one the engine makes a name from the id, in the same word order (`log_acacia` -> "Log Acacia"): give your blocks and items a `description`. |
| `groups` | what the block is, as `{ name = level }`: see [groups](#28c-block-groups-and-hardness) |
| `drops` | what it gives (`""` = nothing). By default it drops itself. |
| `tool_type`, `tool_speed` | on an **item**: it's a tool of that type, and digs that many times faster |

```lua
engine.register_block("iron_pickaxe", 1, 1, 1, "iron_pickaxe.png", nil,
    { inventory_image = "iron_pickaxe.png", tool_type = "pickaxe", tool_speed = 6 })
engine.override_block("grass", { drops = "dirt" })           -- dug grass gives dirt
```

**Hooks:**
- <a id="fn-hooks-get_dig_time"></a>`get_dig_time(block, item)` returns seconds, to replace the rule.
- <a id="fn-hooks-on_dig_block"></a>`on_dig_block(x, y, z, block, item)` returns true if you handled the drops (random drops, XP...).
- <a id="fn-hooks-on_player_click"></a>`on_player_click(button)` returns true to use a click before digging or placing.

**Player functions:**
- <a id="fn-engine-get_player_state"></a>`engine.get_player_state()` gives position, velocity, `on_ground`, `sprinting`, `sneaking`, `jumping`, `flying`, and `feet_fluid` / `head_fluid`.
- **Flying (creative):** double-tap Jump to fly. Jump rises, Sneak sinks, Sprint flies faster (21.6 blocks/s instead of 10.9), and landing or double-tapping again stops it. <a id="fn-engine-is_flying"></a><a id="fn-engine-set_flying"></a><a id="fn-engine-set_fly_allowed"></a>`engine.is_flying()`, `engine.set_flying(on)` (false outside creative) and `engine.set_fly_allowed(false)` (no flying, e.g. on a parkour map; `true` allows it again). On a server, only players in creative mode can fly: the server ignores flying from anyone else.
- <a id="fn-engine-set_player_controls"></a>`engine.set_player_controls{ move, jump, sprint, sneak }` blocks keys. Prediction and the server stay in sync.
- <a id="fn-engine-add_player_velocity"></a><a id="fn-engine-set_player_position"></a>`engine.set_player_position(x, y, z)`, `engine.add_player_velocity(...)`.
- <a id="fn-engine-respawn_player"></a>`engine.respawn_player(x, y, z)`. On a server, the server's spawn is used.
- <a id="fn-engine-get_player_position"></a>`engine.get_player_position()` returns x, y, z of the feet (a quicker form of `get_player_state`).

**Game mode and blocks:**
- <a id="fn-engine-is_creative"></a>`engine.is_creative()` says which mode is on (`engine.set_creative(bool)` changes it).
- <a id="fn-engine-get_dig_progress"></a>`engine.get_dig_progress()` returns progress (0..1), x, y, z while a block is being dug in survival, or nil.
- <a id="fn-engine-get_block_def"></a>`engine.get_block_def(name)` returns `{ name, hardness, tool, needs_tool, drops, pick, tool_type, tool_speed, solid, item, placeable, has_sounds }`. `engine.is_placeable(name)` (also on a dedicated server) says whether the name is a block that can be put down (not a tool or other flat item).
- <a id="fn-engine-list_blocks"></a>`engine.list_blocks()` returns the names of every registered block and item.

**Saving and drawing:**
- <a id="fn-engine-get_storage"></a><a id="fn-engine-set_storage"></a>`engine.get_storage(key)` / `set_storage(key, text)` keep text with the world, like Luanti's mod storage.
- <a id="fn-engine-find_texture"></a>`engine.find_texture(name)` returns a picture's full path (or nil) without loading it.
- <a id="fn-hooks-render_hud"></a><a id="fn-hotbar-get_rect"></a><a id="fn-ui-draw_image"></a>`render_hud(W, H)` draws your HUD. `ui.draw_image(path, x, y, w, h [, u0, v0, u1, v1])` draws a picture, and `hotbar.get_rect(W, H)` says where the hotbar is.
- <a id="fn-hooks-render_hud_under"></a>`render_hud_under(W, H)` draws *behind* the hotbar and everything `render_hud` draws: something held up in front of the player (a map, a tablet) that may reach the bottom of the screen. Chain it like `render_hud`.

**Your own inventory screen:**
- <a id="fn-hooks-toggle_main_inventory"></a>`toggle_main_inventory()` returns true when it's now open. While it's open the engine frees the mouse, and Escape closes it.
- <a id="fn-engine-is_inventory_open"></a><a id="fn-hooks-render_inventory"></a>`render_inventory(W, H)` draws it, with all the `ui.*` functions. `engine.is_inventory_open()` says whether it's showing.
- <a id="fn-hooks-handle_inventory_click"></a>Clicks arrive in `handle_inventory_click(mx, my, W, H, button, shift)`.
- <a id="fn-engine-set_inventory_open"></a>`engine.set_inventory_open(bool)` closes it from Lua.
- <a id="fn-hooks-on_hotbar_full"></a>`on_hotbar_full(item, count)` takes items that don't fit in the hotbar.

<a id="fn-survival-inventory-add"></a>The survival mod has a complete one, drawn on the game's inventory picture (`survival_inventory.png`, or `inventory.png` to use your own). It has 8 equipment slots, a 2×2 crafting grid with its output, a bin, 27 storage slots and the hotbar, with click, right-click and shift-click. Other mods can use `survival.inventory.add(item, count)` (returns how many didn't fit), <a id="fn-survival-inventory-get"></a><a id="fn-survival-inventory-set"></a><a id="fn-survival-inventory-clear"></a><a id="fn-survival-inventory-size"></a><a id="fn-survival-inventory-is_open"></a>`get(i)`, `set(i, item, count)`, `clear()`, `size()` and `is_open()`. <a id="fn-survival-inventory-pick"></a>`survival.inventory.pick(item)` puts an item from the inventory in the player's hand, by the pick block rules below (returns false if they don't have it).

<a id="fn-engine-set_dig_crack_texture"></a>**The crack picture:** `engine.set_dig_crack_texture(file [, stages])` takes a vertical strip of squares. Leave out `stages` to count them from the picture. A game's `crack_anylength.png`, Luanti's name for it, is used automatically.

**Operators:** `engine.set_player_operator(name, true|false)` lets a joined player use operator commands until they leave (server side).

**Star size:** `sky.set_stars(density, brightness, size)`: `size` 0.3..2, 1 is normal; `sky.get_stars()` returns all three.

**Which way block icons face:** `engine.set_icon_turn("left"|"right"|degrees)` turns the block icons in the hotbar, inventory and every screen (`"left"`, the default: the block's +Z face on the left). `engine.set_icon_turn(degrees, block)` turns one block further: 180 shows the front of a `rotation = "facing"` block, which is on its -Z side. `engine.get_icon_turn()` gives the degrees. It goes back to `"left"` on leaving a world, so set it when yours loads; to make it a player's choice, keep it with `engine.set_ui_setting`.

**The pause between blocks:** `engine.set_dig_delay(seconds [, instant_seconds])` sets the wait after an ordinary block and after one that breaks at once (both 0.25).

**Cracks elsewhere:** `engine.set_block_crack(key, x, y, z, progress [, seconds])` shows the digging cracks on any block for this player (another player's work, a door being broken down); `progress <= 0` removes it.

**Pick block on an entity:** an entity definition with `on_entity_pick = function(self, player)` is told when pick block is used on it (server side).

**Death screen:** `local screen = require("death_screen")`, then `screen.open{ title, lines, buttons = { { label, action } }, on_close, delay, tint }` draws a full-screen tint, title, lines and buttons for any game.

**Pictures are found by file name, Luanti style.** At startup the engine indexes every `.png` in the game's folder and the mods folders, so `"heart_bg.png"` works wherever that file is: any mod, any subfolder, any capitalisation. A mod's own folder is checked first, so if two mods have a file with the same name, give yours a name only your mod uses (the survival mod's defaults are `survival_*.png`).

**Survival mod API:**
- <a id="fn-survival-damage"></a><a id="fn-survival-feed"></a><a id="fn-survival-heal"></a>`survival.damage(amount, reason)`, `heal`, `feed`
- <a id="fn-survival-register_food"></a>`survival.register_food(item, food, saturation)`
- <a id="fn-survival-on_damage"></a><a id="fn-survival-on_death"></a><a id="fn-survival-on_respawn"></a>`survival.on_damage`, `on_death`, `on_respawn`
- <a id="fn-survival-set_mode"></a><a id="fn-survival-settings"></a>`survival.set_mode`, and `survival.settings` (max health, fall distance, keep inventory, lava damage...)
- <a id="fn-survival-get_hp"></a><a id="fn-survival-get_food"></a><a id="fn-survival-get_air"></a><a id="fn-survival-is_dead"></a><a id="fn-survival-get_mode"></a>`survival.get_hp()`, `get_food()`, `get_air()`, `is_dead()`, `get_mode()`: read the player's state
- <a id="fn-survival-set_armor"></a><a id="fn-survival-get_armor"></a>`survival.set_armor(points)`, `get_armor()`: armour points for an armour mod; each point blocks 4% of damage
- <a id="fn-survival-respawn"></a>`survival.respawn()`: bring the player back at the world's spawn
- <a id="fn-survival-register_craft"></a>`survival.register_craft({ output = "planks", count = 4, recipe = { { "log_oak" } } })`: a crafting recipe (rows of item names; mirrored shapes match too). Recipes up to 2×2 work in the inventory; anything up to 3×3 needs a workbench. Use `type = "shapeless", recipe = { "a", "b" }` for any arrangement. Shift-clicking the output crafts as many as possible.
- <a id="fn-survival-register_workbench"></a>`survival.register_workbench("my_table")`: right-clicking that block opens the 3×3 crafting screen (`survival_workbench.png`, or `workbench_gui.png` to use your own). Craft & Ruin's `workbench` is made from 4 planks. Sneak + right-click with a block in hand places it against the workbench instead.
- <a id="fn-survival-register_equipment"></a><a id="fn-survival-on_equip"></a>`survival.register_equipment("iron_helmet", "head", { armor = 2 })`: which items go in which equipment slot. Slots are `pet`, `head`, `glove_left`, `chest`, `glove_right`, `feet`, `legs` and `backpack`. Armour from everything worn is added up automatically. `survival.on_equip(function(slot, item) end)` runs when something is put on or taken off, and `survival.inventory.get_equipment(slot)` reads a slot.

## 12. Sound

The engine plays sound through OpenAL Soft: 3D positional effects, streamed music, and volume groups that the Settings sliders control. With no sound device, the game simply runs silently.

**Finding sounds:**
- `"my_click"` plays `my_click.ogg` or `my_click.wav` (16-bit) from any mod's folder or its `sounds/` folder, the game's `sounds/`, or `./sounds/`.
- Add `my_click.1.ogg`, `my_click.2.ogg`... and one is picked at random each time, as in Luanti.

<a id="fn-engine-set_footstep_distance"></a>**Block sounds** are played by the engine for you: footsteps every 1.3 blocks walked (`engine.set_footstep_distance(blocks)` changes it; quieter when sneaking), landings, each dig hit, breaking and placing. Other players' building in multiplayer plays too.

<a id="fn-default_sounds-sets"></a>
```lua
engine.register_block("marble", 1, 1, 1, "marble.png", nil, { sounds = {
    footstep = "my_marble_step",                     -- a name, or
    dig      = { name = "my_marble_hit", gain = 0.7, pitch = 1.1 },
    dug      = "my_marble_break",
    place    = "default_place",
} })
engine.override_block("stone", { sounds = default_sounds.sets.stone })   -- change existing blocks
```

If a block has no dig sound its footstep is used, and if it has no dug sound its dig sound is used. The `default_sounds` mod gives every block without sounds a set by material (stone, dirt, wood, sand, leaves), plus water splashes. <a id="fn-default_sounds-material"></a><a id="fn-default_sounds-rules"></a>`default_sounds.material(name)` returns the material it picks for a block name, using the `default_sounds.rules` list (`{ "leaves", "leaves" }`, `{ "sandstone", "stone" }`...), which you can add to. Its sounds are placeholders: replace the files in `mods/default_sounds/sounds/` with your own.

**From Lua:**

| function | |
|---|---|
| <a id="fn-sound-play"></a>`sound.play(name [, { pos = {x,y,z}, gain, pitch, loop, group, max_distance }])` | returns a handle. With `pos` the sound comes from that place and fades out by `max_distance` (default 24 blocks). |
| <a id="fn-sound-fade"></a><a id="fn-sound-set_gain"></a><a id="fn-sound-stop"></a>`sound.stop(h)`, `sound.fade(h, gain, seconds)`, `sound.set_gain(h, gain)`, `sound.set_pitch(h, pitch)`, <a id="fn-sound-set_pitch"></a><a id="fn-sound-set_position"></a>`sound.set_position(h, x, y, z)` | control a playing sound |
| <a id="fn-sound-exists"></a><a id="fn-sound-is_available"></a><a id="fn-sound-is_playing"></a>`sound.is_playing(h)`, `sound.exists(name)`, `sound.is_available()` | |
| <a id="fn-sound-get_music"></a><a id="fn-sound-play_music"></a><a id="fn-sound-stop_music"></a>`sound.play_music(name [, { fade, loop, gain }])`, `sound.stop_music([fade])`, `sound.get_music()` | one streamed track at a time, crossfading |
| <a id="fn-sound-get_volume"></a><a id="fn-sound-set_volume"></a>`sound.set_volume(group, 0..1)`, `sound.get_volume(group)` | groups: `master`, `music`, `effects`, `ambient`, `ui` |

**Weathers** can loop a sound: `weather.register("rain", { ..., sound = "weather_rain", sound_gain = 0.55 })`. It fades with the weather, and is quieter under a roof.

On a dedicated server, `sound.*` does nothing; each player's game plays its own sounds.

## 13. Models

<a id="fn-engine-add_model"></a><a id="fn-engine-load_model"></a><a id="fn-engine-move_model"></a><a id="fn-engine-remove_model"></a><a id="fn-engine-set_model_visible"></a>
```lua
local cow = engine.load_model("cow.bbmodel" [, "cow.png" [, scale]])   -- .bbmodel, .json (Bedrock) or .b3d (Luanti)
local id = engine.add_model(cow, x, y, z [, yaw [, scale]])          -- x, y, z = feet
engine.move_model(id, x, y, z [, yaw])
engine.set_model_visible(id, bool)
engine.set_model_transform(id, { pitch = 30, stretch = { 1, 1, 4 }, glow = true, translucent = true, tint = { 1, 0.4, 1, 0.5 } })
engine.remove_model(id)
```

- **Units:** `yaw` is in degrees; 0 faces +x (east) and 90 faces +z.
- <a id="fn-engine-set_model_transform"></a>**`engine.set_model_transform(id, t)`** - `pitch` tips the model about its own x axis (after the yaw), `stretch` scales its x, y and z separately (on top of `scale`), `glow` draws it at full brightness whatever the light, `translucent` blends it by its texture's alpha (after the solid things), `tint` = `{r, g, b, amount}` mixes a colour into a translucent model. Fields you leave out keep what they are. For a beam from a to b: a model one block long along z, placed at the middle, `yaw = math.deg(math.atan(dx, dz))`, `pitch = math.deg(-math.asin(dy / length))`, `stretch = { 1, 1, length }`.
- **Texture:** for a `.bbmodel`, leave it out to use the picture saved inside the file. Give one to use another (a different skin on the same model): it replaces the file's first picture.
- **One pose per model:** every copy placed with `add_model` shares the loaded model's pose. Load the model again for copies that animate separately.

**Moving bones:**
- <a id="fn-model-get_bone"></a>`model:get_bone(name)` returns a bone, or nil.
- <a id="fn-bone-set_rotation"></a><a id="fn-bone-get_rotation"></a>`bone:set_rotation(x, y, z)` / `bone:get_rotation()`: degrees, relative to the model file's pose. For a Blockbench/Bedrock model these are Blockbench's numbers and behave exactly as Blockbench shows them:
  - an arm or leg at -X swings forward;
  - a knee (lower leg) at +X bends back, and an elbow (lower arm) at -X bends forward;
  - a head or body at +X leans or looks down;
  - the right arm goes out to the side at +Z, the left at -Z.
- <a id="fn-bone-set_position"></a>`bone:set_position(x, y, z)`: an offset from where the model file puts the bone, in the model's own coordinates, so the model's scale applies to it. For a Blockbench/Bedrock `.json` model, 1 is one block (its cubes' pixels are already divided by 16). For a `.b3d` model it's the file's units, shrunk by the model's scale (0.1 by default, so 10 units = 1 block). `model:reset_pose()` sets it back to 0; the file's own positions are never lost.
- <a id="fn-bone-set_visible"></a>`bone:set_visible(false)`: the bone and the bones under it are not drawn, in every view including the first-person arm (`true` shows them again). Use it to keep several shapes in one model and show one, e.g. wide and slim arms. Moving a bone far away is not enough for that: the first-person arm is drawn at rest.
- <a id="fn-model-reset_pose"></a>`model:reset_pose()` puts every bone back to the model file's pose.
- <a id="fn-model-is_loaded"></a>`model:is_loaded()` is false when the file was missing or couldn't be read. `engine.load_model` still returns a model then, which draws nothing, so check this before relying on it. `g_PlayerModel` is the model drawn as the player in third person (F5). If it's nil or not loaded, the console says so once: `[Player] Third person: no player model to draw: ...`.

<a id="bbmodel"></a>**Blockbench files (`.bbmodel`).** The file Blockbench saves (*File > Save Model*) loads as it is, with no exporting. Its pictures and animations come with it:

```lua
local cow = engine.load_model("cow.bbmodel")          -- shapes and pictures
local anims = engine.load_animations("cow.bbmodel")   -- the animations saved in it
```

- **What's read:**
  - cubes, at any angle, with box UV or per-face UV, inflate, mirrored UV and faces turned 90/180/270;
  - groups, which become bones, named as in Blockbench's outliner (two groups with the same name: the second gets `_2`);
  - free-form mesh elements, with triangles and four-sided faces;
  - several pictures per model, each face drawn with its own.
- **What's skipped:** locators and null objects, and faces made see-through in Blockbench (they're not drawn). Cubes outside any group go in a bone called `bb_main`, as Blockbench's export does.
- **Pictures** saved inside the file are read as pictures only: PNG, at most 4096 pixels a side and 8 MB. A picture that isn't inside the file (saved as a link to a file) is looked for by its file name, like any other model picture, so put it in your mod's `textures/` folder. If it can't be found, its faces use the first picture.
- **Animations:**
  - keyframes are `linear`, `catmullrom`, `step` or `bezier` (Blockbench's curves, handles and all);
  - *Loop* loops, *Hold on last frame* and *Play once* stop at the end;
  - the animation's length is the one set in Blockbench;
  - sound, particle and instruction keyframes are skipped.
- **Java block models** made in Blockbench are moved so the middle of the block is where the model stands.
- It looks and moves exactly as the same model does exported as `.geo.json` and `.animation.json`, so you can switch between them.
- `mods/model_showcase` tries all of this: `/models` puts a player model and a test model in front of you, and `/models test` checks the import.

<a id="fn-hooks-on_update"></a><a id="fn-hooks-update_player_animation"></a>Use `on_update(dt)` to move them every frame. The player model is the global `g_PlayerModel`, and the engine calls `update_player_animation(dt, is_moving, pitch)`.

### First-person hand

In first person the engine shows what you're holding at the bottom of the screen. A block is a little cube; an item with an `inventory_image` (and plants) is a flat picture. With an empty hand it shows your arm, taken from the player model (`g_PlayerModel`) or a plain skin-coloured arm if the model has no arm bone. The hand sways as you walk, swings when you dig, place or use something, and dips and comes back up when you switch hotbar slots. The **Main Hand** setting (Settings > Video & Sound) moves it to the left for left-handed players.

- <a id="fn-engine-set_first_person_arm"></a>`engine.set_first_person_arm({ right = "upper_arm_right", left = "upper_arm_left", color = { 224, 176, 140 } })`: which bone of the player model is the arm (it's drawn with everything attached to it, in the model file's pose), and the plain arm's colour. Without this, common names such as `right_arm` and `arm_right` are tried.
- <a id="fn-engine-set_first_person_hand"></a>`engine.set_first_person_hand(false)` hides it, for example for a cutscene.
- <a id="fn-engine-set_third_person_item"></a>In third person (F5), what you're holding shows in the player model's hand and moves with the arm through walking, swings and every other animation. A block is held as a small cube in the fist; an item picture (a tool, a stick) is held by its handle, pointing forward. The hand is the bottom of the model's forearm bone: the first of `lower_arm_right`, `right_hand`, `hand_right`, `forearm_right`, then the arm names `set_first_person_arm` accepts (the left side for left-handed players). `engine.set_third_person_item(false)` hides it. `engine.set_third_person_item(true, "my_right_hand", "my_left_hand")` names the bones of a model whose hands are called something else.
- <a id="fn-engine-swing_hand"></a>`engine.swing_hand()` plays the swing, for example when your mod's item is used.
- <a id="fn-engine-get_swing"></a>`engine.get_swing()` returns how far through the swing you are (0–1), or -1 when you're not swinging. The player mod uses it to swing the model's arm in third person.
- <a id="fn-engine-is_left_handed"></a>`engine.is_left_handed()` returns the player's Main Hand setting.

### Animations

The engine plays **Bedrock / Blockbench animation files** (`.animation.json`): export from Blockbench with *File > Export > Export Bedrock Animations*. It also plays the animations saved in a **`.bbmodel`** (`engine.load_animations("mob.bbmodel")`, see [Blockbench files](#bbmodel)). Put them in your mod's folder or its `models/` folder.

<a id="fn-engine-load_animations"></a><a id="fn-animation-apply"></a><a id="fn-animation-set_loop"></a><a id="fn-animationset-get"></a><a id="fn-animationset-names"></a>
```lua
local anims = engine.load_animations("mob.animation.json")
print(table.concat(anims:names(), ", "))     -- every animation in the file
local walk = anims:get("animation.mob.walk")  -- or the short name "walk", or anims:get() for the first
walk:set_loop(true)                           -- the file's "loop": true does the same

local t = 0
function on_update(dt)
    t = t + dt
    model:reset_pose()                        -- bones back to the model file's pose
    walk:apply(model, t)                      -- pose it at t seconds
    -- walk:apply(model, t, 0.5)              -- half strength: blend with what's there
end
```

- **What's supported:** rotation (degrees), position (pixels, 16 per block) and scale per bone, as a constant or keyframes. Keyframes can be `linear`, `catmullrom` (smooth) or `step`, with `pre`/`post` values (and `bezier`, from a `.bbmodel`).
- **Blending:** call `reset_pose()`, then `apply` each animation with a weight. For example idle at `1 - w` and walk at `w`, raising `w` while moving, gives smooth starts and stops.
- **Molang** (expressions like `"math.sin(query.anim_time * 360) * 20"`) isn't supported yet. Those values count as 0, and the console says so. Use keyframes instead.
- <a id="fn-animation-get_length"></a><a id="fn-animation-is_looping"></a><a id="fn-animation-get_name"></a>`walk:get_length()`, `is_looping()` and `get_name()` tell you about an animation.

**Exactly as in Blockbench.** Bedrock models and animations look in the game just as they do in Blockbench: the same side is the right, and rotations turn the same way. Bedrock files store X mirrored and Blockbench flips it back when it shows them; the engine does the same.

<a id="player-animations"></a>**The Craft & Ruin player** (`mods/player/`) has a model with two joints in every limb, so knees and elbows bend. Its animations are in `models/player.animation.json`:
- **Movement:** `idle` (breathing), `idle_look` (glancing about now and then), `walk`, `sprint`, `sneak`, `sneak_walk`, `jump`, `fall`, `land`, `swim`, `tread_water`, `fly` and `fly_move`.
- **Actions:** `attack` (every swing: digging, hitting, placing), `use`, `eat`, `hurt`, `death`, `wave` and `blink`.
- **Poses:** `sit` (as on a chair or seat), `sit_ground` (on the floor: leaning back on the hands, one knee up) and `sleep` (lying on the back, eyes shut, breathing slowly).

`animations.lua` picks the movement animation from what the player is doing and crossfades from one to the next. Walking and sprinting speed up or slow down with your speed. On top of that it plays the swing, `hurt` when you lose health, `eat` when the survival mod feeds you, `death` while you're dead, `land` after a fall, and a blink every few seconds. The head follows the camera.

<a id="fn-player_anim"></a>Other mods can play any of the actions on the player:
- `player_anim.play("wave")` plays one once;
- `player_anim.play("sit", true)` holds one until `player_anim.stop("sit")`;
- `player_anim.is_playing(name)` and `player_anim.list()` tell you what's playing and what's available.

<a id="fn-player_anim-sit"></a><a id="fn-player_anim-sleep"></a><a id="fn-player_anim-stand"></a>Sitting and sleeping are poses: the whole body takes them, with no walking legs underneath, and they fade in. Only one pose plays at a time.
- `player_anim.sit()` sits on the floor; `player_anim.sit("chair")` sits as on a seat. Put the player on the seat's top yourself.
- `player_anim.sleep()` lies down on the back, centred where the player stands. The head doesn't follow the camera and the eyes stay shut.
- `player_anim.stand()` gets up again. `player_anim.get_pose()` returns `"sit"`, `"sit_ground"`, `"sleep"` or nil.
- Started like this, a pose ends by itself when the player walks, jumps, flies or swims. Pass `true` as the last argument (`player_anim.sleep(true)`, `player_anim.sit("chair", true)`) to keep it until `player_anim.stand()`, for a bed or chair mod that holds the player in place. `player_anim.play("sleep")` also holds the pose.
- Players can type `/sit`, `/sit chair`, `/sleep` (or `/lay`) and `/stand`.

The pose only changes how the model looks in third person (F5). The first-person camera stays at eye height.

For mobs, use `entities` instead ([§13a](#13a-mobs-and-other-entities)). The engine places them, animates each one separately, and shows them to everyone in multiplayer.

## 13a. Mobs and other entities

An **entity** is anything that moves around the world by itself: mobs, and items dropped on the ground. You describe a kind of entity with `entities.register`; the engine moves it (gravity, collisions with blocks, walking, water), draws it, saves it with the world, and lets players hit and right-click it. Your functions decide what it does.

**Who runs them.** Your game in singleplayer and when you host a LAN game; the server on a dedicated server. That's where `on_step`, `on_punch` and the other functions run, and where `entities.spawn` works. Everyone else's game only receives *data* about each entity it can see (its kind, where it is, its animation, its name tag) and draws it. No Lua is ever sent. So register your entities in a mod that **both** the server and the players have: the server needs the behaviour, players need the model. A kind of entity a player's game doesn't know (a server-only mod) is drawn as a plain box of its hitbox's size.

<a id="fn-entities-register"></a>
```lua
entities.register("mymod:goat", {
    -- shape and physics
    hitbox = { 0.9, 1.3 },       -- width (square footprint) and height, in blocks
    health = 10,
    step_height = 0.6,           -- walks up ledges this high (0.6 = slabs, not full blocks)
    auto_jump = true,            -- walking into a 1-block step jumps it
    gravity = true,              -- false: it floats where you put it (set_velocity moves it)
    collides = true,             -- false: passes through blocks
    knockback = true,            -- pushed back when hit
    solid = true,                -- bumps into other mobs and players instead of walking through them
                                 --   (false: passes through, e.g. ghosts or tiny critters)
    despawn = false,             -- true: removed when no player is near, and never saved (monsters)
    -- looks (the games that draw it)
    model = "goat.geo.json",     -- .geo.json (Bedrock / Blockbench) or .b3d, from your mod's models/
    texture = "goat.png",
    animations = "goat.animation.json",
    scale = 1,
    -- when it dies
    drops = { { "mutton", 1, 2 }, { "wool", 0, 1 } },   -- item, fewest, most
    -- what it does (the authority only)
    on_spawn = function(self, saved) end,            -- saved: what on_save returned last time (or nil)
    on_step = function(self, dt) end,                -- every tick while a player is within 128 blocks
    on_punch = function(self, player, item, damage) end,   -- return true: no damage, no knockback
    on_right_click = function(self, player, item) end,
    on_death = function(self, killer) end,           -- return true: it stays alive after all
    on_save = function(self) return "some text" end, -- kept with the world
})
```

Names need a `mymod:` prefix. Names starting with `__` are the engine's (`__item` is a dropped item).

**`self`** is a table that stays the same for the whole life of the entity: put your own fields on it (`self.target = name`). `self.id` and `self.name` (its kind) are set for you. Its functions:

| | |
|---|---|
| <a id="fn-entity-get_pos"></a>`self:get_pos()` / `set_pos(x, y, z)` | its feet, centred |
| <a id="fn-entity-get_velocity"></a>`self:get_velocity()` / `set_velocity(x, y, z)` / `add_velocity(x, y, z)` | blocks per second (set_velocity stops walking) |
| <a id="fn-entity-get_yaw"></a>`self:get_yaw()` / `set_yaw(degrees)` | which way it faces: 0 = +x (east), 90 = +z (south) |
| <a id="fn-entity-go_to"></a>`self:go_to(x, y, z [, speed])` | **finds a way there and follows it** (below). Fine to call every tick; false if there's no way at all |
| <a id="fn-entity-wander"></a>`self:wander([radius [, speed]])` | walks to a random spot it can reach within `radius` (8) blocks, never into water. In water it heads for the nearest land instead. False if nowhere was found |
| <a id="fn-entity-find_land"></a>`self:find_land([radius])` | the nearest dry land it can get to: x, y, z (or nil) |
| <a id="fn-entity-path_state"></a>`self:path_state()` | `"following"` (on its way), `"arrived"`, `"partial"` (got as near as it could), `"stuck"` or `"none"` |
| <a id="fn-entity-can_see"></a>`self:can_see(x, y, z)` / `can_see_player(name)` | a ray from its eyes through the blocks: true if nothing solid is in the way |
| <a id="fn-entity-walk"></a>`self:walk(speed)` / `stop()` | walks straight ahead at `speed` blocks/s (no path), jumping a 1-block step only if its body fits on top; `stop()` also ends a path |
| <a id="fn-entity-is_blocked"></a>`self:is_blocked()` | walked into something it couldn't step or jump over this tick |
| <a id="fn-entity-walk_to"></a>`self:walk_to(x, z [, speed [, near]])` | turns and walks straight towards a point (no path); true once within `near` (1) blocks |
| <a id="fn-entity-look_at"></a>`self:look_at(x, z)` | turns to face a point |
| <a id="fn-entity-set_animation"></a>`self:set_animation(name [, speed [, loop]])` / `get_animation()` | plays an animation from the `animations` file, from its start. The same name again carries on. `loop = false` plays it once and holds the end. |
| <a id="fn-entity-set_nametag"></a>`self:set_nametag(text)` | shown above it ("" = none) |
| <a id="fn-entity-get_health"></a>`self:get_health()` / `set_health(h)` / `get_max_health()` | 0 health = it dies |
| <a id="fn-entity-damage"></a>`self:damage(amount [, attacker])` | hurts it like a hit: red flash, knockback away from the attacker (a player name) |
| <a id="fn-entity-remove"></a>`self:remove()` / `is_alive()` | gone straight away (no drops, no on_death) |
| <a id="fn-entity-is_on_ground"></a>`self:is_on_ground()` / `is_in_water()` | |
| <a id="fn-entity-distance_to"></a>`self:distance_to(x, y, z)` / `nearest_player([max])` | |

Everything else:

| | |
|---|---|
| <a id="fn-entities-spawn"></a>`entities.spawn(name, x, y, z [, data])` | a new one; `data` goes to its `on_spawn`. Returns its `self` (nil on a player's game when joined to a server) |
| <a id="fn-entities-get"></a>`entities.get(id)`, `entities.get_all([name])` | `self` tables |
| <a id="fn-entities-in_radius"></a>`entities.in_radius(x, y, z, r [, name])` | entities within `r` blocks |
| <a id="fn-entities-nearest_player"></a>`entities.nearest_player(x, y, z [, max])` | name, x, y, z, distance (or nil) |
| <a id="fn-entities-get_players"></a>`entities.get_players()` | `{ {name=, x=, y=, z=}, ... }`, everyone in the world |
| <a id="fn-entities-line_of_sight"></a>`entities.line_of_sight(x1, y1, z1, x2, y2, z2)` | true if a straight line between the points passes no solid block |
| <a id="fn-entities-find_path"></a>`entities.find_path(name, x1, y1, z1, x2, y2, z2)` | the route an entity of kind `name` would take: `{ {x=,y=,z=}, ... }` (feet positions), and whether it reaches the end |
| <a id="fn-entities-damage_player"></a>`entities.damage_player(name, amount [, reason, attacker, from])` | hurts a player (their game's survival mod takes it, armour and all). `reason` is shown when they die: `"was slain by a zombie"`. `attacker` (an entity id or player name) and `from` (`{x, y, z}`) say where it came from; a mod can use them, for example to let a shield stop it. |
| <a id="fn-entities-drop_item"></a>`entities.drop_item(item, count, x, y, z)` | an item on the ground that players pick up by walking over it |
| <a id="fn-entities-get_attack_damage"></a>`entities.get_attack_damage(item, player)` | how hard a hit with `item` is: swords 4 + material (stone 5, iron 6, diamond 7), axes 3 + material, a hand 1. Replace the function to change it. |
| <a id="fn-entities-register_spawn"></a>`entities.register_spawn{ ... }` | spawning by itself (below) |

<a id="entity-paths"></a>**Finding the way.** `self:go_to` plans a route over the blocks (A*) for that entity's size, then walks it:
- It goes **around** trees, walls and holes instead of into them.
- It never tries a gap lower than its height: a 1.9-tall zombie won't jump at a 1-block opening.
- It climbs a 1-block step only where there's room to jump and to stand on top.
- It walks off ledges of up to 3 blocks.
- It swims across water only when there's no reasonable way round. Swimming costs a lot more than walking, so it goes around a pond rather than through it. In water it swims along the surface (it doesn't dive) and climbs out onto the bank.
- It never walks into lava or fire.
- The route is straightened where it can, so it doesn't zig-zag along the grid.

If the target can't be reached it goes as near as it can (`"partial"`). If something gets in the way it plans again, and after a couple of tries it gives up (`"stuck"`). Chasing is cheap: calling `go_to` every tick only plans again when the target moves more than a block, and at most about 3 times a second. A search looks at up to 1500 blocks, enough for routes of about 30–40 blocks; further targets get a partial route towards them.

```lua
on_step = function(self, dt)
    local name, px, py, pz = entities.nearest_player(self:get_pos())
    if name and self:can_see(px, py + 1.6, pz) then
        self:go_to(px, py, pz, 2.4)                 -- chase: round obstacles, through doorways
    elseif self:path_state() ~= "following" then
        self:wander(10, 1)                          -- wander somewhere reachable
    end
    self:set_animation(self:path_state() == "following" and "walk" or "idle")
end
```

<a id="entity-water"></a>**In water.** A mob floats with about half its body under the surface (legs down, back and head out) and swims at about half its walking speed. In water shallower than that it just stands on the bottom. Dropped items float on top. A mob that ends up in water (knocked in, or spawned there) and calls `wander` heads for the nearest land first, which is what the cows in the `mobs` mod do.

<a id="entity-spawning"></a>**Game modes and the world.** A mode that is `invisible` (spectator) is left out of `entities.get_players()` / `nearest_player`, has no hand on screen and picks nothing up; one that may not break, place or interact has no hotbar; a `noclip` one always flies; `break`, `drop` and `pickup` are enforced in singleplayer as well as on a server. The Create World screen offers the modes a game lists in `game.conf` (`modes = survival, hardcore, creative`).

<a id="fn-entities-set_sky_darkness"></a>**Storms.** `entities.set_sky_darkness(levels)` (0 to 15, 0 by default) takes light levels off the sky for mob spawning and `engine.get_light_level`: whichever is more, this or the night. A thunderstorm mod sets 10 while it rages and 0 after, on the server or host. It changes no picture (use `sky.set_light` for that).

**How much spawns.** <a id="fn-entities-set_spawning"></a>`entities.set_spawning{ interval = 0.5, attempts = 24, min_distance = 24, max_distance = 64, cap = 40, caps = { monster = 70, creature = 10 } }` sets how hard the spawner tries. A rule with `category = "monster"` counts against that category's cap; rules without one share `cap`. Left alone: every 2 seconds, 3 spots, 24-48 blocks, 40 mobs.

**Spawning by itself.** Every couple of seconds the engine tries a few spots 24–48 blocks from each player, in loaded chunks, and spawns there when all of a rule's conditions hold. There are never more than 40 spawned (`despawn = true`) mobs around one player.

```lua
entities.register_spawn({
    name = "mymod:goat",
    on = { "grass", "stone" },   -- standing on one of these (left out: anything solid)
    min_light = 9, max_light = 15,   -- engine.get_light_level there (monsters: max_light = 7)
    sky = true,                  -- only where the sky is overhead
    when = "day",                -- "day", "night" or "any"
    min_y = 40, max_y = 200,
    chance = 0.3,                -- of spawning when a spot qualifies
    group = { 2, 4 },            -- how many together (or one number)
    max_nearby = 6,              -- not if there are this many of its kind within 48 blocks
})
```

The game rule `doMobSpawning` (`/gamerule doMobSpawning false`) turns natural spawning off. On a dedicated server, which keeps no light data, spawning uses the same light as `engine.get_light_level` there. Under open sky that's sunlight for the time of day; under anything solid it's dark. `sky = true` means nothing solid is overhead. So monsters spawn in caves and under cover, and animals only in the open.

**Where they stop.** An entity more than 128 blocks from every player, or in a chunk that isn't loaded, waits where it is: no physics, no `on_step`. Ones with `despawn = true` are removed when no player is within 128 blocks, or sometimes after 30 seconds with nobody within 32, as monsters usually do. Those are never saved. Everything else is saved with the world (`entities.txt` in its folder) and comes back with `on_spawn(self, saved)`. If a mod isn't loaded, its entities are kept in the file untouched until it is.

<a id="dropped-items"></a>**Dropped items.** Blocks dug in survival pop out as items, and so do mobs' `drops`. They bob and spin, join into stacks, and a player picks them up by walking over them. If your inventory is full they stay on the ground, and they disappear after 5 minutes.

How players drop things:
- **Q** (Settings > Controls, "Drop Item") throws one of what's in your hand the way you're looking. **Ctrl+Q** throws the whole stack. Holding Q keeps dropping.
- In an inventory screen, **clicking outside the window** while holding a stack drops it: left click the whole stack, right click one. This works in both the survival and the creative inventory.
- **When you die**, everything you carried scatters on the ground, unless `keepInventory` is on (Craft & Ruin's survival mod keeps it by default).
- Thrown items can't be picked up for 2 seconds, so you don't catch them straight back.
- You can't pick anything up while dead.

<a id="fn-engine-drop_item"></a>From a mod: `engine.drop_item(item, count [, x, y, z [, vx, vy, vz [, pickup_delay]]])`. Without a position, the item is thrown from the player's eyes like Q does. It works when joined to a server too, where the server makes the item. `entities.drop_item` (the authority only) makes one with a little pop instead.

<a id="fn-hooks-on_player_drop"></a><a id="fn-hooks-can_pick_up_item"></a>Two hooks:
- `on_player_drop(item, count)`: return true to stop a drop, for items that can't be dropped.
- `can_pick_up_item(item, count)`: return false and the player doesn't pick items up. The survival mod uses it while you're dead.

**Players and entities.** Left-click hits the entity you're looking at (within 4.5 blocks), right-click uses it. Nothing is dug or placed behind it. A hit runs `on_punch`; unless that returns true, the engine takes `damage` off its health, knocks it back, makes it flash red, and stops it being hit again for half a second. At 0 health `on_death` runs, its `drops` fall, and it's gone. On a server, hits are checked: the player has to be within reach, and no more than 10 a second.

**Models.** Build them facing north (-z), as Blockbench does for Bedrock entities. They look and move in the game exactly as in Blockbench. Animations are played by name, the full name or the short one (`"walk"` finds `animation.cow.walk`), and each entity runs its own from when you set it. Mobs are lit by the light where they stand: dark in caves and at night, lit by torches.

The example `mobs` mod (`mods/mobs`) is a complete example:
- **Cows** wander on grass, run when hit, and drop beef and leather.
- **Zombies** come out in the dark, chase the nearest player they can see (and where they last saw you), hit for 3, and burn in sunlight.
- **Spawn eggs** are in the creative inventory's Mobs tab.
- **`/summon cow|zombie [count]`** works for operators.

## 14. UI: menus and screens

How BlockSmith UI works, compared with Luanti's formspecs, is explained in [L11](#l11-screens-and-menus-how-blocksmith-ui-works). This section is the complete reference:
- 14.1 sizes and positions
- 14.2 everything you can draw
- 14.3 mouse and keyboard
- 14.4 where UI goes (HUD, in-game screens, menus)
- 14.5 the `ui_kit` library
- 14.6 `ui_kit` windows, drag and drop, and the kit in any screen
- 14.7 patterns and common mistakes

### 14.1 Sizes and positions

- Everything is in **pixels of the window**, measured from the **top-left** corner. `x` goes right, `y` goes down. Your draw functions get `W, H`, the window's size, every frame: always lay out from them, never assume 1920 × 1080.
- **Text `y` is the baseline**: the line the letters sit on. Letters go *up* from it (and `g`, `p`, `y` hang a little below it). To place text by its top, add the capital height: `ui.draw_text(t, x, top + ui.text_height(s), s, ...)`.
- **Text size** is a scale: 1.0 makes capitals about 14 pixels tall. Measure, don't guess: `ui.text_width(text, scale)` and `ui.text_height(scale)` give the exact pixels `ui.draw_text` will use.
- **Scale with the window.** The engine's menus use a whole-number GUI scale so pixel art stays crisp:
  ```lua
  local function gui_scale(W, H) return math.max(1, math.floor(math.min(W / 480, H / 360) * 2) / 2) end
  local S = gui_scale(W, H)          -- 1, 1.5, 2, 2.5 ... ; multiply your sizes by it
  ```
  `ui_kit` does this for you with units.
- **Drawing order is stacking order:** what you draw later is on top. Draw backgrounds first and tooltips last.

### 14.2 Drawing

| function | draws |
|---|---|
| <a id="fn-ui-draw_rect"></a>`ui.draw_rect(x, y, w, h, r, g, b [, a])` | a filled rectangle. Colours are 0..1; `a` is opacity (default 1). A border is a slightly bigger rectangle drawn first. |
| <a id="fn-ui-draw_text"></a>`ui.draw_text(text, x, y, scale, r, g, b [, a])` | text, UTF-8, with Latin-1 accents (é, ü, ñ, ©). `y` is the baseline. The older form `ui.draw_text(text, x, y, r, g, b)` (scale 1) still works. Characters the font doesn't have show as `?`. |
| <a id="fn-ui-text_height"></a><a id="fn-ui-text_width"></a>`ui.text_width(text [, scale])`, `ui.text_height([scale])` | exact width of `text`, and height of capital letters, in pixels |
| [`ui.draw_image(path, x, y, w, h [, u0, v0, u1, v1])`](#fn-ui-draw_image) | a PNG/JPEG picture, stretched to `w × h`. The file is found like block textures (your mod's folder, then `textures/`), or is a path from `remote.fetch`. `u0, v0, u1, v1` (0..1) pick part of it, e.g. one icon from a sheet: `ui.draw_image("icons.png", x, y, 32, 32, 0.25, 0, 0.5, 0.25)` is the second icon of a 4 × 4 sheet. Loaded once, then cached. |
| [`ui.draw_button(x, y, w, h [, state [, danger]])`](#fn-ui-draw_button) | a button using the game's button picture (the same one as the title screen). `state`: `"normal"`, `"hover"`, `"disabled"` or `"selected"` (a lit tab). `danger = true` tints it red, for Delete. Draw the label on top yourself. |
| [`ui.get_button_text_color([hovered])`](#fn-ui-get_button_text_color) | `r, g, b`: the label colour the game chose for its buttons |
| <a id="fn-ui-draw_player_preview"></a>`ui.draw_player_preview(x, y, w, h, yaw [, skin [, opts]])` | the player model in 3D inside that rectangle, turned `yaw` degrees (0 = facing you). `skin`: a file in `skins/` (nil = yours, `""` = the model's own). `opts`: `head_yaw`, `head_pitch` turn the head; `worn = true` dresses it in what you wear (`engine.set_worn`), `worn = { head = "x.png", chest = ..., legs = ..., feet = ... }` in those pictures instead. Returns `false` when the game has no player model. |
| <a id="fn-ui-draw_block_icon"></a>`ui.draw_block_icon(name, x, y, size)` | a block or item as it looks in inventories: a 3D cube, a flat sprite, or the item's picture, chosen automatically |
| <a id="fn-ui-draw_server_icon"></a>`ui.draw_server_icon(address, x, y, size)` | a server's icon (after `engine.ping_server`); `false` if it has none |
| <a id="fn-engine-draw_text"></a>`engine.draw_text(text, x, y)` | old shortcut (white, scale 1); use `ui.draw_text` |

**Shapes.** Colours are 0..1 and `a` (opacity) is optional, as for `ui.draw_rect`. Thickness and radius are pixels.

| function | draws |
|---|---|
| <a id="fn-ui-draw_rect_outline"></a>`ui.draw_rect_outline(x, y, w, h, thickness, r, g, b [, a])` | a rectangle's border only (the border is inside `x, y, w, h`) |
| <a id="fn-ui-draw_rounded_rect"></a>`ui.draw_rounded_rect(x, y, w, h, radius, r, g, b [, a])` | a filled rectangle with round corners |
| <a id="fn-ui-draw_line"></a>`ui.draw_line(x1, y1, x2, y2, thickness, r, g, b [, a])` | a straight line, at any angle |
| <a id="fn-ui-draw_circle"></a>`ui.draw_circle(cx, cy, radius, r, g, b [, a])` | a filled circle around `cx, cy` |
| <a id="fn-ui-draw_ring"></a>`ui.draw_ring(cx, cy, radius, thickness, r, g, b [, a])` | a circle's outline |
| <a id="fn-ui-draw_pie"></a>`ui.draw_pie(cx, cy, radius, from, to, r, g, b [, a])` | a slice of a circle, from `from` to `to` degrees (0 = right, going clockwise). A cooldown or progress dial: `ui.draw_pie(cx, cy, 20, -90, -90 + 360 * done, ...)` |
| <a id="fn-ui-draw_triangle"></a>`ui.draw_triangle(x1, y1, x2, y2, x3, y3, r, g, b [, a])` | a filled triangle (arrows, play buttons) |
| <a id="fn-ui-draw_polygon"></a>`ui.draw_polygon({ x1, y1, x2, y2, ... }, r, g, b [, a])` | a filled convex shape through the points, in order |
| <a id="fn-ui-draw_gradient"></a>`ui.draw_gradient(x, y, w, h, top, bottom [, "horizontal"])` | a rectangle fading from one colour to another. `top` and `bottom` are `{ r, g, b [, a] }`; with `"horizontal"` they're left and right. |

Shapes are collected and sent to the graphics card together, so a screen can draw thousands of them (a pixel-art canvas, a chart) without slowing down. Order is still kept: text, pictures and icons drawn after a shape appear on top of it.

<a id="fn-ui-push_clip"></a><a id="fn-ui-pop_clip"></a>**Clipping: drawing only inside a rectangle.** `ui.push_clip(x, y, w, h)` hides everything drawn outside that rectangle until the matching `ui.pop_clip()`. Clips nest: inside another clip, only the overlap of the two shows. This is how a scrolling list hides the rows that have scrolled out of view, and how a window's contents stay inside the window. Always pair each `push_clip` with a `pop_clip`; anything left over is cleared when your draw function ends.
```lua
ui.push_clip(x, y, w, h)                       -- the list's box
for i, row in ipairs(rows) do
    ui.draw_text(row, x + 4, y + i * 20 - scroll, 1, 1, 1, 1)   -- rows above or below the box don't show
end
ui.pop_clip()
```

**More from `ui.draw_image`.** Instead of the four numbers, the sixth argument can be a table:
```lua
ui.draw_image("compass_needle.png", x, y, 64, 64, {
    rotation = angle,                  -- degrees, around the picture's centre
    tint = { 1, 0.5, 0.5 },            -- multiply its colours (reddish here); { r, g, b, a }
    alpha = 0.8,                       -- opacity
    flip_x = true,                     -- mirror left-right (flip_y: upside down)
    u0 = 0, v0 = 0, u1 = 0.5, v1 = 1,  -- part of the picture, as before
})
```
<a id="fn-ui-get_image_size"></a>`ui.get_image_size(path)` returns the picture's `width, height` in pixels (or `nil` if it can't be loaded), e.g. to keep its shape when you scale it.

**Text with a shadow** (how the engine's menus make text readable over pictures):
```lua
local function text(str, x, top, s, r, g, b)
    local y = top + ui.text_height(s)
    ui.draw_text(str, x + 2, y + 2, s, r * 0.25, g * 0.25, b * 0.25)   -- shadow
    ui.draw_text(str, x, y, s, r, g, b)
end
```

**Centred in a box:**
```lua
local function centred(str, bx, by, bw, bh, s, r, g, b)
    local x = bx + (bw - ui.text_width(str, s)) / 2
    local y = by + (bh + ui.text_height(s)) / 2          -- baseline: half the box, plus half the letters
    ui.draw_text(str, x, y, s, r, g, b)
end
```

**Blocks and items:**
- <a id="fn-ui-get_all_blocks"></a>`ui.get_all_blocks()` returns every block and item meant for the creative inventory, as a list of names.
- <a id="fn-ui-get_block_info"></a>`ui.get_block_info(name)` returns `{ id, name, pattern, has_texture, in_creative, inventory_image, item, tool_type, tool, light, walkable, transparent, mod }`, or `nil`. `mod` is the folder name of the mod that registered it (`""` for the engine's own). `description` is the name players see, and `full_name` is `"mod:name"`, for example `"core_blocks:basalt"`.
- <a id="fn-engine-get_block_description"></a><a id="fn-engine-set_block_name_display"></a>`engine.get_block_description(name)` returns the name players see (`"Oak Log"`, or `""` for no such block). `engine.get_block_def(name)` has `description` and `full_name` too. `engine.set_block_name_display(false)` hides the held item's name above the hotbar.

### 14.3 Mouse and keyboard

- <a id="fn-ui-get_mouse"></a>`ui.get_mouse()` returns `x, y, left_down, right_down`: where the mouse is, in the same pixels as drawing and clicks. Use it for hover effects (`if mx >= x and mx < x + w and ...`) and dragging.
- <a id="fn-ui-get_mouse_pos"></a>`ui.get_mouse_pos()` returns only `x, y`.
- <a id="fn-ui-get_time"></a>`ui.get_time()` gives seconds since the game started, for animations and a blinking text cursor: `math.floor(ui.get_time() * 2) % 2 == 0`.
- <a id="fn-ui-keys"></a>**`ui.keys`** holds the key codes of every key on a keyboard:
  - `A`–`Z` (`ui.keys.M`), and the digits as `ui.keys["0"]`–`ui.keys["9"]`;
  - `F1`–`F25`;
  - `ESCAPE`, `ENTER`, `KP_ENTER`, `BACKSPACE`, `DELETE`, `INSERT`, `TAB`, `SPACE`;
  - `UP`, `DOWN`, `LEFT`, `RIGHT`, `HOME`, `END`, `PAGE_UP`, `PAGE_DOWN`;
  - punctuation: `MINUS`, `EQUAL`, `LEFT_BRACKET`, `RIGHT_BRACKET`, `BACKSLASH`, `SEMICOLON`, `APOSTROPHE`, `COMMA`, `PERIOD`, `SLASH`, `GRAVE_ACCENT` (the key left of 1);
  - modifiers: `LEFT_SHIFT`, `RIGHT_SHIFT`, `LEFT_CONTROL`, `RIGHT_CONTROL`, `LEFT_ALT`, `RIGHT_ALT`, `LEFT_SUPER`, `RIGHT_SUPER` (the Windows / Command key);
  - the number pad: `KP_0`–`KP_9`, `KP_DECIMAL`, `KP_DIVIDE`, `KP_MULTIPLY`, `KP_SUBTRACT`, `KP_ADD`, `KP_EQUAL`;
  - `CAPS_LOCK`, `NUM_LOCK`, `SCROLL_LOCK`, `PRINT_SCREEN`, `PAUSE`, `MENU`.
- **`ui.actions`**: `PRESS`, `RELEASE`, `REPEAT` (sent while a key is held: use it for Backspace and arrows).
- <a id="fn-ui-mods"></a>**`mods`** (in key hooks) is a sum of bits, named in `ui.mods`: `SHIFT` = 1, `CONTROL` = 2, `ALT` = 4, `SUPER` = 8. For example, `mods % 2 == 1` is "Shift held".
- **Typed text** arrives separately from keys, as Unicode characters: for in-game screens in `on_char_input(codepoint)`, and for menus in `handle_<menu>_char(codepoint, char)`. Use `utf8.char(codepoint)` to turn the code into text. **Keys** are for Enter, Backspace, arrows and shortcuts; **characters** are for what the player types (so other keyboard layouts work).

#### Everything that happened this frame

The hooks above are tied to one screen each. These functions work **anywhere**: in any `render_*` function, in `on_update`, on the HUD, in a menu. Each returns what happened since the last frame, so read them once per frame (every call in the same frame returns the same thing).

| function | returns |
|---|---|
| <a id="fn-ui-get_mouse_events"></a>`ui.get_mouse_events()` | a list of `{ button, pressed, released, x, y, clicks, shift, ctrl, alt }`, oldest first. `button` is `"left"`, `"right"` or `"middle"`. `pressed`/`released` say which it was. `clicks` is 2 for a double-click and 3 for a triple-click (presses less than half a second apart, in the same place). `x, y` are where it happened, in drawing pixels. |
| <a id="fn-ui-get_scroll"></a>`ui.get_scroll()` | `dx, dy`: how far the wheel turned (`dy > 0` is up; `dx` is sideways scrolling on a touchpad) |
| <a id="fn-ui-get_typed_text"></a>`ui.get_typed_text()` | everything typed, as a UTF-8 string (`""` if nothing) |
| <a id="fn-ui-get_key_events"></a>`ui.get_key_events()` | a list of `{ key, action, shift, ctrl, alt }`. `action` is `"press"`, `"repeat"` or `"release"`; compare `key` with `ui.keys`. |
| <a id="fn-ui-is_key_down"></a>`ui.is_key_down(key)` | is that key held right now? (`ui.is_key_down(ui.keys.LEFT_SHIFT)`) |
| <a id="fn-ui-is_mouse_down"></a>`ui.is_mouse_down([button])` | is that button held right now? `"left"` (default), `"right"` or `"middle"` |

- Nothing is recorded while chat is open, so a key you watch for (B for a backpack, say) doesn't fire while the player types it in a message.
- `ctrl` is also true for the Command key on a Mac, so Ctrl+C shortcuts work there too.
- Press and release are separate events. That's what drag and drop needs: something is picked up on the press and put down on the release.

```lua
-- Open my map with M, from anywhere in the game
local previous_update = on_update
function on_update(dt, ...)
    for _, k in ipairs(ui.get_key_events()) do
        if k.key == ui.keys.M and k.action == "press" and not engine.is_inventory_open() then open_map() end
    end
    if previous_update then return previous_update(dt, ...) end
end
```

#### The mouse cursor

<a id="fn-ui-set_cursor"></a>`ui.set_cursor(name)` shows a different mouse pointer for this frame: `"hand"` (something clickable), `"text"` (a text box), `"crosshair"`, `"move"`, `"resize_h"` (left-right), `"resize_v"` (up-down), `"resize_nwse"` and `"resize_nesw"` (corners), `"not_allowed"`, or `"arrow"` (the normal one). Call it every frame you want it, usually while the mouse is over something; when nobody asks, the normal arrow comes back by itself. (`ui_kit` sets it for you: a hand over buttons, a text bar over fields, arrows on window edges.)

#### The clipboard

<a id="fn-ui-get_clipboard"></a><a id="fn-ui-set_clipboard"></a>`ui.get_clipboard()` returns the text the player copied, and `ui.set_clipboard(text)` puts text there. To protect players, a mod can only do this **right after the player presses Ctrl+V** (read) or **Ctrl+C / Ctrl+X** (write): a mod can't quietly read passwords the player copied elsewhere, or swap what they're about to paste. At any other time `get_clipboard` returns `nil, reason` and `set_clipboard` returns `false, reason`. Text is limited to 64 KB. So call them when you see the shortcut:
```lua
for _, k in ipairs(ui.get_key_events()) do
    if k.ctrl and k.action == "press" and k.key == ui.keys.V then text = text .. (ui.get_clipboard() or "") end
    if k.ctrl and k.action == "press" and k.key == ui.keys.C then ui.set_clipboard(text) end
end
```
(`ui_kit` text fields already do this.)

### 14.4 Where UI goes

#### The HUD

[`render_hud(W, H)`](#fn-hooks-render_hud) is drawn every frame while playing, under any open screen. It's only drawn, never clicked. Chain it: the survival mod draws hearts and hunger there. See [C11](#c11-a-hud-piece).

#### In-game screens

The engine has **one** in-game screen slot for mods. The survival inventory uses it, and so does every mod's chest, shop or board, so they take turns: each mod chains the hooks below and only acts while its own screen is open.

| hook / function | when | what to do |
|---|---|---|
| [`engine.set_inventory_open(true\|false)`](#fn-engine-set_inventory_open), [`engine.is_inventory_open()`](#fn-engine-is_inventory_open) | you call it | Opens or closes the slot. While open, the mouse is free (no looking around or walking), and the hooks below go to mods. |
| [`render_inventory(W, H)`](#fn-hooks-render_inventory) | every frame while playing | Draw your screen if it's open; otherwise call the previous one. |
| [`handle_inventory_click(mx, my, W, H, button, shift)`](#fn-hooks-handle_inventory_click) | a click while the slot is open | `button` is `"left"` or `"right"`; `shift` is true with Shift held |
| <a id="fn-hooks-handle_inventory_key"></a>`handle_inventory_key(key, action, mods)` → `true` to keep it | every key while the slot is open, **before** E and Escape | Return `true` to stop the engine using it, e.g. while typing in a text box, so E types an "e" instead of closing the screen |
| [`on_char_input(codepoint)`](#fn-hooks-on_char_input) | a typed character | for your text boxes |
| <a id="fn-hooks-handle_inventory_scroll"></a>`handle_inventory_scroll(dy)` | the mouse wheel while the slot is open (instead of changing the hotbar slot) | `dy > 0` is up |
| [`toggle_main_inventory()`](#fn-hooks-toggle_main_inventory) | E (the inventory key) or Escape | If your screen is open, close it and return `false`. Otherwise pass it on: in survival, the survival inventory opens and returns `true`. |

How to open your screen:
- From a block: `on_right_click_block`, as in [C12](#c12-your-own-screen).
- From an item: `engine.register_item_use`.
- From a chat command, or from a key you watch for in `on_update`.

The creative inventory is drawn by `render_creative_inventory` in the game's inventory mod. Mods can add their own tabs to it without replacing it: see [Creative inventory: tabs for your mod](#creative-inventory-tabs-for-your-mod).

#### Menus (replacing the engine's screens)

The title screen's pages and the pause menu are drawn by Lua files in the base mod. Define the same function in your mod (loaded later), and yours is used instead:

| screen | draw | input | opened |
|---|---|---|---|
| <a id="fn-hooks-render_pause_menu"></a><a id="fn-hooks-handle_pause_click"></a>Pause menu (Escape) | `render_pause_menu(W, H)` | `handle_pause_click(mx, my, W, H)` | |
| <a id="fn-hooks-render_settings"></a>Settings | `render_settings(W, H)` | `handle_settings_click(mx, my, W, H)`, `_key(key, action, mods)`, `_char(codepoint, char)`, `_scroll(dy)`, `_mouse(code)` | `on_settings_opened()` |
| <a id="fn-hooks-render_world_select"></a>Singleplayer | `render_world_select(W, H)` | `handle_world_select_click/_key/_char/_scroll` | `on_world_select_opened()` |
| <a id="fn-hooks-render_multiplayer"></a>Multiplayer | `render_multiplayer(W, H)` | `handle_multiplayer_click/_key/_char/_scroll` | `on_multiplayer_opened()` |
| <a id="fn-hooks-render_mods"></a>Mods | `render_mods(W, H)` | `handle_mods_click/_key/_scroll` | `on_mods_opened()` |
| <a id="fn-hooks-render_texture_packs"></a>Texture packs | `render_texture_packs(W, H)` | `handle_texture_packs_click/_key/_scroll` | `on_texture_packs_opened()` |
| <a id="fn-hooks-render_player_list"></a>Player list (hold Tab) | `render_player_list(W, H)` | | |
| <a id="fn-hooks-render_creative_inventory"></a>Creative inventory | `render_creative_inventory(W, H)` | `handle_creative_click/_key/_char/_scroll` | `on_creative_opened()`, `on_creative_closed()` |

- `_key` handlers return `true` when they used the key; Escape then doesn't go back.
- Menus that change the engine's state use `engine.*` functions: `engine.play_world`, `engine.join_server`, `engine.resume`, `engine.quit_to_menu` and so on.
- **A button in the pause menu** doesn't need a replacement: `pause_menu.add_button({ label = "Advancements", action = function() ... end })` adds one above "Options..." (optional `disabled`, `danger`). The list is shared, so a mod can add its button before or after the pause menu file loads. The base mod's Advancements button is added this way.
- The base mod's files (`pause_menu.lua`, `settings_menu.lua`, `world_select.lua`, `multiplayer.lua`, `mods_menu.lua`) are complete, working examples. Copy one to start.

### 14.5 `ui_kit`: forms the easy way

<a id="fn-uikit-form"></a>`local kit = require("ui_kit")` loads the library from `lualib/` (see [Lua modules](#lua-modules-require)). Every mod shares one copy, so forms from different mods never fight over the screen slot.

**Making a form:** `kit.form{ ... }`

| field | |
|---|---|
| `id` | a unique name, e.g. `"mymod:shop"` |
| `width`, `height` | the content area, in units (the title bar and padding are added around it) |
| `title` | optional, shown at the top |
| `draw = function(f, state)` | **required.** Runs every frame while open; draws the widgets. |
| `on_open(state)`, `on_close(state)` | optional. Close happens with E, Escape, `f:close()`, `form:close()`, or leaving the world. |
| `dim` | darken the world behind (default `true`) |
| `padding` | space around the content, in units (default 0.5) |
| `close_on_click_outside` | `true`: a click outside the panel closes it |
| `fullscreen` | `true`: no panel or title; the form is the whole window, for desktops and big maps. Units are then about 1/40 of the window's width (set `unit` for a fixed number of pixels per unit), and `f.w_units`, `f.h_units` tell you how many fit. |

<a id="fn-uikit-open"></a>`form:open(state)` opens it (any other kit form closes first). `state` is your table: draw gets it every frame, so keep typed text and choices in it. `form:close()` closes it, and `form:is_open()` tells you if it's open. `kit.current()` is the open form, if any.

**Widgets** (`f` is the frame; `x, y, w, h` are units from the content's top-left):

| widget | returns |
|---|---|
| <a id="fn-uikit-label"></a>`f:label(x, y, text [, { size, color, w, align }])` | its width. `align` = `"center"` or `"right"` within `w`. `size` is the capital height in units (default 0.42). |
| <a id="fn-uikit-text"></a>`f:text(x, y, w, text [, opts])` | the height used: a paragraph wrapped to `w` (`\n` starts a new line) |
| <a id="fn-uikit-button"></a>`f:button(id, x, y, w, h, label [, { disabled, danger, selected, tooltip }])` | `true` on the frame it's clicked. The label always stays inside the button: if it's too long it's drawn smaller (down to 70%), then cut short with "...", and the full text goes in the tooltip |
| <a id="fn-uikit-button_width"></a>`f:button_width(label [, h])` | how wide a button of height `h` needs to be for `label` (units), to make buttons that fit their text |
| <a id="fn-uikit-text_width"></a>`f:text_width(text [, size])` / `f:fit_text(text, size, max_w)` | text width in units; text and size that fit `max_w` (smaller, then cut with "...") |
| <a id="fn-uikit-field"></a>`f:field(id, x, y, w, h, text [, { placeholder, max_length, password, numeric }])` | `text, submitted`: the current text, and `true` when Enter is pressed in it. Click it to type; Tab moves to the next field; Escape leaves it. |
| <a id="fn-uikit-checkbox"></a>`f:checkbox(id, x, y, label, value)` | the new value |
| <a id="fn-uikit-slider"></a>`f:slider(id, x, y, w, value [, { min, max, step }])` | the new value (click or drag) |
| <a id="fn-uikit-list"></a>`f:list(id, x, y, w, h, items, selected [, { row_height }])` | `selected, clicked, opened`. `items` are strings or `{ text = ..., color = {r,g,b} }`; the wheel scrolls it; `opened` is `true` on a double-click. |
| <a id="fn-uikit-item"></a>`f:item(x, y, size, name [, { count, tooltip, selected, drag, drop, accept, id }])` | `click, dropped`. `click` is `{ button = "left"\|"right", shift, clicks }` on the frame it's clicked, else `nil`. An inventory slot with an item. With `drag` and `drop` the slot can be dragged and dropped on: see [drag and drop](#drag-and-drop). |
| <a id="fn-uikit-image"></a>`f:image(x, y, w, h, path [, u0, v0, u1, v1 or { options }])` | (a picture; the options are those of [`ui.draw_image`](#142-drawing)) |
| `f:rect(x, y, w, h, {r,g,b,a})`, `f:box(x, y, w, h, fill [, border])` | (plain shapes) |
| `f:tooltip(x, y, w, h, text)` | shows `text` by the mouse while it's over that area |
| `f:hovered(x, y, w, h)` | is the mouse over it? |
| <a id="fn-uikit-take_click"></a>`f:take_click(x, y, w, h [, button])` | this frame's click, if it was in that area, nothing on top of it (a window, a menu) and no widget used it yet: `{ x, y, button, shift, ctrl, clicks }`. `button` is `"left"` (default), `"right"`, `"middle"` or `"any"`. For your own widgets. |
| <a id="fn-uikit-take_scroll"></a>`f:take_scroll(x, y, w, h)` | the wheel (`dy`, up is positive) if the mouse is over that area, else 0 |
| `f:px(x, y)`, `f.u` | units to pixels, and pixels per unit, for drawing with `ui.*` yourself |
| `f:close()` | closes the form |

`id`s must be unique within a form: they're how a text field keeps its focus, and how a list keeps its scroll position. (Inside a window or scroll area, ids only need to be unique there.)

Text fields also do **Ctrl+C** (copy all), **Ctrl+X** (cut all) and **Ctrl+V** (paste); `password` fields don't copy.

<a id="fn-uikit-theme"></a>**Restyling:** change `kit.theme` (colours: `panel`, `border`, `title`, `text`, `muted`, `field`, `field_focus`, `focus_border`, `accent`, `row_hover`, `row_selected`, `slot`...) and `kit.text_size`. It changes every kit form, so a game can give all its mods one look.

**A complete example: a shop.**
```lua
local kit = require("ui_kit")
local goods = { { item = "torch", price = 1 }, { item = "planks", price = 2 }, { item = "glass", price = 4 } }

local shop = kit.form{
    id = "shop:main", width = 12, height = 7, title = "General store",
    draw = function(f, state)
        f:label(0, 0, "Coins: " .. state.coins, { color = { 1, 0.85, 0.3 } })
        local names = {}
        for i, g in ipairs(goods) do names[i] = g.item .. "  (" .. g.price .. " coins)" end
        state.pick = f:list("goods", 0, 1, 7, 4.5, names, state.pick)
        state.amount = math.floor(f:slider("amount", 0, 6, 5, state.amount or 1, { min = 1, max = 16, step = 1 }))
        f:label(5.4, 6.1, "x" .. state.amount)

        local g = goods[state.pick or 0]
        if g then
            f:item(8.5, 1, 2.5, g.item, { count = state.amount })
            local cost = g.price * state.amount
            if f:button("buy", 8, 4.5, 4, 1, "Buy (" .. cost .. ")", { disabled = cost > state.coins }) then
                state.coins = state.coins - cost
                engine.give_item(g.item, state.amount)
            end
        end
        if f:button("close", 8, 6, 4, 1, "Close") then f:close() end
    end,
}
-- open it: shop:open({ coins = 20 })
```

### 14.6 `ui_kit` windows, drag and drop, and the kit in any screen

These turn a form into a small desktop: windows you can move, resize, stack, minimize and close; things you can drag from one place to another; areas that scroll; icons; menus. They're built from the same input as everything else, so they work together: a slot inside a window can be dragged to a slot outside it, a click on a window never reaches the button underneath, a menu sits on top of everything.

#### Windows

<a id="fn-uikit-window"></a>`f:window(id, opts, draw)` → `still_open`

```lua
if s.notes_open then
    s.notes_open = f:window("notes", { title = "Notes", x = 4, y = 2, w = 10, h = 7 }, function(wf, win)
        -- wf is a frame inside the window: (0, 0) is the window's top-left, under the title bar.
        -- win.w, win.h: the window's current size (it can be resized); win.focused
        s.text = wf:field("text", 0.3, 0.3, win.w - 0.6, 1, s.text)
        if wf:button("save", 0.3, win.h - 1.3, 3, 1, "Save") then save(s.text) end
    end)
end
```

- Call it every frame for as long as the window should exist, like any widget. It returns `false` on the frame its close button is clicked: stop calling it then (above, `s.notes_open` becomes `false`). A window that isn't called for a frame is gone; call it again and it opens fresh.
- `x, y, w, h` (units) are where it *starts*; after that, the player moves and resizes it, and the kit remembers. `w, h` are the content's size, without the title bar.
- The player can:
  - **move** it by its title bar;
  - **resize** it from the right edge, bottom edge or bottom-right corner;
  - **bring it to the front** by clicking anywhere in it (the front window has a coloured title bar);
  - **maximize** it with the □ button or a double-click on the title, **minimize** it with the _ button, **close** it with ×.
- Anything a widget inside does (a click, typing, the wheel) only happens when that window is the one on top at the mouse.

| option | default | |
|---|---|---|
| `title` | none | the text in the title bar |
| `x`, `y`, `w`, `h` | 1, 1, 8, 6 | where it starts, in units of the form |
| `min_w`, `min_h` | 4, 2 | the smallest size it can be resized to |
| `resizable`, `movable` | `true` | |
| `closable`, `minimizable`, `maximizable` | `true` | which title bar buttons it has |
| `frame` | `true` | `false`: no title bar or border, can't be moved or resized by the player, and doesn't take the focus. For taskbars, docks and panels. |
| `topmost` | `false` | `true`: always above normal windows (taskbars, notifications) |
| `background` | `kit.theme.window` | `{ r, g, b, a }` |

Managing windows from your code (for a taskbar, a "Window" menu, keyboard shortcuts):

| function | |
|---|---|
| <a id="fn-uikit-window_list"></a>`f:window_list()` | the open windows (not frameless ones), each `{ id, title, minimized, focused }`, in a steady order: one button per window in a taskbar |
| <a id="fn-uikit-focus_window"></a>`f:focus_window(id)` | brings it to the front (and back from minimized) |
| `f:minimize_window(id)` | minimizes it |
| <a id="fn-uikit-window_state"></a>`f:window_state(id)` | `{ x, y, w, h, maximized, minimized, focused }`, or `nil` if it isn't open: to save a layout, or to notice what the player did with a window |
| <a id="fn-uikit-maximize_window"></a>`f:maximize_window(id [, false])` | maximizes it (`false`: back to its normal size); works on the frame you open it, too |
| `f:move_window(id, x, y [, w, h])` | moves (and resizes) it |
| <a id="fn-uikit-set_work_area"></a>`f:set_work_area(x, y, w, h)` | where a maximized window goes, e.g. the screen minus the taskbar |

Windows don't go inside windows; inside a window, use a [scroll area](#scroll-areas-icons-and-menus) for a part that scrolls.

#### Drag and drop

Two pieces: something you can pick up, and somewhere you can put it down.

<a id="fn-uikit-draggable"></a>`f:draggable(id, x, y, w, h, payload [, { ghost, button }])` makes an area draggable. `payload` is anything you want to hand over (usually a small table saying *what* is dragged and *where from*). It returns `true` while this thing is being dragged, so you can draw it faded where it was. The drag starts once the mouse has moved a few pixels with the button held, so a plain click is still a click. While dragging, a faded box follows the mouse; `ghost = function(px, py, u) ... end` draws your own instead (pixels; `u` is the unit size).

<a id="fn-uikit-drop_target"></a>`f:drop_target(id, x, y, w, h [, accept])` returns the payload on the frame something is dropped on it, else `nil`. While something is dragged over it, it lights up. `accept(payload)` returning `false` refuses it (a slot that only takes armour, a trash can that takes anything).

<a id="fn-uikit-dragging"></a>`f:dragging()` is the payload being dragged right now, or `nil`: to highlight every place it could go, or to show a trash can only during a drag.

**Inventory slots do both.** `f:item` takes `drag = payload` (the slot can be picked up when it has an item) and `drop = true` (things can be dropped on it), and returns `click, dropped`. A rearrangeable grid is then:
```lua
for i = 1, 27 do
    local slot = { i = i }                                  -- "the thing dragged is slot i"
    local click, dropped = f:item((i - 1) % 9 * 1.1, (i - 1) // 9 * 1.1, 1, items[i] and items[i].name,
                                  { count = items[i] and items[i].count, drag = slot, drop = true, id = "slot" .. i })
    if dropped then items[i], items[dropped.i] = items[dropped.i], items[i] end   -- swap the two slots
end
```
Dropping on the slot it came from gives back its own payload: swapping a slot with itself changes nothing, so the code above needs no special case. Give each slot an `id` when slots can move around on screen. [C20](#c20-a-rearrangeable-inventory-drag-and-drop) is a complete backpack with stacking and Shift+click.

Drag and drop isn't only for items: payloads can be anything. Reorder a list (drop row 5 on row 2), drag files onto a folder icon, drag a card onto a pile, a quest onto a player's name.

#### Scroll areas, icons and menus

<a id="fn-uikit-scroll_area"></a>`f:scroll_area(id, x, y, w, h, content_h, function(sf, offset) ... end)` shows a `w × h` window onto something `content_h` units tall. Draw the whole content with `sf`, from `(0, 0)` at its top; the kit scrolls it (wheel, or dragging the bar on the right), hides what's outside, and only lets clicks reach what's visible. Any widget works inside: buttons, fields, item slots, even drag and drop. Lists and scroll areas inside it get the wheel first when the mouse is over them; the area itself scrolls only when it has more than fits. To make a window's contents scroll when the player makes the window smaller, put them in a scroll area as tall as they need (the `ui_showcase` mod does this for every app).
```lua
f:scroll_area("recipes", 0, 1, 8, 5, #recipes * 1.2, function(sf)
    for i, rec in ipairs(recipes) do
        if sf:button("r" .. i, 0, (i - 1) * 1.2, 7, 1, rec.name) then show(rec) end
    end
end)
```

<a id="fn-uikit-icon"></a>`f:icon(id, x, y, size, picture, label [, { selected, item, draw, tooltip, movable }])` is a desktop-style icon: a picture with a label under it (`draw = function(px, py, size_px)` draws your own picture with shapes instead; with `item = true`, `picture` is a block or item name, drawn as in inventories). It returns what the player did, and second, `{ ctrl, shift }`:
- `"select"`: pressed on it;
- `"open"`: a double-click;
- `"menu"`: a right-click.

With `movable = true` it can also be dragged; its position is yours, so keep `x, y` in your state:
- `"drag", dx, dy, mods`: move it (and the other selected icons) by `dx, dy` units this frame;
- `"drop"`: let go after a drag (snap to a grid, save positions);
- `"click"`: let go *without* dragging (usually: now select only this one).

#### Selecting several things, and moving them together

<a id="fn-uikit-marquee"></a>`f:marquee(id, x, y, w, h [, { windows = true }])` is the box you drag on an empty desktop to select things. Call it **after** the things in that area (icons, buttons…), so a press on one of them goes to it rather than starting a box. While the player drags from empty space, a highlighted box follows the mouse, drawn over everything. It returns `box, done, mods` every frame of the drag:
- `box` is `{ x, y, w, h }` in units, or `nil` when nothing is being selected;
- `done` is `true` on the frame the mouse is let go;
- a press that isn't dragged gives a box of size 0 with `done = true`: "clicked on nothing", usually *clear the selection*.

<a id="fn-uikit-overlaps"></a>`kit.overlaps(box, x, y, w, h)` tells you whether something is inside the box. With `windows = true`, the windows the box touches are selected too.

<a id="fn-uikit-selection"></a>`kit.selection()` is a set to keep your selection in: `sel:has(id)`, `sel:set(id, on)`, `sel:toggle(id)`, `sel:only(id)`, `sel:clear()`, `sel:count()`, `sel:list()`.

<a id="fn-uikit-icon_grid"></a>**Icons that never overlap.** Like a real desktop, `kit.icon_grid` gives every icon a cell of its own. Icons are dragged freely, and when they're let go each one snaps to the nearest *free* cell. Drop an icon on another and it goes to the nearest empty cell instead.
```lua
local grid = state.grid or kit.icon_grid{ cell_w = 3, cell_h = 3 }; state.grid = grid
grid:set_area(0, 0, f.w_units, f.h_units - 2)          -- every frame: where icons may go
for _, id in ipairs(my_apps) do
    if not state.icons[id] then grid:add(state.icons, id) end   -- new: first free cell, down then across
end
grid:keep_in(state.icons, dragging and sel:list())    -- the screen got smaller: move them back in
if dragging then                                       -- outlines where the dragged ones will land
    for id, p in pairs(grid:preview(state.icons, sel:list())) do
        f:rect(p.x - 0.2, p.y - 0.1, 2, 2.5, { 1, 1, 1, 0.08 })
    end
end
-- ...f:icon as below; on "drag" set dragging = true, and on "drop":
grid:arrange(state.icons, sel:list())                  -- each to the nearest free cell
```
The showcase's desktop (`mods/ui_showcase`) works this way.

<a id="fn-uikit-selected_windows"></a>**Windows** can be selected too: with the box above, or by **Ctrl+click on a title bar** (again to unselect). Selected windows get a bright edge. Dragging the title bar of any selected window **moves them all together**; dragging an unselected window moves it alone and lets the selection go. From code: `f:selected_windows()`, `f:select_window(id [, false])`, `f:clear_window_selection()`.

A desktop where icons can be box-selected, Ctrl+clicked and dragged as a group:
```lua
local sel = state.sel or kit.selection(); state.sel = sel
for id, p in pairs(state.icons) do                        -- state.icons[id] = { x =, y = }
    local what, a, b = f:icon(id, p.x, p.y, 1.6, p.picture, p.label, { selected = sel:has(id), movable = true })
    if what == "select" then
        if a.ctrl then sel:toggle(id) elseif not sel:has(id) then sel:only(id) end
    elseif what == "click" and not a.ctrl then sel:only(id)
    elseif what == "drag" then
        if not sel:has(id) then sel:only(id) end
        for _, other in ipairs(sel:list()) do state.icons[other].x = state.icons[other].x + a; state.icons[other].y = state.icons[other].y + b end
    end
end
local box, done, mods = f:marquee("select", 0, 0, f.w_units, f.h_units, { windows = true })
if box then
    if box.w == 0 then if done and not mods.ctrl then sel:clear() end
    else
        if not mods.ctrl then sel:clear() end
        for id, p in pairs(state.icons) do if kit.overlaps(box, p.x, p.y, 1.6, 2.5) then sel:set(id, true) end end
    end
end
```
The `ui_showcase` mod does exactly this, with Ctrl+A to select every icon.

<a id="fn-uikit-popup"></a>**Menus:** `f:open_popup(id, x, y)` opens a menu at `x, y`; then, every frame, `f:popup(id, entries [, { width }])` draws it while it's open and returns the number of the chosen entry (once, and then it closes). `"-"` in `entries` is a separator line. A click anywhere else closes it. Menus are drawn above everything, windows included.
```lua
local what = f:icon("file1", 2, 2, 1.5, "doc.png", "letter.txt")
if what == "menu" then f:open_popup("file_menu", 3.5, 2.5) end            -- right-click: a context menu
local choice = f:popup("file_menu", { "Open", "Rename", "-", "Delete" })
if choice == 4 then delete_file("letter.txt") end
```

#### The kit in any screen: `kit.embed`

Forms use the in-game screen slot. <a id="fn-uikit-embed"></a>`kit.embed{ id, draw [, width, height, unit, state, input] }` puts the same widgets anywhere you draw: the HUD, the creative inventory, the pause menu, the title screen's menus.
```lua
local panel = kit.embed{ id = "mymod:quick_bar", width = 10, height = 1.2, draw = function(f, state)
    for i = 1, 8 do
        local click, dropped = f:item((i - 1) * 1.25, 0, 1.2, favourites[i], { drag = { i = i }, drop = true, id = "fav" .. i })
        if dropped then favourites[i], favourites[dropped.i] = favourites[dropped.i], favourites[i] end
        if click then hotbar.set_slot(hotbar.get_active_slot(), favourites[i]) end
    end
end }

local previous = render_creative_inventory
function render_creative_inventory(W, H, ...)
    if previous then previous(W, H, ...) end
    panel:draw(W / 2 - 300, H - 90, 600, 72)     -- pixels: where it goes in this screen
end
```
- `embed:draw(x, y, w, h)` draws it in that pixel rectangle. With `width` and `height` (units), the unit size is fitted to the rectangle; without them, `unit` is the pixels per unit (default 32).
- It reads the mouse and keyboard itself (the new [frame input](#everything-that-happened-this-frame)), so it needs no click hooks. The screen's own `handle_*_click` still gets the click too, so don't put your panel over its buttons.
- While a kit form is open, embeds ignore input (the form is on top).
- `input = false` makes it draw-only: use that on the HUD while the mouse is captured for looking around.
- Windows, drag and drop, scroll areas and menus all work inside embeds.
- `embed:is_typing()` says whether one of its text fields has focus; the screen around it should then leave keys alone (return `true` from its key handler). `embed:stop_typing()` leaves the field.

#### On older engines

The shapes, clipping, cursors and frame input in §14.2 and §14.3 need an engine built with this version's `Inventory.cpp`, `main.cpp` and `UiDraw.h`. On an older build, `ui_kit` fills in what's missing so mods still run: shapes are drawn from rectangles (blockier), there's no clipping, and kit pages in other screens get their clicks from `ui.get_mouse`. The console then says *"This engine is older than ui_kit"*. `kit.full_engine` is `true` when the engine has everything. If you see `attempt to call a nil value (field 'draw_gradient')` or similar from a mod that doesn't use `ui_kit`, rebuild the engine.

#### See it all working

The **`ui_showcase`** mod (`mods/ui_showcase/init.lua`) uses every part of the kit, and is written to be read and copied from. To open it in game:
- type `/uikit`, or press **F7** (anywhere, even with the creative inventory open);
- hold the **UI Kit Remote** item and right-click;
- right-click a **Showcase Laptop** block;
- or use the buttons on the **UI Kit** tab of the creative inventory, which also hands out the remote and the laptop.

It opens a desktop with a **Tour** window: a checklist of everything to try with the windows (move, resize, maximize, minimize and restore from the taskbar, bring to front, close), the desktop icons and menus, drag and drop, scrolling and typing. Each item ticks itself off as you do it, and **Open every app** lays all the apps out side by side. The apps:
- **Widgets**: buttons, checkboxes, sliders, text and password fields, lists, tooltips, text that wraps as you resize the window;
- **Inventory**: drag and drop between a chest and your real hotbar, with stacking, splitting, Shift+click and a trash can;
- **Shapes**: the engine's drawing, animated: circles, pies, lines, polygons, gradients, rotating and tinted pictures, clipping;
- **Scrolling**: a scroll area of widgets;
- **Notes**: copy and paste.

F7 or Escape closes it. It also adds two tabs to the creative inventory ([how](#creative-inventory-tabs-for-your-mod)).

### 14.7 Patterns and mistakes

- **One layout function for drawing and clicks.** Compute every rectangle in one function of `(W, H)`, and call it from `render_*` and `handle_*_click`. Duplicated numbers drift apart, and buttons stop working where they're drawn. (`ui_kit` avoids this: each widget draws and checks clicks in the same call.)
- **Text too high or too low?** `ui.draw_text`'s `y` is the baseline. Add `ui.text_height(scale)` to a top position.
- **Hover:** `local mx, my = ui.get_mouse()`, then `mx >= x and mx < x + w and my >= y and my < y + h`. Draw the hover look in the same frame.
- **Scrolling a list by hand:** keep `first` (the top row). `handle_inventory_scroll(dy)` does `first = first - dy`, clamped to `0 .. #items - visible`; draw rows `first + 1` to `first + visible`. A click on row `r` (counting from the top) is item `first + r`.
- <a id="fn-textedit"></a>**Typing by hand:** use `lualib/textedit.lua` for the caret, as the game's own menus do. `local te = require("textedit")`, give each box an id, and:
  - `te.focus(id, text, click_x, scale)`: on a click (the caret goes where you click; `click_x` is pixels from where the text starts), or `te.focus(id, text)` for the end.
  - `text = te.insert(id, text, utf8.char(cp), max_chars)` in `on_char_input`.
  - `text = te.key(id, text, key, action, mods)` in your key hook. It handles Left/Right, Home/End, Backspace/Delete, and with Ctrl whole words. Return `true` from the hook while the box has focus, so E and other letters don't close the screen.
  - `shown, caret_x = te.view(id, text, box_width, scale [, "*"])` when drawing: the part of the text that fits, scrolled to keep the caret in view (`"*"` for passwords). Draw `shown`, then `te.draw_caret(id, text_x + caret_x, top, height, r, g, b)`.
  - `te.reset(id)` when the box is opened for new text.
  `ui_kit` fields do all of this already.
- **Tabs:** keep `state.tab`, draw tab buttons with `ui.draw_button(..., state.tab == "x" and "selected" or "normal")`, and draw only the chosen tab's content.
- **Don't do slow work while drawing.** Draw functions run 60 times a second. Build lists (sorting, filtering, reading storage) when something changes, not every frame.
- **Close your screen when it no longer applies:** for example, when the player walks away from the block (check the distance in `on_update`), or dies.
- **Screens are your player's own.** Drawing happens in each player's game; on a server, a shop must ask the server to do the actual change (give items, take coins) through server-side code such as a chat command or block events, or players could cheat.

### 14.8 HUD pieces from the server (`hud`)

<a id="fn-hud"></a>The `hud` library (`mods/base/hud.lua`, part of every game) shows **pieces** on players' screens: timers, scoreboards, titles, boss bars, a line above the hotbar, text and pictures. The server (or your game, in singleplayer and when hosting) decides; each player's game draws. Players don't need a mod of their own. Only data travels (text, numbers, colours, picture names); nothing a server sends is ever run. A recipe: [C22](#c22-a-minigame-hud-timers-scoreboards-and-titles).

**Showing pieces** (where the world is: the server, singleplayer, the host). `who` is a player's name, a list of names, or `"*"` (everyone, now and players who join later). Each returns `true` when shown; on a player's game joined to someone else's server they return `false` (that server decides).

| function | shows |
|---|---|
| <a id="fn-hud-timer"></a>`hud.timer(who, id, seconds [, opts])` | a countdown (`opts.direction = "up"` counts up). `opts`: `label`, `position` (`"top"`), `color`, `warn_at` (10: red and blinking from then), `format` (`"clock"` 1:05, `"seconds"` 65s), `hide_when_done` (seconds to stay at 0:00 before going), `on_done(id)` (runs on the server at 0) |
| <a id="fn-hud-sidebar"></a>`hud.sidebar(who, title, lines [, opts])` | a scoreboard. `lines`: `{ "text", ... }` or `{ { "Alex", 3 }, ... }` (the value on the right; a third entry is that row's colour). `opts`: `sort` (`"desc"` / `"asc"` by the value), `max_lines` (15), `id` (`"sidebar"`), `position` (`"right"`) |
| <a id="fn-hud-title"></a>`hud.title(who, text [, subtitle [, opts]])` | a big title in the middle that fades in and out. `opts`: `duration` (3 s), `fade_in` (0.25), `fade_out` (0.6), `color`, `sub_color`, `id` (`"title"`) |
| <a id="fn-hud-bossbar"></a>`hud.bossbar(who, id, text, progress [, color [, opts]])` | a bar across the top; `progress` 0..1. Change it with `hud.update(who, id, { progress = 0.4 })` |
| <a id="fn-hud-actionbar"></a>`hud.actionbar(who, text [, seconds [, opts]])` | one line above the hotbar for a moment (2.5 s) |
| <a id="fn-hud-text"></a>`hud.text(who, id, text [, opts])` | text, `\n` for more lines. `opts`: `position` (`"top_left"`), `color`, `scale`, `background` (`false`: none) |
| <a id="fn-hud-image"></a>`hud.image(who, id, picture [, opts])` | a picture players' games have (from a mod they also have). `opts`: `width`, `height` (48), `position` |
| <a id="fn-hud-show"></a>`hud.show(who, id, piece)` | any piece: `piece.type` is a kind above (`"timer"`, `"sidebar"`, `"title"`, `"bar"`, `"actionbar"`, `"text"`, `"image"`) or one a mod registered, with that kind's fields |
| <a id="fn-hud-update"></a>`hud.update(who, id, changes)` | changes only those fields of a piece already shown |
| <a id="fn-hud-hide"></a>`hud.hide(who, id)`, `hud.clear(who)` | removes one piece, or every piece shown to them |
| <a id="fn-hud-shown"></a>`hud.shown(who, id)` | a copy of a piece the server is showing (for `"*"` or one player), or `nil` |

**Every piece also takes:** `position`, `order` (a number: pieces at one position stack in this order), `duration` (seconds, then it goes), `fade_in` / `fade_out`, `scale`, `color`.

<a id="fn-hud-positions"></a>**Positions:** `"top"`, `"top_left"`, `"top_right"`, `"left"`, `"right"`, `"center"`, `"bottom"` (above the hotbar), `"bottom_left"`, `"bottom_right"`, or `{ x = 0..1, y = 0..1 }`, a point on the window the piece is centred on. Pieces at the same position stack instead of overlapping. **Colours** are `"#rrggbb"` or `{ r, g, b }` (0..1 or 0..255).

**In a player's own game** (client mods, or a mod's own HUD in singleplayer):

| function | |
|---|---|
| <a id="fn-hud-show_here"></a>`hud.show_here(id, piece)`, `hud.update_here(id, changes)`, `hud.hide_here(id)` | pieces only in this game. They stay when you leave a server; the server's go. |
| <a id="fn-hud-get"></a>`hud.get(id)`, `hud.list()` | what's on screen now (pieces from the server and your own) |
| <a id="fn-hud-set_visible"></a>`hud.set_visible(on)`, `hud.is_visible()` | hide every piece in this game, e.g. for a screenshot mode. F1 hides them too, with the rest of the HUD. |

**Making it your own.** Each kind of piece is drawn by two functions: `size(piece, ctx)` returns its width and height in pixels, and `draw(piece, x, y, w, h, ctx)` draws it. `ctx` has `W`, `H` (the window), `time`, `alpha` (0..1 while fading) and `align` (`"left"`, `"center"` or `"right"`, from its position). <a id="fn-hud-register_type"></a>`hud.register_type(name, { size = ..., draw = ... })` adds a kind, or replaces how a built-in one looks:

```lua
-- a client mod (or a game's mod): timers as a ring that empties
hud.register_type("timer", {
    size = function(p, ctx) return 64, 64 end,
    draw = function(p, x, y, w, h, ctx)
        local left = p.seconds - (ctx.time - p._got)            -- (p._got: when it arrived)
        local done = math.max(0, math.min(1, left / (p.total or p.seconds)))
        ui.draw_circle(x + 32, y + 32, 30, 0, 0, 0, 0.5 * ctx.alpha)
        ui.draw_pie(x + 32, y + 32, 28, -90, -90 + 360 * done, 1, 0.8, 0.3, ctx.alpha)
        hud.draw_text(hud.format_time(math.max(0, left)), x + 14, y + 26, 0.4, 1, 1, 1, ctx.alpha)
    end,
})
```

A new kind travels the same way: the server shows `hud.show("*", "flag", { type = "ctf_flag", team = "red", carried = true })`, and a mod both the server and its players have registers `"ctf_flag"`. A player's game that doesn't know a kind draws nothing for it.

- <a id="fn-hud-style"></a>`hud.style`: colours and sizes every built-in piece uses: `scale`, `padding`, `gap`, `margin`, `radius`, `background`, `text`, `dim`, `accent`, `warning`, `bar`, `bar_back`. Change them from any mod: `hud.style.accent = { 0.4, 0.8, 1 }`.
- Helpers for your own kinds: `hud.draw_text(text, x, top, scale, r, g, b, a)` (by its top, not its baseline), `hud.panel(x, y, w, h, alpha)` (the usual dark box), `hud.color(c [, fallback])` (`r, g, b, a`), `hud.format_time(seconds [, format])`.
- <a id="fn-hud-encode"></a>`hud.encode(value)` / `hud.decode(text)`: the text format pieces travel in (strings, numbers, booleans and tables of them). Useful for your own [mod messages](#mod-messages-between-the-server-and-players-games). `decode` returns `nil` for anything damaged or too big, and never runs anything.

## 15. Hotbar

Slots are numbered from 1:
- <a id="fn-hotbar-get_slot"></a><a id="fn-hotbar-set_slot"></a>`hotbar.get_slot(i)` returns name, count. `hotbar.set_slot(i, name [, count])` sets a slot.
- <a id="fn-hotbar-get_active_slot"></a><a id="fn-hotbar-set_active_slot"></a>`hotbar.get_active_slot()` / `set_active_slot(i)`
- <a id="fn-hotbar-get_size"></a><a id="fn-hotbar-get_slot_count"></a><a id="fn-hotbar-set_position"></a><a id="fn-hotbar-set_size"></a><a id="fn-hotbar-set_slot_size"></a>`hotbar.get_slot_count()` (same as `get_size()`), `set_size(n)`, `set_slot_size(px)`, `set_position(x, y)`
- <a id="fn-hotbar-get_slot_block"></a>`hotbar.get_slot_block(i)` returns just the name in a slot ("air" if empty)
- <a id="fn-hotbar-set_selected_texture"></a><a id="fn-hotbar-set_texture"></a><a id="fn-hotbar-set_texture_scale"></a>`hotbar.set_texture(path)`, `set_selected_texture(path)`, `set_texture_scale(s)`
- <a id="fn-hotbar-is_creative_open"></a><a id="fn-hotbar-toggle_creative"></a><a id="fn-hotbar-set_creative_open"></a>`hotbar.is_creative_open()`, `toggle_creative()`, `set_creative_open(true|false)`: whether the creative inventory is open, and opening or closing it (the mouse is freed while it's open, as with the inventory key)

### Pick block

Press the **middle mouse button** on a block to put it in your hand. Players can move it to another key or mouse button in Settings > Controls (**Pick Block**).

- **Creative:** if the block is in the hotbar, that slot is selected. If not, it goes into the selected slot when that's empty, else the next empty slot (which is then selected), else it replaces what's in the selected slot.
- **Survival** (the survival mod): if the block is in the hotbar, that slot is selected. If it's in your inventory, it moves into the hotbar the same way, and whatever it replaces goes back into the inventory. If you don't have one, nothing happens.
- **What you get:** the block itself, or the item its `pick` property names. Craft & Ruin's crops pick wheat seeds, and farmland picks dirt.

<a id="fn-hooks-on_pick_block"></a>Mods can change what happens with the `on_pick_block(x, y, z, item, meta, block)` hook. `item` is what would be picked, and `block` is the block that's actually there. Return `true` when your mod has handled it; return `false` to let the engine's creative behaviour run. Chain it like any hook:

```lua
-- Pick block on a painting gives the painting item, with its picture kept in the item's name
local previous = on_pick_block
function on_pick_block(x, y, z, item, meta, block, ...)
    if block == "painting" and engine.is_creative() then
        engine.give_item("painting_" .. (meta % 16))
        return true
    end
    if previous then return previous(x, y, z, item, meta, block, ...) end
    return false
end
```

For the common case, a block that picks as a different item, set `pick = "..."` in `register_block` instead. No hook is needed.

## 16. Hooks the engine calls

<!-- NEW:POINTER 16-hooks-the-engine-calls -->
> **Newer way:** Nearly every hook on this page has an event with named values, in `events.on(name, fn)`. The old hooks keep working and are called first. See [N3. Events](#n3-events) for the list.
<!-- /NEW:POINTER 16-hooks-the-engine-calls -->

Define any of these as globals. Only the ones you need. If another mod may already define one, keep a reference to the old function and call it. [Hooks, and why you must chain them](#l3-hooks-and-why-you-must-chain-them) explains how.

| hook | when |
|---|---|
| `set_world_seed(seed)`, `generate_chunk(chunk, cx, cz)` | world generation (section 5) |
| `on_update(dt)` | every frame |
| `on_chat_command(text, player, is_operator, reply)` → bool | a `/command` (same arguments in the game and on servers) |
| <a id="fn-hooks-on_shared_changed"></a>`on_shared_changed(key, value)` | a shared value changed (section 17) |
| `on_right_click_block(x, y, z, block, item, sneaking, repeat)` → bool | right-click on a block |
| `on_block_broken(x, y, z, block, meta, player)` | a player broke a block |
| `on_block_placed(x, y, z, block, player)` | a player placed a block |
| `can_edit_block(player, x, y, z, old_block, new_block, old_meta, new_meta)` → `false[, reason]` | before a player's change (block or metadata) on a server or LAN game: refuse it (section 17) |
| `on_player_join(name, info)`, `on_player_leave(name, x, y, z)` | players joining and leaving (section 17) |
| `on_player_chat(name, text)` → `false` or new text | a chat line before everyone sees it (section 17) |
| `on_server_start()`, `on_server_stop()` | the server starts or stops (section 17) |
| `on_pick_block(x, y, z, item, meta, block)` → bool | pick block (middle mouse); see [Pick block](#pick-block) |
| `on_use_hoe(...)`, `on_use_scythe(...)` | tool use: return true if used ([farming](#farming)) |
| `update_player_animation(dt, moving, pitch)` | every frame in game |
| `get_water_color(x, z)` | underwater colour |
| <a id="fn-hooks-on_char_input"></a><a id="fn-hooks-on_scroll_input"></a>`on_char_input(codepoint)`, `on_scroll_input(dx, dy)` | text and mouse wheel |
| `toggle_main_inventory()`, `handle_inventory_click(...)`, `render_inventory(W, H)` | your own inventory |
| `render_*` / `handle_*` / `on_*_opened` | screens (section 14) |

`lua_api.txt` lists them all and marks the ones your loaded mods define.

## 17. Multiplayer and servers

This chapter has two halves:

- **Running a server** ([17a](#17a-running-a-server) to [17f](#17f-logs-diagnostics-and-updates)): for whoever owns a server. Setting it up, the settings, everyday moderation, reports, and keeping it healthy. No Lua needed.
- **Mods on a server** ([17g](#17g-mods-on-a-server)): for mod authors. What runs where, server events and functions, and the limits mods run under.

A world can be played three ways, and mods run the same in all of them: **singleplayer**; **a LAN game** (open a world, press Esc, click Host Game; people on your network see it under Multiplayer > Local Network); and **the dedicated server**, `BlockSmithServer`, a program of its own with no window, for a server that stays up.

### 17a. Running a server

**Quick start.**

1. Put `BlockSmithServer` (`BlockSmithServer.exe` on Windows) next to the game's `games/` and `mods/` folders. It's built with the game, or on its own with `cmake --build build --config Release --target BlockSmithServer`.
2. Run `BlockSmithServer --setup` and answer the questions (name, game, world, port, max players...). Or just start it: it writes a `server.conf` with the defaults, which you can edit.
3. Start it: `BlockSmithServer`. It says `'My Server' is listening on port 30000`, and anything you type in its window is a [server command](#17c-server-commands) (no `/` needed).
4. Join from the game: Multiplayer > + Add Server, with the address (`localhost` on the same PC; otherwise its IP, plus `:port` if it isn't 30000). Players outside your network need port 30000 (UDP) forwarded on the router.
5. Make yourself the boss: type `op <your name>` in the server window. From then on you can use every command in chat too, with `/` in front.

**Encrypted connections.** Gameplay and login packets use authenticated encryption. On a player's first connection, the game shows the server's fingerprint and asks before trusting it. Compare it with the server owner through a trusted channel before accepting; after acceptance the key is pinned for that address, and a different key is rejected. The dedicated server prints its fingerprint at startup; a game hosting a LAN world shows it in the pause menu. Keep the server's `server_identity.key` (or the host's `host_server_identity.key`) private and backed up. Replacing that key changes the fingerprint, so players must verify the new one and remove the old `server_key.<address>` pin from their local `settings.txt` before they can accept it.

Command-line options: `--setup`, `--config <file>` (another settings file), `--game <folder>`, `--world <name>`, `--port <number>` (these three override `server.conf` for one run), `--list-games`, `--version`.

**The server's files**, all next to `server.conf` unless it says otherwise. Most are plain text you can read and edit with any editor (edit lists while the server is stopped, or type `reload` after). The encryption key is private: do not share or edit it.

| file | what's in it | changed by |
|---|---|---|
| `server.conf` | all the settings (below) | you; `motd`, `name`, `setworldspawn` |
| `server_identity.key` | private signing key for encrypted multiplayer; keep it private and backed up | created once by the server |
| `ops.txt` | operators, `Name \| level` | `op`, `deop` |
| `whitelist.txt` | who may join while `whitelist = true` | `whitelist add/remove` |
| `banned.txt`, `banned-ips.txt` | banned names and addresses, with the reason | `ban`, `unban`, `ban-ip`, `pardon-ip` |
| `accounts.txt` | names protected by a player's password (only a hash) | players joining with a password; `password reset` |
| `gamemodes.txt` | players given another game mode | `gamemode` |
| `reports.txt` | player reports ([17d](#17d-player-reports)) | `/report`, `reports close/reopen/delete` |
| `server_icon.png` | the icon in the server list (64×64 PNG, up to 64 KB) | you |
| `logs/latest.log` | everything the server printed, with times; older logs and `crash-*.txt` beside it | the server |
| `saves/<world>/` | the world: chunks, `players/`, `gamerules.txt`, `spawnpoints.txt`, `mod_storage.txt` | the server |

**Settings** (`server.conf`, `key = value`, `#` starts a comment). Change them while it runs by editing the file and typing `reload`; `game`, `world`, `seed` and `port` need a restart.

| setting | default | |
|---|---|---|
| **In the server list** | | |
| `name` | BlockSmith Server | the server's name |
| `motd` | (a gold title) | the description under it: `{gold}`, `{red}`, `{#ff8800}`... colours, `{b}bold{/b}`, `{n}` second line. Also the `motd <text>` command |
| `icon` | server_icon.png | the icon file |
| **What runs** | | |
| `game` | craft_and_ruin | the game (a folder in `games/`; `games` lists them). Players need it too |
| `world` | world | the world folder in `saves/` (made if it doesn't exist) |
| `seed` | (random) | the seed for a new world |
| `port` | 30000 | the UDP port |
| `disabled_mods` | | mods not to load (comma separated); players need the same mods as the server |
| **Players** | | |
| `max_players` | 50 | the most players at once (1 to 4000; a game hosting from its pause menu: up to 200) |
| `view_distance` | 8 | how far players may see, in chunks (2 to 10); lower is less work |
| `spawn` | 8 8 | where new players appear (x z) |
| `welcome` | (a gold welcome) | said to each player who joins; `{player}` is their name |
| `gamemode` | survival | survival or creative, for everyone not given another |
| `whitelist` | false | only `whitelist.txt` may join |
| `require_password` | false | players must set a password (Settings > Player) to join. Recommended for public servers |
| `spawn_protection` | 16 | blocks around spawn only operators may change (0 = off; off while there are no operators) |
| `op_level` | 4 | the level `op <name>` gives when no level is said ([levels](#17c-server-commands)) |
| **Players' client mods** | | |
| `client_mods` | true | may players run their own client mods here ([§20](#20-client-mods)) |
| `client_mods_chat` | false | may those send chat and commands for the player |
| `client_mods_players` | true | may they see other players' names and positions |
| `client_mods_block_range` | 64 | how far from the player they may read blocks (0 = any distance) |
| **Performance and time** | | |
| `tick_rate` | 30 | updates a second (20 to 60) |
| `generator_threads` | 0 | threads making new terrain (0 = CPU cores - 1) |
| `autosave_seconds` | 60 | |
| `day_length` | 20 | minutes in a whole day |
| `lua_time_limit` | 5 | seconds one mod event may run before it's stopped (0 = no limit) |
| **Online content and updates** | | |
| `remote_content` | true | may mods download data (never code) ([§21](#21-online-content)) |
| `remote_domains` | | sites approved besides GitHub |
| `update_check` | true | look for a newer BlockSmith ([17f](#17f-logs-diagnostics-and-updates)) |
| `update_url` | (the BlockSmith repo) | where its version file is |

### 17b. Everyday moderation

What you'll do most, and the command for it. Type them in the server window, or in chat with `/` in front as an operator.

| to... | type |
|---|---|
| make someone an operator (or limit what they may do) | `op Alex`, `op Alex 3` (levels below); `deop Alex` |
| see who's online | `list` |
| warn someone privately | `msg Alex please stop` |
| send someone away / keep them away | `kick Alex spamming`; `ban Alex griefing`, `unban Alex`; `ban-ip Alex` |
| only let friends in | `whitelist on`, `whitelist add Alex`, `whitelist list` |
| read and handle player reports | `reports`, `reports show 3`, `reports close 3 warned them` ([17d](#17d-player-reports)) |
| change someone's game mode | `gamemode creative Alex` |
| bring someone to you, or go to them | `tp Alex @s`, `tp Alex` |
| fix someone's inventory or rescue them | `give Alex torch 16`, `clear Alex`, `kill Alex` |
| set the time or the rules | `time set day`, `gamerule keepInventory true` |
| move the spawn | `setworldspawn` (where you stand) |
| change the description in the list | `motd {gold}Season 2 is live!` |
| someone forgot their password | `password reset Alex` |
| save, reload the lists, stop | `save`, `reload`, `stop` |
| is everything all right? | `tps`, `diag` |

**Protecting the spawn.** `spawn_protection = 16` (the default): blocks within 16 of the spawn can only be changed by operators (level 1 or more). It only works once there's an operator.

**Protecting names.** A player who joins with a password (Settings > Player) owns that name on your server: nobody can use it without the password. `require_password = true` makes everyone do it. Passwords never leave the player's PC: the server keeps a per-server proof, not the password.

### 17c. Server commands

Commands are typed in the server console (no slash), or in chat by players with `/` in front.

**Who may use what: operator levels.** `op <name> [1-4]` makes someone an operator. Without a level they get `op_level` from `server.conf` (default 4). The levels are stored in `ops.txt` and listed by `ops`. The console can do everything.

| level | may | commands |
|---|---|---|
| everyone | talk and look | `help`, `list`, `msg`/`tell`, `me`, `report`, `version` |
| 1 | build inside spawn protection | |
| 2 | change the game | `gamemode`, `tp`/`teleport`, `give`, `clear`, `kill`, `time`, `gamerule`, `setworldspawn`, `spawnpoint`, `seed`, `say`, `tps` |
| 3 | manage players | `reports`, `kick`, `ban`, `unban`/`pardon`, `ban-ip`, `pardon-ip`, `banlist [players\|ips]`, `whitelist`, `op`, `deop`, `ops` |
| 4 | run the server | `stop`, `save`/`save-all`, `save-off`, `save-on`, `reload`, `games`, `mods`, `motd`, `name`, `password reset`, `diag` |

An operator can't give a higher level than their own. Mods' commands get `is_operator` (any level) and decide for themselves.

**Choosing players.** Wherever a command takes a player you can use a name or a target selector:
- `@a`: everyone;
- `@p`: the nearest player (to you; from the console, to spawn);
- `@r`: someone at random;
- `@s`: yourself.

**Coordinates** are numbers, or `~` for "where the player is" (`~5` is 5 more, `~-2` is 2 less). Whole numbers are block centres for x and z.

| command | does |
|---|---|
| `tp <x y z>`, `tp <player>`, `tp <players> <x y z>`, `tp <players> <player>` | teleports (`teleport` is the same) |
| `give <players> <item> [count]` | items into their hotbar (in stacks of 64; when it's full, a mod's inventory takes the rest) |
| `clear [players]` | empties their inventory |
| `kill [players]` | they die (in survival: the death screen; otherwise straight back to spawn) |
| `me <action>` | `* Name action` in chat |
| `setworldspawn [x y z]` | moves the world's spawn point (saved in `server.conf`) |
| `spawnpoint [players] [x y z]` | where those players come back after dying (saved with the world in `spawnpoints.txt`) |
| `gamerule [rule] [true\|false\|default]` | lists, shows or sets a game rule (below) |
| `save-off`, `save-on` | autosave off and on (`save-all` saves now) |
| `ban-ip <address\|player> [reason]`, `pardon-ip <address>` | bans an IP address, kicking anyone on it (`banned-ips.txt`) |

<a id="gamerules"></a>**Game rules** are saved with the world (`gamerules.txt`) and sent to every player:

| rule | default | |
|---|---|---|
| `doDaylightCycle` | true | the time of day moves on |
| `keepInventory` | the game's | players keep their items when they die |
| `naturalRegeneration` | true | health comes back when you're well fed |
| `fallDamage` | true | falling hurts |
| `drowningDamage` | true | running out of air underwater hurts |
| `fireDamage` | true | lava hurts |
| `doMobSpawning` | true | mobs appear by themselves ([§13a](#entity-spawning)) |
| `randomTickSpeed` | 3 | blocks picked per 16×16×16 section per tick ([random ticks](#abm)): how fast grass spreads and crops grow. 0 = never |

The survival mod follows them. Your mods can too: a rule's value is the shared value `"gamerule.<name>"`, so `engine.get_shared("gamerule.keepInventory")` is `"true"`, `"false"`, or `""` (not set: use your own default). In singleplayer, `/gamerule` in chat does the same for your world, and `/give`, `/clear`, `/kill` and `/tp` work there too. `/give` takes a target and an item: `/give @s core_blocks:basalt 64`. Who to give to (`@s`, `@p` or your own name) can be left out, and the item is its name (`basalt`) or its full name (`core_blocks:basalt`, the grey name you see when pointing at it). Any `something:` in front works, so `othergame:stone` gives stone.

<a id="fn-hooks-on_server_action"></a>**`give`, `clear` and `kill` happen in the player's game**, where inventories and health live: the server asks, and the game does it. A mod can do these its own way with `on_server_action(action, a, b)`, returning `true` when it has. `action` is `"give"` (`a` = item, `b` = count), `"clear"` or `"kill"` (`a` = the reason shown on the death screen). The survival mod uses it to kill with its death screen and to clear its inventory too. Chain it like other hooks.

### 17d. Player reports

Anyone can type `/report <player> <reason>` in chat (or `report` in the console). The report is saved in `reports.txt` next to `server.conf`, so the owner can read it later, whether or not they were online when it happened. Each report keeps:

- who reported whom, when, and why;
- where both players were (or that the reported player was offline);
- the chat around it: everything either of them said in the 15 minutes before (up to 30 lines).

The player who was reported has to be on the server or have played on it (any capitals). A player can send one report a minute and at most 3 open reports about the same person, and can't report themselves.

Reading and handling them, in the console or as an operator (level 3) in chat:

```text
reports                       the open reports, newest first
reports all                   the closed ones too
reports show 2                one report in full: positions, reason, the chat
reports close 2 warned them   dealt with (who closed it, and the note, are kept)
reports reopen 2
reports delete 2              (level 4 / the console)
```

New reports show in the console straight away and go to the operators online (level 3+). Operators who join later are told how many are open, and the console says so when the server starts. Mods get `on_player_report(id, reporter, reported, reason)`.

### 17e. Game modes and permissions


On a server, **the server decides each player's game mode**, and only its admins can change it. A player who joins a survival server can't put themselves in creative.

- **Dedicated server:** `gamemode = survival` (or `creative`) in `server.conf` is the mode everyone starts in. Operators change a player's mode with `/gamemode survival|creative [name]`, and it's remembered in `gamemodes.txt`. Anyone can type `/gamemode` on its own to see their mode.
- **LAN game:** players who join get the host world's mode. Only the host can change it, with `/gamemode survival|creative <player>`.
- **Locked in the engine:** while you're on a server, `engine.set_creative` refuses anything but the mode the server gave you (it returns `false`), so no mod can switch you either.
- **Checked by the server:** outside creative, the server won't let a player break blocks that can't be dug (bedrock, `hardness = -1`), even with a modified game.

For mods:
- <a id="fn-engine-get_server_game_mode"></a>`engine.get_server_game_mode()` returns `"survival"` or `"creative"` (the mode the server gave you), or `nil` when you're not on a server.
- <a id="fn-engine-is_operator"></a>`engine.is_operator()` is true in singleplayer and when hosting. On a server, it says whether you're one of its operators, for example to show admin buttons.
- <a id="fn-hooks-on_game_mode"></a>`on_game_mode(mode, is_operator)` runs when the server sets your mode: when you join, and when an operator changes it. `mode` is `nil` after you leave the server. The survival mod uses this to follow the server.
- `on_chat_command`'s `is_operator` is your real operator status on a server, so mods can keep their own commands for admins.

### 17f. Logs, diagnostics and updates

**The log.** Everything the server prints also goes to `logs/latest.log` next to `server.conf`, with the time on every line. The previous log is kept as `logs/<date>-<n>.log`.

**Diagnostics (the game and the server).** Both write everything they print to `logs/latest.log` (next to `server.conf`, or next to the game's `settings.txt`), with the time on each line; the previous log is kept as `logs/<date>-<n>.log`. To find what went wrong:

- **System report** at the start: version, commit, protocol, build type, compiler, architecture, OS, CPU, threads, memory, Lua version, process and folder, and for the game its graphics card and OpenGL version.
- **A trace under every warning and error** (everything printed to the error stream): the build, the thread, how long it had been running, and the native call stack that printed it. A warning that repeats gets the full trace the 1st, 10th, 100th, 1000th... time, with the count.
- **Lua errors with their Lua stack**: every Lua error the engine catches, and every error a mod catches with `pcall` (`[Lua] Error caught by pcall`), is printed with its Lua traceback: which file and line, called from where, through which mods. `pcall` itself works exactly as in plain Lua.
- **Crash reports**: a crash (bad memory access, abort, illegal instruction...) or an uncaught C++ exception prints what happened and the call stack, to the console, the end of `latest.log`, and `logs/crash-<date>_<time>.txt`.
- **`diag`** (server console, or operators level 4): the system report, ticks per second, chunks and players, the update check, and the warnings so far, most frequent first.

```text
[Lua] on_chat_command: mods/mymod/init.lua:20: command blew up
    | trace: server BlockSmith 0.1-alpha (commit 2d5ea37fe8) | thread 1406907518 | up 7.0 s
    |   #0 ??  (BlockSmithServer+0x8118f)
    |   #1 main+0x533b  (BlockSmithServer+0x7a6cb)
```

Stack frames name the function where the platform can, with its module and offset. On Linux and macOS only *exported* functions have names there, and a function that isn't exported shows as the nearest one that is, which can mislead. So each trace ends with a ready-made command that gives the exact function, file and line of every frame in the program: copy it and run it next to the program.

```text
    |   exact names and lines: addr2line -f -C -i -e BlockSmithServer 0x1752c6 0x96ada 0x78aef
```

That's `addr2line` on Linux and `atos -o BlockSmithServer -l <load address> ...` on macOS. On Windows the traces read the `.pdb` next to the `.exe` themselves. Release builds keep the line tables this needs (`-DBLOCKSMITH_DEBUG_INFO=OFF` leaves them out). A crash from a signal lists `program(+offset)` for each frame; `addr2line -e <program> <offset>` resolves those the same way.

**Which build.** The server says which BlockSmith it is, with the git commit it was built from, when it starts (`BlockSmith dedicated server 0.1-alpha (commit 1a2b3c4d5e, protocol BlockSmith 0.1)`), as the first line of every log, in the "listening on port" line, and when anyone types `version`. `BlockSmithServer --version` prints it and exits. The commit is stamped in on every build from git (`-dirty` if there were uncommitted changes); without git it's `unknown`, and `-DBLOCKSMITH_COMMIT=<hash>` (or the `BLOCKSMITH_COMMIT` environment variable) sets it for builds from a source archive. The protocol is what games and servers compare to see if they can play together.

**Which versions may play together.** A game may join a server running the same BlockSmith release or an older one; an older game can't join a newer server: it's told to update ("Your game (BlockSmith 0.1-alpha) is older than this server (BlockSmith 0.2-alpha). An update is available..."). Builds of the same release play together (`0.2-alpha` counts as 0.2, so a `0.2-alpha` game and a `0.2-beta` server play together). Underneath, each game says which network protocols it can still speak (`net::kMinProtocolVersion` up to `net::kProtocolVersion`), so a newer game uses the older server's protocol; when support for an old protocol is dropped, raise `kMinProtocolVersion`. The server list marks servers you can't join and why, and older servers you can still join ("Runs an older BlockSmith (0.1-alpha): you can still join").

**New versions.** The game and the server check now and then (at start, then every 6 hours) whether a newer BlockSmith is out. They read one small JSON file, `version.json`, as data, like any remote content (HTTPS, whitelisted hosts, checked to really be JSON); nothing is ever downloaded or installed for you.

```json
{
  "latest": "0.2-alpha",
  "min_supported": "0.1-alpha",
  "commit": "1a2b3c4d5e",
  "download": "https://github.com/Gerold55/BlockSmith/releases/latest",
  "notes": "New biomes and menus"
}
```

- `latest`: the newest version. Newer than this build: *update available*.
- `min_supported` (optional): older than this: *update required* (it can't play with up-to-date games and servers any more).
- `download` (optional): where to get it. Only an `https` page on `github.com`, `*.github.io` or the version file's own site is used; anything else is left out.
- `commit` and `notes` (optional): shown with it. Notes are one line, up to 300 characters.

Where it shows: the title screen gets a gold "Update available: 0.2-alpha - click to download" line above the version (red "Update required" when it must be installed); clicking it opens the download page in your browser. The server prints it in its console (and log) when it changes, tells operators when they join, and adds it to `version`. With a warning (an update available or required, or a check that failed) the details follow on the next lines: the file that was checked, the HTTP result, this build's version and commit, the latest and minimum versions, what it decided and why, and the error if there was one:

```text
[Server] Couldn't check for updates: the site answered 404
[Server]   version file: https://raw.githubusercontent.com/Gerold55/BlockSmith/main/version.json
[Server]   result: HTTP 404, download failed
[Server]   this build: 0.1-alpha (commit 2d5ea37fe8)
[Server]   error: the site answered 404
```

**Between games and servers.** Each server says which BlockSmith it runs when the server list asks it, and each game says which one it is when it joins, so:

- The Multiplayer screen shows a server's BlockSmith version in its details: gold with "Update available: this server runs 0.2-alpha" when it's newer than your game. A server you can't join because of the version says which way round: "This server runs a newer BlockSmith (0.3-alpha): update your game to join", or "...an older BlockSmith (5.1.0): it needs updating". When the game's own check found a newer version, the Multiplayer footer has an "Update available: 0.2-alpha - Download" link.
- A player whose game is older than the server (or than the newest release, from the server's own check) is told so in chat when they join, with the download link. The server's console logs which BlockSmith each player has, and notes when a player's game is newer than the server.
- `engine.get_server_status(address)` has `engine_version`, `engine_commit` and `engine_compare` (`"newer"`, `"older"`, `"same"`, or `""` for older servers that don't say), and `engine.open_update_page()` opens the download page from a title-screen page.

Older games and servers that don't send their version still work together as before; they just don't get these messages.

Settings: `update_check = false` turns it off, `update_url = <address>` reads another file (it must be allowed like any remote content: GitHub or a domain in `remote_domains`). Both go in `settings.txt` for the game and `server.conf` for a server. The default is `https://raw.githubusercontent.com/Gerold55/BlockSmith/main/version.json`: publish a new version by changing that file. Mods can read the answer with `engine.get_update_info()` -> `{ enabled, checked, available, required, current, commit, latest, min_supported, download, notes, error }`.

### 17g. Mods on a server

Mods run the same way in singleplayer, when hosting a LAN game, and on the dedicated `BlockSmithServer`. Blocks are sent to players by **name**, so the server and its players need the same mods. The server runs world generation, fluids and block changes; players see the results.

- <a id="fn-engine-is_server"></a>**On the server:** drawing, hotbar and sky functions do nothing. `engine.is_server()` is true there. Functions about this game's own player or window return nothing there: `engine.get_player_position()` is `nil` on the server (it has no player of its own), so check what you get (`if type(x) == "number"`) or use the player's position from an event or `engine.get_player_info(name)`.

**Shared values** let a mod decide something and have every player see it, the way the weather mod does:
- <a id="fn-engine-set_shared"></a>`engine.set_shared(key, text)` sets a value. Only whoever runs the world can: singleplayer, the host, or the dedicated server.
- <a id="fn-engine-get_shared"></a>`engine.get_shared(key)` reads one.
- `on_shared_changed(key, value)` runs on every player's game when a value changes, and when they join.
- <a id="fn-engine-is_authority"></a>`engine.is_authority()` tells your mod whether it's the one deciding.

On the dedicated server, `on_update(dt)` runs every tick. `/commands` the server doesn't know go to `on_chat_command(text, player, is_operator, reply)`, and `reply(text)` answers only that player. Commands added with `chat.register_command` show up in the server's `help`. When you host a LAN game, your guests' `/commands` reach `on_chat_command` too, with `is_operator` false.

#### Mod messages between the server and players' games

Shared values are the same for everyone. To tell **one player's game** something, or for a player's game to tell the server's mods something, use mod messages: text on a named channel, to the same mod on the other side.

| function / hook | where | |
|---|---|---|
| <a id="fn-engine-send_to_player"></a>`engine.send_to_player(name, channel, data)` → `true` if they're online | the server (or singleplayer / the host) | to one player's game |
| <a id="fn-engine-send_to_all"></a>`engine.send_to_all(channel, data)` → how many got it | the server (or singleplayer / the host) | to every player's game (the host's own too) |
| <a id="fn-hooks-on_server_message"></a>`on_server_message(channel, data)` | each player's game | a message from the server's mods |
| <a id="fn-engine-send_to_server"></a>`engine.send_to_server(channel, data)` → `true` if sent | a player's game | to the server's mods |
| `on_mod_message(name, channel, data)` | the server (or singleplayer / the host) | a message from `name`'s game |

- **channel:** letters, digits and `_ : . -`, at most 64 long, your mod's name first (`"ctf:flag"`). Chain the hooks and only handle your own channels.
- **data** is text (a number becomes text). For a table, use [`hud.encode`](#fn-hud-encode) and `hud.decode`. It's only ever data: the engine never runs it, and neither should you (no `load`).
- **Limits:** at most 32 KB from the server and 4 KB from a player. A player's game may send 40 at once, then 20 a second; more are dropped. Treat what a player's game sends as a claim, not a fact: check it on the server ("a death every 2 seconds at most", "within reach"...).
- **In singleplayer and for the host's own game**, nothing goes over the network: `send_to_server` reaches this game's own `on_mod_message` (with your name), and `send_to_player` / `send_to_all` reach its own `on_server_message`, on the next frame.
- The [`hud`](#148-hud-pieces-from-the-server-hud) library uses the channel `"hud"`; Craft & Ruin's survival mod uses `"survival:death"`.

#### Server events

These run wherever the world is: on the dedicated server, and in the game for singleplayer and when you host a LAN game. Chain them like any hook (`local previous = on_player_join`).

| event | when | return |
|---|---|---|
| <a id="fn-hooks-on_player_join"></a>`on_player_join(name, info)` | someone joined. `info.operator`, `info.mode` (`"survival"`/`"creative"`), `info.new_account` (they just protected their name with a password) | |
| <a id="fn-hooks-on_player_leave"></a>`on_player_leave(name, x, y, z)` | someone left (or was kicked), and where they were | |
| <a id="fn-hooks-on_player_chat"></a>`on_player_chat(name, text)` | a chat line, **before** anyone sees it | `false` drops it; a string replaces it; nothing lets it through |
| <a id="fn-hooks-can_edit_block"></a>`can_edit_block(player, x, y, z, old_block, new_block, old_meta, new_meta)` | a player is about to change a block: break or place one, or change only its metadata (opening a door, filling a tank). It is also asked for changes a mod makes for them with `engine.player_set_block`. `old_meta` is what is stored now and `new_meta` what they ask for (0..255). | `false` refuses it, and `false, "reason"` also tells the player why. Their game gets the real block back. |
| `on_player_harvest(name, item, x, y, z)` | a joined player asked to use `item` on that block ([`engine.request_harvest`](#fn-engine-request_harvest); the scythe) | |
| <a id="fn-hooks-on_mod_message"></a>`on_mod_message(name, channel, data)` | a player's game sent the server's mods a message ([below](#mod-messages-between-the-server-and-players-games)) | |
| <a id="fn-hooks-on_player_death"></a>`on_player_death(name, reason)` | (Craft & Ruin's survival mod) a player died. Their game says so, at most once every 2 seconds. | |
| <a id="fn-hooks-on_server_start"></a>`on_server_start()` | the dedicated server is ready for players (in the game: you started hosting) | |
| <a id="fn-hooks-on_server_stop"></a>`on_server_stop()` | the server is stopping, before the world is saved (in the game: you stopped hosting) | |

`on_block_broken` and `on_block_placed` also get the player's name, as their last argument.

`can_edit_block` checks players on a server and LAN guests. Your own edits in singleplayer, or as the host, aren't checked. Nothing the player's game does can skip it: the server asks it before changing anything.

```lua
-- Spawn protection: only operators may build within 24 blocks of 0, 0
local previous = can_edit_block
function can_edit_block(player, x, y, z, old, new)
    if previous and previous(player, x, y, z, old, new) == false then return false end
    if math.abs(x) < 24 and math.abs(z) < 24 and not engine.is_player_operator(player) then
        return false, "Spawn is protected"
    end
end

-- Welcome message and a simple word filter
local previous_join = on_player_join
function on_player_join(name, info)
    if previous_join then previous_join(name, info) end
    engine.message_player(name, "Welcome, " .. name .. "!", 1, 0.85, 0.3)
end

local previous_chat = on_player_chat
function on_player_chat(name, text)
    if previous_chat then
        local r = previous_chat(name, text)
        if r == false then return false end
        if type(r) == "string" then text = r end
    end
    return (text:gsub("[Bb]adword", "****"))
end
```

#### Server functions

| function | |
|---|---|
| <a id="fn-engine-get_online_players"></a>`engine.get_online_players()` | `{ { name, x, y, z, yaw, pitch, look, dimension, mode, operator }, ... }`: everyone in the world. `yaw` and `pitch` are where they look, in degrees (yaw 0 = east +X, -90 = north -Z; pitch 90 = straight up) and `look` is that as a unit vector `{ x, y, z }` (what a thrown thing flies along). In singleplayer that's you; as a LAN host, you and your guests. |
| <a id="fn-engine-get_player_info"></a>`engine.get_player_info(name)` | that table for one player, or `nil` if they're not online |
| <a id="fn-engine-message_player"></a>`engine.message_player(name, text [, r, g, b])` | a chat line only they see (colour 0..1 or 0..255). True if they're online. |
| <a id="fn-engine-kick_player"></a>`engine.kick_player(name [, reason])` | disconnects them (right after the current event, never in the middle of it). True if they're online. |
| <a id="fn-engine-teleport_player"></a>`engine.teleport_player(name, x, y, z)` | moves them |
| <a id="fn-engine-player_set_block"></a>`engine.player_set_block(name, x, y, z, block [, meta])` | changes a block for a joined player, with the same checks as their own edits: within reach (plus a block of slack, for a 3×3 patch), undiggable blocks only in creative, spawn protection, `can_edit_block`. Returns true if the change was made: everyone sees it, and `on_block_placed` / `on_block_broken` run. Otherwise it returns false and the refusal reason, if there is one to show (it doesn't message them itself). It also returns false, with no reason, when the block and metadata are already exactly what was asked for: nothing changed. Use it for anything a player earns from a change, and give the reward only on true. |
| <a id="fn-engine-set_player_mode"></a><a id="fn-engine-get_player_mode"></a>`engine.set_player_mode(name, "survival"\|"creative")`, `engine.get_player_mode(name)` | their game mode. On the dedicated server, a change is remembered in `gamemodes.txt`. |
| <a id="fn-engine-is_player_operator"></a>`engine.is_player_operator(name)` | is that player an operator? (LAN guests never are; you are, in your own world) |
| <a id="fn-engine-get_server_info"></a>`engine.get_server_info()` | `{ dedicated, running, online, game, max_players, name, world, ... }` |
| `engine.get_storage(key)`, `engine.set_storage(key, value)` | on the dedicated server too: saved in the world's `mod_storage.txt`, with the world |

#### Server safety

- **Mods can't freeze the server.** If one call into a mod (`on_update`, an event, a command) runs longer than `lua_time_limit` seconds (default 5, set in `server.conf`; 0 = no limit), it's stopped with an error and the server carries on. In the game the limit is 5 seconds for the events above.
- **Errors aren't spammed.** A mod error that repeats every tick is printed once, until the message changes.
- **Chat and command flooding is limited.** Each player gets a burst of 6 messages, then one every 0.75 s. More are dropped with a "slow down" warning, and 25 dropped in a row gets them kicked.
- **Clean chat.** Control characters are removed from chat and commands, so nobody can fake extra lines.
- **What mods can read** is limited to the mods, games and `lualib/` folders, and they can't load native code. See [Lua modules: require](#lua-modules-require).

#### Functions for multiplayer menus

- <a id="fn-engine-host_game"></a><a id="fn-engine-join_server"></a><a id="fn-engine-stop_hosting"></a>`engine.join_server`, `host_game`, `stop_hosting`
- <a id="fn-engine-get_connection_status"></a>`engine.get_connection_status()` returns `{ state, address, error, trust_pending, identity_changed, fingerprint }`. `trust_pending` means a first-use server key needs player approval; `identity_changed` means the pinned key no longer matches. `fingerprint` is the server identity fingerprint to compare with the owner.
- <a id="fn-engine-accept_server_identity"></a>`engine.accept_server_identity()` saves and accepts the pending server key for that address, then allows the connection to continue. It returns `false` if no key is pending or the settings could not be saved. Call it only after the player explicitly approves the displayed fingerprint; never approve automatically.
- <a id="fn-engine-get_network_info"></a><a id="fn-engine-get_player_list"></a>`engine.get_network_info`, `get_player_list`
- <a id="fn-engine-get_lan_games"></a><a id="fn-engine-get_server_status"></a><a id="fn-engine-ping_server"></a>`engine.ping_server`, `get_server_status`, `get_lan_games`
- <a id="fn-engine-list_servers"></a><a id="fn-engine-save_servers"></a>`engine.list_servers`, `save_servers`: the saved server list, `{ { name, address, pinned }, ... }` (`servers.txt`). `pinned = true` keeps a server at the top of the Multiplayer list.
- <a id="fn-engine-get_player_name"></a><a id="fn-engine-has_player_password"></a><a id="fn-engine-set_player_name"></a><a id="fn-engine-set_player_password"></a>`engine.get_player_name`, `set_player_name`, `set_player_password`, `has_player_password`
- <a id="fn-engine-cancel_join"></a><a id="fn-engine-is_scanning_lan"></a>`engine.cancel_join` stops connecting; `engine.is_scanning_lan` is true while looking for LAN games
- <a id="fn-engine-get_server_settings"></a><a id="fn-engine-has_server_icon"></a><a id="fn-engine-set_server_setting"></a>`engine.get_server_settings`, `set_server_setting` (Settings > Network: description, max players, port), `has_server_icon`
- <a id="fn-engine-allow_firewall"></a>`engine.allow_firewall()` asks Windows again to let other PCs connect (for a "friends can't join" button). Returns `ok, status`: `true, "allowed"` (always, off Windows), `false, "failed"`, or `false, "pending"` when Windows is still applying it; the game records the result itself when it finishes, and asking again meanwhile starts nothing new

## 18. Engine screens and settings

### Creative inventory: tabs for your mod

<a id="fn-creative-register_tab"></a>A mod can give its blocks and items **a tab of their own** in the creative inventory's sidebar. Mods' tabs go under the built-in ones (All Items, Tools, Blocks...), below a line. One line in your mod's `init.lua` is enough:
```lua
creative.register_tab{ name = "Gems", icon = "ruby" }    -- every block and item THIS mod registers
```
The engine remembers which mod registered each block (`ui.get_block_info(name).mod`), so the tab knows what's yours. Other ways to choose what's in it:

| field | |
|---|---|
| `name` | **required**: the tab's label |
| `icon` | an item or block shown on the tab (default: its first item) |
| `mod = "farming"` or `{ "farming", "farming_plus" }` | everything those mods register (to group several mods, or for a mod that only adds things to another's tab) |
| `items = { "ruby", "ruby_block", "ruby_sword" }` | exactly these, in this order |
| `filter = function(name, info) ... end` | your own test (`info` is `ui.get_block_info(name)`) |
| `exclusive` | `true` (default): its items are only in this tab, not also in Blocks, Tools... `false`: in both. Either way they're in All Items and in search results. |
| `id` | a name for the tab; register again with the same `id` to replace it |
| `draw = function(f, state) ... end` | instead of an item grid, a **whole page of your own**, drawn with [`ui_kit`](#145-ui_kit-forms-the-easy-way) in the items area: buttons, sliders, lists, item slots, drag and drop. `width`, `height` (units) fit your layout to the space; leave them out and `f.w_units`, `f.h_units` tell you how much room there is. |

On a page of your own:
- <a id="fn-creative-hold"></a>`creative.hold(name [, count])` puts an item on the player's cursor, exactly as if they'd clicked it in the grid, so they can then click a hotbar slot to put it there. `creative.get_held()` returns `name, count` (or `nil`).
- Text fields work: while one has focus, E and Escape type or leave the field instead of closing the screen.
- The mouse wheel goes to your page; over the sidebar it scrolls the sidebar.

When there are more tabs than fit, the sidebar scrolls with the mouse wheel.

<a id="fn-creative-register_category"></a><a id="fn-creative-set_category"></a>Smaller changes: `creative.register_category{ id, name, icons, filter [, before] }` adds a built-in-style category (its items sorted in by the filter), and `creative.set_category(item, category_id)` moves one item to another category or tab.

The creative inventory only opens in creative mode, so tabs are a creative-mode thing; in survival, players get items the normal way. A mod whose `init.lua` may run before the inventory mod's should say so in its `mod.conf`: `optional_depends = inventory`.

**A complete example** is the `ui_showcase` mod (`mods/ui_showcase/`). It registers two tabs: "UI Showcase", with its own blocks and items, and "UI Kit", a page drawn with `ui_kit`: buttons that open the showcase or put its remote or laptop on your cursor, and items you can rearrange by dragging.

A mod's page isn't remembered when the creative inventory closes: it opens on All Items next time.

### Title screen look

A game styles the title screen with files in its `menu/` folder (`games/<game>/menu/`):

| File | What it is |
|---|---|
| `header.png` | The title picture, drawn at its own proportions (otherwise the game's title in big gold text) |
| `panorama_0.png` … `panorama_5.png` | Optional: six square pictures taken from one spot, turning slowly behind the title screen. In order: 0 front (north, −Z), 1 right, 2 back, 3 left, 4 up, 5 down. Each is a 90° view, as the game's camera sees it with `engine.set_fov(90)` in a square window and `engine.set_player_look(yaw, pitch)` at yaws −90, 0, 90, 180 (pitch 0), then −90 with pitch 89.9 (up) and −90 with pitch −89.9 (down). All six or none. Without them the engine draws its own landscape. |
| `splashes.txt` | Optional: short lines, one per line (`#` starts a comment, 80 characters at most). One is picked at random and pulses in yellow under the title picture (a splash text). |
| `icon.png` | The game's icon in the top bar |
| `button.png` | The picture for every button (otherwise plain grey boxes) |
| `button_hover.png` | Optional: the button under the mouse. Without it, `button.png` lights up. |

**Behind it all** is the game's panorama, or, without one, an animated scene the engine draws: a sky, a sun, drifting blocky clouds and three layers of hills with trees scrolling past at different speeds.

**No picture?** The engine looks for the game's `menu/button.png`, then `mods/base/menu/button.png` (shared by every game), and otherwise draws its own built-in button. So buttons always look like buttons, even with no texture files at all.

**Every menu uses it:** the pause menu, Settings, Singleplayer, Multiplayer, Mods and Texture Packs draw their buttons with the same picture, so they all match the title screen. Disabled buttons are darker, Delete buttons are tinted red, and the open tab uses the hover look.

<a id="fn-ui-draw_button"></a><a id="fn-ui-get_button_text_color"></a>Your own screens can do the same:
```lua
local state = (not enabled and "disabled") or (hovered and "hover") or "normal"   -- or "selected"
ui.draw_button(x, y, w, h, state, is_delete_button)   -- true if drawn
local r, g, b = ui.get_button_text_color(hovered)      -- the label colour from game.conf
ui.draw_text(label, ...)                                -- then draw the label on top
```

Button pictures are drawn **9-slice**. The corners stay as drawn, the edges stretch one way and the middle stretches both ways, so one picture fits wide and narrow buttons. The picture is scaled to each button's height, so pixel art stays crisp and square. A 100×20 picture with a 3-pixel border is a good start.

Optional settings in `game.conf`:
```text
button_border = 3                 # corner size in the picture's pixels (default: a sixth of its height)
button_text_color = #e0e0e0       # label colour (or 224, 224, 224)
button_text_hover_color = #ffffa0
```

Mostly used by the base mod's menus. You'll only need these to replace those menus:
- <a id="fn-engine-create_world"></a><a id="fn-engine-delete_world"></a><a id="fn-engine-get_active_world"></a><a id="fn-engine-get_game_info"></a><a id="fn-engine-get_worlds"></a><a id="fn-engine-list_worlds"></a><a id="fn-engine-play_world"></a><a id="fn-engine-save_world"></a><a id="fn-engine-set_active_world"></a><a id="fn-engine-start_game"></a><a id="fn-engine-take_world_error"></a>**Worlds:** `engine.list_worlds`, `create_world`, `play_world`, `delete_world`, `save_world`, `get_game_info`, and the older `get_worlds`, `get_active_world`, `set_active_world`, `start_game`. `engine.play_world(name)` returns `true`, or `false` and why not: the name isn't a world folder in `saves/`, the selected game isn't installed, or the world was made with another game than the selected one. It doesn't have to be the game that's loaded: playing a world whose game or mods differ from the loaded ones reloads the mods for it first, behind the loading screen. `engine.take_world_error()` returns why the last world was closed or couldn't be opened (for example, its world generator failed), once, else `nil`; the world list shows it. Each `engine.list_worlds()` entry is `{ name, seed, game_mode, played, has_thumbnail }`, newest first: `played` reads like "2 hours ago", and `has_thumbnail` says the world has a picture. The engine takes that picture (`saves/<world>/thumbnail.png`, 320x180) from the game view whenever you pause, every five minutes while you play, and a few seconds after a world without one is opened; `ui.world_thumbnail(name)` returns it for `ui.draw_image` (or `nil`), and picks up a newer one by itself.
- <a id="fn-engine-get_keybinds"></a><a id="fn-engine-get_video_settings"></a><a id="fn-engine-key_name"></a><a id="fn-engine-reset_keybinds"></a><a id="fn-engine-set_keybind"></a><a id="fn-engine-set_video_setting"></a>**Settings:** `engine.get_keybinds`, `set_keybind`, `reset_keybinds`, `key_name`, `get_video_settings`, `set_video_setting`
- <a id="fn-engine-get_ui_setting"></a><a id="fn-engine-set_ui_setting"></a>**Menu preferences:** `engine.get_ui_setting(key)` (a string, or nil) and `engine.set_ui_setting(key, value)` (nil removes it) keep a menu's own choices between sessions, in `settings.txt` as `ui_<key>`. Keys are `a-z`, `0-9` and `_` (up to 32); values up to 64 printable characters. The Settings screen keeps its **Advanced** switch here (`settings_advanced`): off, each tab lists only the settings most players use, and a line at the bottom shows how many more there are.
  - <a id="fn-hooks-handle_settings_mouse"></a>**Mouse buttons as controls:** keybinds store a mouse button as `1000 + button` (1002 = middle, 1003 and up = side buttons). `engine.key_name(1002)` returns `"Middle Mouse"`. Movement, jump, sneak, sprint and pick block can use mouse buttons, but not left or right, which dig and place. The engine calls `handle_settings_mouse(code)` when a mouse button is pressed on the Settings screen. Return true to use the press (the base settings menu binds it to the control waiting for a key).
- <a id="fn-engine-back_to_title"></a><a id="fn-engine-close_settings"></a><a id="fn-engine-is_in_game"></a><a id="fn-engine-is_paused"></a><a id="fn-engine-open_settings"></a><a id="fn-engine-pause"></a><a id="fn-engine-quit"></a><a id="fn-engine-quit_to_menu"></a><a id="fn-engine-resume"></a>**Game flow:** `engine.open_settings`, `close_settings`, `pause`, `resume`, `is_paused`, `is_in_game`, `quit_to_menu`, `back_to_title`, `quit`
- <a id="fn-engine-get_texture_pack"></a><a id="fn-engine-list_mods"></a><a id="fn-engine-list_texture_packs"></a><a id="fn-engine-open_mods_folder"></a><a id="fn-engine-open_texture_packs_folder"></a><a id="fn-engine-set_mod_enabled"></a><a id="fn-engine-set_texture_pack"></a>**Mods and texture packs:** `engine.list_mods`, `set_mod_enabled`, `open_mods_folder`, `list_texture_packs`, `set_texture_pack`, `get_texture_pack`, `open_texture_packs_folder`. For a `mods/` folder mod, `enabled` and `set_mod_enabled(id, on)` are the selected game's default for its worlds ([which mods a world runs](#which-mods-a-world-runs)).
- <a id="fn-engine-get_world_mods"></a><a id="fn-engine-set_world_mod"></a>**A world's mods:** `engine.get_world_mods(world)` returns `{ game, mods = { { id, title, description, source, required, enabled, default, choice, loaded }, ... } }`. `source` is `"Global"` (the `mods/` folder) or `"Game"` (always on). `default` is the game's choice, `choice` the world's own (`true`/`false`, nil to follow the game), `enabled` what the world runs, and `loaded` whether it's running right now. `engine.set_world_mod(world, id, on)` returns `true`, or `false` and a reason. Pass `on = nil` to follow the game again. It takes effect the next time the world is opened, reloading mods then if needed.
- <a id="fn-engine-create_server_profile"></a><a id="fn-engine-delete_server_profile"></a><a id="fn-engine-get_server_profile"></a><a id="fn-engine-has_server_build"></a><a id="fn-engine-list_games"></a><a id="fn-engine-list_mods_for_game"></a><a id="fn-engine-list_server_profiles"></a><a id="fn-engine-open_server_profile_folder"></a><a id="fn-engine-save_server_profile"></a><a id="fn-engine-start_server_profile"></a><a id="fn-engine-stop_server_profile"></a>**Dedicated servers (My Servers):** `engine.list_games`, `list_server_profiles`, `get_server_profile`, `save_server_profile`, `create_server_profile`, `delete_server_profile`, `start_server_profile`, `stop_server_profile`, `list_mods_for_game`, `open_server_profile_folder`, `has_server_build`
- <a id="fn-menu-get_active_game"></a><a id="fn-menu-get_games"></a><a id="fn-menu-set_active_game"></a>**Choosing a game:** `menu.get_games`, `get_active_game`, `set_active_game`

### Things a game can switch

| function or setting | |
|---|---|
| `auto_jump = on` or `off` in `game.conf`, or `engine.enable_auto_jump([default_on])` | adds the Auto-Jump setting. Without either, the game has no auto-jump and the setting isn't shown. This replaces `engine.set_auto_jump_default`. |
| `engine.set_item_picture(item [, other])` | this player sees `item` with the picture of `other` until you call it without `other` |
| `ranged.register_rod(item, { cast_item = "..." })` | the picture a rod shows while its line is out |
| `engine.set_mainhand_view_hidden(on)`, `engine.set_offhand_view_hidden(on)` | leaves one hand out of your own first-person view |
| `engine.set_third_person_crosshair(on)` | whether the crosshair shows with the camera behind the player (default on) |
| player parameters `sneak_height`, `glide_height` | the body's height while sneaking or gliding, 0.5 to 1.8 (default 1.8). Server-side hit boxes stay 1.8. |

The engine also has these debug keys: **F3+Q** lists them, **F3+F** and **F3+Shift+F** change the render distance, **F3+D** clears the chat. The base mod's `/gamerule` now answers "Game rule X has been updated to Y".

## 19. Tips

**Global hooks are shared: pass on what isn't yours.** Hooks such as `on_chat_command`, `on_update`, `on_dig_block`, `on_hotbar_full` and `render_hud` are single functions that every mod wants to use. A mod that just defines `function on_chat_command(...)` replaces everyone else's, and their commands (`/advancements`, `/reload`...) stop working. Keep the one that was there and call it for anything you don't handle:

```lua
local previous = on_chat_command
function on_chat_command(text, player, is_operator, reply, ...)
    if text == "hello" then reply("hi"); return true end        -- (the text arrives without the slash: "/hello" is "hello")
    if previous then return previous(text, player, is_operator, reply, ...) end   -- not mine
    return false
end
```
(`chat.register_command` only adds a command to the help and Tab completion; this hook is what runs it.)


- **Errors** go to the console with the file and line, and to the Mods screen. A broken mod doesn't stop the others.
- **F3** in-game shows the block and fluid you're looking at, with its id and metadata.
- **Many changes at once:** use `engine.set_block` freely, because changes are batched to other players each tick.
- <a id="fn-buckets-register"></a>**Mods working together:** a mod can offer functions to others in a global table, like `buckets.register(...)`. Check it exists before using it (`if buckets then ... end`), since the player may not have that mod. To be sure it has loaded first, add `depends = buckets` to your `mod.conf`. These tables appear in `lua_api.txt`.


## 20. Client mods

Scripts in `clientmods/<name>/init.lua` that run only in the player's own game. [L10](#l10-client-mods-scripts-for-your-own-game) explains the idea and the server rules. This is the complete API.

**Folders and loading:**
- `clientmods/<name>/init.lua` is a client mod. They load alphabetically after the game's mods; `depends = other` in its `mod.conf` loads it after another client mod.
- **Where the folder is:** `clientmods/` goes next to `mods/`. Inside `mods/` (`mods/clientmods/`) or next to the game's `.exe` also works. The console says which folder it uses (`[Client mods] Folder: ...`) and how many client mods it found. The Mods screen's **Client Mods Folder** button opens it. Client mods are never run as game mods, even inside `mods/`.
- Pictures in the mod's folder (any subfolder) can be drawn by name: `ui.draw_image("map_frame.png", ...)`. Sounds in the folder or its `sounds/` play by name.
- **Off until switched on.** The Mods screen lists client mods (marked *Client mod*) with an Enable button, like other mods, and the change applies after a restart. It's saved in `clientmods/mods.conf` as `load_mod_<name> = true`. For Lua menus, `engine.list_mods()` lists them with `client = true` and id `client:<name>`, and `engine.set_mod_enabled("client:<name>", on)` switches one.
- `settings.txt`: `client_mods = false` switches them all off.
- Saved data goes in `clientmods/_storage/`.

**Callbacks.** Each takes a function and can be used any number of times by any number of mods:

| Function | Your function gets | When |
|---|---|---|
| <a id="fn-client-register_on_update"></a>`client.register_on_update(fn)` | `dt` | every frame while you're in a world |
| <a id="fn-client-register_on_hud"></a>`client.register_on_hud(fn)` | `W, H` | every frame, to draw with `ui.*`, on top of the game's HUD |
| <a id="fn-client-register_on_key"></a>`client.register_on_key(fn)` | `key, action, mods` | a key pressed or released while playing. Compare with `ui.keys.M`, `ui.keys.F4`, `ui.keys["1"]`... and `ui.actions.PRESS`. You can't take the key away from the game. |
| <a id="fn-client-register_keybind"></a>`client.register_keybind(id, { label, default }, fn)` → `{ key(), name() }` | `fn(action, mods)` | a control the player can change. It is listed in **Settings > Controls**, under your mod's title, like the game's own controls (click it, press a new key; a key used twice is shown in red; Reset All puts it back). `id` is a short name without spaces or `/`; `label` is the text in the list; `default` is a key (`ui.keys.V`). `fn` is called with `ui.actions.PRESS`, `RELEASE` or `REPEAT` whenever the player's key for it is pressed (only while playing, like `register_on_key`). The returned `key()` is the key code now and `name()` its name (`"V"`), for hints like "Hold V to talk". The choice is kept in the mod's storage. Keyboard keys only; Escape is reserved. |
| <a id="fn-client-register_on_chat_message"></a>`client.register_on_chat_message(fn)` | `text` | every line added to chat (not those your client mods write) |
| <a id="fn-client-register_on_right_click_block"></a>`client.register_on_right_click_block(fn)` | `x, y, z, block` | you right-click a block |
| <a id="fn-client-register_on_dig_block"></a>`client.register_on_dig_block(fn)` | `x, y, z, block` | you break a block |
| <a id="fn-client-register_on_join"></a>`client.register_on_join(fn)` | `{ mode, address, world }` | you enter a world (`mode` = `"singleplayer"`, `"lan_host"` or `"server"`). Use it to load per-world data. |
| <a id="fn-client-register_on_leave"></a>`client.register_on_leave(fn)` | | you leave it |
| <a id="fn-client-register_chat_command"></a>`client.register_chat_command(name, { params, description, func })` | `param` (the text after the name) | you type `.name ...` in chat. Return `true, "message"` or `false, "error"` to answer. |

**Keys a client mod just checks.** A mod does not have to use `register_keybind` for the player to move its keys. The engine notes every key a client mod looks up in `ui.keys` (`local KEY = ui.keys.G`, `key == ui.keys.F7`) and lists it in **Settings > Controls** under the mod's title as *Uses the "G" key*. If the player picks another key there, the engine swaps the keys before the mod sees them: pressing the new key reaches the mod as the old one, and the old key no longer reaches that mod (the game itself is not affected). The mod needs no changes. Keys registered with `register_keybind` are listed once, with their label, and keys the mod only uses as a `default` are not listed twice. Only keys looked up through `ui.keys` are noticed (a mod that compares with a bare number, like `key == 71`, is not), and this is for client mods only.

<a id="client-screens"></a>**Screens and server messages for client mods.** A client mod can open its own screen, with the game paused and the mouse free (the way the pause menu works), and can receive the messages the server's mods send.

```lua
client.register_screen("notes", {
    render = function(W, H)                      -- every frame while it is open; draw with ui.*
        ui.draw_rect(0, 0, W, H, 0, 0, 0, 0.5)
        ui.draw_text("Hello", 20, 40, 1, 1, 1, 1, 1)
    end,
    click  = function(x, y, W, H) ... end,       -- a left click
    key    = function(key, action, mods) return false end,   -- true if the screen used the key (Escape always closes)
    scroll = function(dy) end,
    on_close = function() end,                   -- closed (by you or by Escape)
})
client.register_keybind("notes", { label = "Notes", default = ui.keys.N }, function(action)
    if action == ui.actions.PRESS then client.open_screen("notes") end
end)
client.register_on_server_message(function(channel, data) ... end)   -- engine.send_to_player / send_to_all
```

| function | |
|---|---|
| `client.register_screen(name, { render, click, key, scroll, on_close })` | `render(W, H)` is required, the rest are optional. A screen that raises an error is closed and the error is shown in chat. |
| `client.open_screen(name)` → `true` | pause the game, free the mouse and show it (only while playing; `false` otherwise). Opening another replaces it. |
| `client.close_screen()`, `client.is_screen_open([name])` | close it and give the game back; is it open |
| `client.register_on_server_message(fn)` | `fn(channel, data)`: a message the server's mods sent this player (`engine.send_to_player(name, channel, data)` or `send_to_all`). `data` is text. |

**The title screen** (`mods/base/main_menu.lua`) is drawn by Lua; the engine is its backend. The engine finds the games and loads their pictures, draws the game's rotating panorama behind the menu, and carries out what the buttons do. `main_menu.lua` decides what it looks like: the top bar with the game selector, the logo and its splash, the stack of buttons, the Language / Textures / Mods buttons, the footer and the "new version" line. A game or install without the file gets the engine's own title screen, exactly as before.

```lua
main_menu.add_button{ id = "wiki", label = "Wiki", action = function() ... end, before = "credits" }
main_menu.remove_button("quit")
main_menu.copyright = "My Game Studio 2026"
main_menu.theme.splash = { 1, 0.6, 0.2, 1 }
-- change the layout or the drawing: replace a function of the same name
function main_menu.layout(W, H, games, selected) ... return rectangles ... end
function main_menu.draw_logo(W, H, L, game) ... end
-- ...or draw the whole screen yourself:
function render_main_menu(W, H) ... end
function handle_main_menu_click(mx, my, W, H) ... end
```

| function | |
|---|---|
| `main_menu.buttons`, `main_menu.top_right`, `main_menu.add_button(def)`, `main_menu.remove_button(id)` | the buttons (`{ id, label_key, label, action }`; `action` is a menu action below or a function) |
| `main_menu.layout`, `draw_scene`, `draw_bar`, `draw_logo`, `draw_buttons`, `draw_footer` | the parts of the screen, each replaceable. `draw_scene` is the sky and hills shown when a game has no panorama. |
| `engine.menu_action(id)` → `true` | what a button does: `"play"` (the world list), `"multiplayer"`, `"settings"`, `"mods"`, `"language"`, `"texturepacks"`, `"update"` (opens the new version's download page), `"quit"` |
| `menu.get_menu_games()` | `{ { folder, title, author, description, header, icon, has_panorama, splashes }, ... }`: the games as the title screen lists them (`header` and `icon` are picture paths for `ui.draw_image`) |
| `menu.select_game(index)` → `true` | pick a game (an index in that list) |
| `render_main_menu(W, H)`, `handle_main_menu_click(mx, my, W, H)` | the hooks; the engine has already drawn the panorama when `render_main_menu` runs |

**How long the loading screen waits.** The world is entered only once the chunks around the player are generated, meshed and uploaded, out to the **render distance** (it used to be just the 5 × 5 chunks beside the spawn). The loading screen counts them ("163 / 441 chunks"). In `settings.txt`, `preload_radius = auto` (the default) waits for the whole render distance; a number from 2 to 16 waits for fewer, letting the player in sooner with the far chunks still arriving. It gives up and lets the player in after 25 seconds without a new chunk becoming ready, or after 2 minutes in all.

**The loading screen** (`mods/base/loading.lua`) is shown while a world opens, a server is joined and the spawn area builds. The engine draws the game's rotating panorama behind it (when the game has one) and calls `render_loading(W, H)` every frame. The stock screen shows the world's name and the game's name under a bobbing block, what the game is doing ("Loading terrain", "Building the landscape", "Placing you in the world", or "Joining <server>"), a progress bar made of grass blocks that fill one by one, and a **Did you know?** tip that changes every seven seconds. Tips can name the player's own keys: `{key:sprint}` becomes whatever key they chose for sprinting.

```lua
loading.register_tip("Hold {key:sprint} to run; {key:sneak} keeps you on the edge.")   -- a game's own tips come first
loading.set_icon("core_blocks:grass")                    -- the block that bobs (default: grass, dirt or stone)
loading.theme.accent = { 1.0, 0.6, 0.2 }                 -- colours: bar_fill, bar_top, bar_empty, card, accent, title, muted
loading.stage_text = function(info) return "Waking the golems" end   -- your own status line
function render_loading(W, H) ... end                     -- or draw the whole screen yourself
```

| function | |
|---|---|
| `engine.get_loading_info()` | `{ progress 0..1, elapsed (seconds), world, game (folder), multiplayer, address, spawn_placed, spawn_waiting, reloading, backdrop }`: what a loading screen shows. `backdrop` says the panorama is drawn behind you; `spawn_waiting` says the ground can't be loaded yet (Esc leaves). |
| `loading.register_tip(text)`, `loading.set_icon(block)`, `loading.theme`, `loading.stage_text(info)`, `loading.tips()` | the stock screen's knobs |
| `render_loading(W, H)` | the hook; a game without it gets the engine's plain fallback |

**Reloading, and client mods a server provides.** Switching a client mod on or off on the **Mods** screen takes effect **at once**: the engine reloads the client mods (they start over, as if you had just joined; their storage is kept), so there is no restart. The same reload happens when a server's mods arrive or go away.

A **server** can give every player its own client mods. Put them in the dedicated server's `clientmods/` folder, laid out like a player's own `clientmods/` (one folder per mod, each with an `init.lua`, plus `mod.conf`, pictures, sounds, more Lua files). When a player joins, the game asks the server for its mods, downloads what it doesn't have yet (anything that changed is fetched again; the rest comes from `clientmods/_server/<server>/` on the player's computer), and runs them for that session only. When the player leaves, they are gone again. They run in the same sandbox as the player's own client mods and under the same rules the server sets for them (`client_mods` rules: a server that switches client mods off switches these off too). Edit the folder while the server runs and players get the new files within about 20 seconds of joining again.

- **Limits:** up to 200 files, 2 MB each and 16 MB together, of type `.lua .json .txt .conf .png .ogg .wav`, with plain relative names (letters, digits, `_ - .`). The game checks every file against its SHA-256 checksum.
- **The player decides.** The first time, the game says in chat what the server offers and how big it is, and the player answers `.servermods yes` or `.servermods no` (it remembers per server; `.servermods forget` makes it ask again). The setting `server_client_mods = ask | always | never` in `settings.txt` decides for every server (`ask` is the default).
- A player's own mod with the same name wins over the server's.
- A **hosting** player (in-game LAN host) doesn't send their own `clientmods/` folder to the people who join, only dedicated servers do.

**Controls from game mods.** Game mods have the same thing in the `keybinds` library (`mods/base/keybinds.lua`), built on the `on_key(key, action, mods)` hook the engine calls for every key pressed or released while playing (not in a menu, not while typing in chat):

```lua
keybinds.register("open_pack", { label = "Open Backpack", default = ui.keys.B, category = "Backpacks" },
    function(action, mods)
        if action == ui.actions.PRESS then open_backpack() end
    end)
```

The player changes the key in **Settings > Controls**, under the `category` heading (default "Mods"); the choice is kept in `settings.txt` (`ui_kb_<id>`).

| function | |
|---|---|
| `keybinds.register(id, { label, default, category }, fn)` → `{ key(), name() }` | add a control. `id`: letters, digits and `_`, unique to your mod. `fn(action, mods)` gets `ui.actions.PRESS`, `RELEASE` or `REPEAT`. |
| `keybinds.get(id)`, `keybinds.name(id)` | the key code now, and its name (`"B"`) for hints |
| `keybinds.set(id, key)` → `true` \| `false, why`, `keybinds.reset()` | change one, or put every control back (Reset All does this) |
| `keybinds.list()` | the controls, as the Controls screen reads them |
| `on_key(key, action, mods)` | the hook itself, if you want every key. Chain it like the other hooks (`local previous = on_key` ... `if previous then return previous(...) end`). |

**Reading the world** (limited by the server's block range; nil when out of range or not loaded):
- <a id="fn-client-get_block"></a>`client.get_block(x, y, z)` returns name, meta.
- <a id="fn-client-get_surface"></a>`client.get_surface(x, z)` returns y, name: the highest block in that column, for maps.
- <a id="fn-client-get_light_level"></a>`client.get_light_level(x, y, z)` returns 0–15, like `engine.get_light_level`.
- <a id="fn-client-get_block_color"></a>`client.get_block_color(name)` returns r, g, b (0–1): the average colour of the block's top picture, for maps.
- <a id="fn-client-get_block_def"></a>`client.get_block_def(name)` and <a id="fn-client-list_blocks"></a>`client.list_blocks()` work like the `engine.` ones.

**You and the game:**
- <a id="fn-client-get_player_state"></a>`client.get_player_state()`, <a id="fn-client-get_player_position"></a>`client.get_player_position()`, <a id="fn-client-get_player_name"></a>`client.get_player_name()`, <a id="fn-client-is_creative"></a>`client.is_creative()`, <a id="fn-client-is_left_handed"></a>`client.is_left_handed()`, <a id="fn-client-get_dig_progress"></a>`client.get_dig_progress()`: the same as the `engine.` versions.
- <a id="fn-client-get_hotbar_slot"></a>`client.get_hotbar_slot(i)` returns name, count; <a id="fn-client-get_active_slot"></a>`client.get_active_slot()`; <a id="fn-client-get_hotbar_size"></a>`client.get_hotbar_size()`.
- <a id="fn-client-get_time"></a>`client.get_time()` returns the time of day (0–1, as `sky.get_time`). <a id="fn-client-key_name"></a>`client.key_name(code)` returns a key's name.
- <a id="fn-client-get_players"></a>`client.get_players()` returns other players `{ name, x, y, z, yaw }`. It's empty if the server doesn't allow it.
- <a id="fn-client-get_server_info"></a>`client.get_server_info()` returns `{ mode, address, world }`. <a id="fn-client-get_rules"></a>`client.get_rules()` returns `{ allowed, chat, players, block_range, messages }`.

**Chat:**
- <a id="fn-client-display_chat_message"></a>`client.display_chat_message(text [, r, g, b])` shows a line in your own chat (nobody else sees it).
- <a id="fn-client-send_chat_message"></a>`client.send_chat_message(text)` sends chat, or a `/command`, as if you typed it. It returns false when the server doesn't allow it.

**Talking to the server's mods:**
- <a id="fn-client-send_to_server"></a>`client.send_to_server(channel, data)` → `true`, or `false, why`: a message to the server's mods, like [`engine.send_to_server`](#fn-engine-send_to_server) from a game mod. They get it in [`on_mod_message`](#fn-hooks-on_mod_message), from this player, and check it like anything else a player's game sends. The same channel names and limits (4 KB, 20 a second); only if the server allows it (`client_mods_messages`). In singleplayer it reaches your own world's mods.

<a id="network-input"></a>**Network input** (data from other programs: lighting software's Art-Net, a stream deck, a sensor...). Off until the player turns it on in **Settings > Network > Network input** (shown with **Advanced** on):

| choice | |
|---|---|
| Off (the default) | nothing can be received |
| This computer | only from programs on the same PC (127.0.0.1) |
| Network | from any network card: other devices and PCs. The system may ask to let the game through the firewall. |

Only on the ports the player allows: `udp_ports = 6454` in `settings.txt` (comma-separated; 6454, Art-Net's, unless changed). Up to 4 at once. Mods can't turn it on, choose other ports, or reach the network any other way, and game mods and servers have no network input at all.

| function | |
|---|---|
| <a id="fn-client-udp_listen"></a>`client.udp_listen(port)` | starts receiving UDP packets on that port: `true`, or `false, why` (off, a port the player doesn't allow, in use by another program) |
| <a id="fn-client-udp_receive"></a>`client.udp_receive(port [, max])` | the packets that came since the last call, oldest first: `{ { data, from, port, time }, ... }`. `data` is the packet's bytes as a string (read it with `string.byte`); `from` and `port` are the sender's address and port. At most 256 are kept per port; older ones are dropped if nobody reads them. |
| <a id="fn-client-udp_reply"></a>`client.udp_reply(port, address, to_port, data)` | sends a packet back, for protocols that answer "who's there?": only to an address that sent this port a packet in the last 10 seconds, at most 1472 bytes and 20 a second. `true`, or `false, why`. |
| <a id="fn-client-udp_status"></a>`client.udp_status()` | `{ mode = "off" \| "local" \| "network", ports = { allowed }, listening = { ports }, received, error }` |

Packets are only ever data: nothing in them is run.

**Your mod:**
- <a id="fn-client-get_mod_storage"></a>`client.get_mod_storage()`, called while your mod loads, returns storage kept between sessions: `s:get(key)`, `s:set(key, value)` (nil removes), `s:get_string`, `s:get_int`, `s:get_float`, `s:get_keys()`. Values are text.
- <a id="fn-client-dofile"></a>`client.dofile("file.lua")` runs another file of your mod, while it loads, and returns what it returns.
- <a id="fn-client-get_current_modname"></a>`client.get_current_modname()` (while loading), <a id="fn-client-get_modpath"></a>`client.get_modpath([name])`, <a id="fn-client-get_mod_names"></a>`client.get_mod_names()`.

**Also there:** `ui.*` (all the drawing functions, `ui.keys` and `ui.actions`), `sound.play` / `stop` / `fade` / `set_gain` / `set_pitch` / `set_position` / `is_playing` / `exists` / `get_volume`, `print`, and Lua's `string`, `table`, `math`, `utf8`, and `os.time` / `clock` / `date`.

**Server settings** (`server.conf`, then type `reload` in the server window):
```text
client_mods = true                 # false: players' client mods don't run here
client_mods_chat = false           # may they send chat and commands for the player?
client_mods_players = true         # may they see other players?
client_mods_block_range = 64       # how far they can read blocks (0 = any distance)
client_mods_messages = true        # may they send messages to this server's mods (client.send_to_server)?
```
For a LAN game, the host's `settings.txt` can set the same keys with `lan_` in front (`lan_client_mods_chat = false`...). A game mod running on the server can also change the rules with `engine.set_shared("engine:client_mods", "allowed=1;chat=0;players=1;range=32")`.

## 21. Online content

Mods can show content that lives online, on **GitHub** (raw files or GitHub Pages) or on sites the player approved: news, changelogs, server lists, pictures, sounds. You change the file on GitHub and every player sees the new version, **without a new mod download**. It's the same idea as an in-game news feed.

**It's data only.** The engine never runs anything it downloads. Mods get JSON as Lua tables, text as strings, pictures to draw with `ui.draw_image`, and sounds to play with `sound.play`. Your mod's own code decides what to do with them.

### Setting it up

1. Put your files in a GitHub repository, for example `news.json` and `banner.png` in `you/mymod-content`.
2. Say where your mod's content lives, in its `mod.conf`:
   ```text
   remote_sources = https://raw.githubusercontent.com/you/mymod-content/main/
   ```
   Several sources are separated by commas. A mod can only download from below its own sources. On GitHub a source must name the owner and the repository, so no mod can claim all of GitHub.
3. Load it:

```lua
-- A news board that keeps itself up to date
local news, banner

-- Checked every 2 minutes; the callback runs straight away, then only when the file changed
remote.watch("https://raw.githubusercontent.com/you/mymod-content/main/news.json", 120, function(r)
    if r.ok then news = r.data else print("news: " .. r.error) end
end)

remote.fetch("https://raw.githubusercontent.com/you/mymod-content/main/banner.png", function(r)
    if r.ok then banner = r.image end
end)

local previous_hud = render_hud
function render_hud(W, H)
    if previous_hud then previous_hud(W, H) end
    if banner then ui.draw_image(banner, 20, 20, 256, 64) end
    if news then
        for i, item in ipairs(news.items or {}) do
            ui.draw_text(item.title, 20, 100 + i * 24, 0.6)
        end
    end
end

-- A "Refresh" button on your screen: ask GitHub now; the watch above hears about changes
local function on_refresh_clicked()
    remote.refresh("https://raw.githubusercontent.com/you/mymod-content/main/news.json")
end
```

### Functions

| function | |
|---|---|
| <a id="fn-remote-fetch"></a>`remote.fetch(url, callback [, options])` | Downloads (or takes from the cache) and calls `callback(result)` when it's ready. Returns an id, or `nil, error` right away (for example, the URL isn't in your `remote_sources`). `options.max_age = 30`: a copy checked less than this many seconds ago is used without asking the site; `options.refresh = true` always asks. |
| <a id="fn-remote-watch"></a>`remote.watch(url, seconds, callback)` | Calls `callback(result)` once straight away, then again **only when the content changes**. It checks every `seconds` (at least 10). Returns an id, or `nil, error`. |
| <a id="fn-remote-unwatch"></a>`remote.unwatch(id)` | stops a watch |
| <a id="fn-remote-refresh"></a>`remote.refresh(url)` | checks now (for a Refresh button). Watches of that URL are told if it changed. |
| <a id="fn-remote-get_cached"></a>`remote.get_cached(url)` | the cached copy as a result table, or `nil`, without any network use. Lets you show the last version instantly while a fresh check runs. |
| <a id="fn-remote-check_url"></a>`remote.check_url(url)` | `true`, or `false, why`: may your mod use this URL? |
| <a id="fn-remote-is_available"></a>`remote.is_available()` | `true`, or `false, why` (switched off in the settings, or a build without HTTPS) |
| <a id="fn-remote-null"></a>`remote.null` | stands for JSON `null` inside arrays (in objects, `null` fields are simply missing) |

**The result table:** `ok`, `url`, `kind` (`"json"`, `"text"`, `"image"` or `"audio"`), `changed`, `from_cache`, `stale` (the site couldn't be reached, so this is the last good copy), `status`, `error`, plus the content:

| kind | file names | you get |
|---|---|---|
| `json` | `.json` (or no extension and the text is JSON) | `result.data`: Lua tables |
| `text` | `.txt` `.md` `.csv` `.tsv` (or no extension) | `result.data`: a string |
| `image` | `.png` `.jpg` `.jpeg` (up to 4096 × 4096, 8 MB) | `result.image`: give it to `ui.draw_image` |
| `audio` | `.ogg` `.wav` (up to 16 MB) | `result.sound`: give it to `sound.play` |

JSON and text can be up to 4 MB each; JSON can nest at most 64 levels deep.

### How updates reach players

- Every file is kept in a cache, together with the version GitHub gave it. Checking again only asks "has it changed?". If not, nothing is downloaded, and it works offline with the last copy (`stale = true`).
- A new version gets a new cache file, so pictures and sounds update on screen too.
- **GitHub itself caches files for a few minutes.** After you push a change, raw files can take up to about 5 minutes to change (GitHub Pages up to about 10). Players' games see it on the first check after that. A watch every 1–5 minutes is plenty. Checking more often doesn't make GitHub any faster.
- Each mod may make at most 120 requests a minute.

### Which sites

- **Always allowed:** `raw.githubusercontent.com`, `gist.githubusercontent.com` and `<name>.github.io` (GitHub Pages).
- **Other sites:** only if the player lists them in `settings.txt`: `remote_domains = example.com, cdn.mysite.org`. On a dedicated server, the owner does this in `server.conf`. A domain also allows its subdomains.
- **Switch it all off:** `remote_content = false`, in `settings.txt` or `server.conf`.

### Safety: why players can trust it

The engine treats everything online as untrusted:

- **Nothing downloaded ever runs.** Lua, JavaScript, DLLs, EXEs, shell scripts, Java, WebAssembly and HTML can't be downloaded at all (`.lua`, `.js`, `.exe`, `.dll`, `.sh`, `.bat`, `.ps1`, `.jar`, `.html` and similar are refused before connecting).
- **Files are checked by what they contain, not their name.** A program renamed to `picture.png` or `data.json` is refused (Windows, Linux and macOS programs, scripts starting with `#!`, compiled Lua, ZIP/JAR archives, WebAssembly, Office files with macros). Pictures and sounds must really be PNG/JPEG/OGG/WAV, and text must be valid UTF-8.
- **Downloaded text can't be turned into code.** `load()` refuses any downloaded text or JSON string, whole or piece by piece. Downloads are kept in a cache folder outside every mod folder, so `require` and `dofile` can't reach them either.
- **Strict addresses.** HTTPS only, on the normal port, to approved domains only. No IP addresses, `localhost` or local network names, no `user:password@`, and no `..` or encoded slashes to escape your mod's folder. A redirect is only followed to the same site, and only after being checked again.
- **Limits:** file sizes, picture sizes, JSON depth, requests per minute, and a time limit on your callbacks (like other mod events).

`remote.*` isn't available to client mods or world generation.

## 22. Dimensions

A world has the **overworld** and any number of other dimensions that mods register. They work however your game likes: low gravity, its own respawn rules, staying loaded, any sky. Each is a world of its own: its own chunks, terrain generator, light, sky and mobs. Players go between them, and different players can be in different dimensions at the same time. The dimensions belong to the world: everyone on it shares them, and they're saved inside it.

### 22.1 Registering a dimension

<a id="fn-dimensions-register"></a>`dimensions.register(name, def)`, in a mod's main file (it runs in every Lua: the game's, the server's, and the world generator threads'). The name is `"yourmod:name"` (lower case, digits, `_`). Everything in `def` is optional:

| field | default | what it does |
|---|---|---|
| `generate_chunk(chunk, cx, cz, seed)` | an empty void | builds a new chunk, like the overworld's [`generate_chunk`](#fn-hooks-generate_chunk). Runs on the generator threads. |
| `has_skylight` | `true` | sunlight lights it. `false`: only blocks give light (lava, torches). |
| `has_ceiling` | `false` | a roof over everything: no weather is drawn |
| `ultrawarm` | `false` | water shouldn't exist here (it boils away). The engine reports it; your bucket mod refuses water when `dimensions.get(dimensions.current()).ultrawarm`. |
| `natural` | `true` | compasses, clocks and sleeping work normally. Your game reads it. |
| `bed_works`, `respawn_anchor_works` | `true`, `false` | whether beds / respawn anchors set a spawn point here (your game reads them) |
| `coordinate_scale` | `1` | how far one block here is in overworld blocks. Portals scale by it: 8 means 1 block here = 8 in the overworld. |
| `ambient_light` | `0` | the darkest it gets (0..1). 0.1 is like the Nether. |
| `logical_height` | `256` | portals and teleports stay below this |
| `fixed_time` | none | the sky stays at this time of day (0..1) |
| `effects` | `"overworld"` | how the sky looks: `"overworld"` (sun, moon, stars, clouds, weather), `"nether"` (no sky, only fog), `"end"` (a dark sky) |
| `fog_color`, `sky_color` | | `"#rrggbb"` or `{ r, g, b }`: the fog, and the sky for `"end"` |
| `caves` | `false` | the engine's cave carver runs here (the overworld's caves) |
| `terrain_version` | `0` | like the overworld's [`terrain_version`](#fn-hooks-set_world_seed): raise it when the terrain changes, and untouched old chunks are made again |
| `gravity` | `1` | times the overworld's gravity, for players and mobs: `0.4` is floaty, `2` heavy, `0` none |
| `respawn` | `"overworld"` | where players who die here respawn: `"overworld"`, `"here"` (this dimension's `spawn`), or another dimension's name |
| `spawn` | `{ x = 0.5, y = 80, z = 0.5 }` | where players arrive when no position is given (`set_player_dimension` without x, y, z; respawning here; portals with `destination = "spawn"`) |
| `unload_after` | `30` | seconds with nobody in it before it's saved and unloaded. `-1`: it stays loaded. |
| `sky` | from `effects` | `{ sky = true, sun = true, moon = true, clouds = true, weather = true }`: what's drawn overhead, each on its own. `effects` sets them all (on for `"overworld"`, off for `"nether"` and `"end"`); with `has_ceiling`, weather is off unless `weather_under_ceiling = true`. |
| anything else | | yours: `dimensions.get(name)` returns every field you gave, for your own mods' rules (`hostile = true`, `music = "..."`) |

- <a id="fn-dimensions-get"></a>`dimensions.get(name)` → its settings as a table (`nil` if there's no such dimension); `dimensions.list()` → every name, `"overworld"` first; `dimensions.exists(name)`.

### 22.2 Where code runs

Everything the engine runs for a player, a block or a mob runs **in its dimension**: [`engine.set_block`](#fn-engine-set_block), `get_block_name`, `get_metadata`, fluids and the rest act on that dimension's world. `on_block_placed` from a player in another dimension, a mob's `on_step` there, an ABM there: all of them change that dimension: code acts where it runs.

| function | |
|---|---|
| <a id="fn-dimensions-current"></a>`dimensions.current()` | the dimension this code runs in (`"overworld"` or `"mod:name"`) |
| <a id="fn-dimensions-run_in"></a>`dimensions.run_in(dimension, fn, ...)` → fn's first result | runs `fn` with world functions acting in that dimension (it's loaded first if nobody's there) |
| <a id="fn-dimensions-load_area"></a>`dimensions.load_area(dimension, x, z [, radius])` → true | loads (or generates) the chunks within `radius` blocks (16; at most 64) of x, z, now: for reading or building somewhere nobody is |

On the server, `on_update` runs in the overworld; in a player's own game, in that player's dimension.

### 22.3 Players

Where the world runs (the server; singleplayer and the host):

| function / hook | |
|---|---|
| <a id="fn-engine-set_player_dimension"></a>`engine.set_player_dimension(name, dimension, x, y, z)` → true | sends a player to a dimension, at x, y, z there. Their game shows a fresh world: its chunks arrive like when joining. |
| <a id="fn-engine-get_player_dimension"></a>`engine.get_player_dimension(name)` | `"overworld"` / `"mod:name"`, or `nil` if they aren't online. `engine.get_online_players()` and `get_player_info` have `dimension` too. |
| <a id="fn-hooks-on_player_change_dimension"></a>`on_player_change_dimension(name, from, to)` | after a player went to another dimension (runs in `to`) |

In a player's own game: <a id="fn-hooks-on_dimension_change"></a>`on_dimension_change(to, from)` runs when their player is in another dimension (change the music, the HUD...), and `dimensions.current()` says where they are.

**How it works:**
- Players only see the players and mobs in their own dimension. The player list still shows everyone.
- Each loaded dimension runs on its own: fluids, falling blocks, block modifiers, random ticks and mobs. A dimension nobody is in (and no mod has asked for) is saved and unloaded 30 seconds later, and waits, frozen, until someone comes back.
- A player's dimension is saved with them, so they come back where they left: `world.dat` in singleplayer, `players/<name>.txt` on a server.
- Respawning (`engine.respawn_player(x, y, z [, dimension])`, the server's `/respawn`): a saved spawn point first (it may end with a dimension name, like a respawn anchor's), else where the dimension you died in sends you: its `respawn` (the overworld unless it says otherwise).
- Mobs: `entities.register_spawn{ ..., dimensions = { "mod:name" } }` (or `"*"`). Without it, a mob spawns only in the overworld. `self:get_dimension()` and `self:set_dimension(dim, x, y, z)` move one between dimensions.

### 22.4 Portals (`portals`)

<a id="fn-portals-register"></a>`mods/base/portals.lua` is an API for any portal you can think of. Nothing is fixed: the frame, which way it faces, where it takes you, whether it links to a portal at the other end, how long you stand in it, who may use it. Each is a setting or your own function. Only `block`, `from` and `to` are needed:

```lua
-- An underworld portal: lit obsidian frames, 4 seconds in, 1:8, linked or built at the other end
portals.register("mymod:portal", {
    frame = "obsidian", block = "mymod:portal",
    from = "overworld", to = "mymod:depths",          -- (mymod:depths has coordinate_scale = 8)
    igniters = { "flint_and_steel" },
    delay = 4, creative_delay = 0, cooldown = 0, mob_cooldown = 15,
})

-- A flat pad: stand on it for a second, arrive at the sky's spawn. One way, players only.
portals.register("mymod:sky_pad", {
    frame = "basalt", block = "mymod:pad", orientations = { "y" },
    min_size = { 3, 3 }, max_size = { 3, 3 },
    from = "overworld", to = "mymod:sky", one_way = true,
    destination = "spawn", arrive = "exact", delay = 1, mobs = false,
    can_use = function(name, trip) return engine.get_storage("boss_beaten:" .. name) == "yes" end,
})

-- A doorway made by code (no frame): the same place in a mirror world, at once
portals.register("mymod:mirror", { block = "mymod:door", from = "overworld", to = "mymod:mirror",
                                   destination = "same", min_size = { 1, 2 } })
portals.create("mymod:mirror", "overworld", 100, 64, 20, "x", 1, 2)
```

| setting | default | |
|---|---|---|
| `block` | (needed) | the portal block. Register it `transparent = true, walkable = false`. Its metadata is which way it faces: 0 along x, 4 along z, 2 flat. |
| `from`, `to` | (needed) | the two dimensions. `one_way = true`: it only goes from `from` to `to`. |
| `frame` | none | a block name or a list: what a frame is made of. Without one, portals only exist where your code makes them. |
| `orientations` | `{ "x", "z" }` | standing along x or z, and/or `"y"`: flat on the ground (you stand on it) |
| `min_size`, `max_size` | `{ 2, 3 }`, `{ 21, 21 }` | the inside, `{ width, height }`. A frame's corners may be left out. |
| `igniters` | none | items that light a frame when used on its inside |
| `delay`, `creative_delay` | `0`, `delay` | seconds standing in it before it takes you |
| `cooldown` | `1` | seconds after a trip before any portal takes that player again |
| `step_out` | `true` | you have to leave the portal you arrive in before it works |
| `destination` | `"scaled"` | where the trip aims: `"scaled"` (your x, z × the dimensions' `coordinate_scale`, or the portal's own `scale`), `"same"`, `"spawn"` (the other dimension's `spawn`), or `function(trip) return x, y, z end` |
| `arrive` | `"find_or_build"` | `"find_or_build"`: a portal of this kind near the aim, else a new one; `"find"`: one near it, else the aim itself; `"exact"`: the aim; or `function(trip) return x, y, z end` |
| `search_radius` | `"scaled"` | how far to look: a number, or `"scaled"` (128 ÷ the target's `coordinate_scale`, at least 16) |
| `build`, `build_radius` | `true`, `16` | the built-in builder: a frame (of the first frame block, the smallest size) on solid ground within `build_radius`, facing the way you came, else on a platform (y between 70 and `logical_height - 10`). Or `false`, or `function(trip)` that makes one and returns it (`portals.create` helps). |
| `mobs`, `mob_cooldown` | `true`, `15` | whether mobs go through, and how often each may |
| `can_use(name, trip)` | | `false` refuses it (`name` is nil for a mob) |
| `on_travel(name, trip)` | | after a player went through |

A `trip` is `{ name = the portal kind, player, entity, from, to, x, y, z (where it started), axis, aim_x, aim_y, aim_z }`: your `destination`, `arrive`, `build` and `can_use` functions get it.

| function | |
|---|---|
| `portals.register(name, def)` | a kind of portal |
| `portals.light(x, y, z [, name])` → true | lights a frame around x, y, z (where the world runs; in `dimensions.current()`) |
| `portals.create(name, dimension, x, y, z [, axis, w, h])` → shape | makes a portal by code, with its frame if the kind has one; x, y, z is its first inside block |
| `portals.remove(dimension, x, y, z)` | removes the portal with a block there |
| `portals.shape_at(name, x, y, z [, axis])` → shape | the inside of a frame of that kind there, or nil |
| `portals.find(dimension, x, y, z, radius [, name])` → shape | the nearest portal there (checked to still be there) |
| `portals.list(dimension)` | every portal in a dimension (`{ x, y, z, axis, w, h, name }`) |
| `portals.travel(player, name)` → true | sends a player through now |

Hook: `on_portal_travel(player, from, to, kind)`. Breaking a frame block or portal block breaks the portal (once its frame isn't whole). Each world's portals are kept in its mod storage, so linking survives restarts.

## 23. Trees and saplings

A tree is **data**: a table, or a `.json` file in your mod, that says what the trunk and the leaves are made of, how the trunk grows and how the leaves are laid out. The terrain plants it, a sapling grows into it, and your own code can grow one anywhere. The shape of a definition (trunk placer, foliage placer, providers) is the one tree definitions in the big block games use, so they carry over.

<a id="fn-trees-register_json"></a><a id="fn-trees-register"></a>
```json
{
  "name": "mymod:cherry",
  "trunk_provider": "log_cherry",
  "foliage_provider": { "weighted": [ { "block": "leaves_cherry", "weight": 4 }, { "block": "leaves_cherry_pink", "weight": 1 } ] },
  "dirt_provider": "dirt",
  "trunk_placer": { "type": "bending", "base_height": 4, "height_rand_a": 2, "bend_length_min": 1, "bend_length_max": 3 },
  "foliage_placer": { "type": "blob", "radius": 3, "height": 4, "offset": 0 },
  "can_grow_on": ["grass", "dirt", "coarse_dirt"],
  "sapling": { "block": "sapling_cherry", "description": "Cherry Sapling", "texture": "sapling_cherry.png", "growth_chance": 0.25 },
  "placement": [ { "biome": "meadow", "weight": 10 }, { "biome": "forest", "weight": 1 } ]
}
```

```lua
-- init.lua of your mod: read the file while the mod loads
trees.register_json("trees/cherry.json")
-- ...or give the same table in Lua
trees.register("mymod:cherry", { trunk_provider = "log_cherry", foliage_provider = "leaves_cherry" })
```

`engine.read_mod_file(name)` (and `structure.read_mod_file`) reads a `.json`, `.txt` or `.csv` file from the folder of the mod that is loading: text, or `nil` and why. It is data only, never run, at most 8 MB, and only inside your mod's folder. It works in every Lua state, so the world generator's threads read the same files. `require("json")` (`lualib/json.lua`, with the engine) turns the text into a table: `json.decode(text)` and `json.encode(value [, true])`.

**The definition.** Every key is optional.

| key | what it does |
|---|---|
| `trunk_provider`, `foliage_provider` | a block name, or `{ "weighted": [ { "block": "a", "weight": 3 }, ... ] }`, or a list of names (equally likely) |
| `trunk_placer` | `{ "type": ..., "base_height": 4, "height_rand_a": 2, "height_rand_b": 0 }`: the height is `base_height` plus a random 0 to `a` plus a random 0 to `b`. Types below. |
| `foliage_placer` | `{ "type": ..., "radius": 2, "height": 4, "offset": 0 }`. `radius` and `height` can also be `{ "min": 2, "max": 3 }`. Types below. |
| `dirt_provider` | the ground under the trunk (soil only: grass, dirt, coarse dirt) |
| `decorators` | extra steps: `{ "type": "alter_ground", "provider": "coarse_dirt", "radius": 2, "chance": 0.8 }`, or your own ([below](#fn-trees-register_decorator)) |
| `can_grow_on` | what a sapling can grow on (default: grass, dirt, coarse dirt, snowy grass, podzol) |
| `sapling` | `block`, `description`, `texture`, `growth_chance` (per random tick, default 0.25), `min_light` (default 9), `register = false` when the block exists already |
| `placement` | the biomes a world generator should plant it in, and how often among the trees of that biome (`weight`) |

**Trunk placers:** `straight`; `giant` (2 x 2); `forking` (leans over, like an acacia: `lean_start_min`, `branch_chance`); `bending` (a crooked trunk: `bend_length_min`, `bend_length_max`); `fancy` (tall, with branches that each carry leaves: `branch_count`, `branch_length`).
**Foliage placers:** `blob` (a round canopy: two narrow and two wide layers, corners often missing); `spruce` (a cone of narrowing layers); `pine` (a narrow one); `acacia` (flat and wide); `fancy` (a ball); `bush`; `dark_oak` (wide, low and dense: pair it with `giant`); `jungle`.

<a id="fn-trees-grow"></a><a id="fn-trees-can_grow"></a><a id="fn-trees-build"></a><a id="fn-trees-place_in_chunk"></a><a id="fn-trees-for_biome"></a><a id="fn-trees-pick"></a><a id="fn-trees-register_sapling"></a><a id="fn-trees-register_decorator"></a>
| function | |
|---|---|
| `trees.register(name, def)` | adds a tree from a Lua table (the same keys as the JSON) |
| `trees.register_json(file [, name])` | adds a tree from a `.json` file in your mod, while it loads. The name is the file's `"name"`. |
| `trees.grow(name, x, y, z [, { force = true, seed = n }])` | grows one in the world; `x, y, z` is the first trunk block (the air above the ground). `true`, or `false` and why ("it can't grow on stone", "something is in the way"). `force` skips the checks. Where the world runs. |
| `trees.can_grow(name, x, y, z)` | the checks alone |
| `trees.build(name, x, y, z [, seed])` | the blocks it would make: `{ { x, y, z, kind = "log" \| "leaves" \| "ground", block }, ... }`. The same tree from the same position every time. |
| `trees.place_in_chunk(chunk, cx, cz, name, x, y, z [, seed])` | in `generate_chunk`: writes the part of the tree inside that chunk. Call it from every chunk the tree reaches, the same way, and it comes out whole, with nothing cut at a chunk's edge. It works on the generator threads. |
| `trees.for_biome(biome)`, `trees.pick(biome, roll)` | the trees whose `placement` names that biome, and one of them chosen by a number from 0 to 1 |
| `trees.register_sapling(block, { tree = name, growth_chance, min_light, description, texture })` | a sapling that grows into the tree on random ticks, when there's light and room. It registers the block unless it exists. |
| `trees.register_decorator(type, function(ctx, deco) end)` | your own decorator: add blocks with `ctx.blocks[#ctx.blocks + 1] = { x = dx, y = dy, z = dz, kind = "log" \| "leaves" \| "ground", block = name }` (relative to the first trunk block) and use `ctx.r.float()` or `ctx.r.int(n)` for dice that give the same answer everywhere |
| `trees.list()`, `trees.get(name)`, `trees.exists(name)`, `trees.set_soft({ "name", ... })` | the registered trees; and which blocks a tree may grow into (air, plants and leaves by default) |

**Planting trees in a world generator.** Pick the trees of a biome and place each one from every chunk it can reach:

```lua
function generate_chunk(chunk, cx, cz)
    -- ... terrain ...
    for wx = cx * 16 - 6, cx * 16 + 21 do
        for wz = cz * 16 - 6, cz * 16 + 21 do
            if hash(wx, wz) < 0.03 then                       -- a tree stands here (your own dice)
                local name = trees.pick(get_biome(wx, wz), hash2(wx, wz))
                if name then trees.place_in_chunk(chunk, cx, cz, name, wx, surface(wx, wz) + 1, wz, world_seed) end
            end
        end
    end
end
```

`terrain_gen` (Craft & Ruin's terrain) does exactly this: its trees are the `.json` files in the `tree_types` mod, so adding a file and a line in that mod's `init.lua` is all it takes to plant a new tree.

## 24. Advancements

An advancement is a goal with a title, an icon and one or more **criteria**. A criterion is met when something happens that matches it: a block is broken, an item lands in the hotbar, the player enters a biome, or your own mod says so. When enough criteria are met the advancement is done: a toast shows, the player may get a reward, and it is remembered with the world. A parent makes a tree. `/advancements` opens the screen.

<a id="fn-advancements-register_json"></a><a id="fn-advancements-register"></a>
```json
{
  "parent": "mymod:story/root",
  "display": { "title": "Getting Wood", "description": "Collect some logs", "icon": "log_oak", "frame": "task", "hidden": false },
  "criteria": {
    "log": { "trigger": "inventory_changed", "conditions": { "item": "log_*" } }
  },
  "requirements": [ ["log"] ],
  "rewards": { "items": [ { "item": "bread", "count": 2 } ] }
}
```

```lua
advancements.register_json("advancements/getting_wood.json", "mymod:story/getting_wood")
-- or in Lua
advancements.register("mymod:story/root", { title = "My Mod", description = "Welcome", icon = "grass",
    criteria = { start = { trigger = "tick" } } })
```

**Fields.** `title`, `description`, `icon` (a block or item name), `frame` (`task`, `goal` or `challenge`: the toast says "Advancement made!", "Goal reached!" or "Challenge complete!"), `parent`, `hidden` (not shown until done), `announce = false` (no toast), `criteria`, `requirements`, `rewards`. Without `requirements`, every criterion is needed; `[["a", "b"], ["c"]]` means (a or b) and c. An advancement with no criteria is granted by hand.

**Built-in triggers** and the fields their `data` has:

| trigger | when | data |
|---|---|---|
| `block_broken`, `block_placed` | a player breaks or places a block | `block`, `x`, `y`, `z` |
| `inventory_changed` | the hotbar gets something | `item`, `count` |
| `item_used` | a right-click with an item | `item`, `block` |
| `location` | twice a second | `biome`, `dimension`, `x`, `y`, `z` |
| `tick` | once a second | `seconds` |
| anything else | `advancements.trigger` by your mod | whatever you give |

**Conditions** say what the data must be: a value must be equal; a list matches any of its values; text with `*` matches any ending (`"log_*"`); `{ "min": 3, "max": 9 }` is a range. A trigger of your own can have its own rule with `advancements.register_trigger(name, function(conditions, data) return bool end)`.

<a id="fn-advancements-trigger"></a><a id="fn-advancements-grant"></a><a id="fn-advancements-revoke"></a><a id="fn-advancements-reset"></a><a id="fn-advancements-has"></a><a id="fn-advancements-progress"></a><a id="fn-advancements-completed"></a><a id="fn-advancements-list"></a><a id="fn-advancements-get"></a><a id="fn-advancements-on_grant"></a><a id="fn-advancements-register_trigger"></a><a id="fn-advancements-open"></a>
| function | |
|---|---|
| `advancements.register(id, def)`, `advancements.register_json(file [, id])` | adds one (ids like `"mymod:story/root"`). `register_json` reads the file while the mod loads. |
| `advancements.trigger(player, trigger, data)` | something happened. `player` is a name, or `"*"` for the local player. Every criterion with that trigger whose conditions fit is met. |
| `advancements.grant(player, id [, criterion])` | meets a criterion, or all of them. `true` if it newly completed. |
| `advancements.revoke(player, id [, criterion])`, `advancements.reset(player)` | takes one back, or everything |
| `advancements.has(player, id)`, `advancements.progress(player, id)` | done?, and `done, total` requirement groups |
| `advancements.completed(player)`, `advancements.list()`, `advancements.get(id)` | the ids done; every id; one definition |
| `advancements.on_grant(function(player, id, def) end)` | runs when one is completed |
| `advancements.open()` | the screen (in the player's own game) |
| `advancements.set_screen(fn)` | your game draws the screen: `fn()` opens it, and `/advancements` and the pause-menu button use it |
| `advancements.view(id)` | `{ done, have, total }` for this player's own game, joined games included: what a screen of your own shows |

**Rewards.** `rewards.items = { { "bread", 3 } }` go to the local player (singleplayer or the host). `rewards.callback = function(player, id) end` runs for anyone: use it on a server.

**Where it works.** Where the world runs: singleplayer, a hosted game and a dedicated server. Progress is saved with the world, per player. On a server the player's game is sent its state to show on the screen, and toasts travel as [HUD pieces](#fn-hud-show). The block triggers come from the engine's hooks and know which player; the hotbar and location triggers watch the local player. For other players on a server, call `advancements.trigger(name, ...)` from your own server code.

**For operators.** `/advancement grant|revoke <player> everything`, `... only <id> [criterion]`, `... from <id>` (it and everything under it), `... until <id>` (it and everything leading to it), `... through <id>` (both). `/advancement grant <player> <id>` still works. Also `/advancement test <player> <id> [criterion]`, `list <player>` and `reset <player>`. The player may be `@s`, `@p` or `@a`, and an id may be shortened to its last part.

Craft & Ruin's advancements are the `.json` files in the `advancements_pack` mod (getting wood, a workbench, stone, saplings that grow, flowers, the deep sea, a mountain top and "Adventuring Time": every biome).

## Files a world carries

A world can hold data files of its own under `saves/<world>/data/`. A game can read them, never write them:

* `engine.read_world_data(name)` returns the text of `data/<name>`, or nil (not there, over 1 MB, or a name with `..`).
* `engine.list_world_data(sub)` returns the file names inside `data/<sub>`.

Both work where the world runs (singleplayer, host and dedicated server). A joined player has no world folder.

Also: a block whose `connects_to` includes `"solid"` now joins the back of stairs, which is a full face.

## 25. Languages

BlockSmith ships with languages for its own menus, and every game and mod can add its own texts in any language. A language is a `.json` file of `"key": "text"` lines named after its code (`en_us.json`, `es_es.json`, `fr_fr.json`). The player picks the language with `/language` (or a Language button in the settings); it is kept in `settings.txt`.

**What ships with the engine:** `mods/base/lang/` holds English (US), Spanish (Spain), French (France), German (Germany), Portuguese (Brazil) and **Pirate Speak** (`en_pt`, "English (Pirate)"). They cover the whole main menu: the title screen, Singleplayer (creating a world, deleting one, a world's mods), Multiplayer (servers, direct connect, the identity check), Settings (every tab, the controls' names), the Mods and Texture Packs screens, the pause menu, the language picker and the advancement toasts. Pirate Speak has every text; the four real languages have every label, but a few long help sentences are still English there. English is what everything falls back to, so a language file only needs the texts that differ. To add a language to the engine, copy `en_us.json`, translate the values and add its code to the list at the bottom of `lang.lua`.

**What a game or mod does:** put the texts in `lang/<code>.json` in the mod and read them while the mod loads:

```lua
-- init.lua of your mod
lang.add_files("lang", { "en_us", "es_es", "fr_fr" })     -- lang/en_us.json, lang/es_es.json, lang/fr_fr.json
```

```json
{
  "block.ruby_block": "Bloque de rubí",
  "ruby.greeting": "¡Hola, %s! Tienes %d rubíes.",
  "advancement.mymod:story/root.title": "Mi mod",
  "advancement.mymod:story/root.description": "Bienvenido"
}
```

```lua
chat.send("*", lang.t("ruby.greeting", engine.get_player_name(), 5))   -- in the player's language
```

**The `"strings"` section.** A screen written before the keys existed draws English texts exactly as they are in its code. A language file can translate those without touching the screen: put them in a `"strings"` section, the English text on the left. The screen passes every text through `lang.gettext`, and capitals work too (`"Movement"` also translates the heading `MOVEMENT`). A text with a name or a number in it is translated in two parts, the words and then the value (`tr("Playing as ") .. name`). The engine's own labels, like the controls' names ("Walk Forward"), are translated this way.

```json
{
  "language.name": "Español (España)",
  "strings": { "Settings": "Ajustes", "Walk Forward": "Avanzar" }
}
```

**Keys.** `block.<name>` and `item.<name>` give a block or item its name in that language (shown in the hotbar, inventories and tooltips: the engine swaps them in when the language changes). `advancement.<id>.title` and `.description` translate an [advancement](#24-advancements). `mod.<id>.title` and `.description` translate a mod's entry on the Mods screen, and `pack.<id>.title` and `.description` a texture pack's. `language.name` is the language's name for the picker. Every other key is yours: pick a prefix for your mod (`ruby.greeting`) so keys don't clash.

**Filling in.** `"%s"` and `"%d"` take the extra arguments in order, `"%1$s"` takes them by number (some languages need another word order), and `lang.t(key, { name = "Bob" })` fills `"{name}"`. `%%` is a percent sign.

**If there is no text.** The player's language is tried, then English, then `lang.t` gives the key itself (the console says which key is missing, once) and `lang.t_or(key, default)` gives your default.

<a id="fn-lang-gettext"></a><a id="fn-lang-t"></a><a id="fn-lang-t_or"></a><a id="fn-lang-has"></a><a id="fn-lang-add_file"></a><a id="fn-lang-add_files"></a><a id="fn-lang-add"></a><a id="fn-lang-translator"></a><a id="fn-lang-set"></a><a id="fn-lang-get"></a><a id="fn-lang-list"></a><a id="fn-lang-on_change"></a><a id="fn-lang-open_picker"></a>
| function | |
|---|---|
| `lang.t(key, ...)` | the text in the player's language |
| `lang.t_or(key, default, ...)` | the same, with your own default when there is none |
| `lang.gettext(text)` | a text exactly as a screen draws it, translated through the `"strings"` section (or as it is) |
| `lang.has(key)` | is there a text for it |
| `lang.add_file(file [, code])` | adds a language file of your mod (while it loads); the code is the file's name |
| `lang.add_files(dir, { "en_us", ... })` | adds `dir/<code>.json` for each code (one that doesn't exist is skipped, except English) |
| `lang.add(code, table)` | adds texts from a Lua table |
| `lang.translator(prefix)` | a `lang.t` that adds the front of every key: `local T = lang.translator("ruby.")` |
| `lang.set(code)`, `lang.get()` | changes the language (kept in `settings.txt`), and the code now in use |
| `lang.list()` | `{ { code = "es_es", name = "Español (España)" }, ... }` |
| `lang.on_change(function(code) end)` | runs when the language changes: rebuild anything you made once |
| `lang.coverage(code)` | how much of the base English texts a language has, as a whole percent |
| `lang.sample(code)` | the language's `"language.sample"` text, a line for previews |
| `lang.open_picker()` | the language screen (also `/language`; `/language es_es` sets it) |

**Where players choose.** The title screen has a **Language** button, and **Settings** has an **Accessibility** tab with a Language section. Both list every language the engine, the game and the mods have added, with how much of each is translated. A language shows its own name (`"language.name"`) and an optional `"language.sample"` line; the title screen's button and the tab take their label from `"menu.language"`.

**Translating your own screens.** Use `lang.t` where you draw text, every frame, not once at load (the language can change while the game runs): `ui.draw_text(lang.t("ruby.title"), ...)`. The engine's `mods_menu.lua`, `texture_packs.lua` and `world_select.lua` are examples. The engine's font draws Latin letters with accents (the languages of western Europe); other alphabets need a font with their letters.

**Still English.** The inventory and chat screens, the credits and the console's messages are not translated yet: they're drawn from fixed texts. To translate a screen like that, call `lang.gettext` on every text it draws (in its `text`, `text_width` and `fit` helpers) and add the texts to the `"strings"` section of each language.

`engine.read_mod_file`, `engine.set_title_labels({ singleplayer = ..., multiplayer = ..., settings = ..., credits = ..., quit = ..., texturepacks = ..., mods = ... })` and `engine.override_block(name, { description = ... })` are what the language support uses; you rarely need them yourself.

## 26. Explosions

An **explosion** is a blast with a power (its radius in blocks). It can break blocks, set fires, hurt and push mobs and players, and set off other explosive blocks. An **explosion component** is what you attach to a block or an item: which **triggers** set it off, and what the blast is like. The library is `explosions` (base mod, `explosions.lua`). Craft & Ruin's `explosives` mod (TNT, dynamite, powder keg) is a complete example.

```lua
explosions.register_block("mymod:tnt", {
    block = { texture = { top = "tnt_top.png", bottom = "tnt_bottom.png", sides = "tnt_side.png" }, description = "TNT", hardness = 0 },
    explosion = { power = 4, breaks_blocks = true, fire = false },
    fuse = 4,                                              -- seconds between the trigger and the blast (0 = at once)
    triggers = {
        interact = { requires_item = "flint_and_steel" },  -- right-click it with that
        projectile_hit = true,                             -- an arrow or a thrown stick of dynamite hits it
    },
})

explosions.register_item("mymod:dynamite", {
    item = { texture = "dynamite.png", description = "Dynamite" },
    explosion = { power = 3, fire = true },
    triggers = { use = { mode = "throw", speed = 16, fuse = 3, impact = "bounce", consume = true } },
})
```

`block` and `item` make the block or item for you (any `engine.register_block` property works there). Leave them out and use `explosions.attach(name, component)` for something you made elsewhere. A component can also be a JSON file: `explosions.register_json("explosives/tnt.json")` takes `{ "target": "mymod:tnt", "kind": "block", "block": {...}, "explosion": {...}, "fuse": 4, "triggers": { "interact": { "requires_item": "flint_and_steel" } } }`.

**Triggers.** A list (`{ "interact", "break" }`) or a table with settings for each (`true` = defaults).

| trigger | what sets it off | settings |
|---|---|---|
| `interact` | a player right-clicks the block | `requires_item` (a name or a list), `consume_item`, `sneak_places` (Sneak places a block against it, default true unless an item is needed) |
| `break` | a player breaks the block (the blast is where it was) | |
| `projectile_hit` | a projectile hits the block | `min_speed` |
| `use` | an **item** is used (right-click) | `mode`: `"throw"` (a projectile that explodes on impact or when its fuse runs out), `"point"` (a blast where you look, `range` 40), `"place"` (a primed block at the face you click), `"self"` (at your feet); `speed`, `gravity`, `impact` (`"explode"`, `"bounce"`, `"stick"`), `consume` (default true), `cooldown` |

Every trigger also accepts `fuse`, `explosion` (changes for this trigger only) and `can_trigger(ctx)` (return `false` to refuse; `ctx` has `player`, `item`, `kind`, `x`, `y`, `z`). A block with `chain = true` (the default) is set off by any blast that reaches it, with a short random fuse (`explosions.settings.chain_fuse`).

**The explosion** (all optional): `power` (radius, default 4, at most `settings.max_power`), `breaks_blocks`, `drops` (chance a broken block drops, default 1/power), `fire` (true, or a chance 0–1: fire on solid ground where blocks went), `damage` and `knockback` (factors, 0 = none), `sound`, `effects`, `source` (who to blame, shown when someone dies of it).

**How blast works.** Rays spread out from the middle and lose strength in every block they pass, by its *blast resistance*: derived from the block's hardness (bedrock, water, lava and obsidian are set; change any with `explosions.set_resistance(block, n)`). Mobs and players inside twice the power take damage and are thrown away from the middle, less when something is in the way.

| function | |
|---|---|
| `explosions.explode(x, y, z, opts)` → `{ blocks, mobs, players }` | a blast now |
| `explosions.prime(x, y, z, opts)` | a primed block (an entity with a burning fuse), then a blast. `opts.fuse` seconds |
| `explosions.launch(x, y, z, vx, vy, vz, spec)` | a projectile: `spec = { explosion, fuse, impact, gravity, owner }` |
| `explosions.projectile_hit(x, y, z, info)` | your own projectile hit the block at x, y, z: sets off explosive blocks |
| `explosions.attach / detach / get`, `register_block`, `register_item`, `register_json` | components |
| `explosions.set_resistance(block, n)` | how hard a block is to blast (`math.huge`: never) |
| `explosions.on_explode(fn(ctx))` | before a blast; return `false` to cancel, or change `ctx` (`power`, `fire`...) |
| `explosions.on_blast_block(fn(x, y, z, block, ctx))` | for each block about to go; return `false` to keep it (protected areas) |
| `explosions.settings` | `max_power`, `max_blocks`, `damage_players`, `damage_mobs`, `break_blocks`, `fire_block`, `chain`, `effects`, `reach`... |

Operators get `/explode [power] [fuse]` to try it.

**Who decides.** Blasts happen where the world is decided: singleplayer, the host, the server. A player's game that joined a server sends only *what they did* (which block, which item, which way they look) as data. The server checks it (within `settings.reach` of the block, at most `act_rate` acts a second, the block really is explosive) and decides. A trigger's `requires_item` is what the player's game reports; a server that must enforce it adds a `can_trigger`. Players are pushed with `engine.push_player(name, vx, vy, vz)` (the server moves them, their game follows; `false` for the game's own player, who uses `engine.add_player_velocity`). Sound and a flash are made in the games of players near by.

## 27. Accessibility and the narrator

**Settings > Accessibility** holds ways to make the game easier to use: the **narrator** (reads menus, chat and events aloud), the language, and the voice-chat microphone permission. The tab is a normal Settings tab, so mods can't change what's in it: these are the player's choices. **Ctrl+B** turns the narrator on and off from anywhere; **Ctrl+Shift+B** says the last line again.

| setting | choices |
|---|---|
| Narrator | on / off (`settings.txt`: `ui_narrator`) |
| Narrate | **All**, **Menus** (screens and what you point at), **Chat**, **Events** (game events and system messages) |
| Speech rate | −10 (slow) … 10 (fast) |
| Speech volume | 0 … 100 |
| Voice | a voice installed on the computer (or the default) |

The engine speaks with the computer's own voice: **SAPI** on Windows, `say` on macOS, `spd-say` (speech-dispatcher) or `espeak-ng` / `espeak` on Linux. With none of those, the narrator says so in Settings and does nothing. Speaking never blocks the game, and the text is only ever *data* handed to the voice.

**`narrator`: send your words here.** Everything that is read aloud goes through one library, so the player's settings apply to every mod alike.

```lua
narrator.say("Low on fuel", { category = "event" })        -- speak (or queue) a line
narrator.say_t("mymod.low_fuel", 3)                         -- the same, translated (lang.t, with %s filled in)
narrator.hover("shop:buy", "Buy, 5 gold, button")           -- what the mouse is on: said when the id changes, so call it every frame
narrator.focus("Slot 3: Iron Sword")                        -- keyboard selection (interrupts)
narrator.on_speak(function(text, ctx) return text:gsub("HP", "health") end)   -- change (return a string) or drop (return false) a line
```

| function | |
|---|---|
| `narrator.say(text [, opts])` | `opts.category`: `"ui"`, `"chat"`, `"event"` (default), `"system"` or one you registered; `interrupt` (default: only for `"ui"`); `id` (the same id within 0.6 s is dropped); `force` (speak even when the narrator is off: a "test voice" button) |
| `narrator.say_t(key, ...)` | a translated text; a last table argument is the options |
| `narrator.hover(id, text)`, `narrator.focus(text [, id])` | for screens |
| `narrator.stop()` | silence |
| `narrator.register_category(name, { group = "ui" \| "chat" \| "events" })` | which **Narrate** choice your category belongs to |
| `narrator.on_speak(fn)` | hook before a line is spoken |
| `narrator.enabled()`, `available()`, `mode()`, `rate()`, `volume()`, `voice()`, `voices()`, `settings()` | read the player's settings |
| `narrator.last()`, `narrator.repeat_last()` | |
| `narrator.word("button")` | a short word ("button", "tab", "on", "off", "selected") in the player's language |

**What already speaks.** The title screen's buttons; every settings row, tab and button; the world list, Multiplayer, Mods, Textures and Language screens (their rows and buttons); the pause menu; every `ui_kit` form (buttons, checkboxes, icons: hover and they're read); every line of chat; the advancement toast; and, with the survival mod, low health, death and respawn. Your own hand-drawn screen speaks by calling `narrator.hover(id, text)` where it works out what is under the mouse (see `settings_menu.lua`).

**Engine functions** behind it (use `narrator`, not these, so the player's settings count): `engine.tts_available()`, `tts_backend()`, `tts_speak(text [, interrupt])`, `tts_stop()`, `tts_is_speaking()`, `tts_set_rate(n)`, `tts_set_volume(n)`, `tts_set_voice(name)`, `tts_voices()`. Hooks the engine calls for it: `on_narrator_key(key, mods)` (Ctrl+B), `on_title_hover(id, label)`, `on_chat_message(text)`. **Client mods** get `client.narrate(text [, interrupt])`.

## 28. Voice chat

The engine carries voice; a mod decides everything else. The engine captures the microphone, cuts it into 20 ms frames, compresses them, sends them as small **unreliable** datagrams (a late or lost frame is skipped, never waited for), has the server pass them on to the players it chose, and on the other side reorders, smooths (a jitter buffer), decodes and plays each speaker **in 3D where they stand**. A client mod adds the push-to-talk key and the "speaking" icons. A server mod decides who hears whom. Craft & Ruin ships no voice chat of its own: this is the base to build it on.

**The player's permission.** Opening the real microphone needs **Settings > Accessibility > Voice chat > Let mods use my microphone** (off by default); turning it off stops any capture at once. A mod that feeds its own audio (`source = "inject"`) needs no permission.

**A client mod** (the player's game; `voice` in game mods, `client.voice` in client mods):

```lua
-- clientmods/voice/init.lua: push to talk on V, and a speaking icon for everyone
voice.start_capture{ codec = "adpcm" }                      -- the microphone (needs the permission above)
client.register_on_key(function(key, action)
    if key == ui.keys.V then voice.set_transmit(action ~= ui.actions.RELEASE) end
end)
client.register_on_hud(function(W, H)
    local y = 4
    for name, st in pairs(voice.get_players()) do
        if st.speaking then ui.draw_text("(o) " .. name, 4, y, 0.5, 1, 1, 0.4, 1); y = y + 10 end
    end
end)
```

| function | |
|---|---|
| `voice.available()`, `voice.server_supported()`, `voice.config()` | this computer can play and record; the server carries voice; `{ mode, range, rate, frame_ms, codec }` |
| `voice.list_input_devices()` | microphones |
| `voice.start_capture{ device, source = "device" \| "inject", codec }` → `true` \| `false, why`; `voice.stop_capture()`, `voice.is_capturing()` | `codec`: `"pcm16"`, `"mulaw"`, `"adpcm"` (default; 4 bits a sample) or a number 16–255 for your own |
| `voice.set_transmit(bool)` | push to talk: frames are sent while true |
| `voice.set_vad(threshold \| false [, hangover_ms])` | voice activation (0–1 loudness) |
| `voice.set_muted(bool)`, `set_deafened(bool)` | told to the server and everyone |
| `voice.set_input_gain(g)`, `set_output_volume(v)`, `set_player_volume(name, v)`, `mute_player(name, bool)` | only for you |
| `voice.get_level()`, `voice.stats()` | the last frame's loudness (a mic meter); `{ sent, received, bytes_out, bytes_in, dropped }` |
| `voice.is_speaking(name)`, `voice.get_state(name)`, `voice.get_players()` | `{ speaking, muted, deafened, server_muted, enabled }` |
| `voice.inject(pcm)` | audio into your own outgoing voice: a soundboard, a radio |
| `voice.play(pcm, { stream, x, y, z, volume, rate })`, `voice.stop_stream(id)` | audio into your own speakers, in 3D when x, y, z are given |
| `voice.send_raw(codec, bytes)` | a packet in a codec of your own |
| `voice.encode(pcm, codec)`, `decode(bytes, codec)`, `rms(pcm)`, `pcm_to_table(pcm)`, `pcm_from_table(t)` | helpers. **PCM** is a Lua string of 16-bit little-endian mono samples at `voice.config().rate` (16000 Hz) |
| `voice.set_loopback(bool)` | hear yourself (a mic test) |

Hooks (game mods; define them as globals and chain as usual): `on_voice_capture(pcm, rms)` → nothing, `false` (drop the frame) or a new `pcm` (a filter, a voice changer); `on_voice_receive(name, codec, bytes, seq)` for codecs 16+ → return a `pcm` string to play it (your own decoder); `on_voice_state(name, state)`. **Client mods** poll instead (`get_players` in `register_on_update` / `register_on_hud`) and have no hooks.

**The Voice Chat screen** is part of the example client mod, `clientmods/voicechat` (`menu.lua`), written with the client mod screen API ([§ client mods](#client-screens)): a small panel with **Settings**, **Players** and **Party** buttons and quick icons (microphone on/off, deafen, settings, hear yourself, show or hide the voice list); a Settings page with the volume, microphone gain, **Activation Method** (Push to Talk / Voice / Always On), a live microphone meter with the voice activation level on it (drag the marker), the microphone to use and the on-screen list; and a Players page with a volume slider and a mute button for each player you hear. **K** opens it (the key can be changed in Settings > Controls) and so does `.voice menu`. The player's choices are kept in the mod's storage. It uses only `client.voice` and the screen functions, so it is a template for your own voice screen.

**Voice parties (inviting players).** On the Voice Chat screen, **Party** lets a player invite others to a private voice chat: the invited player gets a chat line and a button to **Accept** or **Decline** (an invite runs out after a minute), and everyone in a party hears each other **wherever they are**, in any dimension, whatever the server's voice mode (except `"off"`), up to 8 players. The server decides: players only ask, and the **`voice_party`** mod (`mods/voice_party`, switch it on for your game or server) checks the invite and calls `voice.set_party`. Without that mod the Party page shows but invitations go nowhere. The messages between them are mod messages (text): `voice:invite`, `voice:accept`, `voice:decline`, `voice:leave` to the server, and `voice:invited`, `voice:party` (`id|name,name`), `voice:notice` back. The example client mod's `.voice invite|accept|decline|leave|party` commands use the same messages. Server mods can read and set parties themselves:

| function (server) | |
|---|---|
| `voice.set_party(name, party \| nil)` → `true` | put a player in a party (any text up to 48 characters) or take them out. Players in the same party hear each other at any distance. The `voice_party` mod names its parties `party_<inviter>`, so use another naming for your own. |
| `voice.get_party(name)` → string \| nil, `voice.party_members(party)` → `{ names }` | who is in which |

**A server mod** (the dedicated server, or the game that hosts; the same `voice` table):

```lua
voice.set_mode("proximity")        -- players within 48 blocks hear each other, in 3D
voice.set_range(32)

-- teams: only your own team hears you
voice.set_mode("group")
function on_player_join(name) voice.set_group(name, team_of(name)) end

-- something of your own (radios): a router per speaker/listener pair, asked at most 4 times a second
voice.set_mode("custom")
voice.set_router(function(speaker, listener, distance)
    if has_radio(speaker) and has_radio(listener) then return 0.7 end    -- true, false, or a volume 0..1
    return distance < 8
end)
```

| function / hook | |
|---|---|
| `voice.set_mode(m)` / `get_mode()` | `"proximity"` (default), `"global"`, `"group"`, `"custom"`, `"off"` |
| `voice.set_range(blocks)` / `get_range()`, `set_max_listeners(n)`, `set_same_dimension(bool)`, `set_codec(name)` | defaults 48 blocks, 32 listeners, true, `"adpcm"` |
| `voice.mute(name, bool)` / `is_muted(name)` | a muted player's voice goes nowhere |
| `voice.set_group(name, group \| nil)` / `get_group(name)` | |
| `voice.set_router(fn)` | the rule for `"custom"`, or a veto in any mode |
| `voice.get_state(name)`, `is_speaking(name)`, `get_listeners(name)`, `players_in_range(x, y, z, radius [, dimension])` | |
| `on_voice_state(name, state)` | started or stopped speaking, muted, deafened |
| `on_voice_packet(name, codec, bytes)` | every packet before it is passed on; return `false` to drop it |

**On the wire.** Voice packets use the same ENet connection as the game, on its **unreliable channel** (no extra port to open). Each is at most 1100 bytes of payload; the server drops anything bigger, from a player who isn't joined, from a muted player, or faster than 100 packets a second. A player's `speaking` flag is the server's: on while packets arrive, off 0.4 s after the last. The settings clients are told (mode, range, rate, codec) arrive as the mod message `voice:config` when they join and whenever a server mod changes them. A server without voice (or an older game) simply ignores the packets; a game that never joined a voice-capable server sees `voice.server_supported() == false`. About 6.5 kB/s per speaker with ADPCM at 16 kHz, 16 kB/s with mu-law, 32 kB/s with PCM16.

## 28b. Tools

`tools` is part of the engine: it is there before any mod runs, in the game and on a dedicated server, with nothing to `require` or enable. **The engine ships no tools, tiers or tool types**: your game (or a mod) says what a "pickaxe" is, what material a tool can be made of, and how hard it hits. The engine's digging uses `tools` directly (so another mod's `get_dig_time` or `on_dig_block` can't skip a tool's rules), the HUD draws the wear bars, and weapons hit for their damage through `entities.get_attack_damage`.

```lua
-- A tier is a material: how hard a block it can harvest (level), how fast it digs, how long it lasts, how much it adds to a hit.
tools.register_tier("ruby", { level = 3, speed = 9, durability = 2000, damage = 4, repair = "ruby" })

-- A type is a kind of tool: its base damage, how it wears, and the recipe shape (m = the material, s = a stick).
tools.register_type("pickaxe", { damage = 2, recipe = function(m, s) return { { m, m, m }, { "", s, "" }, { "", s, "" } } end })
tools.register_type("sword",   { damage = 4, wear_per_dig = 2, wear_per_hit = 1,
                                 recipe = function(m, s) return { { m }, { m }, { s } } end })

tools.register_set("ruby", { material = "ruby" })      -- ruby_pickaxe and ruby_sword: one tool per registered type
tools.register{ name = "ruby_sword", type = "sword", tier = "ruby", image = "ruby_sword.png", damage = 8 }   -- or one at a time
tools.register{ name = "drill", type = "pickaxe", level = 2, speed = 20, durability = 500, image = "drill.png",
                on_dig = function(info) end }          -- no tier needed: set it all yourself

tools.set_requirement("diamond_ore", "pickaxe", 3)     -- needs a level 3+ pickaxe to drop anything
tools.require_levels{ stone = 0, iron_ore = 2 }
tools.set_group_requirement("ore", "pickaxe", 2)       -- every block in a [group](#28c-block-groups-and-hardness)
```

The `type` is only a name: blocks ask for it with `tool = "pickaxe"` (see `engine.register_block`), and a tool of that type digs them faster. Invent your own (`"wand"`, `"scythe"`, `"drill"`).

| Function | Use |
|---|---|
| `tools.is_tool(name)`, `get`, `type_of`, `level_of`, `max_wear`, `list([type])`, `list_types()`, `list_tiers()` | look things up |
| `tools.can_harvest(block, tool [, slot])`, `dig_time(block, tool [, slot])`, `damage_of(tool [, slot])` | what a tool does (give the `slot` to count its enchantments) |
| `tools.get_wear(slot)`, `set_wear`, `remaining`, `wear(slot, n)`, `repair(slot, n)`, `repair_with(slot, item)` | durability (`wear` returns true if the tool broke) |
| `tools.register_on_use(fn)`, `register_on_wear(fn)`, `register_on_break(fn)` | react to use, wear and breaking |

`tools.config` has `durability`, `hand_time_factor`, `wrong_tool_factor` and `show_wear_bar`.

A block dug with too weak a tool is removed but drops nothing. Only the tool in the hand wears or is enchanted. On a dedicated server the tools, tiers and damage are known, but wear and enchantments need the player's hotbar, so they only apply in the game itself.

### Stack data (hotbar slot metadata)

Wear and enchantments live in the stack's **meta**: a short text (no spaces) the engine keeps with the item. It moves with the stack, survives saving and loading, and any mod can use it for its own data.

```lua
local name, count, meta = hotbar.get_slot(1)      -- meta is "" when there is none
hotbar.set_slot(1, "ruby_pickaxe", 1, "wear=12")  -- the fourth argument sets it
hotbar.set_slot(1, "ruby_pickaxe", 1)             -- left out: the stack keeps its meta if it is still the same item
hotbar.get_slot_meta(1)  /  hotbar.set_slot_meta(1, "wear=12")
hotbar.get_offhand()  /  hotbar.set_offhand("torch", 16)  /  hotbar.swap_offhand()   -- the offhand slot (F swaps); see docs/guides/offhand.md
```

Items with meta never merge into another stack. The survival inventory carries meta when stacks are moved, split, swapped and saved. A mod with its own inventory should pass it along the same way (`hotbar.get_slot` gives it, `hotbar.set_slot` takes it). **Dropped items keep their meta**, like in Minecraft: Q, dying, and dropping from the inventory put the data on the item on the ground, and picking it up gives it back. In the name of a dropped item (`engine.drop_item`, `on_hotbar_full`) the data follows a bar: `"ruby_pickaxe|wear=12"`. A mod that takes items in (`on_hotbar_full(name, count)`) should split it at the bar: `local item, data = name:match("^([^|]*)|?(.*)$")`. A dropped item with data never merges with a different one.

### Your own data on a tool

Any mod can keep text with a tool, next to the wear and enchantments, and it is saved, carried and dropped with the item in the same way:

```lua
tools.set_data(slot, "owner", player_name)     -- nil removes it; keys are letters, digits, "_" and "."
tools.get_data(slot, "owner")                   -- "bob"
tools.data(slot)                                -- { owner = "bob" }
tools.read_data(meta) / tools.with_data(meta, key, value)    -- the same on the stack's data text (chests, anvils...)
```

Values are text (numbers come back as text: `tonumber(...)`).

## 28c. Block groups and hardness

<!-- NEW:POINTER 28c-block-groups-and-hardness -->
> **Groups are tags:** Every group is also a tag, so `"#wood"` and `"group:wood"` work in recipes and loot, and other mods can add to it with `tags.add`. See [N4. Tags](#n4-tags).
<!-- /NEW:POINTER 28c-block-groups-and-hardness -->

`groups` and `hardness` are part of the engine, like `tools`: always there, in the game and on a dedicated server.

**Groups** say what a block *is*. A block carries any number of named groups, each with a level, and mods ask about groups instead of listing block names: all `wood` burns, all `ore` needs a good pickaxe.

```lua
engine.register_block("ruby_ore", 1, 1, 1, "ruby_ore.png", nil, { groups = { ore = 3, stone = 1 }, hardness = 4 })

groups.set("oak_planks", { wood = 1, flammable = 3 })     -- replace a block's groups
groups.add("stone", { cracky = 2 })                       -- add or change some
groups.remove("stone", "cracky")
groups.level("stone", "stone")                            -- 1 (0 = not in it)
groups.has("oak_planks", "flammable", 2)                  -- true: level 3 is at least 2
groups.list("ore")                                        -- every block in the group, sorted
groups.matches("oak_planks", "group:wood")                -- a recipe ingredient: "group:name[,name2]" or a block name
groups.expand("group:wood")                               -- the blocks an ingredient can be
groups.register_on_change(function(block, name, level) end)
```

`groups.names()`, `groups.register(name, { title, description })` and `groups.title(name)` give a group a readable name for menus and tooltips. `groups.get(block)` returns a copy of a block's groups. Blocks the engine itself registers start with no groups: tag them yourself with `groups.add`.

**Hardness** is how many seconds a block takes to dig by hand (tools make it faster):

```lua
hardness.get("stone")                -- 1.5
hardness.set("stone", 3)             -- twice as long
hardness.set("bedrock", -1)          -- -1: can't be dug at all
hardness.reset("stone")              -- back to how it was registered
hardness.scale("group:ore", 2)       -- a block, a list of blocks, or a group, times a factor
hardness.set_group("ore", 4)         -- every ore, now and any registered later (optional third argument: minimum level)
hardness.time("stone", "ruby_pickaxe")   -- seconds with that tool ("" = by hand), counting tiers and modifiers
```

Groups and tools work together. `tools.set_group_requirement("ore", "pickaxe", 2)` makes every block in the group (also ones registered later) need a level 2 pickaxe to drop anything, the same as `tools.set_requirement` does for one block. A block's own requirement wins over its groups'.

## 28d. Enchantments

An enchantment is anything that changes a tool, and **the engine has none of its own**. A mod registers one with a name and what it does: numbers (more damage, faster digging, a longer life) and/or functions that run when the tool hits, digs, wears or breaks. Every tool the enchantment applies to can then carry it. The level is kept in the stack's data, so it is saved with the world and travels with the item, even when it is dropped.

```lua
enchantments.register("sharpness", {
    title = "Sharpness", description = "More damage.", max_level = 5,
    types = { "sword", "axe" },                  -- which tools take it (or applies_to = function(tool) ... end)
    exclusive = "damage",                        -- only one enchantment of this exclusive group per tool
    damage = function(level) return level * 1.5 end,
})

enchantments.apply(slot, "sharpness", 3)         -- true, or false and why not
```

**Numbers** (each is `function(level, ctx)`; `ctx` is `{ tool, slot, block }` where it makes sense):

| Field | Does |
|---|---|
| `damage` | added to the attack |
| `speed` | multiplies digging speed |
| `durability` | multiplies how many uses the tool lasts |
| `harvest_level` | the tool counts as this many levels better when a block asks for a level |
| `adds_types` | the tool also counts as these types: `{ "shovel" }` (or `function(level)` returning a list) |
| `sets_type` | the tool counts as this type **instead of** its own: `"axe"` (or `function(level)`) |

**Events** (each is `function(ctx)`; `ctx.level` is this enchantment's level and `ctx.tool`, `ctx.slot`, `ctx.enchants` say what it is on; `ctx.get_data(key)` and `ctx.set_data(key, value)` keep text of this enchantment's own with the tool, e.g. a counter):

| Field | When | `ctx` also has |
|---|---|---|
| `on_hit` | the tool hits an entity | `target` (entity id), `player`, `damage` (change it to change the hit) |
| `on_dig` | the tool digs a block it can harvest | `block`, `pos`, `default_drops`, `set_drops(list)`, `cancel_drops()` |
| `on_wear` | the tool is about to be used up | `amount` (change it; 0 saves the tool) |
| `on_break` | the tool is about to break | |
| `on_apply`, `on_remove` | it is put on or taken off | |

So the usual ones are a few lines each, and so are new ones:

```lua
-- Silk touch: the block itself instead of its drops
enchantments.register("silk_touch", { types = { "pickaxe" }, exclusive = "drops",
    on_dig = function(ctx) ctx.set_drops({ { ctx.block, 1 } }) end })

-- Fortune: more of what it drops
enchantments.register("fortune", { max_level = 3, types = { "pickaxe" }, exclusive = "drops",
    on_dig = function(ctx)
        local name, count = ctx.default_drops[1][1], ctx.default_drops[1][2]
        ctx.set_drops({ { name, count * (1 + math.random(0, ctx.level)) } })
    end })

-- Unbreaking: sometimes a use costs nothing
enchantments.register("unbreaking", { max_level = 3,
    on_wear = function(ctx) if math.random() < ctx.level / (ctx.level + 1) then ctx.amount = 0 end end })

-- Fire: set what you hit alight (what "on fire" means is up to your mobs)
enchantments.register("scorching", { max_level = 2, types = { "sword" },
    on_hit = function(ctx) local e = entities.get(ctx.target); if e and e.set_fire then e:set_fire(3 * ctx.level) end end })

-- Something nobody planned: lightning on every tenth hit
local hits = 0
enchantments.register("stormcaller", { types = { "sword" },
    on_hit = function(ctx) hits = hits + 1; if hits % 10 == 0 then my_mod.lightning_at(ctx.target) end end })
```

**Changing what a tool is.** `adds_types` and `sets_type` change the type a tool counts as, so an enchantment can make a pickaxe dig like a shovel too (a hammer), or turn it into an axe. Blocks that ask for that type accept the tool, and `tools.dig_time`, `tools.can_harvest`, `tools.types_of(tool_name, slot)` and `tools.has_type(tool_name, slot, type)` all take it into account.

```lua
enchantments.register("hammer", { types = { "pickaxe" }, adds_types = { "shovel" } })

-- keeping data: this sword hits harder the more it has hit
enchantments.register("bloodthirst", { types = { "sword" },
    on_hit = function(ctx)
        local hits = tonumber(ctx.get_data("hits") or 0) + 1
        ctx.set_data("hits", hits)
        ctx.damage = ctx.damage + math.min(hits * 0.1, 3)
    end })
```

An event that errors is reported in the log and skipped; it never stops the hit or the dig.

**Using them**

| Function | Use |
|---|---|
| `enchantments.apply(slot, name [, level])` | put it on the tool in a hotbar slot: `true`, or `false` and the reason (wrong kind of tool, too high a level, clashes with another) |
| `enchantments.can_apply(slot_or_tool_name, name [, level])` | the same check without doing it |
| `enchantments.remove(slot, name)`, `clear(slot)` | take them off |
| `enchantments.of(slot)`, `level(slot, name)`, `has(slot, name)` | what a tool has |
| `enchantments.describe(slot)` | tooltip lines: `{ "Sharpness III", "Unbreaking II" }` |
| `enchantments.get(name)`, `list([tool_name])`, `exists(name)`, `title(name [, level])`, `roman(n)` | look them up (`list("iron_sword")` is what fits that tool) |
| `enchantments.roll(tool_name, power [, random])` | what an enchanting table could offer: a few `{ name, level }` choices, picked by `weight` (default 1), each at the highest level whose `cost(level)` the `power` covers |
| `enchantments.register_on_apply(fn(slot, name, level, tool))` | react to any being applied |

For items that are not in the hotbar (a chest, an anvil screen, a mod's own inventory) the same work on the stack's data text: `enchantments.read(meta)` gives `{ name = level }`, `enchantments.with(meta, name, level)` gives the new text (level `nil` removes it), and `enchantments.can_apply_meta(meta, tool_name, name, level)` checks it.

An enchantment's name is letters, digits and `_` (it is kept in the data text), and `"wear"` is taken. **What the engine does not do:** show a glint on enchanted items, or draw the enchanting screen, an anvil or a book: those are for your game or a mod to build on this.

## 29. Glossary

| Word | Meaning |
|---|---|
| **authority** | The game or server that runs the world: singleplayer, the LAN host or the dedicated server. `engine.is_authority()`. |
| **block** | Anything registered with `engine.register_block`: a solid cube, a plant, a fluid or an item. |
| **chain** | Keeping the previous hook (`local previous = on_update`) and calling it from yours, so every mod's hook runs. |
| **client mod** | A player's own script in `clientmods/`, running only in their game: a minimap, waypoints, a HUD. The server decides what client mods may do there. |
| **chunk** | A 16 × 256 × 16 column of the world, generated, saved and sent as one piece. |
| **cutout** | See-through pixels that are either fully clear or fully solid (leaves). Cheaper than `transparent`. |
| **hook** | A global function with a special name that the engine calls when something happens. |
| **item** | A block with `inventory_image`. It shows as a flat picture and is never placed. |
| **load time / run time** | Load time is when your file first runs at startup (register things then). Run time is later, inside hooks. |
| **metadata** | The one extra number (0–255) every block in the world has, for its state. |
| **operator** | A server admin. Operators can use commands such as `/gamemode` and `/op`. |
| **shared value** | A text value the authority sets with `engine.set_shared` and every player's game receives. |

## 24. Engine API map

This section groups the engine's Lua functions by the job they do. It complements the
[function index](#function-index), which is the alphabetical lookup, and the detailed chapters,
which explain the actual arguments and behavior. Some rows name game-mod libraries; those
are marked **mod API**, not built-in engine functions.

| Task | Main interface | What it covers |
|---|---|---|
| Define blocks and items | `engine.register_block`, `engine.override_block`, `engine.get_block_id`, `engine.get_block_def`, `engine.list_blocks` | Register a block/item, adjust an existing definition, or inspect the registry. See [§3](#3-blocks-and-items). |
| Read and change a world | `engine.get_block_name`, `engine.get_metadata`, `engine.set_block`, `engine.set_block_meta`, `world.*` | Query blocks and metadata, make edits, or operate on a region. Use the authority for persistent gameplay changes. See [§4](#4-changing-the-world). |
| Add scheduled behavior | `engine.register_random_tick`, `engine.register_abm`, `engine.register_lbm` | Run callbacks for selected blocks over time or when saved blocks load. See [§4](#4-changing-the-world). |
| React to item use | `engine.register_item_use` | Associate an item callback with a pointed block, item stack and optional fluid hit. See [§6](#6-items-that-do-things). |
| Add fluids | `engine.register_fluid`, `engine.register_fluid_reaction`, `engine.get_fluid`, `engine.list_fluids` | Define flow behavior and reactions, then query fluid cells. See [§7](#7-fluids) and [docs/FLUIDS.md](./FLUIDS.md). |
| Respond to player actions | Global hooks such as `on_right_click_block`, `on_block_placed`, `on_block_broken`, `can_edit_block` | Handle events and authorize edits. Hooks are globals, so chain the previous function. See [§16](#16-hooks-the-engine-calls). |
| Add player-facing commands | `chat.register_command`, `chat.send`, `on_chat_command` | Register command help, parse commands and respond. See [§8](#8-chat-commands). |
| Draw or play local effects | `ui.*`, `sky.*`, `clouds.*`, `fog.*`, `underwater.*`, `sound.*` | Render and present effects in a player's game. These are not a substitute for server-side game state. See [§9](#9-sky-weather-fog-clouds-underwater), [§12](#12-sound), and [§14](#14-ui-menus-and-screens). |
| Work with players and modes | `engine.get_player_*`, `engine.set_player_*`, `engine.is_creative`, `engine.is_operator` | Query or control player state where permitted. Server-side actions and restrictions are covered in [§17](#17-multiplayer-and-servers). |
| Send multiplayer data | `engine.send_to_player`, `engine.send_to_all`, `engine.send_to_server`, `engine.set_shared`, `engine.get_shared` | Transfer bounded data or replicate a shared value. Receivers must validate messages. See [§17](#17-multiplayer-and-servers). |
| Save mod state | `engine.get_storage`, `engine.set_storage` | Store text with the world; use namespaced keys such as `"mymod:spawn"`. See [§8 Mods working together](#l8-mods-working-together-and-saving-data). |
| Generate terrain | `engine.set_mapgen_style`, `engine.register_biome`, `set_world_seed`, `generate_chunk`, `chunk:*`, `get_grass_color`, `get_foliage_color` | Choose the simple v6/v7-inspired biome mapgen, or fill chunks directly with a custom generator. See [§5](#5-world-generation). |
| Present HUD and inventory | `render_hud`, `hud.*` (**mod API**), `hotbar.*`, `creative.*` (**mod API**) | Draw the HUD, expose game HUD pieces, and work with slots and creative tabs. See [§14](#14-ui-menus-and-screens) and [§15](#15-hotbar). |
| Define other worlds | `dimensions.register`, `dimensions.get`, `dimensions.list`, `portals.*` (**mod API**) | Register dimension rules and connect them with portals. See [§22](#22-dimensions). |
| Build menus and screens | `menu.*`, `engine.open_settings`, `engine.list_worlds`, `engine.list_mods` | Read or control game menus, settings, worlds, mods and texture packs. These are game-side APIs. See [§18](#18-engine-screens-and-settings). |

### API design checklist

When adding an API to a mod, document:

1. **Owner and availability:** which mod provides the table, whether it is optional, and the
   dependency name to put in `mod.conf`.
2. **Arguments:** accepted types, valid ranges, coordinate space and whether arguments may be
   omitted.
3. **Returns:** exact values on success, missing data and failure; include a reason string
   when callers can recover.
4. **Context:** whether it runs on a player's game, the authority, the dedicated server or a
   generator thread.
5. **Effects:** whether the call changes saved world state, sends network data, draws only
   locally, or merely registers a callback.
6. **Example:** a small call that works with the documented dependency and a guard for
   optional APIs.

For engine changes, update the function's Lua registration, the generated `lua_api.txt`
behavior where relevant, and the matching reference section here. For a mod API, keep the
table owned by that mod and do not describe it as a native `engine.*` function.

<!-- NEW:PART4 -->

---

# Part 4: The native API

> **New to modding? Start with chapter N21, then follow its path.** Confused about which way to do something? N22. Something not working? N26.

BlockSmith is its own engine. Part 3 describes the engine's functions (`engine.*`) one by one. This part describes the
**base libraries** that sit on top of them: the same small set of ideas, used the same way everywhere, so that mods can
work together without knowing each other and without editing each other's files.

These are the libraries to reach for first. Older chapters still work and are not going away; where an older way has a
better modern replacement, the old chapter says so and points here.

## N0. The native API at a glance

### The five ideas

1. **Everything has an id, `mod:name`.** Blocks, recipes, loot tables, tags, mobs, effects. The part before the colon is the
   name of your mod, so two mods never fight over a name, and anybody can refer to your thing by that id later.
2. **Registries.** Every kind of thing is kept in a registry that works the same way: `register`, `get`, `has`, `list`,
   `override`, `wrap`, `disable`, `explain`. Learn one, know all. (Chapter N1.)
3. **Layers.** The engine, the base mod, the game, other mods and the world each add things on top of the one before. A later
   layer can change or remove what an earlier one added, without touching its files, and everything is recorded:
   `/explain <id>` tells you who added, changed and removed a thing. (Chapters N1 and N2.)
4. **Data or code, your choice.** Tags, recipes, loot tables, particles, sounds, structures and biomes can be written as JSON
   files or as Lua tables, with the same fields. A modpack author can change them with no Lua at all.
5. **Events instead of hooks.** `events.on("block_broken", function(e) ... end)` lets any number of mods listen at once.
   Nobody overwrites anybody, so there is no chaining to get wrong. (Chapter N3.)

### Which library for what

| You want to... | Use | Chapter |
|---|---|---|
| React to something that happened (a block broken, a player joined, chat) | `events.on` | N3 |
| Add or change *anything* by id, from any mod, in any order | `registry`, `registry.override` | N1, N2 |
| Say "all logs", "any planks", "every flower" | `tags` (`#planks`, `group:wood`) | N4 |
| Make something craftable, smeltable or burnable; remove or change a recipe | `recipes` | N5 |
| Decide what blocks, mobs and chests drop | `loot` | N6 |
| Run code when a neighbour changes, after a delay, or when a block is observed | block updates | N7 |
| Give mobs saved data, projectiles, breeding, riding | entity libraries | N8 |
| Throw props, roll barrels, drop debris with real collision | `physics` | N9 |
| Show particles, play named sounds, order animations | `particles`, `sounds` | N10 |
| Give speed, poison, regeneration, potions; store data on an item | `effects` | N11 |
| Change how the world is generated; add biomes | mapgen and biomes | N12 |
| Add structures, ruins and villages | `structures`, `biomes` | N13 |
| Run a mod written for Luanti, or write in its spelling | `luanti` compatibility | N14 |

### Where the pieces live

| Layer | Folder | What it is |
|---|---|---|
| Engine | C++ | `engine.*`, `entities.*`: blocks, chunks, rendering, networking, collision |
| Base API | `mods/base` and `lualib/` | the libraries in this part; every game and mod can rely on them |
| Game | `games/<game>/mods/` | a whole game (Craft & Ruin is one), built only from the layers above |
| Mods | `mods/` | extras that add to or change a game, and work on a server |

A game is just the mods that ship with it. Craft & Ruin uses exactly the libraries in this part, so everything you can do
to the game from a mod is what its own mods do.

### Old way and new way

| Older way | Now | Why |
|---|---|---|
| `function on_block_broken(...)` and chaining the previous one by hand | `events.on("block_broken", fn)` | no overwriting; named values |
| `survival.register_craft{...}` | `recipes.register("mymod:x", {...})` | an id, so it can be removed or changed |
| `drops = {...}` on a block (still fine) | `loot.add_entry("block:iron_ore", {...})` | change drops of blocks you do not own |
| `groups = { wood = 1 }` (still fine) | `tags.add("wood", "mymod:ebony")` and `"#wood"` ingredients | sets that mods extend |
| `name:find("log")` | `tags.has("log", name)` | works for blocks with any name |

Nothing is removed: every older call keeps working. When both exist, the old one is a thin wrapper over the new one.

### Every chapter has a runnable example

The folder `examples/` holds small complete mods (`recipes_basics`, `loot_basics`, `events_basics`, `tags_basics`,
`registry_basics`, `physics_basics`, `fx_basics`, `ambient_candles`, `effects_basics`, `structures_basics`, `biome_basics`, `mobs_plus`,
`power_mod`, `tweak_pack`). Copy one into `mods/`, start the game, and read the console. The tests in `tests/` show every call
with its result: `lua tests/recipes_test.lua`.

---

## N1. Registries and ids

Everything a mod adds (blocks, items, mobs, recipes, loot, tags, effects...) is kept in a **registry**. Every registry
works the same way, so once you know one you know them all.

```lua
local spells = registry.kind("example:spell")          -- made once, shared by every mod
spells.register("mymod:spark", { title = "Spark" })    -- add
spells.get("mymod:spark")                              -- a copy of the definition
spells.has(id)   spells.count()   spells.list()   spells.owner(id)
spells.on_register(function(id, def, info) end)        -- everything now and later
spells.alias("mymod:old_name", "mymod:spark")          -- an old id keeps working
```

Runnable example: `examples/registry_basics/`. Tests: `lua tests/registry_test.lua`.

### Ids

`namespace:name`, lower case. The namespace is your mod's folder name, so two mods can never clash by accident.
New kinds are **strict**: `ruby` is refused and the error tells you to write `mymod:ruby`.
The kinds the engine had before registries (blocks, items, entities) are **legacy**: plain names like `log_oak`
keep working everywhere. New content should still use `mymod:name`.

### Who added this?

The registry works out who is registering: the mod whose file is running. Every entry keeps its mod, its layer
(`base`, `game` or `mod`) and the file it came from:

```lua
spells.owner("mymod:spark")   -- { owner = "mymod", layer = "mod", source = "mymod/init.lua", order = 12 }
```

Registering an id that already exists is an error naming **both** mods. Pass `{ override = true }` only if replacing
it is what you mean. To change something another mod added, do not re-register it: use the override calls (next guide).

### Which mods are installed?

```lua
mods.list()   mods.get("farming")   mods.loaded("farming")   mods.version("base")   mods.current()
mods.check("base >= 1.2")                                   -- true / false
```

`mod.conf` understands the same version tests:

```
version = 1.3.0
depends = base >= 1.0, farming >= 2.1 < 3
optional_depends = creatures
```

A mod whose dependency is missing or too old still loads, and the console (and later the Mods screen) says why.

### When is everything loaded?

Mods run in a fixed order (global mods, then the game's mods, each alphabetical, dependencies first). A mod that loads
early cannot see what a later mod registers. For that, wait until **all** mods have run:

```lua
registry.on_mods_loaded(function()
    -- every mod has registered everything now
end)
registry.loading()   -- true until then
```

### Deprecations

```lua
registry.deprecated("survival.old_call", "survival.new_call")
```
prints one warning per calling place: `mod 'x' (file:line) uses survival.old_call, which is deprecated - use ...`.

### Reading the engine's registrations

Calls to `engine.register_block` and `entities.register` are also recorded, so
`registry.get_kind("block").owner("wool_red")` tells you which mod added a block. The engine still does the real work.

### Base API version

`registry.version` (and `mods.version("base")`) is the base API's version. Mods can require it with
`depends = base >= 1.2`.

---

## N2. Changing things you do not own (overrides)

A standalone mod (one that is not part of a game) can change any block, item, tool or mob registered by the game,
the base API or another mod, without editing their files. This works the same in singleplayer, on a host and on a
dedicated server.

Runnable example: `examples/tweak_pack/`. Tests: `lua tests/override_test.lua`.

```lua
registry.override("stone", { hardness = 3 })                          -- change fields
registry.wrap("chest", "on_rightclick", function(original, ...) ... return original(...) end)   -- change behaviour, keep the old
registry.override("dirt", { drops = registry.REMOVE })                -- delete a field
registry.override("grass", { groups = { soil = 1 } }, { merge = true })   -- merge into a table instead of replacing it
registry.override("bedrock", { hardness = -1 }, { final = true })     -- nobody after you can change it  (or final = { "hardness" })
registry.disable("tnt")                                               -- hidden everywhere, kept in old saves
registry.enable("tnt")
```

### Items, tools and mobs

`registry.override(id, fields)` finds what the id belongs to. An item that is also a tool is split for you: tool fields
(`durability`, `speed`, `level`, `damage`, `tier`, `repair`, `type`, `wear_per_dig`, `wear_per_hit`, `on_use`,
`on_dig`, `on_hit`) go to the tool, everything else to the block/item. To be exact, name the kind:
`registry.override("tool", "ruby_pickaxe", {...})`, or use `registry.get_kind("block").override(id, {...})`.

Kinds so far: `block` (blocks and items), `entity`, `tool`, and every registry made with `registry.kind(...)`
(recipes, loot, tags and others join as they are built). Each kind has the same calls:
`override`, `wrap`, `disable`, `enable`, `explain`, `get` (the finished definition), `original` (as registered).

### When changes happen

A global mod loads before the game's mods, so by-id calls are remembered and applied once **every** mod has loaded
(`registry.on_mods_loaded`). Changes made later (a command, a script) apply at once. Blocks, mobs and tools are
registered again with the finished values; the engine keeps a block's id, so saved worlds are not affected.

### Which change wins?

Layers, lowest to highest: **engine < base < game < mods < world**. A higher layer wins. The `mods` layer is every
mod you installed. The **world** layer is for *world packs*: add `layer = world` to a mod's `mod.conf` and its changes
beat every other mod. Because mods are chosen per world, the same game can run vanilla in one world and modded in another.

Two mods in the same layer changing the same field: the one that loads later wins and a warning names **both** mods
(`mods 'a' (file) and 'b' (file) both change stone.hardness; 'b' loads later and wins`). Order mods with
`depends` in `mod.conf`, or mark one change `final`. A `final` field ignores later changes, with a warning naming who tried.

An override of something nobody registered is a warning with a suggestion, not a crash
(`changes 'ruby_pickaxe', but nothing registered that id - did you mean ruby_pickaxe_lucky?`).

### Seeing what happened

In chat: `/explain stone`. In code: `registry.explain_text("stone")` (lines of text) or `registry.explain("stone")` (data).

```
block stone
  added by core_blocks (game, mods/core_blocks)
  hardness = 3.3   <- set worldpack_demo (world, mods/worldpack_demo)
      was 9.5   (set tweak_pack (mod, mods/tweak_pack))
      was 1.5   (register core_blocks (game, mods/core_blocks))
```

### As data (no code)

```json
{ "set":     { "planks_oak": { "hardness": 1.5 } },
  "kinds":   { "entity": { "creatures:pig": { "health": 30 } } },
  "disable": [ "tnt" ],
  "final":   false }
```
Load it with `registry.load_overrides_file("overrides.json")` from your `init.lua`. Functions (wrap) need Lua.

### Limits to know

- A disabled block already in a world stays there; it is hidden from creative lists, and (once recipes and loot are on the
  registry) cannot be crafted or dropped.
- Item data that lives in other systems (food values, armor slots, tooltips) is not on the registry yet: use those
  systems' own calls. They join the registry as they are migrated.

---

## N3. Events

Listen to what happens in the game. One call, one function, no clashing with other mods.

```lua
events.on("block_broken", function(e)
    print(e.player .. " broke " .. e.block .. " at " .. e.x .. ", " .. e.y .. ", " .. e.z)
end)
```

That is the whole idea. `events` is part of the base mod, so it is there in every game. It is plain Lua (`lualib/events.lua`);
you do not need a survival mod, and nothing here needs C++.

Tests: `tests/events_player_test.lua` (the player events and `entity_spawned.reason`). Example: `examples/events_basics/`.

### The five things you need

```lua
local handle = events.on("player_join", function(e) ... end)   -- listen (returns a handle)
events.once("player_join", function(e) ... end)                -- the first time only
events.off(handle)                                             -- stop listening
local e = events.emit("mymod:something", { power = 3 })        -- make an event of your own happen
events.list()                                                  -- every event name
```

#### What your function receives: one table, `e`

* `e.event` - the event's name.
* The values of the event, **by name**: `e.player`, `e.block`, `e.x`, `e.y`, `e.z`, ... (the table below says which).
  When an event has `x, y, z` you also get `e.pos = { x=, y=, z= }`.
* `e:cancel("why")` - say no (or `return false` from your function, in events that ask a question: the `veto` and `chat` kinds). In the other kinds `return false` just means "not mine" and the next listener runs.
* `e:handle()` - "I dealt with it" (or `return true`). For events where somebody can take over.
* `e.cancelled`, `e.handled`, `e.reason` - what listeners before you decided.

Listeners run one after another. Once one cancels or handles the event, the rest are skipped
(add `{ always = true }` if you want to see it anyway). An error in a listener is reported with the mod's name and the others carry on.

#### Order

```lua
events.on("block_broken", fn, { priority = "early" })   -- first, early, normal (default), late, last (or a number: lower runs first)
```
Same priority: the one added first runs first.

### The five kinds of event

| Kind | Meaning | What you do |
|---|---|---|
| `notify` | Something happened. | Just react. |
| `handled` | You may take over. | `e:handle()` when you did it (right click on a block, a /command, digging drops). |
| `veto` | The game asks "may I?". | `e:cancel("reason")` to say no. |
| `chat` | A chat line before everyone sees it. | `e:cancel()` drops it, `e.text = "..."` changes it. |
| `collect` | The game asks "what fits?" (Tab completion in chat). | `e:add("word")` or `e:add({ "a", "b" })`; returning a list does the same. Every listener adds; nobody replaces. |

### All built-in events

"Old hook" is the global function the engine always called (`function on_block_broken(...) end`). Both keep working at the same time
(the old function is called first, then the listeners). Mods that use the old hooks do not need to change.

| Event | Kind | You get | Old hook | When |
|---|---|---|---|---|
| `before_block_edit` | veto | `player`, `x`, `y`, `z`, `old_block`, `new_block`, `old_meta`, `new_meta` | `can_edit_block` | a player wants to change a block (servers and LAN): cancel to refuse, with a reason |
| `before_pick_up` | veto | `item`, `count` | `can_pick_up_item` | cancel to stop the player picking an item up now |
| `block_broken` | notify | `x`, `y`, `z`, `block`, `meta`, `player` | `on_block_broken` | a player broke a block (it is already gone) |
| `block_placed` | notify | `x`, `y`, `z`, `block`, `player` | `on_block_placed` | a player placed a block |
| `chat_command` | handled | `text`, `player`, `is_operator`, `reply` | `on_chat_command` | a /command was typed; e.reply("text") answers; e:handle() when it was yours |
| `dig_block` | handled | `x`, `y`, `z`, `block`, `item` | `on_dig_block` | survival digging: e:handle() when you gave the drops yourself |
| `dimension_change` | notify | `to`, `from` | `on_dimension_change` | this game's player is now in another dimension |
| `server_action` | handled | `action`, `a`, `b` | `on_server_action` | the server asks THIS game to do something to its player: `kill` (a = reason), `clear`, `damage` (a = amount, b = cause), `give`; handle it when you did it |
| `chat_complete` | collect | `words`, `word` | `on_chat_complete` | Tab in chat: `e.words` = the words before the one being typed (without the `/`), `e.word` = what is typed so far; add what fits with `e:add("x")` or `e:add({ "x", "y" })` (or return a list) |
| `render_hud` | notify | `W`, `H` | `render_hud` | every frame in game, to draw your own HUD pieces (`e.W`, `e.H` = window size in pixels) |
| `creative_opened` | notify | | `on_creative_opened` | the creative inventory screen opened |
| `creative_closed` | notify | | `on_creative_closed` | the creative inventory screen closed |
| `game_mode` | notify | `mode`, `is_operator` | `on_game_mode` | the server set your game mode (nil = you left the server) |
| `entity_spawned` | notify | `id`, `kind`, `x`, `y`, `z`, `reason` | `on_entity_spawned` | a mob/entity appeared (not dropped items). `reason` is `"spawn"` (`entities.spawn`), `"natural"` (the world spawned it) or `"loaded"` (it came back from a save, after its `on_spawn`) |
| `player_hpchange` | notify | `player`, `change`, `hp`, `reason` | `on_player_hpchange` | the player's health changed (survival): `change` < 0 damage, > 0 healing, `hp` the new health, `reason` text such as `"drowned"` or `"heal"` |
| `player_died` | notify | `player`, `reason`, `x`, `y`, `z` | `on_player_died` | the player died (after the drops fell) |
| `player_respawned` | notify | `player`, `x`, `y`, `z` | `on_player_respawned` | the player came back |
| `entity_hurt` | notify | `id`, `kind`, `amount`, `attacker` | `on_entity_hurt` | an entity took damage (a punch or `entity:damage`); `attacker` is a player name or `""`; it may die right after |
| `entity_died` | notify | `id`, `kind`, `killer`, `x`, `y`, `z` | `on_entity_died` | an entity died and its drops fell (it is already gone) |
| `block_changed` | notify | `x`, `y`, `z`, `old`, `new`, `old_meta`, `new_meta` | `on_block_changed` | ANY block changed (player, mod or world). Comes from the block update queue, so it runs a tick later and in order; edits made with `{ update = false }` or inside `engine.without_updates` do not appear |
| `block_tick` | notify | `x`, `y`, `z`, `block` | `on_block_tick` | a scheduled tick (`engine.schedule_tick`) ran for this block, after the block's own `on_scheduled_tick` |
| `item_crafted` | notify | `player`, `item`, `count`, `recipe` | `on_item_crafted` | somebody took a crafting result in a survival screen (`recipe` = the recipe id) |
| `hotbar_full` | handled | `item`, `count` | `on_hotbar_full` | a dug item did not fit; handle it if you stored it |
| `mod_message` | notify | `player`, `channel`, `data` | `on_mod_message` | a player's game sent the server's mods a message |
| `pick_block` | handled | `x`, `y`, `z`, `item`, `meta`, `block` | `on_pick_block` | middle mouse on a block |
| `player_change_dimension` | notify | `player`, `from`, `to` | `on_player_change_dimension` | a player went to another dimension (where the world runs) |
| `player_chat` | chat | `player`, `text` | `on_player_chat` | a chat line before everyone sees it; cancel it or change e.text |
| `player_click` | handled | `button` | `on_player_click` | before digging or placing; button is "left" or "right" |
| `player_drop` | handled | `item`, `count` | `on_player_drop` | Q: handle it to stop the drop |
| `player_harvest` | notify | `player`, `item`, `x`, `y`, `z` | `on_player_harvest` | a joined player harvested with a scythe (the server decides) |
| `player_join` | notify | `player`, `info` | `on_player_join` | someone joined; info has operator, mode, new_account |
| `player_leave` | notify | `player`, `x`, `y`, `z` | `on_player_leave` | someone left |
| `right_click_block` | handled | `x`, `y`, `z`, `block`, `item`, `sneaking`, `repeating` | `on_right_click_block` | right click on a block with `item` in hand |
| `server_message` | notify | `channel`, `data` | `on_server_message` | the server's mods sent this game a message |
| `server_start` | notify | - | `on_server_start` | the server started (or you started hosting) |
| `server_stop` | notify | - | `on_server_stop` | the server is stopping |
| `shared_changed` | notify | `key`, `value` | `on_shared_changed` | a shared value changed (engine.set_shared) |
| `update` | notify | `dt` | `on_update` | every frame |
| `use_hoe` | handled | `x`, `y`, `z`, `block` | `on_use_hoe` | right click with a hoe |
| `use_scythe` | handled | `x`, `y`, `z`, `block` | `on_use_scythe` | left click with a scythe; handle it if it reaped |

`events.describe("block_broken")` gives the same information in code; `events.explain_text("block_broken")` also says who listens.

### Examples

Keep people from placing TNT in a protected area:
```lua
events.on("before_block_edit", function(e)
    if e.new_block == "tnt" and e.x > 0 and e.x < 100 then e:cancel("TNT is not allowed in spawn") end
end)
```

Swear filter and a prefix:
```lua
events.on("player_chat", function(e)
    e.text = e.text:gsub("heck", "****")
end)
```

A command:
```lua
events.on("chat_command", function(e)
    if e.text == "hello" then
        e.reply("Hello " .. e.player .. "!")
        e:handle()
    end
end)
```

### Your own events

Names with a namespace belong to you. Describing them is optional but shows up in `events.list()`.

```lua
events.register("mymod:explosion", { description = "something blew up", fields = { "x", "y", "z", "power" }, mode = "veto" })

-- you, where it happens:
local e = events.emit("mymod:explosion", { x = 1, y = 2, z = 3, power = 4 })
if e.cancelled then return end          -- somebody said no

-- anybody, anywhere (even before your mod loaded):
events.on("mymod:explosion", function(e) if e.power > 10 then e:cancel("too big") end end)
```
Built-in names have no colon; a typo like `"block_brokn"` gives an error with "did you mean block_broken".

### For people who know Luanti (Minetest)

| Luanti | Here |
|---|---|
| `core.register_on_joinplayer(function(player) ... end)` | `events.on("player_join", function(e) ... e.player ... end)` (a player name, not an object) |
| `core.register_on_leaveplayer` | `events.on("player_leave", ...)` |
| `core.register_on_chat_message(function(name, message) return true end)` | `events.on("player_chat", ...)`; `e:cancel()` instead of `return true` |
| `core.register_on_placenode(pos, node, placer)` | `events.on("block_placed", ...)` (`e.pos`, `e.block`, `e.player`) |
| `core.register_on_dignode(pos, node, digger)` | `events.on("block_broken", ...)` |
| `core.register_globalstep(function(dtime) end)` | `events.on("update", function(e) ... e.dt ... end)` |
| `core.register_on_shutdown` | `events.on("server_stop", ...)` |
| `core.register_on_newplayer` | `events.on("player_join", ...)` and check `e.info.new_account` |
| `core.register_on_mods_loaded` | `registry.on_mods_loaded(fn)` |
| `core.is_protected` / `register_on_protection_violation` | `events.on("before_block_edit", ...)` and `e:cancel("reason")` |
| `core.register_on_item_pickup` | `events.on("before_pick_up", ...)` (can cancel) |
| `core.register_on_dieplayer`, `on_respawnplayer`, `on_punchnode`, `on_craft`, `on_player_hpchange` | not yet (they come with #127 entities and #128 items) |

Differences you will notice: you get one table `e` and read fields by name; to say no you call `e:cancel()` (or `return false`)
instead of returning `true`; players are names (strings) for now. The Luanti names themselves (`core.register_on_*`)
arrive as a ready-made compatibility module in a later step; they will be thin wrappers over the events above.

### Old global hooks

`function on_block_broken(x, y, z, block, meta, player) ... end` still works, and still only one mod can own each name (the last
one to define it wins, unless it chains to the previous one by hand). That is the reason events exist. If you are updating a mod:
replace `function on_x(a, b) ... end` with `events.on("x", function(e) ... e.a, e.b ... end)`, and `return true` / `return false`
stay the same inside the function.

A hook defined after loading has finished (a mod loaded late, a reload) is picked up by `events.rebind()`; the engine does this itself.

### Cost

Events nobody listens to cost nothing. An event is only wired in when a mod listens to it, so `update` (every frame) only runs
your function if you ask for it. Keep `update` listeners short.

### Player objects: `e.who`

`e.player` stays the plain name. `e.who` is the player object (`lualib/players.lua`), made when you first ask for it:

```lua
events.on("block_broken", function(e) e.who:message("you broke " .. e.block); print(e.who:pos()) end)
local p = players.get("Gerold")        -- nil when nobody has that name online
p:pos()  p:position()  p:look()  p:dimension()  p:mode()  p:is_operator()  p:message(text)  p:kick(why)  p:teleport(x, y, z)
players.list()  players.names()  players.each(fn)
```
A handle always asks the engine, so it never goes stale. `e.who` is nil for events without a player. On a joined game the server
API is not there: `players.get` returns nil.

### Luanti names

`core.register_on_craft` (listens to `item_crafted`), `core.register_on_dieplayer(fn(player, reason))`, `core.register_on_respawnplayer(fn(player))` and
`core.register_on_player_hpchange(fn(player, hp_change, reason))` now work. `reason` is a table `{ type = "fall" | "drown" | "node_damage" | "set_hp", text = ... }`.
They are notifications: `register_on_player_hpchange(fn, true)` cannot change the damage (a warning is logged), and a true result from an
`on_respawnplayer` does not stop the normal respawn. `on_punchnode`, `on_punchplayer` and `on_item_eat` still do nothing.

**Where the player events run:** the player's health lives in the survival mod of the game the player plays, so `player_hpchange`, `player_died` and
`player_respawned` come in singleplayer, for a host, and in a joined player's OWN game. A dedicated server does not see them (it asks the player's game to
`kill` / `damage` with `server_action`). If you want a server to know, send a mod message from the listener (`engine.send_to_server`).

**Your own crafting screen:** `item_crafted` is emitted by Craft & Ruin's survival screens. If you build another crafting UI, emit it yourself:
`events.emit("item_crafted", { player = name, item = "mymod:thing", count = 1, recipe = "mymod:thing_recipe" })`.

### Not yet

A client-joined run of the new events (they were run in a singleplayer client; a joined client gets `block_changed` / `entity_*` only where the world
runs), events for blocks' own callbacks one block at a time (`on_construct`: see the block callbacks; neighbours: see block updates), punch and eat events.


### Hooks that do not exist (and so have no event)

`on_world_loaded`, `on_world_save`, `on_engine_init`, `on_frame_render` and `on_mouse_click` appear in some old mods but the engine never
calls them, so nothing happens if you define them. Use `update` for per-frame work, `render_hud` for drawing, and save your data whenever it
changes (`engine.set_storage`).

#### Example: tab completion for your /command

```lua
events.on("chat_complete", function(e)
    if (e.words[1] or ""):lower() == "home" and #e.words == 1 then e:add({ "set", "go", "list" }) end
end)
```

---

## N4. Tags

A tag is a named set of things: every log, every pickaxe, every kind of meat. If you know Luanti's groups, you already
know tags: **a block's `groups` are its tags**, and `"group:wood"` and `"#wood"` mean the same thing everywhere.

Runnable example: `examples/tags_basics/`. Tests: `lua tests/tags_test.lua`.

```lua
-- on the thing itself (as in Luanti)
engine.register_block("ruby", 1, 1, 1, "ruby.png", nil, { groups = { gem = 1 } })   -- now in #gem
-- ... or as a list, handy for mobs and items
entities.register("mymod:wolf", { tags = { "hostile" }, ... })

-- from anywhere, any time (also before the thing exists, also for things other mods own)
tags.add("gems", "ruby", "sapphire")
tags.remove("gems", "sapphire")

-- ask
tags.has("gems", "ruby")          -- true.  "#gems" and "group:gems" are accepted too
tags.list("gems")                 -- sorted ids
tags.of("ruby")                   -- every tag it is in
tags.matches(item, "#gems")       -- recipe-style: "#name", "group:name" or a plain item name
```

### What can be inside

```lua
tags.add("fuel", "#logs", "#planks", "coal", "charcoal_*")
```
`"#logs"` is everything in another tag, `"charcoal_*"` is every registered id starting with `charcoal_`, and a plain id
may be something that is not installed (it simply never matches). Tags that contain each other in a loop are survived
(the loop is ignored with a warning).

### Nothing has to load first

A tag is worked out when you ask. A global mod can `tags.add("logs", "mymod:ebony_log")` before the game has registered a
single block, and `#logs` is right afterwards. Removing works the same way. Adds and removes are applied by layer
(game, then mods, then world packs) and in load order, so a later removal wins.

### Data files

```json
{ "gems": { "title": "Gems", "values": ["ruby", "sapphire"], "remove": ["glass_gem"] } }
```
```lua
tags.load_file("tags.json")      -- in your init.lua
```

### Built in

`#tools` (every registered tool) and `#tool/pickaxe`, `#tool/axe`... (by tool type). Every group (`log`, `planks`, `leaves`,
`flower`...) is a tag too. Craft & Ruin's creatures mod adds `#wool`, `#meat`, `#raw_meat`, `#cooked_meat`, `#fish`.

### How Craft & Ruin uses tags

- **Leaf decay** asks tags, not names: a block counts as leaves if it is in `#leaves`, and as a log (what keeps leaves
  alive) if it is in `#log` (also written `#logs`). Your own tree works by giving its blocks the groups `leaves = 1` and
  `log = 1`, or with `tags.add("leaves", "mymod:foliage")` / `tags.add("log", "mymod:ebony_log")`. A leaf block whose name
  has no "leaves" in it now decays correctly, and removing a block from the tag stops it decaying.
  (Only if nothing at all is in the tag does leaf decay fall back to looking for "leaves" / "log" in the name.)
- `#logs` is the same set as `#log`: the guides use the plural, the groups use the singular, both work.
- Mod authors: prefer `tags.has("log", name)` over `name:find("log")` in your own code.

### Seeing who put what in

In chat: `/explain #meat`. In code: `tags.explain_text("meat")` (lines) or `tags.explain("meat")` (data).

```
tag #meat (Meat)
  cooked_beef   <- creatures (game, mods/creatures)  via #cooked_meat
```

### How this fits with groups

Groups stay what they were: a per-block value with a level (`cracky = 2`) that the engine's hardness and tool rules read.
Tags are the same names seen as sets, plus the things groups cannot do: sets of items that are not blocks (mobs, tools),
nesting, patterns, and adding to another mod's set without touching its files. You do not need to change any existing
`groups = {...}`; there is nothing to migrate.

Tags are also a registry kind (`registry.get_kind("tag")`), so a tag's title and description can be overridden like anything else.
Recipes, loot and tool rules will accept `"#name"` once they move onto the registry (the next tasks).

---

## N5. Recipes

**What this guide is for.** You want a new item to be craftable, a furnace to smelt something, a recipe removed or made
harder, or your own kind of machine with its own recipes. Everything here works in plain Lua *and* in JSON files, and
none of it needs a particular crafting screen: the base API knows every recipe in the game, and a crafting screen
(Craft & Ruin's survival inventory, a workbench, a machine of yours) simply asks "what does this grid make?".

- Runnable example: `examples/recipes_basics/` (copy it into `mods/` and read the console)
- Tests (they double as more examples): `lua tests/recipes_test.lua`
- Code: `lualib/recipes.lua` (one file; the header comment lists every call)
- Related guides: `tags.md` (`#planks`-style ingredients), `registry.md` (ids, layers, `/explain`), `loot.md` (what blocks drop)

Contents: [In five minutes](#n5-in-five-minutes) · [Ids](#n5-ids-the-one-idea-to-learn) · [Writing a recipe](#n5-writing-a-recipe) ·
[Every field](#n5-every-field-of-a-recipe) · [The kinds](#n5-the-kinds-of-recipe) · [JSON](#n5-recipes-as-data-json) ·
[Changing and removing](#n5-changing-and-removing-recipes-also-other-mods) · [Cookbook](#n5-cookbook) ·
[Finding recipes](#n5-finding-recipes) · [Crafting screens](#n5-for-a-crafting-screen) · [New kinds](#n5-making-a-new-kind-of-recipe) ·
[Craft & Ruin's recipes](#n5-craft--ruins-own-recipes-and-their-ids) · [Moving old code over](#n5-moving-old-code-over) ·
[Troubleshooting](#n5-troubleshooting)

---

### In five minutes

Make a folder `mods/ruby/` with a `mod.conf` (`title = Ruby`, `depends = base`) and this `init.lua`:

```lua
-- 1. an item (any block registered with an inventory image is an item)
engine.register_block({ name = "ruby", inventory_image = "ruby.png", stackable = true })

-- 2. a recipe for it, with an id
recipes.register("ruby:ruby_from_ore", {
    type = "shapeless", ingredients = { "ruby_ore" }, output = "ruby 2",
})

-- 3. a pickaxe: letters stand for items, spaces are empty cells
recipes.register("ruby:pickaxe", {
    type = "shaped",
    pattern = { "rrr",
                " s ",
                " s " },
    key = { r = "ruby", s = "stick" },
    output = "ruby_pickaxe",
})
```

That is all. Start the game, open the crafting grid, put three rubies over two sticks and the pickaxe appears. If it does
not, jump to [Troubleshooting](#n5-troubleshooting): the console says why in plain words.

---

### Ids: the one idea to learn

Every recipe has an **id** of the form `mod:name`, for example `survival:planks_oak` or `ruby:pickaxe`.

- The part before the colon is the name of **your mod** (the folder name). That keeps two mods from fighting over a name.
- The part after it names the recipe, not necessarily the item. One item can have many recipes
  (`survival:sticks_from_planks_oak`, `survival:sticks_from_planks_birch`...), so put what makes this one different
  into the name: `bed_red_from_reed`, `cooked_fish_from_raw_salmon`.
- Use only letters, digits and `_`, in lower case.
- **Pick ids once and never change them.** Other mods remove or change your recipe by its id, and so do modpacks.

Why it matters: with an id anybody (you, a modpack author, a server owner) can later write
`recipes.remove("ruby:pickaxe")` or `recipes.override(...)`, and `/explain ruby:pickaxe` shows who added, changed or
removed it. A recipe **without** an id still works, but the name made for it is only a guess (`yourmod:output_name`, or
`_runtime_:output_name` if it was registered after loading finished), and removing it is awkward.
**Always give recipes an id.**

Two ways to write the same recipe:

```lua
-- With the id as the first argument and a pattern (recommended).
recipes.register("ruby:pickaxe", { type = "shaped", pattern = { "rrr", " s ", " s " }, key = { r = "ruby", s = "stick" }, output = "ruby_pickaxe" })

-- Luanti style: rows of names. Pass id = "..." so it has a stable id too.
recipes.register_craft{ id = "ruby:pickaxe", output = "ruby_pickaxe",
                        recipe = { { "ruby", "ruby", "ruby" }, { "", "stick", "" }, { "", "stick", "" } } }
```

Both produce exactly the same recipe. Pick whichever reads better to you. (Registering the same id twice makes the
second one replace the first.)

---

### Writing a recipe

#### Output

```lua
output = "planks_oak 4"                       -- name and amount in one string
output = "planks_oak", count = 4              -- the same, in two fields
output = { item = "planks_oak", count = 4 }   -- the same, as a table
output = "stick"                              -- an amount of 1 is the default
```

#### Ingredients

An ingredient can be:

| You write | It means |
|---|---|
| `"log_oak"` | exactly that item |
| `"#planks"` | any item with the tag `planks` (see `tags.md`; `tags.add("planks", "planks_ruby")` makes yours count) |
| `"group:wool"` | any item in the group `wool` (Luanti spelling; works the same as a tag) |
| `""` (or a space in a `pattern`) | an empty cell |

Prefer tags when "any kind of X" is what you mean. A recipe with exact names is tried **before** one with tags, so a
specific recipe wins over a general one.

#### Shaped: pattern and key

```lua
recipes.register("mymod:bucket", {
    type = "shaped",
    pattern = { "i i",
                " i " },
    key = { i = "iron_ingot" },
    output = "bucket",
})
```
Each string is a row. Each letter is looked up in `key`. A space is an empty cell. Rows may be different lengths (short
rows are padded with empties). The recipe matches **anywhere** in the grid, so a 2x2 inventory grid and a 3x3 workbench
grid both accept it as long as it fits, and it also matches **mirrored** (set `mirror = false` for recipes that must not).

The Luanti way is the same thing as rows of names: `recipe = { { "iron", "", "iron" }, { "", "iron", "" } }`.

#### Shapeless

```lua
recipes.register("mymod:torch", { type = "shapeless", ingredients = { "coal", "stick" }, output = "torch 4" })
```
Order and position do not matter. Using the same item twice means you need two of it (`{ "ice", "ice", "ice" }`).

#### Needing a workbench: `station`

```lua
recipes.register("mymod:chest", { ..., station = "workbench" })                  -- one place
recipes.register("mymod:anvil", { ..., station = { "workbench", "smithy" } })    -- any of these
```
A recipe without a station can be made anywhere (including the 2x2 inventory grid). With a station it only matches
when the crafting screen says it is that station. Stations are just names: a screen of yours can pass
`station = "smithy"`, and then the smithy recipes (and the no-station ones) apply.

#### Things that stay behind: `replacements`

```lua
recipes.register("mymod:cake", {
    type = "shapeless", ingredients = { "bucket_milk", "sugar", "egg", "wheat" }, output = "cake",
    replacements = { bucket_milk = "bucket" },          -- the bucket is given back
})
```
Luanti's `{ { "bucket_milk", "bucket" } }` is accepted too. The crafting screen hands the replacement to the player.

---

### Every field of a recipe

| Field | Used by | Meaning |
|---|---|---|
| `type` | all | `"shaped"`, `"shapeless"`, `"cooking"`, `"fuel"`, or a type you registered. If left out it is guessed from the other fields. |
| `output` | all but fuel | `"item N"`, or `{ item=, count= }` (`result` is accepted as another spelling). |
| `count` | all but fuel | Amount, when `output` is only a name. |
| `pattern` + `key` | shaped | Rows of letters, and what each letter is. |
| `recipe` | shaped, shapeless, cooking, fuel | Luanti spelling: rows of names (shaped), a list (shapeless), one name (cooking/fuel). |
| `ingredients` | shapeless | List of names. |
| `mirror` | shaped | `true` by default. `false` = only this exact orientation. |
| `station` / `stations` | all | Where it can be made (see above). Missing = anywhere. |
| `replacements` | shaped, shapeless | What is given back, as `{ [used_item] = given_item }`. |
| `input` (or `ingredient`) | cooking, fuel | The one item that is cooked or burnt. |
| `cooktime` (or `time`) | cooking | Seconds in a furnace (default 10). |
| `burntime` (or `time`) | fuel | Seconds it burns (default 10). |
| `id` | `register_craft` only | A stable id (with `recipes.register` the id is the first argument). |
| anything else | all | Kept as written (for example `title`, `notes`, `experience`). Your own machine can read it. |

---

### The kinds of recipe

#### Cooking (furnaces and the like)
```lua
recipes.register("mymod:glass_from_sand", { type = "cooking", input = "sand", output = "glass", cooktime = 8 })
```
A furnace asks `recipes.cooking_for("sand")`, which gives `{ output = { item, count }, time, id }`.

#### Fuel
```lua
recipes.register("mymod:coal_fuel", { type = "fuel", input = "coal", burntime = 80 })
recipes.register("mymod:log_fuel",  { type = "fuel", input = "#logs", burntime = 15 })   -- tags work here too
```
`recipes.fuel_time("coal")` is `80`; an item that is not a fuel gives `0`.

#### Your own kinds
See [Making a new kind of recipe](#n5-making-a-new-kind-of-recipe).

---

### Recipes as data (JSON)

Put recipes in a `.json` file instead of Lua. Good for large sets, for modpacks, and for people who do not write Lua.
Use the **same field names** as in Lua. The file is a map of id to recipe:

```json
{
  "ruby:pickaxe": {
    "type": "shaped",
    "pattern": ["rrr", " s ", " s "],
    "key": { "r": "ruby", "s": "stick" },
    "output": "ruby_pickaxe"
  },
  "ruby:ruby_block": {
    "type": "shaped",
    "pattern": ["rrr", "rrr", "rrr"],
    "key": { "r": "ruby" },
    "output": { "item": "ruby_block", "count": 1 }
  },
  "ruby:ruby_from_block": {
    "type": "shapeless",
    "ingredients": ["ruby_block"],
    "output": "ruby 9"
  },
  "ruby:smelt_ore": { "type": "cooking", "input": "ruby_ore", "output": "ruby", "cooktime": 12 }
}
```

Load it from your `init.lua`:

```lua
recipes.load_file("recipes.json")      -- a file inside your mod's folder
```

Or from a table you built: `recipes.load({ ["ruby:x"] = { ... } })`. (A JSON *list* of recipes also works if each one has an
`"id"` field.) A mistake in a recipe is an error that names the recipe id and what is wrong, so you find it straight away.

---

### Changing and removing recipes (also other mods')

All of these take effect for every crafting screen at once.

```lua
recipes.remove("survival:sign_oak")                 -- hide one recipe by its id
recipes.restore("survival:sign_oak")                -- bring it back
recipes.remove_output("tnt")                        -- hide every recipe that makes tnt
recipes.override("farming:bread", { output = "bread 2" })            -- change fields of one recipe
recipes.override("survival:workbench_from_planks_oak", { station = "workbench", count = 2 })
recipes.override("ruby:pickaxe", { pattern = { "rrr", " s " }, key = { r = "ruby", s = "stick" } })   -- a new shape
```

Details worth knowing:

- **`override` takes fields the way you write a recipe**: `output = "bread 2"`, `count = 2`, `station = "..."`,
  `cooktime` / `burntime`, `pattern` + `key`, `recipe = ...`, `ingredients = ...`. Anything you do not mention stays as it
  was. An explicit `count` wins over a number inside `output = "name N"`.
- **`remove` and `override` by id work from a mod that loads before the game's mods too**: the change is remembered
  and applied when the recipe appears, so load order is not something to worry about.
- **`remove_output(item)` is order-aware on purpose.** It hides the recipes for that item that were registered *before* the
  call (by lower layers, or earlier in your own mod). A recipe your mod registers afterwards stays. So "remove the old
  one and add mine" works in either order and never removes your own.
- Removed recipes are not deleted: `/explain mymod:id` still shows them, marked removed, and by whom.
- Layers: engine < base < game < mods < world. A later layer wins over an earlier one, so a mod can change the game's
  recipes and a world's own overrides can change the mod's. `registry.override` and friends work the same on recipes
  (see `registry.md`).
- You change *recipes* here, not items. To change an item itself (durability, stack size) see `registry.md`.

---

### Cookbook

**Make a vanilla recipe harder (tools cost more).**
```lua
recipes.override("farming:stone_hoe", { pattern = { "ss", " i", " s" }, key = { s = "stone", i = "iron_ingot" } })
```

**Remove a recipe, and give it a replacement of your own.**
```lua
recipes.remove("survival:sign_oak")
recipes.register("mymod:sign_oak", { type = "shaped", pattern = { "ppp", "ppp", " s " }, key = { p = "planks_oak", s = "stick" },
                                      output = "sign_oak 2" })
```

**An alternative way to craft something (both work).** Add a second recipe with a different id.
```lua
recipes.register("mymod:sticks_from_bamboo", { type = "shaped", pattern = { "b", "b" }, key = { b = "bamboo" }, output = "stick 2" })
```

**Make a custom wood work with recipes written with tags.** Do not copy every recipe. Add your planks to the tag:
```lua
tags.add("planks", "planks_ruby")
```
Craft & Ruin's own recipes name each wood exactly (`planks_oak`), so for them add a recipe per wood with your own id.

**Get an ingredient back (not consumed).**
```lua
recipes.register("mymod:book_and_quill", { type = "shapeless", ingredients = { "book", "ink", "feather" }, output = "writable_book",
                                            replacements = { ink = "glass_bottle" } })
```

**Block every way to make something.** `recipes.remove_output("tnt")` in a mod that loads after the one that adds it.

**Change how fast something cooks or how long fuel lasts.**
```lua
recipes.override("mymod:glass_from_sand", { cooktime = 4 })
recipes.override("mymod:coal_fuel", { burntime = 120 })
```

**List everything a mod added** (handy to check your work):
```lua
for _, r in ipairs(recipes.list{ owner = "ruby" }) do print(r.id, r.output and r.output.item) end
```

---

### Finding recipes

```lua
recipes.get("survival:planks_oak")                     -- one recipe (a copy) or nil
recipes.for_output("planks_oak")                       -- every recipe that makes it
recipes.uses_of("log_oak")                             -- every recipe that uses it (tags and groups included)
recipes.list{ type = "shaped", output = "stick", owner = "mymod", station = "workbench", uses = "coal" }   -- all filters optional
```
Every result has its `id`, `type`, `output` (`{ item, count }`) and the other fields. Removed recipes are not listed.
Results are copies: changing them does nothing, use `override`.

---

### For a crafting screen

You do not need survival's screen. Any screen, machine or command can ask:

```lua
-- Which recipe does this grid make?
local r = recipes.match{ w = 3, h = 3, cells = { "log_oak", "", "", "", "", "", "", "", "" }, station = "workbench" }
-- r = { id = "survival:planks_oak", output = { item = "planks_oak", count = 4 }, replacements = { ... } } or nil

-- Or: what must I take out of the grid, and what do I hand the player?
local plan = recipes.craft{ w = 2, h = 2, cells = { ... } }
--   plan.take = cell numbers that lose one item      plan.give = { { item = "...", count = n }, ... }   (output + replacements)
recipes.cooking_for("iron_ore")     --> { output = { item, count }, time, id }  or nil
recipes.fuel_time("coal")           --> seconds (0 = not a fuel)
```
`cells` is a flat list, row by row, `""` for empty. The grid may be any size and the recipe may be smaller than it. Pass
`station = "..."` for the place the player is at (omit it for the plain inventory grid).

---

### Making a new kind of recipe

For a grinder, a brewing stand, an anvil: register a type, then add recipes of that type. The library stores and
validates them; **your machine** decides what to do with them.

```lua
recipes.register_type("grinding", { title = "Grinding" })
recipes.register("mymod:flour", { type = "grinding", input = "wheat", output = "flour 2", time = 5, experience = 0.3 })

-- in your machine's code:
for _, r in ipairs(recipes.list{ type = "grinding" }) do
    if r.input == held_item then start_grinding(r.output.item, r.output.count, r.time) end
end
```
Unknown types are rejected with the list of known ones, which catches typos like `"shapless"`.

---

### Craft & Ruin's own recipes and their ids

Every recipe in the game has an id, so you can remove or change any of them. The namespace is the mod that adds it.

| Id | Makes | Notes |
|---|---|---|
| `survival:planks_<wood>` | 4 planks | from a log; woods: `oak birch spruce jungle` (and any other wood the game has) |
| `survival:workbench_from_planks_<wood>` | workbench | 2x2 planks, fits the inventory grid |
| `survival:sticks_from_planks_<wood>` | 4 sticks | two planks, stacked |
| `survival:slab_<wood or stone>` | 6 slabs | `stone` and `andesite` too |
| `survival:stairs_<wood or stone>` | 4 stairs | the staircase shape |
| `survival:sign_<wood>` | 3 signs | six planks over a stick |
| `doors:door_oak` | 3 doors | 2x3 planks |
| `beds:bed_<colour>` | a bed | wool over planks; `beds:bed_red_from_reed` uses reeds |
| `farming:wooden_hoe`, `farming:stone_hoe`, `farming:scythe`, `farming:bread` | | |
| `snow:snow_block`, `snow:snowball_from_block`, `snow:snow_layers`, `snow:packed_ice`, `snow:blue_ice` | | |
| `creatures:cooked_<food>_from_<raw>` | cooked food | raw food + a stick, e.g. `creatures:cooked_fish_from_raw_salmon` |
| `creatures:shears` | shears | |
| `mirrors:*` | mirrors | from the mirrors library |

To see them all: `for _, r in ipairs(recipes.list()) do print(r.id) end`.

Examples:
```lua
recipes.remove("beds:bed_red_from_reed")                          -- beds only from wool
recipes.override("creatures:cooked_beef_from_raw_beef", { output = "cooked_beef 2" })
recipes.remove_output("shears")                                   -- no shears at all
```

---

### Moving old code over

If your mod still calls `survival.register_craft` (Craft & Ruin's old name), it keeps working: it forwards to
`recipes.register_craft`. To get the benefits of ids:

| Before | After |
|---|---|
| `survival.register_craft({ output = "x", recipe = {...} })` | `recipes.register_craft{ id = "mymod:x", output = "x", recipe = {...} }` (or `survival.register_craft({ id = "mymod:x", ... })`, which is the same) |
| two recipes for the same output | give each its own id: `mymod:x_from_a`, `mymod:x_from_b` |
| recipes made inside `on_update` or after loading | fine; give them an id, otherwise the id is `_runtime_:name` |
| `survival.find_recipe`, `survival.list_recipes` | `recipes.match`, `recipes.list` |
| `furnaces.register_recipe`, `furnaces.register_fuel` | still work (stored in `recipes`); new code: `type = "cooking"` / `"fuel"` |

From **Luanti**: `minetest.register_craft` becomes `recipes.register_craft` with the same table. Shaped `recipe` rows,
`type = "shapeless"`, `"cooking"` (with `cooktime`), `"fuel"` (with `burntime`), `replacements` and `group:name` all work.
`minetest.clear_craft{ output = "x" }` is `recipes.remove_output("x")`. (The compatibility layer, `luanti_compat.md`, maps
these for you when you import a mod.)

From **Minecraft data packs**: `pattern` and `key` are the same, `ingredients` is the same, and the result is `output`
with `item` and `count`. Use `#tag` where a data pack writes a tag.

---

### Troubleshooting

The console prints a line starting with `[Recipes]` for the usual mistakes, naming the recipe id and the mod.

| Symptom | Likely cause and fix |
|---|---|
| Nothing happens when I put the items in | An item name is wrong. After loading the game prints `recipe 'mymod:x' (mod mymod) uses 'sandd', which no mod registered - did you mean sand?`. Fix the name. |
| It works at the workbench, not in the 2x2 grid | The recipe is bigger than 2x2, or has `station = "workbench"`. |
| It works one way round but not mirrored | You set `mirror = false`. |
| `pattern letter 'x' has no entry in key` | A letter in `pattern` is missing from `key` (a space is the only letter that needs no entry). |
| `unknown recipe type 'brewing'` | Call `recipes.register_type("brewing", {...})` before registering recipes of that type. |
| `[Registry] ... registers ids in the 'x' namespace` | The id's namespace is not your mod's name. Use your mod's folder name, or `registry.allow_namespace("x")` if it is on purpose. |
| `remove_output` did not remove my own recipe | It only hides recipes registered before the call. Call it before your own `register`. |
| A second recipe replaced the first | Same id twice. Give each recipe its own id. |
| `recipes.override` seems to do nothing | The id is probably wrong (a typo is silent, because the change may be for a recipe that appears later). `/explain the:id` tells you whether the recipe exists and which changes apply. |
| My general recipe never wins | A recipe with exact names is tried before one with tags. Make the special one exact and the general one a tag. |
| I do not know which mod added a recipe | `/explain survival:planks_oak` (or `registry.explain_text(id)`): who registered it, and every change since. |

Still unclear? `print(#recipes.list{ output = "your_item" })` and print the ids that come back: that is exactly what the game sees.

---

### For authors of crafting screens (porting note)

Replace your own recipe table with these calls: `recipes.match` (or `craft`, which also tells you what stays behind) to ask,
`recipes.list` to show a recipe book. In Craft & Ruin's survival mod `survival.register_craft` forwards to
`recipes.register_craft`, and `survival.find_recipe` / `list_recipes` read from `recipes`. `lualib/furnaces.lua` keeps
its calls (`furnaces.register_recipe`, `register_fuel`) but stores them here, and `lualib/crafts.lua` (the recipe list screens
like JEI show) reads from here too.

### When something is wrong while the mods load

Loading must never freeze or stop half way because of one bad recipe, so:

* A recipe that cannot be read (`recipes.register_craft{...}` / `recipes.register(...)` with a missing output, a broken pattern, a taken id...) is **skipped**: the problem is printed, shown on the **loading screen** (orange lines under the progress bar: a count and the latest few) and the rest of your mod file keeps running. After loading, the same mistakes raise a Lua error as before.
* Recipes that name an item nobody registered are listed once the mods have loaded (first 25 in the log, with "did you mean"; the rest only counted). The check shows its progress ("Checking recipes 40 / 3217") and keeps the window alive.
* Any mod file that runs longer than 60 s (a loop that never ends) is stopped with an error naming the file; the game goes on without the rest of it. The world generator threads, which run the same mod files, have the same limit.
* Your own mods can use the same channel: `engine.report_load_problem("MyMod", "what is wrong")` (log + loading screen), `engine.get_load_problems()` (list of strings), and, from inside a long job, `engine.loading_tick("what I am doing")` to redraw the loading screen. In `lualib` code: `registry.report_problem(source, text)`.

Note: `mods/base/recipes.lua` and `lualib/recipes.lua` are two copies of this module; the one in `mods/base/` is the one `require("recipes")` finds first. Keep them in step (the `lualib` copy also has the "disabled block" check that the `mods/base` copy lacks).


#### How the problems look on the loading screen

Problems reported while the mods load (`engine.report_load_problem(source, text)`, or `registry.report_problem`) are shown on the loading screens in a card under the progress bar: an amber header with the count, then the latest rows, each with a coloured chip naming the source (the colour comes from the source name, so one mod always has the same colour) and the message. Long messages are shortened, and "+ N more" points at the log, which has everything. Both the engine's own loading screen (while mods load) and `mods/base/loading.lua` (while the world opens) draw it. A custom `render_loading` can read the list with `engine.get_load_problems()`.

---

## N6. Loot tables

What a block, a mob or a chest gives you, in one place. Nothing to migrate: `drops = "item"` on a block and
`drops = { { "item", fewest, most } }` on a mob keep working. Loot tables are what they turn into, and what other mods can change.

Module: `lualib/loot.lua` (global `loot`). Example: `examples/loot_basics/`. Test: `tests/loot_test.lua`.
It does not need a survival mod.

### The short ways

```lua
engine.register_block("ruby_ore", 1,1,1, "ruby_ore.png", nil, { drops = "ruby" })             -- one thing (already worked)
entities.register("mymod:boar", { drops = { { "pork", 1, 3 }, { "leather", 0, 2 } } })        -- { item, fewest, most } (already worked)
-- new: a block can list drops too, each line with its own chance and conditions
engine.register_block("leaves", 1,1,1, "leaves.png", nil, { drops = {
    { "stick", 1, 2 }, { "apple", 1, 1, chance = 0.05 } } })
```

### Changing someone else's loot (this is why it exists)

Targets are `"block:<name>"`, `"entity:<name>"` (the name the mob was registered with, e.g. `entity:creatures:pig`)
or the id of a table of your own. Works from any mod, also one loaded before the game (override layers: see overrides.md).

```lua
loot.add_entry("block:iron_ore", { item = "flint", count = { 1, 3 }, chance = 0.25 })
loot.remove_item("block:gravel", "flint")         -- a name, or "#tag"
loot.set("block:stone", "cobble")                 -- replace everything
```

### Full tables (chests, fishing, bosses)

```lua
loot.register("mymod:chests/dungeon", {
    pools = {
        { rolls = { 2, 4 }, entries = {          -- roll 2 to 4 times, pick ONE entry per roll by weight
            { item = "bread", count = { 1, 3 }, weight = 10 },
            { item = "diamond", weight = 1 },
            { empty = true, weight = 4 },
        } },
        { each = true, entries = { { item = "torch", count = { 2, 6 } } } },   -- each = every entry on its own
    },
})
local stacks = loot.roll("mymod:chests/dungeon", { luck = 1 })   -- { { item = "bread", count = 2 }, ... }
```

An entry: `item = "name"`, `item = "#tag"` (one random member), `loot = "other:table"` (roll that one too) or `empty = true`;
`count = 3` or `{ min, max }`, `weight = 1`.
A pool: `rolls` (number or `{ min, max }`), `bonus_rolls` (extra rolls per point of `luck`), `each = true`, `chance`, `when`.

### Conditions (all must hold)

| Key | Meaning |
|---|---|
| `chance = 0.25` | or `{ base = 0.05, per_level = 0.02, enchant = "looting" }` |
| `tool = "pickaxe"` | tool type, item name or `#tag`; `not_tool` is the opposite |
| `min_level = 2` | tool harvest level |
| `enchant = "silk_touch"` | needs it (a list means any of them); `no_enchant` is the opposite |
| `killer = "player"` | mobs killed by a player only |
| `bonus = { enchant = "fortune", per_level = 1 }` | adds 0..level*per_level to the count |
| `when = function(ctx) ... end` | anything else |

`ctx`: `tool`, `tool_type`, `tool_level`, `enchants`, `luck`, `killer_is_player`, `pos`, `block`, `random`.
The engine fills it in when a block is dug or a mob dies; when you call `loot.roll` yourself pass what matters.

### JSON

```json
{ "block:coal_ore": [["coal", 1, 2], { "item": "diamond", "chance": 0.01 }],
  "mymod:fishing": { "pools": [ { "entries": [ { "item": "raw_fish", "weight": 60 } ] } ] } }
```
`loot.load_file("loot.json")` (relative to your mod). `when` functions are Lua only.

### Changing a table that does not exist yet

`loot.set("creatures:shear/white", ...)` from a mod that loads *before* the game's mods is fine: your change is kept
and applied on top once the table is registered, whichever mod registers it. A table nobody ever registers is created
from your `set` when loading finishes. (`block:` and `entity:` targets are made at once.)

### Looking

`loot.describe("block:iron_ore")` returns `{ { item, min, max, chance, note, by } ... }` (for tooltips or a recipe book),
`loot.targets()` lists everything with a table, `/explain` and `registry.explain` work on table ids.

### How it hooks in

Blocks and mobs are only asked when something changed them (a list `drops`, `add_entry`, `set`...). Otherwise the engine
does what it always did, so nothing existing is slower or different. Tool strength rules ("stone by hand gives nothing") are
checked first, then loot. A block's own `on_dig` or the global `on_dig_block` can still handle the drops itself.

### Craft & Ruin's own loot tables (what you can change)

Besides every block's and mob's own drops (`block:<name>`, `entity:<name>`, as above), the game has a few tables of its own.
All of them are ordinary loot tables: `loot.add_entry`, `loot.remove_item`, `loot.set` and `/explain <id>` work on them.

| Table id | When it rolls | Default |
|---|---|---|
| `leafdecay:decay/<leaves>` (e.g. `leafdecay:decay/leaves_oak`) | a leaf decays, or is broken by hand | 5% sapling of that tree, 2% 1-2 sticks, oak only: 0.5% apple (only items the game has) |
| `creatures:shear/<colour>` (e.g. `creatures:shear/red`) | a sheep of that colour is sheared | 1-3 wool of that colour |
| `block:<plant>` | a plant pops off because its support went away | what breaking it gives (usually itself) |

```lua
-- Oak leaves also drop a feather sometimes:
loot.add_entry("leafdecay:decay/leaves_oak", { item = "feather", chance = 0.01 })
-- No sticks from leaves at all:
for _, id in ipairs({ "leaves_oak", "leaves_birch", "leaves_spruce", "leaves_jungle", "leaves_acacia" }) do
    loot.remove_item("leafdecay:decay/" .. id, "stick")
end
-- Shearing gives 2-5 wool:
loot.set("creatures:shear/white", { { "wool_white", 2, 5 } })
```
A leaf table is made the first time it is needed, so changes made at load time are applied on top of it. The older
`leafdecay.register_drops(leaves, list)` and `leafdecay.settings.drops` still work and fill the same table.
(Why a table per kind of leaves: a birch leaf and an oak leaf drop different saplings.)

### Chests, fishing and disabled blocks

```lua
loot.fill(x, y, z, "mymod:chest/hut")            -- fills the container block there (a chest from containers.lua) from a loot table
loot.fill(x, y, z, "mymod:chest/hut", { list = "main", ctx = { luck = 1 }, random = my_seeded_random })
```
The stacks go into random free slots (a stack bigger than one slot is split). A container block placed by a script has no slots
until something sets them up; `loot.fill` makes them from the container's definition. It writes block data, so it needs the
running world - not the world generator.

In a structure template, `"@loot:mymod:chest/hut"` as a palette entry puts `structures.loot_container` (default `"chest"`; set it to
your container block) there and fills it the first time the area is loaded near a player, so every chest differs:

```lua
structures.register("mymod:hut", { template = { palette = { ["#"] = "planks", c = "@loot:mymod:chest/hut" }, layers = { { "#c#" } } } })
```

**Fishing.** `loot.fish{ luck = 0 }` returns what a line pulls out: it first picks the kind (fish 85, junk 10, treasure 5 - each
level of luck moves chance from junk to treasure), then an item from `loot.fishing .. "/fish"`, `"/junk"` or `"/treasure"`
(default `"gameplay:fishing/..."`; Craft & Ruin registers all three, change them with `loot.add_entry`). This is only the catch:
the rod, the bobber and the bite are the game's - call `loot.fish` when the bite happens.

**Disabled blocks** (`registry.disable("block", name)`) drop nothing when dug - not even themselves - and a block whose `drops` item is
disabled drops nothing either.

### When marker chests fill (render distance)

The generator only places an invisible marker; the world turns it into a chest and fills it. That runs as an ABM, which works only
near players - by default `structures.marker_radius = 8` chunks around each player (about the render distance), so a chest is real
and full before it can come into view. Set `structures.marker_radius` in your game before the first `@loot:` template is used to
change it (higher = work further out). Any ABM can take its own `radius = <chunks>` too:

```lua
engine.register_abm{ nodenames = { "mymod:thing" }, interval = 5, chance = 1, radius = 10, action = function(x, y, z) end }
```

A chunk nobody is near stays as the generator left it (markers and all) until a player walks within the radius; nothing can open a
chest there, so nothing is lost.

### The loot browser

- `/loot` lists every loot table; `/loot <part of a name>` filters; with one match (or an exact name) it prints what that table drops,
  with counts, chances and conditions; `/loot item:<item>` says which tables can give an item.
- From Lua: `loot.browse(query)` returns the lines, `loot.where(item)` the tables that can give it, `loot.describe(table)` the rows.
- With the JEI mod switched on, every item that a loot table can give shows a "Loot: <table>" card (chance in the note) next to its
  crafting recipes - a recipe-book style "where do I find it".

### Not yet

Nothing is open here. (The fishing rod and bobber are in the `ranged` library.)

---

## N7. Block updates: neighbours, ticks, observers

The engine has no redstone. It gives you three small things; a power, pipe or "bud" mod is built from them
(`examples/power_mod/` is one in about 70 lines).

```lua
engine.register_block("my_lamp", 1, 1, 0.5, "lamp.png", nil, {
    on_neighbor_change = function(pos, info)          -- a block next to me was placed, removed or replaced
        print("something changed to my " .. info.side .. ": " .. info.old .. " -> " .. info.new)
    end,
    on_state_change = function(pos, info) end,        -- the same, and also when only its state (metadata) changed (an observer)
    on_scheduled_tick = function(pos)                 -- I asked to be woken: engine.schedule_tick
        engine.set_block(pos.x, pos.y, pos.z, "my_lamp_off")
    end,
})
engine.schedule_tick(x, y, z, 10)                      -- in 10 ticks (20 ticks = 1 second)
```

Callbacks are Luanti-style: a function in the block's definition that gets `pos`. They work with no survival mod, on a
dedicated server, in singleplayer and when hosting. Luanti people: this is `on_neighbor...`-style notifications plus node timers,
but in whole ticks, saved with the world, and with a fixed order.

### `info`

| Field | Meaning |
|---|---|
| `info.from` | `{x,y,z}` of the block that changed |
| `info.side` | where it is, seen from you: `"west"`, `"east"`, `"down"`, `"up"`, `"north"`, `"south"` |
| `info.old`, `info.new` | block names before and after (`"air"` for nothing) |
| `info.old_meta`, `info.meta` | metadata before and after |

`on_neighbor_change` fires when the *block* changed (placed, dug, replaced). `on_state_change` fires for that **and** when only
the metadata changed (a door opened, a lever flipped). A bud/observer block uses `on_state_change` and looks at `info.side`.

### Functions

| Call | What it does |
|---|---|
| `engine.schedule_tick(x,y,z, delay [, priority])` | wake that block in `delay` ticks; `true`, or `false` if one is already waiting there (cancel first to change it). Saved with the world. If the block is replaced meanwhile, the tick is forgotten. |
| `engine.cancel_tick(x,y,z)` / `engine.scheduled_tick(x,y,z)` | cancel / how many ticks are left (or nil) |
| `engine.update_neighbors(x,y,z)` | tell the six neighbours as if this block had been replaced (you changed something the engine cannot see) |
| `engine.notify_state_change(x,y,z)` | tell them as if its state changed (after you changed its block data) |
| block option `update_diagonals = true` | this block also hears about changes in the 8 cells one step up/down on its four sides (`info.diagonal = true`, `info.side = "diagonal"`): for wires that climb steps |
| `engine.without_updates(function() ... end)` | edits inside tell nobody. This is the "no update" flag: use it for big edits and when you already know the answer |
| `engine.tick_control{ rate=, frozen=, step= }` | the clock: speed (20 is normal), freeze, advance by hand |
| `engine.tick_info()` | `{ rate, frozen, tick, scheduled, queued, last_updates, throttled, limits }` |
| `engine.update_limits{ per_tick=, loop_limit=, queue_limit= }` | the safety limits below |

Operators also get a chat command: `/ticks` (show), `/ticks freeze`, `/ticks step 5`, `/ticks rate 5`, `/ticks run`.
Slow it down or step it to watch a circuit work, one tick at a time.

### The order (you can rely on it)

Like Luanti's server step, every tick (20 a second) runs in this order:
1. **Global steps**: `events.on("update")` / `on_update` mod code.
2. **ABMs and random ticks** (`engine.register_abm`, `engine.register_random_tick`).
3. **Block timers** (`start_block_timer`), then **scheduled ticks that are due** (earliest first, then higher `priority`, then asked-for order).
4. **The changes made since**, oldest first. For each change its six neighbours are told: west, east, down, up, north, south.
   If a callback changes more blocks, those go to the end of the line: they run in the same tick while there is budget left, otherwise next tick.
5. **Mobs / entities** (`on_step`).

Mod load order: global mods first, then the game's mods (alphabetical, `depends` respected). Luanti loads the game's mods first; that is the one difference.

Because a block you change inside a callback is handled *later*, not inside your function, there is no deep recursion and
no surprise re-entry.

### Safety limits (loops cannot hang the game)

* A block is told at most **64 times per tick** (`loop_limit`). A clock that feeds itself is skipped for the rest of that tick
  and a warning names the block: `[Block updates] the block power_wire at 1,2,3 was told about changes more than 64 times in one tick - a loop?`
* A tick runs at most **4096 notifications** (`per_tick`); the rest wait for the next tick, with a warning.
* More than **50000** waiting: the newest are dropped, with a warning. (If you edit thousands of blocks, wrap it in
  `engine.without_updates`.)
* A callback that runs longer than the mod time limit is stopped like any other mod code.

The good habit, like in every redstone-style system: give feedback a **delay**. `engine.schedule_tick(pos, 1)` inside
`on_neighbor_change` turns "react now" into "react next tick", which is what makes repeaters and clocks safe.

### What the engine does not do

* Blocks are not told about changes **in chunks that are not loaded**.
* Changes made directly while generating terrain (world generators) do not notify anyone.
* `block data` (chests, furnaces) changes tell nobody by themselves: call `engine.notify_state_change` if neighbours should know.
* Scheduled ticks are saved in `scheduled_ticks.txt` in the world's folder (per dimension), not inside each chunk.
* Random ticks, ABMs, LBMs and timers (`on_timer`) are separate and unchanged; `/ticks` steers only the updates described here.

### Per-block state

A block can remember things: its metadata (a number, 0-255, see `engine.set_block_meta`) and its **block data** (a table of text values
and item lists, saved with the chunk: `engine.get_block_data` / `set_block_data`, or `require("containers")`). Block data is
kept where the world runs and is not sent to other players. For shape-like state (stairs facing, slab half, waterlogging)
use `engine.get_block_state` / `set_block_state`.

### Later additions

- **Silent edits, one call:** `engine.set_block(x, y, z, "stone", { update = false })` and
  `engine.set_block_meta(x, y, z, name, meta, { update = false })` change a block without telling anybody (the same as wrapping the call
  in `engine.without_updates`, which stays the way to do many edits at once). Flag from `lualib/setblock.lua`; ignored in the world generators' own Lua states.
- **Block data tells the neighbours, if you ask:** `engine.set_block_data(x, y, z, data, true)` also sends a state change (`on_state_change`
  of the neighbours). Off by default: a furnace writing its data every tick would wake everything around it.
- **Unloaded neighbours:** a change next to a chunk that is not loaded used to be lost for the blocks over there. It now waits
  (newest per block, at most 20000, five minutes - `engine.update_limits{ wait_ticks = 6000 }`) and is delivered when the chunk loads.
- **Events:** `block_changed` (any block) and `block_tick` on the event bus, see `docs/guides/events.md`.

### Luanti comparison

| Luanti | Here |
|---|---|
| `minetest.get_node_timer(pos):start(s)` + `on_timer` | `engine.start_block_timer` + `on_timer` (seconds, not saved) **or** `engine.schedule_tick` + `on_scheduled_tick` (ticks, saved, ordered) |
| `minetest.check_for_falling(pos)` / `nodeupdate` | `on_neighbor_change` |
| `register_abm` / `register_lbm` | `engine.register_abm` / `register_lbm` (already there) |
| `on_construct`, `on_destruct`, `after_destruct` | the same names (already there) |
| `minetest.swap_node(pos, node)` (no callbacks) | `engine.set_block(x, y, z, name, { update = false })` or `engine.without_updates(function() ... end)` |

Example: `examples/power_mod/`. Test: run it in a world and use `/ticks step`.

### A stopwatch for mods

The sandbox has no `os`. `engine.clock()` returns monotonic seconds since the engine started (it says nothing about the real date): use it to time your own work, e.g. `local t = engine.clock(); ...; print((engine.clock() - t) * 1000 .. " ms")`. The game and the dedicated server both have it.

---

## N8. Mob upgrades: saved data, size, projectiles, breeding, riding

Small libraries on top of `entities.register`. All are plain Lua in `lualib/`, loaded by the base mod, with no survival mod needed.
Tests: `tests/entity_libs_test.lua`. Example: `examples/mobs_plus/`.

### 1. A table that belongs to one mob, saved: `self.data`

```lua
entities.register("mymod:dog", {
    hitbox = { 0.6, 0.8 },
    on_right_click = function(self, player, item)
        self.data.owner = player           -- remembered after saving and loading the world
        self.data.tamed = true
    end,
})
```
`self.data` is a plain table (numbers, text, true/false, lists, tables - no functions). You do not write `on_save` / `on_spawn`
for it. If you do write them, they keep working: `on_save` returns what it always returned and `on_spawn` gets it back.
Worlds saved before this still load.

### 2. Size and tilt of one mob

```lua
self:set_scale(0.5)        -- half size (1 = as registered). The hitbox stays the type's...
self:set_scale(0.5, true)  -- ...unless you pass true: then the hitbox shrinks too (smaller to hit, fits through 1-block gaps, paths use it)
self:set_hitbox_scale(1.2) -- the hitbox alone;  self:get_hitbox_scale()
self:set_rotation(pitch, roll)   -- degrees: tilt forward/back, lean sideways (90 = lying on its side)
local s = self:get_scale(); local p, r = self:get_rotation()
```
Everybody sees it, also on a server. They are saved with the mob (inside `self.data`'s wrapper).

#### A model or texture for one mob

```lua
cow:set_model("pig.geo.json", "pig.png")   -- this one cow now looks like a pig (files as in entities.register)
cow:set_model(nil, "cow_brown.png")        -- only the texture (nil keeps what it has)
cow:set_model("", "")                      -- back to the type's own look
local model, texture = cow:get_model()
```
Everybody sees it, also on a server (protocol 15); the engine builds each model/texture pair once and keeps it. Hitbox, animations
and AI stay the type's: it is a coat of paint, not a new mob. Saved with the mob.

#### Attaching one mob to another

```lua
parrot:attach_to(cow, 0, 1.6, 0)     -- (parent, x forwards, y up, z to the right of the parent's facing)
parrot:attach_to(cow, 0, 1.6, 0, false)   -- the offset does not turn with the parent (and the parrot keeps its own yaw)
parrot:detach();  parrot:get_attached() --> parent id, x, y, z (or nil);   cow:get_children() --> list of ids
```
An attached mob does not walk, fall or get pushed by itself: each step it is put at the parent's position (+ the offset, turned
with the parent) and takes its yaw. Chains work (a parrot on a rider on a horse). If the parent dies or goes away the child is free
again. Attachments are not saved: re-attach in `on_spawn` from `self.data` if you want them kept.

### 3. Projectiles

```lua
projectiles.register("mymod:arrow", {
    model = "arrow.geo.json", texture = "arrow.png",      -- like any mob
    speed = 30, gravity = 12, damage = 4, lifetime = 20,
    on_hit_entity = function(self, target, info) end,     -- return false to fly on
    on_hit_player = function(self, name, info) end,
    on_hit_block  = function(self, pos, info) end,
})
projectiles.shoot("mymod:arrow", { x, y, z }, { dx, dy, dz }, { owner = "bob", speed = 40, damage = 6 })
```
It flies in small steps (no tunnelling through thin walls), turns to face where it goes, never hits its owner,
hurts mobs and players by `damage`, and disappears after `lifetime` seconds. Fireballs: `damage = 0` and do the rest in
`on_hit_block` (`explosions.create(...)`). Entities only move near players, like every mob.

### 4. Breeding and babies

```lua
entities.register("mymod:cow", breeding.apply({
    hitbox = { 0.9, 1.4 }, model = "cow.geo.json",
}, {
    food = { "wheat" },        -- items, or "#tag"
    baby_scale = 0.5, love_time = 30, cooldown = 300, grow_time = 1200,
    on_love = function(self, player) end,                -- hearts, a sound ...
    on_baby = function(baby, parent_a, parent_b) end,
}))
breeding.consume = function(player, item) ... remove one from that player's hand ... return true end   -- your inventory mod sets this
```
Right-click with food: it is in love for `love_time` seconds; two in love close together walk to each other and a
baby appears (small, `data.baby = true`); the parents rest for `cooldown` seconds; the baby grows up after `grow_time`.
State is in `self.data` (`love`, `cooldown`, `baby`, `age`).
Your own `on_right_click` and `on_step` still run first.
Until a game sets `breeding.consume`, feeding does not use the item up.

### 5. Riding (singleplayer, hosting, and joined players on a server)

```lua
entities.register("mymod:horse", riding.apply({ hitbox = { 1.3, 1.9 }, model = "horse.geo.json" },
    { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9,
      can_ride = function(self, player, held) return held == "saddle" end }))
```
A **saddle** (optional): `riding.apply(def, { saddle = "mymod:saddle", saddle_model = "horse_saddled.geo.json", saddle_texture = "horse_saddled.png" })`.
The mob can only be ridden once saddled: right-click with the saddle item puts it on (`breeding.consume` uses one up; babies are refused),
then an empty hand mounts. `riding.saddled(self)`, `riding.set_saddle(self, true|false)` (false drops the saddle and throws the rider off);
event `riding:saddle`. The saddle state lives in `self.data.saddle`, so it is saved, and the saddled look comes back after a reload.

Right-click mounts; W/S/A/D move, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.

**On a dedicated server or a LAN host** it works the same for joined players: the server reads the rider's held keys and look direction
(`engine.player_input(name)` -> `{ forward, back, left, right, jump, sneak, sprint, yaw, pitch }`, also usable for your own mods),
holds the rider still (`engine.set_player_physics(name, { speed = 0, jump = 0, gravity = 0 })`; the rider's own keys still reach the server)
and puts them at the mob's seat every step (`engine.teleport_player`). Getting off (or leaving the game, or the mob dying) restores their movement.
Note: riding resets that player's `set_player_physics` multipliers to 1 when they get off (it does not remember a speed potion).
`riding.mount(self, player)`, `riding.dismount(self)`, `riding.rider(self)`; events `riding:mount` / `riding:dismount`
(`events.on("riding:mount", function(e) e.mob, e.player end)`). Saddles: `can_ride` decides.

### 6. Flying and swimming: `nav`

Walking mobs use `self:go_to`. Things with `gravity = false` (birds, bees, fish) use `lualib/navigation.lua` (global `nav`; the creatures mod's
own helpers, made general):

```lua
on_step = function(self, dt)
    if nav.arrived(self, dt) then nav.wander_air(self, { range = 8, low = 1, high = 4 }) end   -- or nav.wander_water(self, { range = 8, min_depth = 2 })
    self:fly_to(self.nav.x, self.nav.y, self.nav.z, 2.2)                                       -- or self:swim_to(...): stops at the water's edge
end
```
`nav.fly_to / swim_to` steer straight at the point (flyers go up and round a block in the way; swimmers return `false` as the 2nd value
when the next step would leave the water). `nav.pick_air / pick_water` give a point; `nav.is_water / is_solid / ground_below` are the checks.

### Luanti comparison

| Luanti | Here |
|---|---|
| `luaentity` fields / `get_staticdata` + `on_activate(staticdata)` | `self.data` saved for you; `on_save` / `on_spawn` also still there |
| `obj:set_properties{visual_size=...}` | `self:set_scale(f)` |
| `obj:set_rotation{x,y,z}` | `self:set_rotation(pitch, roll)` + `self:set_yaw(deg)` |
| `obj:set_attach(parent, ...)` | `riding.mount` (player on a mob), `mob:attach_to(parent, x, y, z)` (mob on mob) |
| a bow in `mobs_redo` / `arrow` entities | `projectiles.register` / `projectiles.shoot` |

### Not yet (honest list)

* The creatures mod still uses its own copies of the flying/swimming helpers (moving it onto `nav` is part of #132).
* Projectiles are not saved (they live a few seconds).


### Two (or more) people on one vehicle: `seats`

`riding.apply(def, { seats = 2, seat_spacing = 0.8, ... })` gives a vehicle more than one seat. The first person to right-click drives; the next right-click sits behind them (the driver sits a little forward, passengers behind, `seat_spacing` blocks apart). Sneak to get off. If the driver gets off, the first passenger takes the controls. `riding.dismount(self, name)` removes one person, `riding.dismount_all(self)` everybody (it is called when the vehicle dies or loses its saddle), `riding.riders(self)` lists everyone on board (driver first) and `self.passengers` is the list behind the driver. The event `riding:mount` now carries `passenger = true|false`. All boats (`transport.register_boat`, so the reef skiff and raft too) are made with `seats = 2`.

---

## N9. Physics bodies

`physics.body` gives a mod free physical objects: a thrown ball, a rolling barrel, falling debris, a floating crate. A body is a box with a position,
a velocity and some numbers for how it behaves. The engine moves it through the real blocks, with the same collision as mobs and players: slabs, stairs, doors,
partial blocks, and water. The body is data only: show it with an entity, particles, or nothing at all (a trigger).

What was already there: players (`stepMovement`) and entities (mobs, dropped items) have their own physics. This is for everything else a mod wants to move.
Bodies run where the game rules run (a server, hosting, singleplayer). In a joined player's game they don't move.

### One-off collision test

```lua
local r = physics.move({ x, y, z }, { 0.6, 1.8 }, { 0, -5, 0 }, { dimension = "overworld", step_height = 0 })
-- r.pos = {x,y,z}        where the box ended up
-- r.hit = {x=,y=,z=}     which axes were stopped by something solid
-- r.on_ground, r.submerged (0..1 in a fluid), r.unloaded (the chunk isn't loaded: it did not move)
```

`size` is `{ width, height }` or a number (a cube). The position is the feet, in the middle of the box. A move is swept in small pieces, so nothing
tunnels through a thin shape, whatever the speed (up to 64 blocks at once).

### Bodies

```lua
local ball = physics.body.create{
    pos = { 10, 70, 10 }, size = 0.3,
    velocity = { 4, 8, 0 },
    bounce = 0.7, lifetime = 20,
    on_hit  = function(b, axis, speed) end,       -- axis "x" | "y" | "z"; speed into the wall before bouncing
    on_land = function(b, speed) end,
    on_step = function(b, dt) end,
    on_sleep = function(b) end,
    on_remove = function(b, reason) end,          -- "expired" | "removed" | "cleared"
}
ball:add_velocity(0, 5, 0)   ball:set_velocity(0, 0, 0)   ball:set_pos(x, y, z)   ball:get_pos()
ball:remove()   physics.body.remove(id)   physics.body.get(id)   physics.body.list(filter)   physics.body.count()
```

| Field | Default | |
|---|---|---|
| `pos` | | feet position `{x,y,z}` |
| `size` | 0.5 | number or `{w, h}` (0.05 to 16) |
| `velocity` | 0 | `{x,y,z}` blocks/s |
| `gravity` | 24 | blocks/s² (0 floats, negative rises) |
| `drag` | 0.1 | air resistance, per second |
| `friction` | 8 | slowing down on the ground, per second |
| `bounce` | 0 | 0 dead to 1 perfect; slow impacts don't bounce |
| `step_height` | 0 | ledge it climbs (0.6 climbs a slab) |
| `buoyancy` | 0 | above 0 it floats in a fluid (1 rises, 0.5 sinks slowly) |
| `fluid_drag` | 3 | slowing down in a fluid |
| `lifetime` | forever | seconds |
| `entity` | | an entity id that follows the body (`entities.get(id):set_pos`) |
| `dimension` | overworld | |
| `data` | `{}` | yours |
| `mass`, `collide`, `on_collide` | 1, false | see below |
| `yaw`, `pitch`, `roll`, `spin`, `align`, `rolling` | | see Rotation |

Callbacks run in protected mode: an error in one is not fatal for the others.

### Bodies hitting bodies

Off by default (it costs a little). Give both bodies `collide = true` and they bump:

```lua
local crate = physics.body.create{ pos = {x, y, z}, size = 1, mass = 8, collide = true,
    on_collide = function(b, other, speed) end }    -- speed = how fast they were closing
```

- `mass` (default 1): a heavy body pushes a light one and barely notices it back. Equal masses swap speeds.
- Bounciness between two bodies is the average of their two `bounce` numbers; a gentle touch (closing under 1 block/s) never bounces, so stacks settle.
- They are pushed apart through the blocks, so a crate pushed into a wall stops at the wall and the other body takes up the rest of the gap. A body dropped onto a sleeping one lands on it and wakes it.
- Bodies in different dimensions never meet; bodies without `collide` are ghosts to the others. At most 200 bodies can collide. Boxes are axis-aligned (they do not tumble), so use `rotation` for looks only.

### Friction between bodies

Bodies that collide rub against each other. `grip` (0 ice ... 1 rubber, default 0.5) says how rough a body's surface is; two touching bodies use
the square root of their two values. It is Coulomb friction: the force that can stop the sliding is limited by how hard the surfaces press together
(a hit, or the weight of the body on top), so a light slide over a heavy crate is slowed, a fast one is not stopped dead, and a stack of crates stays a stack.
A sleeping or frozen body is a wall that keeps its own grip. (`friction` is a different number: how fast a body slows on the *ground*.)

```lua
local crate = { size = 0.9, mass = 4, collide = true, grip = 0.8 }
local ice   = { size = 0.9, mass = 4, collide = true, grip = 0.02 }   -- slides over anything
```

### Tumbling boxes

`tumble = 1` makes the rotation react to what happens to the body instead of only following `spin`/`align`/`rolling`:
* landing or hitting a wall scrapes it and knocks it off its middle, so it topples and spins;
* rubbing against another body (friction above) turns both;
* on the ground it comes to rest lying flat: pitch and roll settle to the nearest quarter turn (half turn for a box that is not a cube), then it sleeps.

`tumble` scales how lively it is (0.5 heavy and stiff, 2 wild). Spin is capped at 1080 degrees a second per axis.
`physics.add_world_spin(body, wx, wy, wz)` adds an angular velocity about the world axes in radians a second (an explosion, a kick);
`body:add_spin(p, y, r)` and `body:get_spin()` work in degrees a second like `spin`.

**Honest limit:** the collision shape stays an upright box of `w x h`. The turning is physically driven, but the world and other bodies still
see the upright box, so it looks right for cubes and crates and wrong for long things (use `align = "velocity"` for arrows, `rolling` for balls).
Entities show the rotation through `pitch`/`roll`; make the model's turning point its middle.

```lua
physics.body.register("mymod:crate", { size = 1, mass = 4, collide = true, grip = 0.8, tumble = 1.2, bounce = 0.2, entity_type = "mymod:crate" })
physics.body.spawn("mymod:crate", { pos = { x, y + 3, z }, velocity = { 2, 3, 0 } })
```

Example: `examples/physics_tumble`. Test: `tests/physics_tumble_test.lua`.

### Rotation

Degrees; yaw 0 faces +x like entities (`yaw = atan(z, x)`).

| Field | | |
|---|---|---|
| `yaw`, `pitch`, `roll` | 0 | the pose the entity is given each time it changes (`e:set_yaw`, `e:set_rotation(pitch, roll)`) |
| `spin` | 0 | `{pitch, yaw, roll}` degrees per second |
| `spin_drag` | 1 | spin lost per second (a spun body at rest sleeps once it stops) |
| `align = "velocity"` | | the body points along its flight: yaw and pitch follow the velocity (arrows, darts) |
| `rolling = true` | | on the ground it faces its travel direction and turns its pitch by distance / `radius` (balls, barrels) |
| `radius` | size / 2 | for `rolling` |

`body:set_rotation(pitch, yaw, roll)`, `body:get_rotation()`, `body:set_spin(pitch, yaw, roll)`. The physics box itself never turns.

### Bodies that are saved with the world

A function cannot be written to disk, so a saved body is made from a **registered type**: the numbers are stored, the functions are looked up by the type's name when the world loads.

```lua
physics.body.register("mymod:crate", {
    size = 0.8, mass = 4, collide = true, friction = 6,
    data = { color = "red" },                       -- defaults, merged with the spawn's data
    entity_type = "mymod:crate_entity",             -- optional: spawned (and re-spawned after a restart) to draw it
    on_collide = function(b, other, speed) ... end,
})
local b = physics.body.spawn("mymod:crate", { pos = {x, y, z}, velocity = {0, 5, 0}, data = { n = 3 } })
```

- Saved: position, velocity, rotation, spin, age, dimension and `data` (data must be plain: numbers, strings, booleans, lists, tables).
- Written to world storage (`physics:bodies`) every 10 seconds while a saved body is moving, and when one falls asleep; `physics.save()` writes at once (do it before you shut down). A crash loses at most the last 10 seconds of movement.
- Read when the first update of a session runs, so register your types at load time (not later). A body whose type is not registered (a mod that was removed) is **kept in the file** and comes back when the mod does.
- `spawn(name, { saved = false })` makes a body that is not saved. `physics.body.create{...}` bodies are never saved. Call `physics.body.remove(id)` to delete a saved body for good.
- Recreate a body's entity yourself (or use `entity_type`): entities have their own saving, and a leftover entity of an earlier session is not tied to the new body.

### Cost
- A body at rest on the ground **sleeps** (no cost) until something moves it. A sleeping body looks at its floor twice a second, and wakes if it's gone.
- A body whose chunk isn't loaded is frozen, like a mob. Numbers are clamped (speed 100 blocks/s, 500 bodies at once, a step is at most 0.05 s).

### Limits
- Boxes do not tumble: rotation is for how it looks, the collision box stays upright. Collisions are between boxes only (no friction between two bodies, no stacking physics beyond landing on top).
- Aim it with `engine.get_player_info(name).look`. Needs `entities.move_box`, added with this library (`EntityManager::moveBox` in the engine).

Example: `examples/physics_basics`. Tests: `tests/physics_test.lua`.

---

## N10. Particles, sounds and animated textures

Everything you see and hear besides the blocks themselves. Three parts: the pieces that were already in the engine, and what this guide's libraries add.

| | Already in the engine | Added |
|---|---|---|
| **Particles** | `particles.spawn{...}`, `add_spawner`, `register_ambient`: drawn in each player's own game | **named types** (`particles.register`, JSON), and **`particles.emit`**: a server mod shows them to the players near a place |
| **Sounds** | `sound.play(file, opts)`, per-block footstep/dig/place sets | **named sound events** (`sounds.register`, JSON): variants, pitch range, volume group, subtitles; **`sounds.play`** from a server |
| **Animated textures** | `animation = { frame_time }` on blocks and items: world, hotbar, inventory, hand | **frame order and per-frame time**: `frames = { 0, 1, { 2, 0.4 } }` |

Why `emit` and `sounds.play`? Particles and sounds are made by each player's game, and on a server (or for a player who joined it) game mods do not run there. These calls send a small, checked message (data only: names and numbers, never code) to the players who should see or hear it.

### Particle types

```lua
particles.register("mymod:sparkle", { texture = "spark.png", life = 0.8, size = 0.12, size_end = 0.02, gravity = -0.5, glow = true, amount = 6 })
particles.register_json("particles/sparkle.json")      -- the same table as JSON; "name" inside names it
particles.get(id)  particles.has(id)  particles.list()  particles.override(id, { amount = 12 })
```

Fields are those of `particles.spawn` (`pos`, `velocity`, `acceleration`, `gravity`, `drag`, `life`, `size`, `size_end`, `color`, `color_end`,
`texture` or a list of frames, `block`, `glow`, `collide`, `bounce`, `amount`, `spread`, `velocity_spread`; emitters also `rate`, `time`, `follow_player`).

```lua
particles.emit("mymod:sparkle", { pos = {x, y, z} })                                  -- players within 64 blocks
particles.emit(id, { pos = pos, to = "Alex", near = 32, amount = 20, color = "#ff0000", dimension = "overworld" })
local e = particles.add_emitter(id, { pos = pos, rate = 10, time = 30 })  particles.remove_emitter(e)
particles.spawn("mymod:sparkle", { pos = pos })                                       -- in a player's own game: a named type, there only
```

Options you pass override the type's fields. `emit` returns how many players got it. On a server `particles.spawn` is absent on purpose (mods use it to tell "am I in a
player's game?"); use `emit`. A status effect can carry a particle: `effects.register(id, { particle = "mymod:sparkle", particle_every = 0.5 })`.

### Sound events

```lua
sounds.register("mymod:coin", { files = { "coin1", "coin2" }, gain = 1, pitch = { 0.95, 1.05 }, group = "effects", max_distance = 24, subtitle = "Coin chimes" })
sounds.register_json("sounds/coin.json")
sounds.play("mymod:coin", { pos = {x, y, z} })                  -- players within hearing distance (max_distance + 8)
sounds.play(id, { to = "Alex", gain = 0.5, pitch = 1.2 })       -- no pos: heard by `to` (default everyone)
sounds.override("mymod:coin", { files = { "my_own_coin" } })    -- change a game's sound without touching its mods
```

One file is picked each time (the server picks, so everyone hears the same one), with a pitch from the range. `group` is one of master, music, effects, ambient, ui:
the player's volume sliders apply. Sound files are looked up by name in the mods' `sounds/` folders (`.ogg` or `.wav`).

**Subtitles** (like Minecraft's captions): `sounds.set_subtitles(true)` in a player's game lists the last few sounds they hear. `sounds.on_played(function(id, info) end)` runs for each one (info: `file`, `pos`, `subtitle`), e.g. to draw a directional hint.

### Animated textures

```lua
engine.register_block("mymod:lamp", 1, 1, 1, "lamp_strip.png", nil, {
    animation = { frame_time = 0.1, frames = { 0, 1, { 2, 0.4 }, 1 } },
})
```

The picture is a vertical strip of square frames, top first. Without `frames` they play in strip order, each for `frame_time`. With `frames`, each entry is a frame number
(0 = top) or `{ number, seconds }` to show it longer: frames are repeated to fill the time (rounded to whole `frame_time` steps), up to 64 steps in all. A frame number past the end of the strip wraps round.
It animates everywhere the block is drawn: in the world, hotbar, inventory, the hand and dropped items.

**Interpolated frames** (Minecraft's `interpolate`): add `interpolate = true` to `animation` and the picture fades from each frame into the next
instead of jumping (`animation = { frame_time = 0.5, interpolate = true }`). The fade is done by the world shader on the base picture, so it
costs one extra texture read for such blocks only. The hotbar/inventory pictures drawn without that shader still step from frame to frame.

### Event sounds (server side)

`event_sounds` (lualib/event_sounds.lua) plays a registered sound event when something happens, for every player who is near, singleplayer included:

```lua
event_sounds.bind("mymod:cow_hurt", { event = "entity_hurt", kind = "cow", sound = "mymod:moo", group = "hurt" })
event_sounds.bind("mymod:chest_thunk", { event = "block_placed", block = "chest", sound = "mymod:thunk", gain = 0.5 })
```

Filters: `kind`, `block`, `when(e)`, `chance`, `cooldown`; `sound` may be a function. Bindings with the same `group` play only the first match.
Craft & Ruin binds a hurt and a death sound for every creature (stand-in recordings: override `sounds:creature_hurt` / `sounds:creature_die`).
Test: `tests/event_sounds_test.lua`.

### Effects that blocks make by themselves: `ambient_fx`

A torch flickers, lava pops, a lit furnace smokes. `particles.register_ambient` does this in each player's own game, so a player who **joined a server** saw nothing (their game runs none of your Lua). `ambient_fx` does it where the rules run: it looks at the blocks around every player once a second and starts a particle emitter *for that player*; only the particle type's name and a position travel. The emitter is removed when the block goes, the player walks off, or they leave.

Two more options: `needs_air_below = true` (only blocks with air underneath, e.g. leaves that can shed a leaf) and `when = function(x, y, z, name) ... end` (your own test, run on the server). Craft & Ruin uses both for falling leaves and ceiling drips, so those show for joined players too. **Rule of thumb for a mod that shows effects: call `particles.emit` (or `particle_effects.*`), never the raw `particles.spawn{...}` - the raw call exists only inside a player's own game, so on a dedicated server it is missing and nobody joined would see it.**

```lua
particles.register("mymod:candle_flame", { texture = "particle_flame.png", life = 0.6, size = 0.1, glow = true, collide = false })
ambient_fx.register("mymod:candles", {
    nodenames = { "candle", "candle_lit" },          -- exact block names ...
    match = "candle",                                 -- ... and/or every block whose name contains this text
    needs_air_above = false,                          -- true: only blocks with air on top (lava surface, furnace top)
    skip_local = false,                               -- true: leave the player of THIS game to particles.register_ambient
    emitters = { { type = "mymod:candle_flame", offset = { 0.5, 0.7, 0.5 }, rate = 4 } },   -- offset from the block corner
})
```

| Call | What it does |
|---|---|
| `ambient_fx.register(id, def)` | adds an effect (`id` is `mod:name`; `emitters` needs at least one `{ type, offset, rate, ... }`; extra fields are `particles.add_emitter` options) |
| `ambient_fx.get / has / list / override / disable` | the usual registry calls: change or silence another mod's effect, e.g. `ambient_fx.disable("core_blocks:lava")` |
| `ambient_fx.settings` | `{ range = 15, interval = 1.0, max_per_player = 40 }`: how far, how often, how many emitters one player gets (nearest blocks first) |

**Limits:** a box of 15 blocks sideways and 10 up and down around each player, one look per `interval`; at most `max_per_player` emitters each; a joined player's game keeps 64 emitters from all mods together. `match` needs the block list, which the server provides through `engine.list_blocks()`. Block names are looked up with `engine.find_blocks`, the box search the game already has (now on servers too).

**Craft & Ruin** uses it for torches (`core_blocks:torches`), lava (`core_blocks:lava`) and lit furnaces (`core_blocks:lit_furnaces`). They have `skip_local = true`: the player on the machine that runs the game keeps the richer local version, everyone who joined gets the server version.

**Sounds the same way:** doors (`doors:<file>` events) and the water splash (`sounds:water_splash`, worked out from how fast a joined player's position drops into water) now play through `sounds.play`, so joined players hear them. Override them like any sound event: `sounds.override("sounds:water_splash", { files = { "my_splash" } })`.

### Waving water, leaves and plants

The world shader moves water surfaces, leaves and plants in the wind and waves. Players switch it in **Settings > Video > Shaders > Waving Water, Leaves & Plants**
(on by default; only the player can change it, like the other shader settings). It works at every Shaders level, also with the traced lighting off.

What moves is decided per block when it is registered:

| Block | Motion |
|---|---|
| `water`, `flowing_water`, any block with `behavior = "liquid"`, `lily_pad` | the surface sinks and rises a little (never above its block); the bottom stays |
| a block named `...leaves...` with the normal cube shape | the whole block drifts a few centimetres |
| a `pattern = "plantlike"` block (not torches, lanterns, signs) | the top sways, the bottom stays in the ground |
| `<name>` + `<name>_top` plants (roses, tall grass, kelp) | the two halves sway as one plant |

Change it for one block with a property: `engine.register_block("mymod:fern", ..., { pattern = "plantlike", waving = "none" })`.
Values: `"none"`, `"water"`, `"leaves"`, `"plant"`.

Why it does not tear or flicker: every motion is a smooth function of the world position and the clock only. Two corners in the same place
(chunk borders, two faces of a block, the halves of a tall plant) always move together, so there are no cracks and coplanar faces stay coplanar (no z-fighting).
Only the picture on screen moves: collision, lighting, shadows, fog and the voxel light use the block's real position. Water never rises, plants never
move at their base, so nothing is pushed into the ground. Held items, dropped items and the inventory never wave.

### Limits worth knowing
- A server sends sounds by file name: the file must exist in the players' mods (a mod the server provides to its players brings its sounds).
- An emitter is shown to the players near it when you create it; players who arrive later do not see it.
- Particle and sound numbers from a server are clamped by the receiving game (at most 64 particles per call, 60 s lives, volumes up to 4x), and file names must look like file names.
- Per-frame timing uses whole multiples of `frame_time`, so a 0.4 s frame with `frame_time = 0.1` becomes four steps.

Example: `examples/fx_basics` (and `examples/ambient_candles` for `ambient_fx`). Tests: `tests/fx_test.lua`, `tests/ambient_fx_test.lua`; real-server probe: `tests/probes/ambient_fx`.

---

## N11. Status effects, potions and item data

Three small libraries, all in the base mod, none of them needs the survival mod:

| You want | Use |
|---|---|
| Speed, poison, regeneration, your own timed buffs | `effects` (`lualib/effects.lua`) |
| A bottle that gives an effect when drunk | `effects.register_potion` |
| A custom name, lore or your own numbers on one item | `itemdata` (`lualib/itemdata.lua`) |
| Enchantments on tools | `enchantments` (already existed, see `docs/MODDING.md`, "Tools") |

Runnable example: `examples/effects_basics/`. Tests: `tests/effects_test.lua`, `tests/itemdata_test.lua`.

### Effects

```lua
effects.register("mymod:glow", {
    title = "Glowing", color = { 1, 1, 0.4 },
    harmful = false,
    stack = "stronger",                       -- see "Stacking"
    modifiers = { speed = 0.2, jump = 0.1 },  -- per level, see "Numbers"
    tick_every = 1,
    on_apply  = function(ctx) end,            -- ctx.player, ctx.level, ctx.duration, ctx.data (your own table)
    on_tick   = function(ctx) end,
    on_expire = function(ctx) end,            -- time ran out
    on_remove = function(ctx) end,            -- gone for any reason (also runs after on_expire)
})

effects.apply("Alex", "mymod:glow", { duration = 30, level = 2 })
effects.remove("Alex", "mymod:glow")     effects.clear("Alex", { harmful = true })
effects.has("Alex", id) -> level | nil   effects.remaining("Alex", id)   effects.get / effects.list
```

The player is a name. Leave it out (`nil`) in single player to mean yourself. Ids need a namespace (`mymod:glow`); the built-in ones
(`speed`, `slowness`, `jump_boost`, `slow_falling`, `haste`, `regeneration`, `poison`) also answer to their short name.

#### Stacking

| `stack =` | applying it again while it is already on |
|---|---|
| `"stronger"` (default) | higher level replaces; same level keeps the longer time; lower level is ignored |
| `"refresh"` | the time starts over |
| `"extend"` | the times add up |
| `"replace"` | the new one always wins |
| `"none"` | nothing happens |

Put it in the definition, or in one `apply` call (`{ stack = "extend" }`).

#### Numbers

`modifiers = { speed = 0.2 }` means +20% per level. With two effects the factors multiply. Read the result with
`effects.value(player, "speed")` (1.0 when nothing is on).

* `speed`, `jump`, `gravity` are moved by the **engine**: it calls `engine.set_player_physics(name, {speed=, jump=, gravity=})`.
  This works in single player, when hosting, and on a dedicated server (the server's own movement simulation uses the same numbers
  and tells the client with every position update, so there is no rubber-banding).
* Every other key (`dig_speed`, `luck`, `reach`...) is yours: read it with `effects.value()` where it matters
  (the engine does nothing with it).

You can call `engine.set_player_physics("Alex", { speed = 1.5 })` yourself, but then the effects library and you both write the same
numbers: use an effect instead.

#### Saving and showing

Effects are saved with the world (`engine.set_storage("effects:<name>")`) when they change and when the player leaves, and come back
when they join. If the `hud` library is there, a small "Effects" list shows level and time left; `effects.show_hud = false` turns it off (Craft & Ruin does, and draws Minecraft-style icons and an inventory panel instead: see `magic.md`).

#### Health effects

`regeneration` and `poison` call `effects.heal_fn(player, n)` and `effects.damage_fn(player, n, reason)`. By default heal goes to
`survival.heal` (when survival is installed) and damage to `engine.damage_player`. Replace either function to plug in your own health.

#### Changing another mod's effect

```lua
effects.override("base:speed", { modifiers = { speed = 0.3 } })      -- the same override layers as everything else
```

### Potions

```lua
-- a bottle item that gives speed II for 90 s, whatever its data says:
effects.register_potion("mymod:bottle", { effect = "base:speed", level = 2, duration = 90, returns = "glass_bottle" })

-- one item, many potions: the effect is in the stack's data
local meta = effects.potion_meta("base:regeneration", { level = 2, duration = 20 })
-- give a stack of "mymod:bottle" with that data text; drinking reads it
effects.drink("Alex", meta)             -- or apply it yourself without an item
```

Drinking (right click) uses the player's hotbar, so it runs where the items are: single player and hosting. On a dedicated server, call
`effects.apply` from your server mod instead (for example when your own item event fires).

### Item data (`itemdata`)

```lua
local meta = itemdata.with_name("", "Excalibur")
meta = itemdata.with_lore(meta, { "Pulled from a stone.", "Once." })
meta = itemdata.with(meta, "owner", "Alex")
itemdata.get(meta) -> { wear, enchantments, name, lore, data }

itemdata.set_name(nil, "Excalibur")     -- the selected hotbar slot (or a slot number)
itemdata.set_lore(nil, { "line one" })  itemdata.set(nil, "owner", "Alex")  itemdata.value(nil, "owner")
```

* The data text is the same one that holds durability (`wear`) and enchantments, so one item carries all of it and it moves with the item
  (dropped, in chests, saved).
* **Stacking:** `itemdata.same(a, b)` / `itemdata.stackable(nameA, metaA, nameB, metaB)`: stacks join only if name, lore, wear,
  enchantments and data match. `itemdata.set_unstackable(item)` for items that must never stack.
* Names are cut to 80 characters, lore to 16 lines of 120. Keys are letters, digits, `_` and `.`.
* With the survival mod, `itemdata.install_tooltip()` shows lore in its tooltip.

### Coming from Luanti or Minecraft

| Luanti | BlockSmith |
|---|---|
| `itemstack:get_meta():set_string("description", "X")` | `itemdata.set_name(slot, "X")` |
| `meta:set_string("owner", name)` | `itemdata.set(slot, "owner", name)` |
| `player:set_physics_override({speed = 1.5})` | `effects.apply(name, "speed", ...)`, or `engine.set_player_physics(name, { speed = 1.5 })` |
| `/effect @s speed 30 2` | `effects.apply(name, "speed", { duration = 30, level = 2 })` (Minecraft amplifier 1 = level 2) |
| `NBT: Enchantments`, `display.Name`, `display.Lore` | `enchantments`, `itemdata.name`, `itemdata.lore` |

### Known limits

* Effects are for players. Mobs can use your own timers; entity effects are a later step.
* Death does not clear effects by itself: call `effects.clear(name)` from your death handling (the survival mod will do this when it is migrated).
* Particle swirls and effect icons in the inventory screen wait for the particle API (#130).

---

## N12. Map generation and biomes

World generation is made of data you can change, in the same two places it always was:

| Where | What it is | Used for |
|---|---|---|
| **A game's `generate_chunk`** (Craft & Ruin: `games/craft_and_ruin/mods/terrain_gen`) | The game owns the whole world: `generate_chunk(chunk, cx, cz)`, `set_world_seed`, `get_biome(x, z)`, `get_surface_height(x, z)`. | Minecraft-style worlds: many noise fields, rivers, volcanoes, structures. |
| **The engine's simple mapgen** (`engine.set_mapgen_style("v6" \| "v7" \| "superflat")`, `engine.register_biome`) | Luanti-style: a style picks the land shape, registered biomes pick the blocks by heat and humidity. | Small games and mods that just want terrain. A game's own `generate_chunk` always wins over it. |

Nothing about *which biomes exist* is built into the engine. Both places read registered definitions.

### Craft & Ruin: everything is a registration

Craft & Ruin's world generator (`games/craft_and_ruin/mods/terrain_gen/mapgen.lua`) is a small pipeline that knows nothing about
any particular biome. All of Craft & Ruin's content is registered in `default_biomes.lua`, the same way a mod would do it. A game
can leave that file out and register its own world; a mod can replace (same id) or remove any piece.

| Thing | Register | What it is |
|---|---|---|
| **Biome** | `terrain.register_biome(id, def)` | where it appears (`when`, `priority`), what grows (`decor`), the ground (`surface`), colours, hooks |
| **Column field** | `terrain.register_field(name, fn)` | your own number per column, usable in any `when` |
| **Sea bed rule** | `terrain.register_bed(id, def)` | what lies under water (first matching rule wins) |
| **Underground patch** | `terrain.register_patch(id, def)` | blobs of any block in the stone: dirt, gravel, ores... |
| **Stage** | `terrain.register_stage(id, def)` | a step of the generator (ground, lava, water, plants, reeds, patches, trees, structures); add, replace or remove any |
| **Shaper** | `terrain.register_shaper(id, def)` | reshape every column after the land is worked out |
| **Trees** | JSON files, `trees.register_json` | trunk and foliage placers; `placement` says which biomes |
| **Structures** | `structures.register` | buildings and villages (`docs/guides/structures.md`) |

Each has `unregister_*` / `remove_*`. Ores are patches with ore defaults: `terrain.register_ore(id, { block, count, radius, y })`.

#### Settings: `terrain.configure{ ... }`

Call it from a mod (every generator thread runs the same mods, so they all agree). Chunks already built stay as they were.

| Setting | Default | |
|---|---|---|
| `sea_level` | 62 | height of the water surface |
| `land_level` | 0 | where the land's height curve sits. `0` = follow `sea_level` (land and sea move together); a number = the land stays there and `sea_level` only floods or exposes it |
| `ocean_depth` | 1 | scales how far the sea floor lies below the coast. `2` = twice as deep; land is untouched, so deep oceans need no tall mountains |
| `land_height` | 1 | scales the broad rise of the land above the coast |
| `mountain_height` | 1 | scales hills and mountains on top of the land (`0.5` = half as tall) |
| `climate_scale` | 1 | bigger = larger temperature / humidity zones |
| `climate_spread` | 1.6 | how extreme the climates get (more hot deserts and snowy places) |
| `continent_scale` | 1 | bigger = larger oceans and continents |
| `erosion_scale` | 1 | bigger = larger mountain and hill regions |
| `river_width` | 0.07 | 0 = no rivers |
| `volcano_chance`, `volcano_cell` | 0.5, 640 | chance per cell; 0 = no volcanoes |
| `border_dither` | 0 | 0..1: ragged biome borders (that share of border columns borrows the neighbour's ground) |
| `border_blend` | 0 | 0..1: gradual blending across borders. Columns near another biome borrow its ground, with a chance that falls off with distance (noise-clumped, not a hard line) |
| `border_width` | 6 | 2..16: how many columns the blend reaches into a biome |

`terrain.set_base_height({ {continentalness, height}, ... })` replaces the height curve. Unknown names or non-numbers are refused with a clear error.
The sea and the shape of the land are separate: for a Minecraft-like world with deep oceans and modest hills, try `terrain.configure{ ocean_depth = 2, mountain_height = 0.6 }`; for a flooded world, `terrain.configure{ sea_level = 80, land_level = 62 }`.
Craft & Ruin's own rules (snow line, stony ground, snowy groves) and the structures library are measured from the sea, so they follow `sea_level`. Heights you write as plain numbers in your own rules (`y = {64, 90}`) do not; use `terrain.SEA + n` there.

#### A biome

```lua
terrain.register_biome("crystal_flats", {
    priority = 2000,                       -- highest first; the newest wins a tie
    when = { y = {64, 90}, t_eff = {0.30, 0.55}, crystal = {0.68, 1} },   -- ranges on column fields, or function(col, x, z) -> bool
    decor = {                              -- what grows
        trees = 0.012, tree_gap = 2, tree_group = "crystal_flats",   -- chance per column; which trees.lua group
        bush = { chance = 0.03, tree = "mymod:small_crystal" },
        cover = 0.3, flowers = 0.2, tall = 0.1, fern = 0.05,         -- grass, flower patches, tall grass, ferns
        mushrooms = 0.03, reeds = false,                             -- (reeds: false = none at the water's edge)
        kelp = true, seagrass = 0.16,                                -- for water biomes
    },
    surface = function(b, col, wx, wz, slope) return b.gravel, b.stone, 4 end,   -- top, under, depth (nil = grass, dirt, 3)
    bed     = function(b, col, wx, wz, water_depth) return b.sand, b.sand end,    -- under water
    grass_color = { 145, 189, 89 }, foliage_color = { 104, 142, 100 },
    aurora = true,                         -- the aurora may show here
    -- hooks for the odd things:
    on_ground = function(s) end,           -- after the column is filled (the badlands' bands)
    on_lava_edge = function(s) end,        -- next to lava (obsidian crust)
    plants = function(s, roll, on_ground) return false end,   -- true = "I placed the plants"
    can_grow_tree = function(s, ok) return ok end,
})
```

`when` ranges use the column's fields: `y`, `temp`, `t_eff` (temperature after altitude), `hum`, `c` (continentalness: negative is sea),
`mountain`, `hills`, `bad` (badlands), `swamp`, `river`, `vd` (volcano distance), plus any field you register.
Describe a biome for other mods (tags, climate ranges used by villages and spawning) with `biomes.declare` (`docs/guides/structures.md`).

#### A stage

```lua
terrain.register_stage("my_pillars", { order = 450, run = function(s)    -- scope "column" (default)
    -- s.chunk s.b (block ids) s.lx s.lz s.wx s.wz s.col s.y s.biome s.def s.decor s.water s.frozen s.slope s.cols s.top s.under
end })
terrain.register_stage("my_ruins", { order = 1150, scope = "chunk", run = function(s) end })   -- once per chunk: s.chunk s.cx s.cz s.x0 s.z0
terrain.remove_stage("reeds")
```

Order numbers: ground 100, lava 200, water 300, plants 400, reeds 500; patches 1000, trees 1100, structures 1200. Everything must depend
only on world position and the seed (never on which chunk is asked first), so chunk borders and every thread agree.

### Making your own game's world

A game does not need Craft & Ruin's file. It defines `generate_chunk(chunk, cx, cz)` and (optionally) `set_world_seed(seed)`, and can use
`noise.new{...}` (C++ noise), `trees.place_in_chunk`, `structures.generate`, and the biome registry:

```lua
local n = noise.new{ seed = 1, scale = 120, octaves = 4 }
function generate_chunk(chunk, cx, cz)
    for lx = 0, 15 do for lz = 0, 15 do
        local wx, wz = cx * 16 + lx, cz * 16 + lz
        local h = 60 + math.floor(n:get2d(wx, wz) * 20)
        for y = 0, h do chunk:set_block(lx, y, lz, engine.get_block_id(y == h and "grass" or "stone")) end
    end end
end
```

### The engine's simple mapgen: more than heat and humidity

```lua
engine.set_mapgen_style("v7")
engine.register_climate("fertility", { scale = 500, octaves = 2 })     -- a new 0..100 axis; or fn = function(x, z)
engine.register_biome({ name = "lush_valley", node_top = "grass", node_filler = "dirt", node_stone = "stone",
    heat_point = 50, humidity_point = 60, parameters = { fertility = {70, 100} }, tags = {"forest"},
    trees = { "mymod:oak" }, tree_chance = 0.01 })       -- trees: names of JSON trees (trees.lua); tested in a real engine run
engine.get_climate(x, z)   -- { heat=, humidity=, fertility=, ... }
```

The closest biome wins; each extra `parameters` axis adds to the distance (outside its range only), so you can add as many axes as you like.

### Example and tests
`examples/biome_basics`, `tests/terrain_biomes_test.lua`, and `tests/terrain_chunks_test.lua` (checks Craft & Ruin's chunks against `terrain_golden.txt`, so a refactor cannot change the world). The C++ `noise.new{...}:get2d(x, z)` and `noise.hash` helpers (source/NoiseLua.h) are available to every mod for your own fields.


### Ore and patch shapes

`register_patch` / `register_ore` take an optional `shape`:

| shape | looks like | parameters |
|---|---|---|
| `"blob"` (default) | rounded lump | `radius`, `count` |
| `"vein"` | thin winding tube (capped at length 14) | `length`, `radius` |
| `"scatter"` | loose single blocks in a cluster | `size`, `radius` |
| `"sheet"` | flat layer | `radius`, `thickness` |
| `"river"` | ribbon winding across chunks, a long seam | `width` (0..1, noise band), `scale` |

All accept `y = {min, max}` and `block`. Example:

```lua
terrain.register_ore("coal_seam", { block = "coal_ore", shape = "vein", length = 12, radius = 1, count = 6, y = {min = 5, max = 80} })
terrain.register_patch("clay_river", { block = "clay", shape = "river", width = 0.15, scale = 90, y = {min = 40, max = 70} })
```

Shapes are deterministic per seed and cross chunk borders seamlessly. Covered by `tests/terrain_shapes_test.lua` (Lua level; not yet inspected visually in a client).

### Where ores appear: biomes, depth, volcanoes (new)

Every `register_ore` / `register_patch` can say WHERE it may appear. All fields are optional and combine; each is tested at the patch's centre.

| field | meaning |
|---|---|
| `biomes = { "desert", "#volcanic", "*" }` | only in these biomes (a name, a `#tag` from `biomes.lua`, or `*`) |
| `not_biomes = { "ocean", "#cold" }` | never in these |
| `depth = { 6, 40 }` | blocks BELOW THE SURFACE (instead of absolute `y = { lo, hi }`): coal near the top, diamonds deep |
| `volcano = true / false / { 0, 1.6 }` | near a volcano (within 2.2 radii), away from all volcanoes, or in a distance range (in radii) |
| `chance = 0.5` | only this share of the patches |
| `when = function(info)` | your own test; `info = { x, y, z, biome, surface, biome_tags }` |

```lua
-- sulfur only in volcanic biomes, 3 to 30 blocks under the surface, near a volcano
terrain.register_ore("sulfur", { block = "sulfur_ore", count = 6, radius = 2, depth = { 3, 30 }, biomes = { "#volcanic" }, volcano = true })
-- ruby only in cold mountains, deep, rare
terrain.register_ore("ruby", { block = "ruby_ore", shape = "vein", count = 2, depth = { 40, 90 }, biomes = { "#cold", "#mountain_slope" }, chance = 0.4 })
```
`terrain.list_ores()` returns what is registered (`{ { id, def }, ... }`) for guides or a prospecting item. A patch whose centre fails the tests is skipped whole, so ore veins never cross a biome rule half way; the result is the same from every chunk that touches the patch.

### Saltpeter and sulfur flats (`sulfur_flats`)
A biome that always rings a volcano: it starts where the basalt hills end (1.6 volcano radii) and runs out to about 2.15-2.55 radii (a volcano has clear ground to about 2.5 radii, so it never meets sea or mesas).
* `terrain.volcano_far(x, z [, max])` -> distance to the nearest volcano in its radii (nil if none within `max`, default 3). Use it to ring a volcano with your own biome.
* Ground: patches of **Saltpeter Crust** and **Sulfur Crust**, coarse dirt and gravel between; **Sulfur Ore** and **Saltpeter Ore** veins in the 9 blocks under the surface. Both ores and crusts drop the items `sulfur` / `saltpeter`.
* Blocks and items live in `core_blocks/biome_blocks.lua` (textures from `core_blocks/tools/make_brimstone_textures.py`); gunpowder can also be crafted from coal + saltpeter + sulfur (3 powder).
* Biome id for mods and `/locatebiome`-style tools: `sulfur_flats` (tags `volcanic`, `hot`, `brimstone`). Checked in a real run on seed 1234: all four sides of the volcano at (-422, -175) have the ring.

### Volcanoes (changed Dec 2026)
Residual volcanoes are now real mountains: cone radius 34-47 blocks, 52-72 high with the top blown off, a small lava lake in the bowl of the crater and a short trickle of lava over a gap in the rim. The foot of the cone (basalt hills) is bare basalt, stone, ash, gravel and coarse dirt; grass only creeps in at the outer edge. The saltpeter and sulfur flats ring it, but never over a mountain or mesa. Checked on seed 1234 at (989, -325): rim 108, top 111, lava in the crater.

#### Look of the volcano and the flats (reference picture, Dec 2026)
Jagged ridges on the cone (a ridge noise), three thin lava streams winding down the slopes from gaps in the rim, a small lava lake in the crater. In the flats: mostly white saltpeter crust with yellow sulfur patches, hot-spring pools (water ringed with yellow sulfur crust), bare dead trunks and dead bushes. Not done yet: smoke and steam particles, terraced steps in the crust, green-tinted acid water.

---

## N13. Structures, villages and biomes

Two base libraries (no survival mod needed):

* **`structures`** (`lualib/structures.lua`): buildings, ruins and villages as templates (text or JSON) with rules for where the world generator puts them.
* **`biomes`** (`lualib/biomes.lua`): what biomes exist and what they are like (climate, tags), as plain data other mods can ask.

Runnable example: `examples/structures_basics/`. Real use: `games/craft_and_ruin/mods/creatures/villages.lua`.
Tests: `tests/structures_test.lua` (plain Lua, no engine).

### A structure

```lua
structures.register("mymod:hut", {
    template = {
        palette = { ["#"] = "planks_oak", ["."] = "air", D = { "door_n", "door_e", "door_s", "door_w" } },
        layers = {                                   -- bottom layer first; rows run north to south, characters west to east
            { "#####", "#####", "#####" },
            { "#...#", "#...#", "##.##" },
            { "#####", "#####", "#####" },
        },
    },
    generate = { biomes = { "#village" }, spacing = 96, separation = 24, chance = 0.5, rotate = true },
})
```

Or the same table as JSON in your mod: `file = "structures/hut.json"` (`{ "palette": {...}, "layers": [[...]] }`). A flat list also works:
`template = { blocks = { { x, y, z, "name" }, ... } }`.

**The palette.** A character maps to
* a block name: `"planks_oak"`
* `"air"`: clears the block
* a list of four names: the block for each quarter turn, so a block that faces somewhere (door, stairs, sign) follows the building
* `"a|b|c"`: the first block that exists in this game (so your village works in games without `glass`)
* `"@kind"`: a spawn marker, see below
* a character left out of the palette must be a space, which leaves whatever was there

The template's *front* faces south (+z) at turn 0. The lowest layer is the floor and replaces the top layer of ground.

### Placing by hand

```lua
structures.place("mymod:hut", x, y, z, { rotation = 1, mirror = false, swap = { planks_oak = "planks_spruce" } })
structures.size("mymod:hut")     -- w, h, d
```

`swap` changes block names for this one placement (another look, same building).

### In the world generator

Your `generate_chunk` calls this once at the end:

```lua
structures.generate(chunk, chunk_x, chunk_z, { seed = world_seed, height = get_surface_height, biome = get_biome })
```

`height(x, z)` gives the y of the top block and `biome(x, z)` the biome name; `height` and `biome` default to the global functions
of those names, `seed` to 0. Craft & Ruin already does this. After that, any mod can add structures with `structures.register`.

Every chunk works out the same candidate positions from the world seed, so a building standing on a border is built whole, and nothing depends on the
order chunks are made in. `structures.find(id, x, z, radius, ctx)` uses the same maths to answer "where is the nearest?" (`/locate <id>` in game).

#### The rules (`generate = {...}`)

| field | meaning |
|---|---|
| `spacing`, `separation` | at most one per `spacing` x `spacing` blocks square, placed at least `separation` blocks from the next square's one (Minecraft's structure sets work the same way) |
| `chance` | 0..1: the share of squares that get one |
| `biomes` | biome names or `#tags` (see below); leave out for anywhere |
| `rotate`, `mirror` | random quarter turn / left-right flip |
| `max_slope` | how much the ground may differ across the footprint (default 3) |
| `y = { min, max }` | height limits (surface: where the ground must be; underground: where it is put) |
| `ground = "underground"` | dungeon style: a random depth in `y`, under the surface |
| `foundation = "cobble"` | fills the gap under the floor on a slope |
| `offset_y` | sink (negative) or raise the floor |
| `salt` | change it to get a different arrangement of the same structure |

Everything under water or over `y.max` is skipped. Changing a structure someone else registered: `structures.override("creatures:village", { generate = { chance = 0.2 } })`.

### Villages

```lua
structures.register_village("mymod:village", {
    center = "mymod:well",                                            -- a structure id
    buildings = { { "mymod:house", 5 }, { "mymod:farm", 3 } },        -- { id, weight }
    count = { 6, 11 }, radius = 40, path = "gravel",
    generate = { biomes = { "#village" }, spacing = 384, separation = 160, chance = 0.7 },
    styles = { { biomes = { "desert" }, swap = { planks_oak = "terracotta_yellow" } } },   -- another look in other biomes
})
```

Buildings are placed round the centre without overlapping, each on its own ground height, turned to face the centre, skipped if the ground is too steep
(`generate.max_slope` of the building) or wet. Paths run from each building to the centre.

### Spawn markers

Villagers cannot be created while the world is being generated. Put `"@creatures:villager"` in a palette instead: a (see-through) marker block is built. The
first time a player is near it, the marker turns into air and your function runs:

```lua
structures.on_marker("creatures:villager", function(x, y, z) entities.spawn("creatures:villager_farmer", x + 0.5, y, z + 0.5, {}) end)
```

Use it for mobs, chests (`engine.set_block(x, y, z, "chest")` and fill it), signs, anything that needs the running game.
*Limit:* this relies on ABMs, which run near players only; it has been checked structurally, not with a joined player, in this build.

### Biomes

```lua
biomes.register("mymod:cherry_grove", {
    title = "Cherry Grove",
    temperature = { 0.0, 0.4 }, humidity = { 0.5, 1.0 },       -- -1..1, a number or { min, max }
    continentalness = { 0.1, 1 }, erosion = { -1, 0.3 },       -- optional
    tags = { "forest" },
    surface = { top = "grass", filler = "dirt", stone = "stone", depth = 3 },   -- optional: used by the simple mapgen
})
biomes.has_tag("plains", "village")            biomes.list({ tag = "forest" })
biomes.matches("desert", { "#village", "plains" })
biomes.pick({ temperature = 0.2, humidity = 0.8 }) --> "mymod:cherry_grove"   (closest fit; `weight` breaks ties)
```

* A game that already names its biomes plainly declares them with `biomes.declare("plains", {...})` (Craft & Ruin does, in `terrain_gen/biomes.lua`).
* The registry does **not** choose where biomes appear: the game's terrain code does. `biomes.pick` is there for games that want data-driven choice
  (the simple mapgen, new games); today Craft & Ruin's own generator still has its own table and the registry describes it.
* With a `surface`, the biome is also given to `engine.register_biome` for the engine's simple Luanti-style mapgen.

### From Luanti and Minecraft

| Luanti | here |
|---|---|
| `core.register_biome{ name, node_top, heat_point, humidity_point }` | `biomes.register(id, { surface = {...}, temperature = ..., humidity = ... })` |
| `core.register_decoration{ deco_type = "schematic", schematic = ..., place_on = ..., biomes = ..., sidelen, fill_ratio }` | `structures.register(id, { template = ..., generate = { biomes, spacing, chance } })` |
| `core.place_schematic(pos, schematic, rotation)` | `structures.place(id, x, y, z, { rotation = n })` |
| `core.create_schematic` / `.mts` files | not supported; write the template as text or JSON (an importer for `.mts` is not built) |
| Minecraft structure sets (`spacing`, `separation`, `salt`) | the same names in `generate` |
| Minecraft jigsaw villages | `structures.register_village`: simple ring placement, not jigsaw pieces |

### Known limits

* Rotating turns the blocks' positions, not their built-in facing: use the 4-name palette lists for doors, stairs and signs. (Craft & Ruin's door and bed are multi-part blocks, so the village leaves doorways open.)
* One block per cell: no per-block data (chest contents, sign text) in templates; use a marker for those.
* Villages are placed on one flat reference per building; they do not flatten the whole village.
* The finished structure may overwrite trees and the like that stand in its way; the foundation fill is capped at 12 blocks.

---

## N14. Luanti compatibility

> **Not part of the engine.** The engine and the base game never load this. Enable the mod `luanti_compat` in the Mods screen of a world that runs a ported mod; it calls `luanti.install()` for you. Leave it off for new mods: use the native API.

Write or run mods in the Luanti (Minetest) spelling. It is a thin layer: every call ends in the APIs BlockSmith mods use directly
(registry, recipes, events, entities, engine functions). There is no second system and nothing to migrate later.

```lua
-- with the mod enabled, `luanti` and these globals exist already; this is what its init.lua does:
luanti = dofile(modPath .. "/luanti.lua")
luanti.install()                    -- also sets the globals core, minetest, vector, PseudoRandom: an old mod runs as it is
```

Test: `tests/luanti_test.lua` (43 checks). Checked on a real server too: a Luanti-style mod with `register_node`, `register_craftitem`,
`register_craft`, `register_chatcommand`, `register_globalstep`, `after`, `register_abm` loaded and ran.
Compare side by side: `luanti_comparison.md`.

### Names

Luanti items are `modname:item`. BlockSmith block and item names have no mod prefix, so the layer drops it:
`default:stone` is `stone`, `mymod:ruby` is `ruby`. `group:wood` and `#tag` stay as they are. This makes a Luanti game's recipes find the blocks
this game already has. The cost: two mods with the same item name under different prefixes clash. Use `core.register_alias` or rename one.
`core.registered_nodes` and `core.registered_items` still use the full Luanti names, as mods read them.

### What works

| Luanti | Becomes | Notes |
|---|---|---|
| `register_node` | `engine.register_block` | `tiles` (1 = all sides, 3 = top / bottom / sides, 6 uses the first 3), `description`, `groups`, `drop` (string or the `{items, rarity}` table), `light_source`, `drawtype` plantlike/torchlike/..., `walkable`, `on_construct / on_destruct / after_destruct / on_rightclick / on_punch / on_timer / on_place / after_place_node / after_dig_node / can_dig / on_blast` |
| `register_craftitem` | an item block | `inventory_image`, `description`, `stack_max`, `on_use` |
| `register_tool` | `tools.register` | type from the groupcaps (cracky pickaxe, choppy axe, crumbly shovel, snappy sword), level, speed, durability, damage. A rough mapping: tune by hand if it matters |
| `register_item`, `register_alias`, `override_item`, `unregister_item` | | |
| `register_craft`, `clear_craft{output=}` | `recipes.register_craft` | shaped, shapeless, cooking, fuel, `group:` |
| `register_abm`, `register_lbm` | `engine.register_abm / register_lbm` | the action gets `pos, node` |
| `register_chatcommand` | `chat.register_command` + the `chat_command` event | `func(name, param)` returning `ok, message`. `privs` is not checked |
| `register_globalstep`, `after` (cancellable), `register_on_joinplayer / leaveplayer / chat_message / dignode / placenode / shutdown / mods_loaded` | events | |
| `get_node(_or_nil)`, `set_node`, `add_node`, `swap_node`, `remove_node`, `dig_node`, `place_node` | `engine.get_block_name / set_block / set_block_meta` | `param2` is the block's metadata number; `param1` is always 0 |
| `get_item_group` | the definition, then `groups.level` | |
| `get_node_timer(pos)` | `engine.start_block_timer` | `start`, `stop`, `is_started`, `get_timeout` (the timeout is not saved) |
| `get_meta(pos)` | `engine.get_block_data / set_block_data` | `get/set_string`, `get/set_int`, `get/set_float`: values are stored as text |
| `add_item`, `add_entity` | `entities.drop_item / spawn` | `staticdata` is passed on as the spawn data |
| `get_player_by_name`, `get_connected_players` | a small player object | `get_player_name`, `is_player`, `get_pos`, `set_pos`, `get_look_dir`, `get_look_horizontal / vertical`, `send_chat_message`; not an inventory, no `set_properties` |
| `chat_send_player`, `chat_send_all`, `check_player_privs` | | privileges are "operator or not" |
| `vector.*`, `PseudoRandom`, `pos_to_string`, `string_to_pos`, `hash_node_position`, `serialize`, `deserialize`, `write_json`, `parse_json`, `get_mod_storage`, `is_yes` | plain Lua | `deserialize` runs with no globals; `PseudoRandom` has the same API but not the same numbers as Luanti |
| `sound_play`, `add_particle` | `sounds.play`, `particles.emit` | only when the sound event exists; a particle needs a texture |

### What is accepted and does nothing

Logged once as a warning and never an error, so an old mod still loads:
`register_on_dieplayer`, `register_on_respawnplayer`, `register_on_punchnode`, `register_on_punchplayer`, `register_on_craft`,
`register_on_player_receive_fields`, `register_on_generated`, `register_decoration`, `register_ore`, `register_biome`, `register_privilege`,
`register_on_newplayer`, `register_on_item_eat`, `register_on_cheat`, `set_timeofday`, `create_detached_inventory`, `show_formspec`,
`add_particlespawner`, hp-change and inventory-action hooks, authentication hooks, mod channels, `override_chatcommand`, `unregister_chatcommand`.
Several of these have a BlockSmith equivalent that is not wired yet (mapgen: `terrain.register_biome`, `register_ore`, structures; particles: `particles.add_emitter`;
UI: `ui` / `ui_kit` instead of formspecs). They are listed in the audit below.

### Audit: Luanti `core.*` against BlockSmith

| Area | Status |
|---|---|
| Registration of nodes, items, tools, crafts, aliases, overrides | done (above) |
| Entities (`register_entity`: `initial_properties`, `on_activate`, `get_staticdata`, `on_step`, `on_punch`, `on_rightclick`) | **gap**: BlockSmith has `entities.register` with a different shape (see `luanti_comparison.md`). A mapping is the next step |
| Object methods (`ObjRef`: `set_properties`, `get_inventory`, `set_hp`, `punch`, `add_velocity`...) | **gap**: only the player subset above; entities use their own `self:set_scale`, `set_velocity`... |
| Inventories (`get_inventory`, detached inventories, `InvRef`, `ItemStack`) | **gap**: BlockSmith containers and hotbar are not InvRefs |
| Formspecs (`show_formspec`, `on_player_receive_fields`) | **gap by design**: BlockSmith uses `ui` / `ui_kit`; no formspec parser |
| Privileges (`register_privilege`, `check_player_privs`, `/grant`) | **partial**: operator or not |
| Mapgen (`register_biome`, `register_ore`, `register_decoration`, `register_on_generated`, mapgen aliases, VoxelManip) | **gap**: the data-driven terrain pipeline exists (`docs/guides/mapgen.md`); a `register_biome / ore / decoration` mapping is a next step. No VoxelManip |
| Liquids (`liquidtype`, `liquid_*`) | **gap**: BlockSmith fluids use `engine.register_fluid` |
| Node boxes, mesh nodes, `paramtype2` (facedir, wallmounted, color) | **gap**: BlockSmith has its own shapes (slabs, stairs, parts, inline models) and rotation |
| Sounds (`sound_play`, node `sounds`) | **partial**: `sound_play` maps to sound events; `default.node_sound_*` tables are not provided |
| Particles (`add_particle`, `add_particlespawner`) | **partial**: `add_particle` maps; spawners do not |
| HUD (`hud_add`, `hud_change`) | **gap**: BlockSmith has `hud.*` with its own types |
| Time and weather (`get_timeofday`, `set_timeofday`) | **gap** |
| Settings (`core.settings`) | **gap**: a stub that returns the default |
| Mod channels, `core.request_http_api`, `core.get_modpath` | **gap**: `get_modpath` returns nil (mods load their own files with `require`) |
| `core.get_translator`, `core.translate` | **gap** |

### Limits worth knowing
- Server side: these calls run where the game rules run (a server, hosting, singleplayer). A joined player's game does not run them.
- A mod that uses a "gap" above loads, but that part does not work. The warning lists what was ignored.
- Nothing here reads a Luanti mod's `depends.txt` or `mod.conf`: BlockSmith's `mod.conf` is used.

---

## N15. Luanti and BlockSmith side by side

Left: how you write it in Luanti (Minetest). Right: how you write it here today. Where BlockSmith has no equivalent yet, it says so.
The Luanti-named wrappers (`core.register_*`) are in the optional mod `mods/luanti_compat/luanti.lua`: see `luanti_compat.md` for what works and the audit of what does not.

### A block

```lua
-- Luanti
core.register_node("mymod:ruby_ore", {
    description = "Ruby Ore",
    tiles = {"mymod_ruby_ore.png"},
    groups = {cracky = 2},
    drop = "mymod:ruby",
    on_construct = function(pos) end,
    on_rightclick = function(pos, node, clicker, itemstack, pointed_thing) end,
})
```
```lua
-- BlockSmith
engine.register_block("ruby_ore", 0.8, 0.3, 0.3, "ruby_ore.png", nil, {   -- r, g, b is the fallback colour
    groups = { cracky = 2 },
    drops = "ruby",
    on_construct = function(pos) end,
    on_rightclick = function(pos, node, clicker, itemstack, pointed) end,   -- same callback names and arguments
})
```
Same: callback names and arguments, `groups`. Different: the register call is positional (name, colour, texture, overlay, props);
block names are not namespaced yet (the registry accepts `mymod:ruby_ore`-style ids, see registry guide).

### A recipe

```lua
-- Luanti                                    -- BlockSmith (identical spelling)
core.register_craft({                         recipes.register_craft({
    output = "mymod:pick",                        output = "pick",
    recipe = {                                    recipe = {
        {"mymod:ruby","mymod:ruby"},                  {"ruby","ruby"},
        {"", "default:stick"},                        {"", "stick"},
    },                                            },
})                                            })
```
Also here: shapeless, cooking, fuel, `#tag` and `group:` ingredients, `replacements`, ids, JSON files, `recipes.remove(id)`.

### Changing something another mod made

```lua
-- Luanti
core.override_item("default:stone", { groups = {cracky = 1}, drop = "default:cobble 2" })
```
```lua
-- BlockSmith
registry.override("stone", { groups = { cracky = 1 }, drops = "cobble" })          -- any mod, even one outside the game
registry.wrap("workbench", "on_rightclick", function(original, ...) return original(...) end)
registry.explain_text("stone")                                                     -- who changed what (/explain stone)
```
Extra here: override layers (engine < base < game < mods < world), `final = {...}` to protect a field, `disable`.

### Reacting to the world

```lua
-- Luanti
core.register_on_dignode(function(pos, oldnode, digger) core.chat_send_all(digger:get_player_name()) end)
core.register_globalstep(function(dtime) end)
core.register_on_joinplayer(function(player) end)
core.register_on_chat_message(function(name, message) return true end)   -- true = handled
```
```lua
-- BlockSmith
events.on("block_broken", function(e) chat.send(e.player) end)           -- e.pos, e.block, e.player
events.on("update", function(e) local dt = e.dt end)
events.on("player_join", function(e) local who = e.player end)           -- a name, not an object (yet)
events.on("player_chat", function(e) e:cancel() end)                     -- or change e.text
```
Same idea, one table `e` with named fields. Cancelling: `e:cancel()` or `return false`.

### Chat commands

```lua
-- Luanti
core.register_chatcommand("hello", {
    params = "<name>", description = "Greets",
    privs = {shout = true},
    func = function(name, param) return true, "Hello " .. param end,
})
```
```lua
-- BlockSmith
chat.register_command("hello", "/hello <name>", "Greets")
events.on("chat_command", function(e)
    local cmd, arg = e.text:match("^(%S+)%s*(.*)")
    if cmd ~= "hello" then return end
    e.reply("Hello " .. arg)
    e:handle()
end)
```
Different: no privilege system yet (use `e.is_operator`), one event instead of a table per command.

### Timers, ticks, neighbours

```lua
-- Luanti
core.get_node_timer(pos):start(5)            -- on_timer(pos, elapsed) in the node definition
core.after(2, function() end)
-- (no neighbour callback: mods use core.check_for_falling, ABMs, or `on_neighbor...` hacks)
```
```lua
-- BlockSmith
engine.start_block_timer(x, y, z, 5)         -- on_timer(pos, elapsed)   (seconds, not saved)
engine.schedule_tick(x, y, z, 10)            -- on_scheduled_tick(pos)   (game ticks, saved, ordered)
-- in the block: on_neighbor_change(pos, info), on_state_change(pos, info)
```
Luanti has no neighbour-change callback; this is new here.

### ABMs, LBMs

```lua
core.register_abm({ nodenames = {"default:dirt_with_grass"}, interval = 6, chance = 50, action = function(pos, node) end })
```
```lua
engine.register_abm({ nodenames = {"grass"}, interval = 6, chance = 50, action = function(x, y, z, name, meta) end })
engine.register_random_tick({ nodenames = {"wheat"}, action = function(x, y, z, name, meta) end })   -- Minecraft style, also there
```
Same fields; the action gets x, y, z instead of a pos table.

### Drops

```lua
-- Luanti
drop = { max_items = 1, items = { { items = {"default:sapling"}, rarity = 20 }, { items = {"default:leaves"} } } }
```
```lua
-- BlockSmith (the short way and the long way)
drops = "cobble"
drops = { { "stick", 1, 2 }, { "apple", 1, 1, chance = 0.05 } }
loot.add_entry("block:gravel", { item = "flint", chance = 0.1 })                -- from any mod
```

### Mobs

```lua
-- Luanti
core.register_entity("mymod:dog", {
    initial_properties = { visual = "mesh", mesh = "dog.obj", textures = {"dog.png"}, collisionbox = {-0.3,0,-0.3,0.3,0.8,0.3} },
    on_activate = function(self, staticdata) self.owner = staticdata end,
    get_staticdata = function(self) return self.owner end,
    on_step = function(self, dtime) end,
    on_rightclick = function(self, clicker) end,
})
```
```lua
-- BlockSmith
entities.register("mymod:dog", {
    model = "dog.geo.json", texture = "dog.png", hitbox = { 0.6, 0.8 },
    on_spawn = function(self, saved) end,           -- self.data is already restored: no staticdata juggling
    on_step = function(self, dt) end,
    on_right_click = function(self, player, item) self.data.owner = player end,
})
self:set_scale(0.5)                                  -- Luanti: obj:set_properties{visual_size = {x=.5, y=.5}}
```

### Things Luanti has that BlockSmith does not (yet)

Privileges, player objects with `get_inventory()` and `set_properties`, detached inventories, formspecs (we use `ui` / `ui_kit`),
`core.register_on_dieplayer` / `on_respawnplayer` / `on_punchnode` / `on_craft`, mod storage per mod, `core.after`, `core.get_meta(pos)`
(block data is the equivalent), mapgen aliases and decorations (structures are #129).

### Things BlockSmith has that Luanti does not

Override layers and `explain`, tags with JSON files, loot tables, neighbour and observer callbacks, saved scheduled ticks and `/ticks`,
the event bus with cancellable events, saved mob `self.data`, projectile / breeding / riding libraries, a data-first JSON form of recipes, tags, loot and overrides.

---

## N16. Ranged: throwing, bows and fishing

`ranged` (base mod, `mods/base/ranged.lua`) turns the physics bodies into things players use: a snowball you throw, an arrow
you shoot with a bow, a bobber you cast. The flight is a [physics body](#n9-physics-bodies) (gravity, drag, hits against the real
blocks, arrows that point along their flight and stick in what they hit); `ranged` adds who threw it, what it hurts, the
items, drawing a bow, ammo and fishing.

Craft & Ruin's `ranged_weapons` mod (`games/craft_and_ruin/mods/ranged_weapons`) is the worked example: snowball throwing,
`bow` + `arrow`, `fishing_rod`, with textures, models, sounds, particles and recipes.

### Holding and letting go: `engine.register_item_release`

A bow needs to know when the button is let go. The engine now has the other half of `engine.register_item_use`:

```lua
engine.register_item_release("bow", function(info)
    -- info = { item, slot, count, held = seconds the button was held, cancelled = bool, sneaking, player = {x,y,z} }
    if info.cancelled then return end            -- the slot was changed or a screen opened: nothing to loose
    local power = math.min(1, info.held / 1.0)
end)
engine.get_item_hold()      -- seconds the right button has been held on such an item (0 = not holding): for a draw bar
```

- The hold starts on the right-click press with an item that has a release handler in the active slot. It ends once: the
  handler runs when the button is let go, or with `cancelled = true` when something breaks the hold (another hotbar slot,
  a menu, chat, the game paused).
- It works next to `register_item_use`: the use handler still runs on the press (and on every repeat while it is held).
- It is the **player's game** that sees the button, like `register_item_use`: send the result to the world yourself
  (`engine.send_to_server`). `ranged` does that for you.

### Registering things

```lua
-- 1. what flies
ranged.register_projectile("mymod:arrow", {
    entity = { model = "arrow.geo.json", texture = "arrow.png", hitbox = { 0.2, 0.2 } },   -- how it looks (or an entity name)
    size = 0.12, gravity = 16, drag = 0.015,          -- the physics body
    damage = 6, speed = 50, lifetime = 20,
    stick = true, stuck_lifetime = 120,               -- stays in the block (and is saved with the world) ...
    pickup = "arrow",                                 -- ... and gives this item to a player who walks up to it
    hit_sound = "mymod:thud", stick_sound = "mymod:thud", hit_particle = "mymod:splash", trail = "mymod:trail",
    on_hit_entity = function(body, mob, info) end,    -- return false to fly on; info = { pos, owner, damage, speed }
    on_hit_player = function(body, player_name, info) end,
    on_hit_block  = function(body, pos, info) end,    -- return false to fly on
    on_remove     = function(body, reason) end,       -- "hit" | "expired" | "stuck-expired" | "picked-up"
})

-- 2. what uses it
ranged.register_throwable("snowball", { projectile = "mymod:snowball", speed = 18, cooldown = 0.25, spread = 1, consume = true })
ranged.register_ammo("arrow", { projectile = "mymod:arrow", damage = 1 })            -- damage = a multiplier
ranged.register_bow("bow", { ammo = { "arrow" }, draw_time = 1.0, speed = 58, damage = 6, spread = 4, min_power = 0.12,
                             sound = "mymod:twang", on_shoot = function(player, body, power) end })
ranged.register_rod("fishing_rod", {
    bobber = { entity = { model = "bobber.geo.json", texture = "bobber.png" }, size = 0.22 },
    cast_speed = 14, max_line = 28, wait = { 5, 22 }, bite_time = { 0.9, 1.7 }, lure = 0, luck = 0,
    line = "mymod:line", splash = "mymod:splash",                       -- particles
    sound_cast = "...", sound_bite = "...", sound_catch = "...", sound_reel = "...", sound_snap = "...",
    loot = function(player, bobber) return { { item = "raw_fish", count = 1 } } end,   -- default: loot.fish({ luck = luck })
    on_catch = function(player, stacks) end, on_cast = function(player, bobber) end,
})
```

The `entity` table is what `entities.register` takes (model, texture, hitbox, scale...). The visual is created and kept in
step with the body for you (it is not saved: after a restart a stuck arrow gets a new one). Sound and particle ids are
events from `sounds.register` / `particles.register`, so players on a server hear and see them too.

#### From code

```lua
local body = ranged.shoot("mymod:arrow", "Alex", { x, y, z }, { dx, dy, dz }, { speed = 40, damage = 7, spread = 1 })
ranged.shoot_from_player("mymod:arrow", "Alex", { speed = 40 })   -- from the player's eye, along where they look
ranged.get_bobber("Alex")                                          -- their bobber body (or nil)
ranged.projectiles["mymod:arrow"].damage = 8                       -- everything is a plain table: tune it from another mod
```

### Guns and other weapons (crossbows, tridents, ender pearls...)

The bow is one weapon among several. A **gun mod** registers its guns the same way and gets ammunition, wear and enchantments for free.

```lua
ranged.register_projectile("mygun:bullet", { size = 0.08, gravity = 0, drag = 0, damage = 5, speed = 120, stick = false })
ranged.register_ammo("bullet", { projectile = "mygun:bullet", damage = 1 })
ranged.register_gun("rifle", { ammo = { "bullet" }, cooldown = 0.12, auto = true, speed = 140, damage = 5, spread = 1.2,
                               recoil = 0.8, magazine = 30, reload_time = 2.0, durability = 900 })
ranged.register_gun("shotgun", { ammo = { "shell" }, pellets = 8, spread = 6, cooldown = 0.9 })
ranged.register_crossbow("crossbow", { ammo = { "arrow" }, draw_time = 1.25, damage = 8 })      -- hold to load, click to fire
ranged.register_throwable("trident", { projectile = "mygun:trident", durability = 250 })        -- wears, keeps its enchantments
```

* **Gun**: a click shoots; `auto = true` keeps shooting while the button is held; `pellets` makes a shotgun; `recoil` kicks the view up (degrees).
  `magazine = n` makes it load n rounds first (an empty magazine reloads by itself after `reload_time`; `ranged.reload()` starts one by hand,
  bind it to a key); without a magazine every shot takes a round from the player's ammunition. The magazine is kept in the item's data.
* **Crossbow**: hold to load (kept in the item's data, so it stays loaded when you change slot or save), then click to fire.
* **Trident**: a throwable with `durability`. The thrown stack keeps its wear and enchantments; they travel with the projectile and come back
  when someone picks it up (`pickup = "trident"` on its projectile).
* **Ender pearl**: a throwable whose projectile moves its owner in `on_remove` (see Craft & Ruin's `ranged_weapons/init.lua`).
* A weapon with `durability` becomes a *tool* (tools API): `tools.wear` wears it by `wear_per_shot` (1) a shot, it shows a wear bar and a tooltip,
  Unbreaking works, and it takes enchantments. It breaks at its limit like any tool. Creative players never wear it.

#### Ammunition from anywhere

Ammunition is looked for in every **ammo source** in order (lower `priority` first). The hotbar is built in; Craft & Ruin adds the offhand (10),
the survival inventory (60) and the worn backpack (70). Add your own (a quiver, a magazine pouch, a bandolier):

```lua
ranged.add_ammo_source("mymod:quiver", {
    priority = 30,
    find  = function(wanted) ... return "arrow", token end,   -- wanted = { "arrow", ... }; nil when you have none
    take  = function(token) ... return true end,              -- use one up
    count = function(wanted) return 12 end,                   -- (optional) the number shown in the ammunition line
})
```
`ranged.find_ammo(list)` and `ranged.count_ammo(list)` give any mod the same answer. A line at the bottom right shows the ammunition (or `12 / 30`, `Reloading...`,
`Loaded`) while a ranged weapon is in the hand (`ranged.status_text = false` turns it off).

#### Enchantments

```lua
ranged.register_enchant("power", { max_level = 5, types = { "bow", "crossbow" },
    modify   = function(ctx, level) ctx.damage = ctx.damage * (1 + 0.25 * (level + 1)) end,     -- before the shot (ctx.speed, damage, spread, pellets, pierce, power, ammo...)
    on_shoot = function(ctx, level, shot) end,                                                   -- each projectile made
    on_hit   = function(ctx) ctx.target:set_fire(5) end,                                         -- a projectile hit (ctx.damage can be changed)
    keeps_ammo = function(level, ammo) return ammo == "arrow" end,                               -- Infinity
    draw_time  = function(level) return 1 - 0.2 * level end,                                     -- Quick Charge (bows and crossbows)
    reload_time = function(level) return 0.8 end })                                              -- guns
```
This also makes the `enchantments` library entry (so `/enchant power 3` works on the weapon in hand; tool types are `bow`, `crossbow`, `gun`, `thrown`).
Craft & Ruin ships Power, Punch, Flame, Infinity, Quick Charge, Multishot and Piercing (`mods/ranged_weapons/enchants.lua`).

**What is trusted.** The player's game reads its own item (wear, enchantments, ammunition) and tells the world what was fired; the world makes
the shot. The world checks the weapon exists, the ammunition fits it, the rate, and that every enchantment exists and its level is within its
maximum; it never takes the ammunition or wear itself. This is the same trust the rest of the inventory has (the inventory lives in the player's game).

Example: `examples/gun_mod`. Tests: `tests/ranged_weapons_test.lua`.

### How a shot happens

| Where | What |
|---|---|
| The player's game | Right-click (throw), or draw + release (bow): works out the power from `engine.get_item_hold()`, finds the ammo in the **hotbar**, takes it out of the stack (not in creative) and sends one line of text on the `ranged:act` channel: `bow bow arrow 0.85 dx dy dz`. A draw bar is shown while a bow is drawn. |
| The world (server, host, singleplayer) | Checks the line (the item and the ammo exist and fit each other, power 0..1, a rate limit, a cooldown that grows with the draw time), takes the player's real eye position and look from `engine.get_player_info(name)` (the player's own look is only used when the world has none), and makes the body. |
| Hits | Every step the body's path is checked in 0.3-block pieces against mobs (their feet-to-head box), players and the blocks, so a fast arrow cannot skip a thin target. The owner is ignored for the first quarter second. |
| Sticking | An arrow that hits a block at speed is pushed in a little, **frozen** (it costs nothing), and saved with the world. After `pickup_delay` seconds a player within `pickup_radius` is given the item (their game adds it to the hotbar; creative players get nothing). |

The numbers come from `ranged.settings`: `act_rate`, `eye_height`, `max_speed`, `max_damage`, `pickup_radius`, `pickup_delay`, `hit_radius`.

Damage of a bow shot = `bow.damage * (0.3 + 0.7 * power) * ammo.damage`, +30 % for a full draw; speed =
`bow.speed * (0.25 + 0.75 * power)`; the aim gets wobblier the shorter the draw.

### Fishing

1. Right-click with the rod: the bobber is cast along your look (a physics body with buoyancy, so it floats).
2. While it floats in water a bite comes after a random wait (`wait`, shortened by `lure`): the float dips, there is a
   splash and a "Something bit!" line. You have `bite_time` seconds.
3. Right-click again: a bite gives a catch from `loot.fish({ luck })` (the three fishing tables the game registers under
   `loot.fishing`), thrown towards you as a dropped item; with no bite the line just comes in. A mob the hook is touching is
   dragged to you.
4. The line breaks past `max_line` blocks; changing the hotbar slot or leaving the game reels it in.

### Limits

- Ammo has to be in the hotbar (the engine has no inventory API beyond the hotbar).
- The world cannot see how long a bow was drawn: it limits shots by a cooldown tied to the claimed power and by the rate
  limit. A modified client can shoot at full power straight away; it cannot shoot faster than that or from another place.
- A body in a chunk that is not loaded is frozen (like mobs), so an arrow shot beyond the loaded distance does not land
  until it times out.
- Bows have no durability and no enchantments yet (items-with-data is its own module: `lualib/itemdata.lua`).

Example: `examples/ranged_basics`. Tests: `tests/ranged_test.lua`.

---

## N17. Reading and commenting the code

BlockSmith is meant to be read, copied and changed by modders. This guide is a map of where things live, and the rules
every file follows so you can find out what a piece of code does without asking.

### Where things live

| Folder | What is in it | You would look here to... |
|---|---|---|
| `source/` | The engine, in C++: rendering, world, physics of players and mobs, networking, the Lua bindings (`EngineLua.cpp`, `*Lua.h`) | find out what an `engine.*` function really does |
| `lualib/` | Libraries in Lua, each loaded with `require` and made a global by `mods/base/init.lua`: `registry`, `events`, `recipes`, `loot`, `tags`, `physics`, `particles_ext`, `sounds`, `effects`, `itemdata`, `structures`... | learn an API by reading it (each file starts with a header that says what it is for) |
| `mods/base/` | The base mod: menus, chat, HUD, loading screen, explosions, ranged weapons. Its `init.lua` lists the load order | change or replace a screen or a system |
| `games/<game>/mods/` | The mods of one game (Craft & Ruin: `core_blocks`, `survival`, `creatures`, `ranged_weapons`...) | see a real mod; copy one as a start |
| `examples/` | Small runnable mods, one per library (`physics_basics`, `ranged_basics`...) | the shortest working use of an API |
| `docs/guides/` | One guide per library; they become chapters N1-N16 of `docs/MODDING.md` | learn before you read code |
| `tests/` | Tests for the libraries, run with `lua tests/x_test.lua` from the `tests` folder | see exactly what an API promises |

`docs/modding/` and `docs/MODDING.html` are generated from the guides by `python3 docs/tools/build_modding.py`;
edit the guides, not the generated files.

### The comment rules

Every Lua file that a modder can call into follows these, and new code should too:

1. **A header at the top** that says what the file is for, in plain words, then the calls it adds with their arguments.
   If you only read the first 30 lines, you know what the module does and how to call it.
2. **Every public function has a comment above it**: what it does, what the arguments mean, what it returns, and
   what happens on a bad argument (most calls return `false, "why"` rather than raise an error).
3. **Numbers and magic constants say where they come from and what unit they are in**: `-- blocks per second`,
   `-- degrees, yaw 0 = +x`. A tunable lives in a named table (`ranged.settings`) so it can be changed from outside.
4. **Comments say why, not just what.** `x = x + 1  -- add one` helps nobody; `-- the owner is ignored for 0.25 s so
   an arrow does not hit its own shooter` does.
5. **Things that look wrong but are right get a comment.** Order that matters, a workaround for another system, a
   limit that protects the server.
6. **No hidden randomness in world generation**: a comment marks any place that must stay deterministic.
7. **Examples in `examples/` are commented line by line** for the first-time modder; the libraries are commented for the
   one who wants to know how it works inside.

### Which comments exist today

The libraries written with the native API (`registry`, `tags`, `recipes`, `loot`, `events`, `physics`, `effects`,
`itemdata`, `structures`, `ranged`...) have a full header and a comment on each public call. `basic_mapgen.lua` and
`mods/base/init.lua` now have a reading guide at the top and a comment on every function. `mods/luanti_compat/luanti.lua` (optional) is a
frozen compatibility layer and is left as it is. The older menu scripts in `mods/base/` (world selection, settings,
multiplayer) have fewer comments; when you change one, add the header and function comments as you go. That is the
rule for all contributions: **leave a file better commented than you found it.**

---

## N18. Circuits: a redstone-like mod

`mods/circuits` is a separate mod, **not part of the game**, written only with the public API. It exists to answer one question:
can the engine's block-update primitives carry a Minecraft-style logic system? It can, with the gaps listed in
`docs/CIRCUITS_FINDINGS.md`. Turn it on in the Mods screen of a world; `/circuits` gives you the parts and `/circuits_demo`
builds a small machine next to you.

### Parts

| part | behaviour |
|---|---|
| wire | carries 0-15, loses 1 per block; 16 blocks `circuits:wire_0` .. `wire_15` (a block's picture cannot depend on its meta yet) |
| lever, button | a power source (button: a short pulse) |
| torch | inverts the block it stands on; 2 game ticks of delay; burns out after 8 toggles in 60 game ticks |
| lamp | lights from any power; goes dark 4 game ticks after it loses it |
| repeater | refreshes to 15, delay 1-4 (right-click), one way |
| observer | a 2-tick pulse when the block in front changes |
| piston, sticky piston | pushes up to 12 blocks, the sticky one pulls one back; refuses chests and immovable blocks |

One redstone tick is two game ticks (the engine runs 20 a second).

### How it is built

* `core.lua` holds every rule and calls the engine only through a small adapter `W` (get block, schedule a tick, update neighbours...).
  That is why the same file is tested on a fake world (`tests/circuits_test.lua`, 51 checks) and runs in the real engine.
* `init.lua` registers the blocks and binds `W` to `engine.*`.
* The state of a part is its **name** (`circuits:lamp_on`); the facing is the meta.
* Delays are `engine.schedule_tick`; neighbours wake through `on_neighbor_change`.
* Power travels through solid blocks, but the engine's updates stop at the neighbour, so the core calls `update_around` after every change.

### Build your own

Copy the pattern: keep rules in a file with no engine calls, give it an adapter, and test it with a fake world first. The
`tests/` folder shows a ~100 line fake world.

### Not verified

Only run on Linux. The observer, the facing direction of placed pistons and all visuals were not checked in the real game.
Contraptions that rely on Java Edition's exact update order (flying machines, tileable clocks) are not claimed to work.

---

## N19. The stress pack

`mods/stress_pack` is a modpack (one toggle in the Mods screen) that runs 44 tests against the **running engine**: real chunks,
real ticks, real entities. Unit tests prove a library; this proves they still work together.

### Run it

| command | what |
|---|---|
| `/stress` | run all (about 50 s) |
| `/stress list` | list the tests |
| `/stress <prefix>` | e.g. `/stress physics` |
| `/stress report` | show the last result |

On a server, set world storage `stress:autorun` to `1`: it runs once and prints `[STRESS] RESULT passed=.. failed=.. skipped=..`.
Use a throwaway world: tests build a floor and clear air above it (x 86-110, z 88-111 near spawn).

### Writing a test

```lua
stress.test("mymod.thing", function(t)
    local x, y, z = t.area(10, 4, 10)          -- a cleared box next to the player (or the spawn area)
    engine.set_block(x, y, z, "stone")
    t.wait(0.5)                                 -- seconds of game time; the test is a coroutine
    t.eq(engine.get_block_name(x, y, z), "stone", "it stayed")
    t.note("took " .. math.floor(t.time(function() ... end)) .. " ms")
    t.skip("needs a player")                    -- SKIP, not FAIL
end)
```

`t.check(cond, msg)`, `t.eq(got, want, msg)`, `t.need("global")`, `t.note`, `t.time(fn)` (uses `engine.clock`). A failing check does
not stop the test; an error does.

### Result of the last full run (dedicated server, Linux)

42 passed, 0 failed, 1 skipped (`entities.projectile`: mobs freeze with no player). See `docs/CIRCUITS_FINDINGS.md` for what it found.
The Windows build was not run.

---

## N20. The clock: time, timers and cooldowns

BlockSmith has its own clock for mods, the global `clock` (`lualib/clock.lua`, loaded by the base mod). The sandbox has no `os`,
so this is how every mod asks the time, measures its own work and runs things later. It builds on one engine call, `engine.clock()`
(monotonic seconds since the engine started; it says nothing about the real date).

### Two kinds of time

| | counts | use it for |
|---|---|---|
| **real** time | wall-clock seconds | speed: profiling, timeouts |
| **game** time | game ticks, 20 a second | gameplay: cooldowns, delays, cooking, machines |

Game time follows the world: it stops when you freeze the tick clock (`engine.tick_control{ frozen = true }`) and speeds up or slows
down with the tick rate. Real time never stops. **`after` / `every` / `cooldown` are game time unless you pass `{ real = true }`.**

### Reading the time

```lua
clock.now()            -- real seconds since the engine started        clock.ms()  -- the same in milliseconds
clock.ticks()          -- game ticks so far                            clock.tick_rate()  -- 20 normally
clock.game_seconds()   -- ticks / 20
clock.day()  clock.time_of_day()  clock.clock_text()    -- the sky: day number, 0..1, "07:30"
```

### Measuring

```lua
local ms, result = clock.time(function() return build_big_thing() end)     -- milliseconds first, then the results
local w = clock.stopwatch()
...
print(w:elapsed(), w:lap(), w:ms())      -- seconds since start, seconds since last lap, milliseconds
w:reset()
```

### Doing something later

```lua
local h = clock.after(5, function() chat.say("five seconds passed") end)    -- once, 5 game seconds from now
h:cancel()                                                                  -- changed my mind
clock.every(10, function() spawn_wave() end)                                -- repeats; return false from it to stop
clock.every(1, tick_fn, { real = true, first = 0 })                         -- real seconds; first run after `first`
clock.after_ticks(1, fn)  clock.every_ticks(20, fn)                         -- counted in ticks
print(h.active, h:remaining())
```

An error in a callback is printed (`[clock] a timer callback failed: ...`) and the other timers carry on; a repeating timer keeps
repeating. A repeat is planned from the previous planned time, so it does not drift. Timers are **not saved**: start them again when
your mod loads. They need the `update` event, so they run at most once per tick (a 0.01 s timer fires once per tick).

### Cooldowns

```lua
local fire = clock.cooldown(3)             -- 3 game seconds
events.on("item_used", function(e) if fire:use() then shoot() else say("ready in " .. fire:left()) end end)
```

`ready()`, `left()` (seconds), `use()` (true if it was ready, and starts the cooldown again).

### Notes

* Needs only `engine.clock`; `tick_info` and the `sky` functions are used when they exist, with safe defaults when they do not.
* Test: `tests/clock_test.lua` (plain Lua with a fake engine); stress: `updates.clock_library` in the stress pack.

---

## N21. Start here: the path for a new modder

If you have never made a mod, read this chapter first and then follow the path. Every step names the chapter to open, and
every step ends with something you can see working. Do not read the book front to back: it is a reference you dip into.

### What a mod is

A mod is a **folder** with two files in it:

```
mods/my_first_mod/
    mod.conf        # the name, a line about it, what it needs
    init.lua        # the code: runs once when the world loads
```

`mod.conf`:
```
title = My first mod
description = Adds one block.
depends = base >= 1.0
```

`init.lua`:
```lua
engine.register_block("my_block", 0.9, 0.4, 0.1, "stone", nil, {})
print("my_first_mod loaded")
```

Put the folder in `mods/`, switch it on (Mods screen of the world; on a server it loads by itself unless listed in
`disabled_mods`), open the world, and `my_block` exists. **That is the whole idea.** Everything else is more things you can
register and more events you can listen to.

### The path

| Step | You will learn | Read | You can see |
|---|---|---|---|
| 1 | How a mod starts, where files go | L1, L2 | your block in the creative inventory |
| 2 | Blocks, items, names, metadata | L4, Part 3 chapter 3 | blocks with faces, light, drops |
| 3 | Reacting to the game | **N3 Events** | a message when a block breaks |
| 4 | Recipes, loot, tags as data | N5, N6, N4 | a crafting recipe, a drop from stone |
| 5 | Doing things later and repeatedly | **N20 The clock** | a timer that fires every minute |
| 6 | Saving your data | L8, N23 | a counter that survives a restart |
| 7 | Making a whole mod | **N24 A complete mod** | the finished example, running |
| 8 | Mobs, physics, projectiles | N8, N9, N16 | something that moves and gets hit |
| 9 | Your own machines | N7 Block updates, N18 Circuits | a lever, a wire and a lamp |
| 10 | Games, worlds, dimensions | Part 3 chapters 5, 22; N12, N13 | your own terrain |

Stuck at any point? **N26 Troubleshooting** lists the problems people actually hit, with the cause and the fix.

### Four rules that save hours

1. **Read the console.** Mistakes are printed with the mod's name. An empty console means your code did not run (check the
   Mods screen), not that it ran fine.
2. **Start small and add one thing at a time.** Register one block, see it, then add the recipe.
3. **Ask the engine what it thinks.** `/explain <id>` says who added, changed or removed a thing. `/ticks` shows the tick
   clock. The stress pack (N19) tests the whole API on your build with `/stress`.
4. **Prefer the native API** (`events`, `recipes`, `loot`, `tags`, `clock`...) to the older global hooks. Chapter N22 shows
   which way to take for each job.

### Where things live

| Folder | What |
|---|---|
| `mods/<name>/` | your mods (and everyone's): the place to work |
| `games/<game>/mods/` | the mods that always come with one game |
| `lualib/` | the base libraries (`events`, `recipes`, `clock`...): read their top comment, they document themselves |
| `docs/guides/` | the chapters of this book as plain files |
| `examples/` | small runnable mods, one per library: copy one and change it |
| `tests/` | the library tests: plain Lua, `lua <name>_test.lua` |

---

## N22. Old way or native way? A decision guide

BlockSmith grew in layers, so many jobs have an older way and a native way. **Both work and the old ones are not going away**,
but when you start a new mod take the native way: it lets many mods cooperate, it records who changed what, and it is what the
rest of the book assumes.

### The decision table

| You want to... | Native way (use this) | Older way (still works) |
|---|---|---|
| React to a block break / place / join / chat | `events.on("block_broken", fn)` | defining a global `on_block_broken` (only one mod can, and you must chain the previous one) |
| Tell other mods something happened | `events.register("mymod:boom", ...)` then `events.emit` | nothing: you had to call their functions |
| Add a crafting / cooking / fuel recipe | `recipes.register_craft{ id = ..., ... }` or a JSON file | direct engine recipe calls |
| Change a recipe another mod added | `recipes.override(id, {...})` / `recipes.remove(id)` | edit the other mod's file |
| Change what a block or mob drops | `loot.add_entry / set / remove_item` | a custom `on_block_broken` that spawns items |
| Group blocks (all logs, all planks) | `tags.add("logs", ...)` and `"#logs"` in recipes | repeating the list in every mod |
| Run something later or on repeat | `clock.after / clock.every` | counting `dt` in `on_update` by hand |
| Time your own code | `clock.time(fn)`, `clock.stopwatch()` | `os.clock` (not available in mods) |
| Save data for a world | `engine.set_storage` (text values) | writing files (no `io` in mods) |
| Save data for one mob | `self.data.x = 1` (saved by `entity_ext`) | an `on_save` / `on_spawn` pair |
| Save data for one block | `engine.set_block_data` (`values` and `lists`) | encoding it into the meta (0-255 only) |
| Change another mod's block | `registry.override(id, { hardness = 3 })` | re-registering it with the same name |
| Make a block that changes shape/state | its **meta** with `model_by_meta` (many looks, one block) | one block per state (`lamp_on`, `lamp_off`) |
| Wake neighbours after a change | `engine.update_neighbors`, `engine.update_around(x,y,z,2)` | polling every block with an ABM |
| Edit many blocks at once | `engine.without_updates(function() ... end)` | calling `set_block` and hoping |
| Change only a block's meta | `engine.set_meta(x, y, z, meta)` | `engine.set_block_meta(x, y, z, name, meta)` (needs the name again) |
| Fire the "block placed" event for your own edits | `engine.set_block(..., { emit = true })` | calling every listener yourself |
| Use Luanti code you already have | the optional `luanti_compat` mod while you port it | n/a |

### How to tell which one a chapter is teaching

* Part 1 (L), Part 2 (C) and Part 3 describe the engine calls (`engine.*`) and the first cookbook. Many recipes there use the
  older way **on purpose** because the chapter is about something else (a screen, a mob). Their "Newer way" boxes say what to
  use today.
* Part 4 (N) is the native API. When two chapters disagree, **Part 4 wins**.

### One rule of thumb

If the old way needs you to *chain* something ("call the previous function"), "poll" something (ask every tick), or
"re-register" something (to change it), a native way exists that does not.

---

## N23. Concepts that trip people up

Short answers to the questions modders ask most. Each one is a place where BlockSmith behaves in a way that is deliberate but
not obvious. Read this chapter once, and come back when something surprises you.

### 1. Where does my code run?

BlockSmith runs the **game rules in one place**: the singleplayer game, the host of a LAN game, or the dedicated server. That
place is "the server side". Players who *join* a game run only the engine and (optionally) their own client mods; they do **not**
run the game's Lua.

| Code | Runs where | Can use |
|---|---|---|
| a mod in `mods/` or `games/<game>/mods/` | the server side only | `engine.set_block`, `entities`, `events`, `loot`... |
| a client mod in `clientmods/` | each player's own game | drawing, keys, the screen |
| menus (`world_select.lua`...) | the player's game, before any world | screens only; the game's Lua is **not loaded yet** |

Consequence: a menu cannot call into your game mod. Anything a menu needs to know before a world opens goes into
`game.conf` (`modes`, `default_mode`, `superflat`).

### 2. When does my mod load?

1. The engine starts and loads only the **base** mod (the menus).
2. When you open a world, the game and the mods switched on for that world load, in dependency order.
3. `init.lua` runs top to bottom, **once**. Registrations belong here.
4. After *every* mod has run, `registry.on_mods_loaded(fn)` callbacks run: the place to change things registered by mods that
   loaded after yours.

A mod in `mods/` is **off** until switched on (per game defaults or per world); a mod in a game's own `mods/` folder is always
on. A dedicated server loads every mod in `mods/` except those named in `disabled_mods` in `server.conf`.

### 3. Four places to keep state, and how to choose

| Where | Holds | Survives restart | Use for |
|---|---|---|---|
| the block's **name** (`lamp_on`) | which state it is | yes | a few states, and each state needs its own drops/picture |
| the block's **meta** (0 to 255) | a small number | yes | levels, facing, delay; with `model_by_meta` it can change the picture too |
| the block's **data** (`set_block_data`) | `values` (text) and `lists` (item slots) | yes (saved with the chunk) | chests, machines, signs; gone when the block is replaced |
| **world storage** (`set_storage`) | text by key | yes | counters, settings, anything global; numbers must be converted with `tonumber` |
| **mob data** (`self.data`) | a table of plain values | yes | one mob's owner, tamed, counters |
| a **local variable** in your file | anything | **no** | caches, handles to timers |

Rule of thumb: if you can say how many states it has, use the meta; if it has contents, use block data; if it belongs to the
world as a whole, use storage. Anything that must come back after a restart must be in one of the first five.

### 4. Names and ids

* **Blocks and items have plain names** (`stone`, `amber_ore`): no `mod:` prefix. Pick a name unlikely to clash (the game
  already has `ruby`, `lava`...) or the second registration *updates* the first and prints "registered more than once".
* **Registry things have ids `mod:name`**: recipes, loot tables, tags' owners, effects, events you register, structures,
  biomes. The part before the colon must be your mod's folder name.
* `engine.get_block_id("nope")` returns **0**, not `nil`. In Lua `0` is true, so `if engine.get_block_id(x) then` is always
  true. Test `> 0`.

### 5. Time: ticks, seconds, and the clock

The world runs **20 ticks a second**. `events.on("update", function(e) ... end)` runs every tick with `e.dt` (seconds).
Do not count seconds yourself: use `clock.after(seconds, fn)` / `clock.every(seconds, fn)` (game time: it stops when the
world's tick clock is frozen) or `{ real = true }` for wall-clock time. Details: chapter N20.

Your callback has a **5 second watchdog** per call: a loop that runs longer is stopped with an error. Spread big work over
many ticks (a few thousand blocks per tick is fine).

### 6. The sandbox: what mods cannot do

Mods run in a sandbox so that a downloaded mod cannot harm a computer. There is **no `os`, no `io`, no `debug`**, and `load`
refuses remote text. You can still read your own mod's files (`dofile`, `engine.read_mod_file`), use JSON, fetch data from
approved sites (`remote.*`), and keep data with storage. For the time use `clock.*`.

### 7. Chunks: edits outside the loaded world

The world is made of chunks, and only the ones near players (and a spawn area) are loaded. `engine.set_block` far
from every player has nothing to change and does not do what you hope. If you must work somewhere nobody is, load it first
(structures and the world-edit commands do this for you) or do the work when a player arrives.

### 8. Updates: who gets told about a change

When a block changes, its **six neighbours** are told (`on_neighbor_change`, `on_state_change`), after the changes of this tick
are done, in a fixed order. The neighbours' neighbours are **not** told. If a machine needs to reach through a solid block, use
`engine.update_around(x, y, z, 2)`. A chain of changes that keeps triggering itself is cut off after 64 calls in one tick
(`engine.tick_info().throttled` tells you). Use `engine.without_updates` for bulk edits and `{ update = false }` for one.

### 9. Mobs freeze when nobody is near

Mobs (and projectiles, which are mobs) only run `on_step` while a player is within range, like Minecraft's unloaded chunks.
On a dedicated server with nobody online, the world is still. Tests that need moving mobs need a player.

### 10. Errors: what stops and what carries on

An error inside an event listener, a timer or a callback is **printed with the mod's name and the rest carries on**; it never
stops other mods. An error at the top level of `init.lua` stops *that file* (the mod is marked failed; others still load).
A mistyped id in `recipes.remove("typo")` does nothing and says nothing (the recipe might arrive later): use `/explain <id>`.

---

## N24. A complete mod from zero: amber_mod

This chapter builds a small but complete mod, one step at a time, and explains why each line is there. The finished mod is
`examples/amber_mod` (it loads without errors on a real server and its recipe, tag and block register; see "Checked" at the end).
Copy it into `mods/` to run it.

### Step 0: the folder

```
mods/amber_mod/
    mod.conf
    init.lua
```

```
title = Amber mod
description = A block, an item, a recipe, loot, a tag, an event, a timer and saved data.
version = 1.0.0
depends = base >= 1.0
```

`depends = base >= 1.0` means: load after the base mod, and refuse to load if base is older than 1.0. The folder name is your
mod's **namespace**: ids you register as `amber_mod:something` are yours.

### Step 1: a block

```lua
engine.register_block("amber_ore", 0.6, 0.2, 0.25, "stone", nil, {
    drops = "amber",
    light = 4,
})
```

`register_block(name, r, g, b, texture, overlay, properties)`:

* `name`: plain, **no prefix**. Pick one nobody has used (this game already has `ruby`, so the example uses amber).
* `r, g, b`: the colour (0 to 1) shown when there is no picture, and the tint of some effects.
* `texture`: the picture's name without `.png` (looked up in `textures/` of your mod, then the game's). `"stone"` reuses the stone picture.
* `overlay`: a second picture drawn on top (`nil` for none).
* `properties`: a table. `drops` (what breaking it gives), `light` (0 to 15), `model`, `rotation`, `walkable`, `cutout`, `in_creative`...
  The full list is in Part 3, chapter 3.

### Step 2: an item

```lua
engine.register_block("amber", 0.8, 0.1, 0.2, "amber", nil, { in_creative = true })
```

Items that are plain things you hold (a gem, a stick) are registered the same way. Tools, food and armour have their own
helpers (chapter 6 of Part 3, and `tools.register`).

### Step 3: a recipe

```lua
recipes.register_craft{ id = "amber_mod:amber_block", output = "amber_block",
                        recipe = { { "amber", "amber", "amber" }, { "amber", "amber", "amber" }, { "amber", "amber", "amber" } } }
recipes.register_craft{ id = "amber_mod:amber_from_block", type = "shapeless", output = "amber 9", recipe = { "amber_block" } }
```

Always give the recipe an `id`. It costs nothing, and it is how another mod can later change or remove your recipe
(`recipes.override("amber_mod:amber_block", { output = "amber_block 2" })`). Rows of names are the grid; `"#planks"` would
accept any block in the `planks` tag. See N5.

### Step 4: a tag

```lua
tags.add("gems", "amber")
```

A tag is a named set. Any mod can add to `gems` and any recipe can ask for `"#gems"`. Your amber now counts as a gem for every
mod that uses the tag. See N4.

### Step 5: loot

```lua
loot.add_entry("block:stone", { item = "amber", count = 1, chance = 0.002 })
```

Adds a rare extra drop to someone else's block without touching their files. `loot.set` replaces a whole table, `loot.remove_item`
takes an item out. See N6.

### Step 6: an event and saved data

```lua
local function count() return tonumber(engine.get_storage("amber_mod:found") or "0") or 0 end
events.on("block_broken", function(e)
    if e.block == "amber_ore" then engine.set_storage("amber_mod:found", tostring(count() + 1)) end
end)
```

* `events.on(name, fn)`: `fn` gets one table `e` with named fields (`e.block`, `e.x`, `e.y`, `e.z`, `e.player`). Any number of
  mods can listen to the same event; nobody has to chain anything. See N3.
* `engine.set_storage(key, text)` saves text with the world. **Values are text**: convert numbers with `tostring` / `tonumber`.
  Prefix the key with your mod's name so keys never clash.

### Step 7: a timer

```lua
clock.every(60, function() print(("[amber_mod] %d amber ore broken so far"):format(count())) end)
```

Every 60 game seconds. `clock.after(seconds, fn)` runs once. A repeating timer can stop itself by returning `false`. Timers are
**not saved**: they are started again every time the mod loads, which is exactly what this line does. See N20.

### Things to try next

* Make the ore generate underground: Part 2, recipe C2.
* Give amber a tool: Part 3 chapter 6, and `tools.register`.
* Make a rare mob drop it: `loot.add_entry("entity:creatures:pig", ...)` (see the loot guide).
* React to someone mining *fast*: keep a `clock.cooldown` per player in a table keyed by `e.player`.

### Checked

Loaded on the dedicated server with no error; afterwards `recipes.get("amber_mod:amber_block")` found the recipe,
`tags.has("gems", "amber")` was true and `amber_ore` had a block id. Not checked: breaking the ore by hand in a client, and
the 60 second message (the run was shorter than a minute).

---

## N25. Patterns and performance

Habits that keep a mod fast and easy to live with, with measured numbers from the stress pack (N19) on a dedicated server
(Linux, one run: treat them as orders of magnitude, not promises).

### What costs how much (measured)

| Work | Measured | So |
|---|---|---|
| place 2 112 blocks in one go (`engine.set_block`) | under 1 ms in the harness's clock resolution | block edits are cheap: batch them with `engine.without_updates` |
| 300 recipes registered | 2 ms | register as much as you like |
| 2 000 tag entries, then 20 000 lookups | 12 ms for the lookups | tag lookups are cheap, do not cache them |
| 5 000 loot rolls | 52 ms | about 10 microseconds a roll |
| 2 000 events with 50 listeners each | 34 ms | emit freely, but keep listeners short |
| 500 particle emits | 9 ms | fine; the limit is what the player's screen can show |
| 2 000 item-data writes | 57 ms | write when it changes, not every tick |
| 2 000 `biomes.pick` calls | about 625 ms | 0.3 ms each: **do not call it per block**; call it per column or per chunk |
| 100 mobs spawned | about 0 ms | spawning is cheap; their per-tick `on_step` is what costs |

The one hard limit: **a single callback may run at most about 5 seconds** before it is stopped.

### Pattern 1: bulk edits

```lua
engine.without_updates(function()
    for x = x0, x1 do for z = z0, z1 do engine.set_block(x, y, z, "stone") end end
end)
engine.update_around(x0, y, z0, 2)   -- tell the world once, where it matters
```

Inside `without_updates` nobody is told about each block. Without it, every block wakes six neighbours and then their listeners.

### Pattern 2: spread big work over ticks

```lua
local queue, i = build_a_list_of_jobs(), 1
clock.every_ticks(1, function()
    for _ = 1, 200 do
        local job = queue[i]; if not job then return false end    -- returning false ends the timer
        do_job(job); i = i + 1
    end
end)
```

200 jobs a tick is 4 000 a second and never trips the watchdog.

### Pattern 3: state in the right place

Pick from N23's table: the meta for a few levels, block data for contents, storage for world-wide numbers. The most common
mistake is keeping state in a Lua variable that is lost when the world reloads.

### Pattern 4: one listener per job, small and named

```lua
local function on_broken(e) ... end          -- a named function can be removed again and shows in error messages
events.on("block_broken", on_broken)
```

### Pattern 5: be a good neighbour

* Prefix your ids and storage keys with your mod name.
* Change other mods' things with `registry.override`, `recipes.override`, `loot.add_entry`, never by copying their file.
* Do your clean-up in `registry.on_mods_loaded` when you depend on what other mods registered.
* Do not call `print` every tick; the console is for things people need to read.

### Pattern 6: machines built from block updates

Use the block's neighbour callbacks (`on_neighbor_change`, `on_state_change`) to *notice*, `engine.schedule_tick` to *delay*, and
`engine.update_around` to *tell*. One pending tick per block; a tick is forgotten if the block is replaced. The circuits mod
(N18) is a full example: rules in a file with no engine calls (testable on a fake world), a thin adapter binding it to the engine.

### Pattern 7: test what you can without the engine

Keep rules in plain Lua tables and functions; test them with `lua mytest.lua`. Then test the binding on a real server with the
stress harness (`stress.test("mymod.thing", function(t) ... end)`, N19). Both kinds of test caught different mistakes in the
circuits mod.

---

## N26. Troubleshooting and FAQ

Every entry below is something that really went wrong while building BlockSmith's own mods and tests. Find the symptom, read the
cause, apply the fix.

### My mod does nothing

| Symptom | Cause | Fix |
|---|---|---|
| nothing printed, block missing | the mod is **off**: mods in `mods/` need switching on per world or per game | Mods screen, or the game's defaults; on a server check `disabled_mods` in `server.conf` |
| the console says `Failed to load mods/x/init.lua: ...` | a Lua error at the top of your file | read the line number in the message; the rest of the file did not run |
| it works after reopening the world, not after editing | Lua files are read when the world loads | reopen the world (server: type `reload`) |
| `attempt to index a nil value (global 'recipes')` | you used a library before it exists, or in a menu | libraries come from the base mod; add `depends = base`; menus do not have the game's Lua |
| `attempt to concatenate a nil value (global 'modPath')` | wrong name for your mod's folder variable | use `g_CurrentModPath` |

### Names and ids

| Symptom | Cause | Fix |
|---|---|---|
| `'x' is registered more than once - keeping id N and updating its settings` | the game or another mod already has a block with that name | choose another name (`amber`, not `ruby`) |
| `get_block_id` seems to always succeed | it returns **0** for an unknown name, and 0 is true in Lua | test `> 0` |
| a recipe/tag/loot table is silently not changed | a mistyped id does nothing (the target might arrive later) | `/explain <id>` shows who added or changed it |
| `set_block` put air where I wanted `glass` | this game has no block called `glass` | check the name with `engine.get_block_id(name) > 0` first |
| after `luanti.install()` a block has a different name | the Luanti layer drops the `mod:` prefix | use the plain name (`node`, not `mymod:node`) |

### Events and timing

| Symptom | Cause | Fix |
|---|---|---|
| `block_placed` never fires for my own `set_block` | it is for **players**; mods' edits fire nothing | `engine.set_block(x,y,z,name,{ emit = true })` |
| my timer stopped after a restart | timers are not saved | start it again in `init.lua` |
| `clock.after` never fires in a frozen world | game time stops with the tick clock | `{ real = true }` for wall-clock time |
| a time-limit error from the engine | one callback ran longer than about 5 s (a 20 000-call loop was enough) | spread the work: N25 pattern 2 |
| "the update limit was hit" (`tick_info().throttled`) | a feedback loop of block updates reached 64 calls in one tick | break the loop (a delay with `schedule_tick`), or bulk edit with `without_updates` |
| an error in my listener, but other mods still work | listeners are isolated on purpose | read the printed message; it names your mod |

### Blocks and the world

| Symptom | Cause | Fix |
|---|---|---|
| `set_block` far away does nothing | that chunk is not loaded (no player near; in the stress pack, rows placed in unloaded chunks never updated) | work near players, or do it when a player arrives |
| my machine does not wake the block 2 cells away | updates only reach the six neighbours | `engine.update_around(x, y, z, 2)` |
| a scheduled tick never ran | one pending tick per block; replaced blocks forget it | schedule again from the new block's callback |
| a block looks the same in every state | the picture is chosen by the block, not its meta | `model_by_meta` (N27), or one block per state |
| `set_block_data` seems to do nothing | the table must be `{ values = {...}, lists = {...} }`, not flat | `engine.set_block_data(x,y,z,{ values = { note = "hi" } })` |
| the block data vanished | block data goes with the block; replacing the block removes it | store what must survive in storage |
| a tall model block has a square outline | no `selection_box` and the model could not be measured | give `selection_box = { x0, y0, z0, x1, y1, z1 }` |

### Mobs and projectiles

| Symptom | Cause | Fix |
|---|---|---|
| mobs stand still on my server | nobody is within range; mobs freeze like unloaded chunks | join, or stand near them |
| a projectile flies through a mob | old versions measured to the mob's **feet** | current `projectiles` test the mob's hitbox; give your mob a real `hitbox` |
| `self.data` lost after a restart | it holds plain values only | no functions or mobs in it, store ids |

### Servers and clients

| Symptom | Cause | Fix |
|---|---|---|
| the menu shows no game-mode buttons | the menu runs before the game loads | declare `modes`, `default_mode`, `superflat` in `game.conf` |
| `engine.some_call` exists on a server but does nothing | the server answers unknown `engine.*` calls with a do-nothing function | use `rawget(engine, "name")` to test, or check the result |
| a mod works in singleplayer, not on a server | it used a client-only call, or relied on the player's own files | server mods only use server calls; ship pictures with the mod so players download them |

### The sandbox

| Symptom | Cause | Fix |
|---|---|---|
| `attempt to index a nil value (global 'os')` / `io` | mods have no `os`, `io`, `debug` | time with `clock.*`, save with storage and block data |
| `load` refuses my text | text from the network cannot be run | fetch **data** with `remote.fetch` (JSON) instead |

### Building the engine

| Symptom | Cause | Fix |
|---|---|---|
| MSVC `C2513` about `near` | `near` and `far` are macros in `windows.h` | rename the variable (`closeEnough`) |
| clang `LLVM ERROR: out of memory` compiling `main.cpp` | the compile needs about 1.5 GB (sol2 templates); OpenBSD's default per-process limit is 1.5 GB | `ulimit -d $(ulimit -Hd)`, or raise `datasize-cur` for your user in `/etc/login.conf`, then `make -j1` |

### Still stuck?

1. Run the stress pack (N19): `/stress`. A red test names the broken part.
2. Read the top comment of the library you use (chapter N28 has them all).
3. Write a 10-line mod that reproduces the problem and run it alone.

---

## N27. Models that change: model_by_meta and vertical facing

Until now a block had **one** model. A wire with 16 power levels needed 16 blocks, a repeater with 4 delays needed 4 more. A
block's meta (a number 0 to 255 that the world saves for every block) can now choose the model:

```lua
engine.register_model("plate", { textures = { a = "stone" }, elements = { { from = {0,0,0}, to = {16,1,16}, faces = ... } } })
engine.register_model("pole",  { ... })
engine.register_model("tower", { ... })

engine.register_block("shape_block", 0.5, 0.5, 0.5, "stone", nil, {
    model = "plate",                                    -- the default look (meta without an entry)
    model_by_meta = { [0] = "plate", [1] = "pole", [2] = "tower" },
    selection_box = { 0, 0, 0, 1, 1, 1 },               -- give it: the box is measured from ONE model otherwise
})

engine.set_meta(x, y, z, 2)        -- the block at x,y,z is now a tower, no new block, no name to repeat
```

Rules:

* `model_by_meta` maps a meta value to anything `model` accepts: a registered model name, a model file, or a model written out as a table.
* A meta with no entry uses `model`. If you give only `model_by_meta`, the first entry is the default.
* It is the **client's** drawing that uses it; the server never needs the pictures. Block definitions reach joining players
  as the same property table, so it should arrive with them (checked in singleplayer only, not over a network).
* Do **not** combine it with `rotation = "facing"` on the same block: facing uses the low two bits of the meta for the turn.
  Use one or the other, or store the turn somewhere else (block name or block data).
* Give a `selection_box` (what you aim at, and what the outline wraps). Without one, the engine measures the first model it draws.

Checked in the real client: a block with three entries drew a flat plate, a short pole and a tall tower with a cap for metas
0, 1 and 2 (screenshot). Not yet: the item in the hand and hotbar always uses the default model.

### Vertical facing

`rotation = "facing_all"` has always stored 6 directions in the meta: 0 north, 1 east, 2 south, 3 west, **4 up, 5 down**. The
model now tips to match (the front of the model, its north side in the file, points up or down), and the box you aim at is
turned with it. Pistons, observers, dispensers and anything else with a front can point up or down.

```lua
engine.register_block("my_dispenser", 0.5, 0.5, 0.5, "stone", nil, { model = "dispenser", rotation = "facing_all" })
```

Checked in the real client: arrows with metas 0 to 5 point in six different directions (screenshot). Not checked: how the engine
sets meta 4 and 5 when a player places the block looking steeply up or down (the placement code was not changed).

### Models that join their neighbours (fences, walls, panes, wires)

A block can draw an **arm** towards each side that has a neighbour it joins. You write two models: the centre and ONE arm, written
pointing **north** (-z). The engine draws the centre, then the arm towards every joined side, turned for east, south and west
(and tipped for up and down). Nothing is stored in the block: it is worked out every time the block is drawn, so placing or breaking
a neighbour changes it at once. Example mod: `examples/connecting_models/`.

```lua
engine.register_block("fence", 0.4, 1.0, 0.4, "planks.png", nil, {
    model = "fence_post",                      -- always drawn
    connect_model = "fence_arm",               -- one arm, pointing north; turned for the other sides
    connects_to = { "solid", "fence" },        -- what it joins
    joins = "fence",                           -- a label other blocks can list: a gate says connects_to = { "fence" }
    selection_box = { 0.3, 0, 0.3, 0.7, 1, 0.7 },
})
```

* `connects_to` is a list. Each entry is **a block name**, **`"solid"`** (any plain full opaque block), or **a label** that other blocks
  carry in `joins`. A block always joins its own kind.
* `connect_model` takes the same forms as `model`. When one arm model will not do (a wire that looks different going up),
  give each side its own: `connect_models = { north = "...", east = "...", south = "...", west = "...", up = "...", down = "..." }`;
  a side left out uses `connect_model`.
* The arms are only *drawn*. What you aim at and bump into is still the one `selection_box` (and `collision_box`): make it the post,
  or a box as wide as the arms reach.
* The hotbar, inventory and hand show the centre model only.
* Neighbours in chunks that are not loaded do not connect (an arm can appear a moment later at a chunk edge).
* It combines with `model_by_meta` (the centre follows the meta) but not with `rotation = "facing"` for the arms: arms turn to their side,
  not with the block.

Checked in the real client (singleplayer, screenshots): a row of five fences drew rails between the posts; a lone fence had
none; an L corner joined; a fence beside a stone block grew an arm towards it; breaking the middle fence of the row removed the rails
on both sides at once. Not checked: over a network (the definition travels as the same property table, so it should arrive),
a server that does not draw anything needs none of it; Windows and OpenBSD builds; arms tipped up and down only seen once (a
horizontal rail turned up looks odd: give `connect_models.up` / `.down` their own models).

### Small helpers that came with it

```lua
engine.set_meta(x, y, z, meta [, flags])     -- change only the meta; returns false on air
engine.update_around(x, y, z [, radius])      -- radius 1 = engine.update_neighbors; radius 2 also wakes the neighbours of solid neighbours
engine.set_block(x, y, z, name, { emit = true })   -- also fires "block_placed" (player = nil)
engine.set_block(x, y, z, name, { update = false }) -- silent (already existed)
```

### The centre can change with the joined sides (`connect_center_models`)
A pane needs a centre post that **leaves out the faces an arm covers** (Minecraft does the same), or the post shows as a pole inside the glass. Give one
centre model per combination of joined sides, keyed by a number: bit 1 = north, 2 = east, 4 = south, 8 = west.

```lua
connect_center_models = { [0] = "pane_post_0", [1] = "pane_post_1", ..., [15] = "pane_post_15" },   -- [0]: nothing joined
```
Missing entries use `model`. Only the four sides count (up / down do not). Used by the glass panes in `games/craft_and_ruin/mods/fences/init.lua`.

---

## N28. Library reference (generated from the source)

Every base library (`lualib/*.lua`) starts with a comment that lists its calls. This chapter is that comment, copied word for word by `docs/tools/gen_lib_reference.py`, so it cannot drift from the code. For the *why* and worked examples, read the chapter named in the contents; for every call of one library, read it here.


### `ambient_fx`

*ambient_fx.lua - effects that blocks make by themselves (a torch's flame and smoke, a lava pop, a smoking furnace),*

```text
shown to EVERY player: the one playing here, one who joined a server, or a LAN guest.

Why it exists. The engine's `particles.register_ambient` runs in the game of the player who looks at the block, and a
player who joined a server does not run the game's Lua, so nothing happened for them. `ambient_fx` runs where the game
rules run (a server, a host, singleplayer), finds the blocks around each player and starts a particle emitter for that
player. Only data goes over the network (a particle type's name and a position), and an emitter lasts until the player walks
away or the block goes, so a torch costs one message, not one per flame.

  ambient_fx.register("mymod:candle", {
      nodenames = { "candle", "candle_lit" },      -- block names ...
      match = "candle",                             -- ... and/or: every block whose name contains this text
      emitters = {                                  -- one or more particle emitters (the type is a particles.register name)
          { type = "mymod:candle_flame", offset = { 0.5, 0.6, 0.5 }, rate = 4 },     -- offset from the block's corner
          { type = "mymod:candle_smoke", offset = { 0.5, 0.8, 0.5 }, rate = 1 },
      },
      needs_air_above = false,                      -- only blocks with air on top (a lava surface, not deep lava)
      needs_air_below = false,                      -- only blocks with air underneath (leaves that can shed a leaf)
      when = function(x, y, z, name) return true end,  -- your own test, run on the server; false = no effect here
      skip_local = false,                           -- true: the player of THIS game already has these some other way
  })
  ambient_fx.list() / ambient_fx.get(id) / ambient_fx.override(id, { ... }) / ambient_fx.disable(id)     -- a registry
  ambient_fx.settings = { range = 15, interval = 1.0, max_per_player = 40 }

Emitter fields: type (required), offset (default the block's middle), rate (per second, default the type's), and any other
particles.add_emitter option (amount, color, near ...). Options you give win over the particle type.
A player in another dimension is handled in that dimension. The player of this game (singleplayer / host) gets the same
effects unless skip_local = true (Craft & Ruin's torches and lava keep the engine's richer local version).
Limits: at most `max_per_player` emitters per player at once (the nearest blocks win), a look around every `interval`
seconds, blocks within `range` (at most 15; it looks 10 blocks up and down). A joined player's game keeps at most 64 emitters from all mods together.
```

Source: `lualib/ambient_fx.lua`.


### `animsync`

*animsync.lua: sounds and effects that stay in step with an animated block picture.*

```text

  local animsync = require("animsync")
  animsync.frame("mymod:tv")                 --> frame (1..n), seconds until the next frame, frames, frame_time
  animsync.on_frame("mymod:tv", 1, fn)       -- fn(frame) each time the picture reaches frame 1 (nil = every frame)
  animsync.attach_sound("mymod:tv", { sound = "tv_static", frame = 1, radius = 20 })
      -- plays the sound at every placed TV near the player, each time the picture reaches `frame`

It follows the clock the pictures use (engine.get_animation_time), so a click on frame 3 happens when frame 3 is
drawn. A sound can't start in the middle: one that is as long as the whole animation starts with the next cycle.
Runs on any player's game (it uses render_hud, which also runs after joining a server).
```

Source: `lualib/animsync.lua`.


### `basic_mapgen`

*basic_mapgen.lua - the built-in "simple" terrain generator and its modding API.*

```text

WHAT IT IS FOR
  A game does not have to write a terrain generator. If it registers biomes (engine.register_biome) and has no
  generate_chunk function of its own, this file generates hills, oceans, a climate map and biome surfaces for it.
  A game that DOES define generate_chunk (like Craft & Ruin) keeps full control; this file stays out of the way.
  The world's chosen style ("v6", "v7", "superflat", set on the New World screen) can force this generator.

WHAT IT ADDS TO `engine` (all of it is called from a game's or mod's init.lua):
  engine.set_mapgen_style("v6" | "v7" | "superflat")  -- the game's preferred look; returns true, or false + why.
       A style the player saved with the world wins over the game's choice. "normal" means "no override".
  engine.set_superflat_layers({ {node="grass_block", depth=1}, {node="dirt", depth=2}, ... })  -- bottom to top, 1-16 layers
  engine.register_biome{ name=, node_top=, node_filler=, node_stone=, node_water=, depth_top=, depth_filler=,
                         heat_point=0..100, humidity_point=0..100, y_min=, y_max=, parameters={axis=range},
                         tags={...}, trees={...}, tree_chance=0.01 }
       The biome whose heat/humidity point is nearest to the spot's climate wins (see choose_biome).
       Registering the same name again replaces the biome. Returns true, or false + the reason.

HOW A COLUMN IS DECIDED (read in this order below)
  hash / value_noise  -> smooth pseudo-random numbers from the world seed (same seed, same world)
  surface_height(x,z) -> how high the ground is
  climate(x,z)        -> heat and humidity, 0..100
  choose_biome(x,z)   -> which registered biome fits that climate and height
  build_biome_generator -> fills a chunk: stone, filler, top block, water below sea level, trees

Everything is deterministic: never use math.random here, or a chunk would differ each time it is generated.
```

Source: `lualib/basic_mapgen.lua`.


### `biomes`

*biomes.lua - what biomes exist, where they like to be, and what they are called.*

```text

A game's terrain code decides which biome a place gets. This registry is the shared, DATA side of it, so other mods
(structures, mob spawns, plants, weather) can ask "what is this biome like?" without knowing the game's mapgen:

  biomes.register("mymod:cherry_grove", {
      title = "Cherry Grove",
      temperature = { 0.0, 0.5 },          -- climate, each -1..1 : a number (a point) or { min, max } (a range)
      humidity = { 0.1, 0.6 },
      continentalness = { 0.1, 1 },        -- sea (-1) .. inland (1)       (optional)
      erosion = { -1, 0.3 },               -- flat (-1) .. rugged (1)      (optional)
      y = { 55, 140 },                     -- heights it can occur at      (optional)
      tags = { "forest", "overworld" },    -- anything you like; "#forest" is how rules ask for it
      weight = 1,                          -- picks between biomes that fit equally well
      surface = { top = "grass", filler = "dirt", stone = "stone", depth = 3 },   -- optional: used by the simple mapgen
  })

  biomes.get(id)  biomes.list()  biomes.list({ tag = "forest" })  biomes.has_tag(id, "forest")  biomes.tags(id)
  biomes.matches(id, "plains") / biomes.matches(id, "#forest") / biomes.matches(id, { "plains", "#snowy" })
  biomes.pick({ temperature = 0.2, humidity = 0.4, continentalness = 0.5 }, { tag = "overworld" }) -> "mymod:cherry_grove"

Ids: a mod's own biomes are namespaced (`mymod:cherry_grove`). A game that already names biomes plainly ("plains",
"desert") may declare them under those names with biomes.declare (same fields) - no namespace needed.

A biome registered with a `surface` is also given to the engine's simple mapgen (engine.register_biome), with
heat_point / humidity_point worked out from its climate. Games with their own generate_chunk ignore that.
```

Source: `lualib/biomes.lua`.


### `breeding`

*breeding.lua - feed two animals and a baby appears; babies grow up.*

```text

  entities.register("mymod:cow", breeding.apply({
      hitbox = { 0.9, 1.4 }, model = "cow.geo.json", on_step = function(self, dt) ... end,   -- your mob, as always
  }, {
      food = { "wheat" },            -- items that put it "in love" (names or "#tag")
      baby = "mymod:cow",            -- what is born (default: the same kind, small)
      baby_scale = 0.5,              -- how small a baby looks
      love_time = 30,                -- seconds in love
      cooldown = 300,                -- seconds before it can breed again
      grow_time = 1200,              -- seconds until a baby is an adult
      on_baby = function(baby, parent_a, parent_b) end,
      on_love = function(self, player) end,       -- hearts, a sound...
  }))

It adds on_right_click and on_step to the mob (yours still run first). Use it from the game:
  breeding.consume = function(player, item) ... remove one `item` from that player's hand ... return true end
Without that, feeding does not use the item up (the game that owns inventories sets it).
State is in self.data (saved): data.love, data.cooldown, data.baby / data.age.
It needs entity_ext (the base mod loads it).
```

Source: `lualib/breeding.lua`.


### `chisel`

*chisel.lua - sub-block shapes: every block can be cut into an 8 x 8 x 8 grid of small cubes ("bits"), each one empty or made of*

```text
some material (another block). The base of mods like Chisel & Bits: a chisel removes bits, a "bit" item puts one back.

The engine draws, collides with and aims at the shape by itself (a block registered with pattern = "chisel"); this library is the
easy way to read and change it. It runs where the world runs (singleplayer, a host, a dedicated server): players' games get the
shape with the chunk, like a sign's text.

  local chisel = require("chisel")

  chisel.block                 the block name chiseled blocks have (default "chiseled", registered here; a game can change it BEFORE
                                this library registers it, see chisel.register_block)
  chisel.N = 8                 bits along each edge

  chisel.is_chiseled(x, y, z)                      -> bool
  chisel.can_chisel(name)                          -> bool   a plain full block (not a plant, fluid, door, sign...). chisel.disallow(name) /
                                                               chisel.allow(name) change the answer for one block.
  chisel.convert(x, y, z)                          -> bool   turn the full block there into a chiseled one (all bits its own material)

  chisel.get(x, y, z)                              -> shape or nil   the shape of a chiseled block
  chisel.shape_full(material)                      -> shape  a new shape: all bits that material
  chisel.shape_empty()                             -> shape
  chisel.set(x, y, z, shape [, opts])              -> bool   write a shape. Empty -> air; one material filling the whole cell -> that plain
                                                               block again; else a chiseled block. opts.keep = true: keep an empty one.

  shape:get(bx, by, bz)  -> material name or nil      bits are 0..7 on each axis (x east, y up, z south)
  shape:put(bx, by, bz, material | nil)               nil removes the bit. Out of range does nothing.
  shape:count() -> bits   shape:is_empty()   shape:is_full()   shape:materials() -> { name = bits }   shape:copy()
  shape:fill(x1, y1, z1, x2, y2, z2 [, material])    a box of bits (inclusive); no material = remove them

  chisel.remove_bit(x, y, z, bx, by, bz)           -> material name or nil   take one bit out (converts a plain block first)
  chisel.add_bit(x, y, z, bx, by, bz, material)    -> bool   put one bit in (the block must be chiseled, air, or the same material)
  chisel.bit_at(hit [, mode])                      -> x, y, z, bx, by, bz   the bit the player points at. `hit` is what
                                                               engine.get_pointed_block() / engine.raycast() gave (it has hx, hy, hz and nx, ny, nz).
                                                               mode "remove" (default): the bit that was hit. mode "add": the empty spot in front of it
                                                               (may be in the next block).
  chisel.cut(x, y, z, bx, by, bz [, size])         -> { material = bits }  remove a size x size x size brush (default 1) starting at that bit
  chisel.place(x, y, z, bx, by, bz, material [, size])  -> bits placed   the same, adding

Events (events.on): "chisel:changed" { x, y, z, bits }  after a change made through this library.
Limits: at most 12 different materials in one block (the shape is stored with the chunk: see api/ChiselShape.h).
```

Source: `lualib/chisel.lua`.


### `clock`

*clock.lua - the engine's own clock for mods: one place to ask "what time is it?", to time your own work,*

```text
and to run something later or on repeat. Every mod can use it (the base mod makes it the global `clock`).

Two kinds of time, and you choose:
  REAL time   seconds that pass on the wall, whatever the game does. Use it to measure speed (profiling, timeouts).
  GAME time   game ticks (20 a second). It follows the world: it stops when the tick clock is frozen
              (engine.tick_control{frozen=true}), runs faster or slower with the tick rate, and is what
              block updates and redstone-like machines use. Use it for gameplay (cooldowns, delays, cooking).

  clock.now()                 real seconds since the engine started (monotonic; says nothing about the date)
  clock.ms()                  the same in milliseconds
  clock.ticks()               game ticks so far (a whole number)         clock.tick_rate()   ticks per second (20)
  clock.game_seconds()        game ticks / 20
  clock.day() / clock.time_of_day() / clock.clock_text()   the sky's day number, 0..1 time of day, "07:30"
  clock.time(fn, ...)         run fn, return milliseconds, then fn's results
  local w = clock.stopwatch() w:elapsed() (seconds)  w:ms()  w:lap() (seconds since the last lap)  w:reset()
  clock.after(seconds, fn [, { real = true }])    run fn once later   -> handle
  clock.every(seconds, fn [, { real = true, first = seconds }])      -> handle   (fn returns false to stop)
  clock.after_ticks(n, fn)    clock.every_ticks(n, fn)   the same, counted in game ticks
  handle:cancel()   handle.active   handle:remaining()   (seconds)
  local cd = clock.cooldown(seconds [, { real = true }])  cd:ready()  cd:use() (true if it was ready)  cd:left()

Timers need the "update" event of the events library (every tick). A callback that errors is reported and
a repeating timer carries on. Timers are not saved: after a restart, start them again (mods usually do it on load).
```

Source: `lualib/clock.lua`.


### `containers`

*containers.lua - blocks that hold things: chests, furnaces, shelves, a mod's own storage.*

```text

  local containers = require("containers")
  containers.register("chest", { description = "Chest", texture = { top = "chest_top.png", sides = "chest_side.png" },
                                 lists = { main = 27 } })       -- a block with 27 slots in a list called "main"
  containers.install()                                          -- once: breaking drops the contents, placing sets it up

  local c = containers.at(x, y, z)          -- a handle on any block's data (the block need not be registered here)
  c:add("main", "cobble", 70)               -> how many did not fit (70 - 64 fit in one stack...)
  c:take("main", "cobble", 10)              -> how many were taken
  c:stack("main", 1)                        -> item, count, meta   (nil when the slot is empty)
  c:set_stack("main", 1, "iron", 3)         c:set_stack("main", 1)  empties it
  c:contents("main")                        -> { { item, count, meta, slot }, ... }
  c:count("main", "cobble")  c:is_empty("main")  c:size("main")  c:resize("main", 9)  c:clear()
  c:get("owner") / c:set("owner", "Gerold") / c:number("fuel", 0)    -- text values (numbers and booleans are saved as text)
  c:drop_all()                              -- everything on the ground (what breaking a chest does)

Data lives where the world is decided: singleplayer, a hosted game, the dedicated server (engine.get_block_data /
set_block_data). On a joined game the functions do nothing and return nil / false. The data is saved with the chunk and goes
when the block is replaced - set_block of another block. To swap a block for a variant AND keep the data (a lit furnace), use
containers.swap(x, y, z, "other_block").

Screens: the containers mod draws them (screen.lua). When a player right-clicks a container block it calls  containers.on_open(fn)  listeners:
  fn(x, y, z, block_name, player)   -> return true to say "I opened a screen"
so a UI mod can draw the slots. containers.default_open writes the contents in chat when nothing else answers.
```

Source: `lualib/containers.lua`.


### `crafts`

*crafts.lua: one list of every recipe in the game, whichever mod owns it.*

```text

  local crafts = require("crafts")
  crafts.list()                  -> every recipe:  { type, title, w, h, cells, output = { item, count }, note, stations }
  crafts.list("smelting")        -> only one kind ("crafting", "smelting", or a kind a mod made up)
  crafts.for_output("bread")     -> the recipes that make an item
  crafts.uses_of("wheat")        -> the recipes an item goes into
  crafts.add({ type = "brewing", title = "Brewing", cells = { "water_bottle", "nether_wart" }, w = 2, h = 1,
               output = { item = "potion", count = 1 }, note = "20 s" })
  crafts.add_source("mymod", function(emit) emit{ ... } end)    -- a mod that keeps its own recipe table
  crafts.remove_source("mymod");   crafts.refresh();   crafts.on_change(function() end)

A recipe's cells are the grid row by row (w * h names, nil or "" = empty). Nothing here crafts anything: it is the
read-only list that screens like JEI draw from. It reads the base recipes module (lualib/recipes.lua), which holds every
recipe: crafting grids, furnaces and any kind a mod made up.
```

Source: `lualib/crafts.lua`.


### `effects`

*effects.lua - status effects (speed, regeneration, poison, your own) for players.*

```text

An effect is a plain table. You register it once, then apply it to a player for some seconds:

  effects.register("mymod:glow", {
      title = "Glowing", color = { 1, 1, 0.4 }, icon = "glow.png",
      harmful = false,                          -- shown in red / cleared by "milk" style items
      stack = "stronger",                       -- what happens when it is applied again: see below
      modifiers = { speed = 0.2, jump = 0.1 },  -- per level: +20% walking speed, +10% jump height (see "Numbers")
      tick_every = 1,                           -- seconds between on_tick calls (omit for none)
      particle = "mymod:sparkle",               -- a registered particle type (particles.register) shown round the player while it lasts
      particle_every = 0.5,                     -- seconds between puffs (default 0.5)
      on_apply  = function(ctx) end,            -- it started (ctx.player, ctx.level, ctx.duration, ctx.data)
      on_tick   = function(ctx) end,            -- every tick_every seconds
      on_expire = function(ctx) end,            -- the time ran out
      on_remove = function(ctx) end,            -- taken away early (effects.remove / clear) - or after on_expire
  })

  effects.apply("Alex", "mymod:glow", { duration = 30, level = 2 })    -- level 1 is the default (shown as "II" for 2)
  effects.remove("Alex", "mymod:glow")        effects.clear("Alex")    effects.clear("Alex", { harmful = true })
  effects.has("Alex", "mymod:glow") -> level or nil     effects.remaining("Alex", "mymod:glow") -> seconds
  effects.get("Alex", id) -> { id, level, remaining, duration, source, data }     effects.list("Alex") -> { get-like tables }

The player is a name; leave it out (nil) in single player to mean "me".

Stacking (`stack` in the definition, or `stack = ...` in the apply call):
  "stronger" (default, like Minecraft) a higher level replaces; the same level keeps the longer time; a lower level is ignored
  "refresh"  the time starts over (the level is the higher one)
  "extend"   the times add up (the level is the higher one)
  "replace"  the new one always wins
  "none"     if it is already on, nothing happens

Numbers other mods can use:
  effects.value(player, "speed") -> 1.0 normally. Multiplies  (1 + modifiers.speed * level)  of every effect that has that key.
  `speed`, `jump` and `gravity` are special: the engine really moves the player that way (engine.set_player_physics),
  in single player, hosting and on a dedicated server alike. Any other key ("dig_speed", "luck", "reach") is yours to read
  with effects.value() - the engine does nothing with it.

Saving: a player's effects are saved with the world when they change and when they leave, and come back when they join.
Showing: effects.show_hud (true by default) puts a small "Effects" list on screen through the hud library when there is one.

Everything here is optional to the rest of the game: nothing needs the survival mod. Health effects (regeneration,
poison) use `effects.heal_fn` / `effects.damage_fn`, which default to the survival mod when it is installed.
```

Source: `lualib/effects.lua`.


### `entity_ext`

*entity_ext.lua - two small upgrades for every entity (mob), loaded by the base mod:*

```text

  self.data      a table that belongs to this one mob and is SAVED with the world (numbers, text, booleans, lists, tables).
                 No on_save / on_spawn needed:   self.data.owner = player;  self.data.tamed = true
  self:set_scale(0.5)        a smaller or bigger model (1 = as registered; the hitbox stays the same)
  self:set_rotation(pitch, roll)    tilt in degrees (an arrow in flight, a dead mob on its side)

Your own on_save / on_spawn keep working exactly as before: whatever on_save returns is still what on_spawn gets back.
(Scale, tilt and data are kept in front of it, in a small wrapper; worlds saved before this still load.)
Plain tables only in self.data: no functions, no entities (store ids).
```

Source: `lualib/entity_ext.lua`.


### `events`

*events.lua - one place to listen to what happens in the game.*

```text

  events.on("block_broken", function(e)
      print(e.player .. " broke " .. e.block .. " at " .. e.x .. "," .. e.y .. "," .. e.z)
  end)

That is all most mods need. Why use it instead of the old global hooks (function on_block_broken(...) end)?
Any number of mods can listen at once and nobody overwrites anybody; the names of the values are in the table (e.player,
e.block), so no counting arguments; and "before" events can say no.
The old global hooks keep working exactly as before: they are called first, then the listeners.

  events.on(name, fn [, options])   -> handle        listen. options: priority, once, always, name
  events.once(name, fn [, options]) -> handle        listen for the first one only
  events.off(handle)                                  stop listening (or events.off(name, fn))
  events.emit(name, fields)         -> e              make your own event happen (see "Your own events")
  events.register(name, { description=, fields={...}, mode= })   describe an event of yours (shows up in events.list)
  events.list([filter]) / events.describe(name) / events.handlers(name)     look at what exists

What a listener receives is ONE table, e:
  e.event        the event's name            e.<field>   the event's values (see events.describe or the guide)
  e:cancel(reason)    say no  (same as `return false` from your function)   - events that ask: before_block_edit, player_chat...
  e:handle()          "I took care of it" (same as `return true`)           - events like right_click_block, chat_command
  e.cancelled, e.handled, e.reason                  what happened so far
Listeners run in order: priority "first" ... "early", "normal" (the default), "late" ... "last"; then the order they were added.
Once somebody cancels or handles an event, the later listeners are skipped, unless they ask for options.always = true.
A listener that errors is reported (with the mod's name) and the rest carry on.
```

Source: `lualib/events.lua`.


### `furnaces`

*furnaces.lua - furnace definitions: what cooks into what, what burns, and furnace blocks that do it.*

```text

  local furnaces = require("furnaces")
  furnaces.register_recipe({ input = "iron_ore", output = "iron_ingot", time = 10 })      -- seconds to cook one
  furnaces.register_recipe({ input = "sand", output = "glass", count = 1, time = 8 })
  furnaces.register_fuel("coal", 80)                                                      -- seconds one item burns
  furnaces.register("furnace", {                                                          -- a furnace block (and "furnace_lit")
      description = "Furnace", texture = { top = "furnace_top.png", sides = "furnace_side.png" },
      lit_texture = { top = "furnace_top.png", sides = "furnace_side_on.png" },
      speed = 1,                -- how fast it cooks (2 = twice as fast)   fuel_efficiency = 1  (2 = fuel lasts twice as long)
      light = 13,               -- light while lit
  })
  furnaces.install()          -- (also containers.install(): once)

A furnace has three one-slot lists - "input", "fuel", "output" - in its block data (containers.lua), and these values:
  burn (seconds of fuel left), burn_total (what the current fuel gave), cook (seconds into the current item).
It works once a second while a player is near, like grass spreading: the world's ABM. furnaces.step(x, y, z, dt) does
one step by hand (tests, a faster furnace, a mod that cooks while nobody is near).

  furnaces.recipe_for(item) -> { output, count, time }      furnaces.fuel_time(item) -> seconds or 0
  furnaces.is_lit(x, y, z)  furnaces.progress(x, y, z) -> 0..1 (the arrow)  furnaces.burn_left(x, y, z) -> 0..1 (the flame)
  furnaces.on_smelt(fn)     fn(x, y, z, input_item, output_item, output_count) after each item is done
  furnaces.insert(x, y, z, list, item, count) -> leftover      furnaces.take_output(x, y, z) -> item, count
```

Source: `lualib/furnaces.lua`.


### `fxnet`

*fxnet.lua - how effects (particles, sounds) travel from a server mod to the players' games.*

```text
Used by particles_ext.lua and sounds.lua; mods rarely call it directly.

  fxnet.authority()                       -> true where the game rules run (a server, hosting, singleplayer)
  fxnet.recipients(to, pos, near, dim)    -> { player names }: to = "*" / a name / a list of names (nil = everyone);
                                             pos + near: only players within `near` blocks; dim: only that dimension
  fxnet.send(channel, names, message)     -> how many were sent to (message: a table of strings, numbers, booleans)
  fxnet.listen(channel, fn)               -> fn(message) runs in a player's game for each message from the server
  fxnet.clean_name(s)                     -> s if it is a safe picture / sound file name, else nil
  fxnet.num(v, lo, hi, default)           -> v as a finite number between lo and hi

Everything sent is data (text, numbers, booleans, tables of them); a server never sends code, and the receiving
game checks every field (numbers are clamped, names must look like file names).
```

Source: `lualib/fxnet.lua`.


### `itemdata`

*itemdata.lua - a name, a description, and your own numbers on one item (not on all items of that kind).*

```text

Every stack of items can carry a little text: its "data". The tools API already keeps wear, enchantments and your own
keys in it (tools.get_data / set_data, enchantments.apply). This library gives that text names:

  local meta = itemdata.new()                                   -- an empty data text
  meta = itemdata.with_name(meta, "Excalibur")                  -- shown instead of the item's own name
  meta = itemdata.with_lore(meta, { "Pulled from a stone.", "Once." })     -- extra grey lines under the name
  meta = itemdata.with(meta, "owner", "Alex")                    -- your own key (letters, digits, _ and .)
  itemdata.get(meta) -> { wear = 0, enchantments = { sharpness = 3 }, name = "Excalibur", lore = {...}, data = { owner = "Alex" } }

Or on a stack in the hotbar (nil = the selected slot):

  itemdata.set_name(slot, "Excalibur")     itemdata.name(slot)
  itemdata.set_lore(slot, { "line 1", "line 2" })     itemdata.lore(slot)
  itemdata.set(slot, "owner", "Alex")      itemdata.value(slot, "owner")

Stacking: two stacks of the same item join only when their data is the same, so a renamed sword never merges
with a plain one and 64 sealed bottles of the same potion still stack:

  itemdata.same(meta_a, meta_b) -> true / false           itemdata.stackable(name_a, meta_a, name_b, meta_b)
  itemdata.set_unstackable("mymod:sword")                  these items never stack with anything but have 1 per slot

Everything is saved with the world, travels when the item is dropped or put in a chest, and works without the survival
mod. If the survival mod IS there, name and lore show in its tooltip (itemdata.install_tooltip does that for you).
```

Source: `lualib/itemdata.lua`.


### `items`

*items.lua - items as data: what an item is, what it does when eaten or worn, and what its tooltip says.*

```text

Before: an item was a block with no shape (engine.register_block), and food, armour and tooltips were three separate calls of the
survival mod (survival.register_food / register_equipment / set_tooltip). Now one table says it all, and it sits in the registry
like everything else (kind "item"), so other mods can change or remove it with registry.override / disable and
registry.explain tells who did what.

  items.register("mymod:apple_pie", {
      description = "Apple Pie",
      texture = "apple_pie.png",                      -- makes the item (no texture: the item already exists, see items.set)
      food = { hunger = 8, saturation = 4.8 },        -- eat it with right click (hunger 2 = one drumstick)
      tooltip = { "Still warm.", { text = "Grandma's recipe", color = { 1, 0.8, 0.3 } } },     -- extra grey lines
      rarity = "uncommon",                            -- common | uncommon | rare | epic (the name's colour)
  })
  items.register("mymod:ruby_helmet", { texture = "ruby_helmet.png", equip = { slot = "head", armor = 3 } })
     equip.slot: head | chest | legs | feet | glove_left | glove_right | backpack | pet, or a list ({ "glove_left", "glove_right" }
     = fits either); equip.armor = armour points (a full bar shows 20)

  items.set("bread", { tooltip = { "Baked fresh." } })        data for an item that already exists (yours or another mod's)
  items.get(id) / items.has(id) / items.list() / items.food(id) / items.equip(id)
  registry.override("item", "mymod:apple_pie", { food = { hunger = 10 } })      another mod changes it;  items.disable(id) takes the data away

Where the data goes: eating and armour need a game that does something with them. In Craft & Ruin the survival mod does (food, armour
slots, tooltips); in a game without it the data just waits in the registry and mods can read it with items.get.
Errors name the mod and the field. Everything here also works on a dedicated server (nothing here draws).
```

Source: `lualib/items.lua`.


### `json`

*json.lua - reads and writes JSON (data only: it never runs anything).*

```text
  local json = require("json")
  local t, err = json.decode(text)     -- a table / string / number / boolean, or nil + why
  local s = json.encode(value [, true]) -- text (true: indented); tables with 1..n keys become lists
  json.null                             -- what a JSON null reads as (nil can't sit in a table)
Limits: 64 levels deep. Numbers are Lua numbers (whole numbers stay integers).
```

Source: `lualib/json.lua`.


### `layers`

*layers.lua - layered blocks (snow, and anything like it) for every mod.*

```text

  local layers = require("layers")
  layers.register("moss_carpet_thick", {
      description = "Thick Moss", texture = "textures/moss.png",
      max = 8,              -- how many layers fit in one block (1..16, default 8)
      soft = true,          -- you sink into the top layer, like Minecraft's snow (default); false = solid shape
      hardness = 0.1, tool = "shovel",
      drops = "moss_clump", -- item dropped PER LAYER (default: the block itself)
      support = "solid",    -- "solid" (default: needs a full block below), "any", or function(x, y, z, below) -> bool
      melt = { light = 12, interval = 8, chance = 4, to = "water" },  -- optional: block light that melts it
  })

Placing a layer on top of the same layer block adds one (the engine does that when you click the top of it),
breaking it gives back every layer. The functions below let a mod do the same by script:
  layers.is_layers(name)        layers.max(name)
  layers.get(x, y, z)           -> name, count          (nil when there are no layers there)
  layers.set(x, y, z, name, n)  n layers (0 = air, more than max = max)
  layers.add(x, y, z, name, n)  adds layers, returns the ones that did not fit; starts a new block from air
  layers.remove(x, y, z, n)     takes layers away (the block goes at 0), returns how many were taken
  layers.on_melt(fn)            fn(x, y, z, name, count_left) after a layer melted

The game mod wires two hooks so breaking returns all the layers (on a server the hook sees the layer count only
from can_edit_block):
  local prev_edit = can_edit_block
  function can_edit_block(...) local ok, why = layers.can_edit_block(...) if ok == false then return false, why end
      if prev_edit then return prev_edit(...) end end
  local prev_broken = on_block_broken
  function on_block_broken(...) layers.on_block_broken(...) if prev_broken then return prev_broken(...) end end
```

Source: `lualib/layers.lua`.


### `loot`

*loot.lua - what blocks, mobs and chests give you, in one place.*

```text

The short ways (these keep working exactly as before - nothing to migrate):

  engine.register_block("ruby_ore", ..., { drops = "ruby" })                                   -- one item
  entities.register("mymod:boar", { drops = { { "pork", 1, 3 }, { "leather", 0, 2 } } })       -- { item, fewest, most }

Little additions, still one line each:

  drops = { { "ruby", 1, 2 }, { "emerald", 1, 1, chance = 0.1 } }          -- a list; each line has its own chance
  drops = { { "ruby", 1, 1, tool = "pickaxe", min_level = 2 } }            -- only for a good enough tool
  drops = { { "ruby", 1, 3, bonus = { enchant = "fortune" } } }            -- more with fortune
  drops = { { "dirt", 1, 1, enchant = "silk_touch", drops_self = true } }  -- see "conditions" below

Changing what somebody else's block or mob drops, from any mod:

  loot.add_entry("block:iron_ore", { item = "mymod:nugget", count = { 1, 3 }, chance = 0.25 })
  loot.add_entry("entity:creatures:pig", { item = "mymod:bacon", chance = 0.5 })
  loot.remove_item("block:gravel", "flint")            -- (also "#tag")
  loot.set("block:stone", "cobble")                    -- replace the whole thing

Targets are "block:<name>", "entity:<name>" or the id of a table of your own ("mymod:chests/dungeon").

Full tables (Minecraft style: pools, weights, rolls) - for chests, fishing, anything:

  loot.register("mymod:chests/dungeon", {
      pools = {
          { rolls = { 2, 4 }, entries = {                       -- roll 2 to 4 times, each time pick ONE entry by weight
              { item = "bread", count = { 1, 3 }, weight = 10 },
              { item = "iron_ingot", count = { 1, 2 }, weight = 5 },
              { item = "diamond", weight = 1 },
              { empty = true, weight = 4 },                      -- nothing
          } },
          { entries = { { item = "torch", count = { 2, 6 } } } }, -- a second pool: always some torches
      },
  })
  local stacks = loot.roll("mymod:chests/dungeon", { luck = 1 })      -- { { item = "bread", count = 2 }, ... }

An entry: item = "name" | "#tag" (one random member) | loot = "other:table" (roll that table too) | empty = true
  count = 3 | { min, max }       weight = 1       chance = 0.5  or  { base = 0.05, per_level = 0.02, enchant = "looting" }
Conditions (all must hold):
  tool = "pickaxe" (tool type) | "iron_pickaxe" (that item) | "#tag"       not_tool = ...        min_level = 2 (tool level)
  enchant = "silk_touch" (or { "a", "b" }: any)   no_enchant = "silk_touch"         killer = "player"
  when = function(ctx) return true end        -- anything else you can think of
Bonus: bonus = { enchant = "fortune", per_level = 1 }   adds 0..level*per_level to the count.
A pool: rolls (number or { min, max }), bonus_rolls (per luck), mode = "pick" (default for full tables) or "each"
  (every entry on its own: the default for the short list form), chance, when, entries.

ctx (what the caller knows): tool, tool_type, tool_level, enchants = { name = level }, luck, killer_is_player, pos,
  random (a function returning 0..1; default math.random). The engine fills it in when a block is dug or a mob dies.

Files: loot.load_file("loot.json") with { "mymod:chests/dungeon": { "pools": [ ... ] }, "block:ruby_ore": [ ["ruby", 1, 2] ] }
Seeing: loot.describe("block:iron_ore") -> { { item, min, max, chance }... }      /explain block:iron_ore
Everything here is a registry kind ("loot"): registry.override / disable / explain work on tables.
```

Source: `lualib/loot.lua`.


### `navigation`

*navigation.lua - moving through air and water: the helpers the creatures mod grew, for every mod.*

```text

Walking mobs use the engine's path-finding (self:go_to). Things that fly (gravity = false) or swim need something simpler:
steer straight at a point, go round what is in the way, and (swimmers) never leave the water. Use them from your own on_step:

  on_step = function(self, dt)
      if nav.arrived(self, dt) then nav.wander_air(self, { range = 8, low = 1, high = 4 }) end   -- a new target now and then
      self:fly_to(self.nav.x, self.nav.y, self.nav.z, 2.2)
  end

Functions (also methods on every mob once this is loaded: self:fly_to(...) = nav.fly_to(self, ...)):
  nav.fly_to(self, x, y, z, speed) -> distance left      turns to face the way it goes; goes up and round a solid block ahead
  nav.swim_to(self, x, y, z, speed) -> distance left, ok  ok = false when the next step would leave the water (it stops there)
  nav.pick_air(self, o) -> x, y, z      a point within o.range (8) horizontally, o.low..o.high (1..4) blocks above the ground there;
                                         o.home = {x, y, z} picks around that instead (a bee's hive)
  nav.pick_water(self, o) -> x, y, z | nil   a point of water within o.range (8) that is at least o.min_depth (1) deep; nil if none found
  nav.wander_air(self, o) / nav.wander_water(self, o)   pick_* and keep it in self.nav = { x, y, z, timer }; true if a target was set
  nav.arrived(self, dt, o) -> true when it is time for a new target: it got there (within o.reach, 0.3), or o.retarget (3) seconds passed
  nav.is_water(x, y, z)   nav.is_solid(x, y, z)   nav.ground_below(x, y, z, max)    (water = o.fluids, default water and flowing_water)

Plain Lua over engine.get_block_name / engine.is_opaque; works on a server and in singleplayer. Tested in tests/navigation_test.lua.
```

Source: `lualib/navigation.lua`.


### `particles_ext`

*particles_ext.lua - named particle types, and particles from the server.*

```text

The engine already draws particles in each player's game (particles.spawn / add_spawner, see the modding guide). This adds:

  particles.register("mymod:sparkle", { texture = "sparkle.png", life = 0.8, size = 0.15, gravity = -1, glow = true, amount = 4 })
  particles.register_json("particles/sparkle.json" [, "mymod:sparkle"])   -- the same table as JSON ("name" inside names it)
  particles.get(id) / has(id) / list() / override(id, changes)              -- a registry like every other (docs: registry.lua)

  particles.emit("mymod:sparkle", { pos = {x, y, z} })                      -- shows them to the players near pos (64 blocks)
  particles.emit(id, { pos = ..., to = "Alex", near = 32, amount = 10, color = "#ff0000", dimension = "overworld" })
  particles.add_emitter(id, { pos = ..., rate = 20, time = 5, near = 48 }) -> an id;   particles.remove_emitter(id)
  particles.spawn("mymod:sparkle", { pos = ... })                           -- in a player's own game: the named type, there only

emit / add_emitter work anywhere: on a server, hosting or in singleplayer they send the particles to the players' games (where
they're drawn); in a client mod they just draw them here. A type is the same fields as particles.spawn takes (pos, velocity,
gravity, drag, life, size, size_end, color, color_end, texture or { frames... }, block, glow, collide, bounce, amount, spread,
velocity_spread; for emitters also rate, time, follow_player). Options you pass override the type's fields.
```

Source: `lualib/particles_ext.lua`.


### `physics`

*physics.lua: free physical bodies for mods (thrown props, rolling barrels, falling debris, bouncing balls...).*

```text

A body is a box with a position, a velocity and some material numbers. The engine moves it through the real
blocks (slabs, stairs, doors and water included - the same collision the mobs and the player use). It is plain
data: draw it with an entity (`entity = id` keeps one in step), particles, or nothing at all (a trigger).

  physics.move(pos, size, delta [, opts])      one-off: move a box through the blocks, no body kept
  physics.body.create{ ... } -> body           a body that moves by itself (see below)
  physics.body.get(id)  .list([filter])  .remove(id)  .count()
  body:set_velocity(x,y,z)  body:add_velocity(x,y,z)  body:set_pos(x,y,z)  body:get_pos()  body:wake()  body:remove()

Definition fields (all optional except pos):
  pos = {x,y,z}  (feet, middle of the box)     size = {w, h} or one number (a cube)       dimension = "overworld"
  velocity = {x,y,z}      gravity = 24 (blocks/s^2; 0 floats; negative rises)      drag = 0.1 (air, per second)
  friction = 8 (on the ground, per second)     bounce = 0 (0 dead .. 1 perfect)      step_height = 0 (ledge it climbs)
  buoyancy = 0 (>0 floats in fluid: 1 = floats up, 0.5 = sinks slowly)     fluid_drag = 3
  lifetime = seconds (removed after; nil = forever)    entity = id (an entity that follows the body)
  data = {}  (yours)
  on_step(body, dt)  on_hit(body, axis, speed)  on_land(body, speed)  on_sleep(body)  on_remove(body, reason)
      axis is "x", "y" or "z"; speed is how fast it was going into the wall (before bouncing).

Bodies hitting bodies (off by default - it costs a little):
  collide = true      this body bumps into other bodies that also have collide = true (same dimension)
  mass = 1            heavier bodies push lighter ones; a 10-mass crate barely notices a 1-mass ball
  on_collide(body, other, speed)   speed = how fast they were closing; either body may be the one that gets it
  Bounciness between two bodies is the average of their two `bounce` values.

Rotation (degrees; yaw 0 faces +x, like entities). The numbers are kept on the body and pushed to its entity:
  yaw, pitch, roll = 0     spin = {pitch, yaw, roll} degrees per second      spin_drag = 1 (spin lost per second)
  align = "velocity"       the body points along where it is going (arrows, darts, bullets)
  rolling = true           on the ground it turns around as it moves (balls, barrels): `radius` = size/2 by default
  body:set_rotation(pitch, yaw, roll)  body:get_rotation()  body:set_spin(pitch, yaw, roll)
  body:set_saved(true|false)   switch saving on or off for a spawned body (an arrow is only worth saving once it sticks)
  body:freeze() / body:unfreeze() / body.frozen   a frozen body is pinned in place (an arrow stuck in a wall): it costs nothing,
      gravity and floors no longer matter, other bodies bounce off it; on_step is not called. It is saved as frozen.

Bodies that are kept in the world save (so they are still there after a restart):
  physics.body.register("mymod:crate", { size = 0.8, mass = 4, collide = true, data = {...}, on_hit = ... })
  local b = physics.body.spawn("mymod:crate", { pos = {x, y, z}, velocity = {...} })     -- saved = true unless you say no
  physics.body.get(id) / list() as before. A registered type's functions are looked up by name when the world
  loads, so the saved copy gets its callbacks back; `data` must be plain (numbers, strings, booleans, lists, tables).
  Saved bodies are written every 10 seconds and when they stop moving, and read when the first update runs.
  Bodies from physics.body.create{...} are NOT saved (a function cannot be written to disk).

Bodies run where the game rules run (a server, hosting, singleplayer); in a joined player's game nothing moves.
A body that rests on the ground stops costing anything (it "sleeps") until something moves it or the floor changes.
Limits: 500 bodies at once (200 of them can collide); a step is at most 0.05 s.
```

Source: `lualib/physics.lua`.


### `players`

*players.lua - player objects: one handle per player, instead of passing names around.*

```text

  local players = require("players")           (the base mod also puts it in the global `players`)
  local p = players.get("Gerold")              -- nil when nobody has that name online
  p.name                                       -- "Gerold"
  p:pos() -> x, y, z      p:position() -> { x=, y=, z= }      p:look() -> { x=, y=, z= } (where the head points)
  p:dimension()   p:mode() ("survival"/"creative"/...)   p:is_operator()   p:is_online()
  p:message("text")       p:kick("why")          p:teleport(x, y, z)
  players.list() -> every online player object          players.names() -> { "Gerold", ... }
  players.each(function(p) ... end)

In events the object is e.who:   events.on("block_broken", function(e) e.who:message("you broke " .. e.block) end)
(e.player stays the plain name, as before). Handles are cheap and always ask the engine, so they never go stale: p:pos() is
where the player is NOW. On a joined game (no server API) get/list return nil/{} - the server is the one that knows its players.

Everything comes from the server API (engine.get_online_players, get_player_info, message_player, kick_player...); a function the
engine lacks returns nil instead of failing.
```

Source: `lualib/players.lua`.


### `projectiles`

*projectiles.lua - arrows, fireballs, snowballs: an entity that flies, hits something, and says so.*

```text

  projectiles.register("mymod:arrow", {
      model = "arrow.geo.json", texture = "arrow.png",       -- anything entities.register takes (looks, hitbox)
      speed = 30,           -- blocks per second when shot
      gravity = 12,         -- blocks/s/s pulling it down (0 = flies straight)
      damage = 4,           -- hurts what it hits (mobs and players); fireballs: 0 and do it yourself
      lifetime = 20,        -- seconds before it disappears
      radius = 0.35,        -- how close to a mob it must get to hit
      on_hit_entity = function(self, target, info) end,   -- target is a mob (self-table); return false to fly on
      on_hit_player = function(self, name, info) end,
      on_hit_block  = function(self, pos, info) end,      -- pos = the block hit; default: it stops and disappears
  })
  local arrow = projectiles.shoot("mymod:arrow", { x, y, z }, { dx, dy, dz }, { owner = "bob", speed = 40, damage = 6 })

`info` has: pos (where it is), owner, damage, speed, block (name, for blocks).
self.owner is the name of whoever shot it (a player's name, or a mob's id as a number); it never hits its owner.
It turns to face where it flies (self:set_yaw / set_rotation), so it needs no animation.
Works wherever mobs run: singleplayer, a hosted game and the dedicated server.
```

Source: `lualib/projectiles.lua`.


### `pvp`

*pvp.lua: the rules for players hitting players, in Lua. The ENGINE only does the hit detection and the checks (they*

```text
are in the same dimension, within reach, not faster than engine.set_pvp{ min_interval }) and then calls your
on_player_hit(attacker, victim, info). What happens next is up to the game; this library is a ready-made answer
(Minecraft-like) that a game can use as it is, or change piece by piece, or replace.

  local pvp = require("pvp")
  pvp.install()                                       -- defines on_player_hit (chained) with the rules below

  pvp.enabled = true                                  -- false: nobody can hurt anybody
  pvp.damage = 1                                      -- a hit with an empty hand or an item with no value of its own
  pvp.set_damage("sword_iron", 6)                     -- damage of a held item (or pvp.set_damage{ sword_iron = 6, ... })
  pvp.knockback = 5                                   -- how hard they are pushed away (0 = not at all)
  pvp.protect_creative = true                         -- hitting a player in creative mode does nothing
  pvp.filter(function(attacker, victim, info) return false end)     -- veto: return false (or false, "why") to cancel
  pvp.modify(function(hit, attacker, victim, info) hit.damage = hit.damage * 2 end)    -- change damage / knockback / reason
  pvp.on_hurt(function(attacker, victim, hit) ... end)             -- after the damage was dealt (kill feed, scores...)
  pvp.hit(attacker, victim, item)                     -- do the whole thing by hand (a mod's own weapon, a ranged hit)

info (what the engine gives on_player_hit): item, distance, dimension, attacker_pos {x,y,z}, victim_pos {x,y,z}.
```

Source: `lualib/pvp.lua`.


### `recipes`

*recipes.lua - every recipe of the game, in one place, independent of any crafting screen.*

```text

This module only KNOWS recipes. A crafting screen (the survival mod's, or one of your own) asks it what a grid makes.
Any mod can add recipes whether or not a survival mod is installed.

Registering - the Luanti way (an id is made for you):

  recipes.register_craft{ output = "planks 4", recipe = { { "log" } } }                       -- shaped (rows of names)
  recipes.register_craft{ output = "stick 4", recipe = { { "planks" }, { "planks" } } }
  recipes.register_craft{ type = "shapeless", output = "dye_red", recipe = { "poppy" } }
  recipes.register_craft{ type = "cooking", output = "iron_ingot", recipe = "iron_ore", cooktime = 10 }   -- furnace
  recipes.register_craft{ type = "fuel", recipe = "coal", burntime = 80 }
  recipes.register_craft{ output = "bucket", recipe = { {"iron", "", "iron"}, {"", "iron", ""} },
                          replacements = { { "bucket_water", "bucket" } } }                     -- what stays behind
  recipes.register_craft{ output = "chest", recipe = ..., station = "workbench" }              -- only at a workbench
  output = "name N" or output = "name", count = N.   Names can be an item, "#tag", or "group:name".

With an id (so it can be found, replaced or removed - the Minecraft way):

  recipes.register("mymod:ruby_pickaxe", {
      type = "shaped",
      pattern = { "rrr", " s ", " s " },  key = { r = "ruby", s = "stick" },                  -- letters stand for items
      output = { item = "ruby_pickaxe", count = 1 },
  })
  recipes.register("mymod:torch", { type = "shapeless", ingredients = { "coal", "stick" }, output = "torch 4" })

Taking recipes away or changing them:

  recipes.remove("mymod:ruby_pickaxe")          -- by id (it stays in explain, marked removed)
  recipes.remove_output("tnt")                  -- every recipe that makes tnt, from anything registered before
  recipes.override("base:bread", { output = "bread 2" })       -- change fields of one recipe
  recipes.get(id)  recipes.list{ type = "shaped", output = "planks" }  recipes.for_output("planks")  recipes.uses_of("log")

For a crafting screen:

  local r = recipes.match{ w = 3, h = 3, cells = { "log", "", "", ... }, station = "workbench" }
  -- r = { id, output = { item, count }, replacements = { [item] = what_it_leaves } }  or nil
  local plan = recipes.craft{ w = 2, h = 2, cells = ..., station = nil }
  -- plan = { recipe, output = { item, count }, take = { cell numbers, one of each }, give = { { item, count } ... } }
  recipes.cooking_for("iron_ore") -> { output = { item, count }, time }      recipes.fuel_time("coal") -> seconds (0 if not fuel)

As data: recipes.load_file("recipes.json") with { "mymod:id": { ...same fields... }, ... }  (or a list of them)

New kinds of recipe (a brewing stand, an anvil): recipes.register_type("brewing", { title = "Brewing" }) and then
recipes.register("mymod:x", { type = "brewing", ... any fields ..., output = "potion" }); your machine finds them with
recipes.list{ type = "brewing" }. Crafting grids, cooking and fuel are built in.
```

Source: `lualib/recipes.lua`.


### `registry`

*registry.lua - one way to register, find and list anything a mod adds.*

```text

  local items = registry.kind("example:item")        -- a registry for one kind of thing (made once, shared by every mod)
  items.register("mymod:ruby", { title = "Ruby" })    -- add: ids are  namespace:name , the namespace is your mod's name
  items.get("mymod:ruby")       -> a COPY of the definition (change things with override, not by editing the copy)
  items.has(id)   items.count()   items.list()   items.list({ owner = "mymod" })   items.list(function(id, def) return ... end)
  items.on_register(function(id, def, info) end)     -- called for every thing registered now and later
  items.owner(id)               -> { owner = "mymod", layer = "mod", source = "mymod/init.lua:12", order = 7 }
  items.alias("mymod:old_name", "mymod:ruby")         -- the old id keeps working

Who is registering is worked out for you: the mod whose file is running. Every entry remembers its mod, its
layer (base, game or mod) and the file:line of the register call, so a mistake or a clash names the culprit.

Rules
  * New kinds are strict: `ruby` is refused, `mymod:ruby` is accepted (the error suggests the fix).
  * Kinds the engine already had (blocks, items, entities) are "legacy": plain names like `log_oak` still work.
  * Registering an id twice is an error naming both mods; pass { override = true } to replace on purpose.
  * A mod's own namespace is its folder name. Registering under someone else's namespace prints a warning once.

The `mods` table answers "what is installed":
  mods.list()  mods.get("farming")  mods.loaded("farming")  mods.version("base")  mods.current()
  mods.check("base >= 1.2")  -> true / false      (the same version tests mod.conf's `depends` understands)

Moments
  registry.on_mods_loaded(fn)   fn() runs once, after EVERY mod has run. Use it to change things registered by mods
                                that load after yours (a global mod loads before the game's mods).
  registry.loading()            true until that moment
  registry.deprecated("old_call", "new_call")   prints "mod X (file:line) uses old_call, use new_call" once per place

The base API's own version is registry.version. mods/base/mod.conf carries the same number.
```

Source: `lualib/registry.lua`.


### `riding`

*riding.lua - sit on a mob and steer it: singleplayer, hosting, and joined players on a dedicated server or LAN host.*

```text

  entities.register("mymod:horse", riding.apply({
      hitbox = { 1.3, 1.9 }, model = "horse.geo.json",
      -- your own on_step, on_right_click, on_death keep working
  }, { seat_height = 1.3, speed = 6.5, sprint_speed = 11, jump = 9, can_ride = function(self, player, held) return held == "" end }))

  Right-click mounts. W/S forward/back, A/D sidestep, the mouse steers, Ctrl gallops, Space jumps, Shift gets off.
  riding.mount(self, player)  riding.dismount(self)  riding.rider(self) -> player name or nil
  Mods can listen: events.on("mymod:mounted", ...) is emitted as events.emit("riding:mount" / "riding:dismount", { mob = self, player = name }).

A saddle (optional): riding.apply(def, { saddle = "mymod:saddle" }) - the mob can only be ridden once saddled.
  Right-click with the saddle item in hand to put it on (one is used up), right-click with an empty hand to get on.
  riding.saddled(self) -> true/false    riding.set_saddle(self, true|false)  (false drops the saddle item if `drop_saddle` isn't false)
  saddle_model / saddle_texture (optional): the look the mob gets while saddled (self:set_model); saddled mobs keep it after a reload.
  events: "riding:saddle" { mob, player, on = true|false }

While you ride, your own movement is switched off (engine.set_player_physics with speed, jump and gravity 0), your keys still reach
the engine / server (engine.player_input) and steer the mob, and the mob puts you at its seat every step (engine.teleport_player).
A mob with the saddle rule: can_ride(self, player, held) -> true/false (default: empty hand).
```

Source: `lualib/riding.lua`.


### `setblock`

*setblock.lua - a flag on engine.set_block and engine.set_block_meta: change a block WITHOUT telling the neighbours.*

```text

  engine.set_block(x, y, z, "stone", { update = false })              nobody is notified (no on_neighbor_change / events)
  engine.set_block_meta(x, y, z, "lever", 1, { update = false })
  engine.set_block(x, y, z, "stone", { update = true })               the default: same as leaving the flag out

It is the one-call form of engine.without_updates(function() ... end), which stays the way to do many edits at once:
  engine.without_updates(function() for x = 1, 100 do engine.set_block(x, 5, 5, "stone") end end)
The flag only silences the block update queue (neighbour callbacks, on_state_change, the block_changed event); the world still
lights, meshes and saves the change. Where the engine has no update queue (the world generators' own Lua states) the flag is ignored.
```

Source: `lualib/setblock.lua`.


### `sounds`

*sounds.lua - named sound events: one name, several recordings, a little variety, played for the players who should hear it.*

```text

The engine already plays sound files (sound.play, per-block dig/step sounds). This adds names for them:

  sounds.register("mymod:coin", {
      files = { "coin1", "coin2", "coin3" },     -- one is picked each time (or  file = "coin" )
      gain = 1, pitch = { 0.95, 1.05 },          -- a number, or { min, max } picked each time
      group = "effects",                         -- master / music / effects / ambient / ui (the player's volume sliders)
      max_distance = 24,                         -- how far it carries
      subtitle = "Coin chimes",                  -- shown to players who turn subtitles on
  })
  sounds.register_json("sounds/coin.json" [, "mymod:coin"])     -- the same table as JSON ("name" inside names it)
  sounds.get / has / list / override                              -- a registry like every other

  sounds.play("mymod:coin", { pos = { x, y, z } })               -- the players within hearing distance hear it
  sounds.play(id, { pos = ..., to = "Alex", gain = 0.5, pitch = 1.2, near = 40, dimension = "overworld" })
  sounds.play(id)                                                 -- no pos: heard everywhere by `to` (default everyone)

Works anywhere: on a server, hosting or in singleplayer it sends the sound to the players' games (each one plays it with the
volume settings they chose); in a client mod it just plays it here. Replace a game's sounds by overriding the event:
  sounds.override("mymod:coin", { files = { "my_own_coin" } })
Subtitles: sounds.subtitles = true in a player's game (or sounds.set_subtitles(true)) lists what they're hearing, like captions.
sounds.on_played(function(id, info) end) runs in a player's game for each sound that plays there (info: file, pos, subtitle).
```

Source: `lualib/sounds.lua`.


### `structures`

*structures.lua - buildings, ruins and villages: drawn as text or JSON, placed by hand or by the world generator.*

```text

A STRUCTURE is a template (the blocks) plus rules (where it may appear):

  structures.register("mymod:hut", {
      template = {
          palette = { ["#"] = "planks", ["."] = "air", ["g"] = "glass", ["D"] = { "door_s", "door_w", "door_n", "door_e" } },
          layers = {                      -- from the floor up; each layer is rows (north to south) of characters (west to east)
              { "#####", "#####", "#####" },                    -- layer 1: the floor
              { "#####", "#...D", "#####" },                    -- layer 2: walls
              { "#ggg#", "#...#", "#ggg#" },
              { "#####", "#####", "#####" },                    -- roof
          },
      },
      -- or:  file = "structures/hut.json"   (the same table as JSON, path inside your mod)
      generate = {                        -- leave this out for a structure you only place by hand
          biomes = { "plains", "#forest" },  -- names or #tags (see biomes.lua); nil = anywhere
          spacing = 96,                   -- one chance in every 96 x 96 block square...
          separation = 24,                -- ...never nearer than 24 blocks to the next square's
          chance = 0.5,                   -- ...and only half the squares get one
          rotate = true,                  -- random turn (4 ways);  mirror = true also flips left-right
          max_slope = 3,                  -- how uneven the ground may be under it (blocks)
          foundation = "cobble",          -- what fills the gap under it on a slope
          ground = "surface",             -- "surface" (default), or "underground" with y = { 10, 40 }
      },
  })

Characters: a palette entry is a block name, "air" (clears), a list of FOUR names (one per turn: north/east/south/west
facing blocks, so doors and stairs follow the building), or "@kind" (a spawn marker, see "Spawns"). A character that is not
in the palette (use a space) leaves whatever was there.  The template faces +z (south) with its front, turn 0.

By hand, in a running world:

  structures.place("mymod:hut", x, y, z, { rotation = 1, mirror = false })    -- (x, y, z) = the corner, y = the floor layer
  structures.size("mymod:hut") -> w, h, d          structures.blocks("mymod:hut") -> list of { x, y, z, name }

Villages (many buildings round a centre, paths between them):

  structures.register_village("mymod:village", {
      center = "mymod:well",                                 -- a structure id
      buildings = { { "mymod:house", 6 }, { "mymod:farm", 3 }, { "mymod:hut", 2 } },     -- { id, weight }
      count = { 5, 10 },  radius = 36,  path = "gravel",
      generate = { biomes = { "plains", "savanna", "desert" }, spacing = 320, separation = 160, chance = 0.6 },
      styles = { { biomes = { "desert" }, swap = { planks = "sandstone", log_oak = "sandstone" } } },   -- other looks, by biome
  })

In the world generator (once, at the end of your generate_chunk):

  structures.generate(chunk, chunk_x, chunk_z, { seed = world_seed, height = get_surface_height, biome = get_biome })

A chunk builds the parts of every nearby structure that fall inside it, from the same dice, so a house on a chunk border is
whole and nothing is cut off. The same structure always appears in the same place for a seed.

Finding them:  structures.find("mymod:village", x, z [, radius]) -> { x, z, rotation } or nil     (what /locate uses)

Chests: "@loot:chest/village" in the palette puts a container block there (structures.loot_container, default "chest") and fills it from
the loot table "chest/village" (loot.lua) the first time the area is loaded near a player - so every chest differs.

Spawns: a "@kind" in a template places a marker block; the first time the area is loaded near a player the marker turns
into air and structures.on_marker(kind, function(x, y, z) ... end) runs (spawn villagers, fill a chest...).
```

Source: `lualib/structures.lua`.


### `tags`

*tags.lua - named sets of things: "every log", "every pickaxe", "every flower".*

```text

Written to feel like Luanti's groups, because it is built on them:

  groups = { wood = 1 }                       -- on a block, as always: the block is now in #wood
  tags = { "logs", "flammable_things" }       -- the same, spelled as a list (blocks and mobs)
  "group:wood"  and  "#wood"                  -- mean the same thing wherever a name is asked for

The calls (short on purpose):
  tags.add("gems", "ruby", "sapphire")        -- put things in a tag (made if new). Also tags.add("gems", { "ruby", "sapphire" })
  tags.remove("gems", "sapphire")
  tags.has("gems", "ruby")  -> true           -- also tags.has("#gems", "ruby"), tags.has("group:gems", "ruby")
  tags.list("gems")         -> { "ruby" }     -- everything in it, sorted
  tags.of("ruby")           -> { "gems" }     -- every tag a thing is in
  tags.matches("ruby", "#gems")               -- a recipe-style test: "#name", "group:name" or a plain item name
  tags.expand("#gems")      -> { "ruby" }
  tags.names()

A tag can hold other tags, patterns and ids that do not exist (yet):
  tags.add("fuel", "#logs", "#planks", "coal", "charcoal_*")        -- "#x" = everything in tag x, "word*" = every id that starts so
Nothing has to be installed or loaded first: a tag is worked out when you ask, so mods can add to each other's tags in any order.

Changing a tag you do not own is the same call - add or remove. Nobody has to replace the whole list:
  tags.add("logs", "mymod:ebony_log")            -- from your mod, any time (also in your init.lua before the game loads)

As data (no code), a file like tags.json next to your init.lua:
  { "gems":  { "values": [ "ruby", "sapphire" ] },
    "fuel":  { "values": [ "#logs", "coal" ], "title": "Fuel", "description": "Burns in a furnace" } }
  tags.load_file("tags.json")

Built in: #tools (every tool), #tool/pickaxe, #tool/axe ... (by tool type).
Who put something in a tag: tags.explain("logs") (data) / tags.explain_text("logs") (lines), or /explain #logs in chat.
```

Source: `lualib/tags.lua`.


### `textedit`

*textedit: a text box's caret, for any screen that draws its own text fields.*

```text

  local te = require("textedit")

Each box has an id (any string). The text itself stays wherever your screen keeps it; this
module keeps where the caret is (and how far long text is scrolled), and does the editing:

  te.focus(id, text [, rel_x, scale, mask])   the box was clicked: caret at the click (rel_x =
                                              pixels from where the text starts), or at the end
  text, used = te.key(id, text, key, action, mods [, opts])
       Left / Right, Home / End, Backspace / Delete; with Ctrl: by whole words. `mods` is the
       number key hooks get (or true/false for Ctrl). used = false: not an editing key.
  text = te.insert(id, text, str [, max_chars])  typed characters, at the caret
  shown, caret_x = te.view(id, text, width_px, scale [, mask])
       the part of the text to draw in a box `width_px` wide (long text scrolls so the caret
       stays in view), and the caret's x from where `shown` starts. mask = "*" for passwords.
  te.draw_caret(id, x, y, h [, r, g, b, a])    the blinking caret (after the screen's text)
  te.reset(id)                                 forget the box (caret back to the end)

Works in characters, not bytes, so accented letters and other UTF-8 text edit correctly.
```

Source: `lualib/textedit.lua`.


### `ui_kit`

*ui_kit: screens, windows and drag & drop for BlockSmith mods.*

```text

  local kit = require("ui_kit")
  local board = kit.form{
      id = "mymod:board", width = 12, height = 7, title = "Notice board",
      draw = function(f, state)
          f:label(0, 0, "No digging under the church.")
          state.name = f:field("name", 0, 1.5, 7, 1, state.name, { placeholder = "Your name" })
          if f:button("sign", 8, 1.5, 3.5, 1, "Sign") then f:close() end
      end,
  }
  board:open({})

Each frame, while a form is open, its draw(f, state) runs and describes the whole screen;
widgets draw themselves and return what the player did. Positions and sizes are "units": the
kit picks a unit size in pixels that fits the window. (0, 0) is the top-left under the title.

Beyond forms (see docs/MODDING.md, section 14.5):
  f:window(...)                  movable, resizable, stacking windows (a desktop / an "OS")
  f:draggable / f:drop_target    drag & drop anything (f:item does it for inventories)
  f:scroll_area(...)             a scrolling region with anything inside
  f:icon, f:popup                desktop icons (double-click) and menus
  kit.embed{...}                 all of the above inside ANY screen: the HUD, the creative
                                 inventory, a menu - not only the mod-screen slot
```

Source: `lualib/ui_kit.lua`.

---

## N29. Glossary

**ABM** (active block modifier): a rule that looks at blocks on a timer (`engine.register_abm`), e.g. grass spreading.
**Adapter**: a small table of functions that connects rules written without the engine to the real engine (circuits' `W`).
**Block data**: what one block remembers (`values` and item `lists`), saved with the chunk; gone when the block is replaced.
**Callback**: a function you give the engine to call later.
**Chunk**: a section of the world that is generated, saved and loaded as one piece.
**Client / client mod**: the player's own game, and scripts that run in it (screens, keys). Not the game rules.
**Dimension**: a separate world (overworld, nether...) a player can move between.
**Event**: a named notice (`block_broken`) that any number of listeners receive. Most are *notify* (they cannot stop it); *veto* events can be cancelled.
**Game**: a folder in `games/` that defines blocks, items, mobs, terrain and rules; mods add to it. Craft & Ruin is one.
**Game time / real time**: ticks of the world (stop when frozen) versus wall-clock seconds. See N20.
**Hook**: the older way of reacting: a global function the engine calls (`on_block_broken`); only one mod can define it.
**Id**: a name of the form `mod:name` for registry things (recipes, loot, tags, events...). Blocks and items use plain names.
**Layer**: engine, base, game, mod, world: each can change what the earlier ones added, and it is recorded. See N2.
**Loot table**: data describing what drops, with chances, counts and conditions.
**Meta**: a number 0 to 255 saved with each block (facing, level, state). Can choose the model (`model_by_meta`).
**Mod**: a folder with `mod.conf` and `init.lua`. **Modpack**: a folder holding several mods that switch on together.
**Namespace**: the part before the colon in an id; by convention your mod's folder name.
**Override**: change a thing someone else registered without editing their files (`registry.override`, `recipes.override`).
**Registry**: the list of everything of one kind (blocks, recipes, effects...) with the same calls: register, get, list, override...
**Sandbox**: the limits mods run under: no `os`, `io`, `debug`; time limits; no running downloaded text.
**Scheduled tick**: "call this block's `on_scheduled_tick` after N ticks" (`engine.schedule_tick`); one pending per block.
**Server side**: the place where the game rules run: singleplayer, a LAN host, or a dedicated server.
**Storage**: text values saved with a world (`engine.set_storage` / `get_storage`).
**Tag**: a named set of ids (`#logs`); recipes and code can ask "is this in the set?".
**Tick**: one step of the world; 20 a second.
**Update (block update)**: telling a block's six neighbours that it changed, so machines can react.

---

## N30. Chiseled blocks: a Chisel & Bits style API

Any block can be cut into an **8 x 8 x 8 grid of small cubes ("bits")**. Each bit is empty or made of some material (another
block's name). The engine draws, collides with and aims at the result by itself; a mod only decides *how players cut* (tools,
brushes, UI) and *what happens to the pieces* (a bag, drops, item entities).

Module: `lualib/chisel.lua` (`local chisel = require("chisel")`). Engine side: `api/ChiselShape.h`.
Example mod: `mods/chisel_bits/` (a chisel, a trowel, a bag, brush sizes). Tests: `tests/chisel_test.lua`,
`mods/stress_pack/stress_chisel/`.

### The 60-second version

```lua
local chisel = require("chisel")
chisel.register_block("chiseled")            -- once, in the game or mod that wants it

engine.set_block(x, y, z, "stone")
chisel.cut(x, y, z, 0, 0, 0, 4)              -- remove a 4x4x4 corner (bits 0..3 on each axis); returns { stone = 64 }
local s = chisel.get(x, y, z)                -- the shape (a copy you can edit)
s:fill(0, 0, 0, 7, 1, 7, "dirt")             -- a box of bits, inclusive
chisel.set(x, y, z, s)                       -- write it back: it is redrawn for every player
```

Bits are numbered 0..7 on each axis (x east, y up, z south). Block names must be real blocks; the shape stores names, not ids,
so it survives id changes.

### How it is stored (you never need this unless you write tools)

A chiseled block is a block registered with `pattern = "chisel"`. Its shape lives in the block's **text** (the storage signs
use): `front.lines[1..8]` hold one 64-character layer each, `back.lines` hold the material palette, comma separated.
That is why a chiseled block is saved with the chunk, sent to joining players with the chunk, updated for everybody when it
changes, and vanishes when the block is replaced - all for free. `chisel.get/set` read and write it; mods should not.

### Reference

| Call | Does |
|---|---|
| `chisel.block` | the block name chiseled blocks have (default `"chiseled"`) |
| `chisel.register_block(name, props)` | registers the chiseled block (once); `props` override the defaults |
| `chisel.is_chiseled(x,y,z)` | is it one? |
| `chisel.can_chisel(name)` / `chisel.allow(name)` / `chisel.disallow(name)` | which blocks may be chiseled (plain full blocks by default; no plants, fluids, doors, signs) |
| `chisel.convert(x,y,z)` | full block -> chiseled block with every bit its own material |
| `chisel.get(x,y,z)` | the shape or `nil` |
| `chisel.shape_full(m)`, `chisel.shape_empty()` | new shapes |
| `chisel.set(x,y,z,shape [,{keep=true}])` | write. Empty -> air (unless `keep`); a shape that is one material all over -> that plain block again |
| `shape:get/put(bx,by,bz[,m])`, `:fill(x1,y1,z1,x2,y2,z2[,m])`, `:count()`, `:is_empty()`, `:is_full()`, `:materials()`, `:copy()` | editing |
| `chisel.remove_bit / add_bit(x,y,z,bx,by,bz[,m])` | one bit |
| `chisel.cut(x,y,z,bx,by,bz[,size])` / `chisel.place(...,material[,size])` | a size^3 brush; may reach into the neighbouring blocks. `cut` returns `{ material = bits }` |
| `chisel.bit_at(hit [,mode])` | which bit the player points at (`"remove"`: the hit one, `"add"`: the empty spot in front) |
| event `"chisel:changed"` `{x,y,z,bits}` | after a change made through the library |

### Building a Chisel & Bits mod

1. **Items.** Register a chisel and a bit/trowel item (blocks with `inventory_image`, see `mods/chisel_bits`).
2. **Input (player's game).** `engine.register_item_use("chisel", fn)`; in `fn`, `engine.get_pointed_block()` gives the
   block *and* the exact point (`hx,hy,hz`) and face (`nx,ny,nz`). Send them with `engine.send_to_server(channel, text)`.
3. **Apply (where the world runs).** In `on_mod_message(name, channel, data)` check the player is close enough and holds the
   tool, then call `chisel.bit_at(hit)` and `chisel.cut`. Guard with `not engine.is_authority or engine.is_authority()` so it
   works in singleplayer, on a host and on a dedicated server.
4. **Pieces.** `chisel.cut` tells you what was removed: put it in a bag, spawn item entities, or throw it away.
5. **Undo, selections, blueprints:** `chisel.get` returns a plain copy; keep it and `chisel.set` it later.

### Limits (read these)

- **8 x 8 x 8** bits per block, **12 materials** per block (`chisel.MAX_MATERIALS`; a 13th is refused).
- **Collision and aiming** use merged boxes (greedy). If a very detailed shape needs more than 64 boxes, collision rounds it
  up to 4x4x4 pieces of 2 bits: you never fall through, it just feels slightly bulkier than it looks.
- **Light:** a chiseled block is treated as see-through for light, so light fills the whole cell even where bits are solid.
- **Held / inventory picture:** the chiseled block is drawn as a plain cube in hands and inventory; use your own item art.
- **Drops:** the chiseled block drops nothing by default (`drops = ""`); the mod decides.
- **Transparent materials** (glass, leaves) are drawn in the transparent pass; faces between identical materials are removed.
- Block text is 8 lines of 64 characters per chiseled block, saved with the chunk: thousands of chiseled blocks make a
  bigger save, like thousands of signs.

### What was and was not verified

Verified: the library and encoding (`tests/chisel_test.lua`); 4 stress checks on a real dedicated server (shape round trip,
server-side collision boxes, hole in the shape, tool messages); the mesh, aiming and collision in the singleplayer client
(screenshots); the example mod's server message handler.
**Not verified:** a chiseled block reaching a *joined* client over the network and updating live (it uses the same path signs use,
plus a remesh in `applyNetworkText`, but a real join test could not be completed); the chisel/trowel items driven by real
mouse input; Windows and OpenBSD builds.

---

## N31. Graphics settings and low-spec play

BlockSmith is meant to run on bad PCs. Settings > Video has the same kind of "Fast / Fancy"
switches Minecraft has, plus three presets that set them all at once.

### What the player sees (Settings > Video)

| Setting | Choices | What it does |
|---|---|---|
| **Graphics Preset** | Low-end / Fast / Balanced / Fancy | Sets view distance, leaves, particles, clouds and the shader options together. None is lit while the settings are mixed. |
| Render Distance | 2 - 16 chunks | How far the world is drawn. The biggest single cost. |
| Max Framerate | 30 - 260 fps (260 = Unlimited) | Frame limit while VSync is off. Saves power and heat. |
| **Leaves** | Fast / Fancy | Fast: no faces between two leaf blocks, so a tree is a hollow shell. Far fewer triangles, nearly the same look from outside. |
| **Particles** | All / Decreased / Minimal | Keeps 100% / 50% / 15% of every particle (block bits, smoke, sparks, mod particles). Rain and snow are thinned too (100% / 60% / 35%). |
| **Clouds** | Off / Fast / Fancy | Fast draws 9 cloud tiles instead of 49. Off draws none. |
| Waving Water, Leaves & Plants | On / Off | (Shaders section) Off: everything stands still. |
| **Ambient Occlusion** | On / Off | Soft dark corners where blocks meet, baked into the chunk meshes when they are built. Off: flat faces, and chunks are built faster. Changing it builds every chunk again. |
| Shaders, Bloom, Mirrors, ... | | Unchanged; the presets switch them. |

What each preset sets:

| | Low-end | Fast | Balanced | Fancy |
|---|---|---|---|---|
| Render distance | 4 (capped) | 6 | 10 | 14 |
| Leaves | Fast | Fast | Fancy | Fancy |
| Particles | Minimal | Minimal | Decreased | All |
| Clouds | Off | Fast | Fancy | Fancy |
| Shaders (traced lighting and shadows) | Off | Off | Off | High |
| Ambient Occlusion | Off | On | On | On |
| Waving, Bloom, Filmic, Mirrors, Water reflections, Connected glass | Off | Off (mirrors/connected glass as set) | see table above | On |
| Max framerate | 60 | unchanged | unchanged | unchanged |

**Low-end** is for old laptops and integrated graphics: a short view, no traced lighting ("shadows"),
no baked corner shading, nothing that waves, no bloom or reflections. (BlockSmith has no screen-space
AO pass: its AO is the Ambient Occlusion setting above, and its shadows are the **Shaders** setting.)
A computer that cannot run the Shaders also starts with Ambient Occlusion off, the first time it starts.
| Clouds | Fast | Fancy | Fancy |
| Waving | Off | On | On |
| Shaders / Bloom / Filmic / Water reflections | Off | Off | High / On / On / On |
| Mirrors | Off | On | On |

A setting this graphics card can't run (Shaders High on a weak card) is skipped, and the preset
counts as chosen when every other setting matches.

#### First start on a weak computer

If the graphics check (GpuCheck.h) finds that the card can't run the Shaders, the **first**
start sets the light values for you: Fast leaves, Decreased particles, Fast clouds, Waving off,
render distance 6. It happens once (`graphics_defaults = 1` is written to `settings.txt`) and
only for settings the player hasn't set. Everything stays changeable afterwards.

### settings.txt keys

```
leaves = 0            # 0 = Fast, 1 = Fancy (default 1)
auto_performance = 1  # 1 = the game lowers distant detail / draw distance by itself when it can't hold 60 fps (default 1)
distant_detail = 1    # 1 = chunks far from you use fewer vertices: flat lighting, one biome colour per face, no tiny plants (default 1)
connected_glass = 0     # 1 = glass blocks join up, no frame between them (default 0; see glass.md)
particles = 0         # 0 = All, 1 = Decreased, 2 = Minimal (default 0)
clouds = 2            # 0 = Off, 1 = Fast, 2 = Fancy (default 2)
max_fps = 260         # 30..260, 260 = no limit (default 260)
graphics_defaults = 1 # written after the first-start check; delete the line to run it again
```

### For modders

* The settings are the player's choice. `engine.set_video_setting("leaves", 0)` from a mod is
  refused ("Only the player can change this, in Settings"), like the other look settings.
* `engine.get_video_settings()` lists the four new settings (`leaves`, `particles`, `clouds`,
  `max_fps`) with their `options` and a `note`.
* `engine.get_graphics_presets()` returns `{ { name = "Fast", values = { render_distance = 6, ... }, matches = true }, ... }`.
  A client mod that draws its own settings can show the presets from this.
* **Particles you spawn are thinned by the player's choice.** Don't rely on every particle of a
  `particles.spawn` or spawner being made. Effects that look right at 15% (smoke, sparks,
  dust) work best; if something must be exact (a gameplay marker), use a block or entity instead.
* A block counts as *leaves* when its `props.waving` is `"leaves"`, or it has no `waving` and its
  name contains `leaves` and it is a plain cube. Only those get the Fast-leaves culling.
  `props.waving = "none"` opts a block out.

### For engine developers

* `source/GraphicsOptions.h` holds the globals (`g_FastLeaves`, `g_ParticleKeep`, `g_WeatherKeep`,
  `g_CloudsMode`, `g_MaxFps`) and `limitFrameRate()`. Nothing in it is saved or networked.
* `EngineCore.h`: `kVideoSettings` (limits), `currentVideoSetting`, `applyVideoSetting`,
  `graphicsPresets()`, `applyLowSpecDefaultsOnce()`.
* Changing **Leaves** calls `World::markAllDirty()`: every chunk is meshed again, so the change
  shows within a few seconds.
* `ChunkMesh.cpp` `isFaceHidden`: `g_FastLeaves && self.isLeaves && nb.isLeaves` hides the face.
* The dedicated server doesn't read any of these (it draws nothing).

### Tips for the lowest requirements

1. Pick **Fast** (or let the first-start check do it).
2. Turn **VSync** on and leave Max Framerate alone, or set it to 30-60 on a laptop.
3. Render distance is worth more than everything else together: each step out is a ring of chunks.
4. Keep Shaders **Off**; they need a graphics card that can trace light.

### View Bobbing (Settings > Video > Hand)

Like Minecraft: while you walk on the ground the whole view sways a little with your steps (a small up-and-down, side-to-side and tilt), and the hand swings with it. It follows how fast you walk, fades out in the air and while flying, and is off in third person and when paused. Switch it off for a steady camera and hand. The setting id is `view_bobbing` (0/1, default 1; `engine.get_video_settings()` lists it). Only what is drawn moves: where you aim, dig and place is not affected. Code: `FirstPersonView::cameraBob()` in `source/FirstPerson.cpp`, applied to the view matrix in `source/main.cpp`.


### The look: Low / Medium / High (final colour pass)

Lighting Quality also picks how the finished picture is graded (`source/BlockSmithShaders.cpp`, `lookForTier`):

| | Low (lighting off) | Medium (lighting 1) | High (lighting 2) |
|---|---|---|---|
| Colour pass | not drawn | saturation 1.20, contrast 1.04 | saturation 1.30, contrast 1.07 |
| Warm sunlight tint | - | slight | stronger |
| Sunset split-toning (golden lights, violet shadows) | - | half strength | full |
| Soft highlight shoulder, vignette | - | light | stronger |

Bloom, sun shafts, filmic and water reflections stay separate settings (High's preset turns them all on).

### Far land, sun beams and water (Lighting High)

- **Distance pop-in fixed:** the traced shadows *and* the corner darkening (traced ambient occlusion) now fade out together between 92 and 110 blocks (the 256-block light volume always covers at least 112 blocks around you). Before, the corner darkening cut off abruptly at the edge of the volume and the shadows faded earlier, so far land looked flat and "switched on" as you walked up to it.
- **Sun beams:** default look is stronger and reaches much further (`max_distance` 48 -> 110 blocks, `strength` 0.5 -> 0.8, more scatter and gain). Games still tune it with `sky.set_sun_shafts{...}`. Beams are light next to shade: they show where light passes through leaves, canopy edges, roofs and cave mouths, and open sky only gets a faint glow (no blob around the sun).
- **Water mirror:** with Water Reflections on, water is calmer (waves 45%) and reflects at more angles (Fresnel 0.08 + 0.92*(1-cos)^3) at up to 97%, so a lake shows a sharp picture of the trees and shore. The picture comes from the screen, so what is off-screen is not reflected (the sky is used there).


### Sun Shine (Shaders High)

On High the sun gets a slight shine: a small bright core right around it and a wide, faint halo (open sky only, only while the sun is up, and weaker in rain).

- **Players:** Settings > Video, with **Advanced** switched on: **Sun Shine**, 0-200 % (100 = as the game set it, 0 = no shine). It is `sun_shine` in `settings.txt`. Only the player's own click changes it, like Bloom Amount.
- **Game makers / modders:** `sky.set_sun_shafts{ sun_shine = 0.07, sun_halo = 0.012 }` (each 0..1) set the core and the halo; the player's slider multiplies both. Defaults are in `mods/base/sunshafts.lua`.


### Distant Detail (Settings > Video)

Chunks farther than 8 chunks (less when Auto Performance has to save time) are meshed with *lod 1* (`ChunkMesh::generateMeshData(..., lod)`):
no smooth light and no corner shading (so far more neighbouring faces merge into one big quad), one biome colour per face, and no
grass tufts or flowers. Blocks keep their shape, so a far chunk lines up with the near ones. A chunk switches half a chunk beyond
the line (and back half a chunk inside it), so walking along the line does not re-mesh it again and again. Off = every chunk in full detail.
Not changed by it: water, glass, models, mobs. Profile (`BS_PROFILE=1`) shows the effect in "vertices drawn" and "GPU opaque chunks".


### Auto Performance (Settings > Video)

Aim: about 60 fps on any computer, with OpenGL or Vulkan. `source/PerfGovernor.h` times every frame while you play (not paused,
window in focus; frames over 250 ms such as loading are ignored). If over 20% of the frames of a 1.5 s stretch take longer than
19.7 ms (or the average is under 22 fps) it steps down one level; after a quiet stretch it tries one level up again. It only moves two
numbers, never your settings:

| level | Distant Detail starts | view distance drawn |
|---|---|---|
| 0 | 8 chunks | 100% |
| 1 | 6 | 100% |
| 2 | 4 | 100% |
| 3 | 4 | 85% |
| 4 | 3 | 70% |
| 5 | 3 | 55% |

The fog closes in with the drawn distance, so there is no visible edge. The game prints `[Perf] Auto Performance level N` when it changes.
A level that does not hold is retried less often (20 s, then 40 s ... up to 5 minutes). With a frame cap under 60 the cap is the target.
Limits: it can only reduce *drawing*. A slow frame caused by the CPU (many mobs, heavy Lua, world generation) is not helped by it.
Test of the logic alone: `g++ -std=c++17 -I source tests/perf_governor_test.cpp -o /tmp/pg && /tmp/pg`.

### Far land shading (distance LOD)
Land far from the camera is shaded calmer so tall mountains do not look like big flat blocks of colour: past about 30% of the fog distance the block texture is replaced by the average of four taps (the block array has no mip levels), colours move toward grey, a slow world-space variation breaks up flat patches, and an extra aerial haze (up to 30%) is added on top of the fog. It is in the voxel fragment shader (`farLod` in `source/EngineCore.h`) and in the Vulkan blobs. It cannot smooth the stair-stepped silhouette itself: that is geometry (a mesh LOD is still to do).

---

## N32. Copperflow: Craft & Ruin's power mod

**CopperFlow is the Lost Network of the Ruins.** Signals travel through copper veins, relay towers, crystals and ancient machinery.
Where Minecraft's redstone is about circuits, Copperflow is about communication, restoring forgotten infrastructure and wireless
technology. It does the jobs redstone does (wire, switches, lamps, delays, logic, actuators) and adds its own: wireless channels, a hand
controller, sensors that hear and see, a latch you step on, a wire you string across a gap.

It lives in `games/craft_and_ruin/mods/copperflow`, written only with the public modding API. `/copperflow` gives you a stack of every
part; `/copperflow_demo` builds a working machine next to you (wire and lamps, a wireless lamp, an automatic door, and behind them item pipes with a sorter, a funnel line, a dropper, a dispenser, a belt, a drawbridge, an elevator and a quarry; the machines are powered by charged blocks, swap one for a switch to control it). The block lineup follows the design sheet
*"CopperFlow System - Full Block Lineup for Craft & Ruin"*; this guide says which parts exist now (**Stage 1**) and which come later.

### How the wire looks and moves

Dust and conduit are drawn like redstone: a dot in the middle and **one arm towards every neighbour they join** (another piece of wire,
a switch, a torch, a plate, a transmitter ...). Place or break a neighbour and the picture changes at once; nothing is stored. The colour
shows the power: dull copper at 0, brighter green up to 15. A piece of wire gives power in the directions it joins; a lone piece gives to
all four sides; wire climbs a one-block step unless a solid block sits above the lower piece. Power also passes **through solid blocks**
(a switch touching stone powers the stone, and anything touching the stone feels it; wire does not hop wire-to-wire through a block).
One redstone tick = 2 game ticks (20 a second); Copperflow keeps that clock so Java designs keep their timing.

**Steps.** Wire climbs and descends a one-block step and the arms follow it: the engine joins a neighbour one block up or down
(block options `connect_steps` and `update_diagonals`, see the modder guide) and draws a climbing piece up the wall of the step. A solid
block above the lower piece stops the climb (as in redstone), and breaking or placing a piece on a step updates the wire next to it.

### The lineup

#### Core signal blocks
| Part | Stage 1 | What it does |
|---|---|---|
| **CopperFlow Dust** | yes | Basic signal carrier. Power 0-15, loses 1 per block (15 blocks). |
| **Copper Conduit** | yes | Advanced wire: keeps half steps (0-30), loses a half step per block, so it **carries twice as far (30 blocks)**. Thicker pipe. Dust and conduit join each other (levels are converted). |
| **Relay** | yes | One way: input at its back, output at its front, **refreshes the signal to 15** (that is how you extend range) and delays it 1-4 steps (right-click). It is drawn as a copper coil on a base plate; the coil is taller the longer the delay. It is Copperflow's own take on the "repeater" job: the lineup has no separate delay block, so the Relay does both (refresh and delay). |
| **Analyzer** | yes | Compares signals. Back = main input, the two sides = comparison inputs. *Compare* mode passes the back signal unless a side is stronger; *subtract* mode outputs back minus the stronger side. Right-click switches mode. Output 0-15 at its front. (Unlike Java's comparator it does not read chest contents yet.) |
| **Signal Router** | yes | One input at the back, three outputs (front, left, right). *Split* mode sends the signal to all three; *rotate* mode sends each new pulse to the **next** output (front, left, right, front ...). Right-click switches mode. |

#### Logic and detection
| Part | Stage 1 | What it does |
|---|---|---|
| **Resonance Sensor** | yes | Observer/BUD: a 2-tick pulse out of its back when the block it faces changes. |
| **Echo Sensor** | yes | Detects vibrations: a short pulse when a **block is broken or placed** by a player within 8 blocks (`copperflow.core.vibration(x,y,z)` lets your own mod make a vibration too). Footsteps, explosions and mobs are not heard yet. |
| **Pressure Plate** | yes | On while a player stands on it. |
| **Signal Plate** | yes | A latch: **each step** flips it on or off, and it stays. A hand-operated switch you can build into a floor. |
| **Tripline Hook** | yes | Place two hooks in a straight line up to 8 blocks apart with only air between; both turn on while a player crosses the line. |
| Proximity / Door Sensor | yes (extra) | On while a player is within 4 blocks / while **no** player is. The door sensor drives the automatic door. |
| Switch, Button, Copper Torch (inverter), Inverter, Charged Block | yes (extra) | The basics: a lever, a one-second pulse, a NOT on a block that burns out if toggled 8 times in 3 s, a one-block NOT gate, an always-on source. |

#### Mechanical blocks
| Part | Stage 1 | What it does |
|---|---|---|
| **Actuator** | yes | Piston: pushes up to 12 blocks. |
| **Gripping Actuator** | yes | Sticky piston: pulls one block back when power stops. |
| **Heavy Actuator** | yes | Pushes up to **36** blocks (it is not sticky). |
| **Rotary Actuator** | yes | Each time it gets power it **turns the block in front a quarter turn** (blocks that have a facing: stairs-like blocks, logs by axis are not turned, copperflow parts). |

Actuators will not move chests (blocks holding items or text), extended actuators, bedrock or obsidian.

#### Lighting
| Part | Stage 1 | What it does |
|---|---|---|
| **Copper Lamp** | yes | Lights from power on any side; goes dark 4 game ticks later. |
| **Beacon Lamp** | yes | While powered it **blinks slowly** (14 ticks on, 14 off) and is bright: a marker for routes through the ruins. |
| **Warning Lamp** | yes | While powered it **flashes fast and red** (4 ticks). |
| **Crystal Lantern** | yes | The wireless lamp: lights while its channel is on. No wire. Right-click picks the channel. |

*(Beacon and Warning Lamp are my reading of the names: a flasher for each. Tell me if you meant something else, for example a lamp with a light beam.)*

#### Wireless network
| Part | Stage 1 | What it does |
|---|---|---|
| **Signal Transmitter** | yes | On while powered. 16 channels (right-click), colour shows the channel. |
| **Signal Receiver** | yes | Gives power 15 to its neighbours while any transmitter of its channel in range is on. |
| **Hand Controller** | yes | Right-click holds its channel on, right-click again lets go. **There is one item per channel** (`copperflow:hand_controller` is channel 1, `hand_controller_2` ... `_16`), so every remote keeps its own channel. **Craft a remote on its own to turn its dial to the next channel** (16 goes to 1). `/copperflow_channel <n>` gives you the remote for channel n. When you are joined to a server the click is sent to the server (`copperflow:hand`). A player who leaves lets go of what they held. |
| **Relay Tower** | yes | Extends the wireless range. A tower is fed by any transmitter of the channel within range, or by a fed tower within range, and every receiver within range of a fed tower hears the channel. Chain towers to cross any distance. Needs no power and no channel of its own: it carries whatever is sent. |
| **Resonance Crystal** | yes | Touching a Transmitter, Beacon, Nexus or Tower it doubles that part's range (`crystal_boost`). |
| **Ancient Network Core** | yes | Every Relay Tower within 64 blocks of it (`netcore_radius`) is one network: a signal reaching one tower reaches them all, whatever the distance between them. |
| **World Signal Nexus** | yes | A transmitter with no range: every receiver and lantern of its channel in its dimension hears it, however far (the chunk of the receiver still has to be loaded). 16 channels, right-click. |
| **Dimensional Beacon** | yes | A transmitter that also sends through the rift to Rift Receivers in every dimension. For ordinary receivers beside it, it works like a Transmitter. |
| **Rift Receiver** | yes | On while any Dimensional Beacon of its channel, in ANY dimension, is on. It checks once a second, so it lags up to one second behind. Ordinary transmitters never cross a dimension. |

Wireless lists are kept per dimension (the same x,y,z in the Nether and the overworld are different blocks). A beacon in a dimension nobody
is in is frozen with that dimension, and after a restart Rift Receivers only hear it once its dimension has been loaded again.

Range is 128 blocks by default (setting `copperflow_range`, 0 = unlimited); the transmitter's chunk must be loaded.

#### Machines
All of these use the public part API and the `capabilities` library (items), so they double as examples (`machines.lua`).

| Part | What it does |
|---|---|
| **Item Pipe** | Joins containers into one network. Carries nothing by itself. |
| **Pipe Intake** | Takes items out of the container it touches and puts them into **every other** container on the pipe network, 8 items per pass, 4 passes a second (`machines.pipe_rate`). A signal shuts it (like a hopper). A container touching an open intake only gives; every other container on the network only takes. |
| **Item Sorter** | Items put into it go forward when they match its filter and left, then right, when they do not. Right-click with an item sets the filter (kept with the world); right-click with an empty hand clears it (then everything goes forward). To a pipe it is a container: intake - pipe - sorter - chests. Facing = how you placed it. |
| **Conveyor Belt** | Pushes what stands on it along its facing: mobs, **dropped items and blocks** (they ride it and can fall into a funnel or chest at the end), and a player in singleplayer or as host. A signal stops it. |
| **Drawbridge Controller** | Powered, it lays Bridge blocks in front of it, one every 2 ticks, up to its length (4/8/12/16, right-click) or the first thing in the way; unpowered it takes them back, farthest first. |
| **Elevator Controller** + **Lift Platform** | Put a Lift Platform in the cell above the controller. Powered, the platform rises up to the height (4/8/16/32, right-click), one block every 3 ticks, carrying the players on it; it stops under anything in the way; unpowered it comes back down. |
| **Quarry Drill Controller** | Powered, it mines the square below it (radius 2/4/6, right-click), top layer first, one block every 10 ticks, and puts what the block drops (by its loot table) into containers beside it. It waits when they are full and never mines bedrock, anything in `copperflow.immovable`, fluids or blocks that hold items. |

#### Logistics: Funnel, Dropper, Dispenser
Copperflow's own take on the hopper, dropper and dispenser (`logistics.lua`, `logistics_later.lua`). All three are containers with 9 slots (right-click to open),
so a Pipe Intake, another funnel or any `capabilities` item handler can feed or empty them.

| Part | What it does |
|---|---|
| **Funnel** | Moves ONE item every 4 ticks (`logistics.funnel_period`; it also catches dropped items and blocks that land on it or fall into its opening): first from itself into the container its spout points at, then from the container above it (or a dropped item lying above it) into itself. A signal shuts it. Spout down by default; sneak + right-click with an empty hand turns it to the side (north/east/south/west) and back. Chain funnels for item lines. Recipe: 5 copper ore + a chest (V shape). |
| **Dropper** | One random item once per rising signal: into the container in front of it, or thrown out into the world when the front is free. Facing like the sorter (up/down too). Recipe: 8 cobblestone + a Pipe. |
| **Dispenser** | Like the dropper, but an item with a behaviour does that instead (a block is placed in the front cell). Add behaviours with `copperflow.logistics.behave["mymod:item"] = function(info) ... return true end`. Recipe: shapeless Dropper + Actuator. |

* Blocks are named `copperflow:funnel_open/_shut/_side_open/_side_shut`, `dropper_off/_on`, `dispenser_off/_on`; the contents survive the state change (`containers.swap`).
* `logistics.lua` is plain rules with an environment table (`W, cap, swap, pickup, eject, can_place, sneaking, say, random`), so it can be unit tested (`tests/logistics_test.lua`, 35 checks).
* `engine.is_placeable(name)` (new) tells a dispenser whether an item is a block it can put down.
* Checked in a real dedicated-server run (`tests/probes/copperflow_logistics`): funnel chain moved 30/30 items down, side funnel moved 10 iron north, dropper put one apple into a chest and kept the other 4, dispenser placed planks, dropper threw an item out, funnel picked up a dropped item. **Not checked:** the screens for a joined client (they say "can't be opened from a joined game yet"), how the textures look in game, a real GPU.

### Adding your own part (the part API)

```lua
copperflow.register_kind("toggler", {
    prefix = "mymod:",                 -- your blocks' prefix; leave out for "copperflow:" parts
    match  = function(rest) ... return number, on end,      -- is this block name mine? (rest = name without the prefix)
    joins  = true,                                          -- wire reaches out to it
    out       = function(ctx, x, y, z, d, number, on) return power, direct end,
    on_change = function(ctx, x, y, z, info, number, on) end,   -- a neighbour changed; info == nil: just placed
    on_tick   = function(ctx, x, y, z, number, on) end,         -- ctx.W.schedule(x, y, z, ticks) came due
    on_use    = function(ctx, x, y, z, number, on, held, who) return true end,   -- right-click
})
```

`ctx` is the core: `ctx.W` (the world adapter), `ctx.input(x,y,z)` (power received, 0-15), `ctx.put(x,y,z,name,meta)` (change a block and
tell everyone), `ctx.set_name`, `ctx.kind_at`, `ctx.at`. A block's state is part of its name, so a part has names such as `mymod:toggler_off`
and `_on`; `match` turns a name into `number, on`. Register your blocks with `on_neighbor_change`, `on_state_change` and `on_construct`
callbacks that call `copperflow.core.on_change(pos.x, pos.y, pos.z, info)`, and `on_scheduled_tick` calling `copperflow.core.on_tick(...)`
if you schedule. The working example is `examples/copperflow_part` (a T flip-flop); `machines.lua` is a bigger one (six parts).
Wire options for your own blocks: `joins = "copperflow_wire"`; wire that should climb steps to your part: nothing to do, steps are on for all wire.
Tests: `tests/copperflow_test.lua` section 14 registers a part from another mod on the fake world; copy that to test yours.

### Recipes

Craft & Ruin has no ingots, so recipes use the ores directly. `Cu` copper ore, `Co` coal ore, `St` stick, `Cb` cobble, `D` dust, `T` copper torch.

| Part | Recipe |
|---|---|
| 6 dust | `Cu Cu Cu` in a row |
| 3 conduit | `D D D` over `Cu Cu Cu` |
| switch | stick over cobble |  
| button | 1 copper ore |
| pressure plate | cobble + copper ore side by side |
| signal plate | pressure plate + switch side by side |
| 2 copper torch | copper ore over stick |
| lamp | `Cu Co Cu` in a row |
| relay | 2 torches over 2 cobble |
| inverter | torch + cobble side by side |
| analyzer | `T Cu T` over `Cb Cb Cb` |
| router | `Cu Relay Cu` over `Cb Cb Cb` |
| resonance sensor | `Cb Cb Cb` over `Cu Cu Co` |
| echo sensor | `Cb Cu Cb` over `Cb Resonance Cb` |
| 2 tripline hooks | `St Cu St` in a row |
| charged block | 2 x 2 copper ore |
| actuator | `planks x3` / `Cb Cu Cb` / `Cb St Cb` |
| gripping actuator | clay over an actuator |
| heavy actuator | `Cu Cu Cu` over `Cu Actuator Cu` |
| rotary actuator | `Cu Cb` over `Actuator Cu` |
| beacon lamp | lamp + relay side by side |
| warning lamp | lamp + inverter side by side |
| transmitter | `Cu St Cu` over `Cb Cb Cb` |
| receiver | `Cb Cb Cb` over `Cu St Cu` |
| crystal lantern | lamp + receiver side by side |
| hand controller | transmitter over stick |
| proximity sensor | `Cu Co Cu` over `Cb Cb Cb` |
| door sensor | proximity sensor + torch side by side |

Copper ore did not exist in the world before; Copperflow adds `terrain.register_ore("copper", ...)` (7 patches a chunk, y 2-70) for
chunks generated from now on. `/copperflow` gives you the parts without crafting.

### Disguising parts (camouflage)

Right-click a cube part (**copper lamp, proximity / door sensor, crystal lantern, echo sensor, charged block, beacon and warning
lamp**) while **holding a plain block** (stone, planks, bricks...) and the part is drawn as that block, so it vanishes into the wall
around it: smaller contraptions and nicer homes. It still works, only the picture changes. Right-click with an **empty hand** to show it
again (which is also how you retune a disguised lantern). Logs, stairs, slabs, glass and items cannot be worn. Engine API and rules:
`docs/guides/block_skins.md`. Transmitters, receivers and the thin parts (switch, plate, torch, relay) cannot be disguised yet.

### Automatic doors

A sliding door is two gripping actuators, two panels and two door sensors in a wall (`/copperflow_demo` builds one):

1. Two **gripping actuators** stand one above the other at x=1, both facing east, each holding a **panel** (any movable block) at x=2.
2. A **door sensor** above the top one and another below the bottom one (touching an actuator powers it).
3. Nobody near: the sensors are on, the actuators are **extended**, so the panels sit in the doorway at x=3. **Shut.**
4. A player comes within 4 blocks: the sensors turn off, the actuators retract and pull the panels back. **Open.**
5. The player leaves: it shuts again.

Variations: wire a **switch** or **signal plate** instead of the sensors; a **relay** (delay 4) between sensor and actuator for a slow door; a
**transmitter + receiver** to open it from afar or with the **hand controller**; a **tripline** across the hallway as a trap; a **heavy
actuator** for a drawbridge of 36 blocks.

### Modder guide

Everything is built so you can add parts or change the rules.

```
copperflow/
  mod.conf          title, depends
  core.lua          THE RULES. No engine calls. C.new(W, opts) returns core.on_change / on_tick / on_use ...
  init.lua          models, blocks, the adapter W, recipes, ore, load hook, commands
  tests/copperflow_test.lua   151 checks on a fake world; tests/machines_test.lua 37 (real capabilities library); run:  cd tests && lua copperflow_test.lua
  tools/make_textures.py      draws all 194 textures (PIL); python3 make_textures.py
  textures/
```

* **A block's state is part of its name.** `copperflow:relay_3_on` is a relay with delay 3, powered. The picture comes from
  the name. Facing is the block's metadata (0 north, 1 east, 2 south, 3 west). `C.kind(name)` parses a name into `kind, number, on [, extra]` (an analyzer's number is its output level and `on` means subtract mode; a router's number is its mode and `extra` its selected output).
* **The adapter `W`.** `core.lua` never calls the engine. It asks `W.name / meta / set / opaque / replaceable / schedule / now / has_data /
  player_near / occupied / update_around`. `init.lua` binds them to the engine; the test binds them to a fake world. A rule bug shows
  up in the 0.2-second fake world test instead of in a game.
* **Add your own part.** Register your blocks in your own mod and call `copperflow.core` ... or, to give a part a rule, add a `kind` to
  `C.kind` in `core.lua`, an `out()` clause (what it gives to its neighbours) and an `on_change`/`on_tick` clause (when it reacts).
* **Make something immovable for actuators:** `copperflow.immovable["mymod:vault"] = true`. Chests and anything with block data are already immovable.
* **Settings (read with `engine.get_setting`):** `copperflow_push_limit` (12), `copperflow_range` (128, 0 = unlimited),
  `copperflow_sensor_radius` (4), plus options of `C.new(W, opts)`: `heavy_limit` (36), `echo_radius` (8), `tripline_length` (8).
* **Read the state from your mod:** `copperflow.core.input(x, y, z)` is the power a block receives (0-15); `copperflow.core.channel_active(ch, x, y, z)`
  tells whether channel `ch` is on for that position.
* **Wire and connections:** every part wire attaches to carries `joins = "copperflow_wire"`; dust and conduit list that label in `connects_to` and draw one arm per joined side (`copperflow_dustdot_<L>` + `copperflow_dustarm_<L>` models). Give your own block `joins = "copperflow_wire"` and wire will reach out to it.
* **Wireless for your own mod:** place `copperflow:transmitter_<ch>_off` blocks or call `copperflow.core.broadcast(ch)` after you change a transmitter yourself; `copperflow.core.set_hand(ch, true/false)` holds a channel on like the hand controller.

### What was checked, and what was not

* `tests/copperflow_test.lua`: **151 checks pass** on a fake world (every part above: wire fall-off, conduit range and dust/conduit conversion,
  lamp and relay delays, torch, wireless channels/range/retuning, analyzer compare+subtract, router split+rotate, echo, both plates,
  tripline, actuators incl. heavy limit 36 and rotary, flashers, hand controller, the automatic door).
* A **real dedicated server** run (`tests/probes/copperflow`, a pretend player stands in for a real one): the demo built in a real world gave
  dust 15..10, a conduit run reaching a lamp 29 blocks away, wireless channel 1 on and 2 off, the door shut / open / shut, tripline hooks both
  on with the warning lamp flashing, the signal plate latching the beacon, a heavy actuator pushing 20 blocks, the rotary actuator turning
  an analyzer from facing 1 to 2, the hand controller lighting channel 9, an echo sensor hearing a block change, and no errors at load.
* **Later stages (this round):** wire steps, towers, crystal, network core, nexus, beacon, rift, per-channel hand controllers and the machines
  are covered by `copperflow_test.lua` (sections 12-14) and `machines_test.lua` (items moving through pipes and a sorter with the real capabilities library,
  drawbridge, elevator, quarry). A **real dedicated server** run (`tests/probes/copperflow_later`) showed: wire up a step 15,12 / 11,8 and back to 0; a
  nexus lighting a receiver 29 blocks away and not another channel; a held hand-controller channel lighting its receiver and releasing; pipes with a sorter
  (iron forward, the rest to the side chest, nothing lost); a drawbridge laying 4 blocks and taking them back; the elevator reaching +4 and coming down; the
  quarry filling its chest from the loot table. **Not exercised in a real run:** towers, crystal, network core and the Rift Receiver (unit tests only: the
  probe world had one dimension), the belt and riders (no player), the quarry and pipes with a joined client, how the new blocks and step arms LOOK.
* **Not checked:** how anything looks on screen (the arms of the new redstone-style wire, the textures), clicking parts with the mouse, the
  pressure/signal plate with a real player, the echo sensor with a real player breaking a block (the engine event is hooked, the probe
  called `vibration()` directly), copper ore in newly generated chunks, survival crafting of the recipes, the hand controller as an item
  in a real hand, a joined client, Windows/OpenBSD.
* **Known limits:** the pressure plates, signal plate and tripline ignore mobs; the analyzer does not
  read chests; the echo sensor hears blocks only; a gripping actuator pulls one block.

### Note blocks

A **Note Block** plays a note each time it gets power (a rising edge: it sounds once, then again after the power goes off and on). It is a full block, so it carries power like stone.
- **Tune it:** right-click. It steps 0 → 24 and round (two octaves), and plays the note so you can hear it. The note is saved in the block.
- **Instrument:** the block **under** it picks the sound: planks/logs = bass, stone/cobble/brick/ore/obsidian = bass drum, sand/gravel = snare, glass = click, gold/copper/charged block = bell, anything else = harp.
- **Add your own instrument:** `table.insert(copperflow.instruments, 1, { "slime", "bell" })` (a piece of the block name below, and the sound: harp, bass, drum, snare, click or bell). `copperflow.instrument_below(x, y, z)` tells you what a spot would play.
- **Craft:** a copper ore ringed by 8 planks. `/copperflow` gives one.
- The sounds are six synthesised samples (`sounds/copperflow_note_*.ogg`, made by `tools/make_sounds.py`), registered as sound events `copperflow:note_harp` ... and played at pitch `2^((note-12)/12)`, so note 12 is the sample as written. Dedicated servers play them with `sounds.play` and show a `copperflow:note` particle above the block.

### The Copperflow creative tab

Every Copperflow part now has its own **Copperflow** tab in the creative inventory (its items are not repeated in the other tabs). The tab lists the same parts as `/copperflow`.

---

## N33. Creatures in depth

This chapter follows one creature from registration to death. The chapters "Mobs and other entities" and "Mob upgrades" show the
ideas; the full list of calls is in the Engine reference.

### Who runs the code

Creature code runs on the **authority**: singleplayer, the host, or a dedicated server. A player who joined sees the creature move
and animate, but `on_step` and the other callbacks do not run on their computer. So:

* Change the world, give items and spawn things freely inside callbacks.
* For something only one player should see (a screen, a sound just for them), send it to that player rather than calling it
  directly from the callback.
* `entities.spawn` returns `nil` on a joined player's computer.

### The definition

```lua
entities.register("garden:snail", {
    model = "snail.geo.json", texture = "snail.png", animations = "snail.animation.json",
    hitbox = { 0.6, 0.4 },        -- width, height in blocks
    health = 6, scale = 1.0, eye_height = 0.3,
    step_height = 0.5,            -- ledges it walks up without jumping
    auto_jump = false,            -- walking into a 1-block step does not jump it
    max_drop = 2,                 -- paths never step off higher ledges than this
    gravity = true, collides = true,
    sinks = true,                 -- walks on the bottom of water instead of floating
    knockback = true,             -- pushed back when hit
    solid = true,                 -- bumps into players and other creatures
    despawn = false,              -- true: removed when no player is near
    drops = { { "slimeball", 0, 2 } },   -- item, fewest, most
})
```

### Callbacks

| Callback | When | What returning a value does |
|---|---|---|
| `on_spawn(self, data)` | it appears, and again when the world loads it | `data` is what you passed to `spawn`, or what `on_save` returned |
| `on_step(self, dt)` | every update while a player is near | |
| `on_right_click(self, player, item)` | a player uses it | |
| `on_punch(self, player, item, damage)` | a player hits it | `true`: you dealt with it, no damage. A number: deal that much instead |
| `on_death(self, killer)` | health reaches 0 | `true`: it lives after all |
| `on_save(self)` | the world is saved | a **string**, kept with the creature |
| `on_entity_pick(self, player)` | pick block is used on it | |

`self` is the same table for the creature's whole life, so keep your own fields on it. Fields are **not** saved by themselves:
put what matters into `on_save` and read it back in `on_spawn`.

```lua
on_save = function(self) return tostring(self.hunger or 0) end,
on_spawn = function(self, data)
    if type(data) == "string" then self.hunger = tonumber(data) or 0 end
end,
```

### Moving

```lua
on_step = function(self, dt)
    self.think = (self.think or 0) - dt
    if self.think > 0 then return end
    self.think = 1.0                      -- think once a second, not every update
    local x, y, z = self:get_pos()
    local who, px, py, pz, far = entities.nearest_player(x, y, z, 12)
    if who and far > 2 then self:go_to(px, py, pz, 1.2)
    elseif not self:is_moving() then self:wander(8, 0.6) end
end,
```

`walk(speed)` goes straight ahead, `walk_to(x, z, speed, near)` heads for a point, and `go_to(x, y, z, speed)` finds a path
around walls. Ask `path_state()` how a `go_to` is doing.

### Natural spawning

```lua
entities.register_spawn{
    name = "garden:snail", on = { "grass_block" },
    min_light = 9, chance = 0.4, group = { 1, 3 }, max_nearby = 4,
    when = "day",                 -- "day", "night" or "any"
    sky = true,                   -- only under open sky
    category = "animals",
    dimensions = { "overworld" }, -- or "*" for every dimension
    can_spawn = function(x, y, z) return y > 50 end,   -- your last word
}
entities.set_spawning{ interval = 2, attempts = 3, min_distance = 24, max_distance = 48,
                       cap = 40, caps = { animals = 12 } }
```

### When something goes wrong

* **It never appears:** check `on` names real blocks, the light range fits the time of day, and `cap` is not already full.
* **It forgets things after reloading:** the field is not returned by `on_save`.
* **It does nothing for a joined player:** that is expected for callbacks; see "Who runs the code".

---

## N34. Water, new terrain and personal looks

### Settling water in new terrain

World generators carve caves, place buildings and drop sand without working out what nearby water should do. That can leave a
single empty cell under the sea, seen as one square water face. Turn on settling and the engine wakes that water once, when a
**new** chunk is made:

```lua
if engine.set_fluid_settling then engine.set_fluid_settling(true) end
```

* It is off unless a game turns it on.
* It only touches newly generated chunks. Saved chunks update when a neighbouring block changes.
* Only renewable fluids (`infinite` in `engine.register_fluid`) are woken. Water beside an open mine can flood it.

### Renewable sources under water

A flowing cell with two or more sources beside it becomes a source when there is solid ground below it, or a source above or
below it. This applies also when more water is falling into it.

### Looks a player chooses for themselves

These change only what **this computer** draws, so one player can prefer an older look without changing anyone else's game.

```lua
engine.set_model_replacement("horse.geo.json", "horse_classic.geo.json")
engine.set_texture_replacement("horse_brown.png", "horse_classic_brown.png")
engine.set_model_replacement("horse.geo.json")        -- no second name: back to normal
```

Use the file names exactly as the entity definition or `set_texture` gives them. Replacements are forgotten when the world is
closed, so apply the player's saved choice again when they join.

---

## N35. Engine reference (every call)

This chapter is written by `docs/tools/gen_engine_reference.py` from the engine's source, so the names and
argument types are the real ones. `[name: type]` may be left out. Entity methods are called on an entity
(`self:walk(2)`). A call with no notes does what its name says; the chapters before this one show them in use.

| Table | Calls |
|---|---|
| `engine` | 335 |
| `entity` | 57 |
| `entities` | 37 |
| `world` | 11 |
| `ui` | 17 |
| `menu` | 5 |
| `chat` | 2 |
| `hotbar` | 26 |
| `sound` | 14 |
| `particles` | 6 |
| `sky` | 61 |
| `clouds` | 18 |
| `fog` | 11 |
| `underwater` | 8 |
| `lights` | 10 |
| `camera` | 29 |
| `client` | 20 |


### `engine`

##### `engine.accept_legacy_server([remember: boolean])`

```text
engine.accept_legacy_server([remember]) -> true. The player agreed to join an older server WITHOUT encryption
(what they send, a password token and chat included, can be read on the network). remember: don't ask again for this address.
```

*Defined in `EngineLua.cpp`.*

##### `engine.accept_server_identity([shown: string])`

```text
engine.accept_server_identity(fingerprint) -> true, or false + why. The fingerprint is
the one the player was shown and checked: the key is pinned only if the server being
asked about still has exactly that identity (a server that answers with another key
between the dialog and the click is refused, and the dialog shows the new fingerprint).
```

*Defined in `EngineLua.cpp`.*

##### `engine.accept_server_mods([remember: boolean])`

```text
engine.accept_server_mods([remember]) -> true. The player said yes to running the mods the server
sent (remember: don't ask again while the server's mods are exactly these).
```

*Defined in `EngineLua.cpp`.*

##### `engine.add_block_rule(d: table)`

```text
engine.add_block_rule{ id = "mygame:crystals", words = { "crystal", "gem" }, priority = 10,
                       hardness = 4, tool = "pick", needs_tool = true, light = 9, light_color = { 0.6, 0.4, 1 } }  -> id
```

*Defined in `BlockRulesLua.h`.*

##### `engine.add_model(model: value, x: number, y: number, z: number, [yaw: number], [scale: number])`

```text
engine.add_model(model, x, y, z [, yaw [, scale]]) -> id   (x,y,z = feet position, yaw in degrees)
---- Models in the world (mobs, decorations, ...) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.add_player_velocity(x: number, y: number, z: number)`

```text
engine.add_player_velocity(vx, vy, vz): a push (knockback) to this game's own player - a joined player's
game may push them too (they move themselves).
```

*Defined in `EngineLua.cpp`.*

##### `engine.advanced_tooltips()`

*Defined in `EngineLua.cpp`.*

##### `engine.allow_firewall()`

```text
engine.allow_firewall() -> asks Windows again to let this game accept connections
  (for a "Fix: friends can't join" button). Returns ok, status: true, "allowed" (always,
  off Windows) / false, "failed" / false, "pending" (Windows is still applying it; the
  game records the result itself when it finishes - asking again meanwhile starts nothing)
```

*Defined in `EngineLua.cpp`.*

##### `engine.back_to_title()`

*Defined in `EngineLua.cpp`.*

##### `engine.call_block_callback(cb: string, x: integer, y: integer, z: integer, block: string, ...)`

```text
engine.call_block_callback(callback, x, y, z, block [, ...]) -> what the block's callback returned (nil if it has none):
runs on_blast, on_timer... of a block's definition (BlockCallbacks.h) for mods that fire them themselves
```

*Defined in `EngineLua.cpp`.*

##### `engine.can_place_multiblock(name: string, x: integer, y: integer, z: integer, facing: integer)`

```text
engine.can_place_multiblock(name, x, y, z, facing) -> true | false, reason
```

*Defined in `MultiblockLua.h`.*

##### `engine.can_waterlog(x: integer, y: integer, z: integer)`

*Defined in `BlockStateLua.h`.*

##### `engine.cancel_join()`

*Defined in `EngineLua.cpp`.*

##### `engine.cancel_tick(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

##### `engine.clear_all_block_frames()`

*Defined in `BlockFrames.h`.*

##### `engine.clear_block_frames(block: string)`

```text
engine.clear_block_frames("mod:belt")      engine.clear_all_block_frames()
```

*Defined in `BlockFrames.h`.*

##### `engine.clear_block_rules()`

```text
engine.clear_block_rules()                     no guessing at all: only what a block says itself counts
```

*Defined in `BlockRulesLua.h`.*

##### `engine.clear_block_spin(x: integer, y: integer, z: integer)`

```text
engine.clear_block_spin(x, y, z)       engine.clear_block_spins()
```

*Defined in `BlockSpin.h`.*

##### `engine.clear_block_spins()`

*Defined in `BlockSpin.h`.*

##### `engine.clear_ghost(key: string)`

```text
engine.clear_ghost(key)   engine.clear_ghosts()   engine.has_ghost(key)
```

*Defined in `EngineLua.cpp`.*

##### `engine.clear_ghosts()`

*Defined in `EngineLua.cpp`.*

##### `engine.clear_outline(key: string)`

```text
engine.clear_outline(key) / engine.clear_outlines()
```

*Defined in `EngineLua.cpp`.*

##### `engine.clear_outlines()`

*Defined in `EngineLua.cpp`.*

##### `engine.clock()`

```text
engine.clock(): seconds since the program started, from a monotonic clock. Mods have no `os` (the sandbox), so this is how
they time their own work (profiling, stress tests). It reveals nothing about the real date or time.
```

*Defined in `EngineLua.cpp`.*

##### `engine.close_settings()`

*Defined in `EngineLua.cpp`.*

##### `engine.create_server_profile(displayName: string)`

```text
engine.create_server_profile(displayName) -> folder name, or nil + error
```

*Defined in `EngineLua.cpp`.*

##### `engine.create_world(name: string, [seed: string], [options: table])`

```text
engine.create_world(name, seedText [, options]) -> folder name actually used, or nil + error
  options = { game_mode = "survival", ... }: saved with the world, read by mods as
  engine.get_storage("world:game_mode")
```

*Defined in `EngineLua.cpp`.*

##### `engine.damage_player(name: string, amount: number, [reason: string])`

```text
engine.damage_player(name, amount [, reason]) -> true if it was passed on: the player's game applies it
(the survival mod: armour, invulnerability, death screen). push_player(name, vx, vy, vz): knockback.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.decline_legacy_server()`

```text
engine.decline_legacy_server(): they don't want that: stop connecting
```

*Defined in `EngineLua.cpp`.*

##### `engine.decline_server_mods()`

```text
engine.decline_server_mods(): the player doesn't want them: leave the server
```

*Defined in `EngineLua.cpp`.*

##### `engine.decompress(bytes: string)`

```text
engine.decompress(bytes) -> the bytes unpacked (gzip, zlib or raw deflate; 8 MB at most), or nil, why
```

*Defined in `WorldFiles.h`.*

##### `engine.delete_server_profile(profile: string)`

```text
engine.delete_server_profile(name) -> true, or false + error (its world in saves/ is kept)
```

*Defined in `EngineLua.cpp`.*

##### `engine.delete_world(name: string)`

```text
engine.delete_world(name) -> true, or false + error message
```

*Defined in `EngineLua.cpp`.*

##### `engine.draw_text(text: string, x: number, y: number)`

*Defined in `EngineLua.cpp`.*

##### `engine.drop_item(item: string, [count: integer], [x: number], [y: number], [z: number], [vx: number], [vy: number], [vz: number], [delay: number])`

```text
engine.drop_item(item, count [, x, y, z [, vx, vy, vz [, pickup_delay]]]) -> true if dropped
  Into the world as an item to pick up. Without a position: thrown from your eyes the way
  you look, as Q does (pickup delay 2 s). Works joined to a server too (it makes it).
```

*Defined in `EngineLua.cpp`.*

##### `engine.edit_block_text(x: integer, y: integer, z: integer, side: string, lines: value)`

```text
engine.edit_block_text(x, y, z, side, lines) -> true if sent   ("front" / "back"; a player's
    own edit, checked like any player's: a block that holds text, not waxed, can_edit_text)
```

*Defined in `BlockTextLua.h`.*

##### `engine.enable_auto_jump([on: boolean])`

```text
engine.enable_auto_jump(default_on): offers the player the Auto-Jump setting (a game can also say
auto_jump = on | off in its game.conf, which the main menu knows before any mod is loaded)
```

*Defined in `EngineLua.cpp`.*

##### `engine.explain_block(name: string, [pattern: string])`

```text
engine.explain_block(name [, pattern])         -> { hardness, tool, needs_tool, light, light_color, light_absorb, tint, waving }
```

*Defined in `BlockRulesLua.h`.*

##### `engine.facing_from_yaw(yaw: number)`

```text
engine.facing_from_yaw(yaw) -> 0..3
```

*Defined in `MultiblockLua.h`.*

##### `engine.find_texture(name: string)`

```text
engine.find_texture(name) -> full path, or nil if no such picture (looks in the game's
  textures, the calling mod's folder and every loaded mod's folder)
```

*Defined in `EngineLua.cpp`.*

##### `engine.game_mode_allows(mode: string, what: string, [block: string])`

```text
engine.game_mode_allows(mode, "break" | "place" | "interact" | ..., block)  -> bool   (what a given mode may do)
```

*Defined in `GameModesLua.h`.*

##### `engine.game_mode_can(what: string, [block: string])`

```text
engine.game_mode_can("fly")                            shorthand for the local player's mode
```

*Defined in `GameModesLua.h`.*

##### `engine.get_accessory(slot: string)`

```text
engine.get_accessory("hat") -> "mymod:top_hat" or nil          engine.list_accessories() -> { names }
```

*Defined in `Accessories.h`.*

##### `engine.get_active_world()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_animation(name: string)`

```text
engine.get_animation(block) -> { frames, frame_time, cycle } of a block's animated picture, or nil when it has none
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_animation_time()`

```text
engine.get_animation_time() -> seconds on the clock every animated picture follows (the same clock for all of them)
  tool_type, tool_speed, solid, item } or nil
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_armor_status()`

```text
engine.get_armor_status() -> { models = true/false, worn = { head = "..." }, version = n }: for finding out why nothing shows
```

*Defined in `Equipment.h`.*

##### `engine.get_audio_devices()`

```text
Sound devices, for the Settings screen: engine.get_audio_devices() -> { outputs = { names }, default_output = name,
inputs = { names }, voice_output = the name voice chat plays through ("" = the game's own) }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_block_data(x: integer, y: integer, z: integer)`

```text
engine.get_block_data(x, y, z) -> nil, or
    { values = { key = "text", ... },
      lists  = { name = { { item = "iron", count = 3, meta = "..." }, { item = "", count = 0 }, ... }, ... } }
    (an empty slot is item = "" and count = 0)
```

*Defined in `BlockDataLua.h`.*

##### `engine.get_block_def(name: string)`

```text
engine.get_block_def(name) -> { name, hardness (by hand, s), tool, needs_tool, drops,
  tool_type, tool_speed, solid, item } or nil
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_block_description(name: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.get_block_frames(block: string)`

```text
engine.get_block_frames("mod:belt") -> fps, count | nil
```

*Defined in `BlockFrames.h`.*

##### `engine.get_block_id(name: string)`

*Defined in `EngineCore.h`.*

##### `engine.get_block_name(...)`

*Defined in `EngineCore.h`.*

##### `engine.get_block_skin(x: integer, y: integer, z: integer)`

```text
engine.get_block_skin(x, y, z) -> block name or nil
```

*Defined in `BlockTextLua.h`.*

##### `engine.get_block_spin(x: integer, y: integer, z: integer)`

```text
engine.get_block_spin(x, y, z) -> ax, ay, az, rate, offset | nil
```

*Defined in `BlockSpin.h`.*

##### `engine.get_block_state(x: integer, y: integer, z: integer)`

```text
engine.get_block_state(x, y, z) -> table or nil (air / unloaded):
  { block = "oak_stairs",
    facing = "north"|"east"|"south"|"west"                (stairs)
    upside_down = bool                                     (stairs)
    shape = "straight"|"inner_left"|"inner_right"|"outer_left"|"outer_right"   (stairs: the
            shape it has now), shape_auto = bool (true: worked out from the stairs around it)
    axis = "x"|"y"|"z"                                     (rotation = "axis": logs)
    facing = ..., mirror = true                            (mirrors: the way the glass faces)
    half = "bottom"|"top"|"double"                         (slabs)
    waterlogged = bool, can_waterlog = bool }
```

*Defined in `BlockStateLua.h`.*

##### `engine.get_block_text(x: integer, y: integer, z: integer)`

```text
engine.get_block_text(x, y, z) -> { front = { lines = {...}, color = "#rrggbb", glowing = bool },
                                     back = { ... }, waxed = bool } or nil
```

*Defined in `BlockTextLua.h`.*

##### `engine.get_camera_mode()`

```text
engine.get_camera_mode() -> "first", "back" or "front"; engine.set_camera_mode(mode) (F5 cycles them)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_client_mods_folder()`

```text
engine.get_client_mods_folder() -> the full path of the clientmods folder in use
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_client_settings()`

```text
engine.get_client_settings() and changes them with engine.set_client_setting(key, value).
Settings that client mods added: engine.get_client_settings() / engine.set_client_setting(id, value)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_connection_status()`

```text
engine.get_connection_status() -> { state, address, error, trust_pending, fingerprint }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_date()`

```text
engine.get_date() -> { year, month = 1..12, day = 1..31, hour = 0..23 }: this computer's local date
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_dig_progress()`

```text
engine.get_dig_progress() -> progress (0..1), x, y, z - or nil when not digging
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_fluid(x: integer, y: integer, z: integer)`

```text
engine.get_fluid(x, y, z)  -> nil, or { name, block, level, source, falling }
```

*Defined in `Fluids.cpp`.*

##### `engine.get_game_info()`

```text
engine.get_game_info() -> { selected, loaded, title, can_play }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_game_mode()`

```text
engine.get_game_mode() / engine.set_game_mode(name)    the local player's own mode (client only; see GameModesLua in EngineLua.cpp)
```

*Defined in `GameModesLua.h`.*

##### `engine.get_game_mode_def(name: string)`

```text
engine.get_game_mode_def(name) -> { name, title, ["break"] = bool, place, interact, attack, pickup, drop, fly, noclip,
                                    invulnerable, invisible, creative, flagged_break, flagged_place, spectate, builtin } | nil
```

*Defined in `GameModesLua.h`.*

##### `engine.get_graphics_presets()`

```text
engine.get_graphics_presets() -> { { name = "Fast", values = { render_distance = 6, ... }, matches = true }, ... }
The presets of Settings > Video. `matches` is true when every setting is at the preset's
value now (a setting this graphics card can't take counts as matching when it is at its limit).
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_icon_turn()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_item_hold()`

```text
engine.get_item_hold() -> seconds the right button has been held on an item that has a release handler (0 = not holding)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_keybinds()`

```text
engine.get_keybinds() -> { { action, label, key, key_name, default_key }, ... } in display order
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_lan_games()`

```text
engine.get_lan_games() -> { { address, host, motd, players, max_players }, ... }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_last_address()`

```text
engine.get_last_address() / engine.set_last_address(text): what was last typed into a connect box (settings.txt)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_light(x: integer, y: integer, z: integer)`

```text
engine.get_light(x, y, z) -> sun, red, green, blue (0..15 each): the light at a block
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_light_level(x: integer, y: integer, z: integer)`

```text
engine.get_light_level(x, y, z) -> 0..15: how bright it is there right now (the brightest
of block light and sunlight, sunlight lower at night) - for mob spawning, plant growth...
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_loading_info()`

```text
engine.get_loading_info() -> the numbers and names the loading screen (loading.lua) shows:
  { progress 0..1, elapsed, world, game, multiplayer, address, spawn_placed, spawn_waiting, reloading, backdrop, chunks_done, chunks_total, radius,
    travel (true while crossing into another dimension), dimension, from_dimension }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_look(key: string)`

```text
engine.get_look(key) / engine.set_look(key, name or nil): what the player picked on the Skins screen (settings.txt, every world)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_metadata(x: integer, y: integer, z: integer)`

```text
engine.get_metadata(x, y, z) -> 0..255 (water: flow level in the low 3 bits, 8 = falling)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_mod_keybinds()`

```text
engine.get_mod_keybinds() -> { { action = "mod:<mod>/<id>", mod, mod_title, id, label, key, key_name, default_key }, ... }
The controls client mods registered (client.register_keybind), for the Controls screen:
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_network_info()`

```text
engine.get_network_info() -> { hosting, joined, port, players, address, fingerprint }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_online_players()`

*Defined in `ServerLuaApi.h`.*

##### `engine.get_pack_files(file: string)`

```text
engine.get_pack_files(path) -> the text of `path` ("lang/fr_fr.json") in every pack in use that has it, the one that
  wins last (so applying them in order gives the right answer). Looked for in the pack and its assets/<name>/ folders.
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_pack_generation()`

```text
engine.get_pack_generation() -> a number that changes whenever the packs in use change
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_player_dimension(name: string)`

```text
engine.get_player_dimension(name) -> "overworld" | "mod:name", or nil if they aren't online
```

*Defined in `ServerLuaApi.h`.*

##### `engine.get_player_info(name: string)`

*Defined in `ServerLuaApi.h`.*

##### `engine.get_player_list()`

```text
engine.get_player_list() -> { title = "...", players = { { name, ping, host, you }, ... } }
  ping is in ms (-1 = not known yet). Used by player_list.lua (hold Tab).
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_player_look()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_player_mode(name: string)`

*Defined in `ServerLuaApi.h`.*

##### `engine.get_player_name()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_player_params()`

```text
engine.get_player_params() -> table of the values in force
```

*Defined in `ServerLuaApi.h`.*

##### `engine.get_player_position()`

```text
engine.get_player_position() -> x, y, z (feet) of this game's player
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_player_state()`

```text
engine.get_player_state() -> { x, y, z, vx, vy, vz, yaw, pitch, on_ground, moving,
  sprinting, sneaking, jumping, feet_fluid, head_fluid }   (fluid names or nil)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_server_game_mode()`

```text
engine.get_server_game_mode() -> "survival" / "creative" (what the server gave you), or nil
when you're not on a server (then your own game decides)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_server_info()`

```text
engine.get_server_info() fields
```

*Defined in `ServerLuaApi.h`.*

##### `engine.get_server_profile(profile: string)`

```text
engine.get_server_profile(name) -> { name=..., motd=..., game=..., port=..., ... } (all strings)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_server_settings()`

```text
engine.get_server_settings() -> { motd, max_players, port }
---- Server settings (Settings > Server) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_server_status(address: string)`

```text
engine.get_server_status(address) -> nil if never pinged, else
  { state = "pinging"|"online"|"offline", motd, players, max_players, ping, names = {...},
    version, game, compatible, error }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_shader_pack()`

```text
engine.get_shader_pack() -> the chosen pack's id ("" = none), and why it is not running ("" = it is)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_shader_pack_options()`

```text
engine.get_shader_pack_options() -> the running pack's { { id, label, toggle, min, max, default, value }, ... }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_shared(key: string)`

```text
engine.get_shared(key) -> value, or "" if never set
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_skin()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_storage(key: string)`

```text
engine.get_storage(key) -> text or nil; engine.set_storage(key, text or nil)
  saved with the world (singleplayer and hosting; kept in memory when joined)
The world's storage as it is NOW (not as it was when this thread started: the world may be
opened after the threads are made, and another world may be opened later)
```

*Defined in `EngineCore.h`.*

##### `engine.get_swing()`

```text
engine.get_swing() -> 0..1 how far through the current swing (0.3 s), or -1 when not
swinging. The player model uses it to swing its arm in third person.
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_texture_pack()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_texture_packs()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_ui_setting(key: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.get_update_info()`

```text
engine.get_update_info() -> { enabled, checked, available, required, current, commit, latest,
  min_supported, download, notes, error }: is there a newer BlockSmith (UpdateCheck.h)
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_video_settings()`

```text
engine.get_video_settings() -> { { id, value, min, max, step, options, note }, ... }
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_world_mods(worldName: string)`

```text
engine.get_world_mods(world) -> { game = "...", mods = { { id, title, description,
    source = "Game"|"Global", required, enabled, default, choice }, ... } }
  Game mods are always on. For mods/ folder mods: `default` = on for the game (Mods
  screen), `choice` = the world's own (true / false, nil = follows the game),
  `enabled` = what the world runs. `loaded` = running right now.
---- Which mods a world runs (world list > Mods) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.get_worlds()`

*Defined in `EngineLua.cpp`.*

##### `engine.get_worn(slot: string)`

```text
engine.get_worn("head")                        -> the picture, or nil
```

*Defined in `Equipment.h`.*

##### `engine.give_item(name: string, [count: integer])`

```text
engine.give_item(name [, count]) -> true if it fit: into a slot holding the same item,
else the first empty slot
```

*Defined in `EngineLua.cpp`.*

##### `engine.has_ghost(key: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.has_player_password()`

*Defined in `EngineLua.cpp`.*

##### `engine.has_server_build()`

*Defined in `EngineLua.cpp`.*

##### `engine.has_server_icon()`

```text
engine.has_server_icon() -> true if server_icon.png exists (Settings > Server)
```

*Defined in `EngineLua.cpp`.*

##### `engine.host_game([port: integer])`

```text
engine.host_game([port]) -> true, or false + error   (opens the current world to others)
```

*Defined in `EngineLua.cpp`.*

##### `engine.import_skin(path: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.is_authority()`

```text
engine.is_authority() -> true in singleplayer and when hosting; false when joined to
  someone else's world/server (then their Lua decides, e.g. the weather)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_creative()`

```text
engine.is_creative() and the creative inventory follow the mode's "creative" flag
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_debug_open()`

*Defined in `EngineLua.cpp`.*

##### `engine.is_fluid_source(x: integer, y: integer, z: integer)`

```text
engine.is_fluid_source(x, y, z) -> true for a full source of any fluid
```

*Defined in `Fluids.cpp`.*

##### `engine.is_flying()`

```text
engine.is_flying() / engine.set_flying(on): creative flying (double-tap Jump). Only
---- Shared values: decided by whoever runs the world, seen by every player ----
  someone else's world/server (then their Lua decides, e.g. the weather)
in a game mode that may fly; set_flying returns false otherwise. engine.set_fly_allowed(false) turns
double-tap flying off (e.g. for a parkour map), true turns it back on.
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_hud_visible()`

*Defined in `EngineLua.cpp`.*

##### `engine.is_in_game()`

*Defined in `EngineLua.cpp`.*

##### `engine.is_inventory_open()`

*Defined in `EngineLua.cpp`.*

##### `engine.is_left_handed()`

```text
engine.is_left_handed(): the player's Main Hand setting
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_opaque(x: integer, y: integer, z: integer)`

```text
engine.is_opaque(x, y, z) -> true for a solid block light can't pass (stone, dirt...):
not air, water, plants, leaves or glass. (Grass under one turns to dirt.)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_operator()`

```text
engine.is_operator() -> true in singleplayer and when hosting; on a server, whether you're one of its operators
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_outdoors(x: integer, y: integer, z: integer)`

```text
engine.is_outdoors(x, y, z) -> true if nothing is above (rain reaches it)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_paused()`

```text
Pause menu controls (used by pause_menu.lua)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_placeable(name: string)`

```text
engine.is_placeable(name) -> true for a block that can be put down in the world (false for tools and other flat items, and for unknown names)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_player_operator(name: string)`

*Defined in `ServerLuaApi.h`.*

##### `engine.is_replaceable(x: integer, y: integer, z: integer)`

```text
engine.is_replaceable(x, y, z): air, a fluid or a plant - room to put something
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_scanning_lan()`

```text
engine.is_scanning_lan() -> true while listening for LAN games
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_server()`

```text
engine.is_server() -> false here, true on BlockSmithServer (for mods that run on both)
```

*Defined in `EngineLua.cpp`.*

##### `engine.is_third_person()`

*Defined in `EngineLua.cpp`.*

##### `engine.is_waterlogged(x: integer, y: integer, z: integer)`

```text
engine.is_waterlogged(x, y, z), engine.can_waterlog(x, y, z),
```

*Defined in `BlockStateLua.h`.*

##### `engine.is_world_generator()`

*Defined in `EngineCore.h`.*

##### `engine.item_has_glint(name: string, [meta: string])`

```text
engine.item_has_glint(name [, meta])                 -> true/false: what the engine will draw for that stack
```

*Defined in `ItemGlint.h`.*

##### `engine.join_server(address: string)`

```text
engine.join_server(address) -> true, or false + error (connecting continues in the background)
```

*Defined in `EngineLua.cpp`.*

##### `engine.key_name(key: integer)`

*Defined in `EngineLua.cpp`.*

##### `engine.kick_player(name: string, [reason: string])`

*Defined in `ServerLuaApi.h`.*

##### `engine.list_accessories()`

*Defined in `Accessories.h`.*

##### `engine.list_block_rules()`

*Defined in `BlockRulesLua.h`.*

##### `engine.list_blocks()`

```text
engine.list_blocks() -> { "stone", "dirt", ... } every registered block (and item)
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_fluids()`

```text
engine.list_fluids()       -> { { name, source, flowing, spread, tick, ... }, ... }
```

*Defined in `Fluids.cpp`.*

##### `engine.list_game_modes()`

```text
engine.list_game_modes() -> { "adventure", "creative", ... }
```

*Defined in `GameModesLua.h`.*

##### `engine.list_games()`

```text
engine.list_games() -> { { folder, title, description }, ... }
---- My Servers (server_manager.lua): dedicated servers set up from the game ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_mods()`

```text
engine.list_mods() -> { { id, title, author, description, image, version, depends,
                          source, path, status, error, lua_files, is_folder }, ... }
---- Mods screen (used by mods_menu.lua) ----
status is "loaded", "error" or "not_loaded"
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_mods_for_game(game: string)`

```text
engine.list_mods_for_game(game) -> { { id, title, description, source = "Game"|"Global", required }, ... }
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_server_profiles()`

```text
engine.list_server_profiles() -> { "Survival", "Skyblock", ... }   (folders in servers/)
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_servers()`

```text
engine.list_servers() -> { { name = "Home", address = "192.168.1.20" }, ... }
---- Multiplayer (used by multiplayer.lua and pause_menu.lua) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_shader_packs()`

```text
engine.list_shader_packs() -> { { id, title, author, description, version, game, active }, ... }
---- Shader packs (ShaderPacks.h) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_skins()`

*Defined in `EngineLua.cpp`.*

##### `engine.list_texture_packs()`

```text
engine.list_texture_packs() -> { { id, title, author, description, path, image, images,
                                   replaces, active }, ... }
  The first entry is always the default textures (id = "").
---- Texture packs (used by texture_packs.lua) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.list_world_data([under: string])`

```text
engine.list_world_data("functions")  -> { "functions/custom/hello.mcfunction", ... }  (every file below it)
```

*Defined in `WorldFiles.h`.*

##### `engine.list_worlds()`

```text
engine.list_worlds() -> { { name = "My World", seed = "123" }, ... }  newest first
---- World saves (used by world_select.lua) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.load_animations(path: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.load_cosmetics(game: string, mod: string)`

```text
engine.load_cosmetics(game, mod) -> the mod's cosmetics.lua as a function and its folder, or nil. For the Skins screen on
Skins (Skins.h): engine.list_skins() -> { names } of the PNGs in skins/;  engine.get_skin() -> the picked name ("" = the game's own);
(copies a PNG from anywhere into skins/; it does not pick it). Picking sends it to the server and shows it on your model.
the title screen, which may show a game other than the one the menus were started with (loadfile only reaches that one).
```

*Defined in `EngineLua.cpp`.*

##### `engine.load_model(ref: value, [texture: string], [scale: number])`

```text
engine.load_model(path [, texture [, scale]])
  path    - .json (Bedrock geometry), .bbmodel (a Blockbench project, textures and all) or
            .b3d (Luanti mesh), found in the mod's folder or models/
  texture - image for the model; defaults to the one inside a .bbmodel / named inside a .b3d
  scale   - size multiplier; .b3d models default to 0.1 (10 units = 1 block)
```

*Defined in `EngineLua.cpp`.*

##### `engine.menu_action(id: string)`

```text
engine.menu_action(id) -> true: what a title screen button does: "play" (the world list), "multiplayer", "settings",
"mods", "language", "texturepacks", "update" (the download page of a new version), "quit"
```

*Defined in `EngineLua.cpp`.*

##### `engine.message_player(name: string, text: string, [r: number], [g: number], [b: number])`

*Defined in `ServerLuaApi.h`.*

##### `engine.modpkg_convert(path: string, [opts: table])`

```text
engine.modpkg_convert(zip_path [, opts]) -> { ok, kind, id, out, files, notes = { "what was left out / guessed", ... }, error }
Turns an ordinary .zip (a GitHub download, a resource pack, a loose mod) into a package: finds the mod / texture pack / game
inside, tidies names, leaves out what a package may not hold, fills in the config file's missing lines (ModPackage.h, convertZip).
opts: { keep = true (write <game>/packages/<id>.bsmod, else cache/packages/), kind = "mod"|"texturepack"|"game", id, title, author,
        version, license, description }.  Read-only on the zip; the new package is then judged like any other (engine.modpkg_inspect).
```

*Defined in `EngineLua.cpp`.*

##### `engine.modpkg_inspect(path: string)`

```text
engine.modpkg_inspect(path) -> { ok, kind = "mod" | "texturepack" | "game", id, title, author, version, license, description,
  depends, engine, homepage, sha256, files = { ... }, file_count, bytes, problems = { ... }, warnings = { ... }, installed,
  installed_from_package, installed_version, update = "new" | "update" | "same" | "older" }   (reads the package, writes nothing)
```

*Defined in `EngineLua.cpp`.*

##### `engine.modpkg_install(path: string)`

```text
engine.modpkg_install(path) -> id, kind, or nil + why      engine.modpkg_uninstall(id, kind) -> true, or false + why
```

*Defined in `EngineLua.cpp`.*

##### `engine.modpkg_installed([kind: string])`

```text
engine.modpkg_installed(kind) -> { id = version, ... }     engine.modpkg_pack(id, kind [, out_path]) -> path, or nil + why
```

*Defined in `EngineLua.cpp`.*

##### `engine.modpkg_pack(id: string, [kind: string], [out: string])`

*Defined in `EngineLua.cpp`.*

##### `engine.modpkg_uninstall(id: string, [kind: string])`

*Defined in `EngineLua.cpp`.*

##### `engine.move_ghost(key: string, x: number, y: number, z: number, [alpha: number], [r: number], [gr: number], [b: number])`

```text
engine.move_ghost(key, x, y, z [, alpha [, r, g, b]])   where its lowest corner is (can be fractions: it glides), how see-through
                                                   (0..1, default 0.5) and the colour it leans toward (default blue-white; red: "can't go here")
```

*Defined in `EngineLua.cpp`.*

##### `engine.move_model(id: integer, x: number, y: number, z: number, [yaw: number])`

```text
engine.move_model(id, x, y, z [, yaw])
```

*Defined in `EngineLua.cpp`.*

##### `engine.multiblock_info(x: integer, y: integer, z: integer)`

```text
engine.multiblock_info(x, y, z) -> nil, or { group, part (1-based), facing, complete,
    origin = {x,y,z}, parts = { { part, block, x, y, z, present }, ... } }
```

*Defined in `MultiblockLua.h`.*

##### `engine.my_function(x: integer)`

```text
ModApi - how the engine offers Lua APIs without anyone editing main.cpp.
  A feature is one file in api/modules/ (*.cpp). It registers itself:
      #include "ModApi.h"
      MODAPI_MODULE(my_feature, [](sol::table& engine, modapi::Host& host) {
```

*Defined in `ModApi.h`.*

##### `engine.notify_state_change(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

##### `engine.open_mods_folder([which: string])`

```text
engine.open_mods_folder(["client"]): the mods folder, or "client" = the client mods folder
```

*Defined in `EngineLua.cpp`.*

##### `engine.open_server_profile_folder(profile: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.open_settings()`

```text
engine.open_settings() - from the pause menu (the title screen's Settings button opens it too)
---- Settings (used by settings_menu.lua and pause_menu.lua) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.open_shader_packs_folder()`

*Defined in `EngineLua.cpp`.*

##### `engine.open_texture_packs_folder()`

*Defined in `EngineLua.cpp`.*

##### `engine.open_update_page()`

```text
engine.open_update_page() -> true if the browser was asked to open the new version's
  download page (only on the title-screen pages, and only the checked https link from
  the version file: UpdateCheck.h)
```

*Defined in `EngineLua.cpp`.*

##### `engine.open_url(url: string)`

```text
engine.open_url(url) -> true if it was handed to the player's browser: http(s) addresses of plain URL characters only (WebLink.h);
call it from a click ("Get" in Online content), never on its own
```

*Defined in `EngineLua.cpp`.*

##### `engine.override_block(name: string, props: table)`

```text
engine.override_block(name, { hardness, tool, needs_tool, drops, tool_type, tool_speed,
  in_creative, waterlog, always_wet, current }) - change a block another mod registered (like Luanti's override_item)
```

*Defined in `EngineLua.cpp`.*

##### `engine.pause()`

*Defined in `EngineLua.cpp`.*

##### `engine.pick_file([title: string], [what: string], [ext: string])`

```text
engine.pick_file([title [, what [, ext]]]) -> the full path of the file the player chose in the system's own Open window, or nil
(cancelled) and a reason when there is no such window. Waits for the answer: call it from a click. e.g. engine.pick_file("Choose a skin", "PNG pictures", "png"); several kinds: "bsmod;zip"
```

*Defined in `EngineLua.cpp`.*

##### `engine.ping_server(address: string)`

```text
engine.ping_server(address)   starts checking a server (answer comes within ~5 s)
---- Server list status (multiplayer.lua) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.place_block(x: integer, y: integer, z: integer, name: string, [state: table])`

```text
engine.place_block(x, y, z, block [, state]) -> true: a block with a state at once
```

*Defined in `BlockStateLua.h`.*

##### `engine.place_multiblock(name: string, x: integer, y: integer, z: integer, facing: integer, [extra: integer])`

```text
engine.place_multiblock(name, x, y, z, facing [, extra_meta]) -> true | false, reason
    Puts every part down at once, or none: all cells must be loaded and free (air, water, plants).
    facing 0 north (-Z), 1 east (+X), 2 south (+Z), 3 west (-X): the way the placer looks.
    extra_meta is added to every part's metadata (bits above the facing: a door's hinge...).
```

*Defined in `MultiblockLua.h`.*

##### `engine.play_world(name: string)`

```text
engine.play_world(name) -> true, or false + error message
```

*Defined in `EngineLua.cpp`.*

##### `engine.player_input(name: string)`

```text
engine.player_input(name) -> { forward, back, left, right, jump, sneak, sprint, yaw, pitch } (booleans, degrees) or nil:
the keys that player holds now and where they look. Works for the local player and for joined players (riding uses it).
```

*Defined in `ServerLuaApi.h`.*

##### `engine.player_set_block(name: string, x: integer, y: integer, z: integer, block: string, [meta: integer])`

```text
engine.player_set_block(name, x, y, z, block [, meta]) -> true, or false[, reason to show them]:
changes a block for a joined player with exactly the checks their own edits get (within
reach - with a block of slack, for a 3x3 patch -, spawn protection, can_edit_block).
For server-side actions that must only reward what was really allowed: make the change
first, then give what it yields only when this returns true. It's false (no reason) when
the block and metadata are already exactly that: nothing changed, so nothing was earned.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.product()`

```text
engine.product() -> nil in BlockSmith; in a single-game build what it has:
  { game, title, mods, client_mods, online_content, texture_packs, shader_packs, multiplayer }  (true / false)
Menus use it to leave out the buttons for what isn't there.
```

*Defined in `EngineLua.cpp`.*

##### `engine.push_player(name: string, x: number, y: number, z: number)`

*Defined in `ServerLuaApi.h`.*

##### `engine.quit()`

*Defined in `EngineLua.cpp`.*

##### `engine.quit_to_menu()`

*Defined in `EngineLua.cpp`.*

##### `engine.read_world_data(name: string)`

```text
engine.read_world_data("functions/custom/hello.mcfunction") -> text  (or nil, why)
```

*Defined in `WorldFiles.h`.*

##### `engine.register_accessory(t: table)`

```text
engine.register_accessory{ name = "mymod:top_hat", model = <engine.load_model(...)>, bone = "head",
                           offset = { 0, 32, 0 },       -- where the model's origin goes, in PIXELS of the player model (1 px = 1/16 block)
                           rotation = { 0, 0, 0 },      -- degrees (x, y, z)
                           scale = 1,                   -- or { x, y, z }
                           texture = "top_hat.png" }    -- optional: a picture instead of the model's own (found like any texture)
a session that starts over wears nothing: Equipment::install already cleared the slots
```

*Defined in `Accessories.h`.*

##### `engine.register_block(...)`

```text
engine.register_block("lamp", 1, 1, 0.5, "lamp.png", nil, {
    on_construct     = function(pos) end,                                  -- it was placed (any way)
    after_place_node = function(pos, placer, itemstack) end,               -- a player placed it
    on_place         = function(itemstack, placer, pointed) return true end,-- replaces the normal placing
    on_rightclick    = function(pos, node, clicker, itemstack, pointed) return true end,
    on_punch         = function(pos, node, puncher) end,                   -- left-click (start of digging)
    can_dig          = function(pos, player) return false end,            -- false: it can't be dug
    on_dig           = function(pos, node, digger) return true end,        -- true: you handled the drops
    on_destruct      = function(pos) end,                                  -- about to go
    after_destruct   = function(pos, oldnode) end,                         -- gone
    on_blast         = function(pos) end,                                  -- an explosion reached it
    on_timer         = function(pos, elapsed) return true end,             -- blocks.get_timer(pos):start(secs)
The old engine.register_block(name, r, g, b, texture, overlay, props) form still works.
```

*Defined in `EngineLua.cpp`.*

##### `engine.register_fluid(t: table)`

```text
engine.register_fluid{
    name = "lava",                 -- required
    source = "lava",               -- source block (default: name)
    flowing = "flowing_lava",      -- flowing block (default: none -> source block + metadata)
    spread = 3,                    -- blocks across flat ground, 1..7 (default 7)
    tick = 1.5,                    -- seconds per flow step (default 0.25)
    slope_distance = 2,            -- how far it looks for a drop (default 4)
    infinite = false,              -- 2 sources + gap = new source (default true)
    swimmable = true,              -- players swim in it (default true)
    swim_speed = 1.0,              -- blocks/s while in it (default 2.2)
    ...any other string fields (e.g. bucket = "lava_bucket") are kept and returned by
    engine.list_fluids(), for other mods to use, plus mod_path (the registering mod's folder).
```

*Defined in `Fluids.cpp`.*

##### `engine.register_fluid_reaction(t: table)`

```text
engine.register_fluid_reaction{ fluid = "lava", touching = "water",
                                source_becomes = "obsidian", flowing_becomes = "cobblestone" }
```

*Defined in `Fluids.cpp`.*

##### `engine.register_game_mode(name: string, [def: table])`

```text
engine.register_game_mode(name, { title = "Ghost", from = "survival", ["break"] = false, noclip = true, invisible = true, ... })
```

*Defined in `GameModesLua.h`.*

##### `engine.register_item(...)`

```text
engine.register_item(name, def): a flat item that is never put down: { image = "apple.png", description = ... }
```

*Defined in `EngineLua.cpp`.*

##### `engine.register_item_release(item: string, fn: function)`

```text
engine.register_item_release(item, function(info) ... end)
  The other half of holding right-click with `item` in the hand (a bow, a fishing rod, a spyglass...).
  Called once when the button is let go, or when the hold is broken (another slot, a screen opens).
  info = { item, slot, count, held = seconds the button was held, cancelled = true when it was broken
           rather than let go, sneaking, player = {x,y,z} (feet) }
  The hold starts on the right-click press, before/alongside engine.register_item_use's handler.
  Client-side like register_item_use: send the shot to the server yourself (engine.send_to_server).
```

*Defined in `EngineLua.cpp`.*

##### `engine.register_item_use(item: string, fn: function, [opts: table])`

```text
engine.register_item_use(item, function(pointed) ... end)
  Right-clicking with `item` in the active hotbar slot calls fn instead of placing it.
  pointed = { item, slot, count,
              under = {x,y,z,name} (block looked at, or nil),
              above = {x,y,z}      (the space in front of it),
              fluid = {x,y,z,name,source} (water looked at first, or nil),
              player = {x,y,z} (feet) }
  Return true when the click was used (false lets the block be placed as normal).
  Optional third argument { cooldown = seconds }: after a use that returned true the item is on cooldown (see hotbar.set_cooldown).
```

*Defined in `EngineLua.cpp`.*

##### `engine.register_model(name: string, model: value)`

```text
engine.register_model(name, model): name a model once, then give it to blocks and entities as model = "name".
  model: a file path (.json Bedrock/Minecraft block model, .bbmodel, .b3d), or a table written in the code:
    { elements = { { from = {0,0,0}, to = {16,8,16}, faces = { up = {uv = {0,0,16,16}, texture = "#0"} } } },
      textures = { ["0"] = "my_block" } }                          -- Minecraft block-model style
    { bones = { { name = "main", cubes = { { origin = {-8,0,-8}, size = {16,8,16}, uv = {0,0} } } } } } -- Bedrock style
```

*Defined in `EngineLua.cpp`.*

##### `engine.register_multiblock(name: string, def: table)`

```text
engine.register_multiblock(name, { parts = { { block = "bed_foot" }, { block = "bed_head", forward = 1 } } })
    Register the blocks first. The first part is the anchor: where the group is placed, and the
    cell the others are measured from. A part: block, right / up / forward (cells, default 0),
    meta_mask / meta_value (which metadata bits tell it from another part using the same block).
```

*Defined in `MultiblockLua.h`.*

##### `engine.register_player_model(t: table)`

```text
engine.register_player_model{ name, model, user_skins = true }   a body players may choose
```

*Defined in `Accessories.h`.*

##### `engine.reload_mods()`

```text
engine.reload_mods() -> true, or false + why: saves the world, starts every mod again
from scratch and opens the world again where you were (a mod developer's "apply my
changes"). Only in your own world, with nobody else connected.
```

*Defined in `EngineLua.cpp`.*

##### `engine.remove_block_rule(id: string)`

```text
engine.remove_block_rule(id)  -> bool          engine.list_block_rules() -> { { id, builtin, priority, words, ... }, ... }
```

*Defined in `BlockRulesLua.h`.*

##### `engine.remove_model(id: integer)`

*Defined in `EngineLua.cpp`.*

##### `engine.request_harvest(item: string, x: integer, y: integer, z: integer)`

```text
engine.request_harvest(item, x, y, z) -> true if asked: joined to a server, asks it to use
  `item` (the scythe) on that block. The server works out what that does from its own
  world, checks the player may change those blocks, and makes the change and whatever it
  yields together (its mods' on_player_harvest). Nothing happens here; the blocks and
  items arrive from the server. Not joined: false (the game does it itself).
```

*Defined in `EngineLua.cpp`.*

##### `engine.reset_block_rules()`

```text
engine.reset_block_rules()                     the engine's starting rules again
```

*Defined in `BlockRulesLua.h`.*

##### `engine.reset_keybinds()`

*Defined in `EngineLua.cpp`.*

##### `engine.reset_player_params()`

```text
engine.reset_player_params(): back to the engine's own numbers
```

*Defined in `ServerLuaApi.h`.*

##### `engine.respawn_player([x: number], [y: number], [z: number], [dimension: string])`

```text
engine.respawn_player(x, y, z): back to a spawn point. When joined, the server
moves you to its spawn instead (the coordinates are ignored).
Like Minecraft, respawning is in the overworld (wherever you died), unless `dimension`
says otherwise (a respawn anchor's): engine.respawn_player(x, y, z [, dimension])
```

*Defined in `EngineLua.cpp`.*

##### `engine.resume()`

*Defined in `EngineLua.cpp`.*

##### `engine.rotate_block(x: integer, y: integer, z: integer, [turns: integer])`

```text
engine.rotate_block(x, y, z [, turns]) -> true: stairs and mirrors a quarter turn clockwise
    seen from above (turns may be negative); logs lying down swap X and Z
```

*Defined in `BlockStateLua.h`.*

##### `engine.save_server_profile(profile: string, settings: table)`

```text
engine.save_server_profile(name, settings) -> true, or false + error
```

*Defined in `EngineLua.cpp`.*

##### `engine.save_servers(list: table)`

```text
engine.save_servers(list)
```

*Defined in `EngineLua.cpp`.*

##### `engine.save_world()`

*Defined in `EngineLua.cpp`.*

##### `engine.schedule_tick(x: integer, y: integer, z: integer, delay: number, [priority: integer])`

*Defined in `BlockUpdates.h`.*

##### `engine.scheduled_tick(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

##### `engine.send_chat(text: string)`

```text
engine.send_chat(text) -> sends a chat message to everyone (multiplayer only). True if sent.
```

*Defined in `EngineLua.cpp`.*

##### `engine.send_to_all(channel: string, data: value)`

```text
engine.send_to_all(channel, data) -> how many players got it (everyone online, the host too)
```

*Defined in `ServerLuaApi.h`.*

##### `engine.send_to_player(name: string, channel: string, data: value)`

```text
engine.send_to_player(name, channel, data) -> true if they're online: a message for that
player's game (its on_server_message(channel, data)). data is text; numbers are turned
into text. channel: letters, digits and _ : . - , your mod's name first ("hud").
```

*Defined in `ServerLuaApi.h`.*

##### `engine.send_to_server(channel: string, data: value)`

```text
engine.send_to_server(channel, data) -> true if sent: a message for the server's mods
(their on_mod_message(name, channel, data)). In singleplayer, or when hosting, this
game is the server: its own on_mod_message gets it (next frame), with your name.
data is text (numbers become text); at most 4 KB; a flood is dropped by the server.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_accessory(slot: string, [name: string])`

```text
engine.set_accessory("hat", "mymod:top_hat")   put it on (in the slot "hat": one accessory per slot, you choose the slot names)
```

*Defined in `Accessories.h`.*

##### `engine.set_active_world(name: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_ambient_occlusion(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_armor_bones(slot: string, names: table)`

```text
engine.set_armor_bones("head", { "head" })     which bones of the model a slot covers (defaults for the Craft & Ruin player)
```

*Defined in `Equipment.h`.*

##### `engine.set_armor_inflate(slot: string, v: number)`

*Defined in `Equipment.h`.*

##### `engine.set_armor_models(outer: value, [inner: value])`

```text
engine.set_armor_models(engine.load_model("models/armor_outer.json"), engine.load_model("models/armor_inner.json"))
```

*Defined in `Equipment.h`.*

##### `engine.set_attack_speed(item: string, perSecond: number)`

```text
engine.set_attack_speed(item, hits_per_second): turns the attack cooldown on (AttackCharge.h). "" is an empty
hand and everything not listed; 0 takes an item off the list.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_block(...)`

*Defined in `EngineCore.h`.*

##### `engine.set_block_crack(key: string, x: integer, y: integer, z: integer, progress: number, [seconds: number])`

```text
engine.set_block_crack(key, x, y, z, progress [, seconds]) - show the digging cracks on a block (progress
  0..1) for `seconds` (default 1); progress <= 0 takes it away. Only this player sees it.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_block_data(x: integer, y: integer, z: integer, data: value)`

```text
engine.set_block_data(x, y, z, data or nil) -> true   replaces everything; nil (or an empty table) removes it.
    Numbers and booleans in `values` are saved as text. Too much is cut: 24 values (keys 32 bytes, values 256),
    6 lists of up to 64 slots, item names 64 bytes, a stack up to 4096, stack meta 128 bytes.
```

*Defined in `BlockDataLua.h`.*

##### `engine.set_block_frames(block: string, list: table, fps: number)`

```text
engine.set_block_frames("mod:belt", { "belt_f0", "belt_f1", ... }, frames_per_second)   names from engine.register_model
```

*Defined in `BlockFrames.h`.*

##### `engine.set_block_meta(x: integer, y: integer, z: integer, blockName: string, meta: integer)`

```text
engine.set_block_meta(x, y, z, name, meta): block and metadata in one change
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_block_name_display(on: boolean)`

```text
engine.set_block_name_display(on): the name of the block pointed at, and of the held
  item after switching (on by default). engine.get_block_description(name) -> "Oak Log"
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_block_skin(x: integer, y: integer, z: integer, skin: value)`

```text
engine.set_block_skin(x, y, z, "stone" or nil) -> true   (block skin / camouflage: the block there is drawn as that plain
    full block while it stays itself; nil takes the skin off. Kept in the first front line of the block's text.)
```

*Defined in `BlockTextLua.h`.*

##### `engine.set_block_spin(x: integer, y: integer, z: integer, ax: number, ay: number, az: number, rate: number, [offset: number])`

```text
engine.set_block_spin(x, y, z, ax, ay, az, degrees_per_second [, offset_degrees])   it turns about the world axis (ax,ay,az) through the block's middle
```

*Defined in `BlockSpin.h`.*

##### `engine.set_block_state(x: integer, y: integer, z: integer, state: table)`

```text
engine.set_block_state(x, y, z, { facing = ..., upside_down = ..., shape = ..., axis = ...,
    half = ..., waterlogged = ... }) -> true   (only what's given changes; the block stays).
    shape = "auto" goes back to joining with the stairs around it.
```

*Defined in `BlockStateLua.h`.*

##### `engine.set_block_text(x: integer, y: integer, z: integer, text: value)`

```text
engine.set_block_text(x, y, z, text or nil) -> true   (where the world runs: any text, any
    block - a mod's own label; nil removes it)
```

*Defined in `BlockTextLua.h`.*

##### `engine.set_bone_aliases(model: value, names: table)`

*Defined in `Accessories.h`.*

##### `engine.set_camera_mode(mode: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_client_setting(key: string, value: value)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_clipboard(text: string)`

```text
engine.set_clipboard(text): puts text on this computer's clipboard
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_creative(on: boolean)`

```text
engine.set_creative(bool) / engine.is_creative()
  creative: blocks break instantly, placing is free, the creative menu opens
  survival: hold to dig (hardness, tools), placing uses up the stack, no creative menu
  On a server, the server decides (only its operators can change modes): switching to
  anything but the mode the server gave you is refused and returns false.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_dig_crack_texture(path: string, [stages: integer])`

```text
engine.set_dig_crack_texture(file, stages): the crack drawn on a block being dug, a
  vertical strip of `stages` square pictures (first stage at the top), like
  Minecraft's destroy stages. "" goes back to the plain darkening box.
  Leave out `stages` to count them from the picture (height / width), like Luanti's
  crack_anylength.png - which the engine also uses by itself if the game has one.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_dig_delay(seconds: number, [instant: number])`

```text
engine.set_dig_delay(seconds [, instant_seconds]) - the pause before the next block can be dug: after an
  ordinary block, and after one that breaks at once (both 0.25 unless changed)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_dig_speed(factor: number)`

```text
engine.set_dig_speed(factor) - this player digs that many times as fast (1 = normal)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_entity_reach(blocks: number)`

```text
engine.set_entity_reach(blocks): how far this player can hit or use an entity (default 4.5; 1 .. 6)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_first_person_arm(t: table)`

```text
engine.set_first_person_arm({ right = "bone", left = "bone", color = { r, g, b } }):
which bone of g_PlayerModel is the arm shown when the hand is empty (with everything
attached to it), and the colour of the plain arm used if the model has none
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_first_person_hand(on: boolean)`

```text
engine.set_first_person_hand(on): show the held block / arm in first person (default on)
---- Survival building blocks (mods/survival uses these; any game can) ----
  creative: blocks break instantly, placing is free, the creative menu opens
  survival: hold to dig (hardness, tools), placing uses up the stack, no creative menu
  On a server, the server decides (only its operators can change modes): switching to
  anything but the mode the server gave you is refused and returns false.
---- First-person hand (FirstPerson.h) ----
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_first_person_offset([x: number], [y: number], [z: number], [pitch: number], [yaw: number], [roll: number], [offhand: boolean])`

```text
engine.set_first_person_offset(x, y, z [, pitch, yaw, roll [, offhand]]): move what is in the hand (or, with
offhand = true, in the other one) from where it rests; no arguments puts the main hand back
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_fluid_settling(on: boolean)`

```text
engine.set_fluid_settling(true): in newly generated terrain, renewable fluids (water) flow into any
```

*Defined in `Fluids.cpp`.*

##### `engine.set_fly_allowed(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_flying(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_footstep_distance(blocks: number)`

```text
engine.set_footstep_distance(blocks): how far you walk between footstep sounds (1.3)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_fov(fov: number)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_game_mode(name: string)`

*Defined in `GameModesLua.h`.*

##### `engine.set_game_mode_block_allowed(what: string, block: string, [on: boolean])`

```text
engine.set_game_mode_block_allowed("break" | "place", block, on)
```

*Defined in `GameModesLua.h`.*

##### `engine.set_game_mode_blocks(t: table)`

```text
engine.set_game_mode_blocks{ break = { "glass", "flower_red" }, place = { "torch" } }   what adventure-style modes may dig / place
```

*Defined in `GameModesLua.h`.*

##### `engine.set_ghost(key: string, region: value)`

```text
engine.set_ghost(key, region) / engine.move_ghost(key, x, y, z [, alpha [, r, g, b]]) / engine.clear_ghost(key) / engine.clear_ghosts()
before anything is changed. Turn it by giving a turned region (region:rotate(90)). Up to 64 ghosts.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_glint(t: table)`

```text
engine.set_glint{ color = {0.55, 0.25, 1.0}, strength = 0.4, speed = 1.0 }   the look (all optional; these are the defaults)
```

*Defined in `ItemGlint.h`.*

##### `engine.set_hand_hidden(on: boolean)`

```text
engine.set_hand_hidden(on): no first-person hands or held items (rowing, say)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_held_item_raised(on: boolean, [offhand: boolean])`

```text
engine.set_held_item_raised(on [, offhand]): what you hold is being raised (a guard): others see the item's
item_display.third_person_raised pose
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_hud_visible(on: boolean)`

```text
engine.set_hud_visible(on) / engine.is_hud_visible(): the HUD, crosshair and hand (F1)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_icon_turn(turn: value, [block: string])`

```text
engine.set_icon_turn(turn) - which way block icons (hotbar, inventory, every screen) are turned:
  vertical strip of `stages` square pictures (first stage at the top), like
  Minecraft's destroy stages. "" goes back to the plain darkening box.
  Leave out `stages` to count them from the picture (height / width), like Luanti's
  crack_anylength.png - which the engine also uses by itself if the game has one.
  ordinary block, and after one that breaks at once (both 0.25 unless changed)
"left" = the engine's own view (a block's +Z face on the left), "right" = that face on the
right, or any number of degrees. engine.set_icon_turn(turn, block) turns that one block's icon further
(180 shows a face on its -Z side). engine.get_icon_turn() -> degrees. All back on leaving a world.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_inventory_open(open: boolean)`

```text
engine.set_inventory_open(bool) / engine.is_inventory_open(): a mod's inventory screen
  (frees the mouse while open; clicks go to handle_inventory_click)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_item_glint(name: string, [on: boolean])`

```text
engine.set_item_glint("golden_apple", true)          every golden apple shimmers (false turns it off again)
```

*Defined in `ItemGlint.h`.*

##### `engine.set_item_picture(item: string, [other: string])`

```text
engine.set_item_picture(item [, other]): while set, this player sees `item` (hotbar, inventory, hand) with
the picture of the item `other`; without `other` it has its own again
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_keybind(action: string, key: integer)`

```text
engine.set_keybind(action, key) -> true, or false + reason
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_last_address(address: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_look(key: string, [value: string])`

*Defined in `EngineLua.cpp`.*

##### `engine.set_mainhand_view_hidden(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_mod_enabled(id: string, on: boolean)`

```text
engine.set_mod_enabled(id, on) -> true, or false + reason: on by default for the selected
  game's worlds (a world's own choice wins). Applies when a world is opened.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_mod_keybind(mod: string, id: string, key: integer)`

```text
engine.set_mod_keybind(mod, id, key) -> true, or false + reason
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_model_replacement(model: string, [other: string])`

```text
engine.set_model_replacement(model, other): creatures using `model` are drawn with `other` in THIS game
(a player's own preference: nobody else sees it). Without `other` it goes back to the real one.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_model_transform(id: integer, t: table)`

```text
engine.set_model_transform(id, { pitch = degrees, stretch = {x, y, z}, glow = true })  (fields left out keep)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_model_visible(id: integer, visible: boolean)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_moon_texture(path: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_offhand_view_hidden(on: boolean)`

```text
engine.set_offhand_view_hidden(on): the off hand and what it holds are left out of your own view (a game
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_outline(key: string, a: value, b: value, color: value)`

```text
engine.set_outline(key, p1, p2 [, color]): an outline box drawn round the blocks from p1 to
p2 (positions { x, y, z }, corners included, in any order) in this game - a selection, a
plot, a build site. Seen faintly through walls. color "#rrggbb" or { r, g, b [, a] } (0..1),
default white. Setting the same key again moves it. Up to 64 at once.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_picture(name: string, w: integer, h: integer, pixels: string)`

```text
engine.set_picture(name, width, height, pixels): makes or replaces a picture this game draws with,
from width * height * 4 bytes of red, green, blue, alpha (rows from the top). The name starts with "@".
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_place_repeat(seconds: number)`

```text
engine.set_place_repeat(seconds): holding right-click places / uses again this often
(Minecraft: 0.2). 0 = one per click.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_controls(t: table)`

```text
engine.set_player_controls{ move = bool, jump = bool, sprint = bool, sneak = bool }
  e.g. sprint = false when hungry, everything false while dead. Missing = unchanged.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_dimension(name: string, dimension: string, [x: number], [y: number], [z: number])`

```text
engine.set_player_dimension(name, dimension [, x, y, z]) -> true: they're now in that
dimension at x, y, z (its world is loaded first; no position: its `spawn`).
on_player_change_dimension runs.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_gliding(name: string, on: boolean)`

```text
engine.set_player_gliding(name, on): gliding on wings (looking steers; ends on landing or in a fluid).
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_hidden(on: boolean, [keepSkin: boolean])`

```text
engine.set_player_hidden(on) - this player's body and hand are drawn for nobody (armour and held things still show)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_look(yaw: number, pitch: number)`

```text
engine.set_player_look(yaw, pitch): where the player looks, in degrees (yaw -90 = north,
  -Z; 0 = east, +X; pitch 90 = straight up). engine.get_player_look() -> yaw, pitch
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_mode(name: string, mode: string)`

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_model([name: string])`

```text
engine.set_player_model(name or nil): which body this player is seen with (told to everyone)
```

*Defined in `Accessories.h`.*

##### `engine.set_player_name(name: string)`

```text
engine.set_player_name(name) -> true, or false + error
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_operator(name: string, op: boolean)`

```text
engine.set_player_operator(name, true|false) - let a joined player use operator commands, until they leave
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_params(t: table)`

```text
engine.set_player_params{ walk = 4.3, sprint = 7, sneak = 1.3, fly = 10.9, fly_sprint = 21.6, fly_vertical = 7.5,
  fly_glide = 12, jump = 8, gravity = 22, water_gravity = 4, water_drag = 0.85, swim_up = 4, swim_down = 3,
  surface_kick = 6.5, step_height = 0.6 }: the numbers behind how every player moves (PlayerMovement.h). Only the
fields you give change. Out-of-range values are cut to the allowed range. The server's values are sent to joined players,
so everybody moves the same way. Returns the values now in force. (mods/base/player_params.lua sets the game's defaults.)
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_password(password: string)`

```text
engine.set_player_password(password) - "" removes it. Only a hash is stored (settings.txt),
and it never leaves this PC: servers get a per-server challenge answer instead (Auth.h),
which protects your name there (Settings > Player) and is no use on any other server.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_player_physics(name: string, [t: table])`

```text
engine.set_player_physics(name, { speed = 1, jump = 1, gravity = 1, swim = 1 }): multipliers for how that player moves
(the effects library uses it). Missing fields are 1. Works for the host / single player and for joined players.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_player_position(x: number, y: number, z: number)`

```text
engine.set_player_position(x, y, z) -> true; false when joined to a server
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_pvp(t: table)`

```text
engine.set_pvp{ reach = 4.5, min_interval = 0.25 }: how far a player can hit (blocks) and the least time between
one player's hits (seconds). Whether a hit does anything is on_player_hit's business.
```

*Defined in `ServerLuaApi.h`.*

##### `engine.set_server_setting(id: string, value: string)`

```text
engine.set_server_setting(id, value) -> true, or false + error. Applies straight away
while hosting (the port only next time you host).
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_shader_pack(id: string)`

```text
engine.set_shader_pack(id) -> true, or false + the reason (a compile error). "" = none. Applies at once.
(the player's choice, like the lighting: only a click in Settings changes it - mods can't, a server's included)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_shader_pack_option(id: string, value: number)`

```text
engine.set_shader_pack_option(id, value): changes it at once (from a click in Settings, like set_shader_pack)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_shared(key: string, value: string)`

```text
engine.set_shared(key, value) -> true; false when joined (only the server sets them)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_skin([name: string])`

```text
engine.set_skin(name or nil) -> true, or false when there is no such skin;  engine.import_skin(path) -> name, or nil and why
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_smooth_lighting(on: boolean)`

```text
engine.set_smooth_lighting(on) / engine.set_ambient_occlusion(on): how chunks are shaded
(both on by default). Every chunk is redrawn.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_storage(...)`

*Defined in `EngineCore.h`.*

##### `engine.set_sun_texture(path: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.set_texture_pack(id: string)`

```text
engine.set_texture_pack(id) -> true, or false + reason. "" = default. Applies immediately.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_texture_packs(list: table)`

```text
engine.set_texture_packs({ id, ... }) -> true, or false + reason: several at once, the first one wins. {} = default.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_texture_replacement(texture: string, [other: string])`

```text
engine.set_texture_replacement(texture, other): the same for a creature's skin
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_third_person_crosshair(on: boolean)`

```text
engine.set_third_person_crosshair(on): whether the crosshair shows with the camera behind the player (on)
showing that item some other way, such as a small map in the corner)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_third_person_item(on: boolean, [r: string], [l: string])`

```text
engine.set_third_person_item(on [, right_bone [, left_bone]]): show what's held in the
player model's hand in F5 (default on), and which bone is the hand (its bottom end)
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_title_labels(labels: table)`

```text
engine.set_title_labels({ singleplayer = "...", multiplayer = ..., settings = ..., credits = ...,
  quit = ..., texturepacks = ..., mods = ... }): the words on the title screen's buttons
  (what the language support, lang.lua, uses). Names not given keep their text.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_ui_setting(key: string, [value: string])`

```text
engine.set_ui_setting(key, value) (nil removes it). Keys: a-z, 0-9, _ (up to 32);
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_video_setting(id: string, value: integer)`

```text
engine.set_video_setting(id, value) -> true, or false + reason. Applies immediately.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_voice_output_device(name: string)`

```text
engine.set_voice_output_device(name) -> true, or false + why. "" = the game's own device. Remembered.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_waterlogged(x: integer, y: integer, z: integer, on: boolean)`

```text
engine.set_waterlogged(x, y, z, bool) -> true if it changed
```

*Defined in `BlockStateLua.h`.*

##### `engine.set_world_mod(worldName: string, id: string, [on: boolean])`

```text
engine.set_world_mod(world, id, on) -> true, or false + reason. on = true / false, or
  nil to follow the game's default again. Used the next time the world is opened.
```

*Defined in `EngineLua.cpp`.*

##### `engine.set_worn(slot: string, [texture: string])`

```text
engine.set_worn("head", "iron_layer_1.png")    this player wears that picture on the head ("" or nil takes it off)
```

*Defined in `Equipment.h`.*

##### `engine.show_ghost(key: string, on: boolean)`

```text
engine.show_ghost(key, on) hides or shows it without losing it. engine.has_ghost(key): a see-through copy of a region (Ghost.h), in this game only: placing a build, seen moving and turning
```

*Defined in `EngineLua.cpp`.*

##### `engine.start_game()`

*Defined in `EngineLua.cpp`.*

##### `engine.start_server_profile(profile: string)`

```text
engine.start_server_profile(name) -> true, or false + error (opens the server's window)
```

*Defined in `EngineLua.cpp`.*

##### `engine.stop_hosting()`

*Defined in `EngineLua.cpp`.*

##### `engine.stop_server_profile(profile: string)`

*Defined in `EngineLua.cpp`.*

##### `engine.swing_hand()`

```text
engine.swing_hand(): play the hand swing (e.g. when a mod's item is used)
```

*Defined in `EngineLua.cpp`.*

##### `engine.take_dropped_package()`

```text
engine.take_dropped_package() -> path or nil: a .bsmod dropped on the window (once)
```

*Defined in `EngineLua.cpp`.*

##### `engine.take_world_error()`

```text
engine.take_world_error() -> why the last world was closed or couldn't be opened, once
  (e.g. its world generator failed), else nil
```

*Defined in `EngineLua.cpp`.*

##### `engine.teleport_player(name: string, x: number, y: number, z: number)`

*Defined in `ServerLuaApi.h`.*

##### `engine.tick_control(t: table)`

*Defined in `BlockUpdates.h`.*

##### `engine.tick_info()`

*Defined in `BlockUpdates.h`.*

##### `engine.update_limits(t: table)`

*Defined in `BlockUpdates.h`.*

##### `engine.update_neighbors(x: integer, y: integer, z: integer)`

*Defined in `BlockUpdates.h`.*

##### `engine.without_updates(fn: function, ...)`

*Defined in `BlockUpdates.h`.*

##### `engine.write_schematic_file(name: string, text: string)`

```text
engine.write_schematic_file(name, text) -> true, path  (or false, why): schematics/<game>/<name>.json, the
one place a mod may write a file, so a build can be shared or shipped with a game
```

*Defined in `EngineLua.cpp`.*


### Entity methods

##### `self:add_velocity(x, y, z)`

*Defined in `EntityLua.h`.*

##### `self:attach_to(parent, x, y, z, follow_yaw)`

```text
Attach to another entity (it then rides along; offset x = forwards, y = up, z = right, turned with the parent). detach() frees it.
```

*Defined in `EntityLua.h`.*

##### `self:can_see(x, y, z)`

```text
Can it see that point? (a ray from its eyes through the blocks)
```

*Defined in `EntityLua.h`.*

##### `self:can_see_player(name)`

```text
Can it see that player's head?
```

*Defined in `EntityLua.h`.*

##### `self:damage(amount, attacker)`

```text
Hurts it like a hit (red flash, knockback away from the attacker if given); 0 health = it dies
```

*Defined in `EntityLua.h`.*

##### `self:detach()`

*Defined in `EntityLua.h`.*

##### `self:distance_to(x, y, z)`

*Defined in `EntityLua.h`.*

##### `self:find_land(radius)`

```text
The nearest dry land it can get to (x, y, z), or nil. (wander already heads there when it's
in water.)
```

*Defined in `EntityLua.h`.*

##### `self:get_animation()`

*Defined in `EntityLua.h`.*

##### `self:get_attached()`

*Defined in `EntityLua.h`.*

##### `self:get_children()`

*Defined in `EntityLua.h`.*

##### `self:get_dimension()`

*Defined in `EntityLua.h`.*

##### `self:get_health()`

```text
Health
```

*Defined in `EntityLua.h`.*

##### `self:get_held_item()`

*Defined in `EntityLua.h`.*

##### `self:get_hitbox_scale()`

*Defined in `EntityLua.h`.*

##### `self:get_max_health()`

*Defined in `EntityLua.h`.*

##### `self:get_model()`

*Defined in `EntityLua.h`.*

##### `self:get_offhand_item()`

*Defined in `EntityLua.h`.*

##### `self:get_pos()`

```text
Where it is, and moving it
```

*Defined in `EntityLua.h`.*

##### `self:get_rotation()`

*Defined in `EntityLua.h`.*

##### `self:get_scale()`

*Defined in `EntityLua.h`.*

##### `self:get_velocity()`

*Defined in `EntityLua.h`.*

##### `self:get_worn(slot)`

*Defined in `EntityLua.h`.*

##### `self:get_yaw()`

*Defined in `EntityLua.h`.*

##### `self:go_to(x, y, z, speed)`

```text
Finds a way there (round trees and walls, up 1-block steps, never through gaps it can't
fit) and follows it. Fine to call every tick: it only plans again when the goal moves.
Returns false if there's no way at all.
```

*Defined in `EntityLua.h`.*

##### `self:is_alive()`

*Defined in `EntityLua.h`.*

##### `self:is_blocked()`

```text
Walked into something it couldn't step or jump over (this tick)
```

*Defined in `EntityLua.h`.*

##### `self:is_in_water()`

*Defined in `EntityLua.h`.*

##### `self:is_moving()`

*Defined in `EntityLua.h`.*

##### `self:is_on_ground()`

*Defined in `EntityLua.h`.*

##### `self:look_at(x, z)`

```text
Turns to face a point (yaw only)
```

*Defined in `EntityLua.h`.*

##### `self:nearest_player(max)`

```text
Nearby players and entities
```

*Defined in `EntityLua.h`.*

##### `self:path_state()`

```text
"following", "arrived", "partial" (got as near as it could), "stuck" or "none"
```

*Defined in `EntityLua.h`.*

##### `self:remove()`

*Defined in `EntityLua.h`.*

##### `self:set_animation(name, speed, loop)`

```text
Looks
```

*Defined in `EntityLua.h`.*

##### `self:set_bone_rotation(bone, x, y, z)`

```text
Turns one bone of the model by this much (degrees), on top of whatever animation plays; 0, 0, 0 lets go
```

*Defined in `EntityLua.h`.*

##### `self:set_dimension(dim, x, y, z)`

*Defined in `EntityLua.h`.*

##### `self:set_glowing(on)`

```text
A colour washed over the model, each 0..1; a = how much (1, 1, 1, 0.7 is a white flash). a = 0 or nothing takes it off.
```

*Defined in `EntityLua.h`.*

##### `self:set_health(h)`

*Defined in `EntityLua.h`.*

##### `self:set_held_item(item)`

*Defined in `EntityLua.h`.*

##### `self:set_hitbox_scale(f)`

*Defined in `EntityLua.h`.*

##### `self:set_max_drop(blocks)`

```text
self:set_max_drop(blocks): how far down its paths will jump (nil: the type's own max_drop, 3 unless it says)
```

*Defined in `EntityLua.h`.*

##### `self:set_model(model, texture)`

```text
A model / texture just for this one (file names like the type's own; nil keeps what it has, "" goes back to the type's)
```

*Defined in `EntityLua.h`.*

##### `self:set_nametag(text)`

*Defined in `EntityLua.h`.*

##### `self:set_offhand_item(item)`

```text
the other hand: "item@bone", where bone is the model's arm that does not hold the first item
```

*Defined in `EntityLua.h`.*

##### `self:set_persistent(on)`

```text
self:set_persistent(true): a mob that would despawn stays, and is saved with the world
```

*Defined in `EntityLua.h`.*

##### `self:set_pos(x, y, z)`

*Defined in `EntityLua.h`.*

##### `self:set_rotation(pitch, roll)`

*Defined in `EntityLua.h`.*

##### `self:set_scale(f, hitbox)`

```text
Per-instance look: a size factor on the model (0.5 = a baby; the hitbox stays the type's), and a tilt in degrees
set_scale(f, true) scales the hitbox too (a baby is smaller to hit and fits through gaps); set_scale(f) only the model
```

*Defined in `EntityLua.h`.*

##### `self:set_tint(r, g, b, a)`

*Defined in `EntityLua.h`.*

##### `self:set_velocity(x, y, z)`

*Defined in `EntityLua.h`.*

##### `self:set_worn(slot, picture)`

*Defined in `EntityLua.h`.*

##### `self:set_yaw(deg)`

*Defined in `EntityLua.h`.*

##### `self:stop()`

*Defined in `EntityLua.h`.*

##### `self:walk(speed)`

```text
Walks forward (the way it faces) at `speed` blocks/s; 0 stops. Jumps 1-block steps.
```

*Defined in `EntityLua.h`.*

##### `self:walk_to(x, z, speed, near)`

```text
Turns towards a point and walks there; true once it's within `near` blocks
```

*Defined in `EntityLua.h`.*

##### `self:wander(radius, speed)`

```text
Walks to a random spot it can reach within `radius` blocks; false if none was found
```

*Defined in `EntityLua.h`.*


### `entities`

##### `entities.apply(slot, name, level)`

*Defined in `ToolsLua.h`.*

##### `entities.can_apply(target, name, level)`

*Defined in `ToolsLua.h`.*

##### `entities.can_apply_meta(meta, tool_name, name, level)`

*Defined in `ToolsLua.h`.*

##### `entities.clear(slot)`

*Defined in `ToolsLua.h`.*

##### `entities.damage_player(name, amount, reason)`

```text
entities.damage_player(name, amount [, reason]), entities.drop_item(item, count, x, y, z)
```

*Defined in `EntityLua.h`.*

##### `entities.describe(slot)`

*Defined in `ToolsLua.h`.*

##### `entities.drop_item(item, count, x, y, z)`

*Defined in `EntityLua.h`.*

##### `entities.exists(name)`

*Defined in `ToolsLua.h`.*

##### `entities.find_path(name, x1, y1, z1, x2, y2, z2)`

*Defined in `EntityLua.h`.*

##### `entities.get(name)`

```text
entities.get(id), entities.get_all([name]), entities.in_radius(x, y, z, r [, name])
```

*Defined in `ToolsLua.h`.*

##### `entities.get_all(name)`

*Defined in `EntityLua.h`.*

##### `entities.get_attack_damage(item, player)`

```text
entities.get_attack_damage(item, player) -> damage   (replace it to change weapons)
```

*Defined in `EntityLua.h`.*

##### `entities.get_data(slot, name, key)`

*Defined in `ToolsLua.h`.*

##### `entities.get_players()`

```text
entities.get_players() -> { {name=, x=, y=, z=}, ... }
```

*Defined in `EntityLua.h`.*

##### `entities.harvest_bonus(slot)`

*Defined in `ToolsLua.h`.*

##### `entities.has(slot, name)`

*Defined in `ToolsLua.h`.*

##### `entities.has_type(tool_name, slot, kind)`

*Defined in `ToolsLua.h`.*

##### `entities.in_radius(x, y, z, r, name)`

*Defined in `EntityLua.h`.*

##### `entities.items_near(x, y, z, r)`

```text
The dropped items lying within r: { { id =, item =, count =, x =, y =, z = }, ... } (the authority only)
```

*Defined in `EntityLua.h`.*

##### `entities.level(slot, name)`

*Defined in `ToolsLua.h`.*

##### `entities.line_of_sight(x1, y1, z1, x2, y2, z2)`

*Defined in `EntityLua.h`.*

##### `entities.list(tool_name)`

*Defined in `ToolsLua.h`.*

##### `entities.move_box(dimension, x, y, z, width, height, dx, dy, dz, step)`

```text
A walkable route for a kind of entity: { {x=,y=,z=}, ... } and whether it reaches the end
Moves a free box through the blocks (the physics library uses it): feet position, width, height, the move, and the
ledge height it climbs. Returns the new position and what stopped it.
```

*Defined in `EntityLua.h`.*

##### `entities.nearest_player(x, y, z, max)`

```text
entities.nearest_player(x, y, z [, max]) -> name, x, y, z, distance
```

*Defined in `EntityLua.h`.*

##### `entities.of(slot)`

*Defined in `ToolsLua.h`.*

##### `entities.read(meta)`

```text
the stack's data text <-> { name = level }
```

*Defined in `ToolsLua.h`.*

##### `entities.register(name, def)`

```text
entities.register(name, def)        a kind of mob (hitbox, health, model, on_step, ...)
The friendly API
```

*Defined in `EntityLua.h`.*

##### `entities.register_on_apply(fn)`

*Defined in `ToolsLua.h`.*

##### `entities.remove(slot, name)`

*Defined in `ToolsLua.h`.*

##### `entities.roll(tool_name, power, random)`

```text
What an enchanting table could offer for a tool at a given power: enchantments that fit, picked by weight, each at the
highest level whose cost the power covers. `random` is a function(n) -> 1..n (math.random by default).
```

*Defined in `ToolsLua.h`.*

##### `entities.roman(n)`

*Defined in `ToolsLua.h`.*

##### `entities.set_data(slot, name, key, value)`

*Defined in `ToolsLua.h`.*

##### `entities.spawn(name, x, y, z, data)`

```text
entities.spawn(name, x, y, z [, data]) -> self    (the authority only; nil elsewhere)
```

*Defined in `EntityLua.h`.*

##### `entities.take_item(id)`

```text
Takes one of a dropped item away (a mob picking it up)
```

*Defined in `EntityLua.h`.*

##### `entities.title(name, level)`

*Defined in `ToolsLua.h`.*

##### `entities.types_of(tool_name, slot)`

```text
The types a tool counts as: its own, changed by enchantments with sets_type / adds_types (in name order)
```

*Defined in `ToolsLua.h`.*

##### `entities.with(meta, name, level)`

*Defined in `ToolsLua.h`.*


### `world`

##### `world.get_cave_settings()`

*Defined in `EngineLua.cpp`.*

##### `world.get_caves_enabled()`

*Defined in `EngineLua.cpp`.*

##### `world.get_falling_blocks()`

```text
world.get_falling_blocks() -> { { name, x, y, z }, ... }: sand, gravel... in the air now.
```

*Defined in `EngineLua.cpp`.*

##### `world.get_loaded_chunks()`

*Defined in `EngineLua.cpp`.*

##### `world.get_pending_chunks()`

*Defined in `EngineLua.cpp`.*

##### `world.get_render_distance()`

*Defined in `EngineLua.cpp`.*

##### `world.set_cave_settings(t: table)`

```text
world.set_cave_settings({ tunnels = true, tunnel_frequency = 1, tunnel_width = 1, ravines = true,
  ravine_frequency = 1, caverns = true, cavern_size = 1, noodles = true, lava_level = 10, max_y = 200 })
```

*Defined in `EngineLua.cpp`.*

##### `world.set_caves_enabled(on: boolean)`

```text
world.set_caves_enabled(false) turns off the built-in caves (e.g. if your mapgen makes its own)
```

*Defined in `EngineLua.cpp`.*

##### `world.set_load_budget(ms: number)`

*Defined in `EngineLua.cpp`.*

##### `world.set_mesh_budget(ms: number)`

*Defined in `EngineLua.cpp`.*

##### `world.set_render_distance(chunks: integer)`

*Defined in `EngineLua.cpp`.*


### `ui`

##### `ui.draw_button(x: number, y: number, w: number, h: number, [state: string], [danger: boolean])`

```text
ui.draw_button(x, y, w, h [, state [, danger]]) -> true if drawn: the game's button picture
  (menu/button.png, else mods/base/menu/button.png, else the engine's built-in one),
  9-slice, like the title screen. state: "normal", "hover", "disabled" or "selected".
  danger = true tints it red (delete buttons). Draw the label on top yourself.
```

*Defined in `EngineLua.cpp`.*

##### `ui.draw_image(path: string, x: number, y: number, w: number, h: number, ...)`

```text
ui.draw_image(path, x, y, w, h, { u0, v0, u1, v1, tint = {r, g, b [, a]}, alpha,
                                  rotation = degrees (around the centre), flip_x, flip_y })
  A picture (png/jpg) on screen, in pixels. u0..v1 pick part of the image (0..1), e.g. one
  icon from a sheet. Found in the mod's folder / textures/ like block textures.
```

*Defined in `EngineLua.cpp`.*

##### `ui.draw_model_preview(x: number, y: number, w: number, h: number, yaw: number, model: string, [texture: string], [height: number])`

```text
ui.draw_model_preview(x, y, w, h, yaw, model [, texture [, height]])  any model (a mob, a vehicle...) turned in 3D inside
  that rectangle. `height` = how tall the model is in pixels, to frame it (32 = a person). false = it did not load.
```

*Defined in `EngineLua.cpp`.*

##### `ui.draw_player_preview(x: number, y: number, w: number, h: number, yaw: number, [skin: string], [look: table])`

```text
ui.draw_player_preview(x, y, w, h, yaw [, skin])   The player model (g_PlayerModel) in 3D inside that rectangle, turned `yaw` degrees
  about its own vertical axis (0 = facing the viewer), wearing the skin in skins/<skin>.png (nil = the skin you wear, "" = the model's own).
  Optional 7th argument { head_yaw = degrees, head_pitch = degrees (+ = looks down) } turns the head on top of that (like Minecraft's inventory model following the mouse).
  The same table takes `worn`, to dress the model (Equipment.h: the game's armour models, and accessories):
    worn = true                               what this player wears (engine.set_worn)
    worn = { head = "iron_layer_1.png", ... } these pictures instead, by slot (an armour stand, "try it on")
  Without `worn` the model is shown undressed.
  Works on the title screen and in menus. Returns false when the game has no player model. Turn it with the clock for a spinning preview:
  ui.draw_player_preview(x, y, w, h, ui.get_time() * 40)
```

*Defined in `EngineLua.cpp`.*

##### `ui.draw_server_icon(address: string, x: number, y: number, size: number)`

```text
ui.draw_server_icon(address, x, y, size) -> true if drawn, false if that server has no icon
```

*Defined in `EngineLua.cpp`.*

##### `ui.draw_text(text: string, x: number, y: number, ...)`

```text
ui.draw_text(text, x, y, r, g, b)                    (old style, scale 1)
```

*Defined in `EngineLua.cpp`.*

##### `ui.get_button_text_color([hovered: boolean])`

```text
ui.get_button_text_color([hovered]) -> r, g, b: the label colour the game asked for in game.conf
```

*Defined in `EngineLua.cpp`.*

##### `ui.get_font()`

*Defined in `EngineLua.cpp`.*

##### `ui.get_image_size(path: string)`

```text
ui.get_image_size(path) -> width, height in pixels (nil if it can't be loaded)
```

*Defined in `EngineLua.cpp`.*

##### `ui.get_mouse()`

```text
ui.get_mouse() -> x, y, left_down, right_down   (framebuffer pixels, same as clicks)
```

*Defined in `EngineLua.cpp`.*

##### `ui.get_mouse_pos()`

*Defined in `EngineLua.cpp`.*

##### `ui.load_font(file: string)`

```text
ui.load_font(file) -> handle (1, 2, ...) or nil, "why": a TrueType (.ttf / .otf) file from the game's folder or the mod's folder
  (fonts/MyFont.ttf). The same file gives the same handle. ui.set_font(handle) makes ui.draw_text / text_width / text_height
  use it from now on; ui.set_font() (or 0) goes back to the main font (the game's `font =` in game.conf, else the engine's).
  ui.get_font() -> the handle in use (0 = the main font). Draw with the font you want, then set it back.
```

*Defined in `EngineLua.cpp`.*

##### `ui.set_font([handle: integer])`

*Defined in `EngineLua.cpp`.*

##### `ui.skin_image(who: string)`

```text
ui.skin_image(name) -> path, w, h   A player's skin as a picture for ui.draw_image (nil if unknown). Yours, other
  players' (multiplayer), or the game's own skin when they have none. The face is the part (8,8)-(16,16) of a 64 wide
  skin, the hat layer (40,8)-(48,16): see player_list.lua.
```

*Defined in `EngineLua.cpp`.*

##### `ui.text_height([scale: number])`

```text
ui.text_height(scale)     -> height of capital letters above the baseline, in pixels.
```

*Defined in `EngineLua.cpp`.*

##### `ui.text_width(text: string, [scale: number])`

```text
ui.text_width(text, scale) -> exact width in pixels that ui.draw_text will use.
Menus should measure with these instead of guessing letter sizes.
```

*Defined in `EngineLua.cpp`.*

##### `ui.world_thumbnail(worldName: string)`

```text
ui.world_thumbnail(world) -> a path for ui.draw_image (the world's thumbnail.png), or nil
  if it has none. A newer picture (the world was played since) is loaded fresh.
```

*Defined in `EngineLua.cpp`.*


### `menu`

##### `menu.get_active_game()`

*Defined in `EngineLua.cpp`.*

##### `menu.get_games()`

*Defined in `EngineLua.cpp`.*

##### `menu.get_menu_games()`

```text
menu.get_menu_games() -> the games as the title screen lists them (the order menu.select_game uses):
  { { folder, title, author, description, header (logo picture path or ""), icon, has_panorama, splashes }, ... }
```

*Defined in `EngineLua.cpp`.*

##### `menu.select_game(index: integer)`

```text
menu.select_game(index) -> true: pick a game on the title screen (the index in menu.get_menu_games())
```

*Defined in `EngineLua.cpp`.*

##### `menu.set_active_game(folderName: string)`

*Defined in `EngineLua.cpp`.*


### `chat`

##### `chat.register_command(name: string, usage: string, description: string)`

*Defined in `EngineLua.cpp`.*

##### `chat.send(text: string, [r: number], [g: number], [b: number])`

*Defined in `EngineLua.cpp`.*


### `hotbar`

##### `hotbar.clear_cooldown([item: string])`

```text
hotbar.clear_cooldown(item). While it runs the item cannot be used or placed and its hotbar slot shows a grey sweep.
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_active_slot()`

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_cooldown(item: string)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_offhand()`

```text
hotbar.get_offhand() -> name, count, meta   ("" and 0 when empty)
The offhand: one more stack, held in the other hand (the Swap Hands key moves it with the active slot's).
Right-click uses the offhand when the main hand has nothing to do with it (empty, or a tool that neither places nor has a use).
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_offhand_rect(W: number, H: number)`

```text
hotbar.get_offhand_rect(W, H) -> x, y, size  where its slot is drawn (it is only drawn while something is in it)
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_rect(W: number, H: number)`

```text
hotbar.get_rect(W, H) -> x, y, w, h: where the bar is drawn (pixels, top-left), so HUD
mods can put hearts and hunger right above it
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_size()`

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_slot(slotIndex: integer)`

```text
hotbar.get_slot(slot) -> name, count, meta   ("" and 0 when empty)
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_slot_block(slotIndex: integer)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_slot_count()`

*Defined in `EngineLua.cpp`.*

##### `hotbar.get_slot_meta(slotIndex: integer)`

```text
hotbar.get_slot_meta(slot) -> text ("" when none),  hotbar.set_slot_meta(slot, text)
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.is_creative_open()`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_active_slot(slotIndex: integer)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_cooldown(item: string, seconds: number)`

```text
Item cooldowns (ItemCooldowns.h): hotbar.set_cooldown(item, seconds) starts one (0 ends it), hotbar.get_cooldown(item) -> left, total,
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_creative_open(open: boolean)`

```text
hotbar.set_creative_open(on): opens or closes the creative inventory, freeing the mouse
while it (or a mod's screen) is open. The survival inventory uses it to go back to it.
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_offhand(blockName: string, [count: integer], [meta: string])`

```text
hotbar.set_offhand(name [, count [, meta]]) name "" or "air" empties it
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_position(x: number, y: number)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_selected_texture(path: string)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_size(size: integer)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_slot(slotIndex: integer, blockName: string, [count: integer], [meta: string])`

```text
hotbar.set_slot(slot, name [, count])  - name "" or "air" clears the slot
Left out, the stack keeps its data if it is still the same item.
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_slot_meta(slotIndex: integer, meta: string)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_slot_size(size: number)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_texture(path: string)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.set_texture_scale(s: number)`

*Defined in `EngineLua.cpp`.*

##### `hotbar.swap_offhand()`

```text
hotbar.swap_offhand()                       the active slot's stack <-> the offhand's
```

*Defined in `EngineLua.cpp`.*

##### `hotbar.toggle_creative()`

```text
(frees the mouse while it's open and captures it again after, like the inventory key)
```

*Defined in `EngineLua.cpp`.*


### `sound`

##### `sound.exists(name: string)`

*Defined in `EngineLua.cpp`.*

##### `sound.fade(h: integer, gain: number, [seconds: number])`

```text
sound.fade(handle, gain, seconds): to 0 stops it at the end
```

*Defined in `EngineLua.cpp`.*

##### `sound.get_music()`

*Defined in `EngineLua.cpp`.*

##### `sound.get_volume(group: string)`

*Defined in `EngineLua.cpp`.*

##### `sound.is_available()`

*Defined in `EngineLua.cpp`.*

##### `sound.is_playing(h: integer)`

*Defined in `EngineLua.cpp`.*

##### `sound.play(name: string, [opts: table])`

```text
sound.play(name [, { pos = {x,y,z}, gain, pitch, loop, group, max_distance }]) -> handle / nil
  name: "my_mod_click" plays my_mod_click.ogg/.wav (or a random .1/.2/... variant)
  from any mod's folder or sounds/ folder. With `pos` it's heard from that place.
  group: "effects" (default), "ambient", "music" or "ui" - each has its own volume.
```

*Defined in `EngineLua.cpp`.*

##### `sound.play_music(name: string, [opts: table])`

```text
sound.play_music(name [, { fade = 2, loop = false, gain = 1 }]) - streamed, crossfades
```

*Defined in `EngineLua.cpp`.*

##### `sound.set_gain(h: integer, gain: number)`

*Defined in `EngineLua.cpp`.*

##### `sound.set_pitch(h: integer, pitch: number)`

*Defined in `EngineLua.cpp`.*

##### `sound.set_position(h: integer, x: number, y: number, z: number)`

*Defined in `EngineLua.cpp`.*

##### `sound.set_volume(group: string, v: number)`

```text
sound.set_volume(group, 0..1) / sound.get_volume(group): "master", "music", "effects",
  "ambient", "ui" (the Settings sliders change the same values)
```

*Defined in `EngineLua.cpp`.*

##### `sound.stop(h: integer)`

*Defined in `EngineLua.cpp`.*

##### `sound.stop_music([fade: number])`

*Defined in `EngineLua.cpp`.*


### `particles`

##### `particles.add_spawner(def: table)`

```text
particles.add_spawner{ ...the same, plus rate = 10 (a second), time = 0 (seconds, 0 =
    until removed), follow_player = false, life = {min, max}, size = {min, max} } -> id
```

*Defined in `EngineLua.cpp`.*

##### `particles.count()`

*Defined in `EngineLua.cpp`.*

##### `particles.line(def: table)`

```text
particles.line{ from = {x,y,z}, to = {x,y,z}, step = 0.5, ...the same as spawn }: one particle every `step` blocks along the line
  (a fast meteor or arrow leaves an unbroken trail instead of one puff per frame). At most 400 per call.
```

*Defined in `EngineLua.cpp`.*

##### `particles.register_ambient(def: table)`

```text
particles.register_ambient{ nodenames = {...}, action = function(x, y, z, block) end }:
    blocks near the player are picked at random every frame (Minecraft's "animate
    tick": each block within 16 about 3 times a second); action runs for these kinds,
    e.g. torches puffing smoke, lava popping. Particles never leave this game.
```

*Defined in `EngineLua.cpp`.*

##### `particles.remove_spawner(id: integer)`

```text
particles.remove_spawner(id)
```

*Defined in `EngineLua.cpp`.*

##### `particles.spawn(def: table)`

```text
particles.spawn{ pos = {x,y,z}, velocity = {x,y,z}, gravity = 12 (or acceleration = {x,y,z}),
    drag = 0, life = 1, size = 0.1, size_end, color = "#ff8800" / {r,g,b}, color_end,
    texture = "particle_flame.png" (or { frames... } played over its life), or
    block = "stone" (bits of that block), glow = false, collide = true, bounce = false,
    sky = false (true: for far-away / high-up effects - meteors, storm clouds: no distance fog, always bright, its own
    3000-particle budget so weather cannot starve it, never smaller than min_pixels = 2 on screen, size up to 64, speed up to 600),
    amount = 1, spread = {x,y,z} (random around pos), velocity_spread = {x,y,z} }
```

*Defined in `EngineLua.cpp`.*


### `sky`

##### `sky.add_light(x: number, y: number, z: number, r: number, g: number, b: number, radius: number, intensity: number)`

```text
Moving lights (not tied to a block): sky.add_light(x, y, z, r, g, b, radius, intensity) -> id,
Up to 16 show at once. For lights that stay put, use a block with `light` instead.
```

*Defined in `EngineLua.cpp`.*

##### `sky.add_time(hours: number)`

```text
sky.add_time(hours): moves the clock on (or back, negative)
```

*Defined in `EngineLua.cpp`.*

##### `sky.clear_fog_color()`

```text
sky.clear_fog_color(): back to the fog the engine works out itself (after set_fog_color)
```

*Defined in `EngineLua.cpp`.*

##### `sky.clear_layers()`

*Defined in `EngineLua.cpp`.*

##### `sky.clear_light_wells()`

*Defined in `EngineLua.cpp`.*

##### `sky.clear_palette()`

*Defined in `EngineLua.cpp`.*

##### `sky.flash(strength: number, [seconds: number])`

```text
sky.flash(strength 0..1, seconds): a lightning flash
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_aurora()`

```text
sky.get_aurora() -> the same fields, plus `shown` (the strength on screen mid-fade)
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_bloom()`

```text
sky.get_bloom() -> on, strength, threshold   sky.get_bloom_params() -> table of everything
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_bloom_params()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_clock()`

```text
sky.get_clock(): "07:15", the time of day on a 24-hour clock
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_day()`

```text
sky.get_day(): days since the world began (0 = the first; +1 at each midnight)
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_day_length()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_layers()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_light()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_light_wells()`

```text
sky.get_light_wells() -> table (strength, count, every look number); sky.clear_light_wells(); sky.reset_light_wells().
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_moon_phase()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_moon_size()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_precipitation()`

```text
sky.get_precipitation() -> { type, intensity }
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_rain_intensity()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_stars()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_sun_shafts()`

```text
sky.get_sun_shafts() -> table of everything; sky.reset_sun_shafts() -> the engine's defaults.
```

*Defined in `EngineLua.cpp`.*

##### `sky.get_time()`

*Defined in `EngineLua.cpp`.*

##### `sky.get_time_speed()`

*Defined in `EngineLua.cpp`.*

##### `sky.lightning_bolt(x: number, z: number, [topY: number], [seconds: number])`

```text
sky.lightning_bolt(x, z [, top_y [, seconds]]): a bolt from the clouds (or top_y) down to
the ground at x, z, flickering for `seconds` (0.45). Only drawn: no fire, no damage (mods
decide that on the server). Pair it with sky.flash for the light.
```

*Defined in `EngineLua.cpp`.*

##### `sky.move_light(id: integer, x: number, y: number, z: number, [r: number], [g: number], [b: number], [radius: number], [intensity: number])`

```text
sky.move_light(id, x, y, z [, r, g, b, radius, intensity]), sky.remove_light(id).
```

*Defined in `EngineLua.cpp`.*

##### `sky.remove_layer(id: string)`

```text
sky.remove_layer(id), sky.clear_layers(), sky.get_layers() -> { id, ... }. Not saved: mods set them again when a world loads.
```

*Defined in `EngineLua.cpp`.*

##### `sky.remove_light(id: integer)`

*Defined in `EngineLua.cpp`.*

##### `sky.reset()`

*Defined in `EngineLua.cpp`.*

##### `sky.reset_bloom()`

```text
sky.reset_bloom() -> the engine's defaults
```

*Defined in `EngineLua.cpp`.*

##### `sky.reset_light_wells()`

*Defined in `EngineLua.cpp`.*

##### `sky.reset_sun_shafts()`

*Defined in `EngineLua.cpp`.*

##### `sky.set_ambient_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_ambient_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_aurora(arg: value)`

```text
sky.set_aurora(def): the aurora in this game's sky (like the rest of sky.*, what each
player's game shows; mods decide when and where). Fields, all optional - left out keeps
what's set:
  strength 0 = none .. 1 = strong (up to 2), fade = seconds to get there (default 0),
  colors = { low, high }: the bottom of the curtains and the top ("#rrggbb" or {r,g,b}),
  speed = 1 (how fast it ripples), size = 1 (how big its folds are), direction = 0
  (where it hangs, compass degrees: 0 north, 90 east), night_only = true,
  style = "smooth" (the default) or "pixel" (square sky pixels and flat steps of colour),
  pixels = 80 (the pixel style's grid: pixels across 90 degrees), haze = 1 (the soft glow
  round the curtains, 0..3), light = 1 (how much it lights the land below, 0..3).
A number is short for { strength = n }. Not saved: mods set it again when a world loads.
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_block_light_strength(v: number)`

```text
sky.set_block_light_strength(v): how strong torches and other light sources are (default 1)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_bloom(arg: value, [threshold: number])`

```text
sky.set_bloom(strength [, threshold])  or  sky.set_bloom{ strength = 0.6, threshold = 0.75, up_weight = 0.8, ... }:
how much bright things glow (default 0.6, 0..2) and how bright they must be (0..1, default 0.75) - when the
player has Bloom on (Settings; their Bloom Amount slider multiplies the strength). The table can change every
other number of the look too (all with defaults and ranges: mods/base/bloom.lua); only the fields you give
change; out-of-range values are clamped, NaN is ignored, unknown fields are reported once on the console.
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_brightness(v: number)`

```text
sky.set_brightness(v): 0 = moody, 1 = bright, like Minecraft's brightness slider (default 0.35)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_celestial(v: number)`

```text
sky.set_celestial(v): how much of the sun, moon and stars shows (1 all, 0 none): bad weather hides them
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_day_length(seconds: number)`

```text
sky.set_day_length(seconds): how long a whole day lasts (default 1200 = 20 minutes). sky.get_day_length()
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_fog_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_held_light(on: boolean)`

```text
sky.set_held_light(on): holding a light source lights up around the player (default on)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_layer(id: string, t: table)`

```text
sky.set_layer(id, def): a PICTURE in the sky, drawn over the sky and under the world (so mods can paint their own moons,
  planets, vortexes, a whole sky). Calling it again with the same id changes that layer (fields left out keep what is set).
  texture   = "textures/x.png" (found like any mod picture; required the first time)
  mode      = "sprite" (default: a picture of a set size in one place) or "dome" (an equirectangular picture wrapped round
              the whole sky: left edge = north, width = 360 degrees, top = straight up)
  direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up   (sprite)
  size      = the sprite's width in degrees (default 24); aspect = width / height (default: the picture's)
  rotation  = degrees, spin = degrees per second (a dome turns round the sky)
  color     = tint ("#rrggbb" or {r,g,b}), strength = brightness (default 1)
  blend     = "add" (default: adds light, good for glows, stars, nebulae) or "alpha" (normal transparency: planets, silhouettes)
  pulse     = how much the brightness breathes (0..1), pulse_speed = radians per second
  frame_time = seconds per frame for a vertical strip of square frames (0 = first frame only)
  order     = drawing order, lowest first (default 0)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_light(level: number)`

```text
sky.set_light(level): sunlight on the world, 1 = normal, 0.5 = stormy, 0 = black
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_light_wells(arg: value)`

```text
sky.set_light_wells{ strength = 1, wells = { {x=, y=, z=, radius=8, length=70, dir={dx,dy,dz}, phase=0, intensity=1}, ... },
                     gain = ..., ... }: volumetric shafts of coloured light that fall from a point (LightWells.h) -
a ceiling lens, a stained-glass window. Up to 12 wells; the list has to be refreshed at least every 3 seconds or the
beams switch off by themselves. Only the fields you give change (the look numbers are listed in mods/base/lightwells.lua).
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_min_light(v: number)`

```text
sky.set_min_light(v): the darkest anything gets, 0..1 (default 0.02; 0 = pitch black caves)
---- Block light look (Light.h) ----
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_moon_phase(phase: integer)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_moon_size(s: number)`

```text
sky.set_moon_size(scale): the moon's size on screen, 1 = the usual (0.2 .. 8)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_moon_textures(paths: table)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_nebula(arg: value)`

```text
sky.set_nebula({ strength = 0..1, colors = { a, b }, scale = 1, speed = 1 }): soft drifting nebula clouds. strength 0 = off.
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_palette(t: table)`

```text
sky.set_palette({ zenith, mid, horizon, below }): the sky's colours from straight up down to the horizon ("#rrggbb" or
  {r,g,b}); fields left out keep what is set. Replaces the day/night sky and the fog's idea of it (so distant land melts
  into the same colours). sky.clear_palette() goes back to the normal sky.
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_precipitation(t: table)`

```text
sky.set_precipitation{ type = "rain"|"snow"|any, intensity = 0..1, fall_speed, size,
    length, sway, wind_x, wind_z, color = {r,g,b,a}, texture = "ash.png", radius,
    height, max_particles, streaks = bool, sheets = bool, tile }
  sheets = true (with a texture): a standing picture in every column round the camera, sliding down
  `type` starts from that preset; other fields change only what you give, so
  sky.set_precipitation{ intensity = 0.3 } just thins out the current rain.
  other = { type = "snow", ... } and column = function(x, z, y) return type end: two kinds at once,
  each column (y = its top) getting the type the function names, or nothing for nil / false.
---- Weather effects (drawn by WeatherEffects; DECIDED by Lua, see mods/weather) ----
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_rain_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_sky_tint(r: number, g: number, b: number, a: number)`

```text
sky.set_sky_tint(r, g, b, a): colour laid over the sky (a = 0 off, 1 = all that colour)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_stars(density: number, [brightness: number], [size: number])`

```text
Stars: sky.set_stars(density, brightness, size). density 0..1 (default 0.06), brightness 0 = off (default 0.9),
size 0.3..2 (default 1)
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_sun_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_sun_intensity(intensity: number)`

*Defined in `EngineLua.cpp`.*

##### `sky.set_sun_shafts(arg: value)`

```text
sky.set_sun_shafts(strength): how much the air glows where sunlight gets through
(0 = none, default 0.5, up to 2) - when the player's lighting quality is High
the air glows; the table can also change every other number of the look (all of them, with defaults and ranges,
are listed in mods/base/sunshafts.lua). Only the fields you give change. Numbers outside the range are
clamped, NaN is ignored, an unknown field is reported once on the console.
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_time(time: number, [forward: boolean])`

```text
sky.set_time(t [, forward]): forward = true moves on to the next time it's t (so the day
The time of day (DayTime.h): 0..1 - 0.25 midnight, 0.5 sunrise, 0.75 midday, 0 sunset.
sky.set_time jumps to that time (the clock keeps running from there). On a server the
server's clock wins: it's sent every few seconds (its own Lua or 'time set' change it).
count goes up, like Minecraft's /time set); without it, t on the same day
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_time_speed(speed: number)`

```text
sky.set_time_speed(s): 1 normal, 2 twice as fast, 0 = time stands still. sky.get_time_speed()
```

*Defined in `EngineLua.cpp`.*

##### `sky.set_vortex(arg: value)`

```text
sky.set_vortex({ strength = 0..1, direction = compass degrees (0 north = -z, 90 east = +x), elevation = degrees up,
  size = degrees (its outer radius), colors = { arm, bright }, spin = 1 }): a black core with a bright rim and spiral arms.
```

*Defined in `EngineLua.cpp`.*


### `clouds`

##### `clouds.get()`

*Defined in `EngineLua.cpp`.*

##### `clouds.get_look(name: string)`

```text
clouds.get_look(name) -> table or nil; clouds.looks() -> sorted list of names
```

*Defined in `EngineLua.cpp`.*

##### `clouds.get_shape()`

*Defined in `EngineLua.cpp`.*

##### `clouds.looks()`

*Defined in `EngineLua.cpp`.*

##### `clouds.register_look(name: string, t: table)`

```text
clouds.register_look(name, { threshold, clump, darken, thickness, height, speed, cell_size, opacity,
    fade_start, fade_end, color = {r,g,b} | "#rrggbb", night_color = ... }): a named look clouds.set_weather(name, seconds)
    fades to. Only the fields you give change (threshold: higher = fewer clouds, above 1 = none; below 0 = one solid mass).
    Registering a name again replaces it.
    speed = a FACTOR on the drift speed for this look (1 = the base speed; storms 1.5). The base speed is
    clouds.set_scroll_speed(blocksPerSecond) / clouds.set{ scroll_speed = } and is never changed by weather.
    (A look's scroll_speed is ignored: use speed.)
```

*Defined in `EngineLua.cpp`.*

##### `clouds.reset_shape()`

*Defined in `EngineLua.cpp`.*

##### `clouds.set(t: table)`

```text
clouds.set{ ...the same fields... }: change the clouds now (no fade). clouds.get() -> the clouds as they are now.
```

*Defined in `EngineLua.cpp`.*

##### `clouds.set_cell_size(c: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_clump(v: number)`

```text
clouds.set_clump(0..1): 0 scattered puffs, 1 bunched into big masses
```

*Defined in `EngineLua.cpp`.*

##### `clouds.set_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_height(y: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_night_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_scroll_speed(v: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_shape(t: table)`

```text
clouds.set_shape{ ... }: the SHAPE of the sky - how the pattern is made and drawn (looks change the weather,
the shape changes what the clouds are made of). Only the fields you give change. All fields, ranges and the
engine's defaults are listed in mods/base/clouds.lua. Numbers outside the range are clamped, NaN is ignored,
an unknown field is reported once on the console. clouds.get_shape() -> table; clouds.reset_shape() -> defaults.
```

*Defined in `EngineLua.cpp`.*

##### `clouds.set_texture(path: string)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_thickness(t: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_threshold(t: number)`

*Defined in `EngineLua.cpp`.*

##### `clouds.set_weather(name: string, [seconds: number])`

```text
clouds.set_weather(name, seconds) -> true if a look of that name is registered (clouds.register_look; the base
mod registers "clear" (none), "cloudy", "rain", "thunder"/"storm" (one huge dark mass), "snow", "blizzard")
```

*Defined in `EngineLua.cpp`.*


### `fog`

##### `fog.clear_veil()`

*Defined in `EngineLua.cpp`.*

##### `fog.set_day_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_density(d: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_enabled(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_exponential(on: boolean)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_night_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_rain_scale(s: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_range(s: number, e: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_relative(s: number, e: number)`

```text
fog.set_relative(startFraction, endFraction): the haze begins / ends at these fractions of the render distance
(0.75, 1.0 = Minecraft-like). Follows the Render distance setting, so 16 chunks gives a 256-block view.
```

*Defined in `EngineLua.cpp`.*

##### `fog.set_sunset_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `fog.set_veil(s: number, e: number, r: number, g: number, b: number, [strength: number])`

```text
fog.set_veil(start, end, r, g, b [, strength]): see FogVeil in EngineCore.h. Distances in blocks; strength 0..1
is how far the fog's colour goes to r, g, b.
```

*Defined in `EngineLua.cpp`.*


### `underwater`

##### `underwater.get_water_color()`

```text
underwater.get_water_color() -> r, g, b (0..1): the water block's own colour (its texture
and tint), e.g. to build biome water colours from in get_water_color(x, z)
```

*Defined in `EngineLua.cpp`.*

##### `underwater.set_deep_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.set_fade(inSeconds: number, outSeconds: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.set_full_depth(d: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.set_shallow_color(r: number, g: number, b: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.set_tint_strength(s: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.set_visibility(shallow: number, deep: number)`

*Defined in `EngineLua.cpp`.*

##### `underwater.use_water_color()`

```text
underwater.use_water_color() - back to colours taken from the water block (the default)
```

*Defined in `EngineLua.cpp`.*


### `lights`

##### `lights.add_spot(t: table)`

```text
lights.add_spot{ x, y, z, pan, tilt, color, dimmer, intensity, angle, softness, range,
                 beam, strobe, gobo, gobo_rotation, gobo_spin, shadows } -> id
```

*Defined in `EngineLua.cpp`.*

##### `lights.aim(id: integer, x: number, y: number, z: number)`

```text
lights.aim(id, x, y, z): pan and tilt to point at that spot
```

*Defined in `EngineLua.cpp`.*

##### `lights.clear()`

*Defined in `EngineLua.cpp`.*

##### `lights.get(id: integer)`

*Defined in `EngineLua.cpp`.*

##### `lights.get_haze()`

```text
lights.get_haze() -> amount, color
```

*Defined in `EngineLua.cpp`.*

##### `lights.get_quality()`

```text
lights.get_quality() -> "off" | "low" | "high": the player's lighting setting (traced
shadows), so a mod can go easy on lights where it's off
```

*Defined in `EngineLua.cpp`.*

##### `lights.list()`

*Defined in `EngineLua.cpp`.*

##### `lights.remove(id: integer)`

```text
lights.remove(id), lights.list() -> ids, lights.clear(), lights.set_haze(amount [, color]),
```

*Defined in `EngineLua.cpp`.*

##### `lights.set(id: integer, t: table)`

```text
lights.set(id, { ...any of those... }), lights.get(id) -> table, lights.aim(id, x, y, z),
```

*Defined in `EngineLua.cpp`.*

##### `lights.set_haze(amount: number, [color: value])`

*Defined in `EngineLua.cpp`.*


### `camera`

##### `camera.ease(name: string, t: number)`

```text
camera.ease(name, t) -> number, camera.eases() -> names, camera.shot_length(def)
```

*Defined in `CameraLua.h`.*

##### `camera.eases()`

*Defined in `CameraLua.h`.*

##### `camera.follow(fn: function, [opts: table])`

```text
camera.follow(function() return x, y, z, yaw, pitch [, roll [, fov]] end [, { blend_in = , + the flags }])
                                                     the camera goes where the function says each frame (nil = the player's)
```

*Defined in `CameraLua.h`.*

##### `camera.free(on: value, [opts: table])`

```text
camera.free(true [, { speed = 8, ... }]) / camera.free(false)       a detached free-flying camera (WASD, jump = up, sneak = down)
```

*Defined in `CameraLua.h`.*

##### `camera.get_duration()`

*Defined in `CameraLua.h`.*

##### `camera.get_mode()`

```text
camera.get_mode() -> "player" | "shot" | "orbit" | "fixed" | "driven" | "free"
```

*Defined in `CameraLua.h`.*

##### `camera.get_pose()`

```text
camera.get_pose() -> { x, y, z, yaw, pitch, roll, fov }     the camera that is drawn right now
```

*Defined in `CameraLua.h`.*

##### `camera.get_shot(name: string)`

*Defined in `CameraLua.h`.*

##### `camera.get_time()`

*Defined in `CameraLua.h`.*

##### `camera.is_active()`

```text
camera.is_active(), camera.is_playing(), camera.get_time(), camera.get_duration(), camera.skip()
```

*Defined in `CameraLua.h`.*

##### `camera.is_playing()`

*Defined in `CameraLua.h`.*

##### `camera.list_shot_files()`

```text
camera.list_shot_files() -> names
```

*Defined in `CameraLua.h`.*

##### `camera.list_shots()`

*Defined in `CameraLua.h`.*

##### `camera.load_shot_file(name: string)`

*Defined in `CameraLua.h`.*

##### `camera.lock_input(on: boolean)`

```text
camera.lock_input(on)                                lock the player's movement and looking without moving the camera
```

*Defined in `CameraLua.h`.*

##### `camera.orbit(d: table)`

```text
camera.orbit{ center = {x, y, z}, radius = 8, height = 3, speed = 12 (degrees/second), start = 0, fov, blend_in, + the flags }
```

*Defined in `CameraLua.h`.*

##### `camera.pause([on: boolean])`

*Defined in `CameraLua.h`.*

##### `camera.play(what: value)`

```text
camera.play{ keys = { {t = 0, pos = {x, y, z}, look = {x, y, z}, fov = 70, ease = "in_out_sine"},
                      {t = 4, pos = {...}, yaw = 90, pitch = -10, roll = 0}, ... },
             path = "smooth" | "linear", loop = false, speed = 1, blend_in = 0.6, blend_out = 0.6,
             lock_input = true, hide_hud = false, hide_hand = true, hide_body = false, bars = 0.12, skippable = false,
             on_finish = function(finished) end }                       -> true | false, why
```

*Defined in `CameraLua.h`.*

##### `camera.register_shot(name: string, d: table)`

```text
camera.register_shot(name, def) / camera.get_shot(name) -> def | nil / camera.list_shots() / camera.remove_shot(name)
```

*Defined in `CameraLua.h`.*

##### `camera.remove_shot(name: string)`

*Defined in `CameraLua.h`.*

##### `camera.save_shot_file(name: string, text: string)`

*Defined in `CameraLua.h`.*

##### `camera.seek(t: number)`

*Defined in `CameraLua.h`.*

##### `camera.set(d: table)`

```text
camera.set{ pos = {x, y, z}, look = {x, y, z} | yaw = , pitch = , roll = , fov = , blend_in = , + the flags }    hold a pose
```

*Defined in `CameraLua.h`.*

##### `camera.set_speed(s: number)`

*Defined in `CameraLua.h`.*

##### `camera.shake(trauma: number, [opts: table])`

```text
camera.shake(trauma [, { decay =, max_angle =, max_roll =, max_move =, frequency = }])      trauma 0..1, adds up and fades
```

*Defined in `CameraLua.h`.*

##### `camera.shot_length(d: table)`

*Defined in `CameraLua.h`.*

##### `camera.skip()`

*Defined in `CameraLua.h`.*

##### `camera.stop([blend: number])`

```text
camera.stop([blend_seconds]) / camera.pause(on) / camera.seek(seconds) / camera.set_speed(x)
```

*Defined in `CameraLua.h`.*

##### `camera.validate_shot(d: table)`

*Defined in `CameraLua.h`.*


### `client`

##### `client.display_chat_message(text: string, [r: number], [g: number], [b: number])`

*Defined in `ClientMods.cpp`.*

##### `client.get_block(x: integer, y: integer, z: integer)`

```text
client.get_block(x, y, z) -> name, meta  (nil when not loaded or out of the allowed range)
```

*Defined in `EngineCore.h`.*

##### `client.get_block_color(name: string)`

```text
client.get_block_color(name) -> r, g, b (0..1): the average colour of its top picture,
tinted like the block (for maps). Worked out once per block.
```

*Defined in `EngineCore.h`.*

##### `client.get_current_modname()`

*Defined in `ClientMods.cpp`.*

##### `client.get_light_level(x: integer, y: integer, z: integer)`

```text
client.get_light_level(x, y, z) -> 0..15 like engine.get_light_level (nil out of range)
```

*Defined in `EngineCore.h`.*

##### `client.get_mod_names()`

*Defined in `ClientMods.cpp`.*

##### `client.get_modpath([name: string])`

*Defined in `ClientMods.cpp`.*

##### `client.get_players()`

```text
client.get_players() -> { { name, x, y, z, yaw }, ... } other players (empty if the server says no)
```

*Defined in `EngineCore.h`.*

##### `client.get_rules()`

*Defined in `ClientMods.cpp`.*

##### `client.get_server_info()`

```text
client.get_server_info() -> { mode = "singleplayer" | "lan_host" | "server", address }
```

*Defined in `EngineCore.h`.*

##### `client.get_setting(id: string)`

*Defined in `ClientSettings.h`.*

##### `client.get_surface(x: integer, z: integer)`

```text
client.get_surface(x, z) -> y, name: the highest block in that column (for maps), or nil
```

*Defined in `EngineCore.h`.*

##### `client.narrate(text: string, [interrupt: boolean])`

*Defined in `EngineCore.h`.*

##### `client.register_setting(id: string, t: table)`

*Defined in `ClientSettings.h`.*

##### `client.send_chat_message(text: string)`

```text
client.send_chat_message(text) -> true if sent: chat (or a /command) as if the player typed
it. Only if the server allows it.
```

*Defined in `EngineCore.h`.*

##### `client.send_to_server(channel: string, data: value)`

```text
client.send_to_server(channel, data) -> true if sent: a message to the server's mods (they
get it in on_mod_message, from this player, and check it like anything a player's game
sends). Only if the server allows it (client_mods_messages).
```

*Defined in `ClientMods.cpp`.*

##### `client.udp_listen(port: integer)`

*Defined in `ClientMods.cpp`.*

##### `client.udp_receive(port: integer, [max: integer])`

*Defined in `ClientMods.cpp`.*

##### `client.udp_reply(port: integer, to: string, toPort: integer, data: string)`

*Defined in `ClientMods.cpp`.*

##### `client.udp_status()`

```text
Network input (UdpInput.h): only if the player turned it on in Settings, only on the ports
they allow. Packets are data (strings of bytes); nothing in them is ever run.
  client.udp_status() -> { mode = "off"|"local"|"network", ports = { allowed }, listening = { ports }, received }
  client.udp_listen(port) -> true, or false + why
  client.udp_receive(port [, max]) -> { { data, from, port, time }, ... } (since the last call)
  client.udp_reply(port, address, to_port, data) -> true, or false + why (only to who just sent here)
```

*Defined in `ClientMods.cpp`.*
<!-- /NEW:PART4 -->


## Dimension loading screens

Going into another dimension shows a loading screen while the new dimension's chunks build, like Minecraft's (the screen is the engine's loading state: the game waits until the ground around you is ready, then lets you move). `engine.get_loading_info()` has three extra fields for it: `travel` (true on such a trip), `dimension` and `from_dimension` (names, `"overworld"` for the overworld). The base mod's `loading.lua` draws it, and any mod gives its dimension a look:

```lua
loading.register_dimension("mymod:caves", {
    title = "Entering The Caves", subtitle = "Deep and dark",
    gradient = { {0.12, 0.10, 0.08}, {0.02, 0.02, 0.02} },     -- top and bottom colour of the backdrop
    theme = { accent = {1, 0.7, 0.3}, bar_fill = {0.3, 0.2, 0.1}, bar_top = {0.9, 0.6, 0.2} },
    icon = "mymod:glow_stone",                                 -- the block that bobs above the title
    motes = {1, 0.8, 0.4},                                     -- drifting specks (omit for none)
    tips = { "Bring torches." }, tip_title = "TIP",
})
```

A dimension without a look gets a plain dark screen saying "Entering <name>". Only a trip made in your own game shows it (a player joined to someone else's server does not yet). The Rift's look is at the end of `mods/rift/init.lua`.

## Experience and critical hits

Both are off until a game turns them on. Status effects (speed, poison, regeneration, your own) are in `lualib/effects.lua`.

```lua
experience.enable{ orb_model = "orb.geo.json", orb_texture = "orb.png", orb_scale = 0.3,
    can_collect = function(player) return true end }   -- without a model, points are given directly
experience.drop(x, y, z, 5)            -- orbs that fly to the nearest player
experience.add(player, 10)             -- player nil = me
local level, into, needed, total = experience.get(player)
experience.take_levels(player, 3)      -- true if they had them
experience.death_drop(player, x, y, z) -- loses everything; some falls as orbs
experience.draw_bar(x, y, w, h)        -- from render_hud

criticals.enable{ multiplier = 1.5, particle = "mymod:crit" }  -- hits while falling; call after your weapons are set
```

`add`, `set` and `drop` work where the world runs (singleplayer, the host, a server); `get` and `draw_bar` work in every
player's game. The full list is at the top of `lualib/experience.lua` and `lualib/criticals.lua`.

## Adding to a superflat world

A superflat world is laid by the engine from the layers chosen on Create World. A game that wants more in it (villages, ruins)
defines `decorate_flat_chunk(chunk, chunk_x, chunk_z)`, which is called after the layers are placed.

## Builds as files

`schematics.decode` reads three formats: its own (`blocksmith:schematic`, what WorldEdit `//save` exports), `blocksmith-region`,
and `blocksmith:layers`, written by hand (a `palette` of one character per block and `layers` of rows, bottom first).
`engine.write_schematic_file(name, text)` writes `schematics/<game>/<name>.json`.

## A game's own Create World screen

`games/<game>/menu/world_select.lua` may set `world_select.create = { draw, click, key }`. The `api` passed in is listed in
`mods/base/world_select.lua`. A game adds on/off switches with `world_options = id:Label, ...` in `game.conf`; a switched-on one is
`engine.get_storage("world:<id>") == "true"` in the new world.

## A game's own world list

The same file may set `world_select.list = { draw, click }` to draw the Singleplayer world list itself. The `api` has
`worlds()`, `world_count()`, `selected()`, `select(name)`, `play()`, `new_world()`, `recreate()`, `delete()`,
`world_mods()`, `back()`, `thumbnail(world, x, y, w, h)`, `mode_name(id)` and the search box (`field` / `focus` with
`"search"`). Set `api.state.visible` to the rows you show and scroll with `api.state.scroll`. The delete question, the
Mods list, the arrow / Enter / Delete keys and typing stay the engine's.

<a id="difficulty"></a>## Difficulty: Peaceful, Easy, Normal, Hard

Any game can have difficulty levels (`lualib/difficulty.lua`, the global `difficulty`). Nothing happens until a mod of the game asks:

```lua
difficulty.enable({ default = "normal" })
difficulty.register_hostile({ "mygame:ghoul", "mygame:bat" })   -- or hostile = true in entities.register
```

After that the level is saved with the world and every player's game knows it. `entities.damage_player` is scaled (nothing on Peaceful, about half on Easy, half as much again on Hard), hostile mobs are removed on Peaceful and the `monster` spawn category stays empty, and whoever runs the world gets a **Difficulty** button in the pause menu and `/difficulty [peaceful|easy|normal|hard]` in chat. Damage from `engine.damage_player` (effects, PvP) is not scaled.

| function | what it does |
| --- | --- |
| `difficulty.enable(options)` | turns it on: `default`, and `damage = false`, `button = false`, `command = false` to do those yourself |
| `difficulty.get()` / `difficulty.set(id)` | the level; `set` works where the world runs and returns false otherwise or when locked |
| `difficulty.peaceful()`, `difficulty.at_least(id)`, `difficulty.title([id])` | questions for your rules, e.g. `if difficulty.at_least("normal") then poison() end` |
| `difficulty.damage(amount)` | what a hit becomes at this level |
| `difficulty.register(id, def)`, `difficulty.value(key [, default])` | add a level or change one (`title`, `order`, `hostiles`, `damage`, `text`, your own fields), and read a field of the current one |
| `difficulty.lock(fn)` | hold a level while `fn()` returns its id (a hardcore mode) |
| `difficulty.on_change(fn)` | `fn(id)` when it changes |

**On Create World.** In the game's `menu/world_select.lua`:

```lua
if difficulty then world_select.choices = { difficulty.choice("normal") } end
```

The built-in screen then has the button. A custom screen lists `api.world_choices()` (`id`, `label`, `value`, `value_label`, `text`) and calls `api.cycle_choice(id)`. `world_select.choices` works for any choice with several settings; the pick is saved as `engine.get_storage("world:<id>")`.

<a id="vitals"></a>## Vitals: saturation, golden hearts and the bars

`lualib/vitals.lua` (the global `vitals`) gives a game's own survival rules food with saturation, exhaustion, extra (absorption) hearts, and draws the heart and food bars. Nothing happens unless a game calls it.

```lua
local me = { hp = 20, food = 20 }
local body = vitals.new(me)                      -- adds saturation, exhaustion, absorption to `me`
body:eat(8, 12.8)                                -- food, saturation
body:exhaust(0.1)                                -- every 4 costs a point of saturation, then of food
body:absorb(4)                                   -- golden hearts; `left = body:soak(damage)` takes hits out of them
body:tick(dt, { starve_floor = 1, starve = function(n) hurt(n) end })      -- healing and starving
body:draw_hearts(x, y, size, look)               -- in render_hud
body:draw_food(right, y, size, look)
```

`look.sprites` says where the pictures are on your sheet, `look.variant` picks a variant (poisoned, withered, hungry), `look.wave` shows healing. The comment at the top of the file lists every field.

### Effect icons

Set `effects.show_hud = false`, give effects an `icon` with `effects.override(id, { icon = "picture.png" })`, then call `effects.draw_icons(W, H, k)` from `render_hud` (top right: helpful above, harmful below, blinking as they run out) and `effects.draw_list(right, y, k)` beside a screen (name and time). `effects.look` sets the pictures behind them.

## Lines of your own on the F3 screen

Define `get_debug_lines(x, y, z)` (the block the player is in) and return a list of strings; they are shown under the engine's own. Chain the one before you so every mod's lines appear. `engine.is_debug_open()` says whether the screen is up.

## Mobs that wear and hold things, tinted items, loose things in portals

**Creatures**
- `self:set_worn(slot, picture)` / `self:get_worn(slot)`: armour on a creature, drawn like a player's (up to 8 slots).
- `self:set_held_item(name)` / `self:get_held_item()`: an item in its hand.
- `self:set_offhand_item("item@bone")` / `self:get_offhand_item()`: an item in its other hand. Give the bone of the
  model's other arm; `""` takes it away.
- A creature's definition may name its model's bones: `bone_names = { head = "Head", body = "Body", arm0 = "RightArm", ... }`
  (so worn pictures follow them) and `hand_bone = "arm0"` (where the held item goes).
- `self:set_persistent(true)`: never despawns for being far away, and is saved.
- `self:set_max_drop(n)` (or `max_drop` in the definition): how far it will jump down when walking a path.
- `on_punch` may return a number: the damage it takes instead.
- `entities.items_near(x, y, z, r)` lists dropped items; `entities.take_item(id)` removes one and returns what it was.

**Pictures**
- A worn picture may be `"base.png#rrggbb+overlay.png"`: the base is tinted, the overlay drawn over it as it is.
- A block or item may set `tinted_image` and `tinted_overlay`; stacks with `d.color=rrggbb` in their data are
  then drawn tinted in inventories and the hotbar.

**Players**
- A player hidden with `engine.set_player_hidden` has no name tag, capes or hats. Armour and held things still show.

**Portals**
- Registered portals carry creatures, dropped items and projectiles. Put `portals = false` in a creature's definition
  to keep it out, or `items = false` / `projectiles = false` in the portal's definition.

**Other**
- `engine.advanced_tooltips()`: true after the player presses F3+H.
- `experience.add_levels(player, n)`: whole levels, up or down.
- `engine.list_worlds()` entries have `options`: everything the world was created with.

## Added with the 1.4.6 work

**Engine**
- `engine.get_date()` -> `{ year, month, day, hour }`: this computer's local date (holiday textures, daily things).
- Block property `model_texture = "file.png"`: the picture on the block's `model` (otherwise `<block name>.png`).
- Settings > Video "3D Items" (`items_3d`): dropped flat items have thickness. The player's choice.
- Particles are now drawn after the clouds, so effects high in the air aren't painted over.
- `self:set_tint(r, g, b, a)` on any creature: washes a colour over its model (each 0 to 1, `a` = how much;
  `set_tint(1, 1, 1, 0.75)` is a white flash, `a = 0` takes it off). Everyone sees it. Not shown in mirrors.

**Mineclonia (for mods of this game)**
- `entities.damage_player(name, amount, reason, attacker)`: say who did it (an entity id or a player's name) and
  Thorns can answer.
- `mcl.register_spawner(number, { show = "zombie", mobs = { { name, weight, data } } })`, numbers 6 to 255; then
  `engine.set_block_meta(x, y, z, "spawner", number)`.
- `mcl.book_meta(enchantment, level)` and `mcl.random_book_meta()`: the data of an `enchanted_book` stack.
- `mcl.firework_star_meta(shape, extra, colours, fades)` and `mcl.launch_firework(x, y, z, rocket_data)`.
- `mcl.armor.wear(part, uses)`: part 1 helmet to 4 boots.
- `mcl.ghast_blast = 1.6`, or a ghast's `data.blast`: the size of fireball explosions.

## Added with the 1.5 work

**Engine (for every game)**
- `engine.register_fluid{ ..., tick_in = { ["mymod:dim"] = 0.5 } }`: a fluid flows at another pace in some dimensions.
- `engine.set_entity_reach(blocks)`: how far this player can hit or use an entity (default 4.5; 1 to 6).
- Shared value `nametag:<player>` = `"RRGGBB|a line under the name"`: colours a player's name tag and puts a line
  under it (`engine.set_shared`; either part may be empty, `""` takes it off).
- `ranged.can_hit_player(owner, victim)` (return false to spare them) and `ranged.on_player_hit(owner, victim)`.
- `register_block{ joins_sides_only = true }`: neighbours join it only at its left and right (a gate);
  `selection_arms = true`: the outline and aim take in the arms a connecting block has grown.
- `register_block{ draw_images = { ... }, draw_time = s }`: an item's picture while right-click is held.
- `register_block{ hand_aim = { turn = deg, grip = { x, y }, scale = s } }`: a flat item held upright, as
  something aimed, in a body's hand (grip in picture units from the middle).
- Video settings `smooth_lighting`, `chat_scale`, `chat_width`, `chat_lines`, `chat_opacity`.
- `engine.get_last_address()` / `engine.set_last_address(text)`.
- `engine.set_player_hidden(on, keep_skin)` with shared value `unseen:<player>` = `",a,b,"`: hidden from
  everyone but those named.
- `ranged.hit_reason = function(owner, target, reason)`: the death message of a projectile.
- Players see each other's held item (worn slot `hand`); `update_remote_player_animation` gets `info.held`
  and `info.draw` (0 to 1) to pose arms. `engine.push_player` now pushes sideways too, the host included.

**Mineclonia (for mods of this game)**
- Redstone has strength: `mcl.redstone_level(x, y, z)` (0 to 15), `mcl.redstone_block_level(x, y, z)`,
  `mcl.redstone_add(name, { kind, on, attach, analog })`, `mcl.redstone_kinds[kind] = function(x, y, z, info, name)`.
- `mcl.hopper.any_box(x, y, z)` and `mcl.hopper.insert(box, item, meta, "above" | "side")`; `mcl.mouth(x, y, z)`
  is the way a dispenser or dropper faces.
- `mcl.commands.<name> = function(words, at) return worked, text end` adds a command block command.
- `mcl.scoreboard` holds the objectives, scores and teams.
- `mcl.fertilize(x, y, z)` (bone meal), `mcl.gear.wear(mob, item)` (dress a mob), `mcl.fullness(stacks, slots)`,
  `mcl.block_title(x, y, z)` (the name of a renamed container), `mcl.chest_viewers(x, y, z, n)`.

## Resource packs, model previews and creature attributes

**Resource packs.** A pack in `texturepacks/` (a folder, or a `.zip`) may hold, besides pictures:

- sounds: `sounds/<name>.ogg` (or `assets/<any>/sounds/<name>.ogg`) replaces the game's sound of that name;
- words: `lang/<code>.json` (or `assets/<any>/lang/<code>.json`) beats the game's text for the same key,
  for example `{ "block.stone": "Rock" }`.

Files are matched by the game's own names. `engine.get_pack_generation()` changes whenever the packs in use
change, and `engine.get_pack_files("my/file.json")` returns that file's text from every pack that has it,
the winning one last, so a mod can let packs change its own data.

**Model previews.** `ui.draw_model_preview(x, y, w, h, yaw, model [, texture [, height]])` draws any model in
3D inside a rectangle (a mount on its inventory screen, a mob in a book). `height` is the model's height in
pixels, to frame it (32 = a person). Returns false if the model did not load.

**Attributes of creatures.** `attributes.of(self)` gives one creature's numbers, saved with it:
`get(id, its_own_base)`, `set_base`, `add_modifier(id, source, { op, value })`, `remove_modifier`, `modifiers`.

**Attributes on items.** `attributes.with_item(meta, id, op, value)` puts a modifier on an item,
`attributes.item_modifiers(meta)` reads them, `attributes.describe_modifier(m)` words one for a tooltip, and
`attributes.apply_items(player, source, { meta, ... })` applies what a player holds and wears. The game
decides which items count.

## Added with the 1.9 and 1.10 work

All of these are the engine's and the base mods': any game can use them.

**Blocks.** `hazard = true` marks a block creatures' path finding keeps off. A texture table may name `back`, `east`
and `west` as well as `front`, `top`, `bottom` and `sides`.

**Items.** A stack's data may hold `look=<item>`: it is drawn as that item (in the hotbar, the inventory and the hand).
In item-use callbacks `pointed.point` is the exact point aimed at. `self:set_held_item("item@bone")` puts a creature's
item on that bone. Held models are depth-tested in third person.

**Spawning.** `entities.register_spawn{ ..., can_spawn = function(x, y, z) return true end }` has the last word.

**Ranged.** `ranged.settings.inherit_velocity` and `ranged.settings.bounce_off_creative` (both off). A rod with
`hook_items = true` also catches dropped items and pulls them in.

**Explosions** honour a `harm` setting (false: nothing is hurt).

**The player's view.**
- `engine.set_hand_hidden(on)`: no first-person hands or held items.
- `engine.set_auto_jump_default(on)`: whether auto-jump is on for players who haven't chosen. The setting itself is
  `auto_jump` (get_video_settings / set_video_setting). It is off unless a game turns it on.

**Debug and commands.** F3+G shows chunk borders. `/tp @e[type=name] x y z [yaw pitch]` moves every creature of a
kind, and `/tp` takes a facing for the player too.

**Signs** can be placed where a replaceable block (tall grass, snow) stands.

## Added with the 1.13 extras

All of these are the engine's and the base mods': any game can use them.

**Creatures.** `sinks = true` in an entity definition: it goes to the bottom of water and walks there instead of
floating (ridden too).

**This player's own look.** `engine.set_model_replacement(model, other)` draws creatures that use `model` with `other`,
in this game only; leave `other` out to go back. It is cleared when the world is left.

**Clipboard and debug keys.** `engine.set_clipboard(text)` (32 KB at most). Define `on_debug_key(key, shift)` and
F3+I calls it with `"i"`; the key is then listed by F3+Q.

**World files.** A `.zip` under a world's `data/` is read and listed like a folder
(`engine.read_world_data("packs/one.zip/list.json")`). `engine.decompress(bytes)` unpacks gzip, zlib or raw deflate
(8 MB at most) and returns the bytes, or `nil, why`.

**Advancements.** `advancements.unregister(id)` takes one away again.

**SNBT** (`require("snbt")`): `decode(text)`, `encode(value, types)`, `matches(pattern, value)`, `path(text)` with
`get(value, parts)` and `remove(value, parts)`, `words(line)` and `split(text)` to cut a command line without breaking
`{...}`, and `list(t)` to mark a table as a list.
