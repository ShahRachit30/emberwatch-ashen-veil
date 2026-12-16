# Architecture — Emberwatch: Ashen Veil

## 1. Layered Codebase Structure

```text
+-------------------------------------------------------------------+
| Presentation & Scene Controllers (scenes/, ui/)                   |
|  WelcomeScreen | TitleScreen | DungeonScreen (Classic) | MMOHud   |
|  TouchControls | TouchInventoryGrid | WorldRenderer (TileMapLayer |
|  + Sprite2D Pool) | InputController | MMOModals | SettingsOverlay |
+-------------------------------------------------------------------+
| Autoload Services (services/)                                     |
|  NetworkManager (ENet / WebSocket) | SaveService | SettingsService |
|  AudioBus (Per-Zone Ambient + SFX/Music Mixer) | GameSession      |
+-------------------------------------------------------------------+
| Authoritative Pure-GDScript Core (core/, entities/)               |
|  MMOServerWorld (thin coordinator) -> StatusSystem, QuestSystem,  |
|  CombatSystem, MonsterAISystem, AllyAISystem, LootSystem, NpcSystem|
|  RiftManager (DungeonGenerator + FloorValidator + RngStreams)     |
|  ServerGuard (Token-Bucket + Sanitization) | SnapshotCodec        |
|  ClientNetState (100ms Interp + Prediction + Reconciliation)      |
+-------------------------------------------------------------------+
| Data-Driven Balance & Content Tables (data/)                      |
|  data/balance/{combat,mmo}_balance.json | monsters | items |      |
|  affixes | perks | classes | skills | zones | quests | themes     |
+-------------------------------------------------------------------+
```

> All gameplay rules under `core/` and `entities/` avoid SceneTree autoload dependencies, enabling 351+ deterministic assertions and headless dedicated servers (`--server`).

---

## 2. Authoritative Client–Server Network Flow

```text
  CLIENT (Desktop / Android / Web)                  SERVER (Host or --server)
  ================================                  ===========================
  [TitleScreen] -- ENet UDP or WebSocket -->        NetworkManager listen port
       |                                                    |
       +--- rpc_client_hello(name, class) [reliable] -----> ServerGuard.validate_hello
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
    -> Buffer remote snapshots (100ms interp delay)         |
   WorldRenderer renders predicted local + interped remote  |
                                                            |
   Rift / Portal / Inventory / NPC Mutation:                |
    -> rpc_inventory_action / rpc_npc_action [reliable] ---> Validate before mutate
    |<-- rpc_reliable_snapshot(full + zone_data) [rel] ----- Emit updated me + Rift zone
```
