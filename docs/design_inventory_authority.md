## Inventory authority (added with invcore)
Found while preparing the survival-inventory port: inventory, hotbar, health and hunger are client-side state (survival/inventory.lua
`slots`, `hotbar.*`, playerdata.lua only mirrors them to the server). A guest with no game scripts therefore has nothing to run the
inventory, and a server can't trust it. Order of work:
1. Server-held per-player inventory (storage, hotbar, equipment, offhand) saved with the player; `players.inventory` Lua API (additive).
2. Engine: the client's hotbar becomes a mirror (server pushes `invcore` snapshots); placing/digging asks the server (dig drops go to the
   server inventory, place consumes there), held item for the hand/tooltips comes from the mirror. Single-player is the same path.
3. Survival screen as `forms` + `invcore` (server rules: equipment, crafting via `recipes.match`; client prediction from rules data).
4. Survival HUD as `hud` data; effect events; then the remaining client-only screens (see audit).
Step 1-2 are C++ in EngineCore/Net/PlayerMovement and touch files you edit, so they need your go-ahead and a patcher.
