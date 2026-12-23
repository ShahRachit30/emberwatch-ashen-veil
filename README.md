# Emberwatch: Ashen Veil — Co-op 2D Action RPG & Procedural Rifts

[![CI](https://github.com/ShahRachit30/emberwatch-ashen-veil/actions/workflows/ci.yml/badge.svg)](https://github.com/ShahRachit30/emberwatch-ashen-veil/actions/workflows/ci.yml)

**Version `2.1.0`** — A real-time **2D Pixel-Art Co-op Action RPG** built in **Godot 4.8 (GDScript)** featuring authoritative multiplayer (ENet UDP & WebSocket), 4 interconnected world zones, **Seeded Procedural Rift Dungeons** (5–10 floors with Daily UTC seeds & party instances), **Classic Turn-Based ASCII Roguelike** mode, **Backpack Tetris** synergies, Level 20 talents, Blacksmith gem socketing, accessibility & multi-language UI, Docker/Caddy online hosting, and full **Android touch controls**.

---

## Media & Screenshots (`docs/media/`)

| Welcome Screen | Class Lobby & Server Browser |
| :---: | :---: |
| ![Welcome Screen](docs/media/welcome_screen.png) | ![Title Lobby](docs/media/title_lobby.png) |

| Emberwatch Citadel (World & Touch HUD) | Touch Backpack Tetris |
| :---: | :---: |
| ![Emberwatch Citadel](docs/media/emberwatch_citadel.png) | ![Backpack Tetris](docs/media/backpack_tetris.png) |

| Classic Turn-Based ASCII Roguelike | Gameplay Preview GIF |
| :---: | :---: |
| ![Classic Roguelike](docs/media/classic_roguelike.png) | *Add `docs/media/gameplay_preview.gif` here (`tools/media_capture.gd` / screen capture)* |

---

## Game Modes

1. **2D Action RPG Co-op Realm (Host / Dedicated Server / Join)**
   - **4 Classes (5 Skills Each)**: Torch Warden, Gutter Stalker, Ember Scholar, and Ashbound Cleaver.
   - **4 Interconnected Zones**: Emberwatch Citadel (safe hub), Ashen Outskirts *(Lv 1–4)*, Fungal Catacombs *(Lv 4–7)*, and Abyssal Sanctum *(Lv 7–10)*.
   - **Progression**: Level cap **20**, Talent choices every 2 levels, **16 quests** (multi-step Ember story chain + repeatable bounties), **32 monster types**, Blacksmith reforging (`+1`..`+5`) & **Runic Gem Socketing** (`Ruby Shard`, `Onyx Ward`, `Sapphire Spark`).
2. **Seeded Procedural Rift Dungeons *(New)***
   - Enter the **Rift Obelisk** in Emberwatch Citadel (`[18, 9]`) solo or as a shared **Party Code**.
   - Play the **Daily Rift** *(UTC `YYYYMMDD` seed)* or enter any manual seed (`5`–`10` floors), featuring depth-scaled monsters, Final-Floor Boss guardians, **3 shared revives**, and a Victory / Ejection summary displaying your run seed.
3. **Classic Roguelike Mode (Turn-Based ASCII)**
   - Launchable directly from the Title Screen (`CLASSIC ROGUELIKE (TURN-BASED)`), powered by the shared deterministic core (`core/turn/`, `core/gen/`, `FloorValidator`).

---

## Quick Start

### 1. Clone the Repository

```bash
git clone https://github.com/ShahRachit30/emberwatch-ashen-veil.git
cd emberwatch-ashen-veil
```

### 2. Run in Godot (4.8 Standard, Non-.NET)

- **Via Godot Editor**: Open **Godot 4.8**, click **Import**, select `project.godot`, and press **F5**.
- **Via Terminal (Windows PowerShell)**:
  ```powershell
  godot --path .
  ```
- **Via Terminal (Linux / macOS)**:
  ```bash
  godot --path .
  ```

---

## Controls (Desktop & Android Touch)

| Action | Desktop (Keyboard / Mouse) | Android / Touch Controls (`>= 48 dp`) |
| :--- | :--- | :--- |
| Move | `W` `A` `S` `D` or Arrow Keys | Virtual Thumb Joystick (mirrorable via *Left-Handed*) |
| Aim | Mouse Cursor | Drag-to-Aim zone on action half |
| Basic Attack | Left Mouse Button | `ATK` button |
| Class Skills 1–4 | `1`, `2`, `3`, `4` | `S1` – `S4` thumb arc buttons |
| Dodge (i-frames) | `Space` | `DASH` button |
| Healing Potion | `Q` | `HEAL` button |
| Interact / Portal / Rift | `F` or `E` | `ACT` button |
| Backpack Tetris | `I` | Tap grid items to inspect, drag-to-move (snap-to-fit), **Rotate**, **Auto-Arrange** |
| Talents / Quests / Party | `T` / `L` / `P` | HUD Top-Center Menu Bar (`Bag`, `Talents`, `Quests`, `Online`, `Menu`) |
| Chat / Settings | `Enter` / `Esc` | Tap chat input / `Menu` button |

> On desktop devices without a touchscreen, you can preview mobile controls anytime via **Settings -> Touch Controls -> Always On**.

---

## Multiplayer, Transport & Dedicated Server

- **Desktop / Android**: Connects over **`ENetMultiplayerPeer`** (UDP port `7777` by default). Enter host IP & port in the Lobby.
- **Web (`HTML5`) / URL Relay**: Automatically uses **`WebSocketMultiplayerPeer`** (also toggleable on desktop via **Use WebSocket Server URL**) supporting `ws://` and `wss://` URLs.
- **Run Headless Dedicated Server** (zero UI, rate-limited & hardened via `ServerGuard`):
  ```bash
  # ENet (Desktop / Android clients)
  godot --headless --path . -- --server --port=7777

  # WebSocket (Web browser clients)
  godot --headless --path . -- --server --port=7777 --ws
  ```
  See [docs/DEDICATED_SERVER.md](docs/DEDICATED_SERVER.md) and [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for full details.

---

## Android & Web Builds

- **Android Debug APK** (Landscape, `arm64-v8a`, `INTERNET` enabled in `export_presets.cfg`):
  ```bash
  godot --headless --path . --import --quit
  godot --headless --path . --export-debug "Android" build/android/emberwatch_ashen_veil.apk
  ```
  See [docs/ANDROID_TEST_CHECKLIST.md](docs/ANDROID_TEST_CHECKLIST.md) for SDK/keystore setup and on-device QA checklist.
- **Web Build (`HTML5`)** *(uses `variant/thread_support=false` in `export_presets.cfg`, so `COOP`/`COEP` cross-origin isolation headers are not required; enable `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp` only if you turn thread support on)*:
  ```bash
  godot --headless --path . --import --quit
  godot --headless --path . --export-release "Web" build/web/index.html
  ```
- *(Both export presets target **Godot 4.8-stable** templates.)*

---

## Testing & Tooling

- **Headless Test Suite (`351` assertions across combat, Tetris inventory, server hardening, delta loss simulation, Rift determinism, and 500-seed fuzz)**:
  - **Windows (PowerShell)**:
    ```powershell
    godot --headless --path . --script res://tests/run_tests.gd
    ```
  - **Linux / macOS**:
    ```bash
    godot --headless --path . --script res://tests/run_tests.gd
    ```
- **Python Balance & Rift Simulator** *(see [docs/BALANCE_REPORT.md](docs/BALANCE_REPORT.md))*:
  ```bash
  python tools/python_prototype/sim.py
  ```
- **Regenerate Screenshots (`docs/media/`)**:
  ```bash
  godot --path . -- --capture-media
  ```

---

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) — Layer architecture & client–server network diagram
- [docs/DEDICATED_SERVER.md](docs/DEDICATED_SERVER.md) — Headless `--server` flags, firewall & WebSocket proxy guide
- [docs/PERF.md](docs/PERF.md) — Measured delta-snapshot bandwidth (`13.0 KB/s` @ 20 Hz per client)
- [docs/BALANCE_REPORT.md](docs/BALANCE_REPORT.md) — Tuned scaling parameters & 1,000-seed Rift win rates (`12.2%`)
- [docs/ANDROID_TEST_CHECKLIST.md](docs/ANDROID_TEST_CHECKLIST.md) — Android SDK steps & device test checklist
- [docs/DECISIONS.md](docs/DECISIONS.md) — Phase-by-phase engineering decision log
- [CHANGELOG.md](CHANGELOG.md) — Release history

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.
