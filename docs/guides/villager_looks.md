# Villager looks and life stages

Hearthfolk are drawn by `games/craft_and_ruin/mods/creatures/tools/villagers2.py`. Run it to rebuild every model, picture and the shared animation file:

```bash
python3 games/craft_and_ruin/mods/creatures/tools/villagers2.py
```

Each villager is a Bedrock model with **articulated limbs** (bones `upper_arm_l/r` + `lower_arm_l/r` for shoulder and elbow, `upper_leg_l/r` + `lower_leg_l/r` for hip and knee, plus `body`, `head`) so they swing, bend and swing a tool. Files are `models/villager_<job>_<0|1>.geo.json` and `textures/villager_<job>_<0|1>.png`; skin 0 has short hair, skin 1 a darker tone with long hair and a braid (entity names end `_b`).

| entity | look | what it does |
|---|---|---|
| `villager_farmer` | straw hat, braces, hoe | farms |
| `villager_builder` | yellow hard hat, apron, tool belt, hammer | builds houses (scaffolding and all) |
| `villager_forager` | the lumberjack: plaid shirt, leather shoulder guard, felling axe | gathers wood |
| `villager_guard` | iron helm, chainmail and studded leather, shield and sword | guards the village |
| `villager_elder` | grey hair and beard, glasses, mantle, walking staff | advises |
| `villager_blacksmith` | headband, beard, leather apron, gloves, hammer | keeps to the village centre and works (forge comes with the community buildings) |
| `villager_cleric` | blue robe with gold trim, book and lantern | keeps to the village centre and works (chapel comes later) |
| `villager_youth` | apprentice: headband, burlap vest, wicker backpack | follows the village; becomes a farmer, builder, lumberjack or guard after about two minutes |
| `villager_child` | toddler: big head, linen tunic | plays; becomes a youth after about two minutes |

Change a job's colours or add a piece (a cube on a bone) in `build()` in the script, run it, and the next start uses it. Animations: `walk`, `idle`, `work` (the right arm swings the tool), `sleep`, `sit`.

Not done yet: the blacksmith and cleric are only assigned by hand (`/summon creatures:villager_blacksmith`) until their buildings exist; there is no separate adult female/male body, and clothes are baked into each picture (no layered wardrobe).
