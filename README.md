# Emberwatch: Ashen Veil — 2D Pixel-Art Action MMORPG

A real-time **2D Pixel-Art Action MMORPG** built in **Godot 4 (GDScript)** featuring authoritative local/LAN multiplayer, 4 interconnected world zones, 4 playable classes with 5 real-time skills each, aggro/leashing AI, boss cast bars & AoE telegraphs, NPC quests, gear upgrading, Backpack Tetris synergies, and optional roaming AI adventurers.

---

## Features

- **Real-Time 2D Action Combat**: Smooth 8-directional movement, cursor-aimed basic attacks, projectiles, melee cleave arcs, ground AoEs, buffs, dash-strikes, dodge rolls with brief i-frames, and status effects (`burn`, `bleed`, `poison`, `stun`, `slow`, `weakness`).
- **4 Playable Classes (5 Skills Each)**:
  - **Torch Warden** — Armoured sentinel with Shield Bash, Ember Halo, Iron Bastion, and Torch Lance.
  - **Gutter Stalker** — High-mobility assassin with Arterial Cut, Fan of Knives, Shadow Veil, and Shadowstep.
  - **Ember Scholar** — Ranged pyromancer with Cinder Bolt, Pyre Pillar, Entropy Nova, Astral Ward, and Meteor Volley.
  - **Ashbound Cleaver** — Heavy bruiser with Iron Cleave, Whirlwind, Seismic Leap, Blood Frenzy, and Splitting Throw.
- **4 Interconnected World Zones**:
  1. **Emberwatch Citadel** — Safe hub town with Quest Master *Marshal Vance*, Blacksmith *Forge-Wife Mara*, Class Trainer *Vesper the Exile*, and North Gate portal.
  2. **Ashen Outskirts** *(Lv 1–4)* — Open PvE hunting grounds and patrolling packs.
  3. **Fungal Catacombs** *(Lv 4–7)* — Dungeon raid zone guarded by **The Marrow Warden** (2-phase World Boss).
  4. **Abyssal Sanctum** *(Lv 7–10)* — Endgame zone ruled by **Malakor, Ashen Archon** (2-phase Raid Boss).
- **Authoritative LAN / Local Multiplayer (`ENetMultiplayerPeer`)**:
  - Host a listen server (solo with optional roaming AI adventurers, or open to LAN friends) and join from another client via IP & port (`7777`).
  - Live world snapshots, zone-aware combat/VFX sync, multiplayer chat (`Enter`), and atomic JSON character saves (`user://mmo_character.json`).
- **RPG Progression & Economy**:
  - Quest chain with XP, Gold, and Rare gear rewards.
  - Physical loot bag drops with randomized rarities and affixes (`24` monster types, `82` base items, `64` affixes, `28` perks).
  - Blacksmith gear reforging (`+1` to `+5` weapons & armour), potion vendor, and class switching.
- **Data-Driven Core & Test Suite**:
  - Pure GDScript core (`core/`), shared JSON balance tables (`data/`), Python combat balance simulator (`tools/python_prototype/sim.py`), and a 240-assertion headless Godot test suite (`tests/run_tests.gd`).

---

## Prerequisites

- **Godot Engine 4.3+** (Standard, non-.NET — tested on **Godot 4.8**)
- **Python 3.10+** *(optional, only needed to run the balance simulator or regenerate pixel-art/WAV assets; uses standard library only)*

---

## Quick Start

### 1. Clone the Repository

```bash
git clone https://github.com/ShahRachit30/emberwatch-ashen-veil.git
cd "dungeon crawler"
```

### 2. Run in Godot

- **Via Godot Editor**: Open Godot 4, click **Import**, select `project.godot`, and press **F5** to play.
- **Via Terminal (Windows PowerShell)**:
  ```powershell
  # If `godot` is in your PATH:
  godot --path .

  # Or using the WinGet Godot 4.8 installation path:
  & "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.8-stable_win64.exe" --path .
  ```

### 3. Solo or LAN Multiplayer

- **Host (Solo or Server)**: Enter your character name, pick a class, optionally check **Spawn Roaming AI Adventurers**, and click **HOST NEW REALM**.
- **Join (2nd Window / LAN Friend)**: Launch a second game instance, enter a different name, input the host IP (`127.0.0.1` for local testing) and port (`7777`), and click **JOIN SERVER**.

---

## Controls

| Action | Input |
| --- | --- |
| Move | `W` `A` `S` `D` or Arrow Keys |
| Basic Attack | Left Mouse Button (aimed at cursor) |
| Class Skills | `1`, `2`, `3`, `4` |
| Dodge Dash | `Space` |
| Drink Healing Potion | `Q` |
| Interact (Loot / Portal / NPC) | `F` or `E` |
| Equipment & Backpack | `I` |
| Quest Log | `L` |
| Online Roster & Leave | `P` |
| World Chat | `Enter` |
| Settings | `Esc` |

---

## Project Structure

```text
.
├── assets/                 # Procedural 2D pixel-art tileset/spritesheets, custom gothic font & WAV SFX
├── core/                   # Pure GDScript simulation (MMO server world, combat, loot, inventory, gen)
├── data/                   # JSON data tables (classes, skills, zones, quests, monsters, items, affixes, perks)
├── entities/               # Runtime Actor, Player, Monster, ItemInstance models
├── scenes/                 # Welcome, Server Lobby, 2D MMORPG World, Inventory, Settings, Main controller
├── services/               # Autoloads: NetworkManager, GameSession, SaveService, SettingsService, AudioBus
├── shaders/                # CRT scanline/glitch, 1-bit dither, and vignette shaders
├── tests/                  # Headless unit, determinism, MMO simulation, and generator fuzz tests
├── tools/                  # Python asset generators & Phase 0 balance simulator
├── export_presets.cfg      # Preconfigured Android & Web export presets
├── project.godot           # Godot 4 project configuration
├── requirements.txt        # Python tooling dependencies note
└── LICENSE                 # MIT License
```

---

## Testing & Tooling

- **Run Godot Headless Test Suite** (`240 assertions` covering combat math, inventory synergies, determinism, save roundtrips, MMO server simulation, and 200-floor generator fuzzing):
  ```powershell
  godot_console --headless --path . --script res://tests/run_tests.gd
  ```
- **Run Python Balance Simulator**:
  ```bash
  python tools/python_prototype/sim.py
  ```
- **Regenerate Pixel-Art Sprites, Title Font & SFX**:
  ```bash
  python tools/generate_mmorpg_assets.py
  python tools/generate_title_font.py
  python tools/generate_assets.py
  ```

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.
