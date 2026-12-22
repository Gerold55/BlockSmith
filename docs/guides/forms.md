# Declarative forms

A **form** is a screen described as data: a tree of widgets (columns, rows, buttons, fields, sliders, lists, item slots ...).
Your server code opens it for one player, the player's game draws it, and every click comes back to your code as
*"this action, with these values"*. You never write drawing code, and the player needs no mod.

```lua
local ui = forms
forms.open("Alex", {
    title = "Shop",
    body = ui.column{ gap = 0.4,
        ui.label("Buy something, Alex"),
        ui.row{ ui.field{ id = "amount", value = "1", numeric = true, width = 4 },
                ui.dropdown{ id = "what", options = { "Apple", "Bread" }, width = 6 } },
        ui.checkbox{ id = "gift", text = "Wrap it as a gift" },
        ui.label("", { id = "msg" }),
        ui.row{ ui.button{ text = "Buy", action = "buy" }, ui.button{ text = "Cancel", action = "@close", danger = true } },
    },
    on_action = function(player, action, values, form, extra)
        if action == "buy" then form:set("msg", { text = "Bought " .. values.amount .. " x " .. values.what }) end
    end,
})
```

Try the examples: copy `examples/forms_demo` into your mods and type `/formsdemo`.

## Why this design

* **One code path.** Singleplayer, a hosted game and a dedicated server all do the same thing: the server opens, the client draws, the
  client reports. (The host's own game is a client of its own server.) Nothing to write twice, nothing to test twice.
* **Data only.** Everything that travels is text, numbers, true/false and lists (the HUD's text format). A server can never run code
  in a player's game, and a game can never run code on the server.
* **The server is in charge.** The server checks every message (see "What the server checks"). `on_action` only ever sees clean values.
* **Automatic layout.** The player's game measures the text, so long or translated texts fit. Sizes are in "units", like `ui_kit`.

## Widgets

Builders return plain tables; you can also write `{ type = "column", ... }` by hand, build the tree from JSON or from a function.
Numbered entries of a container are its children.

| Group | Builder | Props |
|---|---|---|
| Containers | `column{...}` | `gap`, `padding`, `align` (left, center, right) |
| | `row{...}` | `gap`, `align` (top, center, bottom); a child with `grow = true` takes the free width |
| | `grid{ columns = 3, ...}` | `gap`; cells fill row by row |
| | `panel{ title, ...}` | a framed box with an optional title, `padding` |
| | `tabs{ id, { id, title, ...children }, ... }` | the tab is switched on the player's side; the form is as big as the biggest tab |
| | `scroll{ id, height, ...}` | scrolls when its content is taller |
| Display | `label(text)` or `label(text, props)` | `size`, `color` ("#rrggbb"), `align` |
| | `text{ text, width }` | wrapped paragraph |
| | `image{ path, width, height }`, `item{ name, count, size }`, `progress{ id, value 0..1, text, color }` | |
| | `separator()`, `spacer{ width, height }` | |
| Input | `button{ id, text, action, disabled, danger, tooltip, extra }` | always reports its action |
| | `checkbox{ id, text, value }` | |
| | `slider{ id, text, min, max, step, value, width }` | |
| | `field{ id, text, value, width, placeholder, max_length, numeric, password }` | `action` = when Enter is pressed |
| | `dropdown{ id, text, options, value }` | |
| | `list{ id, items, value, height }` | `value` is the selected index; `action` = double-click |
| | `slots{ id, items, columns, size, action }` | item slots; a click reports `extra = { slot, button, shift }` |

Every widget also takes `id`, `width`, `height`, `fill` (take the container's width), `grow`, `visible = false`, `tooltip`, `color`.
`text` on a slider, field or dropdown is a small caption above it.

**Actions.** A button always reports its `action` (or its `id` when it has none). Other widgets report only when you give them an
`action`; a slider with an action reports while the player drags it (at most every 0.15 s), good for live previews.
The action `"@close"` just closes the screen on the player's side (your `on_close` still runs).

**Values.** `on_action(player, action, values, form, extra)`: `values` has an entry for every input in the form (`values.amount`,
`values.gift` ...), always of the right type. Checkbox: `true`/`false`. Slider: a number in range, on its step. Field: text (a string, even
with `numeric`; use `tonumber`). Dropdown: one of the options. List: an index or `nil`.

## Changing a form while it is open

```lua
form:set("msg", { text = "Bought!" })           -- any prop of the widget with that id
form:set("wares", { items = {...}, value = 2 })
form:set("buy", { disabled = true })
form:set_body(newTree)                          -- swap the whole screen
form:close()
```

A `set` is checked and cleaned like the first tree, travels as a small message, and the server's own copy changes too (so a button you
disabled stays disabled even if a client tries to use it).

## The rest of the API

| Call | What it does |
|---|---|
| `forms.open(player, def)` | `def = { title, body, on_action, on_close, data, closable }`. One form per player: a new one replaces the old (`on_close` runs with reason `"replaced"`). Returns the form. |
| `forms.open(player, "mymod:name", ctx)` | Opens a form registered with `forms.register(name, function(ctx, player) return def end)`. |
| `forms.close(player)`, `forms.get(player)`, `forms.is_open(player)` | |
| `form.player`, `form.id`, `form.data` | `data` is yours: keep the form's state there (the shop's coins). |
| `on_close(player, form, reason)` | reasons: `closed_by_player` (Esc or "@close"), `closed_by_server`, `replaced`, `left`. |
| `forms.validate(tree)` / `forms.normalize(tree)` | check a tree and see what would travel. |
| `forms.style` | `gap`, `padding`, `row_h`, `text_size`, `max_w`, `max_h` (a taller form scrolls). |
| `forms.limits` | the caps below. |

## What the server checks

A hacked game can send anything, so the server never trusts a message:

* the form must be the one the server opened **for that player** (another player's form id is refused);
* the action must exist in the tree, and its widget must not be disabled;
* every value is cut down to its widget's rules: text length and control characters, number range and step, the choice must be one
  of the options, a list index must exist; values for ids not in the tree are dropped; a bad value is replaced by the tree's own;
* slot clicks must name a real slot;
* at most about 40 messages a second per player (the rest are ignored);
* trees are cleaned when you open them: unknown props are dropped, numbers clamped, text cut to 2000 characters, at most 500
  widgets, 12 levels deep, 120 children per container, 512 list items. A tree that breaks these rules is an **error for you** when you open it
  (so you find the mistake), never a crash for the player.

Your `on_action` runs in `pcall`: an error is printed and the server carries on.

## Item slots (machines, shops, storage)

`slots` shows items and reports clicks; it does not move anything. You decide what a click means: read the slot, change your container
(`capabilities` / `containers`), then `form:set("chest", { items = newList })`. `examples/forms_demo` shows a chest and a bag with click =
one item and shift-click = the stack.

## Your own widget

```lua
forms.register_type("mymod:gauge", {
    props = { "value", "text" },                         -- which props survive cleaning
    natural = function(node, measure) return 6, 1 end,   -- width, height in units  (measure(text, size) -> width)
    draw = function(node, f, st)                         -- f is a ui_kit frame; node._x, _y, _w, _h are where it goes
        f:box(node._x, node._y, node._w * (node.value or 0), node._h, { 0.3, 0.8, 0.4, 1 })
    end,
})
```

It must be registered on the server and in the players' games (a client mod); a game that does not know the type ignores that widget.
Container types can give a `place(node, x, y, w, h)` that positions their children with `forms._place`.

## What was checked

`tests/forms_test.lua` (73 checks, plain Lua): cleaning and limits, the layout (rows, grow, grids, wrapping, tabs, hidden widgets),
every server rule above against hostile messages, live changes, closing, two players, a flood of clicks, registered forms.
In the real game (singleplayer): the three examples opened, were drawn, and the server's changes came back to the screen (see the
ROADMAP entry). Not checked: two real players on a dedicated server, controller navigation, the narrator for forms.
