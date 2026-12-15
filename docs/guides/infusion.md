# Crystal Infusion (Craft & Ruin)

A potion system without fire or distilling: a limestone **Crystal Infusion Basin** turns water or amber sap plus reagents into an *essence*, which you carry in a reusable **Adventurer's Flask** (3 doses). Mod: `games/craft_and_ruin/mods/infusion`. (The older `magic` potions - one bottle, one craft - still exist.)

## Playing
1. **Craft** the basin (copper ingots, a Prism Focus Lens, 5 Carved Limestone Bricks) and flasks (2 per craft: glass + iron ingot).
2. **Fill**: right-click the basin with a water bucket (spring water; the bucket comes back, or right-click with an empty bucket to scoop it again) or amber sap.
3. **Add reagents** one at a time (right-click). When they match an essence the crystal flares and the pool changes colour. A pair that does not go together clouds the pool: the reagents are lost, the liquid stays.
4. **Dip**: right-click with an empty flask. You get a flask with 3 doses; the basin is empty again.
5. **Drink**: right-click; each dose turns the flask into the next emptier one, the last gives back the empty flask.

| Essence | Liquid | Reagents | Effect |
|---|---|---|---|
| Hearty | spring water | golden apple + wheat seeds | regeneration 60 s |
| Cave-Glow | spring water | gold ingot + wheat seeds | night vision 240 s |
| Ironbark | amber sap | iron ingot + wheat seeds | resistance 120 s |
| Ember-Shield | amber sap | coal + gunpowder | fire resistance 240 s |
| Tide-Stride | spring water | star coral + raw fish | water breathing 240 s |
| Purging | spring water | bone meal + feather | removes harmful effects |

(Order of reagents does not matter. The reagent items are stand-ins from what the game has; the poster's truffle, honey, gloom-moth dust, bramble resin, cinder-beetle gland and venom can replace them with `register_essence`.)

## For modders
```lua
-- a new essence (needs an effects id from the effects library; the flask pictures are infusion_flask_<picture or id>.png)
infusion.register_essence({ id = "swift", title = "Swift Essence", liquid = "spring_water",
    reagents = { "feather", "sugar" }, effect = "speed", duration = 120, color = { 0.6, 0.9, 1 } })
-- a new liquid (item -> what the player gets back, false = used up)
infusion.core.liquids.verdigris_brine = { title = "Verdigris Brine", items = { verdigris_bucket = "bucket" } }
```
`infusion_core.lua` is plain Lua with no engine calls (state, recipes, `add_liquid`, `add_reagent`); run `tests/infusion_test.lua` with any Lua 5.4. Textures are drawn by `tools/make_textures.py`.

## Status
Verified in a real run (software GL): water, two reagents, essence, flask with 3 doses, block variants and models. Not yet verified: drinking a dose in game, the Purging flask, multiplayer, Windows/Vulkan. Planned from the poster: liquid-swirl particles, a recipe book entry, Verdigris Brine and the poster's own reagent items.

## The basin works like the brewing stand (changed)

Right-click a basin with an item and it goes straight into the pool: a water bucket or amber sap fills it, a reagent sinks in, an empty flask is set in. Right-click with an empty hand (or when a kind of slot is full) and the **screen** opens: a liquid slot, two reagent slots and three flask slots, shift-click sends an item to the right slot. When the liquid and reagents make an essence the crystal glows and the arrow fills (12 s); then EVERY empty flask in the flask slots becomes a full flask (3 doses), the reagents are used up and the liquid is spent (a bucket stays behind, empty). The model now follows the poster: runic limestone pedestal, bronze corner blocks, a glowing pool sunk in the rim, and two bronze brackets bending in over the pool to the floating crystal.

Verified in a real run: filling by right-click with each item, brewing, flask output, bucket left over. Not verified: how the screen itself looks (a script cannot open it; please check it) and multiplayer.

