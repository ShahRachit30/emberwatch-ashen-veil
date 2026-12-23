# Architectural & Design Decisions

## Phase 1: Bug Fixes & Server Hardening

1. **Dedicated Server Entry Point (`--server`)**:
   - Chosen approach: `--server` (plus `--port=<N>`, `--no-ai-allies`) handled directly in `scenes/main.gd`, instantiating `MMOWorldScene` with `is_dedicated_server = true` (skipping all UI/viewport/input setup) instead of creating a second root scene with a different node path.
   - Rationale: Godot 4 `@rpc` calls require matching SceneTree node paths between server and clients (`/root/Main/MMOWorldScene`). Reusing the exact node path guarantees zero RPC path mismatches.

2. **NPC Interaction Proximity & Quest Log (`[L]`)**:
   - `handle_npc_action` enforces zone and NPC proximity (`npc_interact_range_px` from `data/balance/mmo_balance.json`) by default (`enforce_distance = true`) on all network RPCs.
   - Pressing `L` anywhere in the world opens the Quest Log in read-only mode so players can track objectives, while Accept / Turn-In buttons only appear when standing near Marshal Vance in Emberwatch Citadel.

3. **Tunables in `data/balance/mmo_balance.json`**:
   - Rate-limit token buckets, name/chat length caps, NPC/portal/loot interaction ranges, and combat/monster scaling constants are stored in `data/balance/mmo_balance.json` and loaded via `GameData`.

## Phase 2: Structure & Static Typing

1. **System Decomposition & Typed Models**:
   - Split `MMOServerWorld` into `StatusSystem`, `QuestSystem`, `CombatSystem`, `MonsterAISystem`, `AllyAISystem`, `LootSystem`, and `NpcSystem` under `core/mmo/systems/`, operating on typed `RefCounted` models in `core/mmo/models/` (`MMOPlayerState`, `MMOMonsterState`, `MMOAllyState`, `MMOProjectileState`, `MMOTelegraphState`, `MMOLootBagState`).
   - Kept compact wire keys (`i`, `n`, `p`, `f`, `h`, `mh`, etc.) in `to_snapshot()` while keeping `from_snapshot()` backwards-compatible with long keys.

2. **Client Scene Split (`NetSession` + `MMOModals`)**:
   - Split `MMOWorldScene` into `NetSession`, `WorldRenderer`, `InputController`, `MMOHud`, and `MMOModals` so every script in `core/mmo/` and `scenes/mmo/` stays well under 500 lines.
   - All `@rpc` endpoints live on the `NetSession` child node (`/root/Main/MMOWorldScene/NetSession`) instantiated identically on dedicated servers, hosts, and clients.

## Phase 3: Networking Quality

1. **ACK-Indexed Delta Snapshots**:
   - `MMOServerWorld` keeps a rolling 16-frame snapshot history per peer and diffs against the peer's latest acknowledged `q` (`ack_seq` carried inside `rpc_submit_input`) rather than discarding all packets after an unreliable drop.
   - `ClientNetState` mirrors a rolling history by `q` so delayed deltas against older acknowledged bases apply without stalls. Full snapshots are reserved for initial join, `zone_changed`, and reliable inventory/NPC state mutations.

2. **WebSocket + ENet Transport Abstraction**:
   - `NetworkManager` auto-selects `WebSocketMultiplayerPeer` on Web (`OS.has_feature("web")`) and supports switching between `ENetMultiplayerPeer` (UDP) and WebSocket URLs (`ws://` / `wss://`) in both the lobby (`TitleScreen`) and dedicated server (`--ws`).

## Phase 4: Android Touch Controls & Mobile UX

1. **`TileMapLayer` Scale & Batched `Sprite2D` Pool**:
   - Ground and prop tiles (`16x16` atlas regions in `rpg_tiles.png`) use two `TileMapLayer` nodes scaled by `TILE_PX / 16.0` (`1.5x`) and rebuilt only on zone change instead of redrawing tile loops per frame in GDScript.
   - Characters, monsters, NPCs, and loot bags render via a reusable `Sprite2D` node pool; `OverlayCanvas` draws only telegraphs, HP/cast bars, VFX rings, and combat text.

2. **Touch Controls Visibility & Handedness**:
   - `SettingsService.touch_controls_mode` supports `"auto"` (active on `DisplayServer.is_touchscreen_available()`), `"on"`, and `"off"` so desktop testers can preview mobile controls without rebuilding.
   - Left-handed mode mirrors the virtual joystick and action cluster cleanly without breaking keyboard/mouse input.

## Phase 5: Seeded Procedural Rift Dungeons & Classic Mode

1. **Rift Integration & Dynamic Zone Sync**:
   - Reused `DungeonGenerator.generate_floor`, `FloorValidator`, and `RngStreams` via `RiftManager` (`core/mmo/rift_manager.gd`) to build 5–10 floor instanced co-op dungeons entered from Emberwatch Citadel's Rift Obelisk (`[18, 9]`).
   - Dynamic Rift zone grids/layouts are embedded inside the reliable `zone_data` payload of `build_full_snapshot` upon floor entry/descent so clients reuse the same `TileMapLayer`, `MinimapCanvas`, and prediction collision paths without extra RPC schemas.

2. **Classic Turn-Based Mode**:
   - Kept the original turn-based ASCII roguelike (`core/turn/`, `scenes/dungeon/`, `services/game_session.gd`) live and exposed it via the **"Classic Roguelike (Turn-Based)"** button on `TitleScreen` rather than sidelining it into `legacy/`.

## Phase 6: Content, Progression & Game Feel

1. **Level 20 & Talents / Gear Sockets**:
   - Capped MMO character progression at Level 20 (`max_level: 20` in `data/balance/mmo_balance.json`), granting 1 talent point every 2 levels (`levels 2, 4, ..., 20`). Talent ranks live on `MMOPlayerState` and apply via `StatusSystem.recompute_player_derived`.
   - Added `ItemInstance.sockets` (`max_item_sockets: 2`) crafted at Forge-Wife Mara (`socket_gem` RPC) without breaking classic item serialization.

2. **Balance Simulation Calibration**:
   - Extended `tools/python_prototype/sim.py` with `simulate_rift_run` (10-floor Normal Rift, 3 revives, 1,000 runs across all 4 classes) and tuned `data/balance/combat_balance.json` scaling (`0.17` HP/depth, `0.12` dmg/depth) to achieve a **12.2%** clear rate (within the 5–15% target).

## Fix Round

1. **Pinned Engine Version (`4.8`)**:
   - Verified `4.8-stable` is an official release on `godotengine/godot` GitHub Releases with Linux headless binaries and export templates matching our local `4.8.stable` binary. Pinned `4.8` across `project.godot`, `.github/workflows/ci.yml`, `export_presets.cfg`, and `README.md`.

2. **Web Thread Support & COOP/COEP**:
   - Kept `variant/thread_support=false` in `export_presets.cfg` so static hosts without custom `COOP`/`COEP` response headers can run the Web export out of the box.

3. **Lint Configuration (`.gdlintrc`) & Scoped `gdformat --check`**:
   - Intentionally disabled `max-line-length`, `class-definitions-order`, `max-returns`, and `function-arguments-number` in `.gdlintrc` to avoid mass-reformatting existing files while catching real bugs (`unused-argument`, `duplicated-load`, `unnecessary-pass`, `comparison-with-itself`, etc.).
   - Ran `gdlint` across all directories and `gdformat --line-length 140 --check` on the modular test files and new fix-round scripts.

4. **Authoritative Server Character Persistence (`Fix 3`)**:
   - Stored per-player saves under `user://server_characters/<player_id>.json` via `CharacterStore` (atomic temp+flush+rename, 3 rotating `.bak1`–`.bak3` backups, `SCHEMA_VERSION = 2` with schema `1 -> 2` migration) authenticated by client `user://identity.json` (`player_id` + salted SHA-256 verified `token`).
   - Kept `character_store` opt-in on raw unit-test `MMOServerWorld` instances so existing 3-arg unit tests remain intact, while `NetSession` always initializes `enable_character_store()` for dedicated and listen servers.
   - Mid-rift disconnects persist all loot/gold/quests and normalize spawn `zone_id` to `emberwatch_hub` upon reconnect.

5. **Real-World Godot Balance Calibration (`Fix 4`)**:
   - Replaced Python-only Rift tuning with real `MMOServerWorld` + `RiftManager` simulations (`tools/balance_bot.gd` at `dt = 0.05s` 20 Hz tick so movement never overshoots 24 px corridors).
   - Because un-tuned Godot cleared **70.0%** vs. Python's **12.2%**, wired `wild_hp_regen_per_sec`, `monsters.speed_scale`, `monsters.attack_cooldown_sec`, and `rifts.rift_*` scaling into `data/balance/mmo_balance.json` (preserving Classic Roguelike `combat_balance.json` and existing `test_rifts.gd` `max_revives_per_run = 3`), achieving **8.00%** (`competent`) and **0.00%** (`random`, `cautious`) across 300 10-floor rifts (`seeds 10000–10099`).
   - Placed the reduced CI balance band gate in `.github/workflows/balance.yml` (`schedule` + `workflow_dispatch`) to keep PR CI fast.

6. **Network Robustness, 50k RPC Fuzz & Duplicate-Identity Kick (`Fix 5`)**:
   - Hardened `ServerGuard.validate_npc_action("enter_rift")`, bounded `handle_chat_rpc` / `sanitize_player_name` string slicing, capped `_ip_hello_buckets`, and required verified `base_seq > 0` history hits in `ClientNetState.ingest_packet`.
   - Duplicate-identity reconnects in `MMOServerWorld.handle_hello_rpc` flush and kick the stale session **only after** salted SHA-256 token verification succeeds, preventing unauthenticated session-kick DoS.
   - Server disconnects record `NetworkManager.last_disconnect_reason` and return `MMOWorldScene` cleanly to `TitleScreen` with the reason shown.

7. **Hosting, Protocol Handshake & `/healthz` Endpoint (`Fix 6`)**:
   - Added `ServerGuard.PROTOCOL_VERSION = 2` check in `rpc_client_hello` / `handle_hello_rpc`, `max_clients` cap enforcement, and reliable `rpc_hello_rejected` messages before graceful peer disconnect (`disconnect_peer(..., false)`) alongside exponential backoff auto-reconnect (`[1, 2, 4, 8, 15]s`) on transient drops only.
   - Implemented non-blocking `HealthEndpoint` (`core/mmo/health_endpoint.gd`) using Godot's native `TCPServer` for `/healthz` and `/status` (returning JSON status, protocol version, player count, max players, uptime with zero PII).
   - Configured `Dockerfile` + `docker-compose.yml` to run Godot `4.8` headless directly over a persistent `/data/characters` volume (`--char-store=/data/characters`) so saves are independent of OS `user://` directory quirks, fronted by `deploy/Caddyfile` (`wss://` + static web export).

8. **Accessibility, CSV Localization (`tr()`) & Guided Onboarding (`Fix 7`)**:
   - Added `AccessibilityPalette` (`default`, `deuteranopia`, `protanopia`, `tritanopia`) with symbol/shape markers (`[!]`, `[B!]`, `[+]`, telegraph `X`/`+`, rarity `[C]/[U]/[R]/[E]/[L]`) so colour is never the sole indicator, plus `reduce_flashing`, `reduce_screen_shake`, `ui_scale` (`1.0–2.0`), `high_contrast_hud`, `damage_number_scale`, and touch size/opacity in `SettingsService`.
   - Centralized player-facing UI strings into `assets/locale/translations.csv` (`en` + `es` placeholder marked `needs review`) with an automated `tests/test_localization_onboarding.gd` gate checking every `tr("KEY")` usage in code.
   - Implemented 11-step `OnboardingManager` (`core/mmo/onboarding_manager.gd`) persisted inside `MMOPlayerState.onboarding` and `CharacterStore` via validated `onboarding_update` RPC, alongside the in-game `[F1]` Help manual.

9. **Android Device Tooling & Play Store API 36 Readiness (`Fix 8`)**:
   - Added off-by-default `PerfOverlay` (`scenes/mmo/perf_overlay.gd`, toggled in Settings or by 4-tapping the top `EMBERWATCH: ASHEN VEIL` banner) logging FPS, frame time, RTT ping, packet loss, RX KB/s, entity counts, static memory, and once-per-minute summaries to `user://perf_log.txt`.
   - Added `NOTIFICATION_APPLICATION_PAUSED`/`RESUMED` audio focus handling and `NOTIFICATION_WM_GO_BACK_REQUEST` modal/settings navigation in `MMOWorldScene`, plus cross-platform `tools/adb_*.ps1`/`.sh` helpers.
   - Verified Play Store API requirement on `2026-12-23` (**API 36 / Android 16** required since August 31, 2026), updated `export_presets.cfg` with `target_sdk="36"`, adaptive icon assets (`assets/icons/`), and an `"Android AAB"` Gradle export preset, and documented submission details in `docs/PLAY_STORE.md`.

10. **Code Quality Pass, Signal Cleanup, Classic Smoke & Version `2.1.0` (`Fix 9`)**:
    - Added `_exit_tree()` signal disconnections across `NetSession`, `TitleScreen`, `MMOWorldScene`, and `DungeonScreen` so autoloads (`NetworkManager`, `SettingsService`) never hold stale connections after screen teardown.
    - Verified all 32 monsters, 82 items, 16 quests, and 66 translation keys are reachable/used cleanly.
    - Added `tests/test_classic_mode.gd` + `--smoke-classic` UI transition check (`DungeonScreen -> DeathScreen -> TitleScreen`), updated `docs/ARCHITECTURE.md` and `CHANGELOG.md`, and bumped version to `2.1.0` (`version/code=3`).
