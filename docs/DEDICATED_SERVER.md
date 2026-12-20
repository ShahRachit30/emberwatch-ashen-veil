# Dedicated Server Guide — Emberwatch: Ashen Veil

The repository ships a headless dedicated-server mode built directly into the main entry point (`scenes/main.gd`), avoiding duplicate RPC node-path setup while loading zero GUI/viewport nodes.

## Command-Line Flags

Pass game flags after `--` (or directly in an exported server build):

| Flag | Default | Description |
| :--- | :--- | :--- |
| `--server` | off | Starts headless authoritative server mode (no window/UI). |
| `--port=<N>` | `7777` | UDP (ENet) or TCP (WebSocket) listen port (`1024`–`65535`). |
| `--no-ai-allies` | allies on | Disables roaming AI companion heroes. |
| `--ws` / `--websocket` | ENet | Hosts via `WebSocketMultiplayerPeer` for browser (`HTML5`) or relay clients. |

## Examples

### 1. Desktop & Android LAN / Internet Server (ENet UDP)
```bash
godot --headless --path . -- --server --port=7777
```
Clients on Desktop or Android select **ENet (default)**, enter the host LAN/WAN IP and port `7777`, and click **Join Server**.

### 2. Web Client Server (WebSocket)
```bash
godot --headless --path . -- --server --port=7777 --ws
```
- Local testing: connect using Server URL `ws://127.0.0.1:7777`.
- Production HTTPS web hosting: terminate TLS in front of port `7777` with Nginx/Caddy and connect clients using `wss://your-domain.example/ws`.

## Firewall & Ports
- **ENet mode**: allow inbound **UDP** on `7777` (or your chosen `--port`).
- **WebSocket mode**: allow inbound **TCP** on `7777` (or `443` via reverse proxy).
- Rate limits, payload validation caps, and violation kick thresholds are configurable in `data/balance/mmo_balance.json`.

## Character Persistence & Backups

The dedicated server (and listen-server host) authoritatively stores every player's character in Godot's server `user://` directory (`user://server_characters/` by default, configurable via `server.character_store_dir` in `data/balance/mmo_balance.json`).

### Storage Paths by OS
- **Linux / Docker**: `~/.local/share/godot/app_userdata/Emberwatch - Ashen Veil/server_characters/`
- **Windows**: `%APPDATA%\Godot\app_userdata\Emberwatch - Ashen Veil\server_characters\`
- **macOS**: `~/Library/Application Support/Godot/app_userdata/Emberwatch - Ashen Veil/server_characters/`

Each player has `<player_id>.json` alongside up to **3 rotating backups** (`<player_id>.json.bak1`–`.bak3`) written atomically via temp file + flush + rename. Clients authenticate using an anonymous `user://identity.json` (`player_id` + salted SHA-256 verified secret `token`); the server never trusts client-supplied gold, items, XP, or quests. Autosaves run every `autosave_interval_sec` seconds, on zone transitions, on Rift completion/ejection, on disconnect, and on clean shutdown (`NOTIFICATION_WM_CLOSE_REQUEST` / process exit).

### Backing Up & Resetting Data
- **Backup all characters**: archive or snapshot the `server_characters/` directory (`tar -czf chars-backup.tgz server_characters/`).
- **Reset one character**: stop or wait until that player is offline, then remove `<player_id>.json` and `<player_id>.json.bak*`.
- **Restore from backup**: stop the server and copy `<player_id>.json.bak1` over `<player_id>.json`.
- **Wipe all server characters**: stop the server and delete all files inside `server_characters/`.
