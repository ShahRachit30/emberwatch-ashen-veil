# Architecture — Emberwatch: Ashen Veil

## 1. Layered Codebase Structure

```text
+-------------------------------------------------------------------+
| Presentation & Scene Controllers (scenes/, ui/)                   |
|  WelcomeScreen | TitleScreen | DungeonScreen (Classic) | MMOHud   |
|  TouchControls | TouchInventoryGrid | WorldRenderer (TileMapLayer |
|  + Sprite2D Pool) | InputController | MMOModals | PerfOverlay     |
|  SettingsOverlay (Accessibility, Audio Mixer, Locale tr() EN/ES)  |
+-------------------------------------------------------------------+
| Autoload Services (services/)                                     |
|  NetworkManager (ENet/WS, Reconnect Backoff) | SaveService        |
|  SettingsService (Accessibility, Locale, Touch) | AudioBus        |
|  GameSession (Deterministic Data & Classic Session)               |
+-------------------------------------------------------------------+
| Authoritative Pure-GDScript Core (core/, entities/)               |
|  MMOServerWorld (thin coordinator) -> StatusSystem, QuestSystem,  |
|  CombatSystem, MonsterAISystem, AllyAISystem, LootSystem, NpcSystem|
|  CharacterStore (Atomic JSON + 3 Backups + Salted SHA-256 Auth)   |
|  HealthEndpoint (/healthz TCPServer) | OnboardingManager          |
|  RiftManager (DungeonGenerator + FloorValidator + RngStreams)     |
|  ServerGuard (Token-Bucket, Proto v2, Sanitization) | SnapshotCodec|
|  ClientNetState (100ms Interp + Prediction + RX Telemetry)        |
|  AccessibilityPalette (Colour-Blind Palettes & Symbol Cues)       |
+-------------------------------------------------------------------+
| Data-Driven Balance & Content Tables (data/, assets/locale/)      |
|  data/balance/{combat,mmo}_balance.json | monsters | items |      |
|  affixes | perks | classes | skills | zones | quests | themes     |
|  assets/locale/translations.csv (en, es)                          |
+-------------------------------------------------------------------+
```

> All gameplay rules under `core/` and `entities/` avoid SceneTree autoload dependencies, enabling 500+ deterministic assertions, fuzzers, soak harnesses, and headless dedicated servers (`--server`).

---

## 2. Authoritative Client–Server Network Flow & Online Deployment

```text
  CLIENT (Desktop / Android / Web)                  SERVER (Host or Docker --server)
  ================================                  ================================
  [TitleScreen] -- ENet UDP or wss:// (Caddy TLS) -> NetworkManager + HealthEndpoint (:8080/healthz)
       |                                                    |
       +--- rpc_client_hello(name, cls, pid, tok, proto=2)-> ServerGuard + CharacterStore.authenticate_or_create
       |    (client identity from user://identity.json)     |  (Salted SHA-256 check; kicks active dup peer)
       |<-- rpc_hello_rejected(code, msg) [if rejected] ----+  [protocol_mismatch / server_full / invalid_token]
       |<-- rpc_reliable_snapshot(full zone + me) [rel] --- MMOServerWorld.build_full_snapshot
       |                                                    |
  60Hz Gameplay Loop:                                       20Hz Authoritative Tick:
   InputController (+ TouchControls)                        |
    -> ClientNetState.predict_local_step()                  |
    -> rpc_submit_input(mv, aim, cast, seq, ack_q) [unrel] > ServerGuard + apply_input
                                                            |
                                                            MMOServerWorld.step(delta)
                                                            |
   ClientNetState.ingest_packet(delta) <-------------------- build_delta_snapshot(ack_q)
    -> Reconcile local pos via acked input `ak`             (interest-filtered, quantised)
    -> Buffer remote snapshots (100ms interp delay)         |  (Autosave on timer, zone, rift exit, disconnect,
   WorldRenderer renders predicted local + interped remote  |   WM_CLOSE_REQUEST -> /data/characters)
                                                            |
   Rift / Portal / Inventory / NPC / Onboarding Mutation:   |
    -> rpc_inventory_action / rpc_npc_action [reliable] ---> Validate before mutate
    |<-- rpc_reliable_snapshot(full + zone_data) [rel] ----- Emit updated me + Rift zone
```
