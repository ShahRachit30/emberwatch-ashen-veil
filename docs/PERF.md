# Networking & Snapshot Bandwidth Profile

## 1. Per-Client Delta Snapshot Benchmark (2 Players, `ashen_outskirts` @ 20 Hz)

Measured via `tests/test_networking.gd` with **80 ms RTT latency + 20% packet loss**:

| Snapshot Mode | Wire Payload (`var_to_bytes`) | Rate @ 20 Hz per Client | Notes |
| :--- | :--- | :--- | :--- |
| Full Snapshot (with interest culling) | **8,842 bytes / pkt** | **172.7 KB/s** | Sent **only** on join, zone change, or inventory/NPC reliable sync. |
| Delta Snapshot (baseline ACK + quantised ints + interest culling) | **688 bytes / pkt** | **13.45 KB/s** | **92.2% bandwidth reduction**; omits unchanged `player_core`, `quests`, stats, and static idle entities. |

## 2. 16-Client Mixed-Zone & Co-op Rift Soak Test (10 Simulated Minutes @ 20 Hz)

Measured via `godot --headless --path . --script res://tools/network_stress.gd` (**16 active clients** moving and casting across `emberwatch_hub`, `ashen_outskirts`, and **2 concurrent 3-player seeded Rift dungeons**, including periodic peer churn every 1,500 ticks, over **12,000 server ticks = 10 simulated minutes**):

| Metric | Measured Value | Budget / Target | Status |
| :--- | :--- | :--- | :--- |
| Wall-clock runtime (12,000 ticks) | **319.66 s** | — | Complete |
| Average server tick time | **26.64 ms** | `< 50.00 ms` (20 Hz) | **Pass** |
| Max single-tick spike | **285.01 ms** | — | Periodic peer rejoin/full-snapshot burst |
| Average delta packet size (16p) | **821.9 bytes / pkt** | — | Compact delta codec |
| Bandwidth per client @ 20 Hz (16p) | **16.05 KB/s** | `< 30 KB/s` | **Pass** |
| Static memory growth (`MEMORY_STATIC`) | **+22.57 MB** | `< 32.00 MB` | **Pass** |
| Orphan node delta (`OBJECT_ORPHAN_NODE_COUNT`) | **1 -> 1 (+0 leaked)** | `0 leaked` | **Pass** |
| Unfreed Rift instances at shutdown | **0** | `0` | **Pass** |

## 3. Robustness Matrix & Fuzzing (`tests/test_network_robustness.gd`)

- **Loss / RTT / Jitter / Duplication / Reordering Matrix**: Tested `(0% loss, 50 ms RTT, ±10 ms jitter, 5% dup)`, `(10% loss, 150 ms RTT, ±35 ms jitter, 12% dup)`, and `(30% loss, 300 ms RTT, ±60 ms jitter, 15% dup)`. All runs enforced strict ACK baseline checks (`b > 0` present in client history, late/duplicate `q <= last_acked_snap_seq` ignored) and converged within bounded ticks.
- **RPC Endpoint Fuzzer**: **50,000 malformed/randomized payloads** (`10,000` each across `handle_hello_rpc`, `handle_input_rpc`, `handle_chat_rpc`, `handle_inventory_action`, and `handle_npc_action`) covering `NAN`, `INF`, nested dictionaries, giant strings, `null`, path traversal, and out-of-range types; innocent peer state remained 100% invariant and abusive peer tripped disconnect threshold.
- **Hardening Fixes Applied**:
  - `ServerGuard.validate_npc_action("enter_rift")`: Added explicit type checks for `seed`, `floors`, and `daily`.
  - `ServerGuard.sanitize_player_name` & `MMOServerWorld.handle_chat_rpc`: Bounded pre-trim input slices and stripped ASCII control characters.
  - `ServerGuard.consume_hello_rate`: Capped `_ip_hello_buckets` map to prevent unbounded memory growth under spoofed/rotating IP floods.
  - `ClientNetState.ingest_packet`: Rejected deltas with `base_seq <= 0` or missing baseline history instead of falling back to mismatched state.
  - `MMOServerWorld.handle_hello_rpc` & `NetSession`: Added duplicate-identity reconnect handling that saves & kicks the stale active session only after token verification passes.

## 4. Capacity Estimate (From Soak Numbers)

At **16.05 KB/s outbound delta** per client (~257 KB/s aggregate server egress for 16 players) and **26.64 ms average tick** at 20 Hz on CPU-only headless Godot, a single **2 vCPU / 1 GB RAM VPS** comfortably hosts a 16-player co-op server with `< 10 Mbps` bandwidth headroom.
