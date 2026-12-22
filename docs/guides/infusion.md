# Crystal Infusion (Craft & Ruin)

Fire-free potion making: a limestone **Crystal Infusion Cauldron** with a floating Prism Focus Crystal turns a natural liquid plus reagents into a *resonant essence*, which you carry in a reusable **Adventurer's Flask** (5 doses). Mod: `games/craft_and_ruin/mods/infusion`. (The older `magic` potions - one bottle, one craft - still exist.)

## Playing
1. **Craft** the cauldron (2 copper ingots, a Prism Focus Lens, 6 Carved Limestone Bricks) and flasks (2 per craft: glass + iron ingot).
2. **Fill the water base**: right-click the cauldron with a water bucket (spring water, the bucket comes back), amber sap, or **verdigris brine** (craft: water bucket + verdigris masonry).
3. **Add reagent and resonance**: right-click with reagents, one at a time. When they make an essence the crystal activates and the pool changes colour. A combination that does not go together clouds the pool: the reagents are lost, the liquid stays. A reagent the pool does not want is simply refused.
4. **Dip the flask**: right-click with an empty Adventurer's Flask. It comes back with **5 doses** and the cauldron is empty again.
5. **Drink**: right-click; each dose turns the flask into the next emptier one.

Empty hand: tells you what is in the cauldron. Sneak + empty hand: tips it out. There is no screen.

| Essence | Liquid | Reagents | Effect |
|---|---|---|---|
| Hearty | spring water | truffle + honey | regeneration 90 s |
| Cave-Glow | spring water | gloom-moth dust | night vision 240 s |
| Ironbark | amber sap | bramble resin | resistance 120 s |
| Ember-Shield | amber sap | cinder-beetle gland | fire resistance 240 s |
| Tide-Stride | verdigris brine | star-coral | water breathing 240 s |
| Purging | spring water | amber venom | removes harmful effects |

(Reagent order does not matter. Effects are the game's closest ones: "highlight creatures" for Cave-Glow is night vision, "knockback reduction" for Ironbark is resistance, until the effects library has those.)

## Where the reagents come from
New items: `infusion:truffle`, `honey`, `gloom_moth_dust`, `bramble_resin`, `cinder_beetle_gland`, `amber_venom`, `verdigris_brine`.
* **Block sources** (a small chance when a player breaks a block): truffle from dirt and grass, honey from flowers, bramble resin from leaves, gloom-moth dust from deep stone, cinder-beetle gland from magma/basalt.
* **Creature sources** (when something dies): amber venom from spiders, snakes, thornlings and scorpions; moth dust and beetle glands from creatures whose kind contains `moth`, `cinder` or `beetle`. Craft & Ruin does not have those moths and beetles yet.
* **Stand-in crafts** until it does: gloom-moth dust (bone meal + glass, 2), cinder-beetle gland (coal + magma block), amber venom (amber sap + bone meal). Switch them off with `infusion.standin_recipes = false` before the mod loads.

## For modders
```lua
-- a new essence (needs an effects id from the effects library; flask pictures are infusion_flask_<picture or id>.png,
-- the cauldron pool picture infusion_pool_e_<picture or id>.png; charges = doses, default 5)
infusion.register_essence({ id = "swift", title = "Swift Essence", liquid = "spring_water",
    reagents = { "feather", "sugar" }, effect = "speed", duration = 120, color = { 0.6, 0.9, 1 }, charges = 3 })
-- a new liquid (item -> what the player gets back, false = used up); its pool picture: infusion_pool_<name>.png
infusion.core.liquids.honey_mead = { title = "Honey Mead", items = { mead_bucket = "bucket" } }
-- a new reagent source
infusion.add_source({ item = "infusion:truffle", chance = 0.1, block = function(name, y) return name == "mycelium" end })
infusion.add_source({ item = "infusion:amber_venom", chance = 1, entity = function(kind) return kind == "mymod:wasp" end })
-- the same rules without the block: infusion.interact(x, y, z) is what a right-click calls
```
`infusion_core.lua` is plain Lua with no engine calls (`new_state`, `pour`, `add_reagent`, `dip`, `describe`, recipes); run `tests/infusion_test.lua` with any Lua 5.4 (39 checks). Textures: `tools/make_textures.py` then `tools/make_cauldron_textures.py`.

## Old worlds
The earlier Crystal Infusion Basin (brewing-stand screen) blocks `infusion:basin*` still exist and turn into cauldrons by themselves; what was inside them is lost. The old essences used stand-in reagents (golden apple, wheat seeds, iron...): the recipes now use the poster's.

## Status
Rules: 39 checks. Real game (software GL): pouring (bucket comes back), reagents, the crystal activating, per-liquid and per-essence pool colours, dipping a flask, wrong reagent refused, status message, and old basins turning into cauldrons all behaved.
Not yet verified: drinking each flask in game, creature sources (there are no such creatures), multiplayer (the cauldron uses the same server-side container data as chests, so a joined client's right-click is handled where `containers` is handled; not run with two clients), Windows/Vulkan.
