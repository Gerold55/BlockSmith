# Moving textures on model blocks (v62)

A model block (a block with a `model`) can be drawn as a list of models in turn, switched by the clock. The frames are ordinary models that differ in
their texture (or anything else), so a belt tread, a bubbling pot or a flickering screen needs no shader and no entity.

```lua
for k = 0, 15 do engine.register_model("belt_f" .. k, { textures = { top = "belt_top_f" .. k, side = "belt_side" }, elements = { ... } }) end
engine.set_block_frames("mymod:belt", { "belt_f0", "belt_f1", ... "belt_f15" }, 16)   -- the models, frames per second
engine.clear_block_frames("mymod:belt")      engine.clear_all_block_frames()
engine.get_block_frames("mymod:belt") -> fps, count | nil
```

* It is this game's picture only (nothing is saved or sent), so the mod calls it when it loads, in every game (a server's stub ignores it).
* The block's own `model` is what is used for the inventory, the hand and the selection box; the frames are what is drawn in the world.
* Facing / rotation / spin work as before (the frames are turned like the block's model).
* The frame is a function of the clock, so every block of that name shows the same frame. A negative rate runs the frames backwards.
* No shader is touched: it works the same in the OpenGL and the Vulkan renderer. Up to 256 frames. Keep the frames' models the same size.
* Blocks drawn in the chunk mesh (plain cubes) use the `animation = { frame_time }` strip instead; this is for model blocks.

Checked: a 16-frame belt on a joined client; frame 0 and frame 3 shown in turn move the tread 3 pixels in the expected direction. Not checked: Windows / Vulkan.
