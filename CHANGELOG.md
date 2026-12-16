# Changelog

All notable changes to **Emberwatch: Ashen Veil** are documented in this file.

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
