# Networking & Snapshot Bandwidth Profile

Measured via the headless simulation test (`tests/run_tests.gd` -> `_test_phase3_networking_and_bandwidth`) running `MMOServerWorld` at **20 Hz** tick rate with 2 active moving players inside `ashen_outskirts` (nearby monster camps active within interest radius) and simulated **80 ms RTT latency + 20% unreliable delta packet loss**:

| Snapshot Mode | Wire Payload (`var_to_bytes`) | Rate @ 20 Hz per Client | Notes |
| :--- | :--- | :--- | :--- |
| Full Snapshot (with interest culling) | **8,348 bytes / pkt** | **163.0 KB/s** | Sent **only** on join, zone change, or inventory/NPC reliable sync. |
| Delta Snapshot (baseline ACK + quantised ints + interest culling) | **670 bytes / pkt** | **13.08 KB/s** | **92.0% bandwidth reduction**; omits unchanged `player_core`, `quests`, stats, and static idle entities. |

## Key Optimizations
1. **Interest Management**: Entities outside `interest_radius_px` (`460 px`, or `900 px` for zone bosses) are culled before serialization (`data/balance/mmo_balance.json -> network`).
2. **Quantised Coordinates & Compact Wire Keys**: All world positions are transmitted as integer pixel coordinates (`[int(round(pos.x)), int(round(pos.y))]`), with short 1–2 char dictionary keys (`i`, `n`, `p`, `f`, `h`, `mh`, `u`, `r`, `q`, `b`, `t`).
3. **ACK-Indexed Delta Baselines**: The server retains a rolling ring buffer (`server_history_size = 16`) of recent full zone snapshots per peer and computes deltas against the last client-acknowledged snapshot `q`, keeping clients consistent even under 20% packet loss and 80 ms+ latency.
4. **Client Smoothing**: Remote entities interpolate linearly inside a **100 ms** delay buffer (`ClientNetState`), while local movement uses 60 Hz client-side prediction with walkability collision and input-sequence reconciliation (`ak`).
