# Recipe viewer (new) + Questing (moved)

Unzip over the game folder. New: `mods/recipe_viewer/`, `docs/guides/recipe_viewer.md`. Moved: Questing now lives in
`mods/questing/` (it is not part of Craft & Ruin; delete the old `games/craft_and_ruin/mods/questing/` folder if you unzipped the first version).
Both are OFF until you switch them on (Mods screen, or add to `mods/game_mods_craft_and_ruin.txt`):
    recipe_viewer = true
    questing = true
For the **+** button, paste `fill_grid_hunk.lua` into `games/craft_and_ruin/mods/survival/inventory.lua` (instructions at its top).
No C++ and no CMake changes. ROADMAP lines: "Recipe viewer (JEI-style) mod - done", "Questing mod - done".
