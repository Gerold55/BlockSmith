# Water, new terrain and personal looks

## Settling water in new terrain

World generators carve caves, place buildings and drop sand without working out what nearby water should do. That can leave a
single empty cell under the sea, seen as one square water face. Turn on settling and the engine wakes that water once, when a
**new** chunk is made:

```lua
if engine.set_fluid_settling then engine.set_fluid_settling(true) end
```

* It is off unless a game turns it on.
* It only touches newly generated chunks. Saved chunks update when a neighbouring block changes.
* Only renewable fluids (`infinite` in `engine.register_fluid`) are woken. Water beside an open mine can flood it.

## Renewable sources under water

A flowing cell with two or more sources beside it becomes a source when there is solid ground below it, or a source above or
below it. This applies also when more water is falling into it.

## Looks a player chooses for themselves

These change only what **this computer** draws, so one player can prefer an older look without changing anyone else's game.

```lua
engine.set_model_replacement("horse.geo.json", "horse_classic.geo.json")
engine.set_texture_replacement("horse_brown.png", "horse_classic_brown.png")
engine.set_model_replacement("horse.geo.json")        -- no second name: back to normal
```

Use the file names exactly as the entity definition or `set_texture` gives them. Replacements are forgotten when the world is
closed, so apply the player's saved choice again when they join.
