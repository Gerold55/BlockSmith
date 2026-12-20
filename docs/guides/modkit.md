# modkit: mods that build on the engine and on each other
`local modkit = require("modkit")` (lualib/modkit.lua, no engine change). Test: tests/modkit_test.lua (21 checks).
* **Features:** `modkit.has("assembly")`, `modkit.require_features("assembly", "structure")`: use new engine parts and fail with a clear message on an older engine.
* **Services (mod APIs):** `modkit.provide("mymod:machines", "1.2.0", api)`; others `modkit.use("mymod:machines", ">=1.0")` (api or nil + why) or `modkit.need(name, "^1")` (error telling what to install).
  Rules: `"1.2"` (1.2.x), `">=1.2"`, `">1.2"`, `"^1.2"` (1.2 up to 2), `"*"`.
* **Entrypoints:** the owner `modkit.run("mymod:blocks", register)`; any mod `modkit.on("mymod:blocks", fn)` before or after (late ones are called at once). One failing listener never stops the rest.
Not part of this yet: loading order by dependency and a `depends` line in mod.conf (needs the native mod loader: a patch for you to approve).
