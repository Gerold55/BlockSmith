# Copperflow conveyor belts (v62)

* **The tread runs.** `copperflow:belt` is drawn with 16 frames (`copperflow_belt_top_f0 .. f15`, made by `tools/make_textures_belt.py`) switched by the
  clock (see block_frames.md), one pixel per frame, at the speed items travel (`M.belt_item_speed * M.belt_travel` blocks a second, 1 by default).
* **A held belt stands still.** A signal on a belt swaps it to `copperflow:belt_stopped` (same facing, same drops, tread not moving) and back when the
  signal goes. The creative menu and the recipe still give `copperflow:belt`.
* **Items and blocks ride.** A dropped item or block on a belt is set to the belt's speed along it and eased to the middle of the lane across it, so a
  line of items stays a line. The belt ticks every 2 ticks (was 4). The next belt takes over where one ends (a corner turns them, a belt that ends over
  a funnel drops them in). Mobs and the player are pushed as before.
* **Settings** (`copperflow.machines`): `belt_speed` (3.0, the old push), `belt_item_speed` (the item set-speed, 1.65), `belt_travel` (0.6, what the
  engine's drag turns a set speed into), `belt_period` (2). The tread's speed follows them if you change them before the mod loads its models.

Checked (Linux, dedicated server + joined client): 12 belts east with four cobblestones dropped at the start travelled the line at 0.99 blocks a second,
steady, in the lane's middle (z .50) and resting on the top (y .25 above the belt); the tread's frames moved forward; a stopped twin showed in the line.
Unit tests: `tests/belt_test.lua` (15), `tests/machines_test.lua` (37, unchanged). Not checked: corners and funnel hand-over in game, Windows / Vulkan, many
belts at once, a joined player standing on a belt (the player is pushed as before).
