# Lectern (Craft & Ruin)

A stand that holds a book. Click it and the book opens at its first two pages, side by side with a line down the middle, floating in front of **you** as plain
white text while you look at the lectern. Nobody else sees it: each player reads their own page.

| You do | What happens |
|---|---|
| Craft 3 reeds in a row | 3 paper |
| Craft 3 paper + leather | a book |
| Craft planks, stick, planks (T-shape, workbench) | a lectern of that wood (oak, birch, spruce, jungle, mangrove, dark oak, cherry, balsa when those planks exist) |
| Right-click the lectern holding a book | the book is set on it (one blank page) |
| Right-click the lectern | the book opens at pages 1 and 2 for you; the text floats in front of you while you look at it |
| Right-click again | the next two pages. After the last the text goes away (the book closes) |
| Sneak + right-click | the two pages before (on the first spread: closes it) |
| Right-click holding a **feather** (the quill) | a small screen to write the two pages you have open: four boxes for each page. **Save**, **New page** (at the end), **Delete** (one for each page) |
| Break the lectern | the lectern and a blank book drop. The writing stays with the lectern, not with the book |

Limits: **250 characters a page** (about 12 short lines, so it fits beside the other page and no line runs on), 50 pages a book.
The page's width is fixed and the text wraps inside it; a text bigger than the screen drops to the small font.

## Why only you see it

One code path for singleplayer, a hosted game and a dedicated server. A player's game only **asks** (`lectern:turn`, `lectern:write`,
`lectern:add`, `lectern:del`, `lectern:put` as mod messages). The world's side checks reach (8 blocks), cleans the text (control
characters dropped, `|` becomes `/`, runs of spaces become one, 250 characters), keeps the book in the block's data (saved with the chunk)
and remembers **which page each player is on**. The text of a page is sent as a `lectern:page` message to the player who clicked and to
nobody else; it is never put in the block's text, so players who did not click cannot get it by walking up. If a page is written while
others have it open, those readers (and only they) are sent the new text. A player who leaves is forgotten; breaking the lectern closes it.

**Page turning** (like the enchanting table's book): when your page changes, two leaves swing over the spine one after the other (`lectern.flip_seconds`, 0.6 s), each lifting and bending as it goes (its outer half trails behind). The model is `models/page_turn.geo.json` with the bones `page` (pivot on the spine) and `tip` (the outer half, a child of `page`). It is made in your game only, so nobody else sees your pages turn. Swap the model for your own as long as the bone names stay, the pivot is on the spine, and the leaf lies on the reader's right (+x) side.

**Sounds:** `lectern_page` (a swish and a soft flap) plays at the lectern when your page turns; `lectern_put` (a soft thud) when you set a book down. Both are made by `tools/make_lectern_sounds.py` (numpy + ffmpeg) and play in your game only, a little different in pitch each time.

Not done yet: a written book you can carry with its text; the model (placeholder: replace `models/lectern*.json`); the leaf's picture is a stand-in; the two sounds are synthesised stand-ins.

## For modders

```lua
lectern.register("willow", { planks = "planks_willow", texture = "willow_planks.png" })   -- a lectern of your own wood
lectern.pages(x, y, z) -> { "page text", ... }        lectern.reading(player) -> { x, y, z, page } or nil
lectern.is_lectern(block_name)   lectern.limits       -- chars, pages, reach
lectern.handle(player, "lectern:turn", "x,y,z|1")     -- the server's side (the tests call it)
```

Models: `tools/make_lectern_assets.py` writes the placeholders; any Blockbench JSON with the same file names replaces them
(`lectern_<wood>.json` empty, `lectern_<wood>_book.json` with the book).
Files: `games/craft_and_ruin/mods/lectern/`. Test: `mods/lectern/tests/lectern_test.lua` (plain Lua: the server, two players and the host's own game in one state).
