# The Verdigris Reef (deep ocean expansion)

Mod: `games/craft_and_ruin/mods/reef/`. Built from your infographic. **Stage 1** is done: blocks, deep-ocean generation, diving gear and salvage loot.
**Stage 2** is written (creatures, boats, enchanting at the bell); see "Stage 2" below for what has and has not been checked. Still open: landmarks as editable JSON templates.

## Blocks and items
| | |
|---|---|
| Verdigris Masonry (`verdigris_masonry`) | the ruins' stone; craft: 3 stone + 1 copper ingot = 4 |
| Bioluminescent Star-Coral (`star_coral`) | glows (light 12) |
| Purple / Pink / Orange / Cyan Coral Block | the reef's colours |
| Deepslate Barnacle Stone (`deepslate_barnacle`) | the sea-floor rock, encrusted with shells |
| Prismatic Pearl Geode (`pearl_geode`) | drops 2-4 Pearl Dust (`reef:pearl_dust`) |
| Glowing Air-Vent Sponge (`air_vent_sponge`) | light 9; breathe within 2 blocks |
| Waterlogged Oak Wood (`waterlogged_oak`) | dark petrified timber, lies along the face you place it on |
| Abyssal Kelp (`abyssal_kelp`) | tall, sways, drops Abyssal Fiber; fiber makes Rope (3 in a column), Canvas (2x2) or 2 String |
| Submersible Diving Bell (`diving_bell`) | breathe within 4 blocks; craft: 2 copper, rope, 2 glass-and-plank rows |
| Copper Air Reservoir Tank (`reef:air_tank`) | keep it in the hotbar: under 6 seconds of air it feeds you (3 s of air per second) and wears 1 use per second (240 uses) |

## Diving
`reef.refill_per_second`, `reef.tank_trigger`, `reef.tank_gain` are numbers you can change. Any block of yours with `groups = { air_source = <radius> }` works like the bell.
Needs the survival mod (it adds `survival.set_air`, `survival.get_max_air`). Works where the player's game runs (single player, hosting).

## The generator
A stage `reef` (order 1260) of `terrain.register_stage`. In every chunk whose centre is at least `reef.config.deep` (16) blocks under the sea:
* abyssal kelp, sponge beds, coral tufts, barnacle outcrops (a third with a pearl geode inside), about 6% of columns together;
* 1 chunk in 5 (`spire_chance`): a coral spire up to 26 blocks tall, tapering, with three table-coral plates;
* 1 chunk in 14 (`landmark_chance`): one of **the Sunken Observatory** (glass dome with star-coral ribs, astronomical dial floor), **the Drowned Viaduct** (collapsed arches), **the Deep Coral Shrine** (stepped altar and four giant corals) or **the Submerged Dock & Crane** (waterlogged piles, deck, crane with a hanging diving bell).
Each landmark has a salvage chest (loot table `reef:chests/salvage`; change it with `loot.add_entry`).
Everything is built inside its own chunk, so it is the same whatever order chunks are generated in. Edit `reef.config` before the world is made to tune the amounts.

## Honest status
* Tested on Linux in single player: the mod loads, the stage runs, the landmarks and spire were found and generated in a new world (screenshots checked by me). Not tested: Windows, a dedicated server, the breathing numbers in play (a real dive), crafting the new items, the loot chests opening.
* Underwater views are dark; the colours may need tuning once you have seen them.
* Landmarks are blocky versions of the infographic's, built in code, not hand-designed. Say if you want them as JSON templates you can edit like the villager homes.

## Stage 2
### Creatures (`fauna.lua`, models from `tools/fauna.py`)
Need the creatures mod (it exports `creatures.swimmer`, the swimming-mob brain every fish uses). Tune with `reef.fauna = { glider_cap, jelly_cap, spawn_every, guardians, guardian_damage, wake_radius, deep }`.
| Entity | Behaviour | Drops |
|---|---|---|
| `reef:tide_glider` Abyssal Tide-Glider (wingspan ~4.5 blocks, glowing spots and rim) | harmless; glides mid-water in water 12+ deep; up to 3 near you | pearl dust, abyssal fiber |
| `reef:deep_jelly` Deep Jelly-Drifter (frosted bell, glowing core, 8 two-part tentacles, squeezes as it swims) | drifts in groups of 2-4; touching it stings (2 damage + a few seconds of nausea if the magic mod is there) | luminous gel (`reef:luminous_gel`), abyssal fiber |
| `reef:guardian` Sunken Reef Guardian (2.9 blocks tall, mossy verdigris, glowing eyes and chest rune) | sleeps hunched beside a sunken landmark; wakes within `wake_radius` (5) of you or when hit; walks the seabed after you and slams (7 damage, 2.2 s apart); sleeps again 15 s after you leave | verdigris masonry, pearl dust, fiber |
Guardians are placed once per landmark chunk (remembered in world storage `reef:guardians`, so killing one is permanent) when a player comes within 3 chunks. Spawn eggs for all three are in the creative tab "Reef Creatures".
The Rift's own Aether Jelly-Drifter (`mods/rift/jelly.lua`) is a different mob: the reef one has its own model and no sizes.

### Enchanting at the bell (`enchanting.lua`, needs the magic mod)
Right-click a diving bell holding a tool or weapon with at least `reef.enchant_cost` (3) pearl dust in the hotbar: one random fitting enchantment, level 1-2. Put luminous gel in the hotbar slot right after the one you hold and it is used up for a level up to 3. `reef.enchant_held()` does it from code.

### Boats (`boats.lua`)
Reef Skiff (`boat_reef_skiff`) and Driftwood Raft (`boat_reef_raft`) use the transport mod's boat entity and controls. They are the oak boat's hull recoloured, NOT new hull shapes. Recipes: skiff = planks around canvas + rope; raft = 5 planks + 2 rope.

### Honest status
* Checked on Linux: every file loads, entities register, the probe spawns the creatures and logs their behaviour (see the notes in the delivery message).
* Not checked: how the models look underwater in daylight (the sea is murky in my software-rendered screenshots), boat handling, Windows, dedicated server.
* Guardian walking on uneven seabed and the slam timing are first versions: expect tuning.
