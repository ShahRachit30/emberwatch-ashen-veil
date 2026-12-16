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
