# Combat & Rift Balance Report — Emberwatch: Ashen Veil

Simulated via `tools/python_prototype/sim.py` reading `data/balance/combat_balance.json`, `data/balance/mmo_balance.json`, `data/monsters/monsters.json`, `data/classes/classes.json`, `data/perks/perks.json`, and `data/items/items.json`.

## Tuned `data/balance/combat_balance.json` Scaling Parameters

| Parameter | Before | Tuned Value | Effect |
| :--- | :--- | :--- | :--- |
| `scaling.monster_hp_per_depth` | `0.14` | **`0.17`** | Steeper late-Rift durability curve (depths 6–10) |
| `scaling.monster_dmg_per_depth` | `0.10` | **`0.12`** | Punishes under-geared deep dives without spiking floor 1 |
| `scaling.elite_hp_bonus` | `0.40` | **`0.42`** | Meaningful elite sub-boss encounters |
| `scaling.elite_dmg_bonus` | `0.20` | **`0.22`** | Rewards dodging telegraphs & crowd control |

## Simulation Output (`python tools/python_prototype/sim.py`)

```text
Data check: monsters=32, items=82, affixes=64, perks=28, classes=4
Policy=cautious | win_rate=  0.0% | avg_depth=5.42 | top_deaths=[('The Marrow Warden', 88), ('Marrow Golem', 25), ('Ossuary Brute', 23)]
Policy=greedy   | win_rate=  0.0% | avg_depth=3.50 | top_deaths=[('Ossuary Brute', 42), ('Rusted Sentinel', 38), ('Sepulchre Hound', 32)]
Policy=random   | win_rate=  0.0% | avg_depth=3.52 | top_deaths=[('Ossuary Brute', 44), ('Rusted Sentinel', 37), ('Tomb Stalker', 37)]
RiftBot=competent (10F) | win_rate= 12.2% | avg_depth=8.96 | top_deaths=[('Malakor, Ashen Archon', 209), ('Obsidian Hulk', 45), ('Dread Knight', 42), ('Pale Nosferatu', 41), ('Sanctum Reaver', 40)]
```

### Summary
- **Target Clear Rate (Normal 10-Floor Rift, 3 Revives)**: **12.2%** (within the **5% – 15%** target window) across 1,000 simulated runs rotated across all 4 classes.
- **Average Depth Reached**: **8.96 / 10** floors.
- **Primary Attrition Sources**: Final boss **Malakor, Ashen Archon** (209 kills) followed by Sanctum heavy hitters (**Obsidian Hulk**, **Dread Knight**, **Pale Nosferatu**, **Sanctum Reaver**).
