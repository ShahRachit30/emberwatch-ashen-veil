# Changelog

All notable changes to **Emberwatch: Ashen Veil** are documented in this file.

## [2.1.0] — Hardening, Persistence, Online Hosting, Accessibility & Real-World Balance

### Added & Fixed
- **Test Suite & CI Hardening (Fix 1)**: Modularized `tests/run_tests.gd` into domain test modules with `PASSED x/y` summaries and non-zero failure exit codes; pinned Godot `4.8`; added `.gdlintrc`, `gdlint`/`gdformat` CI lint job, live WebSocket server+client smoke test (`tools/ws_smoke_client.gd`), Web HTTP 200 verification, and CI Android SDK + debug APK export.
- **Repository Hygiene & Signed Release Pipeline (Fix 2)**: Hardened `.gitignore`, verified clean git history/working tree (0 leaked secrets), added `SECURITY.md`, `docs/RELEASE.md`, and manual signed Android APK/AAB release workflow (`.github/workflows/release.yml`).
- **Authoritative Server Character Persistence (Fix 3)**: Added `CharacterStore` (`core/mmo/character_store.gd`) with per-player atomic JSON saves, 3 rotating `.bak1`–`.bak3` backups, schema v1->v2 migration, client `user://identity.json` salted SHA-256 token verification, autosaves on timer/zone-change/rift-exit/disconnect/shutdown, and `tests/test_character_store.gd`.
- **Real Godot Rift Balance Calibration (Fix 4)**: Built `tools/balance_bot.gd` driving real `MMOServerWorld` + `RiftManager` simulations (`random`, `cautious`, `competent` policies across all 4 classes); fixed `step_projectiles`/`step_telegraphs` array mutation crash, `LootSystem` full-bag infinite-gold/portal-lock bug, and `_step_players` stale `zone_id` after Rift exit; calibrated `data/balance/mmo_balance.json` to **8.00%** `competent` vs **0.00%** `random` clear across 300 10-floor rifts (`docs/BALANCE_REPORT.md`); added `.github/workflows/balance.yml`.
- **Network Robustness, 50k RPC Fuzz & 16-Client Soak (Fix 5)**: Added `0/10/30%` loss x `50/150/300 ms` RTT + jitter/duplication/reordering tests, strict ACK baseline guards, duplicate-identity reconnect kick (`unregister` + flush), clean disconnect-to-title error UX, **50,000** malformed RPC fuzz payloads (`tests/test_network_robustness.gd`), and a **16-client, 10-simulated-minute soak test** (`tools/network_stress.gd`, `docs/PERF.md`).
- **Online Hosting, Handshake & Auto-Reconnect (Fix 6)**: Added `Dockerfile`, `docker-compose.yml`, `deploy/Caddyfile`, non-blocking `HealthEndpoint` (`/healthz` & `/status`), `ServerGuard.PROTOCOL_VERSION = 2` handshake, `server_full` & readable `rpc_hello_rejected` errors, exponential-backoff reconnect (`[1, 2, 4, 8, 15]s`), and `docs/ONLINE_DEPLOY.md`.
- **Accessibility, Localization & Onboarding (Fix 7)**: Added `AccessibilityPalette` (deuteranopia/protanopia/tritanopia + symbol cues), `reduce_flashing`, `reduce_screen_shake`, `high_contrast_hud`, `ui_scale` (`100–200%`), `damage_number_scale`, touch size/opacity, `assets/locale/translations.csv` (`en` + `es` placeholder) with automated `tr()` key check, 11-step character-persisted `OnboardingManager`, and `[F1]` Help manual (`tests/test_localization_onboarding.gd`).
- **Android Tooling & Play Store Readiness (Fix 8)**: Added off-by-default `PerfOverlay` (with `user://perf_log.txt` 60s logger), `tools/adb_*.ps1`/`.sh` helpers, adaptive icons (`assets/icons/`), Android `target_sdk="36"` (checked `2026-12-23`), `"Android AAB"` Gradle preset in `export_presets.cfg`, fillable `docs/ANDROID_TEST_CHECKLIST.md`, and `docs/PLAY_STORE.md`.
- **Code Quality & Classic Smoke Test (Fix 9)**: Fixed scene autoload signal disconnects in `_exit_tree()`, verified zero unused monsters/items/quests/translations, added Classic Roguelike smoke test (`tests/test_classic_mode.gd`) and `--smoke-classic` UI test, bumped version to `2.1.0`, and updated `docs/ARCHITECTURE.md`.

## [2.0.0] — Co-op Action RPG Upgrade, Mobile UX & Seeded Rifts

### Added
- **Server Security & Dedicated Server (Phase 1)**:
  - `ServerGuard` (`core/mmo/server_guard.gd`) with per-peer token-bucket rate limiting (`input`, `chat`, `inventory`, `npc`), name trimming/character sanitization, class whitelisting, input finite/range clamping, NPC distance checks, and automatic abusive peer disconnect.
  - Headless `--server` mode (`--port=<N>`, `--no-ai-allies`, `--ws`) in `scenes/main.gd`.
- **Modular Typed Architecture (Phase 2)**:
  - Split `MMOServerWorld` into 7 focused systems under `core/mmo/systems/` (`CombatSystem`, `MonsterAISystem`, `AllyAISystem`, `LootSystem`, `QuestSystem`, `NpcSystem`, `StatusSystem`).
  - Replaced untyped entity dictionaries with typed `RefCounted` models (`core/mmo/models/*.gd`) and compact `to_snapshot()` / `from_snapshot()` serialization.
  - Split `MMOWorldScene` into `NetSession`, `WorldRenderer`, `InputController`, `MMOHud`, and `MMOModals`.
- **Networking Quality (Phase 3)**:
  - `SnapshotCodec` interest management (`460 px` radius / `900 px` bosses), quantised int coordinates, and ACK-indexed delta snapshots (~`13.0 KB/s` per client, ~92% reduction vs full frames) logged in `docs/PERF.md`.
  - `ClientNetState` 100 ms remote entity interpolation buffer and 60 Hz local player movement prediction with server reconciliation.
  - `NetworkManager` transport abstraction (`ENetMultiplayerPeer` for Desktop/Android, `WebSocketMultiplayerPeer` + Server URL input for Web/relay) and `docs/DEDICATED_SERVER.md`.
- **Android Touch Controls, Mobile UX & Perf (Phase 4)**:
  - Multi-touch `TouchControls` (virtual joystick, drag-to-aim, `>= 48dp` skill/dash/potion/interact buttons, left-handed mirror option).
  - Interactive `TouchInventoryGrid` (`drag-to-move`, `snap-to-fit`, `Rotate`, `Auto-Arrange`).
  - Batched `TileMapLayer` + `Sprite2D` object pool renderer, cached dirty-checked minimap, `Low`/`Medium`/`High` graphics quality presets, landscape `export_presets.cfg` with `INTERNET` permission & `arm64-v8a`, `icon.svg`, and `docs/ANDROID_TEST_CHECKLIST.md`.
- **Seeded Procedural Rift Dungeons & Classic Mode (Phase 5)**:
  - `RiftManager` reusing `DungeonGenerator` + `FloorValidator` for 5–10 floor co-op Rift instances with party sharing, Daily UTC seeds, manual seeds, boss gates, 3-revive ejection rules, and automatic empty-instance cleanup.
  - Restored **Classic Roguelike (Turn-Based)** mode launchable directly from `TitleScreen`.
- **Content, Game Feel & Balance (Phase 6)**:
  - Expanded to **16 quests** (including a 3-step Ember story chain and repeatable bounties), **32 monsters** (+8 new monsters with AI behaviours), **Level 20 cap** with 10 talent choices, and Blacksmith **Runic Gem Socketing**.
  - Added crit hit-stop, knockback, damage-scaled screen shake, pulsing AoE telegraphs, dodge i-frame VFX, polished damage popups, and per-zone ambient audio loops with separate SFX/Music volume sliders.
  - Extended `tools/python_prototype/sim.py` Rift balance simulator and tuned `combat_balance.json` (`12.2%` 10F Rift clear rate in `docs/BALANCE_REPORT.md`).
- **Delivery & CI (Phase 7)**:
  - Added `.github/workflows/ci.yml`, `docs/ARCHITECTURE.md`, `CHANGELOG.md`, version bump to `2.0.0`, updated `README.md`, and live Vulkan screenshots in `docs/media/`.

## [1.0.0] — Initial Action MMORPG & Roguelike Foundation
- Initial real-time 2D pixel-art MMORPG zones, 4 classes, ENet LAN co-op, Backpack Tetris core, and turn-based ASCII roguelike prototype.
