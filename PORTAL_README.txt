ROOT CAUSE (found from your pasted code): a mod that defines a bare
    function on_update(dt) ... end
REPLACES the global update hook. Everything loaded before it (the base libraries: portals, chat, hud, events...)
stops being ticked, so portals never notice the player. Your scaffolding does exactly this.
Fix: never overwrite on_update. Either use events.on("update", function(e) ... e.dt ... end)
(what the scaffolding in this zip does), or chain:
    local prev = on_update
    function on_update(dt, ...) ... if prev then return prev(dt, ...) end end
Check your other mods too:  grep -rn "^function on_update" games mods

DEBUG: /portaldebug toggles logging. The log shows "[Portals] tick: kinds=... authority=... players=..." (once at start, every 2 s when on),
a per-0.5 s line with your position and which portal you touch, light requests, and every trip's result or failure reason.
If you never see the "tick" line, on_update is being overwritten again by some mod.
