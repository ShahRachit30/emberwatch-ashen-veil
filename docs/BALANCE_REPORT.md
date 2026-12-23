# Balance Report — Real Godot Simulation vs. Python Model

## 1. Methodology

`tools/balance_bot.gd` drives the real authoritative `MMOServerWorld`, `RiftManager`, `CombatSystem`, `MonsterAISystem`, `LootSystem`, `StatusSystem`, and `DungeonGenerator` at the real **20 Hz** server tick (`dt = 0.05s`) with zero rendering, using scripted inputs (`apply_player_input`, `handle_npc_action`, `handle_inventory_action`):

- **Policies**:
  - `random`: Explores randomly with minimal BFS drift, ignores enemy telegraphs, fires skills at random, rarely drinks potions.
  - `cautious`: Uses BFS pathfinding with line-of-sight checks, kites monsters when hurt or waiting on basic cooldowns, steps out of AoE telegraphs, and drinks quick-slot healing potions at `<= 55%` HP.
  - `competent`: Prioritizes bosses/casters/elites, casts off-cooldown skills and buffs, spends earned talent points (`vital_ash`, `ember_blade`, `iron_skin`, `critical_focus`, `deadeye`, `swift_step`), equips stronger weapon/armour drops, loots bags along the route, dashes (`Space`) out of urgent telegraphs, drinks quick-slot or bag potions at `<= 48%` HP, and plays defensively when `<= 1` revive remains and HP drops below `36%`.
- **Scope & Runtime Tradeoff**: **100 rifts per policy (300 total 10-floor rifts)** across deterministic seeds **`10000–10099`** rotating evenly across all 4 classes (`warden`, `rogue`, `arcanist`, `sentinel` — 25 runs/class/policy). At full 20 Hz real-time simulation (~3–5 simulated minutes per rift, ~4.2M–5.5M ticks across 300 rifts), 500 rifts/policy sequentially would exceed 60 minutes; running 100 rifts/policy in 4 parallel shards took ~13.9 minutes wall-clock (`build/balance_results.csv`, gitignored under `build/`).

## 2. Python Model vs. Un-Tuned Godot Truth

| Engine / Run | Policy | Runs | Clear Rate | Avg Floor | Notes |
| :--- | :--- | ---: | ---: | ---: | :--- |
| `tools/python_prototype/sim.py` | `competent` | 1,000 | **12.20%** | 8.96 | Turn-based abstraction (`combat_balance.json`) |
| Un-tuned Godot `MMOServerWorld` | `competent` | 40 | **70.00%** (28/40) | 9.60 | **+57.8 pp gap** (> 10 pp threshold) |
| Un-tuned Godot `MMOServerWorld` | `cautious` | 40 | **0.00%** (0/40) | 6.65 | Died mainly to Floor 5 `Ranged Foe` |
| Un-tuned Godot `MMOServerWorld` | `random` | 40 | **0.00%** (0/40) | 3.98 | Died early F2–F5 |

Because real-time dodging, dashing i-frames, slower `0.72x` monsters, and `2.2 HP/s` out-of-combat regen allowed a competent bot to clear **70.0%** of 10-floor rifts, we treated the Godot simulation as ground truth and added Rift/MMO tunables in `data/balance/mmo_balance.json` (leaving Classic Roguelike `combat_balance.json` untouched):
- `player.wild_hp_regen_per_sec`: `2.2` -> **`1.0`** (wired from JSON into `MMOServerWorld._step_players`)
- `monsters.speed_scale`: `0.72` -> **`0.78`**
- `monsters.attack_cooldown_sec`: `1.25` -> **`1.10`**
- `rifts.rift_hp_per_floor`: **`0.07`**, `rifts.rift_dmg_per_floor`: **`0.095`**, `rifts.rift_boss_dmg_mult`: **`1.20`**

## 3. Calibrated Results (`seeds 10000–10099`, 10-Floor Normal Rifts)

Re-running 300 rifts (100/policy) on the tuned `data/balance/mmo_balance.json`:

| Policy | Runs | Clear Rate | Avg Floor | Avg Deaths | Avg Sim Min | Avg Potions | Avg Gold | Avg Level |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `random` | 100 | **0.00%** (0/100) | 3.76 | 2.74 | 4.49 | 0.35 | 58.5 | 2.82 |
| `cautious` | 100 | **0.00%** (0/100) | 5.09 | 3.93 | 2.79 | 0.52 | 211.0 | 4.52 |
| `competent` | 100 | **8.00%** (8/100) | 8.63 | 3.42 | 4.27 | 3.27 | 1,048.8 | 5.49 |

### Class Breakdown (`competent`) and Death Causes
- **Per-Class Clears (`competent`, 25 seeds/class)**:
  - `sentinel`: **5/25 (20.0%)**
  - `warden`: **3/25 (12.0%)**
  - `arcanist`: **0/25 (0.0%)**
  - `rogue`: **0/25 (0.0%)**
- **Primary Run-Ending / Death Causes**:
  - `competent` primary run endings (among 92 non-victories): `Ranged Foe` (**30**), `Boss AoE` (**21**), `Timeout` @ 6m (**17**), `Obsidian Hulk` (**4**), `Gloom Widow` (**4**); total deaths peaked at **Floor 5** (103 deaths across 100 runs) and **Floor 10** (116 deaths across 100 runs).
  - `cautious` total deaths by floor: `F2:3, F3:11, F4:39, F5:330, F6:4, F7:6` (overwhelmed by Floor 5 boss/ranged pressure without dashing/prioritizing casters).
  - `random` primary endings: `Timeout` (38), `Ranged Foe` (17), `Boss AoE` (7), `Sepulchre Hound` (5), `Ossuary Brute` (5).

## 4. Bugs Found During Bot Calibration

Running real `MMOServerWorld` + `RiftManager` against scripted bots uncovered three real bugs fixed in this phase:
1. `CombatSystem.step_projectiles` & `step_telegraphs` crashed with out-of-bounds `remove_at(i)` when a fatal hit destroyed the Rift instance (`RiftManager.destroy_instance` mutated `world.projectiles` / `world.telegraphs` mid-loop).
2. `LootSystem.handle_interact` had an infinite-gold / blocked-portal bug when interacting with a gold+item loot bag while the Tetris backpack was full.
3. `MMOServerWorld._step_players` used a stale `zid` local variable after `tick_player_statuses` killed a player on their final Rift revive and destroyed the Rift zone.

## 5. CI Balance Gate

`.github/workflows/balance.yml` runs a weekly scheduled (`cron`) / `workflow_dispatch` headless sweep checking that `competent` stays within `min_clear..max_clear` (default `0.05..0.15`) and `random <= 0.01`, leaving PR CI fast.

## 6. Known Limitations

- **Bots are not humans**: Bots cannot pre-buy hub potions, socket Blacksmith gems, pre-stack upgrades (`weapon_upgrade`/`armour_upgrade`), or coordinate co-op Rift parties; human players entering Rifts with town upgrades and teammates will clear noticeably higher than 8%.
- **Class disparity**: `arcanist` (squishy cast times) and `rogue` (pure melee exposure) cleared `0/25` under this fixed bot policy compared to `sentinel` (`5/25`) and `warden` (`3/25`); tuning class survivability or bot cast positioning is a clear next step.
- **Floor 5 spike & timeouts**: Floor 5 mid-boss + ranged packs account for the sharpest wall before Floor 10, and 17/100 `competent` runs still hit the 6-minute simulated cap in sprawling deeper layouts.
